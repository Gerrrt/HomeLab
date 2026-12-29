# 2026-12-29: NTLM relay into titan on shipped SMB-signing defaults

**Date:** 2026-12-29 · **Operator:** Garrett ·
**Issue:** [#1781](https://github.com/Gerrrt/HomeLab/issues/1781) ·
**Re-run of:** *none*

## Objective

The exercise `titan` was built for.
[ADR-0029](../adr/0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md)
derived `titan` as the one host in the lab domain an attacker can relay into: on
Windows Server 2025's shipped default it *requires* outbound SMB signing only
(`RequireSecuritySignature=False`), and ADR-0029 forbids hardening that away — so
this is the single exercise with **no weakness tag to enable and nothing to
apply**. It relays an NTLM authentication from `ragnarok` into `titan`'s SMB
(T1557) and asks whether the estate raises the landing: a network logon on a
member whose source is not the account's own host. The result is an input to
[ADR-0142](../adr/0142-keep-domain-admins-network-logon-on-members-until-the-titan-exercises.md),
which holds Domain Admins' network logon open on members until the `titan`
exercises are recorded.

Both landings designed into the exercise were driven this run: a **machine
account** (`BAHAMUT$`, a user session) and a **Domain Admin**
(`AD\Administrator`, an admin session with a SAM dump), so the record covers the
full span of what a relay into `titan` yields.

## Scope

- **Attacker:** `ragnarok` (Kali) at `10.0.30.32` on VLAN 30, reached by RDP from
  a Hicks-tier workstation
  ([ADR-0209](../adr/0209-keep-ragnarok-on-as-a-desktop-that-reaches-hackthebox.md));
  the relay was driven from a terminal on `ragnarok`. Tooling: impacket's
  `ntlmrelayx` (pipx venv, Impacket v0.13.1 — the `ntlmrelayx.py` entry point;
  the distro `impacket-ntlmrelayx` wrapper is broken). The victim NTLM
  authentication was supplied by **coercion** this run, not capture: `Coercer`
  (MS-EFSR) against `bahamut` for the machine-account leg, and a forced NTLM
  logon by IP (`net use \\10.0.30.32\IPC$` as `AD\Administrator`, which forces
  NTLM rather than Kerberos) for the Domain-Admin leg.
- **Targets:** `titan` (`10.0.30.52`, Tier 1), the relay target — it shares
  `Public` as Full and `Finance` as Change to Authenticated Users, and holds the
  Finance decoy `C:\Shares\Finance\payroll-2026-Q4.xlsx`; all three are asserted
  by `ansible/verify.yml`'s `titan` block. `bahamut` (PDC emulator,
  `10.0.30.50`) supplied both the coerced machine account and the Domain-Admin
  logon. `titan`'s local Administrators are `AD\Domain Admins` and
  `TITAN\Administrator` only (ADR-0142), which decides what a relayed identity
  can do.
- **Window:** 2026-12-29 **10:24:02Z – 11:29:07Z** (UTC). Recon logons on `titan`
  from `10.0.30.32` begin ~09:57Z. Path A (`BAHAMUT$`) landed 10:30:14Z; Path B
  (`AD\Administrator`) landed 11:26:45Z.
- **Lab state:** no weakness tag — ADR-0029 forbids hardening `titan`'s SMB
  default, so there is none to toggle. Guest snapshots `pre-1781-ntlm-relay`
  taken on VMIDs 150–155 before the run and rolled back after; nothing silenced.

## Techniques

One row per step, in the order run. Activity, not payload.

| # | ATT&CK ID | Technique | Tool | What was done |
| --- | --- | --- | --- | --- |
| 1 | — | Baseline check | PowerShell / nmap | Confirmed `titan` still relayable: `Get-SmbServerConfiguration` reports `RequireSecuritySignature = False`, and `nmap --script smb2-security-mode` reports "message signing enabled but not required" |
| 2 | T1187 | Forced Authentication (coercion) | Coercer (MS-EFSR) / `net use` by IP | Drove two domain identities to authenticate to `ragnarok`: `BAHAMUT$` by coercing `bahamut` over MS-EFSR, and `AD\Administrator` by a forced NTLM logon to `ragnarok`'s bare IP |
| 3 | T1557 | Adversary-in-the-Middle (SMB relay) | impacket `ntlmrelayx` | Relayed each captured NTLM authentication to `smb://10.0.30.52`, where signing is not required |
| 4 | T1003.002 / T1021.002 | OS Credential Dumping: SAM / Remote Services: SMB | `ntlmrelayx` (auto secretsdump) | **Domain-Admin landing:** dumped the SAM over `titan`'s admin shares. **Machine-account landing:** read the Finance decoy over the `Finance` share (no SAM dump — a machine account is not a local admin) |

