# 2027-01-01: LAPS and gMSA over-read, the first live run of the 4662 read rules

**Date:** 2027-01-01 · **Operator:** Garrett · **Issue:** #2412 ·
**Re-run of:** *none*

## Objective

Prove the two read rules added for the LAPS and gMSA weaknesses
([ADR-0229](../adr/0229-manage-labadmin-with-laps-and-give-ramuh-a-gmsa-each-with-a-reader-switch.md))
fire on a live event, not only on replay: 100129 when an account that is not
`Administrator` reads a computer's LAPS password, and 100130 when an account
that is not the owning server reads a gMSA's managed password. This is the
first exercise to drive the *read*-audit path — `ds_audit` until now has only
had its write SACLs (5136) exercised — end to end into a Wazuh finding on the
5.0 estate ([ADR-0219](../adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md),
[ADR-0233](../adr/0233-cut-odin-over-to-wazuh-5.md)). It closes the first of the
red-team additions ([ADR-0226](../adr/0226-order-the-red-team-additions-to-the-lab.md)).

## Scope

- **Attacker:** `carbuncle` (`10.0.30.54`), signed in interactively as the
  over-broad weakness account for each read — not as an admin. The Tier-0 deny
  GPO blocks Domain Admins from logging on to members, but leaves the Tier-1
  `svc-` accounts, so each read authenticated as the account itself and the DC
  attributed the 4662 to it.
- **Targets:** `bahamut` (PDC emulator, `10.0.30.50`) and `leviathan` (second
  DC, `10.0.30.51`) serviced the LDAP binds and logged the 4662s — one DC each,
  by ordinary DC selection. The LAPS read was of the `CARBUNCLE` computer
  object's managed local-admin password; the gMSA read was of `gmsa-task`'s
  `msDS-ManagedPassword`. All on `ad.matrix.elysium`.
- **Window:** 2027-01-01, 06:26–06:43Z. Lab domain only.
- **Lab state:** `laps` and `gmsa` weakness tags enabled from a clean `absent`
  (pre-checks confirmed both reader memberships empty at the start, no leftover
  from another exercise), via
  [ADR-0083](../adr/0083-give-the-lab-domain-its-deliberate-weaknesses-as-switchable-tags.md)'s
  switches. `LAB_WEAK_PASSWORD` set for the sign-ins. The audit chain was
  confirmed in place beforehand: *Directory Service Access = Success* on both
  DCs, and the read SACLs on the domain head for the LAPS and gMSA password
  attributes. Wazuh 5.0.

## Techniques

One row per step, in the order run. The weakness enable (adding each account to
the reader group / retriever list) is lab setup, not an attack step; its only
mark is the read that follows, in the first two rows of *Observed*.

