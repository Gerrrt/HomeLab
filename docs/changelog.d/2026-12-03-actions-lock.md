- **Workflow actions are locked in `.github/workflows/actions.lock`.** Every
  workflow is onboarded to GitHub's workflow dependency lockfile, which pins
  the actions each one runs, transitive ones included, by commit and by the
  source repository's id
  ([ADR-0170](../adr/0170-lock-every-workflows-actions-in-actions-lock.md)).
  `gh actions-lock` rewrote the `uses:` lines from commit SHAs to exact
  release tags; the commit pin now lives in the lockfile. The Validate
  configs job runs GitHub's verify action, so a pull request with a stale
  lockfile fails.
