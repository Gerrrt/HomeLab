- **Correction to ADR-0170's consequences.** It says cloud sessions install
  the `gh actions-lock` extension before changing a workflow's `uses:` lines.
  They cannot run it: the extension resolves references over GitHub's
  GraphQL API, which cloud sessions are refused. The lockfile for #2016 was
  generated on a workstation, and `CLAUDE.md` now says a `uses:` change
  hands that step to one
  ([ADR-0170](../adr/0170-lock-every-workflows-actions-in-actions-lock.md)).