| # | Time (UTC) | ATT&CK ID | Technique | Tool | What was done |
| --- | --- | --- | --- | --- | --- |
| 1 | 06:26 | T1555 | Credentials from Password Stores (LAPS read) | `Get-LapsADPassword` | As `svc-helpdesk` (placed in `LAPS Readers`) from `carbuncle`, read `CARBUNCLE`'s LAPS-managed local-admin password in clear text |
| 2 | 06:43 | T1555 | Credentials from Password Stores (gMSA read) | PowerShell LDAP read (`[ADSISearcher]`) | As `svc-deploy` (placed in the gMSA's retriever list) from `carbuncle`, read `gmsa-task`'s `msDS-ManagedPassword` attribute |

Both are reads: nothing on the endpoint changed. `svc-helpdesk` and `svc-deploy`
are ordinary Tier-1 accounts whose only privilege is the over-broad read right
the weakness grants. The gMSA read used a raw LDAP query because the RSAT AD
module is not installed on the member/endpoint hosts; the read of the
constructed attribute is what the DC audits either way.

## Expected detections

Written before the run, from the live 5.0 rule set (both rules confirmed loaded
in `odin`'s indexer in the `custom` space first).

| # | Source | Expected rule or signal |
| --- | --- | --- |
| 1 | Wazuh | 100129 (4662 whose properties name the LAPS password control-access right), naming `svc-helpdesk`; **stays quiet** for `Administrator`, its carve-out |
| 2 | Wazuh | 100130 (4662 whose properties name `msDS-ManagedPassword`), naming `svc-deploy`; **stays quiet** for `RAMUH$`, the owning server |
| — | Zeek (`fenrir`) | Not examined this run; the focus was the Wazuh 4662 rule path on 5.0, and the read is intra-VLAN 30 |
| — | Suricata (`morpheus`) | Nothing: the reads are intra-VLAN 30 and never cross the chokepoint ([ADR-0006](../adr/0006-detect-at-the-chokepoint.md)) |

## Observed

Read from `odin`'s `wazuh-findings-v5-system-activity`. The findings stream
stamps `@timestamp` from the source event, so the times below are when the read
happened on the DC, not an ingest delay.

| # | Detected? | Where | Notes |
| --- | --- | --- | --- |
| 1 | Yes | 100129, via `leviathan` (event 06:26:40Z) | Level high, T1555; 4662 carrying the LAPS control-access GUID `f3531ec6-…` on the `CARBUNCLE` object, subject `svc-helpdesk`; title rendered *"LAPS password read by svc-helpdesk, who does not read them here"*. Two 4662s parsed — the control-access read (`AccessMask 0x0`) and the read-property (`0x10`) — both matched |
| 2 | Yes | 100130, via `bahamut` (event 06:43:08Z) | Level high, T1555; 4662 naming the `msDS-ManagedPassword` schema GUID `e362ed86-…`, subject `svc-deploy`; title rendered *"gMSA managed password read by svc-deploy, not the server that runs as it"* |

Each rule correctly stayed quiet for its legitimate principal: the pre-checks
had read `Administrator`'s own LAPS access and `RAMUH$`'s own gMSA retrieval as
the baseline, and neither raised a finding.

| Source | Saw it? | Where | Notes |
| --- | --- | --- | --- |
| Zeek (`fenrir`) | Not examined | — | The run's focus was the Wazuh 4662 path on 5.0; the read carries no distinctive on-wire signature beyond ordinary LDAP |
| Suricata (`morpheus`) | No | — | By design: intra-VLAN 30, never reaches the firewall chokepoint |

## Gaps and fixes

- **No detection gap.** Both rules fired live on the 5.0 estate, each attributed
  to the over-privileged reader, and each carve-out held — `Administrator` for
  LAPS and `RAMUH$` for gMSA were quiet. This is the first lab confirmation of
  100129 and 100130 on real events; before today they had only passed CI replay.
- **The carve-outs are name-based, by design.** Each rule fires for every reader
  *except* its excluded principal, so a second admin tool reading LAPS as itself,
  or a second server given the gMSA, would *raise* the rule — a false positive,
  not a miss — until it is added to the carve-out. Each rule's `falsepositives`
  says exactly that. Adding such a reader to the carve-out is the documented
  follow-up when one is introduced, not a gap in this run.

## Lessons

- **The direct proof of the read is on the DC, not the endpoint.** Sysmon on
  `carbuncle` does record the PowerShell that ran (process creation, T1059.001),
  but that only shows a tool executed — not which secret it read, nor whether the
  read was allowed. The 4662 on the DC, audited by the SACL on the domain head
  and matched by the rule, is what names the attribute and the reader. Neither
  read wrote a file, so there is no on-disk artifact, but the audited 4662 is the
  evidence of the access itself — which makes the read-audit path the first thing
  to verify after any change to the DCs' audit policy.
- **Replay proves a rule; a live event proves the decoder and the pipeline.**
  Both rules passed CI replay already; only the lab showed the custom
  `homelab-ad` decoder parsing a real 4662 — which the standard decoder keeps no
  `EventData` for — into `;Properties=…;ObjectName=…;` end to end into a finding,
  on both DCs.
- **Cleanup is more than flipping the switch off.** The weakness itself is two
  ordinary accounts added to the wrong reader group and retriever list, off by
  default and removed with the same tag. But switching it off does not recall a
  password already read: the credentials retrieved this run stay valid until they
  are rotated — a `Reset-LapsPassword` on each endpoint, and the gMSA's rotation
  or re-creation, as
  [`build-the-lab-domain.md`](../runbooks/build-the-lab-domain.md) sets out.
  Real-world remediation is both: revoke the access and invalidate what was taken.
