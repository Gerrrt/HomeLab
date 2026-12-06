- **A honey account in the lab domain, and the first behaviour tests for the
  Wazuh rules.** `roles/honey_credentials` makes `svc-veeam`: an SPN,
  `adminCount` 1, a lure "password" in its description, a random password
  nobody holds, and no groups. Wazuh rules 100120 (a service ticket for it:
  Kerberoasting) and 100121 (a TGT, a failed pre-authentication, an NTLM
  validation or a sign-in as it) raise level 12. The DCs now audit failure for
  Kerberos authentication and credential validation, so the lure leaves a 4771
  or 4776. `scripts/wazuh_rule_cases.py` replays events through the pinned
  manager, since `wazuh-logtest` never reaches a Windows rule, and the fifteen
  cases in `stacks/soc/wazuh/manager/tests/` run in *Validate configs*. The
  replay showed a successful 4769 carrying a source address raised nothing at
  all before this, which is why both rules hang off the whole `windows` group.
  Control `DET-03`, [ADR-0188](../adr/0188-plant-a-honey-account-in-the-lab-domain.md).
  Proved on the lab by the two commands in
  [build-the-lab-domain.md §5a](../runbooks/build-the-lab-domain.md#the-honey-account-which-is-not-a-weakness)
  after the next `--tags gpos,honey` run.
