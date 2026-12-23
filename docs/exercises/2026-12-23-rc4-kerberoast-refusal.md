# 2026-12-23: RC4-downgrade Kerberoast and the refused-ticket gap

**Date:** 2026-12-23 · **Operator:** you · **Issue:** none ·
**Re-run of:** [2026-12-15 Kerberoast](2026-12-15-kerberoast.md)

## Objective

Prove the four weakness-use rules fire on real Kerberoast traffic, not only on
replayed fixtures. 100122 to 100125 had never been seen on the lab. The run
confirmed 100123 on granted tickets and uncovered a gap: an RC4 request the KDC
refuses raised nothing, because the refusal names no account. That gap is now
rule 100129.

## Scope

- **Attacker:** `ragnarok` (Kali VM, 10.0.30.32), not domain-joined, so
  `GetUserSPNs.py` is given `-dc-ip 10.0.30.50`.
- **Targets:** `bahamut` (DC, 10.0.30.50) issues and logs the tickets; the SPN
  accounts `svc-sql`, `svc-rbcd` and `svc-veeam` (honey) live on the lab
  domain `ad.matrix.elysium`.
- **Window:** 2026-12-23, lab domain only.
- **Lab state:** `kerberoast` on. `rbcd` was also on (a separate exercise in
  progress), which is why `svc-rbcd` appears alongside `svc-sql`. The domain is
  AES-only ([ADR-0218](../adr/0218-make-the-lab-service-accounts-aes-only.md)).

## Techniques

| # | Time | ATT&CK ID | Technique | Tool | What was done |
| --- | --- | --- | --- | --- | --- |
| 1 | — | T1558.003 | Kerberoasting | GetUserSPNs.py | Request service tickets for every user-account SPN, forcing AES (`-no-rc4`) |
| 2 | — | T1558.003 | Kerberoasting (RC4 downgrade) | GetUserSPNs.py | Repeat without `-no-rc4`, so the client asks for RC4 |

## Expected detections

Written before the run.

| # | Source | Expected rule or signal |
| --- | --- | --- |
| 1 | Wazuh | Granted ticket for a user-account SPN raises 100123; the honey account `svc-veeam` raises 100120, not 100123 |
| 2 | Wazuh | The RC4 run, refused by the AES-only KDC, raises *something* naming the Kerberoast — this is what the run tested |
| 3 | Zeek (`fenrir`) | `kerberos.log` TGS-REQ rows for the requested SPNs — not examined this run; the focus was the Wazuh rule path |
| 4 | Suricata (`morpheus`) | Not examined this run |

## Observed

**Granted run (`-no-rc4`, AES).** Tickets issued with etype 18 (AES256) for
`svc-sql`, `svc-rbcd` and `svc-veeam`. Wazuh alerts:

- `svc-sql` → **100123** (first confirmation of 100123 on the lab).
- `svc-rbcd` → **100123**.
- `svc-veeam` → **100120** (the honey rule; 100123 correctly excluded it).

**RC4 run (no `-no-rc4`).** The KDC refused all three with
`KDC_ERR_ETYPE_NOSUPP`. The Wazuh alert counts did **not** change — no alert
fired for the refusals.

Why: the DC *does* log the refused 4769 (as an Audit Failure — no
`KdcExtraLogLevel` needed), but with the service and target names **empty**.
The manager's decoder drops an empty field, and a Wazuh `<field>` never matches
a field that is absent, so 100123 and 100120 (both keyed on the service name)
cannot fire. The only non-empty signal that distinguishes the event is
`status 0xe` with `ticketEncryptionType 0xffffffff` — the fingerprint of a
client offering only RC4 on an AES-only domain. It names neither the attacker's
target nor the victim account.

## Gap and fix

Added rule **100129** (level 12): 4769, `status 0xe`,
`ticketEncryptionType 0xffffffff`. It reports the client IP, since no account
name survives in the event. The replay fixture's refused-4769 case was
corrected at the same time: it had been written with a populated `ServiceName`
and expected 100123 — an event that cannot occur — and now carries the real
empty-name event and expects 100129.

No issue opened: the gap was closed in the same change. The AS-REP (100122)
refused path was not exercised and may have the same blindness; a future run
should check it.
