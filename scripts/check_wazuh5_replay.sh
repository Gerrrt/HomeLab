#!/usr/bin/env bash
#
# Replay the lab's Wazuh 5.0 detections in a throwaway indexer (ADR-0219).
#
# On 4.14 the rules were a file, and check_detection_config.sh replayed each
# case through wazuh-analysisd in the manager image. On 5.0 a rule is a Sigma
# document in the indexer, and logtest runs there (scripts/wazuh5_ruleset.py).
# So this starts soc's own pinned indexer image alone, with no network but its
# own and nothing kept, mints it a CA and leaves with soc's vendored cert tool
# (the same scripts/wazuh5-certs-mint.sh the certs profile runs), and runs
# `wazuh5_ruleset.py load` against it: the files in stacks/soc/wazuh/ruleset
# go into the draft space, every case in tests/ is replayed, and the run fails
# unless every one passes. That is the ruleset odin runs, proved on the image
# odin runs.
#
# The passwords are made here, for this container only, and never printed.
# The indexer listens on loopback only, with no network at all: every call is
# curl inside the container (wazuh5_ruleset.py's transport), and a loopback
# node skips OpenSearch's production bootstrap checks, so neither an unlimited
# memlock nor 65536 open files is asked of the runner. A heap that may swap
# changes nothing a replay measures, and the disk watermarks are off: on a
# runner's shared disk OpenSearch blocks index creation at 90% used, which
# says nothing about the rules.
#
# Offline, the Content Manager cannot reach Wazuh's CTI and falls back to the
# standard ruleset the image ships; the load waits until the engine has that
# space, since the standard integrations are what each case is normalized
# through first.
#
# It skips, and says so, on a host without the memory free: the indexer's
# whole limit and 2 GiB for everything else. On 2026-12-30 `prometheus`, with
# 7 GiB in all, ran out and the kernel killed a 3 GB java.
#
# Usage: scripts/check_wazuh5_replay.sh [--skips-file PATH] [--ruleset DIR]
#        scripts/check_wazuh5_replay.sh --room N
#   --ruleset     replay this ruleset rather than stacks/soc/wazuh/ruleset (for
#                 check_detection_config.sh's --root); the image still comes
#                 from this checkout
#   --skips-file  append the reason when docker is unreachable or memory is
#                 short, as the other docker-backed checks do, so
#                 require-no-skip.sh can fail it
#   --room N      boot nothing: exit 0 if N replays at once would fit, or print
#                 why not and exit 1. For a caller that starts several, since
#                 each would otherwise count the same free memory as its own
#   HL_MEMINFO    read this instead of /proc/meminfo, for the self-test
#   KEEP=1        leave the indexer running and its work directory in place,
#                 to debug a failing case with `wazuh5_ruleset.py replay
#                 --container <name>`; remove both by hand afterwards
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKIPS_FILE=""
RULESET="${REPO_ROOT}/stacks/soc/wazuh/ruleset"
INDEXER_MIB=3584  # the container's --memory
RESERVE_MIB=2048  # left for the host and for whatever runs beside this
ROOM=""
while (($#)); do
  case "$1" in
    --skips-file) SKIPS_FILE="${2:?--skips-file needs a path}"; shift 2 ;;
    --ruleset) RULESET="${2:?--ruleset needs a directory}"; shift 2 ;;
    --room) ROOM="${2:?--room needs a number}"; shift 2 ;;
    *) echo "usage: $0 [--skips-file PATH] [--ruleset DIR] | --room N" >&2; exit 2 ;;
  esac
done

pass() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
fail() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; exit 1; }
skip() {
  printf '\033[0;33m  SKIP\033[0m %s\n' "$*"
  [[ -n "${SKIPS_FILE}" ]] && printf 'check_wazuh5_replay: %s\n' "$*" >> "${SKIPS_FILE}"
  exit 0
}

