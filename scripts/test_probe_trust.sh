#!/usr/bin/env bash
#
# Prove the login probe's browser trusts the tier CA it is given, and nothing
# else (ADR-0163).
#
#   scripts/test_probe_trust.sh [--skips-file PATH]
#
# The probe's journeys log in to household sites served on the tier CA's ACME
# leaves, and they must not pass with a certificate that does not chain to it:
# a journey that cannot tell the household's site from an impostor's proves
# less than the blackbox probe it is meant to go beyond. Chromium reads trust
# from an NSS database, not from a PEM, so stacks/observability/probe/runner.mjs
# builds one at start from the mounted tier-ca.pem with certutil. This checks
# that it works, in the image compose builds, with the service's own hardening:
#
#   1. a throwaway CA signs a leaf for test.matrix.elysium, and a container on
#      the probe's network serves a page with it;
#   2. the probe runs one round (--once) with that CA mounted as tier-ca.pem,
#      and its test journey must pass;
#   3. the same round with another CA mounted must fail, and with
#      ERR_CERT_AUTHORITY_INVALID: a failure for any other reason would prove
#      nothing about trust.
#
# Only the mounts change, through a compose override as check_hardened_boot.sh
# does it: the CA, the journeys (one test journey), the textfile directory and
# the rendered credentials (empty scratch ones, so the checkout's
# probe/.rendered is neither read nor created). Everything else is the service as compose.yaml defines it.
#
# Needs docker, and the network to build the image (npm ci). Without docker it
# records a skip, the contract validate.sh and require-no-skip.sh use.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMPOSE="${REPO_ROOT}/stacks/observability/compose.yaml"
SKIPS_FILE=""
[[ "${1:-}" == "--skips-file" ]] && SKIPS_FILE="${2:?--skips-file needs a path}"

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
pass() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }

if ! docker info >/dev/null 2>&1; then
  reason="test_probe_trust.sh: no docker daemon, so the probe's trust was not tested"
  printf 'SKIP %s\n' "${reason}"
  [[ -n "${SKIPS_FILE}" ]] && printf '%s\n' "${reason}" >> "${SKIPS_FILE}"
  exit 0
fi

WORK="$(mktemp -d)"
PROJECT="probe-trust-$$"
compose() {
  docker compose -p "${PROJECT}" --env-file "${WORK}/env" \
    -f "${COMPOSE}" -f "${WORK}/override.yaml" --profile journeys "$@"
}
cleanup() {
  compose down --remove-orphans --volumes >/dev/null 2>&1 || true
  rm -rf "${WORK}"
}
trap cleanup EXIT

"${REPO_ROOT}/scripts/seed-validation-env.sh" "${WORK}/env" observability >/dev/null

# Two CAs, and a leaf for the test name signed by the first.
mkdir -p "${WORK}/pki" "${WORK}/journeys" "${WORK}/rendered" "${WORK}/out-right" "${WORK}/out-wrong"
cd "${WORK}/pki"
ca() {
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 1 \
    -subj "/CN=$1" -keyout "$2.key" -out "$2.pem" \
    -addext basicConstraints=critical,CA:TRUE -addext keyUsage=critical,keyCertSign >/dev/null 2>&1
}
ca "probe trust test CA" right || die "could not make the test CA"
ca "some other CA" wrong || die "could not make the second CA"
openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes \
  -subj "/CN=test.matrix.elysium" -keyout leaf.key -out leaf.csr >/dev/null 2>&1
printf 'subjectAltName=DNS:test.matrix.elysium\nextendedKeyUsage=serverAuth\n' > leaf.ext
openssl x509 -req -in leaf.csr -CA right.pem -CAkey right.key -CAcreateserial \
  -days 1 -out leaf.pem -extfile leaf.ext >/dev/null 2>&1 || die "could not sign the test leaf"
cd "${REPO_ROOT}"

cat > "${WORK}/pki/server.mjs" <<'EOF'
import https from "node:https";
import fs from "node:fs";
https.createServer({ key: fs.readFileSync("/pki/leaf.key"), cert: fs.readFileSync("/pki/leaf.pem") }, (_, res) => {
  res.writeHead(200, { "content-type": "text/html" });
  res.end("<title>ok</title><h1>logged in</h1>");
}).listen(8443);
EOF
cat > "${WORK}/journeys/trust.mjs" <<'EOF'
export default async ({ page }) => {
  await page.goto("https://test.matrix.elysium:8443/");
  await page.getByRole("heading", { name: "logged in" }).waitFor();
};
EOF
chmod -R a+rX "${WORK}"
chmod 0777 "${WORK}/out-right" "${WORK}/out-wrong"

override() {  # $1 the CA to trust, $2 the textfile directory
  cat > "${WORK}/override.yaml" <<EOF
services:
  probe:
    volumes:
      - type: bind
        source: ${WORK}/journeys
        target: /opt/probe/journeys
        read_only: true
      - type: bind
        source: ${WORK}/pki/$1.pem
        target: /etc/probe/tier-ca.pem
        read_only: true
      - type: bind
        source: ${WORK}/$2
        target: /textfile
      - type: bind
        source: ${WORK}/rendered
        target: /etc/probe/rendered
        read_only: true
  trust-server:
    # The probe's own image, built once above it: building ./probe a second
    # time for the server doubled the apt and npm fetches, and a mirror that
    # stalls on one of them failed the test (#1956's first run).
    profiles: ["journeys"]
    image: ${PROJECT}-probe
    pull_policy: never
    user: "65534:65534"
    entrypoint: ["node", "/pki/server.mjs"]
    networks:
      probe:
        aliases: [test.matrix.elysium]
    volumes:
      - type: bind
        source: ${WORK}/pki
        target: /pki
        read_only: true
EOF
}

override right out-right
# Plain progress into a file, printed only on failure: -q hid apt's own
# error, the one line that says why a build from the snapshot failed.
compose --progress=plain build probe >"${WORK}/build.log" 2>&1 \
  || { tail -n 60 "${WORK}/build.log" >&2; die "the probe image did not build"; }
compose up -d trust-server >/dev/null 2>&1 || die "the test server did not start"

round() {  # $1 the CA, $2 the textfile directory; prints the round's log
  override "$1" "$2"
  compose run --rm --no-deps probe --once 2>&1 || true
}

log="$(round right out-right)"
grep -q 'homelab_journey_success{journey="trust"} 1' "${WORK}/out-right/homelab-journeys.prom" 2>/dev/null \
  || die "the journey failed with the CA that signed the leaf mounted:
${log}"
pass "a leaf from the mounted tier CA is trusted"

log="$(round wrong out-wrong)"
grep -q 'homelab_journey_success{journey="trust"} 0' "${WORK}/out-wrong/homelab-journeys.prom" 2>/dev/null \
  || die "the journey did not fail with another CA mounted:
${log}"
grep -q 'ERR_CERT_AUTHORITY_INVALID' <<<"${log}" \
  || die "the journey failed with another CA mounted, but not on trust:
${log}"
pass "a leaf from any other CA is refused (ERR_CERT_AUTHORITY_INVALID)"
