#!/usr/bin/env bash
#
# Check the detection and sensor configuration the SOC and the sensor run.
#
# Nothing validated these (#1426). A malformed Wazuh rule, an ossec.conf the
# manager refuses or a Zeek script that does not parse merged green and broke
# only on odin or fenrir, which are exactly the configs a detection exercise
# depends on.
#
# Static, everywhere (python3, no network):
#   - stacks/soc/wazuh/manager/rules/local_rules.xml, ossec.conf and
#     shared/default/agent.conf parse as XML (Wazuh's files may hold several
#     top-level elements, so each is read inside a wrapper);
#   - every rule id in local_rules.xml is unique and inside the range the
#     file's header gives itself, 100100-100199;
#   - the indexer's JSON files parse;
#   - ossec.conf keeps <sca> and <vulnerability-detection> enabled, which
#     scripts/collect-wazuh-posture-state.sh and its alerts depend on.
#
#   - the honey account the Wazuh rules watch is the one
#     ansible/inventory/group_vars/all.yaml has roles/honey_credentials make
#     (ADR-0188): renamed in one place only, the rules would watch nothing.
#   - scripts/atomic_plan.py --check: every Atomic Red Team test the catalogue
#     names is vendored unmodified and runnable, and every rule it expects has
#     a replay case below (ADR-0189).
#
# In the pinned images, when docker is reachable (SKIP otherwise):
#   - `wazuh-analysisd -t` in compose.yaml's wazuh.manager, with the three
#     files mounted where the manager reads them;
#   - each case in stacks/soc/wazuh/manager/tests/*.json replayed through a
#     running analysisd by scripts/wazuh_rule_cases.py: the rule each event
#     must raise, or that no local rule fires on a near miss;
#   - `zeek --parse-only` in compose.yaml's zeek, with local.zeek and the
#     vendored ja4 mounted as stacks/sensor/compose.yaml mounts them.
#
# Also static: scripts/attack_layer.py --check, that docs/attack/'s ATT&CK
# coverage map is the one the rules give (ADR-0190); and
# scripts/wazuh5_ruleset.py check, the Wazuh 5.0 Sigma rules in
# stacks/scratch/wazuh/ruleset (ADR-0219), and that the replay cases it shares
# with stacks/soc still match.
#
# Not covered: Velociraptor's init.vql (no offline parser) and the analyst's
# scan0-egress.nft (nft -c needs CAP_NET_ADMIN).
#
# Usage: scripts/check_detection_config.sh [--skips-file PATH]
#        scripts/check_detection_config.sh --self-test
#   --skips-file  append each SKIP's reason, as the other docker-backed checks
#                 do, so validate.sh counts it and require-no-skip.sh fails it
#   --self-test   run this script over copies of the two config trees, the
#                 real one and each broken one way, and expect the real one
#                 to pass and each copy to fail the check named for it: a
#                 duplicate rule id, an id outside the range, XML that is not
#                 well-formed, indexer JSON that does not parse, an
#                 ossec.conf element the manager refuses, a Zeek script that
#                 does not parse, a honey rule watching another account,
#                 SCA turned off, vulnerability detection turned off, and
#                 a replay case its rule no longer satisfies. It needs docker,
#                 as the check does.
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
RULES="${WAZUH}/manager/rules/local_rules.xml"
OSSEC="${WAZUH}/manager/ossec.conf"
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
  # fixture NAME WANT FILE EDIT: copy both trees, apply EDIT (a sed script)
  # to FILE in the copy, and start this script over it in the background.
  # WANT is ok for a clean pass, or a pattern its FAIL output must match. The
  # runs go at once because each boots the manager and Zeek, which one after
  # another took three minutes.
  names=() wants=() dirs=()
  fixture() {
    local name="$1" want="$2" file="$3" edit="$4" dir="${tmp}/${#dirs[@]}"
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
    { "$0" --root "${dir}" > "${dir}.out" 2>&1; echo $? > "${dir}.rc"; } &
  }
  fixture "the real configuration passes" ok "" ""
  fixture "a duplicate rule id fails" 'duplicate rule id' "${RULES}" \
    '0,/<rule id="100101"/s//<rule id="100100"/'
  fixture "a rule id outside 100100-100199 fails" 'outside 100100-100199' "${RULES}" \
    '0,/<rule id="1001[0-9][0-9]"/s//<rule id="100200"/'
  fixture "an ossec.conf that is not well-formed fails" 'not well-formed XML' "${OSSEC}" \
    '0,/<\/global>/s//<\/globall>/'
  fixture "SCA turned off fails" '<sca> is missing or not' "${OSSEC}" \
    '/<sca>/,/<\/sca>/s/<enabled>yes<\/enabled>/<enabled>no<\/enabled>/'
  fixture "vulnerability detection turned off fails" '<vulnerability-detection> is missing or not' "${OSSEC}" \
    '/<vulnerability-detection>/,/<\/vulnerability-detection>/s/<enabled>yes<\/enabled>/<enabled>no<\/enabled>/'
  fixture "indexer JSON that does not parse fails" 'not valid JSON' \
    "$(cd "${REPO_ROOT}" && find "${WAZUH}/indexer" -maxdepth 1 -name '*.json' | sort | head -1)" '1s/^/,/'
  fixture "an ossec.conf element the manager refuses fails analysisd" 'wazuh-analysisd -t rejects' "${OSSEC}" \
    '0,/<global>/s//<global><no_such_option>yes<\/no_such_option>/'
  fixture "a honey rule watching another account fails" 'not the honey account' "${RULES}" \
    '0,/\(\?i\)\^svc-veeam\$/s//(?i)^svc-other$/'
  fixture "a replay case its rule no longer meets fails" 'replayed events' "${WAZUH}/manager/tests/honey-credentials.json" \
    '0,/"expect": "100120"/s//"expect": "100121"/'
  # shellcheck disable=SC2016  # sed's own $a (append after the last line), not a shell expansion
  fixture "a Zeek script that does not parse fails" 'zeek --parse-only rejects' "${ZEEK_LOCAL}" \
    '$a event zeek_init( {'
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
if out="$(python3 -I - "${REPO_ROOT}/ansible/inventory/group_vars/all.yaml" "${RULES}" "${OSSEC}" "${AGENT}" \
    "${WAZUH}"/indexer/*.json 2>&1 <<'PY'
