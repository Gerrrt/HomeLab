#!/usr/bin/env bash
#
# Prove what ADR-0177 rests on, under Wealthfolio's hardening. Run by
# scripts/check_hardened_boot.sh after the boot, with the container id as $1.
#
# WHY. The healthcheck answers without a session, so it passes whether or not
# the password hash survived compose's `$` handling, whether or not the
# database was created encrypted, and whether or not the key stayed out of
# the server's environment. Each of those is a claim the ADR makes, and each
# is checked here:
#
#   1. login     the seeded hash of "validation-only" signs in, and a wrong
#                password does not. A hash mangled on its way through .env
#                would refuse both, or the server would not have started.
#   2. encrypted after a signed-in request creates the profile's database,
#                its first bytes are not "SQLite format 3".
#   3. key       the key file is on the tmpfs, and the server's environment
#                does not hold WEALTHFOLIO_SECRET_KEY. PID 1 is docker-init
#                (`init: true`), which still does, as the container's
#                configuration does: compose.yaml says why that is accepted.
#
# Everything runs inside the container with busybox, on the boot's internal
# network, so nothing here needs a route out.
set -euo pipefail

cid="${1:?usage: smoke.sh <container id>}"
fail() { echo "smoke: $*" >&2; docker logs "${cid}" 2>&1 | tail -20 >&2; exit 1; }
inside() { docker exec "${cid}" sh -c "$1"; }

url=http://127.0.0.1:8088/api/v1
login() {
  inside "wget -q -S -O /dev/null --header 'Content-Type: application/json' \
    --post-data '{\"password\":\"$1\"}' ${url}/auth/login 2>&1" || true
}

bad="$(login wrong-password)"
grep -q 'set-cookie: wf_session=' <<<"${bad}" && fail "a wrong password was given a session"
good="$(login validation-only)"
cookie="$(sed -n 's/.*set-cookie: \(wf_session=[^;]*\).*/\1/p' <<<"${good}" | head -1)"
[[ -n "${cookie}" ]] || fail "the seeded password did not sign in, so the hash did not arrive intact"

inside "wget -q -O /dev/null --header 'Cookie: ${cookie}' ${url}/accounts" \
  || fail "a signed-in request was refused"

db="$(inside 'ls /data/profiles/*/app.db 2>/dev/null | head -1')"
[[ -n "${db}" ]] || fail "no profile database was created under /data/profiles"
header="$(inside "head -c 15 '${db}'")"
[[ "${header}" == "SQLite format 3" ]] && fail "${db} is plaintext: WF_DB_REQUIRE_ENCRYPTION did not take"

inside 'test -s /run/wealthfolio/secret_key' || fail "the key file is missing or empty on the tmpfs"
pids="$(inside 'pidof wealthfolio-server')" || fail "no wealthfolio-server process"
read -r -a pid_list <<<"${pids}"
[[ "${#pid_list[@]}" -eq 1 ]] || fail "expected one wealthfolio-server process, found: ${pids}"
pid="${pid_list[0]}"
# Read the environment once, and prove the read worked before trusting an
# absence in it: WF_LISTEN_ADDR is what the server listens by, so it is there.
environ="$(inside "tr '\\0' '\\n' < /proc/${pid}/environ")" \
  || fail "could not read the server's environment"
grep -q '^WF_LISTEN_ADDR=' <<<"${environ}" \
  || fail "the server's environment read back without WF_LISTEN_ADDR, so the read did not work"
grep -q '^WEALTHFOLIO_SECRET_KEY=' <<<"${environ}" \
  && fail "the server's environment still holds WEALTHFOLIO_SECRET_KEY"

echo "smoke: wealthfolio signs in with its hash, refuses a wrong password, encrypts its database, and keeps the key out of its environment"
