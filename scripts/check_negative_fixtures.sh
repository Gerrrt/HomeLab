#!/usr/bin/env bash
# Every scripts/check_* and scripts/check-* has a --self-test suite, or says in
# one file why not.
#
# Usage:
#   scripts/check_negative_fixtures.sh              check the repository
#   scripts/check_negative_fixtures.sh --self-test  run the fixtures below
#
# WHY THIS EXISTS
#
# A checker that has never been shown a bad input has not been shown to fail.
# This repository has paid for that more than once: a check that parsed
# nothing passed everything, and the regression came out in a fault injection
# done by hand (#1427), not in CI. scripts/self-tests.sh runs every suite it
# finds, but finding none for a checker is not a failure there, so a new
# checker can land with no fixture at all and nothing says so.
#
# Both spellings count. Until 2026-12-22 only check_* was read, so the four
# check-*.sh were held to nothing, and check-ruleset.sh, which guards the merge
# gate, had no suite.
#
# THE RULE, AND WHY IT IS A RATCHET
#
# On 2026-11-29, 14 of the 28 checkers had no suite. Failing on all of them at
# once would have made this check red on its first day. So the 14 are listed in
# scripts/negative-fixtures-exempt.txt, one per line, each with a kind and a
# reason, and the list can only shrink:
#
#   - a checker with no suite and no entry fails (a new checker needs a suite);
#   - an entry for a checker that has gained a suite fails (remove the entry);
#   - an entry for a checker that no longer exists fails (remove the entry);
#   - an entry with no kind or no reason fails.
#
# The two kinds:
#
#   probe  the checker is itself a negative test against the pinned image: it
#          sends what must be refused and fails if it is accepted. A fixture
#          suite would test the harness, not the property.
#   todo   no suite yet. Each one is a follow-up, not a decision.
#
# THE LIMIT, STATED
#
# This checks that a suite exists, not that it holds a known-bad case. There is
# no convention across the suites for marking a fixture that must be rejected,
# and grepping for one would be a guess. A suite with no bad case is caught by
# review, as it is today.
#
# Discovery is scripts/self-tests.sh --list, the same list that decides what
# runs, so the two cannot disagree about which checkers have a suite.
set -uo pipefail

REPO_ROOT="${NEGATIVE_FIXTURES_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
EXEMPT_REL="scripts/negative-fixtures-exempt.txt"

pass() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
fail() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; FAILED=1; }

