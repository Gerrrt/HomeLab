# ADR-0172: Keep an inventory of every credential, and review it every quarter

**Status:** Accepted · 2026-12

## Context

The estate's credentials are named in three kinds of place: the nine
`secrets/*.example.yaml` templates, the `secrets.*` the workflows read, and
prose in the runbooks for the few held anywhere else (the age keys, the CA
key, the wiki's database role). Each template documents its own keys well.
Nothing lists all of them together, says how each one is meant to change, or
records when anyone last checked that each is still needed and held only
where it should be.

That last check is what an auditor calls an access review (CIS Controls v8
safeguard 5.1 for the inventory, NIST CSF 2.0 PR.AA-01 for managing
credentials). The 2026-11-30 audit handoff put a credential inventory in Q1
for that reason. It also comes before a check on secret age, which needs to
know which credentials are meant to expire.

## Decision

**`controls/credentials.yaml` lists every credential, and
`scripts/check_credentials.py` fails CI when the list and the repository
disagree.**

- **A row per credential, not per key.** One credential is often kept in
  several places: the estate's ingest reader token is in two SOPS files under
  three names. The row lists every place in `in`, so a rotation changes them
  all.
- **Each row says what it grants and its `policy`:** `rotate-on-exposure`,
  `expires`, `bootstrap-only` (read on first start and inert after) or
  `never` with the reason. Nothing here adds a rotation schedule. Where a
  schedule is wanted, that is its own decision.
- **Every key is accounted for.** A key that grants nothing (a user name, a
  MAC kept private, Glance's lists) goes under `not_credentials` with the
  reason, as `controls.yaml` does with `not_a_control`. A new key in a
  template or in a committed `*.sops.yaml`, or a new `secrets.*` in a
  workflow, fails CI until it has a row. The encrypted files count as well as
  the templates because they can differ: on 2026-12-04 the login probe's six
  keys (ADR-0163) were in `observability.sops.yaml` and only commented out in
  its template.
- **It names credentials and holds none.** Key names are already public in
  the templates and in plaintext in the encrypted files. The checker reads
  those names and never a value.
- **`reviewed` dates the last access review**, and the checker warns, without
  failing, once it is more than 92 days old.
  [`review-the-credentials.md`](../runbooks/review-the-credentials.md) is the
  procedure. A warning and not a failure, because an overdue review is the
  owner's job and should not block an unrelated merge.
- **A new control, ACC-01**, backed by the `Validate configs` check.

## Consequences

- An inventory exists that a reviewer, a successor or an auditor can read in
  one place.
- Adding a secret now means adding a row, which asks what it grants and how
  it will change at the moment it is made.
- Rows held outside SOPS and Actions (`held:`) and the private repository's
  Actions secrets are taken on the row's word. CI cannot see either. The
  quarterly review is what checks them.
- The SOPS secret-age check builds on the `policy` field in its own change.
