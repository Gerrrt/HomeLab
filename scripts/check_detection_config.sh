#!/usr/bin/env bash
#
# Check the detection and sensor configuration the SOC and the sensor run.
#
# Nothing validated these (#1426). A malformed Wazuh rule, a manager config
# the manager refuses or a Zeek script that does not parse merged green and
# broke only on odin or fenrir, which are exactly the configs a detection
# exercise depends on.
#
# Static, everywhere (python3, no network):
#   - each agent group's stacks/soc/wazuh/manager/shared/*/agent.conf parses
#     as XML (it may hold several top-level elements, so it is read inside a
#     wrapper);
#   - scripts/wazuh5_ruleset.py check: the Wazuh 5.0 Sigma rules in
#     stacks/soc/wazuh/ruleset hold to what the 5.0 rule engine runs as
#     written, every rule has a case that must fire it, and the honey rules
#     watch the account ansible/inventory/group_vars/all.yaml has
#     roles/honey_credentials make (ADR-0188, ADR-0219);
#   - scripts/atomic_plan.py --check: every Atomic Red Team test the catalogue
#     names is vendored unmodified and runnable, and every rule it expects has
#     a replay case (ADR-0189);
#   - scripts/attack_layer.py --check: docs/attack/'s ATT&CK coverage map is
#     the one the rules give (ADR-0190).
#
# In the pinned images, when docker is reachable (SKIP otherwise):
#   - scripts/check_wazuh5_replay.sh (SKIP too where memory is short): every
#     case in the ruleset's tests/ replayed in a throwaway copy of soc's own 5.0 indexer, the rules each
#     event must raise, or that none of ours fires on a near miss;
#   - `zeek --parse-only` in compose.yaml's zeek, with local.zeek and the
#     vendored ja4 mounted as stacks/sensor/compose.yaml mounts them.
#
# Not covered: Velociraptor's init.vql (no offline parser) and the analyst's
# scan0-egress.nft (nft -c needs CAP_NET_ADMIN). The 5.0 manager runs its
# image's own configuration (ADR-0233), so there is no ossec.conf to check.
#
# Usage: scripts/check_detection_config.sh [--skips-file PATH]
#        scripts/check_detection_config.sh --self-test
#   --skips-file  append each SKIP's reason, as the other docker-backed checks
#                 do, so validate.sh counts it and require-no-skip.sh fails it
#   --self-test   run this script over copies of the two config trees, the
#                 real one and each broken one way, and expect the real one
#                 to pass and each copy to fail the check named for it:
#                 agent.conf that is not well-formed, a honey rule watching
#                 another account, a Zeek script that does not parse, and a
#                 replay case its rule no longer satisfies. It needs docker,
#                 as the check does. Only the real tree and the replay
#                 fixture boot an indexer (HL_DETECTION_REPLAY=0 turns the
#                 replay off for the rest): each takes about 3.5 GiB, so
#                 where two do not fit neither boots, and it says SKIP. One
#                 more run is told memory is short, and must count the skip.
#   --root DIR    read stacks/soc/wazuh and stacks/sensor/zeek under DIR
#                 rather than this checkout; for --self-test, which builds
#                 its copies there. Images still come from this checkout.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

SKIPS_FILE=""
ROOT=""
SELF_TEST=0
while (($#)); do
  case "$1" in
    --skips-file) SKIPS_FILE="${2:?--skips-file needs a path}"; shift 2 ;;
    --root) ROOT="${2:?--root needs a directory}"; shift 2 ;;
    --self-test) SELF_TEST=1; shift ;;
    *) printf 'usage: %s [--skips-file PATH] [--root DIR] [--self-test]\n' "$0" >&2; exit 2 ;;
  esac
done
ROOT="${ROOT:-${REPO_ROOT}}"
cd "${ROOT}" || exit 1

FAILED=0
pass() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
fail() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; FAILED=1; }
skip() {
  printf '\033[0;33m  SKIP\033[0m %s\n' "$*"
  [[ -n "${SKIPS_FILE}" ]] && printf '%s\n' "$*" >> "${SKIPS_FILE}"
  return 0
}

WAZUH=stacks/soc/wazuh
RULESET="${WAZUH}/ruleset"
AGENT="${WAZUH}/manager/shared/default/agent.conf"
ZEEK_LOCAL=stacks/sensor/zeek/local.zeek
ZEEK_JA4=stacks/sensor/zeek/ja4