A relay to a Windows 11 endpoint or a DC is refused by signing; `titan` is the
only relayable host (ADR-0029). The two landings bear out ADR-0142's model
exactly: the relayed **Domain Admin** was a local admin on `titan` (SAM dump,
admin shares), while the relayed **machine account** got only ACL-level share
access.

## Expected detections

Written from the lab's design, before the run.

| # | Source | Expected rule or signal |
| --- | --- | --- |
| 1 | Wazuh (`odin`) | The landing is a 4624 LogonType 3, `AuthenticationPackageName` NTLM on `titan`, source `10.0.30.32`. **No local rule fires:** `100121` is scoped to `targetUserName` `svc-veeam` only (the honey account), so a real relayed principal raises nothing; `100120` and `100122`–`100125` are Kerberos and weakness rules that do not apply. Expected gap. |
| 2 | Velociraptor (`odin`) | On-demand hunt on `titan`: Security 4624 LogonType 3 NTLM from `10.0.30.32`; Sysmon event 3 inbound on 445. (`ragnarok` runs no Sysmon.) |
| 3 | Zeek (`fenrir`) | **Sees it.** `conn.log` `10.0.30.32`→`10.0.30.52`/445; `ntlm.log` the NTLM auth; `smb_mapping.log` the tree connect. |
| 4 | Suricata (`morpheus`) | **Nothing, for two reasons.** Suricata inspects VLAN 10 and VLAN 20 only — there is no `igc0.30` interface and VLAN 30 is left to Zeek by design ([ADR-0006](../adr/0006-detect-at-the-chokepoint.md)); and the relay is intra-VLAN-30 and L2-switched, so it never routes through `morpheus` ([ADR-0014](../adr/0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md)). |

## Observed

| # | Detected? | Where, and how long after the step | Notes |
| --- | --- | --- | --- |
| 1 | n/a | — | Baseline, not a detection event. `RequireSecuritySignature = False`; nmap's wire check confirmed "signing enabled but not required". (`nxc`'s one-word `signing:True` conflates *enabled* with *required* and is misleading here — the wire check is authoritative.) |
| 2 | **No** | — | Neither the MS-EFSR coercion of `bahamut` nor the forced NTLM logon raised anything in Wazuh. Coercer and `ntlmrelayx` bypass the scope guard by design. |
| 3 (Path A) | **No alert** | Wazuh on `odin`: `100120`–`100125` queried for the window, none fired | `BAHAMUT$` user session landed 10:30:14Z. Over `nc 127.0.0.1 11000`: listed shares (`ADMIN$ C$ Finance IPC$ Public`), `use Finance`, read the decoy `payroll-2026-Q4.xlsx`. |
| 4 (Path B) | **No alert** | Wazuh on `odin`: same query, none fired | `AD\Administrator` admin session landed 11:26:45Z. `ntlmrelayx` auto-dumped the SAM (local accounts `Administrator`/`Guest`/`DefaultAccount`/`WDAGUtilityAccount`); RemoteRegistry started then stopped. Hashes and bootkey are not reproduced here. |

The landing itself is present on `titan`'s Security log for both legs — confirmed
directly before rollback: 4624 LogonType 3, `BAHAMUT$` at 10:30:14Z and
`Administrator` at 11:26:45Z, both source `10.0.30.32`, plus a run of
`ANONYMOUS LOGON` LogonType-3 entries from `10.0.30.32` (09:57–11:16Z) — the null
relay attempts and recon. `titan` is an **active Wazuh agent**, so these were
forwarded; none produced an alert. A live Velociraptor hunt was not run: the
rollback reverted `titan`'s Security log before one could be queued, and the
host-side evidence above (and Zeek, below) already proves the landing. Velociraptor
would surface the same 4624s on demand — the point is that nothing *tells* an
analyst to look.

The network sensors each get their own row, even when nothing fired: a blank here
is a gap in the exercise, not a clean result.

