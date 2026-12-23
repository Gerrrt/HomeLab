#!/usr/bin/env bash
#
# Compare the ruleset on main with .github/rulesets/main.json, or apply the file.
#
# WHY THE RULESET IS A FILE (#833)
#
# Until #833 the gate between a pull request and the hosts was a GitHub setting
# nobody could see in a diff, and it was missing its most important rule: a PR
# with a failing Lint could be merged, and converge.sh would deploy the signed
# merge within the hour. Clicking the rule in is a fix for one day. Writing it
# down, and checking weekly that GitHub still says what the file says, is the fix
# for the next edit in the settings page too, which nothing else would notice.
#
# HOW IT COMPARES
#
# The file is the claim; the live ruleset is the measurement. The rule TYPES must
# match exactly, so a rule added or removed in the UI is drift. Within a rule,
# only the parameters the file names are compared, because GitHub fills in
# defaults the file has no reason to repeat, and a new default appearing in the
# API is not a change anyone made.
#
# It also asserts that converge.sh's REQUIRED_CHECKS are all required by the
# ruleset. The host's list is shorter on purpose (it omits the pull-request-only
# check), but a host waiting on a check the ruleset does not require would be
# gating on something a merge never has to pass.
#
# Reading needs no credential: rulesets on a public repository are readable
# anonymously, so this runs in CI with the default token. Applying needs `gh`
# signed in as an admin, and is a human's to run.
#
# Usage:
#   scripts/check-ruleset.sh              report drift, change nothing (exit 1 on drift)
#   scripts/check-ruleset.sh --apply      make the live ruleset match the file
#   scripts/check-ruleset.sh --self-test  fixtures, offline, in a temporary directory

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO="Gerrrt/HomeLab"
FILE="${REPO_ROOT}/.github/rulesets/main.json"
CONVERGE="${REPO_ROOT}/scripts/converge.sh"

die()  { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
info() { printf '\033[0;34m--\033[0m %s\n' "$*"; }

# ---------------------------------------------------------------------------
# --self-test: this script, copied into a throwaway tree with its own ruleset
# file and converge.sh, reading canned JSON from a stub curl. Offline, and the
# code under test is the code that runs. The stub gh fails the suite if it is
# ever called: nothing here may reach --apply.
# ---------------------------------------------------------------------------
if [[ "${1:-}" == "--self-test" ]]; then
  if ! command -v python3 >/dev/null 2>&1; then
    printf '\033[0;33m  SKIP\033[0m python3 not installed\n'
    exit 0
  fi
  T="$(mktemp -d)"
  trap 'rm -rf "${T}"' EXIT
  bad=0
  mkdir -p "${T}/bin" "${T}/t/scripts" "${T}/t/.github/rulesets"
  cp "${BASH_SOURCE[0]}" "${T}/t/scripts/check-ruleset.sh"
  cat >"${T}/bin/curl" <<'STUB'
#!/usr/bin/env bash
# The URL is the last argument. A missing file is a failed request.
case "${!#}" in
  */rulesets)   cat "${STUB_DIR}/listing.json" 2>/dev/null || exit 22 ;;
  */rulesets/7) cat "${STUB_DIR}/live.json" 2>/dev/null || exit 22 ;;
  *) exit 22 ;;
esac
STUB
  cat >"${T}/bin/gh" <<'STUB'
