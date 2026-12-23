# 2026-12-23: AS-REP roasting the lab domain

**Date:** 2026-12-23 · **Operator:** you · **Issue:** #1476 ·
**Re-run of:** *none*

## Objective

Enable the `asreproast` weakness, roast the account from `ragnarok`, crack it
offline and reuse the credential — then compare what the estate saw against a
run sheet that predicted the roast and the reuse would both be quiet gaps. The
point of the exercise was that prediction, and it was wrong on two of three.

## Scope

- **Attacker:** `ragnarok` (Kali VM, `10.0.30.32`), not domain-joined, so
  `GetNPUsers.py` is given `-dc-ip 10.0.30.50`.
- **Targets:** `bahamut` (DC, `10.0.30.50`) issues and logs the AS-REP; the
  roastable account `svc-backup` (`OU=Tier1`) lives on the lab domain
  `ad.matrix.elysium`.
- **Window:** 2026-12-23, 05:04–05:26 UTC. Lab domain only.
- **Lab state:** `asreproast` on. `kerberoast` and `rbcd` were also on from
  two separate exercises in progress that day
  ([ADR-0083](../adr/0083-give-the-lab-domain-its-deliberate-weaknesses-as-switchable-tags.md)).
  The domain is AES-only
  ([ADR-0218](../adr/0218-make-the-lab-service-accounts-aes-only.md)).

## Techniques

One row per attacker step. The enable (disabling pre-auth) is lab setup, not an
attack step; its detection is the first row of *Observed*.

| # | Time (UTC) | ATT&CK ID | Technique | Tool | What was done |
| --- | --- | --- | --- | --- | --- |
| 1 | 05:18 | T1558.004 | AS-REP Roasting | `GetNPUsers.py` | Requested an AS-REP for `svc-backup` (pre-auth disabled) from `ragnarok`, capturing the AES256-encrypted blob |
| 2 | 05:19 | T1110.002 | Password Cracking | `hashcat -m 32200` | Cracked the captured AS-REP offline on `ragnarok`; recovered the password in 32 s |
| 3 | 05:21 | T1078.002 | Valid Accounts: Domain Accounts | NetExec (`nxc smb`) | Authenticated to the DC with the recovered credential |

## Expected detections

Written before the run, from the #1476 run sheet. The hypothesis was that only
the config change would alert; it proved wrong on rows 2 and 3 — see *Observed*.

| # | Source | Expected rule or signal |
| --- | --- | --- |
| 1 | Wazuh | Disabling pre-auth on `svc-backup` (4738) raises **100100** — expected to fire |
| 2 | Wazuh | The roast itself (4768 issued without pre-auth) — run sheet expected **nothing** |
| 3 | Wazuh | Reuse of the cracked credential (4624) — run sheet expected **nothing**, an ordinary logon |
| 4 | Zeek (`fenrir`) | `kerberos.log` AS-REQ for `svc-backup` from `ragnarok`; `ntlm.log` on the reuse |
| 5 | Suricata (`morpheus`) | **Nothing.** `ragnarok` and the DC are both on VLAN 30, so the traffic is intra-subnet and never crosses the firewall chokepoint ([ADR-0006](../adr/0006-detect-at-the-chokepoint.md)) |

## Observed

| # | Detected? | Where, and how long after the step | Notes |
| --- | --- | --- | --- |
| 1 | Yes | **100100**, Wazuh on `odin`, +25 s | level 10, T1558.004; 4738 on `bahamut`, "pre-auth disabled on svc-backup: AS-REP roastable", subject Administrator |
| 2 | Yes — **contradicts the hypothesis** | **100122**, +4 s | level 12; 4768 for `svc-backup` with no pre-auth; names the attacker `::ffff:10.0.30.32`. The roast *is* detected |
| 3 | Yes — **contradicts the hypothesis** | **92652**, +5 s | level 6; 4624 NTLM remote logon, "possible pass-the-hash". The reuse *is* detected |

The crack (step 2) ran offline on `ragnarok` and is invisible to the estate by
nature; no detection was expected or seen for it. The AS-REP came back etype 18
(AES256) with no RC4 fallback, cracked with `-m 32200` — the AES-only premise of
ADR-0218 held.

The network sensors each get a row, even for a "No":

| Source | Saw it? | Where, and how long after the step | Notes |
| --- | --- | --- | --- |
| Zeek (`fenrir`) | Yes | lab Loki `{job="zeek",host="fenrir"}`, +3 s | `kerberos.log`: AS `10.0.30.32 → 10.0.30.50`, client `svc-backup`, service `krbtgt`, success — the roast. `ntlm.log`: success on the reuse. `conn.log`: the sessions |
| Suricata (`morpheus`) | No | — | By design: the roast is intra-VLAN 30 and never reaches the firewall chokepoint, and Suricata does not ship to the lab Loki. A "No" that is the architecture working, not a miss |

## Gaps and fixes

No detection gap this run: all three estate-visible phases fired, and the two
the run sheet called gaps were the ones already covered by rule **100122** —
the rule existed on `odin` but was absent from the behind-`main` checkout the
run sheet was drafted against.

One path was **not exercised**: the roast captured a *granted* AES AS-REP, not a
refused RC4 one. The sibling run
[2026-12-23 RC4 Kerberoast](2026-12-23-rc4-kerberoast-refusal.md) found that an
RC4 request the AES-only KDC refuses names no account, blinding the
service-name-keyed rules (closed there by rule 100131). The AS-REP refused path
(a forced-RC4 `GetNPUsers`) may share that blindness against 100122, which keys
on the 4768 no-pre-auth event. A future run should force RC4 and check whether
anything fires. No issue opened; this record links the open question.

## Lessons

- **Predict against the live rule set, not a stale checkout.** The run sheet's
  central claim — roast and reuse are quiet gaps — came from reading
  `odin:/var/ossec/etc/rules/local_rules.xml` in a checkout behind `main` that
  predated 100122. The live estate detected all three phases.
- **AES-only held.** The AS-REP was etype 18 (AES256); the crack used `-m 32200`
  with no RC4 downgrade available, confirming ADR-0218 end to end.
- **Intra-VLAN attacks are Zeek's to catch, not Suricata's.** Same-subnet lab
  traffic never crosses the chokepoint, so the mirrored-bridge sensor is the
  only network witness — fill the Suricata row with the reason, not a blank.