| Source | Saw it? | Where, and how long after the step | Notes |
| --- | --- | --- | --- |
| Zeek (`fenrir`) | **Yes — in full** | `fenrir` `/srv/sensor-data/zeek/`, essentially real-time (sub-second) | `ntlm.log` recorded the relayed credentials from `10.0.30.32`: `username:Administrator, domainname:AD` at 11:26:44Z, and the coercion leg `username:acooper` → `bahamut`. `conn.log` shows `10.0.30.32`→`10.0.30.52`/445 `service:"gssapi,smb,ntlm,dce_rpc"` — the 11:26 connection ran 147 s / ~490 KB (the SAM dump over RemoteRegistry). `smb_mapping.log` has the `IPC$` and `ADMIN$` tree connects; `smb_files.log` caught `ntlmrelayx`'s secretsdump scratch file `ADMIN$\Temp\…tmp` (45 KB) opened then deleted 4 s apart. |
| Suricata (`morpheus`) | **No** | pfSense → Services → Suricata → Alerts shows VLAN 10/20 rows only | By design: VLAN 30 is uninspected and the intra-VLAN relay never reaches the firewall. |

## Gaps and fixes

- **The relay landing on a member raises no Wazuh alert — a detection gap, and
  stronger than the draft expected.** The landing is a 4624 LogonType-3 NTLM
  logon on `titan` whose only tell is a source address (`10.0.30.32`) that is not
  the relayed account's own host. `titan` forwards it (active agent), but it
  matches no rule above level 0, so it is absent from the alerts index entirely —
  not merely unalerted but invisible to a dashboard query. `100121` matches the
  honey `svc-veeam` only. A clean one-liner is not available — a blanket alert on
  "4624 + LogonType 3 + NTLM on a member" would fire on ordinary NTLM, which is
  still permitted estate-wide; the discriminator is "source IP ≠ the account's
  expected host," which needs a per-host/per-account baseline the lab does not
  yet keep. Recorded as the follow-up,
  [#2433](https://github.com/Gerrrt/HomeLab/issues/2433). Not fixed here.
- **Zeek sees the relay in full, but its logs never reach the SOC's Loki — a
  telemetry-visibility gap, found during this run.** `fenrir`'s Zeek writes rich
  evidence (above) to `/srv/sensor-data/zeek/`, but only the
  `homelab-zeek-mirror` *service journal* on `Saruman` is shipped to the Loki on
  `prometheus`; the `conn`/`ntlm`/`smb_*` traffic logs are not. So the one sensor
  that catches an intra-VLAN-30 attack does not surface it where an analyst
  queries — the evidence has to be read on the sensor host directly. This widens
  the draft's assumption (which expected `{host="fenrir",job="zeek"}` in Loki)
  and belongs with #2433 or its own follow-up; not tracked before this run.
- **A candidate detection hook the run surfaced:** the burst of `ANONYMOUS LOGON`
  LogonType-3 4624s from a single source (`10.0.30.32`) over the window is itself
  anomalous and may be an easier signal to alert on than the relayed landing
  proper, without needing a per-account source baseline. Noted for #2433.
- **Input to ADR-0142.** The exercise result — a Domain Admin *was* relayable and
  reached a SAM dump on `titan`, while a machine account got only share access —
  is an input ADR-0142 waits on (with #1478 and #1480) before deciding Domain
  Admins' network logon on members. Captured here; the decision is its own change.

## Lessons

- `titan` is the only relayable host by design: a relay to a Windows 11 endpoint
  or a DC is refused by SMB signing, so the exercise is narrow by construction
  (ADR-0029). Cross-protocol relay to LDAP is a different exercise
  (`unsigned_ldap`, [ADR-0141](../adr/0141-switch-three-of-the-dcs-shipped-defaults-and-keep-dsheuristics.md)),
  out of scope here.
- Zeek on `fenrir` is the VLAN-30 sensor (ADR-0006) and the only estate component
  that reliably sees the relay — the relayed `AD\Administrator` credential, the
  tree connects, and even the SAM-dump scratch file are all in its logs, though
  no alert fires anywhere. Network metadata is the evidence of record for an
  intra-VLAN-30 attack. But this run showed that evidence is trapped on the
  sensor: it is not in the SOC's Loki, so "the sensor saw it" and "the SOC can
  find it" are not the same thing here.
- Detection of the landing is a baseline problem, not a rule problem. Because
  NTLM is permitted and the logon is otherwise ordinary, catching it means
  knowing each account's expected source — which is why the honest outcome is a
  written gap and a scoped follow-up issue, not a rule shipped in this exercise's
  PR.
- `ntlmrelayx` must not be run single-target while a coercion tool is still
  live: Coercer's autonomous callbacks consume the one target before the intended
  auth arrives. Kill the coercer (and any stale `ntlmrelayx`) and let callbacks
  drain before firing the chosen identity.
