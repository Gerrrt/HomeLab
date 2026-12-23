#!/usr/bin/env bash
#
# What the weekly audit may edit, and the check that its patch stayed inside
# it (ADR-0231). Both halves are here so they cannot disagree.
#
# weekly-audit.yml asks for the week's area and Claude's edit rules before the
# audit runs, and runs this over the patch afterwards, from the committed tree
# and before the patch is applied. The patch is read through a temporary git
# index, so nothing in it reaches the disk or runs.
#
# A patch passes when:
#   - every path is in the week's area, or is a current-state document or
#     README the removal had to touch;
#   - no path is one check_human_read.py calls risky, a record, or a script
#     this workflow runs;
#   - in stacks/, systemd/ and packer/ only comments, blank lines and READMEs
#     changed, and no comment that a tool reads as an instruction;
#   - it adds no file, renames none, changes no mode, and deletes a file only
#     in scripts/ or docs/runbooks/;
#   - it changes at most 10 files, removes more lines than it adds, and
#     removes at most 300.
#
# docs/audit/FINDINGS.md is judged apart and not counted: it may only gain
# `private` rows (ADR-0165), and a patch of nothing else passes.
#
# Usage:
#   scripts/check-audit-patch.sh --area FOCUS         the area's name
#   scripts/check-audit-patch.sh --edit-rules FOCUS   its Edit() rules, as JSON
#                                                     list items, each with a
#                                                     trailing comma
#   scripts/check-audit-patch.sh FOCUS PATCH          print "ADDED REMOVED FILES"
#   scripts/check-audit-patch.sh --self-test
#
# Exits 1 when the patch is refused, 2 on a usage error.

set -euo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
SCRIPTS_DIR="$(dirname "${SCRIPT}")"

MAX_FILES=10
MAX_REMOVED=300
LEDGER="docs/audit/FINDINGS.md"

# The scripts weekly-audit.yml runs, and what they import.
OWN_SCRIPTS='^scripts/(check-audit-patch\.sh|image-for\.sh|prepare-audit-scan\.sh|seal-audit-evidence\.sh|check_docs\.py|gen_docs\.py|check_private_findings\.py|check_close_keywords\.py|_deps\.py)$'

# Comments a tool obeys. Removing one changes behaviour.
DIRECTIVE='^[[:space:]]*#(!|cloud-config|include|[[:space:]]*(syntax=|escape=|shellcheck|yamllint|noqa|hadolint|zizmor|trivy|gitleaks|checkov|editorconfig|renovate|dependabot|type:))'

area_name() {
  case "$1" in
    0) echo "docs" ;;
    1) echo "docs/runbooks" ;;
    2) echo "stacks except observability" ;;
    3) echo "stacks/observability" ;;
    4) echo "scripts" ;;
    5) echo "systemd and packer" ;;
    *) return 2 ;;
  esac
}

