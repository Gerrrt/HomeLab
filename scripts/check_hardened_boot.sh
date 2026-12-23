#!/usr/bin/env bash
#
# Boot one service under its real hardening, wait for it to be healthy, and
# throw it away (#534).
#
# WHAT WAS TRUE BEFORE THIS. Home Assistant's hardened configuration — read-only
# root, every capability dropped, no-new-privileges, two tmpfs mounts — was
# proved once, on the monitoring host on 2026-09-09, against one digest. The
# sensitive README said so: "That was one boot of one digest. Dependabot moves
# the digest monthly; nothing here re-runs the boot." CI checks the compose
# file's shape and execs the healthcheck binary (--probe); neither starts the
# application. So every merged bump reopened the question, and the first place
# a "no" would surface was `trinity`, after the deploy.
#
# WHAT THIS DOES. `docker compose up --wait` on the one service, from the real
# compose.yaml, with --no-deps, under a throwaway project name, then:
#
#   1. healthy     the service's own healthcheck passed inside --wait-timeout.
#   2. hardened    `docker inspect` agrees the container actually ran read-only,
#                  with ALL capabilities dropped and no-new-privileges. Without
#                  this a boot proves nothing about the hardening: a softened
#                  compose.yaml would boot, pass, and cache a proof for it.
#                  --writable-root drops the read-only half of that, and only
#                  that, for a service whose image cannot run read-only:
#                  speedtest-tracker's s6 init writes under its root. The flag
#                  sits on the CI step, so the exemption is read in ci.yml,
#                  and the proof line records it.
#                  --cap-add LIST names, comma-separated, every capability the
#                  service may add back after dropping ALL. The container's
#                  CapAdd must be exactly that list: one it holds that the list
#                  does not name fails, and so does one the list names that it
#                  does not hold, so the list cannot go stale. Without the flag
#                  the list is empty. Checking CapDrop alone passed a service
#                  that dropped ALL and added six back as "CapDrop=ALL"
#                  (#2418). Comparing with the compose file would catch nothing,
#                  since the container is built from it; the list lives on the
#                  CI step instead, so a new cap_add fails CI until ci.yml says
#                  so. A privileged container fails outright: privileged
#                  ignores cap_drop.
#   3. works       only if the service's config directory holds a smoke.sh:
#                  it is run with the container id and must exit 0. For a
#                  service whose healthcheck can pass while its work fails.
#                  Stirling-PDF is the case that asked for it (ADR-0063): with
#                  a noexec /tmp it answered its status endpoint and returned
#                  500 from every pdfium tool.
#   4. gone        `down -v`, always, from a trap.
#
# The network is made INTERNAL for the boot by an override file, which is how
# the 2026-09-09 proof was taken: no route out. A service that only boots when
# it can reach the internet is a finding, not something to paper over here.
#
# THE PROOF IS CACHED, the way check_compose_health.py caches --probe's (#602).
# What a boot establishes is a claim about its inputs: the service as `docker
# compose config` resolves it (image digest included), every file under the
# service's config directory (smoke.sh included), and this script. The key is a hash of all three,
# plus, for a service that mounts generated trust bundles, the script that
# renders them and the committed estate CA they are built from (the tier CA is
# a throwaway stand-in here, so its bytes would make every key new),
# so a Dependabot bump — or any edit to the service, its config or this check —
# misses and boots, and a docs-only diff pulls nothing. Nothing is skipped: a
# missing proof is always a boot.
#
# Usage: scripts/check_hardened_boot.sh [--stack S] [--service NAME]
#                                       [--config-dir DIR] [--proof-cache FILE]
#                                       [--writable-root] [--cap-add LIST]
#
#   Defaults: --stack sensitive --service home-assistant
#             --config-dir stacks/<stack>/<service>
#
# Needs docker with compose v2. Exits 1 on any failure, and fails rather than
# skips when there is no daemon, for --probe's reason: a CI step that can
# quietly degrade is one nobody will notice degrading.
#
#        scripts/check_hardened_boot.sh --self-test
#
# --self-test boots a probe service, the pinned SOC caddy image running a
# shell with a file-based healthcheck, from a compose file of its own given
# by --compose FILE (for the suite only). Hardened and healthy it must pass,
# and then pass again from the proof cache without booting. Each of six
# copies breaks one thing and must fail on it: read_only off, a capability
# kept, no-new-privileges unset, no-new-privileges:false, a healthcheck that
# never passes, and a smoke.sh that exits 1. A seventh, the writable copy run
# with --writable-root, must pass, and a kept capability with --writable-root
# must still fail: the flag waives the read-only root and nothing else.
# Three more for --cap-add: a declared cap_add with the matching list passes
# and is named, the same cap_add without the list fails, and a list naming a
# capability the container does not hold fails. A privileged copy fails.
# Unlike the check itself, the suite says SKIP without
# docker, which self-tests.sh --require-all fails in CI.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${REPO_ROOT}" || exit 1