import json, re, sys, xml.etree.ElementTree as ET
problems = []
group_vars, rules, ossec, agent, *jsons = sys.argv[1:]
trees = {}
for f in (rules, ossec, agent):
    text = open(f, encoding="utf-8").read()
    # Wazuh files may have several top-level elements and a leading comment.
    try:
        trees[f] = ET.fromstring("<wrap>" + re.sub(r"^\s*<\?xml[^>]*\?>", "", text) + "</wrap>")
        print(f"ok   {f} parses as XML")
    except ET.ParseError as e:
        problems.append(f"{f}: not well-formed XML: {e}")
# SCA and vulnerability detection feed collect-wazuh-posture-state.sh and its
# alerts. Turned off, both would go quiet as a lower score and fewer CVEs never
# could, so their being on is checked here rather than trusted.
if ossec in trees:
    for block in ("sca", "vulnerability-detection"):
        found = trees[ossec].findall(f".//{block}")
        if not any((b.findtext("enabled") or "").strip() == "yes" for b in found):
            problems.append(f"{ossec}: <{block}> is missing or not <enabled>yes</enabled>")
        else:
            print(f"ok   {ossec}: <{block}> is enabled")
if rules in trees:
    ids = [r.get("id") for r in trees[rules].iter("rule")]
    seen, dupes = set(), set()
    for i in ids:
        (dupes if i in seen else seen).add(i)
    if dupes:
        problems.append(f"{rules}: duplicate rule id(s) {sorted(dupes)}")
    bad = [i for i in ids if not (i and i.isdigit() and 100100 <= int(i) <= 100199)]
    if bad:
        problems.append(f"{rules}: rule id(s) outside 100100-100199 or not numeric: {bad}")
    if not ids:
        problems.append(f"{rules}: no <rule> at all")
    if not dupes and not bad and ids:
        print(f"ok   {rules}: {len(ids)} rule ids, unique, all in 100100-100199")
    # ADR-0188: every rule about the honey account matches the name
    # roles/honey_credentials gives it, in each field it reads.
    m = re.search(r"^lab_honey_account:\s*(\S+)\s*$", open(group_vars, encoding="utf-8").read(), re.M)
    honey = [r for r in trees[rules].iter("rule") if "honey account" in (r.findtext("description") or "")]
    if not m:
        problems.append(f"{group_vars}: no lab_honey_account")
    elif not honey:
        problems.append(f"{rules}: no rule describes the honey account")
    else:
        name = re.escape(m.group(1).strip("'\""))
        before = len(problems)
        for r in honey:
            pats = [f.text or "" for f in r.iter("field") if f.get("name", "").endswith(("serviceName", "targetUserName"))]
            if not pats or not all(re.search(rf"\^{name}(\$|\()", p) for p in pats):
                problems.append(f"{rules}: rule {r.get('id')} matches {pats}, not the honey account {m.group(1)}")
        if len(problems) == before:
            print(f"ok   {rules}: {len(honey)} honey rules watch {m.group(1)}")
