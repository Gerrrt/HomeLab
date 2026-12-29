- **NTLM relay into `titan` ran — the exercise ADR-0029 built the host for.**
  Recorded in
  [`exercises/2026-12-29-ntlm-relay.md`](../exercises/2026-12-29-ntlm-relay.md).
  `titan` is relayable on its shipped `RequireSecuritySignature=False` with no
  weakness tag to toggle
  ([ADR-0029](../adr/0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md)),
  confirmed on the wire (`nmap smb2-security-mode`: "enabled but not required").
  Both designed landings were driven: a coerced `BAHAMUT$` machine account read
  the Finance decoy over the share (user session), and a forced-NTLM
  `AD\Administrator` dumped the SAM over the admin shares (admin session) —
  bearing out
  [ADR-0142](../adr/0142-keep-domain-admins-network-logon-on-members-until-the-titan-exercises.md)'s
  model, and completing the inputs (with #1478 and #1480) it waits on.
  - **Detection gap, as designed.** `titan` is an active Wazuh agent and
    forwarded the 4624 LogonType-3 NTLM landings, but no rule elevates them
    above level 0 — `100121` is honey-scoped to `svc-veeam` — so they are absent
    from the alerts index, not merely unalerted. Member-side relay detection
    needs a per-account source baseline; tracked as #2433, not fixed here.
  - **A telemetry-visibility gap found this run.** Zeek on `fenrir` caught the
    whole relay — the relayed `AD\Administrator` credential in `ntlm.log`, the
    `ADMIN$` tree connect, even `ntlmrelayx`'s secretsdump scratch file opened
    and deleted — but its traffic logs live only on the sensor and are **not**
    shipped to the SOC's Loki (only the `homelab-zeek-mirror` service journal
    is). The one sensor that sees an intra-VLAN-30 relay does not surface it
    where an analyst queries.
  - Suricata is blind to VLAN 30 by design (ADR-0006, ADR-0014); snapshots
    `pre-1781-ntlm-relay` on VMIDs 150–155 rolled back after.

  Closes [#1781](https://github.com/Gerrrt/HomeLab/issues/1781).