STACK=sensitive
SERVICE=home-assistant
CONFIG_DIR=""
PROOF_CACHE=""
WRITABLE_ROOT=0
CAP_ADD=""
WAIT_TIMEOUT="${WAIT_TIMEOUT:-300}"

while (($#)); do
  case "$1" in
    --stack)       STACK="${2:?--stack needs a value}"; shift 2 ;;
    --service)     SERVICE="${2:?--service needs a value}"; shift 2 ;;
    --config-dir)  CONFIG_DIR="${2:?--config-dir needs a value}"; shift 2 ;;
    --proof-cache) PROOF_CACHE="${2:?--proof-cache needs a path}"; shift 2 ;;
    --writable-root) WRITABLE_ROOT=1; shift ;;
    --cap-add)     CAP_ADD="${2?--cap-add needs a list}"; shift 2 ;;
    --compose)     COMPOSE_OVERRIDE="${2:?--compose needs a path}"; shift 2 ;;
    --self-test)   SELF_TEST=1; shift ;;
    -h|--help) sed -n '/^# Usage:/,/^#             --config-dir/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) printf 'unknown argument %s\n' "$1" >&2; exit 2 ;;
  esac
done
CONFIG_DIR="${CONFIG_DIR:-stacks/${STACK}/${SERVICE}}"

# capset LIST: a capability list, comma-separated, normalised to one canonical
# spelling, sorted and de-duplicated. Docker reports CAP_CHOWN where compose
# says CHOWN, depending on the version, so both sides go through this.
capset() {
  tr ',' '\n' <<<"$1" | tr -d ' \t' | tr '[:lower:]' '[:upper:]' \
    | sed 's/^CAP_//' | grep -v '^$' | sort -u | paste -sd, -
}
CAP_ADD="$(capset "${CAP_ADD}")"
COMPOSE="${COMPOSE_OVERRIDE:-stacks/${STACK}/compose.yaml}"