for f in jsons:
    try:
        json.load(open(f, encoding="utf-8"))
        print(f"ok   {f} parses as JSON")
    except ValueError as e:
        problems.append(f"{f}: not valid JSON: {e}")
for p in problems:
    print("FAIL " + p)
sys.exit(1 if problems else 0)
PY
)"; then
  pass "Wazuh XML and indexer JSON: $(grep -c '^ok' <<<"${out}") checks"
else
  printf '%s\n' "${out}" | grep -v '^ok' | sed 's/^/        /'
  fail "Wazuh XML or indexer JSON"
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
# indexer. Static and offline; they are replayed on a 5.0 indexer by
# `scripts/wazuh5_ruleset.py load`, which promotes nothing that fails.
if out="$(python3 "${REPO_ROOT}/scripts/wazuh5_ruleset.py" check 2>&1)"; then
  pass "Wazuh 5.0 ruleset: $(printf '%s\n' "${out}" | tail -1 | sed 's/^PASS //')"
else
  printf '%s\n' "${out}" | sed 's/^/        /'
  fail "Wazuh 5.0 ruleset in stacks/scratch/wazuh/ruleset does not check out"
fi

# --- in the pinned images -------------------------------------------------
if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
  skip "no docker daemon — wazuh-analysisd -t and zeek --parse-only not run"
  exit "${FAILED}"
fi

# The image ships /var/ossec/etc's defaults outside /var/ossec and copies them
# in at first start (its "permanent data"), and analysisd reads
# etc/internal_options.conf relative to /var/ossec. Run cold, with our three
# files bind-mounted into an otherwise empty etc/, it stopped at "Could not
# open file 'etc/internal_options.conf'" before reading a line of ours. So
# the files are mounted aside, the image's own defaults are restored into the
# container's writable layer, ours are laid over them, and the test runs from
# /var/ossec, which is what the manager's init does before it starts.
# shellcheck disable=SC2016  # expanded by the container's sh, not here
wazuh_test='
set -e
if [ ! -f /var/ossec/etc/internal_options.conf ]; then
  src="$(find / -xdev -path /proc -prune -o -name internal_options.conf -print 2>/dev/null \
    | grep -v "^/var/ossec/etc/" | head -1)"
  [ -n "$src" ] || { echo "no internal_options.conf anywhere in the image"; exit 3; }
  cp -a "$(dirname "$src")/." /var/ossec/etc/
