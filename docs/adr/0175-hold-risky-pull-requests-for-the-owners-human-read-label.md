# ADR-0175: Hold risky pull requests for the owner's `human-read` label

**Status:** Accepted · 2026-12

## Context

Most pull requests here are written by Claude and merge on auto-merge once
the required checks pass. The ruleset asks for no approving review
([`security.md`](../security.md)), so nothing between a green pull request
and `main` is a person. For most changes that is the design: the checks are
the review. For a few it is not. A change to a workflow, the ruleset,
`CLAUDE.md` or Claude's settings changes what the checks are; a change to
`secrets/` or `.sops.yaml` changes who can read what; a change to `ansible/`
or `tofu/` runs as root on a host at the next converge. A check cannot judge
whether such a change is wise, only whether it is well formed.

The 2026-11-30 audit handoff put a "human-read" label in Q1: risky paths wait
until the owner has read the diff.

The hard part is telling the owner from Claude. Every session acts through
the owner's own GitHub token, so a review, an approval and a label all show
the same login whoever pressed it. A second account for Claude was the other
option offered (2026-12-04); the owner chose the label.

## Decision

**A pull request that changes a risky path fails the required check *Human
read* until it carries the `human-read` label. Claude never adds or removes
that label. A push takes it off.**

- **The risky list** is in `scripts/check_human_read.py`: `.github/**`,
  `.claude/**`, `CLAUDE.md`, `actions.lock`, the gitleaks configurations, the
  scripts that are themselves gates (this checker, `check-ruleset.sh`,
  `converge.sh`, `lint.sh`, `validate.sh`, `self-tests.sh`), `secrets/**`,
  `.sops.yaml`, `ansible/**` and `tofu/**`. A rename counts its old path too.
  Everything else passes without the label.
- **The label is the owner's alone by rule.** `CLAUDE.md` bars every session
  from applying it, removing it or asking a tool to, and
  `.claude/settings.json` denies the obvious commands as a second line. That
  is a convention Claude keeps, not a permission GitHub enforces. The job
  summary prints who added the label and when, so the trail is there.
- **A push removes the label** before the check runs, in the same job, so a
  label always covers the commits the owner read and never ones pushed after.
- **The checker comes from the base commit**, fetched through the API, so a
  pull request cannot loosen the list it is judged by. The job itself runs
  from the head, because `pull_request` uses the head's workflow; that is why
  `.github/**` is on the list. `pull_request_target` would run the base's
  copy, but it hands a write token to every fork's pull request, which this
  repository avoids. The job checks nothing out, so no `uses:` line is added
  and `actions.lock` is unchanged.
- **It is a job in `close-keywords.yml`**, not a new workflow, for the same
  reason: a new workflow would need `actions.lock` regenerated on a
  workstation. `labeled` and `unlabeled` are added to that workflow's
  triggers.
- **Control CHG-03** in the catalogue states the claim, with this required
  check as its evidence.

## Consequences

- The owner applies the ruleset change with `make apply-ruleset`, as an
  administrator. Until then the check runs but does not block, and the
  weekly ruleset drift check reports the difference.
- Claude's pull requests that touch the risky list wait for the owner. Docs,
  stacks, dashboards and most scripts still merge on green.
- A session that ignores `CLAUDE.md` could add the label. Nothing here stops
  it; the label's event names the token's owner either way. A separate
  machine account for Claude, which cannot apply the label, would make the
  rule an enforced permission; that is the stronger form and is not taken
  now.
- The pull request that adds the checker passes without the label: the base
  commit has no checker yet, and the job says so.