edit_rules() {
  local dir
  case "$1" in
    0 | 1) ;; # the documents every week may edit
    2)
      # One rule a stack: an allow rule cannot leave one directory out.
      for dir in "${SCRIPTS_DIR}"/../stacks/*/; do
        dir="$(basename "${dir}")"
        [[ "${dir}" == observability ]] || printf '"Edit(stacks/%s/**)", ' "${dir}"
      done
      printf '\n'
      ;;
    3) printf '"Edit(stacks/observability/**)",\n' ;;
    4) printf '"Edit(scripts/**)",\n' ;;
    5) printf '"Edit(systemd/**)", "Edit(packer/**)",\n' ;;
    *) return 2 ;;
  esac
}

# True when PATH is one FOCUS may change.
in_scope() {
  local focus="$1" path="$2"
  case "${path}" in
    docs/security.md | docs/assurance-case.md | docs/controls.md | docs/changelog.md) return 1 ;;
    docs/adr/* | docs/state/*) return 1 ;;
  esac
  [[ "${path}" =~ ${OWN_SCRIPTS} ]] && return 1
  [[ "${path}" =~ ^docs/(runbooks/)?[^/]+\.md$ || "${path}" =~ (^|/)README\.md$ ]] && return 0
  case "${focus}" in
    2) [[ "${path}" == stacks/* && "${path}" != stacks/observability/* ]] ;;
    3) [[ "${path}" == stacks/observability/* ]] ;;
    4) [[ "${path}" == scripts/* ]] ;;
    5) [[ "${path}" == systemd/* || "${path}" == packer/* ]] ;;
    *) return 1 ;;
  esac
}

# The +/- lines of one path, without the diff's own headers.
changed_lines() {
  git diff --cached --no-ext-diff --no-textconv --unified=0 HEAD -- "$1" \
    | awk '/^@@/ { body = 1; next } body && /^[-+]/'
}

check_patch() {
  local focus="$1" patch="$2" bad=0 added=0 removed=0 files=0 seen=0 status path a r line risky
  local -a paths=()
  refuse() {
    printf '::error::%s\n' "$*" >&2
    bad=1
  }

  local tmp
  tmp="$(mktemp -d)"
  # shellcheck disable=SC2064  # the path is fixed now, on purpose
  trap "rm -rf '${tmp}'" EXIT
  export GIT_INDEX_FILE="${tmp}/index"
  git read-tree HEAD
  git apply --cached "${patch}" || {
    refuse "the patch does not apply"
    return 1
  }

  # No renames: a move shows as a delete and an add, and both are judged.
  while IFS= read -r -d '' status && IFS= read -r -d '' path; do
    seen=1
    if [[ "${path}" == "${LEDGER}" ]]; then
      [[ "${status}" == M ]] || refuse "${LEDGER} may only gain rows"
      while IFS= read -r line; do
        [[ "${line}" =~ ^\+\|\ [0-9a-f]{10}\ \|\ private\ \|.*\|\ Lemmiwinks#pending\ \|\ security\ finding\ in\ [^\|]+\;\ operator\ review\ \|$ ]] \
          || refuse "${LEDGER} may only gain private rows marked Lemmiwinks#pending"
      done < <(changed_lines "${path}")
      continue
    fi
    files=$((files + 1))
    paths+=("${path}")
    in_scope "${focus}" "${path}" || refuse "${path} is outside this week's area ($(area_name "${focus}"))"
    case "${status}" in
      M) ;;
      D) [[ "${path}" == scripts/* || "${path}" == docs/runbooks/* ]] \
        || refuse "${path}: only a file in scripts/ or docs/runbooks/ may be deleted" ;;
      *) refuse "${path}: the audit adds no files (${status})" ;;
    esac
    if [[ "${path}" =~ ^(stacks|systemd|packer)/ && ! "${path}" =~ (^|/)README\.md$ ]]; then
      while IFS= read -r line; do
        line="${line:1}"
        if [[ -n "${line//[[:space:]]/}" && ! "${line}" =~ ^[[:space:]]*# ]]; then
          refuse "${path}: only comments may change here"
          break
        elif [[ "${line}" =~ ${DIRECTIVE} ]]; then
          refuse "${path}: a comment that a tool reads changed"
          break
        fi
      done < <(changed_lines "${path}")
    fi
  done < <(git diff --cached --no-renames --name-status -z HEAD)
  # An empty list would pass every rule above, so it is refused.
  ((seen)) || refuse "no changed file could be read from the patch"

  if git diff --cached --no-renames --summary HEAD | grep 'mode change' >/dev/null; then
    refuse "a file's mode changed"
  fi

  if ((${#paths[@]})); then
    risky="$(python3 "${SCRIPTS_DIR}/check_human_read.py" --paths "${paths[@]}" | sed -n 's/^risky *//p')"
    [[ -z "${risky}" ]] || refuse "needs human-read, so not the audit's to edit: ${risky//$'\n'/ }"
    while IFS=$'\t' read -r a r path; do
      [[ "${path}" == "${LEDGER}" ]] && continue
      if [[ "${a}" == - ]]; then
        refuse "${path} is a binary file"
        continue
      fi
      added=$((added + a))
      removed=$((removed + r))
    done < <(git diff --cached --no-renames --numstat HEAD)
    ((files <= MAX_FILES)) || refuse "${files} files changed (limit ${MAX_FILES})"
    ((removed > added)) || refuse "it adds ${added} lines and removes ${removed}; a prune removes more than it adds"
    ((removed <= MAX_REMOVED)) || refuse "it removes ${removed} lines (limit ${MAX_REMOVED})"
  fi
  ((bad == 0)) || return 1
  printf '%s %s %s\n' "${added}" "${removed}" "${files}"
}