# room_for N: whether N replays fit, printing why not. A host with no
# MemAvailable to read (a Mac, whose Docker is a VM) is let through.
room_for() {
  local need=$(($1 * INDEXER_MIB + RESERVE_MIB)) free
  free="$(awk '$1 == "MemAvailable:" { print int($2 / 1024) }' "${HL_MEMINFO:-/proc/meminfo}" 2>/dev/null)"
  [[ -z "${free}" ]] || ((free >= need)) && return 0
  echo "not enough free memory for the Wazuh 5.0 replay: ${free} MiB available, ${need} MiB needed"
  return 1
}
if [[ -n "${ROOM}" ]]; then
  [[ "${ROOM}" =~ ^[1-9][0-9]*$ ]] || { echo "--room needs a number, got '${ROOM}'" >&2; exit 2; }
  room_for "${ROOM}"
  exit
fi

docker info >/dev/null 2>&1 || skip "docker is not reachable: the Wazuh 5.0 replay did not run"
short="$(room_for 1)" || skip "${short}"
image="$(COMPOSE_FILE="${REPO_ROOT}/stacks/soc/compose.yaml" "${REPO_ROOT}/scripts/image-for.sh" wazuh.indexer)" \
  && [[ -n "${image}" ]] || fail "could not resolve wazuh.indexer's image from stacks/soc/compose.yaml"

name="hl-wazuh5-replay-$$"
work="$(mktemp -d)"
cleanup() {
  docker rm -f "${name}" >/dev/null 2>&1
  # The minted files are root's; remove them as root, in the same image.
  docker run --rm --network none --entrypoint rm -v "${work}:/w" "${image}" -rf /w/certs /w/ca >/dev/null 2>&1
  rm -rf "${work}"
}
if [[ -n "${KEEP:-}" ]]; then
  echo "KEEP: leaving ${name} running and ${work} in place" >&2
else
  trap cleanup EXIT
fi
mkdir -p "${work}/certs" "${work}/ca" "${work}/config"

# The indexer is the only node: logtest and the Content Manager run in it.
printf 'nodes:\n  indexer:\n    - name: wazuh.indexer\n      dns: "wazuh.indexer"\n' > "${work}/config/certs.yml"
if ! out="$(docker run --rm --network none --user 0 --entrypoint bash \
      -v "${REPO_ROOT}/stacks/soc/wazuh/certs-tool:/certs-tool:ro" \
      -v "${REPO_ROOT}/scripts/wazuh5-certs-mint.sh:/mint.sh:ro" \
      -v "${work}/config:/config:ro" -v "${work}/certs:/certificates" -v "${work}/ca:/ca" \
      "${image}" /mint.sh 2>&1)"; then
  printf '%s\n' "${out}" | tail -20 | sed 's/^/        /'
  fail "could not mint certificates with soc's vendored cert tool"
fi

# Wazuh 5.0's password rule: 12 to 64 characters, every class, and no '!'.
password() { python3 -c 'import secrets,string; a=string.ascii_letters+string.digits; print("".join(secrets.choice(a) for _ in range(24))+"aZ7.")'; }
umask 077
{
  echo "WAZUH_INDEXER_ADMIN_PASSWORD=$(password)"
  echo "WAZUH_INDEXER_KIBANASERVER_PASSWORD=$(password)"
  echo "WAZUH_INDEXER_MANAGER_PASSWORD=$(password)"
} > "${work}/indexer.env"
chmod 0644 "${work}/indexer.env"  # read by the container's root, in a 0700 directory
umask 022

c=/usr/share/wazuh-indexer/config/certs
if ! docker run -d --name "${name}" --hostname wazuh.indexer --network none \
    --memory "${INDEXER_MIB}m" --memory-swap "${INDEXER_MIB}m" \
    -e OPENSEARCH_JAVA_OPTS="-Xms2g -Xmx2g" -e bootstrap.memory_lock=false \
    -e network.host=127.0.0.1 -e node.name=wazuh.indexer \
    -e cluster.initial_cluster_manager_nodes=wazuh.indexer -e discovery.seed_hosts=wazuh.indexer \
    -e node.max_local_storage_nodes=1 -e plugins.security.allow_default_init_securityindex=true \
    -e cluster.routing.allocation.disk.threshold_enabled=false \
    -e NODES_DN="CN=wazuh.indexer,OU=Wazuh,O=Wazuh,L=California,C=US" \
    -v "${work}/indexer.env:/run/secrets/wazuh-credentials:ro" \
    -v "${work}/certs/root-ca.pem:${c}/root-ca.pem:ro" \
    -v "${work}/certs/wazuh.indexer.pem:${c}/indexer.pem:ro" \
    -v "${work}/certs/wazuh.indexer-key.pem:${c}/indexer-key.pem:ro" \
    -v "${work}/certs/admin.pem:${c}/admin.pem:ro" \
    -v "${work}/certs/admin-key.pem:${c}/admin-key.pem:ro" \
    "${image}" >/dev/null; then
  fail "the indexer did not start (${image%%@*})"