#!/usr/bin/env bash
touch "${STUB_DIR}/gh-was-called"
exit 1
STUB
  chmod +x "${T}/bin/curl" "${T}/bin/gh"

  # expect <rc> <label> <text the output must contain> [python that breaks it]
  # The python may change `want` (the file), `live` and `listing` (GitHub, None
  # for a request that fails) and `converge` (converge.sh's text).
  expect() {
    local rc=0 out
    rm -f "${T}/live.json" "${T}/listing.json"
    python3 - "${T}" "${4:-}" <<'PY'
import copy, json, pathlib, sys

root = pathlib.Path(sys.argv[1])
want = {
    "name": "Main",
    "target": "branch",
    "enforcement": "active",
    "conditions": {"ref_name": {"include": ["~DEFAULT_BRANCH"], "exclude": []}},
    "bypass_actors": [],
    "rules": [
        {"type": "deletion"},
        {"type": "pull_request", "parameters": {"required_review_thread_resolution": True}},
        {"type": "required_status_checks", "parameters": {
            "required_status_checks": [{"context": "Lint"}, {"context": "Scan"}]}},
    ],
}
live = copy.deepcopy(want)
listing = [{"id": 3, "name": "Other"}, {"id": 7, "name": "Main"}]
converge = 'REQUIRED_CHECKS=("Lint")\n'
exec(sys.argv[2])
(root / "t/.github/rulesets/main.json").write_text(json.dumps(want))
(root / "t/scripts/converge.sh").write_text(converge)
for name, body in (("live", live), ("listing", listing)):
    if body is not None:
        (root / f"{name}.json").write_text(json.dumps(body))
PY
    out="$(env -u GITHUB_TOKEN PATH="${T}/bin:${PATH}" STUB_DIR="${T}" \
      "${T}/t/scripts/check-ruleset.sh" 2>&1)" || rc=$?
    if [[ "${rc}" == "$1" && "${out}" == *"$3"* ]]; then
      printf '\033[0;32m  PASS\033[0m %s\n' "$2"
    else
      printf '\033[0;31m  FAIL\033[0m %s (exit %s, wanted %s)\n' "$2" "${rc}" "$1"
      printf '%s\n' "${out}" | sed 's/^/        /'
      bad=1
    fi
  }

  expect 0 "a live ruleset equal to the file passes" "matches the file (3 rules, 2 required checks)"
  expect 0 "required checks in another order pass" "matches the file" \
    'live["rules"][2]["parameters"]["required_status_checks"].reverse()'
  expect 0 "a live parameter the file does not name passes" "matches the file" \
    'live["rules"][1]["parameters"]["new_default"] = 1'
  expect 0 "bypass_actors shown as null passes" "matches the file" \
    'live["bypass_actors"] = None'

  expect 1 "a rule missing on GitHub fails" "rule 'deletion' is in the file and not on GitHub" \
    'del live["rules"][0]'
  expect 1 "a rule added on GitHub fails" "rule 'update' is on GitHub and not in the file" \
    'live["rules"].append({"type": "update"})'
  expect 1 "a changed parameter fails" "parameter 'required_review_thread_resolution': live false" \
    'live["rules"][1]["parameters"]["required_review_thread_resolution"] = False'
  expect 1 "a required check dropped on GitHub fails" "parameter 'required_status_checks'" \
    'live["rules"][2]["parameters"]["required_status_checks"].pop()'
  expect 1 "a ruleset switched off fails" 'enforcement: live "disabled"' \
    'live["enforcement"] = "disabled"'
  expect 1 "a bypass actor added on GitHub fails" "bypass_actors: live" \
    'live["bypass_actors"] = [{"actor_id": 5}]'
  expect 1 "a converge.sh check the ruleset does not require fails" "converge.sh waits on 'Boot services'" \
    'converge = "REQUIRED_CHECKS=(\"Lint\" \"Boot services\")\n"'

  # A check that could not read one side must not report a match.
  expect 1 "no ruleset of that name fails" "no ruleset named 'Main'" 'listing.pop()'
  expect 1 "a failed listing request fails" "could not list the rulesets" 'listing = None'
  expect 1 "a failed ruleset request fails" "could not read ruleset 7" 'live = None'
  expect 1 "a converge.sh with no REQUIRED_CHECKS fails" "could not find REQUIRED_CHECKS" \
    'converge = "# moved\n"'

  if [[ -e "${T}/gh-was-called" ]]; then
    printf '\033[0;31m  FAIL\033[0m comparing called gh, which only --apply may\n'
    bad=1
  else
    printf '\033[0;32m  PASS\033[0m comparing never calls gh\n'
  fi
  exit "${bad}"
fi

APPLY=0
case "${1:-}" in
  "") ;;
  --apply) APPLY=1 ;;
  -h|--help) sed -n '/^# Usage:/,/^$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *) die "unknown argument: $1" ;;
esac

[[ -f "${FILE}" ]] || die "no ruleset file at ${FILE}"
command -v curl >/dev/null 2>&1 || die "curl is required"
command -v python3 >/dev/null 2>&1 || die "python3 is required"

NAME="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["name"])' "${FILE}")"