# The commands try takes are single-quoted for its eval, `row` included.
# shellcheck disable=SC2016,SC2034
self_test() {
  local d failed=0 row
  d="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf '${d}'" RETURN
  mkdir "${d}/repo"
  (
    cd "${d}/repo"
    git init -q .
    git config user.name t
    git config user.email t@t
    git config commit.gpgsign false
    git config core.fsmonitor false
    mkdir -p docs/adr docs/audit docs/runbooks stacks/wiki stacks/observability scripts ansible systemd
    printf '# one\n# two\nservices:\n  a: 1\n' | tee stacks/wiki/compose.yaml stacks/observability/compose.yaml >/dev/null
    printf '#!/bin/sh\n# shellcheck disable=SC1\n# why\necho hi\n' | tee scripts/x.sh systemd/x.sh ansible/x.yml scripts/prepare-audit-scan.sh scripts/lint.sh >/dev/null
    printf 'a\nb\nc\n' | tee docs/network.md docs/security.md docs/adr/0001-x.md docs/runbooks/x.md stacks/wiki/README.md >/dev/null
    printf '| id | status |\n' >"${LEDGER}"
    seq 1 400 >scripts/long.py
    for i in $(seq 1 11); do printf 'a\nb\n' >"docs/runbooks/n${i}.md"; done
    git add -A
    git commit -qm base
  )
  row='| 0123456789 | private | high | wiki | 2026-12-22 | 2026-12-22 | Lemmiwinks#pending | security finding in wiki; operator review |'

  # try WANT FOCUS NAME COMMAND: queue one case for judge, eight at a time,
  # each in its own copy of the repository.
  local n=0
  try() {
    n=$((n + 1))
    judge "$@" >"${d}/out.$(printf '%02d' "${n}")" &
    ((n % 8)) || wait
  }
  # judge: run COMMAND in a copy, take its changes as a patch, put the tree
  # back, and check the patch.
  judge() {
    local want="$1" focus="$2" name="$3" cmd="$4" got=accepted out c="${d}/case.${n}"
    cp -R "${d}/repo" "${c}"
    out="$(
      cd "${c}"
      eval "${cmd}"
      git add -A
      git diff --cached --binary >"${c}.patch"
      git reset -q --hard
      "${SCRIPT}" "${focus}" "${c}.patch" 2>&1
    )" || got=refused
    if [[ "${got}" == "${want%%:*}" && ("${want}" != *:* || "${out}" == *"${want#*:}"*) ]]; then
      printf '\033[0;32m  PASS\033[0m %s\n' "${name}"
    else
      printf '\033[0;31m  FAIL\033[0m %s (%s: %s)\n' "${name}" "${got}" "${out}"
    fi
  }
  # drop FILE PATTERN, without sed -i, which GNU and BSD spell differently.
  drop() { grep -v "$2" "$1" >"$1.new" || true; cat "$1.new" >"$1"; rm "$1.new"; }

  try "accepted:0 1 1" 2 "a comment removed from a stack's compose.yaml" 'drop stacks/wiki/compose.yaml two'
  try "accepted:0 2 2" 2 "  and the document that described it" 'drop stacks/wiki/compose.yaml two; drop docs/network.md b'
  try accepted 4 "code removed from a script" 'drop scripts/x.sh echo'
  try "accepted:0 4 1" 4 "a whole script deleted" 'rm scripts/x.sh'
  try accepted 1 "a runbook deleted" 'rm docs/runbooks/x.md'
  try accepted 2 "a private ledger row alone" 'echo "${row}" >>"${LEDGER}"'
  try "accepted:0 1 1" 0 "  or beside a prune, uncounted" 'echo "${row}" >>"${LEDGER}"; drop docs/network.md b'

  try "refused:only comments" 2 "a value changed in compose.yaml" 'drop stacks/wiki/compose.yaml "a: 1"'
  try "refused:only comments" 5 "code removed from systemd/" 'drop systemd/x.sh echo'
  try "refused:a tool reads" 5 "a shellcheck directive removed" 'drop systemd/x.sh shellcheck'
  try "refused:a tool reads" 5 "a shebang removed" 'drop systemd/x.sh "^#!"'
  try "refused:outside" 2 "another week's area" 'drop stacks/observability/compose.yaml two'
  try "refused:outside" 0 "a script in a docs week" 'drop scripts/x.sh why'
  try "refused:needs human-read" 4 "ansible/" 'drop ansible/x.yml why'
  try "refused:needs human-read" 4 "a gate script" 'drop scripts/lint.sh why'
  try "refused:outside" 4 "a script this workflow runs" 'drop scripts/prepare-audit-scan.sh why'
  try "refused:outside" 0 "an ADR" 'drop docs/adr/0001-x.md b'
  try "refused:outside" 0 "docs/security.md" 'drop docs/security.md b'
  try "refused:adds no files" 4 "a new file" 'rm scripts/x.sh; echo x >scripts/yaml.py'
  try "refused:may be deleted" 2 "a stack's file deleted" 'rm stacks/wiki/README.md'
  try "refused:mode changed" 4 "a mode change" 'chmod +x scripts/x.sh; drop scripts/x.sh why'
  try "refused:adds 1 lines" 0 "as many lines added as removed" 'printf "a\nB\nc\n" >docs/network.md'
  try "refused:limit 10" 1 "eleven files" 'for i in $(seq 1 11); do drop docs/runbooks/n$i.md b; done'
  try "refused:limit 300" 4 "over 300 lines removed" 'rm scripts/long.py'
  try "refused:only gain private" 0 "a ledger row that is not private" 'echo "| 0123456789 | open | x |" >>"${LEDGER}"'
  try "refused:does not apply" 0 "an empty patch" ':'
  try "refused:only gain private" 0 "a ledger row removed" ': >"${LEDGER}"'

  wait
  cat "${d}"/out.*
  # Every case must have reported, and none may have failed.
  [[ "$(cat "${d}"/out.* | grep -c PASS)" -eq "${n}" ]] || failed=1
  return "${failed}"
}

case "${1:-}" in
  --self-test) self_test ;;
  --area) area_name "${2:-}" ;;
  --edit-rules) edit_rules "${2:-}" ;;
  [0-5])
    [[ -f "${2:-}" ]] || { echo "no patch file: ${2:-}" >&2; exit 2; }
    check_patch "$1" "$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
    ;;
  *)
    sed -n '/^# Usage:/,/^# Exits/p' "${SCRIPT}" | sed 's/^# \{0,1\}//' >&2
    exit 2
    ;;
esac
