- **Every lab alert now says what to do first and links to a runbook.** The
  2026-12-21 audit found that the check for this read only the estate's rules:
  52 of the lab's 54 alerts had no `runbook_url` and 51 no `first_step`. All
  have both now. Most link to a new page,
  [`triage-a-lab-alert.md`](../runbooks/triage-a-lab-alert.md), and the rest to
  the runbook that already held the fix. `check_docs.py` now reads every
  stack's rules, so a new lab alert without them fails. No expression, delay or
  label changed. This was the last of the audit's six findings about checkers
  that checked less than their documents said.
