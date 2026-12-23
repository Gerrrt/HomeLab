# ADR-0231: Let the weekly audit prune one area, in place of a ledger

**Status:** Accepted · 2026-12 · amends
[ADR-0165](0165-track-private-audit-findings-in-lemmiwinks.md) and
[ADR-0185](0185-seal-private-audit-evidence-with-age.md)

## Context

The weekly audit checked the docs against the code, could edit only `docs/**`
and READMEs, and kept a ledger of what it found. By 2026-12-22 the ledger held
46 rows, 43 of them severity `low` and most a count or a missing table row.
Its last three merged pull requests added 30 lines and removed 8. It corrected
text and never made any of it shorter, while `scripts/` alone grew to
78,000 lines.

## Decision

**Each run makes one small deletion or consolidation in one of six areas that
rotate, and its pull request says how many lines went.**

- **The areas** are the top-level docs, the runbooks, the stacks except
  observability, observability, `scripts/`, and `systemd/` with `packer/`.
  Claude may edit that week's area and the documents that mention what it
  removed. In `stacks/`, `systemd/` and `packer/` it may change only comments
  and READMEs, because a merge there deploys.
- **It may never edit** a path that needs `human-read`
  ([ADR-0175](0175-hold-risky-pull-requests-for-the-owners-human-read-label.md)),
  a record, `security.md`, the assurance case or a script its own workflow runs.
- **A script with no model in it holds the limits.** `check-audit-patch.sh`
  gives the workflow Claude's edit rules and judges the patch: at most 10
  files, at most 300 lines removed, and more removed than added. The counts in
  the pull request are git's, not Claude's.
- **What Claude edited never runs beside a secret.** With `scripts/` editable,
  the project's hooks are off in the job, the committed tree is put back
  before the job's own scripts run, the document checks move to a job with no
  secret, and the job with the write token runs nothing from the patched tree.
- **The ledger holds `private` rows only.** The audit no longer looks for
  security findings, but one it meets still goes the way ADR-0165 and ADR-0185
  set. It files no issues, so the job loses `issues: write`.
- **Obsolescence is caught earlier too.** `/ship` lists what a branch made
  obsolete and removes it in the same pull request.

## Consequences

- **Nothing reads the docs against the code on a schedule any more**: ADR
  decisions, inventories, stale screenshots, and this repository against
  Lemmiwinks. `check_docs.py` still holds the counts, ports and addresses it
  knows. Both private findings so far came from the Lemmiwinks comparison.
- **`LEMMIWINKS_READ_TOKEN` has no reader**, so it can be revoked.
- **A pull request from the audit can now change code**, in the `scripts/`
  week. It passes the same checks as any other and waits for a person to merge.
- **A week can open nothing.** An area with nothing worth removing is a good
  run, and the job summary says what was read.
- **Rejected: letting it edit everything.** `ansible/` and `tofu/` reach hosts
  as root, and `.github/` and `.claude/` hold the gates and its own rules.