# check <root>: print one line per problem, exit 1 if there was any.
check() {
  local root="$1" f name kind reason line n
  local -A suite=() exempt=() exempt_kind=()
  local -a checkers=()
  FAILED=0

  if ! listing="$(cd "${root}" && ./scripts/self-tests.sh --list)"; then
    fail "scripts/self-tests.sh --list failed, so no suite can be found"
    return 1
  fi
  while IFS= read -r f; do
    [[ -n "${f}" ]] && suite["${f##*/}"]=1
  done <<<"${listing}"

  while IFS= read -r f; do
    [[ -n "${f}" ]] && checkers+=("${f##*/}")
  done < <(cd "${root}" && { git ls-files 'scripts/check[_-]*' 2>/dev/null \
                               || find scripts -maxdepth 1 -name 'check[_-]*' -type f; } | sort)

  if [[ -f "${root}/${EXEMPT_REL}" ]]; then
    n=0
    while IFS= read -r line || [[ -n "${line}" ]]; do
      n=$((n + 1))
      [[ "${line}" =~ ^[[:space:]]*(#|$) ]] && continue
      read -r name kind reason <<<"${line}"
      if [[ "${kind}" != probe && "${kind}" != todo ]]; then
        fail "${EXEMPT_REL}:${n}: kind is '${kind}', not probe or todo"
        continue
      fi
      if [[ -z "${reason}" ]]; then
        fail "${EXEMPT_REL}:${n}: ${name} gives no reason"
        continue
      fi
      exempt["${name}"]=1
      exempt_kind["${name}"]="${kind}"
    done <"${root}/${EXEMPT_REL}"
  fi

  local -A is_checker=()
  for name in "${checkers[@]}"; do
    is_checker["${name}"]=1
    if [[ -n "${suite[${name}]:-}" ]]; then
      if [[ -n "${exempt[${name}]:-}" ]]; then
        fail "${name} has a --self-test suite now: remove it from ${EXEMPT_REL}"
      fi
    elif [[ -z "${exempt[${name}]:-}" ]]; then
      fail "${name} has no --self-test suite and no entry in ${EXEMPT_REL}"
    fi
  done
  for name in "${!exempt[@]}"; do
    [[ -n "${is_checker[${name}]:-}" ]] \
      || fail "${EXEMPT_REL} lists ${name}, which is not a scripts/check_* or scripts/check-* file"
  done

  if ((FAILED == 0)); then
    local probes=0 todos=0
    for name in "${!exempt_kind[@]}"; do
      if [[ "${exempt_kind[${name}]}" == probe ]]; then
        probes=$((probes + 1))
      else
        todos=$((todos + 1))
      fi
    done
    pass "${#checkers[@]} checkers: $(( ${#checkers[@]} - probes - todos )) with a suite, ${probes} probes, ${todos} still to do"
  fi
  return "${FAILED}"
}

# ---------------------------------------------------------------------------
# --self-test: each fixture is a throwaway tree with this repository's real
# self-tests.sh, so discovery is the code that runs in CI, not a copy of it.
# ---------------------------------------------------------------------------
self_test() {
  local here tmp rc out bad=0
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  tmp="$(mktemp -d)" || return 1

  mk_tree() {
    rm -rf "${tmp}/t" && mkdir -p "${tmp}/t/scripts"
    cp "${here}/self-tests.sh" "${tmp}/t/scripts/self-tests.sh"
    chmod +x "${tmp}/t/scripts/self-tests.sh"
    # One checker with a suite, in the guard shape most shell collectors use.
    cat >"${tmp}/t/scripts/check_good.sh" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "--self-test" ]]; then exit 0; fi
EOF
    # One without.
    cat >"${tmp}/t/scripts/check_bare.sh" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
    chmod +x "${tmp}/t/scripts/check_good.sh" "${tmp}/t/scripts/check_bare.sh"
  }
  exempt() { printf '%s\n' "$@" >"${tmp}/t/${EXEMPT_REL}"; }

  # expect <0|1> <label> <text the output must contain>
  expect() {
    out="$(check "${tmp}/t" 2>&1)"; rc=$?
    if [[ "${rc}" == "$1" && "${out}" == *"$3"* ]]; then
      pass "$2"
    else
      printf '\033[0;31m  FAIL\033[0m %s (exit %s, wanted %s)\n' "$2" "${rc}" "$1"
      printf '%s\n' "${out}" | sed 's/^/        /'
      bad=1
    fi
  }

  mk_tree; exempt "check_bare.sh todo no suite yet"
  expect 0 "an exempt checker and a suited one pass" "2 checkers: 1 with a suite, 0 probes, 1 still to do"

  mk_tree; rm -f "${tmp}/t/${EXEMPT_REL}"
  expect 1 "a checker with no suite and no entry fails" "check_bare.sh has no --self-test suite"

  mk_tree; exempt "check_bare.sh todo no suite yet" "check_good.sh todo once had none"
  expect 1 "an entry for a checker that has a suite fails" "check_good.sh has a --self-test suite now"

  mk_tree; exempt "check_bare.sh todo no suite yet" "check_gone.sh probe deleted last week"
  expect 1 "an entry for a checker that is gone fails" "lists check_gone.sh, which is not"

  mk_tree; exempt "check_bare.sh later no suite yet"
  expect 1 "an entry with an unknown kind fails" "kind is 'later'"

  mk_tree; exempt "check_bare.sh todo"
  expect 1 "an entry with no reason fails" "check_bare.sh gives no reason"

  mk_tree; exempt "# a comment" "" "check_bare.sh probe sends what must be refused"
  expect 0 "comments and blank lines are ignored" "0 still to do"

  # The hyphenated spelling is a checker too.
  mk_tree; exempt "check_bare.sh todo no suite yet"
  cp "${tmp}/t/scripts/check_bare.sh" "${tmp}/t/scripts/check-hyphen.sh"
  expect 1 "a hyphenated checker with no suite and no entry fails" "check-hyphen.sh has no --self-test suite"

  mk_tree; exempt "check_bare.sh todo no suite yet" "check-hyphen.sh todo no suite yet"
  cp "${tmp}/t/scripts/check_bare.sh" "${tmp}/t/scripts/check-hyphen.sh"
  expect 0 "an exempt hyphenated checker passes and is counted" "3 checkers: 1 with a suite, 0 probes, 2 still to do"

  rm -rf "${tmp}"
  return "${bad}"
}

FAILED=0
case "${1:-}" in
  --self-test) self_test; exit $? ;;
  "") check "${REPO_ROOT}"; exit $? ;;
  *) printf 'usage: %s [--self-test]\n' "$0" >&2; exit 2 ;;
esac
