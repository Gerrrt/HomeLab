- **The wiki drift check on `oracle` runs only from commits GitHub signed**
  ([ADR-0209](../adr/0209-run-the-wiki-drift-check-only-from-signed-commits.md)).
  `collect-drift-check.sh` runs the checker from the newest first-parent
  commit that changed the wiki's `.claude/tools/`, in a detached worktree, and
  only if that commit carries GitHub's web-flow signature. Otherwise it exits
  3, and `DriftCheckFailing` raises it. Refs Gerrrt/Lemmiwinks#420.