if ((SELF_TEST)); then
  if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
    printf '\033[0;33m  SKIP\033[0m %s\n' "check_detection_config.sh --self-test: no docker daemon"
    exit 0
  fi
  tmp="$(mktemp -d)"
  trap 'rm -rf "${tmp}"' EXIT
  st_failed=0
  # Both indexers boot at once, so room is asked for the two together.
  replay=1
  if ! short="$("${REPO_ROOT}/scripts/check_wazuh5_replay.sh" --room 2)"; then
    replay=0
    printf '\033[0;33m  SKIP\033[0m %s\n' "check_detection_config.sh --self-test: ${short} for two at once"
  fi
  # fixture NAME WANT FILE EDIT [REPLAY]: copy both trees, apply EDIT (a sed script)
  # to FILE in the copy, and start this script over it in the background.
  # WANT is ok for a clean pass, or a pattern its FAIL output must match. The
  # runs go at once because each boots Zeek and two boot an indexer, which one
  # after another would take minutes. REPLAY 1 boots the indexer.
  names=() wants=() dirs=()
  fixture() {
    local name="$1" want="$2" file="$3" edit="$4" replay="${5:-0}" dir="${tmp}/${#dirs[@]}"
    mkdir -p "${dir}/stacks/soc" "${dir}/stacks/sensor"
    cp -R "${REPO_ROOT}/${WAZUH}" "${dir}/stacks/soc/"
    cp -R "${REPO_ROOT}/stacks/sensor/zeek" "${dir}/stacks/sensor/"
    if [[ -n "${file}" ]]; then
      sed -i -E "${edit}" "${dir}/${file}"
      # An edit that matched nothing would test the real tree twice.
      if cmp -s "${REPO_ROOT}/${file}" "${dir}/${file}"; then
        printf '\033[0;31m  FAIL\033[0m %s: the edit changed nothing — the fixture is stale\n' "${name}"
        st_failed=1
        return
      fi
    fi
    names+=("${name}") wants+=("${want}") dirs+=("${dir}")
    # Room was asked for above; asked again here, a sibling's use would count
    # against it. /dev/null has no MemAvailable, which lets it through.
    { HL_MEMINFO=/dev/null HL_DETECTION_REPLAY="${replay}" "$0" --root "${dir}" > "${dir}.out" 2>&1; echo $? > "${dir}.rc"; } &
  }
  fixture "the real configuration passes" ok "" "" "${replay}"
  fixture "an agent.conf that is not well-formed fails" 'not well-formed XML' "${AGENT}" \
    '0,/<\/agent_config>/s//<\/agent_confi>/'
  fixture "a second group's agent.conf that is not well-formed fails" 'linux-members.*not well-formed XML' \
    "${WAZUH}/manager/shared/linux-members/agent.conf" '0,/<\/agent_config>/s//<\/agent_confi>/'
  fixture "a honey rule watching another account fails" 'Wazuh 5.0 ruleset' "${RULESET}/rules/homelab-100120.json" \
    's/\[Vv\]\[Ee\]\[Ee\]\[Aa\]\[Mm\]/[Oo][Tt][Hh][Ee][Rr]/'
  if ((replay)); then
    fixture "a replay case its rule no longer meets fails" 'replay case failed' "${RULESET}/tests/honey-credentials.json" \
      '0,/"expect": "homelab-100120"/s//"expect": "homelab-100121"/' 1
  fi
  # shellcheck disable=SC2016  # sed's own $a (append after the last line), not a shell expansion
  fixture "a Zeek script that does not parse fails" 'zeek --parse-only rejects' "${ZEEK_LOCAL}" \
    '$a event zeek_init( {'
  # A replay that skips for want of memory must reach --skips-file, or CI would
  # pass with nothing replayed. It boots no indexer.
  printf 'MemAvailable:    1048576 kB\n' > "${tmp}/meminfo"
  HL_MEMINFO="${tmp}/meminfo" HL_DETECTION_REPLAY=1 "$0" --skips-file "${tmp}/skips" > "${tmp}/low.out" 2>&1
  low_rc=$?
  if ((low_rc == 0)) && grep -q 'not enough free memory.*1024 MiB available' "${tmp}/skips" 2>/dev/null; then
    pass "a replay skipped for want of memory is counted as skipped"
  else
    printf '\033[0;31m  FAIL\033[0m %s (exit %s; output:)\n' "a replay skipped for want of memory is counted as skipped" "${low_rc}"
    sed 's/^/        /' "${tmp}/low.out" | tail -8
    st_failed=1
  fi
  wait
  for i in "${!dirs[@]}"; do
    rc="$(cat "${dirs[i]}.rc")"
    if [[ "${wants[i]}" == ok ]]; then
      if ((rc == 0)) && ! grep -q 'FAIL' "${dirs[i]}.out"; then
        pass "${names[i]}"; continue
      fi
    elif ((rc != 0)) && grep -qE "${wants[i]}" "${dirs[i]}.out"; then
      pass "${names[i]}"; continue
    fi
    printf '\033[0;31m  FAIL\033[0m %s (exit %s; output:)\n' "${names[i]}" "${rc}"
    sed 's/^/        /' "${dirs[i]}.out" | tail -8
    st_failed=1
  done
  exit "${st_failed}"
fi

# ADR-0190: docs/attack/ is what the rules say, and every technique a rule
# names is a current one. Static and offline; it reads only this checkout.
if out="$(python3 "${REPO_ROOT}/scripts/attack_layer.py" --check 2>&1)"; then
  pass "ATT&CK coverage map matches the rules"