fi
mkdir -p /var/ossec/etc/rules /var/ossec/etc/shared/default
cp /hl/ossec.conf /var/ossec/etc/ossec.conf
cp /hl/local_rules.xml /var/ossec/etc/rules/local_rules.xml
cp /hl/agent.conf /var/ossec/etc/shared/default/agent.conf
cd /var/ossec
exec bin/wazuh-analysisd -t
'
# The compose service is wazuh.manager. An image that cannot be resolved is a
# failure of this check, not an empty reference handed to docker: the first
# CI run asked for wazuh-manager and docker said "invalid reference format".
if ! manager="$(COMPOSE_FILE="${REPO_ROOT}/stacks/soc/compose.yaml" "${REPO_ROOT}/scripts/image-for.sh" wazuh.manager)" || [[ -z "${manager}" ]]; then
  fail "could not resolve wazuh.manager's image from stacks/soc/compose.yaml"
elif out="$(docker run --rm --network none --entrypoint /bin/sh \
      -v "${ROOT}/${OSSEC}:/hl/ossec.conf:ro" \
      -v "${ROOT}/${RULES}:/hl/local_rules.xml:ro" \
      -v "${ROOT}/${AGENT}:/hl/agent.conf:ro" \
      "${manager}" -c "${wazuh_test}" 2>&1)"; then
  pass "wazuh-analysisd -t accepts ossec.conf and the rules (${manager%%@*})"
else
  printf '%s\n' "${out}" | tail -20 | sed 's/^/        /'
  fail "wazuh-analysisd -t rejects the configuration (${manager%%@*})"
fi

# Behaviour, not syntax: the cases in tests/ replayed through a running
# analysisd, which is the only way the Windows rules can be exercised
# (scripts/wazuh_rule_cases.py says why wazuh-logtest cannot). wazuh-db is
# started first, as the manager's init does; analysisd only waits for it, and
# logall_json is turned on in the container's copy so the runner can tell an
# event that raised nothing from one that never arrived.
# shellcheck disable=SC2016  # expanded by the container's sh, not here
wazuh_replay='
set -e
if [ ! -f /var/ossec/etc/internal_options.conf ]; then
  src="$(find / -xdev -path /proc -prune -o -name internal_options.conf -print 2>/dev/null \
    | grep -v "^/var/ossec/etc/" | head -1)"
  cp -a "$(dirname "$src")/." /var/ossec/etc/
fi
sed "s|<logall_json>no</logall_json>|<logall_json>yes</logall_json>|" /hl/ossec.conf > /var/ossec/etc/ossec.conf
cp /hl/local_rules.xml /var/ossec/etc/rules/local_rules.xml
cd /var/ossec
bin/wazuh-db
bin/wazuh-analysisd 2>/dev/null
for _ in $(seq 1 90); do [ -S queue/sockets/logtest ] && break; sleep 1; done
exec framework/python/bin/python3 -I /hl/cases.py /hl/tests/*.json
'
if [[ -n "${manager:-}" ]] && compgen -G "${ROOT}/${WAZUH}/manager/tests/*.json" >/dev/null; then
  if out="$(docker run --rm --network none --entrypoint /bin/sh \
        -v "${ROOT}/${OSSEC}:/hl/ossec.conf:ro" \
        -v "${ROOT}/${RULES}:/hl/local_rules.xml:ro" \
        -v "${ROOT}/${WAZUH}/manager/tests:/hl/tests:ro" \
        -v "${REPO_ROOT}/scripts/wazuh_rule_cases.py:/hl/cases.py:ro" \
        "${manager}" -c "${wazuh_replay}" 2>&1)"; then
    pass "Wazuh rules on replayed events: $(grep -c '^ok' <<<"${out}") cases"
  else
    printf '%s\n' "${out}" | grep -v '^ok' | tail -20 | sed 's/^/        /'
    fail "Wazuh rules on replayed events: a case failed (${manager%%@*})"
  fi
elif [[ -n "${manager:-}" ]]; then
  # A moved or emptied tests/ would otherwise turn the replay off with a
  # green run, though the header promises it.
  fail "Wazuh rules on replayed events: no case files at ${WAZUH}/manager/tests/*.json"
fi

# The same guard as the manager's: an image that cannot be resolved is a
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
