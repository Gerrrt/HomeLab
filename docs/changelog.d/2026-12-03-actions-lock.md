- **Workflow actions are locked in `.github/workflows/actions.lock`.** Every
  workflow is onboarded to GitHub's workflow dependency lockfile, which pins
  the actions each one runs, transitive ones included, by commit and by the
  source repository's id
  ([ADR-0170](../adr/0170-lock-every-workflows-actions-in-actions-lock.md)).
  The SHA pins in the `uses:` lines stay for Scorecard and zizmor. The
  Validate configs job now runs GitHub's verify action, so a pull request
  with a stale lockfile fails.
