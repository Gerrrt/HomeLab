- **Correction to the entry on pf hygiene's user-rule labels
  (2026-12-05).** That entry says current pfSense marks a user rule with
  `label "type=user_rule"`. It is `label "tags=user_rule"`: a read of the
  live ruleset found all 249 user rules labelled `id=`, `tags=user_rule` and
  `descr=`, and the job kept refusing every read until
  `scripts/check_pf_hygiene.py` matched it. It now reads `tags`, as a
  comma-separated list that holds `user_rule`.