fi

# What the indexer said, for a failure that is not a case's own: cleanup removes
# the container, so what is not printed here is gone. The Content Manager's
# lines, warnings and errors come without those it writes per document and per
# index, a message at most five times (a space loads more than once, and which
# load is missing is the point) and a stack trace cut to its first lines; then
# the log's end as it stands; then the engine's own log, which `docker logs` lacks. CI
# logs are public, so a line holding one of the passwords above is dropped.
indexer_log() {
  local log="${work}/indexer.log" engine="${work}/engine.log"
  docker logs "${name}" > "${log}" 2>&1
  docker cp "${name}:/var/log/wazuh-indexer/wazuh-engine.log" "${engine}" >/dev/null 2>&1 \
    || echo "(could not be read)" > "${engine}"
  {
    docker inspect -f 'container: {{.State.Status}}, exit code {{.State.ExitCode}}, OOM-killed {{.State.OOMKilled}}' "${name}" 2>&1
    echo "--- indexer: Content Manager, warnings and errors"
    awk '
      /^\[[0-9]/ {
        key = $0; sub(/^\[[^]]*\]/, "", key)
        keep = /\]\[(WARN|ERROR|FATAL) *\]/ || /\]\[c\.w\./
        if (/AbstractTransportCreateAction|space\(s\) \[draft\]|AliasedIndex|StreamIndex/) keep = 0
        if (keep && ++seen[key] > 5) keep = 0
        trace = 0
      }
      keep && trace++ < 6
    ' "${log}" | tail -n 60
    echo "--- indexer: last lines"
    tail -n 20 "${log}"
    echo "--- engine: last lines"
    tail -n 20 "${engine}"
  } | grep -vFf <(cut -d= -f2- "${work}/indexer.env") | cut -c1-400 | sed 's/^/        /'
}

# Up when the security plugin answers, then the Content Manager's spaces exist.
up=0
for _ in $(seq 1 120); do
  health=$(docker exec "${name}" curl -fks https://localhost:9200/_plugins/_security/health 2>/dev/null || true)
  if [[ "${health}" == *'"status":"UP"'* ]]; then
    up=1; break
  fi
  [[ "$(docker inspect -f '{{.State.Running}}' "${name}" 2>/dev/null || true)" == true ]] || break
  sleep 5
done
if ((!up)); then
  indexer_log
  fail "the indexer never became healthy (${image%%@*})"
fi

ready=0
for _ in $(seq 1 90); do
  if [[ "$(docker logs "${name}" 2>&1 || true)" == *"Engine load for standard space completed"* ]]; then
    ready=1; break
  fi
  sleep 5
done
if ((!ready)); then
  indexer_log
  fail "the indexer never handed its standard ruleset to the engine (7.5 minutes)"
fi

if out="$(python3 "${REPO_ROOT}/scripts/wazuh5_ruleset.py" load --container "${name}" --ruleset "${RULESET}" 2>&1)"; then
  pass "Wazuh 5.0 ruleset replayed on ${image%%@*}: $(grep -c '^ok ' <<<"${out}") cases passed"
else
  printf '%s\n' "${out}" | grep -E 'FAIL|Failed|error' | head -40 | sed 's/^/        /'
  # A case that failed was replayed, so the log has nothing to add.
  grep -qE '^FAIL [0-9]+ cases? failed' <<<"${out}" || indexer_log
  fail "a Wazuh 5.0 replay case failed, or the ruleset did not load (${image%%@*})"
fi
