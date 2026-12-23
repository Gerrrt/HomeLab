# ADR-0165: Track private audit findings in Lemmiwinks

**Status:** Accepted · 2026-12

> [!NOTE]
> **The ledger holds nothing else. The text below is left as written, per
> ADR-0001.** Since
> [ADR-0231](0231-let-the-weekly-audit-prune-one-area-in-place-of-a-ledger.md),
> the audit prunes instead of recording findings, so `private` rows are the
> only rows it writes. How they are tracked is unchanged.
>
> **Who opens the issue is amended. The text below is left as written, per
> ADR-0001.** Since [ADR-0166](0166-open-pending-private-findings-from-lemmiwinks.md),
> a workflow in Lemmiwinks with no AI in it opens the issue for each
> `Lemmiwinks#pending` row and proposes its number here in a pull request;
> the operator merges it.

## Context

The weekly audit (`.github/workflows/weekly-audit.yml`, prompt in
`.claude/commands/weekly-audit.md`) keeps its findings in
`docs/audit/FINDINGS.md`. A finding that would publish a weakness is written
as a `private` row with a fixed placeholder summary and no issue, because this
repository is public. That keeps the detail out, but it also puts it nowhere:
nothing records what the finding was, who owns it or whether it is done. Two
such rows sat in the ledger with `—` in the issue column, and nothing stopped
a third.

The private repository Gerrrt/Lemmiwinks already holds what this one
withholds, and its monthly security review files its findings there as
issues. The audit job, though, can only read it: its `LEMMIWINKS_READ_TOKEN`
is a fine-grained token with Contents: Read on that repository, and
`github.token` reaches this repository only.

## Decision

**Every `private` row of the audit ledger names an issue in Lemmiwinks,
labelled `audit-private` and titled `audit <ledger id>`, and CI fails a
private row that names none.**

- **What this repository shows.** The ledger id, the status `private`, the
  issue as `Lemmiwinks#N`, and the placeholder summary
  `security finding in <area>; operator review`. Nothing else, in any file,
  commit, branch, PR title or PR body. The detail lives in the issue.
- **Who opens the issue.** The operator. The audit writes
  `Lemmiwinks#pending` in a new private row and asks, in its PR body, for the
  issue to be opened and the number put in.
- **The check.** `scripts/check_private_findings.py`, run by `validate.sh`,
  `ci.yml` and the audit's own `open-pr` job. It fails a private row whose
  issue is not `Lemmiwinks#<number>` or `Lemmiwinks#pending`, or whose summary
  is not exactly the placeholder. `pending` is a warning, so the audit's PR is
  never blocked by its own new row.

## Consequences

- **A private finding has an owner and a state**, in the place that may hold
  its detail, and the public ledger shows only that it exists.
- **A pending row needs a person.** Until the operator opens the issue, the
  checker warns on every run. That is the reminder; it is not a failure,
  because the audit cannot do better with the access it has.
- **The checker does not prove the issue exists.** CI has no token for
  Lemmiwinks. A wrong number is caught only by the person who follows it.
- **Rejected: give the audit an Issues: write token on Lemmiwinks**, so it
  opens the issue itself. The audit runs an LLM over a public repository
  that anyone can open a PR against, and its sandbox exists to keep it from
  reaching what it should not (`docs/security.md`, *The weekly audit cannot
  read its own token*). A token that writes to the private repository would
  let a steered run put text there, or read issue titles back into a public
  PR. A manual step once in a while costs less than that exposure.
