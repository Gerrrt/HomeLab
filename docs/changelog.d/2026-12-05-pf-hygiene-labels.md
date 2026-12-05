- **Correction to the entry on shadowed and unused firewall rules
  (2026-12-05).** The `pf-hygiene` job's first live run read none of the
  firewall's user rules and reported "0 shadowed": current pfSense marks a
  user rule with `label "type=user_rule"` and `label "descr=..."`, not the
  `USER_RULE: <descr>` label ADR-0181 describes. `scripts/check_pf_hygiene.py`
  now reads both forms, and stops with an error when it reads no user rule,
  so a misread can no longer pass for a clean ruleset
  ([ADR-0181](../adr/0181-find-shadowed-and-unused-firewall-rules.md)).
