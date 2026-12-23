- **Corrected: GitHub Support did answer the garbage-collection request.** The
  2026-12-22 entry "Known exposures are one table now" sent readers to
  [#2389](https://github.com/Gerrrt/HomeLab/issues/2389) and to the row in
  [`security.md`](../security.md#known-exposure), and both said the request of
  2026-08-26 had no answer. It had one. Support found 27 old pull requests
  still referencing the pre-purge commits, which blocks the collection, and
  asked whether to delete the pull requests or only their internal references.
  The ticket, 4699862, was archived before anyone replied.
  - Ticket 5193747 follows it up and asks for the references alone to go, so
    the comments stay and the diffs do not. Nothing is purged yet.
  - The [purge runbook](../runbooks/records/purge-git-history.md) named forks and
    clones as what keeps old commits alive, and not pull requests. It does now.