pass() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
fail() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; }
die()  { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

if ((${SELF_TEST:-0})); then
  if ! { command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; }; then
    printf '\033[0;33m  SKIP\033[0m %s\n' "check_hardened_boot.sh --self-test: no docker daemon"
    exit 0
  fi
  img="$(COMPOSE_FILE=stacks/soc/compose.yaml ./scripts/image-for.sh caddy)" \
    || die "could not resolve the SOC caddy image"
  tmp="$(mktemp -d)"
  trap 'rm -rf "${tmp}"' EXIT
  # probe NAME [SED]: a fixture directory holding a compose file for the probe
  # service, edited by SED (a sed script) when one is given.
  probe() {
    mkdir -p "${tmp}/$1/probe"
    cat > "${tmp}/$1/compose.yaml" <<EOF
services:
  probe:
    image: ${img}
    entrypoint: ["sh", "-c", "touch /tmp/ok && exec sleep 600"]
    read_only: true
    tmpfs:
      - /tmp
    cap_drop: [ALL]
    security_opt:
      - no-new-privileges:true
    healthcheck:
      test: ["CMD", "test", "-f", "/tmp/ok"]
      interval: 1s
      timeout: 2s
      retries: 5
    networks: [inner]
networks:
  inner: {}
EOF
    if [[ -n "${2:-}" ]]; then
      cp "${tmp}/$1/compose.yaml" "${tmp}/$1/before"
      sed -i -E "$2" "${tmp}/$1/compose.yaml"
      cmp -s "${tmp}/$1/before" "${tmp}/$1/compose.yaml" \
        && die "fixture $1: the edit changed nothing"
    fi
  }
  probe good
  probe writable 's/read_only: true/read_only: false/'
  probe caps 's/cap_drop: \[ALL\]/cap_drop: [NET_RAW]/'
  probe privs 's/no-new-privileges:true/apparmor:unconfined/'
  probe privsfalse 's/no-new-privileges:true/no-new-privileges:false/'
  probe unhealthy 's/"test", "-f", "\/tmp\/ok"/"test", "-f", "\/tmp\/never"/'
  probe smoke
  probe added 's/cap_drop: \[ALL\]/cap_drop: [ALL]\n    cap_add: [NET_BIND_SERVICE]/'
  cp -R "${tmp}/added" "${tmp}/unlisted"
  cp -R "${tmp}/good" "${tmp}/stale"
  probe privileged 's/read_only: true/read_only: true\n    privileged: true/'
  printf '#!/usr/bin/env bash\nexit 1\n' > "${tmp}/smoke/probe/smoke.sh"
  # run NAME ARGS...: this script over fixture NAME, its exit status kept.
  run() {
    local name="$1" rc=0
    shift
    WAIT_TIMEOUT=30 "$0" --service probe --compose "${tmp}/${name}/compose.yaml" \
      --config-dir "${tmp}/${name}/probe" "$@" > "${tmp}/${name}.out" 2>&1 || rc=$?
    echo "${rc}" > "${tmp}/${name}.rc"
  }
  run good --proof-cache "${tmp}/proofs" &
  run added --cap-add net_bind_service &
  run stale --cap-add NET_BIND_SERVICE &
  for f in writable caps privs privsfalse unhealthy smoke unlisted privileged; do
    run "${f}" &
  done
  wait
  # The same writable fixture, waived; then a kept capability, waived the same
  # way. Copies, so each run has an output file of its own.
  cp -R "${tmp}/writable" "${tmp}/waived"
  cp -R "${tmp}/caps" "${tmp}/waivedcaps"
  run waived --writable-root &
  run waivedcaps --writable-root &
  wait
  # Only after the good boot wrote its proof: the same inputs must not boot.
  cp "${tmp}/good.out" "${tmp}/first.out" && cp "${tmp}/good.rc" "${tmp}/first.rc"
  run good --proof-cache "${tmp}/proofs"
  mv "${tmp}/good.out" "${tmp}/cached.out" && mv "${tmp}/good.rc" "${tmp}/cached.rc"
  st_failed=0
  verdict() { # description name want_rc pattern
    local rc
    rc="$(cat "${tmp}/$2.rc")"
    if [[ "${rc}" == "$3" ]] && grep -qE "$4" "${tmp}/$2.out"; then
      pass "$1"
    else
      printf '\033[0;31m  FAIL\033[0m %s (exit %s; output:)\n' "$1" "${rc}"
      sed 's/^/        /' "${tmp}/$2.out" | tail -8
      st_failed=1
    fi
  }
  verdict "a hardened, healthy probe passes" first 0 'PASS.*ran read-only, CapDrop=ALL, CapAdd=none, no-new-privileges'
  verdict "the same inputs pass from the proof cache without a boot" cached 0 'PASS.*with exactly these inputs before'
  verdict "a writable root fails" writable 1 'FAIL.*root filesystem is not read-only'
  verdict "a writable root passes with --writable-root" waived 0 'PASS.*root left writable by --writable-root'
  verdict "--writable-root still fails a kept capability" waivedcaps 1 'FAIL.*capabilities are not all dropped'
  verdict "a kept capability fails" caps 1 'FAIL.*capabilities are not all dropped'
  verdict "no-new-privileges unset fails" privs 1 'FAIL.*no-new-privileges is not set'
  verdict "no-new-privileges:false fails" privsfalse 1 'FAIL.*no-new-privileges is not set'
  verdict "a healthcheck that never passes fails" unhealthy 1 'FAIL.*not healthy within'
  verdict "a smoke.sh that exits 1 fails" smoke 1 'FAIL.*smoke.sh failed'
  verdict "a cap_add named by --cap-add passes and is named" added 0 'PASS.*CapDrop=ALL, CapAdd=NET_BIND_SERVICE,'
  verdict "a cap_add that --cap-add does not name fails" unlisted 1 'FAIL.*adds NET_BIND_SERVICE, which --cap-add does not name'
  verdict "a --cap-add entry the container does not hold fails" stale 1 'FAIL.*--cap-add names NET_BIND_SERVICE, which the container does not add'
  verdict "a privileged container fails" privileged 1 'FAIL.*runs privileged'
  exit "${st_failed}"
fi

[[ -f "${COMPOSE}" ]] || die "no ${COMPOSE}"
command -v docker >/dev/null 2>&1 || die "no docker — this check boots a container and cannot run without one"
docker info >/dev/null 2>&1 || die "docker is installed but the daemon is not answering"

WORK="$(mktemp -d)"
# Until cleanup() replaces it below: a die before the boot must not leave the
# stand-in CA key behind.
trap 'rm -rf "${WORK}"' EXIT
PROJECT="hardened-boot-${SERVICE}-$$"
ENV_FILE="${WORK}/.env"
OVERRIDE="${WORK}/internal.yaml"

"${REPO_ROOT}/scripts/seed-validation-env.sh" "${ENV_FILE}" "${STACK}" \
  || die "could not seed a validation .env for ${STACK}"

compose() {
  docker compose --project-name "${PROJECT}" --env-file "${ENV_FILE}" \
    -f "${COMPOSE}" -f "${OVERRIDE}" "$@"
}

# Every network the service joins becomes internal: no route off the host.
networks="$(docker compose --env-file "${ENV_FILE}" -f "${COMPOSE}" config --format json \
  | python3 -c '
import json, sys
svc = json.load(sys.stdin)["services"].get(sys.argv[1])
if svc is None:
    sys.exit("no service " + sys.argv[1])
print("\n".join(svc.get("networks") or {}))
' "${SERVICE}")" || die "${SERVICE} is not a service in ${COMPOSE}"
{
  printf 'networks:\n'
  while read -r n; do
    [[ -n "$n" ]] && printf '  %s:\n    internal: true\n' "$n"
  done <<<"${networks}"
} > "${OVERRIDE}"

# Rendered files the service mounts, which a CI checkout does not have. Docker
# makes a directory at a missing bind source, so Home Assistant booted with a
# directory for REQUESTS_CA_BUNDLE and every SSL context failed (#764, #932's
# first CI run). The trust bundles need no secret, so the real renderer writes
# them into this run's scratch directory, and the override points the mount
# there by target, which is how compose merges a service's volumes. A missing
# rendered file with no secret-free producer stops the boot rather than letting
# Docker substitute a directory.
missing="$(docker compose --env-file "${ENV_FILE}" -f "${COMPOSE}" config --format json \
  | python3 -c '
import json, os, sys
svc = json.load(sys.stdin)["services"][sys.argv[1]]
for v in svc.get("volumes") or []:
    src = v.get("source") or ""
    if v.get("type") == "bind" and "/.rendered/" in src and not os.path.exists(src):
        print(os.path.basename(src) + " " + v["target"])
' "${SERVICE}")" || die "could not read ${SERVICE}'s mounts"
if [[ -n "${missing}" ]]; then
  # glance-ca.pem is the tier CA plus the estate's, and the tier CA lives only
  # on trinity (certificates/ is gitignored). A boot proves the container
  # starts under its hardening with a CA file where it expects one, not that
  # it trusts the right one, so a throwaway CA stands in for the tier's here.
  # It is made in this run's scratch directory and never leaves it.
  tier_ca="${REPO_ROOT}/certificates/tier-ca.pem"
  if [[ ! -s "${tier_ca}" ]]; then
    tier_ca="${WORK}/stand-in-tier-ca.pem"
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 1 \
      -subj "/CN=check_hardened_boot stand-in tier CA" \
      -keyout "${WORK}/stand-in-tier-ca.key" -out "${tier_ca}" >/dev/null 2>&1 \
      || die "could not make a stand-in tier CA for the boot"
  fi
  TIER_CA="${tier_ca}" "${REPO_ROOT}/scripts/render-trust-bundles.sh" "${WORK}/rendered" >/dev/null \
    || die "could not write the trust bundles for the boot"
  printf 'services:\n  %s:\n    volumes:\n' "${SERVICE}" >> "${OVERRIDE}"
  while read -r name target; do
    [[ -f "${WORK}/rendered/${name}" ]] \
      || die "${SERVICE} mounts rendered ${name}, which is missing here and has no secret-free producer for this check"
    printf '      - type: bind\n        source: %s\n        target: %s\n        read_only: true\n' \
      "${WORK}/rendered/${name}" "${target}" >> "${OVERRIDE}"
  done <<<"${missing}"
fi

# Certificates and keys the service mounts from a gitignored directory, which a
# CI checkout does not have either: the SOC caddy serves the Wazuh generator's
# dashboard leaf and verifies against its root (#1139), and the generator only
# ever runs on odin. Docker would make a directory at each, and Caddy then
# crash-loops on "read /etc/caddy/tls/cert.pem: is a directory". One throwaway
# pair, a day long and unrelated to any CA this estate runs, stands in for all
# of them: a source whose name says key gets the key, anything else the
# certificate, so a `tls cert key` pair always matches. It proves the paths and
# that the service boots on PEMs of that shape, not the real leaf — the same
# claim scripts/check_caddyfile.sh makes with its own throwaway pair.
pems="$(docker compose --env-file "${ENV_FILE}" -f "${COMPOSE}" config --format json \
  | python3 -c '
import json, os, sys
svc = json.load(sys.stdin)["services"][sys.argv[1]]
for v in svc.get("volumes") or []:
    src = v.get("source") or ""
    if (v.get("type") == "bind" and src.endswith(".pem")
            and "/.rendered/" not in src and not os.path.exists(src)):
        kind = "key" if "key" in os.path.basename(src) else "cert"
        print(kind + " " + v["target"])
' "${SERVICE}")" || die "could not read ${SERVICE}'s mounts"
if [[ -n "${pems}" ]]; then
  mkdir -p "${WORK}/pem"
  openssl req -x509 -newkey rsa:2048 -nodes -days 1 \
    -subj '/CN=hardened-boot' \
    -keyout "${WORK}/pem/key.pem" -out "${WORK}/pem/cert.pem" >/dev/null 2>&1 \
    || die "could not generate a throwaway certificate for the boot"
  # World-readable on purpose: the service may run as any uid, and the real
  # files' 0400 ownership is odin's to get right, not this check's.
  chmod 755 "${WORK}/pem" && chmod 644 "${WORK}/pem"/*.pem
  grep -q '^services:' "${OVERRIDE}" \
    || printf 'services:\n  %s:\n    volumes:\n' "${SERVICE}" >> "${OVERRIDE}"
  while read -r kind target; do
    printf '      - type: bind\n        source: %s\n        target: %s\n        read_only: true\n' \
      "${WORK}/pem/${kind}.pem" "${target}" >> "${OVERRIDE}"
  done <<<"${pems}"
fi

# The proof key. `--no-path-resolution` keeps the checkout's absolute path out
# of it, so a runner and a laptop agree on the same inputs. `--no-interpolate`
# is deliberately NOT used: the digest arrives through the image line either
# way, and the seeded values are fixed.
key="$( {
  docker compose --env-file "${ENV_FILE}" -f "${COMPOSE}" config \
    --no-path-resolution --format json \
    | python3 -c 'import json, sys; print(json.dumps(json.load(sys.stdin)["services"][sys.argv[1]], sort_keys=True))' "${SERVICE}"
  if [[ -d "${CONFIG_DIR}" ]]; then
    find "${CONFIG_DIR}" -type f -print0 | sort -z | xargs -0 sha256sum
  fi
  # Every tracked file the service bind-mounts, wherever it sits. CONFIG_DIR
  # covers the usual layout, but the SOC caddy mounts stacks/soc/Caddyfile,
  # which is outside it, so a Caddyfile-only edit reused the old proof and
  # never booted. Hashed by path relative to the checkout, for the same
  # reason as --no-path-resolution above.
  docker compose --env-file "${ENV_FILE}" -f "${COMPOSE}" config --format json \
    | python3 -c '
import hashlib, json, os, sys
root = os.path.realpath(sys.argv[2])
svc = json.load(sys.stdin)["services"][sys.argv[1]]
for v in sorted(svc.get("volumes") or [], key=lambda v: v.get("source") or ""):
    src = v.get("source") or ""
    if v.get("type") != "bind" or not os.path.isfile(src):
        continue
    real = os.path.realpath(src)
    if real.startswith(root + os.sep):
        with open(real, "rb") as f:
            print(hashlib.sha256(f.read()).hexdigest(), os.path.relpath(real, root))
' "${SERVICE}" "${REPO_ROOT}"
  sha256sum "${BASH_SOURCE[0]}" | cut -d' ' -f1
  # The trust bundles written above are mounted but sit outside the checkout,
  # so the bind-file hash cannot see them. What decides their shape is the
  # renderer and the estate CA it appends; a change to either must boot again.
  if [[ -n "${missing}" ]]; then
    (cd "${REPO_ROOT}" && sha256sum scripts/render-trust-bundles.sh stacks/observability/alloy/ingest-ca.pem)
  fi
} | sha256sum | cut -d' ' -f1)"
proof="${STACK}/${SERVICE} ${key}"
((WRITABLE_ROOT)) && proof="${proof} writable-root"
[[ -n "${CAP_ADD}" ]] && proof="${proof} cap-add=${CAP_ADD}"

if [[ -n "${PROOF_CACHE}" && -f "${PROOF_CACHE}" ]] && grep -qxF "${proof}" "${PROOF_CACHE}"; then
  pass "${STACK}/${SERVICE}: booted hardened and healthy with exactly these inputs before (proof ${key:0:12})"
  rm -rf "${WORK}"
  exit 0
fi

# shellcheck disable=SC2317,SC2329  # reached through the EXIT trap; 0.11 moved this from SC2317 to SC2329
cleanup() {
  local rc=$?
  if ((rc != 0)); then
    printf '\n-- last 60 lines from %s --\n' "${SERVICE}"
    compose logs --no-color --tail 60 "${SERVICE}" 2>&1 | sed 's/^/   /'
  fi
  compose down -v --remove-orphans >/dev/null 2>&1
  rm -rf "${WORK}"
  exit "$rc"
}
trap cleanup EXIT

printf '== %s/%s: booting under its compose hardening, network internal\n' "${STACK}" "${SERVICE}"
start=${SECONDS}
if ! compose up --detach --no-deps --wait --wait-timeout "${WAIT_TIMEOUT}" "${SERVICE}"; then
  fail "${STACK}/${SERVICE}: not healthy within ${WAIT_TIMEOUT}s"
  exit 1
fi
pass "${STACK}/${SERVICE}: healthy after $((SECONDS - start))s"

cid="$(compose ps -q "${SERVICE}")"
[[ -n "${cid}" ]] || { fail "${STACK}/${SERVICE}: no container id after a healthy boot"; exit 1; }

# The hardening the proof is about, read from the running container rather than
# from the file that asked for it.
bad=0
ro="$(docker inspect -f '{{.HostConfig.ReadonlyRootfs}}' "${cid}")"
caps="$(docker inspect -f '{{join .HostConfig.CapDrop ","}}' "${cid}")"
secopt="$(docker inspect -f '{{join .HostConfig.SecurityOpt ","}}' "${cid}")"
added="$(capset "$(docker inspect -f '{{join .HostConfig.CapAdd ","}}' "${cid}")")"
privileged="$(docker inspect -f '{{.HostConfig.Privileged}}' "${cid}")"
if ((WRITABLE_ROOT)); then
  ro_note="root left writable by --writable-root (ReadonlyRootfs=${ro})"
else
  ro_note="ran read-only"
  [[ "${ro}" == true ]] || { fail "root filesystem is not read-only (ReadonlyRootfs=${ro})"; bad=1; }
fi
[[ ",${caps}," == *,ALL,* ]] || { fail "capabilities are not all dropped (CapDrop=${caps:-none})"; bad=1; }
[[ "${privileged}" == false ]] || { fail "runs privileged (Privileged=${privileged}), which ignores cap_drop"; bad=1; }
# CapAdd against --cap-add, both ways. comm needs one per line, sorted.
while read -r c; do
  [[ -n "$c" ]] && { fail "adds ${c}, which --cap-add does not name (CapAdd=${added})"; bad=1; }
done < <(comm -23 <(tr ',' '\n' <<<"${added}") <(tr ',' '\n' <<<"${CAP_ADD}"))
while read -r c; do
  [[ -n "$c" ]] && { fail "--cap-add names ${c}, which the container does not add (CapAdd=${added:-none})"; bad=1; }
done < <(comm -13 <(tr ',' '\n' <<<"${added}") <(tr ',' '\n' <<<"${CAP_ADD}"))
# By value, not by substring: `no-new-privileges:false` names the option and
# turns it off. check_compose_health.py reads the file the same way.
nnp=0
IFS=',' read -ra opts <<<"${secopt}"
for opt in "${opts[@]}"; do
  case "${opt}" in
    no-new-privileges | no-new-privileges:true | no-new-privileges=true) nnp=1 ;;
  esac
done
((nnp)) || { fail "no-new-privileges is not set (SecurityOpt=${secopt:-none})"; bad=1; }
((bad)) && exit 1
pass "${STACK}/${SERVICE}: ${ro_note}, CapDrop=ALL, CapAdd=${added:-none}, no-new-privileges"

if [[ -f "${CONFIG_DIR}/smoke.sh" ]]; then
  if ! bash "${CONFIG_DIR}/smoke.sh" "${cid}"; then
    fail "${STACK}/${SERVICE}: healthy, but ${CONFIG_DIR}/smoke.sh failed"
    exit 1
  fi
  pass "${STACK}/${SERVICE}: ${CONFIG_DIR}/smoke.sh passed"
fi

if [[ -n "${PROOF_CACHE}" ]]; then
  mkdir -p "$(dirname "${PROOF_CACHE}")"
  printf '%s\n' "${proof}" >> "${PROOF_CACHE}"
fi
exit 0
