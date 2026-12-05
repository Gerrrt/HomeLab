# ADR-0166: Open pending private findings from Lemmiwinks

**Status:** Accepted · 2026-12 · amends the "who opens the issue" clause of
[ADR-0165](0165-track-private-audit-findings-in-lemmiwinks.md)

> [!NOTE]
> **The detail is handed over, 2026-12-05. The text below is left as written,
> per ADR-0001.** Since
> [ADR-0185](0185-seal-private-audit-evidence-with-age.md), the audit seals
> each private finding's evidence with age, and the sync makes it the body of
> the issue it opens. The key is held in Gerrrt/audit-sync, not Lemmiwinks.
>
> **Where it runs is amended. The text below is left as written, per
> ADR-0001.** Since [ADR-0168](0168-hold-the-ledger-token-in-a-repository-nothing-else-writes.md),
> the workflow and `HOMELAB_LEDGER_TOKEN` live in Gerrrt/audit-sync, a
> repository nothing else writes to, and it opens the Lemmiwinks issue with an
> Issues-only token.

## Context

ADR-0165 gives every `private` row of `docs/audit/FINDINGS.md` an issue in
the private repository Gerrrt/Lemmiwinks. The weekly audit cannot write there,
so a new private row says `Lemmiwinks#pending`, and the operator was to open
the issue and edit the ledger by hand: two manual steps per finding.
`check_private_findings.py` warns about the row until both are done.

ADR-0165 rejected the obvious fix, a Lemmiwinks write token in the audit job.
That job runs an LLM over a public repository that anyone can open a pull
request against.

## Decision

**A workflow in Lemmiwinks with no AI in it, `audit-private-sync.yml`, opens
the issue for every `Lemmiwinks#pending` row on HomeLab's `main`, and proposes
the number back to this repository in a pull request.**

- **When.** Daily at 08:23 UTC, and by hand. A pending row reaches `main` when
  the audit's PR merges, which can be any day.
- **What it reads.** A read-only checkout of this repository. From the ledger
  it takes only rows matching `| <10 hex> | private | … | Lemmiwinks#pending |`,
  and from those only the id.
- **The issue.** Titled `audit <id>`, labelled `audit-private`, with a fixed
  body. An issue with that title, open or closed and whatever its labels, is
  reused and gets the label back, so a re-run never opens a second one. It uses that repository's own `github.token`.
- **The pull request.** With `HOMELAB_LEDGER_TOKEN`, a fine-grained token for
  this repository only (Contents and Pull requests, read and write), it
  rewrites only those rows' issue cells. It stops unless exactly that file and
  one line per id changed, and no row other than a private one moved. It
  pushes the branch `audit/private-sync` and opens, or updates, one pull
  request. That PR passes this repository's CI and is merged by a person. The
  token cannot push to `main`, but the ruleset asks for no approving review,
  so it could merge a green pull request; the workflow never does, and that
  boundary is the workflow's, not GitHub's. Without the secret, the job lists
  the edits in its step summary instead.
- **Unchanged.** The audit still writes `Lemmiwinks#pending`, and
  `check_private_findings.py` still warns on it until the bot's PR merges.

## Consequences

- **A private finding needs one action from the operator, a merge**, not two
  edits in two repositories.
- **A token that writes to this public repository lives in the private one.**
  It is used by a job with no model in it, whose inputs are an id that must be
  ten hex characters and an issue number that must be an integer. Leaked, it
  could merge a pull request whose required checks pass, because the ruleset
  asks for no approving review; it would be revoked at once. It is rotated
  with the other tokens
  ([schedule-maintenance](../runbooks/schedule-maintenance.md#the-workflows-github-runs-and-the-audits-token)).
- **The issue still holds no detail.** The audit records none, by design, so
  the job's issue says "detail to be added", as Lemmiwinks#419 and #420 do.
  Handing the detail over, encrypted to a key only Lemmiwinks holds, is a
  separate decision, deferred.
- **A pending row waits up to a day** after the audit's PR merges. Running the
  workflow by hand shortens that.
