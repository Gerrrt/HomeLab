#!/usr/bin/env bash
#
# Prove that the decoy's typed secrets are blanked before its events leave the
# host (ADR-0187, F1007 of the 2026-12-21 audit).
#
# OpenCanary records what a visitor typed, and a person who mistakes a decoy
# for the real service types a real password. docker.alloy's opencanary
# stage.match blanks those values before the line is shipped to Loki. Its
# regexes are case-sensitive and key on OpenCanary's field names, which differ
# by module: FTP, telnet, SSH, HTTP and MySQL write "PASSWORD", MSSQL's SQL
# login writes "Password", and VNC writes "VNC Client Response" (a DES
# response that, with the logged challenge, is crackable offline) and
# "VNC Password". Nothing showed the MSSQL and VNC fields getting through
# until the audit read the pinned OpenCanary's source.
#
# This boots the pinned Alloy with no network, loading only that stage.match
# block, extracted from docker.alloy, between a file source and loki.echo. It
# feeds one event per secret-carrying field, shaped as the pinned OpenCanary
# writes it (keys sorted, ": " separators). Each event carries a SENTINEL
# where the secret goes and a case marker that must survive. When every
# marker has been echoed, no sentinel may be in Alloy's log. "Absent" therefore
# means blanked, not slow.
#
# A new decoy module that logs a secret under a new key needs a case here and
# a stage in docker.alloy; one without the other fails.
#
# Usage: scripts/check_decoy_redaction.sh [--skips-file PATH] [--alloy-file PATH]
#   --alloy-file  test a different docker.alloy (used to check that this check
#                 fails when the redaction is reverted)

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ALLOY_FILE="${REPO_ROOT}/stacks/observability/alloy/docker.alloy"
SKIPS_FILE=""

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
info() { printf '\033[0;34m--\033[0m %s\n' "$*"; }
pass() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
fail() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; FAILED=1; }

while (($#)); do
  case "$1" in
    --skips-file) SKIPS_FILE="${2:?--skips-file needs a path}"; shift ;;
    --alloy-file) ALLOY_FILE="${2:?--alloy-file needs a path}"; shift ;;
    *) die "unknown argument: $1" ;;
  esac
  shift
done
[[ -f "${ALLOY_FILE}" ]] || die "no such file: ${ALLOY_FILE}"

# Same skips contract as the other docker-backed checks (#68): no daemon is a
# recorded skip, never a pass. CI runs this under require-no-skip.sh.
if ! { command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; }; then
  msg="no docker daemon — decoy redaction not exercised"
  printf '\033[0;33m  SKIP\033[0m %s\n' "${msg}"
  [[ -n "${SKIPS_FILE}" ]] && printf '%s\n' "${msg}" >> "${SKIPS_FILE}"
  exit 0
fi

ALLOY_IMAGE="$("${REPO_ROOT}/scripts/image-for.sh" alloy)"

TAG="decoycheck-$$"
WORK="$(mktemp -d)"
# shellcheck disable=SC2317,SC2329  # reached through the EXIT trap
cleanup() {
  docker rm -f "${TAG}" >/dev/null 2>&1 || true
  rm -rf "${WORK}" 2>/dev/null || true
}
trap cleanup EXIT
mkdir -p "${WORK}/alloy" "${WORK}/fixtures"

# The opencanary stage.match block, by brace matching, asserted to be there
# exactly once. The config under test is that block and nothing else.
python3 - "${ALLOY_FILE}" "${WORK}/alloy/config.alloy" <<'EXTRACT'
import sys
src, dst = sys.argv[1:]
text = open(src, encoding="utf-8").read()
needle = 'selector = `{service_name="opencanary"}`'
if text.count(needle) != 1:
    sys.exit(f"the opencanary selector is not in {src} exactly once: nothing to test")
start = text.rfind("stage.match {", 0, text.index(needle))
if start < 0:
    sys.exit("no stage.match opens before the opencanary selector")
depth, end, in_raw = 0, None, False
for i in range(start, len(text)):
    c = text[i]
    if c == "`":
        in_raw = not in_raw
    elif not in_raw and c == "{":
        depth += 1
    elif not in_raw and c == "}":
        depth -= 1
        if depth == 0:
            end = i + 1
            break
if end is None:
    sys.exit("the opencanary stage.match never closes")
block = text[start:end]
open(dst, "w", encoding="utf-8").write(f"""\
loki.source.file "fixtures" {{
\ttargets    = [{{"__path__" = "/fixtures/events.log", "service_name" = "opencanary"}}]
\tforward_to = [loki.process.decoy.receiver]
}}

loki.process "decoy" {{
\tforward_to = [loki.echo.out.receiver]

{block}
}}

loki.echo "out" {{ }}
""")
EXTRACT