api() {
  # GITHUB_TOKEN in CI lifts the anonymous rate limit; it is sent as a header
  # read from stdin, never on the command line.
  if [[ -n "${GITHUB_TOKEN:-}" ]]; then
    printf 'header = "Authorization: Bearer %s"\n' "${GITHUB_TOKEN}" \
      | curl -fsS --max-time 20 -K - -H 'Accept: application/vnd.github+json' "https://api.github.com$1"
  else
    curl -fsS --max-time 20 -H 'Accept: application/vnd.github+json' "https://api.github.com$1"
  fi
}

id="$(api "/repos/${REPO}/rulesets" \
  | python3 -c 'import json,sys; m=[r["id"] for r in json.load(sys.stdin) if r["name"]==sys.argv[1]]; print(m[0] if m else "")' "${NAME}")" \
  || die "could not list the rulesets on ${REPO}"

if ((APPLY)); then
  command -v gh >/dev/null 2>&1 || die "--apply needs gh, signed in as a repository admin"
  if [[ -n "${id}" ]]; then
    info "updating ruleset '${NAME}' (${id}) from ${FILE#"${REPO_ROOT}/"}"
    gh api -X PUT "repos/${REPO}/rulesets/${id}" --input "${FILE}" >/dev/null
  else
    info "creating ruleset '${NAME}' from ${FILE#"${REPO_ROOT}/"}"
    gh api -X POST "repos/${REPO}/rulesets" --input "${FILE}" >/dev/null
  fi
  info "applied; checking it took"
  exec "${BASH_SOURCE[0]}"
fi

[[ -n "${id}" ]] || die "no ruleset named '${NAME}' on ${REPO} — main is unprotected. Apply it: $0 --apply"

live="$(api "/repos/${REPO}/rulesets/${id}")" || die "could not read ruleset ${id}"

# converge.sh's list, read the way it is written: one bash array on one line.
converge_checks="$(sed -n 's/^REQUIRED_CHECKS=(\(.*\))$/\1/p' "${CONVERGE}")"
[[ -n "${converge_checks}" ]] || die "could not find REQUIRED_CHECKS=(...) in ${CONVERGE}"

LIVE="${live}" python3 - "${FILE}" "${converge_checks}" <<'PY'
import json, os, shlex, sys

want = json.load(open(sys.argv[1]))
live = json.loads(os.environ["LIVE"])
converge = shlex.split(sys.argv[2])
problems = []

for key in ("target", "enforcement", "conditions", "bypass_actors"):
    # GitHub returns bypass_actors as null to anyone who is not an admin, which
    # is every reader this check has in CI. Null is "not shown", not "none".
    if key == "bypass_actors" and live.get(key) is None:
        continue
    if live.get(key) != want.get(key):
        problems.append(f"{key}: live {json.dumps(live.get(key))}, file {json.dumps(want.get(key))}")

live_rules = {r["type"]: r.get("parameters", {}) for r in live.get("rules", [])}
want_rules = {r["type"]: r.get("parameters", {}) for r in want["rules"]}

for t in sorted(set(want_rules) - set(live_rules)):
    problems.append(f"rule '{t}' is in the file and not on GitHub")
for t in sorted(set(live_rules) - set(want_rules)):
    problems.append(f"rule '{t}' is on GitHub and not in the file")

def norm(v):
    # Lists of objects (the required checks) compare as sets: order in the UI is
    # not a decision.
    if isinstance(v, list):
        return sorted(json.dumps(x, sort_keys=True) for x in v)
    return v

for t in sorted(set(want_rules) & set(live_rules)):
    for k, v in want_rules[t].items():
        if norm(live_rules[t].get(k)) != norm(v):
            problems.append(f"rule '{t}' parameter '{k}': live {json.dumps(live_rules[t].get(k))}, file {json.dumps(v)}")

required = {c["context"] for c in want_rules.get("required_status_checks", {}).get("required_status_checks", [])}
for c in converge:
    if c not in required:
        problems.append(f"converge.sh waits on '{c}', which the ruleset does not require")

if problems:
    print("the ruleset on main is not what .github/rulesets/main.json says:")
    for p in problems:
        print(f"  - {p}")
    print("If GitHub is right, update the file. If the file is right: scripts/check-ruleset.sh --apply")
    sys.exit(1)
print(f"ruleset '{want['name']}' matches the file ({len(want_rules)} rules, {len(required)} required checks)")
PY
