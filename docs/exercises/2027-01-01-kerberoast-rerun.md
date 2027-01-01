# 2027-01-01: Kerberoast re-run — the two accepted gaps closed, and 100103 checked on 5.0

**Date:** 2027-01-01 · **Operator:** Garrett · **Issue:** #2324 ·
**Re-run of:** [2026-12-15 Kerberoast](2026-12-15-kerberoast.md)

## Objective

The [2026-12-15 exercise](2026-12-15-kerberoast.md) left three things open, which
[#2324](https://github.com/Gerrrt/HomeLab/issues/2324) tracked: a roast scoped to
`svc-sql` alone was quiet, reuse of the cracked credential was quiet, and rule
100103 was never queried that run. Two rules have been added since — 100123 for a
single-account roast ([#1478](https://github.com/Gerrrt/HomeLab/issues/1478)) and
100133 for a weakness account signing in from a host that does not run it
([#2324](https://github.com/Gerrrt/HomeLab/issues/2324)). 100123 fired live on
Wazuh 4.x on 2026-12-23
([exercise](2026-12-23-rc4-kerberoast-refusal.md)); 100133 is proved on replayed
events only. But on `odin`'s Wazuh 5.0 ([ADR-0219](../adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md),
[ADR-0233](../adr/0233-cut-odin-over-to-wazuh-5.md)) none of the three had been seen
on a live event. This run asks whether 100103, 100123 and 100133 fire on the lab,
and whether 100120 stays quiet for a scoped roast that never touches the honey
account.

## Scope

- **Attacker:** `ragnarok` (Kali VM, `10.0.30.32`), not domain-joined, so impacket
  is given `-dc-ip 10.0.30.50`. Tooling: impacket's `getST.py`, NetExec.
- **Targets:** `bahamut` (PDC emulator, `10.0.30.50`) issues and logs the tickets
  and the sign-in; `svc-sql` (the `kerberoast` target) lives at `OU=Tier1` on
  `ad.matrix.elysium`; its SPN names a SQL service on `ramuh`.
- **Window:** 2027-01-01, 02:13–02:37Z. Lab domain only.
- **Lab state:** `kerberoast` enabled for the run from a clean `absent`; the honey
  account on as always; nothing silenced. The domain is AES-only
  ([ADR-0218](../adr/0218-make-the-lab-service-accounts-aes-only.md)), on Wazuh 5.0.

## Techniques

One row per step, in the order run. The enable (adding the SPN) is lab setup, not
an attack step; its detection is the first row of *Observed*.

| # | Time (UTC) | ATT&CK ID | Technique | Tool | What was done |
| --- | --- | --- | --- | --- | --- |
| 1 | 02:13 | T1558.003 | Kerberoasting (enable) | ansible | Applied `kerberoast=present`, which adds `MSSQLSvc/ramuh…:1433` to `svc-sql` |
| 2 | 02:14 | T1558.003 | Kerberoasting (scoped roast) | `getST.py` | As the population user `acooper`, requested the service ticket for `svc-sql`'s SPN alone — not a broad roast |
| 3 | 02:36 | T1078.002 | Valid accounts (domain) | NetExec | Signed in over SMB to the DC as `svc-sql` from `ragnarok` |

A granted AES ticket is crackable offline, but the crack was skipped this run: the
account's password is the known `LAB_WEAK_PASSWORD`, so step 3 used it directly. No
offline-cracking step ran, so T1110.002 is not claimed.

## Expected detections

Written before the run, from the live 5.0 rule set.

| # | Source | Expected rule or signal |
| --- | --- | --- |
| 1 | Wazuh | 100103 (5136, an SPN added to a user) — never checked in 2026-12-15, and only ever seen on 4.x |
| 2 | Wazuh | 100123 (4769 for a user account's SPN), naming `acooper`; 100120 **stays quiet**, since the scoped roast never asks for the honey SPN |
| 3 | Wazuh | 100133 (4624 network logon as a weakness `svc-` account from a host that does not run it) — the gap 2026-12-15 accepted |
| — | Zeek (`fenrir`) | Not examined this run; the focus was the Wazuh rule path on 5.0 |
| — | Suricata (`morpheus`) | Nothing: the roast is intra-VLAN 30 and never crosses the chokepoint ([ADR-0006](../adr/0006-detect-at-the-chokepoint.md)) |

## Observed

Read from `odin`'s `wazuh-findings-v5-*`. The delay is from the event on `bahamut`
to the finding's `@timestamp`.

| # | Detected? | Where, and how long after | Notes |
| --- | --- | --- | --- |
| 1 | Yes | 100103, +6 s (event 02:13:15Z, finding 02:13:21Z) | Level high, T1558.003; SPN `MSSQLSvc/ramuh.ad.matrix.elysium:1433` added to `CN=svc-sql,OU=Tier1`, subject `Administrator` (the enable run). Fired twice, as Windows logs two 5136s for one write — noise, not a gap |
| 2 | Yes | 100123, +4 s (event 02:14:57Z, finding 02:15:01Z) | Level high; 4769 `ServiceName=svc-sql`, `Status 0x0`, **`TicketEncryptionType 0x12` (AES256)**, from `::ffff:10.0.30.32`, named `acooper@AD.MATRIX.ELYSIUM`. **100120 did not fire** — the scoped roast never touched the honey SPN |
| 3 | Yes | 100133, +7 s (event 02:36:19Z, finding 02:36:26Z) | Level high, T1078.002; 4624 LogonType 3, `AuthenticationPackageName NTLM`, `TargetUserName svc-sql`, `IpAddress 10.0.30.32`, on `bahamut` |

A second 100123 fired at 02:35:05Z for a `getST` run as `svc-sql` itself — incidental
to fetching a ticket with the account's own credential, not a separate finding.

| Source | Saw it? | Where | Notes |
| --- | --- | --- | --- |
| Zeek (`fenrir`) | Not examined | — | The run's focus was the Wazuh rule path on 5.0; the sibling runs already record Zeek's view of a roast |
| Suricata (`morpheus`) | No | — | By design: intra-VLAN 30, never reaches the firewall chokepoint |

## Gaps and fixes

- **No detection gap.** All three target rules fired on the live 5.0 estate, and
  100120 correctly stayed quiet for the scoped roast. The two gaps the 2026-12-15
  exercise accepted are both closed: the single-account roast by 100123, and the
  credential reuse by 100133 (added in
  [#2565](https://github.com/Gerrrt/HomeLab/pull/2565)). 100103 is now confirmed on
  5.0, not only on 4.x. The re-run answers the last of #2324's three points.
- **Out of scope, still open.** 100133 names the `svc-` weakness accounts only, so
  an ordinary user's relayed or reused credential raises nothing; that is the NTLM
  relay gap, [#2433](https://github.com/Gerrrt/HomeLab/issues/2433).

## Lessons

- **AES-only held on the roast.** The scoped roast's ticket came back
  `TicketEncryptionType 0x12` (AES256), not the RC4 the 2026-12-15 run saw before
  [ADR-0218](../adr/0218-make-the-lab-service-accounts-aes-only.md) was applied. The
  premise that run disproved is now enforced, and the roast yields an AES hash.
- **The quiet reuse of 2026-12-15 is no longer quiet.** Signing in as the cracked
  `svc-sql` from `ragnarok` raised 100133 within seconds. Detecting the touch is
  still not preventing the theft — the crack, when it is run, happens offline — but
  the sign-in that follows now leaves a mark.
- **Replay proves a rule; a live event proves the decoder and the pipeline.** 100103,
  100123 and 100133 all passed CI replay before this run; only the lab showed the
  custom decoder parsing a real 5136, 4769 and 4624 end to end into a finding.
