# 2026-12-15: Kerberoasting the lab domain, with the AES-only premise under test

**Date:** 2026-12-15 · **Operator:** Garrett · **Issue:** *none* ·
**Re-run of:** *none*

## Objective

The first offensive exercise against the lab Active Directory. It runs a
Kerberoast (T1558.003) end to end — enumerate SPNs, request service tickets,
extract, crack offline, reuse — and checks the detections the lab is built to
raise: the config tripwire when the SPN is added
([ADR-0083](../adr/0083-give-the-lab-domain-its-deliberate-weaknesses-as-switchable-tags.md)),
and rule 100120 on the honey account `svc-veeam`
([ADR-0188](0188-plant-a-honey-account-in-the-lab-domain.md),
[ADR-0194](../adr/0194-audit-failed-kerberos-service-ticket-requests-on-the-dcs.md)).
It also tests ADR-0194's stated premise that "the lab's accounts are AES-only."

## Scope

- **Attacker:** `ragnarok` (Kali) at `10.0.30.32` on VLAN 30, from a low-
  privilege domain foothold (a population account). Tooling: impacket's
  `GetUserSPNs.py`, NetExec, hashcat.
- **Targets:** `bahamut` (PDC emulator, `10.0.30.50`), which issues the
  tickets; the roast target `svc-sql` (enabled for this run); the honey account
  `svc-veeam` (present by default).
- **Window:** 2026-12-16 ~02:00–02:30Z (the evening of 2026-12-15 local).
- **Lab state:** `weakness_kerberoast` enabled (`present`) for the run; the
  honey account on as always; nothing silenced.

## Techniques

One row per step, in the order run.

| # | ATT&CK ID | Technique | Tool | What was done |
| --- | --- | --- | --- | --- |
| 1 | T1558.003 | Kerberoasting (enumerate) | `GetUserSPNs.py` | Listed the SPN-bearing accounts: `svc-sql` and the honey `svc-veeam` |
| 2 | T1558.003 | Kerberoasting (request, default) | `GetUserSPNs.py -request` | Asked for the service tickets; the KDC refused with `KDC_ERR_ETYPE_NOSUPP` |
| 3 | T1558.003 | Kerberoasting (request, AES TGT) | `GetUserSPNs.py -request -no-rc4` | Obtained an AES ticket-granting ticket, then the service tickets, extracted for offline work |
| 4 | T1110.002 | Password cracking (offline) | `hashcat` | Cracked the `svc-sql` ticket offline; `svc-veeam`'s never cracks |
| 5 | T1078.002 | Valid accounts (domain) | NetExec | Authenticated over SMB to the DC as the cracked `svc-sql` |

Step 2's default path forces an RC4 ticket-granting ticket, which an AES-only
domain refuses — so no ticket comes out at all. Step 3's `-no-rc4` uses an AES
TGT and does return tickets. The service tickets it returned are the finding
below.

## Expected detections

Written from the lab's design before the run.

| # | Source | Expected rule or signal |
| --- | --- | --- |
| 1 | Wazuh | 100103 (event 5136, an SPN added to a user) when the weakness is enabled — the config tripwire |
| 2–3 | Wazuh | 100120 (event 4769 naming the honey SPN, success *or* failure), because a broad roast requests every SPN account's ticket, the honey included |
| 2–3 | — | A ticket for `svc-sql` alone raises nothing: no rule is scoped to it, and its 4769 is archived only |
| 4 | — | Nothing. Offline cracking happens on the attacker, off the estate |
| 5 | — | A clean 4624/4768 as a real service account, no alert — the credential-reuse gap |

## Observed

| # | Detected? | Where, and how long after | Notes |
| --- | --- | --- | --- |
| 1 | Not checked | — | The SPN was added via the enable run; `odin` was not queried for 100103 this time |
| 2–3 | Yes | Wazuh 100120 on `odin`, within a minute | Level 12, mail raised, on `bahamut`, from `10.0.30.32`; a granted 4769 (status `0x0`) for the honey SPN |
| 2–3 | As expected | — | `svc-sql`'s own ticket raised no alert |
| 4 | As expected | — | No estate signal |
| 5 | As expected | — | SMB auth succeeded as `svc-sql` with no alert |

**The finding.** The service tickets came back **RC4** (`etype 23`), not AES,
for both `svc-sql` and `svc-veeam`. The 100120 alert's own payload showed why:
the honey's `serviceAvailableKeys` listed RC4 beside the AES suites, and
`msDS-SupportedEncryptionTypes` read `0x0 (N/A)` on the account, the service and
the DC. The lab was not AES-only — ADR-0194's premise, and the runbook's §5a
line, were never enforced by any role.

## Gaps and fixes

- **The AES-only premise was unenforced — the lab issued RC4 service tickets.**
  No role set `msDS-SupportedEncryptionTypes`, no domain default narrowed the
  etypes, so the KDC offered RC4. Fixed by
  [ADR-0218](../adr/0218-make-the-lab-service-accounts-aes-only.md) (this PR):
  every service account is created AES-only (`0x18`), with a `verify.yml`
  assertion. After it, the default-RC4 roast of step 2 is refused as a failed
  4769 — which now itself fires 100120, exactly as ADR-0194 intended — and the
  `-no-rc4` roast of step 3 returns an AES ticket (hashcat `-m 19700`), not RC4.
- **A scoped roast and the credential reuse are quiet, by design.** A roast
  narrowed to one real service account (not the honey), and signing in as a
  cracked service account, raise no alert. The honey is the tripwire for a
  *broad* roast; a targeted single-SPN request and the reuse of a weak service
  credential are accepted gaps the honey does not cover. Not fixed here.
- **The target's password was first too strong to crack.** The operator's
  weak-password value did not fall to a stock wordlist; it was reset to a
  genuinely crackable value and the roast re-run so the exercise could complete.

## Lessons

- Against a domain believed AES-only, the common roasting tools downgrade to
  RC4 for the TGT and are refused outright; `-no-rc4` (an AES TGT) is what gets
  any ticket. Reaching for it here is what exposed that the *service* tickets
  were RC4 — i.e. that the premise was never true. Running the attack found a
  config gap that reading the ADR did not.
- The honey `svc-veeam` is the reliable net: a broad roast always touches it, so
  100120 fires whether the request is an RC4 refusal or an AES grant. It caught
  this run end to end — DC → agent → manager → alert, level 12, with mail —
  which confirms ADR-0194's audit change works on a live event.
- 100120 firing does not mean the roast failed. It fired on a *granted* RC4
  ticket here; the alert is the tripwire, the crack happened anyway offline, and
  the reuse that followed was silent. Detection of the touch is not prevention
  of the theft.
