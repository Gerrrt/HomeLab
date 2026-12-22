#!/usr/bin/env bash
# .claude/hooks/stop-checks.sh
# Stop (cloud only): if the branch changed anything, check_docs.py and then
# gen_docs.py --check must pass before Claude finishes. Exit 2 sends Claude
# back with the failure. Runs once per stop chain, and never rewrites a file:
# a stale GENERATED block is Claude's to regenerate with make docs.
[ "${CLAUDE_CODE_REMOTE:-}" = true ] || exit 0
input=$(cat)
printf '%s' "$input" | grep -Eq '"stop_hook_active"[[:space:]]*:[[:space:]]*true' && exit 0
cd "${CLAUDE_PROJECT_DIR:-.}" 2>/dev/null || exit 0
base=$(git merge-base HEAD origin/main 2>/dev/null) || {
  echo 'stop-checks: origin/main is not fetched here, so the docs checks were skipped; CI is the gate' >&2
  exit 0
}
changed=$( { git diff --name-only "$base"; git ls-files --others --exclude-standard; } | sort -u)
[ -n "$changed" ] || exit 0
if ! out=$(python3 scripts/check_docs.py 2>&1); then
  printf 'check_docs.py fails; fix before finishing:\n%s\n' "$(printf '%s\n' "$out" | tail -n 30)" >&2
  exit 2
fi
if ! out=$(python3 scripts/gen_docs.py --check 2>&1); then
  printf 'gen_docs.py --check fails; run make docs, then commit the result:\n%s\n' \
    "$(printf '%s\n' "$out" | tail -n 30)" >&2
  exit 2
fi
exit 0