else
  printf '%s\n' "${out}" | tail -20 | sed 's/^/        /'
  fail "ATT&CK coverage map is stale or names an unknown technique (run scripts/attack_layer.py)"
fi

# --- static -----------------------------------------------------------------
if out="$(python3 -I - "${AGENT}" "${WAZUH}"/manager/shared/*/agent.conf 2>&1 <<'PY'
import re, sys, xml.etree.ElementTree as ET
bad = 0
# The default group's is named as well as globbed, so losing it fails.
for f in dict.fromkeys(sys.argv[1:]):
    # agent.conf may have several top-level elements and a leading comment.
    try:
        text = open(f, encoding="utf-8").read()
        ET.fromstring("<wrap>" + re.sub(r"^\s*<\?xml[^>]*\?>", "", text) + "</wrap>")
    except OSError as e:
        print(f"FAIL {e}")
        bad = 1
    except ET.ParseError as e:
        print(f"FAIL {f}: not well-formed XML: {e}")
        bad = 1
sys.exit(bad)
PY
)"; then
  pass "each Wazuh agent.conf parses as XML"
else
  printf '%s\n' "${out}" | sed 's/^/        /'
  fail "Wazuh agent.conf"
fi

# ADR-0189: the atomics catalogue, the vendored tests it names and the replay
# cases for the rules it expects agree. Static; the cases themselves are
# replayed with the others below.
if out="$(python3 "${REPO_ROOT}/scripts/atomic_plan.py" --check 2>&1)"; then
  pass "Atomic Red Team catalogue, vendored tests and replay cases agree"
else
  printf '%s\n' "${out}" | sed 's/^/        /'
  fail "Atomic Red Team catalogue, vendored tests or replay cases disagree"
fi

# ADR-0219: the lab's detections for Wazuh 5.0, as Sigma rules for the
# indexer. Static and offline; they are replayed on a 5.0 indexer below.
if out="$(python3 "${REPO_ROOT}/scripts/wazuh5_ruleset.py" check --ruleset "${RULESET}" 2>&1)"; then
  pass "Wazuh 5.0 ruleset: $(printf '%s\n' "${out}" | tail -1 | sed 's/^PASS //')"
else
  printf '%s\n' "${out}" | sed 's/^/        /'
  fail "Wazuh 5.0 ruleset in stacks/soc/wazuh/ruleset does not check out"
fi

# --- in the pinned images -------------------------------------------------
if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
  skip "no docker daemon — the Wazuh 5.0 replay and zeek --parse-only not run"
  exit "${FAILED}"
fi

# Behaviour, not syntax: every case in the ruleset's tests/ replayed on soc's
# own 5.0 indexer image, booted alone and thrown away.
if [[ "${HL_DETECTION_REPLAY:-1}" == 0 ]]; then
  :
elif ! compgen -G "${ROOT}/${RULESET}/tests/*.json" >/dev/null; then
  # A moved or emptied tests/ would otherwise turn the replay off with a
  # green run, though the header promises it.
  fail "Wazuh 5.0 replay: no case files at ${RULESET}/tests/*.json"
elif out="$("${REPO_ROOT}/scripts/check_wazuh5_replay.sh" --ruleset "${ROOT}/${RULESET}" 2>&1)"; then
  # It exits 0 on a skip too, which has to be counted here and not dropped.
  printf '%s\n' "${out}" | grep 'PASS'
  while IFS= read -r line; do
    skip "${line#*SKIP$'\033[0m '}"
  done < <(printf '%s\n' "${out}" | grep 'SKIP')
else
  # Long enough for the indexer's log, which a replay that never ran prints.
  printf '%s\n' "${out}" | grep -v '^ *ok ' | tail -n 200
  FAILED=1
fi

# An image that cannot be resolved is a
# failure of the lookup, not an empty reference handed to docker and then
# reported as a Zeek script that does not parse.
if ! zeek="$(COMPOSE_FILE="${REPO_ROOT}/stacks/sensor/compose.yaml" "${REPO_ROOT}/scripts/image-for.sh" zeek)" || [[ -z "${zeek}" ]]; then
  fail "could not resolve zeek's image from stacks/sensor/compose.yaml"
elif out="$(docker run --rm --network none --entrypoint zeek -w /tmp \
      -v "${ROOT}/${ZEEK_LOCAL}:/zeek/site/local.zeek:ro" \
      -v "${ROOT}/${ZEEK_JA4}:/zeek/site/ja4:ro" \
      "${zeek}" --parse-only local /zeek/site/local.zeek 2>&1)"; then
  pass "zeek --parse-only accepts local.zeek and ja4 (${zeek%%@*})"
else
  printf '%s\n' "${out}" | tail -20 | sed 's/^/        /'
  fail "zeek --parse-only rejects local.zeek or ja4 (${zeek%%@*})"
fi

exit "${FAILED}"
