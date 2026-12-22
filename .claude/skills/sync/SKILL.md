---
name: sync
description: Rebase the branch on origin/main, resolving only generated, count and changelog conflicts.
disable-model-invocation: true
---
1. `git fetch origin main`, then `git rebase origin/main`.
2. For each conflict:
   - inside a `<!-- BEGIN GENERATED … -->` block, or a README count: take main's side;
   - docs/changelog.md (only a branch older than ADR-0169 edits it): keep both entries, each
     under its own date heading, each text unchanged. Better, move the branch's entry into a
     docs/changelog.d/ file and take main's changelog.md;
   - anything else: stop. Report the files and the conflicting hunks, and leave the rebase as it is.
3. Before each `git rebase --continue`, run `make docs`, then `python3 scripts/check_docs.py`,
   and fix every count it names. Stage the result.
4. When the rebase finishes, run `python3 scripts/gen_docs.py --check` and `check_docs.py` again.
5. A rebased branch that was already pushed needs a force-push. Never do it without asking,
   and do not count on the deny rules in .claude/settings.json: they block `--force` and `-f`,
   not `--force-with-lease`. Say so and stop.