# One event per field that carries a secret. Each line is the pinned
# OpenCanary's shape; MARK-<case> must arrive, SENTINEL-<case> must not.
python3 - "${WORK}/fixtures/events.log" <<'FIXTURES'
import json, sys
def event(case, logtype, port, logdata):
    return {"dst_host": "10.0.99.25", "dst_port": port,
            "local_time": "2026-12-21 12:00:00.000000",
            "local_time_adjusted": "2026-12-21 12:00:00.000000",
            "logdata": logdata, "logtype": logtype, "node_id": f"MARK-{case}",
            "src_host": "10.0.50.20", "src_port": 50000,
            "utc_time": "2026-12-21 12:00:00.000000"}
cases = [
    # FTP, telnet, SSH, HTTP and MySQL all write PASSWORD.
    event("ftp", 2000, 21, {"PASSWORD": "SENTINEL-ftp", "USERNAME": "admin"}),
    # A quote inside the value is escaped, and the regex must step over it.
    event("escaped", 2000, 21, {"PASSWORD": 'a"b\\SENTINEL-escaped', "USERNAME": "admin"}),
    # MSSQL's SQL-auth login: the decoded password, under mixed-case keys.
    event("mssql", 9001, 1433, {"AppName": "sqlcmd", "CltIntName": "ODBC",
                                "Database": "", "HostName": "ws", "Language": "",
                                "Password": "SENTINEL-mssql", "ServerName": "db",
                                "UserName": "sa"}),
    # VNC: the challenge is harmless alone; the response cracks with it, and
    # VNC Password is the typed password when it is a common one.
    event("vnc", 12001, 5900, {"VNC Client Response": "SENTINEL-vncresponse",
                               "VNC Password": "SENTINEL-vncpassword",
                               "VNC Server Challenge": "00112233445566778899aabbccddeeff"}),
    # Redis AUTH and HELLO arguments; OpenCanary sorts ARGS before CMD.
    event("redis", 17001, 6379, {"ARGS": "SENTINEL-redis", "CMD": "AUTH"}),
    event("hello", 17001, 6379, {"ARGS": "3 AUTH default SENTINEL-hello", "CMD": "HELLO"}),
    # An NTLM response, a crackable hash.
    event("ntlm", 3001, 80, {"NTLM": "SENTINEL-ntlm", "USERNAME": "admin"}),
]
with open(sys.argv[1], "w", encoding="utf-8") as f:
    for e in cases:
        f.write(json.dumps(e, sort_keys=True) + "\n")
FIXTURES
CASES=(ftp escaped mssql vnc redis hello ntlm)
SENTINELS=(ftp escaped mssql vncresponse vncpassword redis hello ntlm)
chmod -R a+rX "${WORK}"

info "booting the pinned Alloy on the opencanary block of ${ALLOY_FILE#"${REPO_ROOT}"/}"
# homelab.logs=off keeps production Alloy, if it runs on this daemon, from
# shipping this container's output, which echoes the fixtures.
docker run -d --name "${TAG}" --label homelab.logs=off --network none \
  -v "${WORK}/alloy:/etc/alloy:ro" -v "${WORK}/fixtures:/fixtures:ro" "${ALLOY_IMAGE}" \
  run --disable-reporting --storage.path=/tmp/alloy /etc/alloy >/dev/null

# Wait for every case marker, or for the container to die.
seen=0
for ((i = 0; i < 60; i++)); do
  logs="$(docker logs "${TAG}" 2>&1 || true)"
  seen=0
  for c in "${CASES[@]}"; do
    grep -q "MARK-${c}" <<<"${logs}" && seen=$((seen + 1))
  done
  ((seen == ${#CASES[@]})) && break
  [[ "$(docker inspect -f '{{.State.Running}}' "${TAG}" 2>/dev/null)" == "true" ]] || break
  sleep 1
done

FAILED=0
if ((seen != ${#CASES[@]})); then
  docker logs --tail 30 "${TAG}" 2>&1 | sed 's/^/        /'
  die "only ${seen} of ${#CASES[@]} fixture events came through Alloy: nothing to judge"
fi
pass "all ${#CASES[@]} fixture events reached loki.echo"

for s in "${SENTINELS[@]}"; do
  if grep -q "SENTINEL-${s}" <<<"${logs}"; then
    fail "${s}: the secret reached the shipped line"
    grep "SENTINEL-${s}" <<<"${logs}" | head -1 | cut -c1-300 | sed 's/^/        /'
  else
    pass "${s}: blanked"
  fi
done

# The fields the alert reads must survive the blanking.
for keep in '10.0.50.20' 'UserName' 'USERNAME'; do
  if grep -q -- "${keep}" <<<"${logs}"; then
    pass "kept: ${keep}"
  else
    fail "the blanking also removed ${keep}, which the alert reads"
  fi
done

((FAILED == 0)) || exit 1
