- **A use-time detection for the `spooler` weakness (rule `100132`,
  T1187).** The `spooler` weakness (ADR-0141) leaves Print Spooler running on
  the DCs, which a domain user can drive over MS-RPRN to coerce a DC's machine
  account into authenticating elsewhere (PrinterBug / SpoolSample); until now
  nothing saw the coercion, only the switch. The new rule fires on Sysmon
  event 18 (pipe connected) on the `\spoolss` named pipe of a domain
  controller — `bahamut` or `leviathan`, where nothing legitimately prints. It
  is a Sigma rule in `stacks/scratch/wazuh/ruleset/` for the 5.0 SOC and a
  mirror in `stacks/soc`'s `local_rules.xml` for the 4.14 rollback, each with
  a firing and a near-miss case in `weakness-use.json`. The event carries no
  source address, so the rule names the DC, not the coercer. Whether a remote
  coercion emits a server-side Sysmon 18 on Server 2025, and the field it
  decodes to, still want a lab capture to confirm. See
  [`build-the-lab-domain.md`](../runbooks/build-the-lab-domain.md),
  *What Wazuh says when a weakness is used*.
