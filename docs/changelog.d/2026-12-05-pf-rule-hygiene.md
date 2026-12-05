- **Shadowed and unused firewall rules are now found.** A new gate verb,
  `pf-counters`, returns `pfctl -a '*' -vsr`, and `scripts/check_pf_hygiene.py`
  reads it every 15 minutes as the `pf-hygiene` job. `PfRuleShadowed` (warning)
  names a user rule that an earlier `quick` rule makes unreachable.
  `PfRuleUnused` (info) names one with no packets for 30 days. Rules are named
  by interface, tracker and description only. Control CFG-04. Needs `make
  firewall-gate` from a Hicks workstation and `make install-timers` on
  `prometheus`
  ([ADR-0181](../adr/0181-find-shadowed-and-unused-firewall-rules.md)).
