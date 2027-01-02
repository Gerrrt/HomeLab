# 2027-01-01: Constrained delegation, S4U2Proxy granted on Wazuh 5.0

> [!IMPORTANT]
> **DRAFT — pre-run.** Objective, Scope, Techniques and Expected detections are
> written before the run so the result cannot shape the expectation, as the
> exercise rules require. *Observed*, *Gaps and fixes* and *Lessons* are the
> empty scaffold, to be filled from what the sensors actually showed. Before
> finalizing: **rename this file to the actual run date** if the run does not
> land on 2027-01-01, and fill the three sections below from the outputs. The
> operator aid with the exact commands is the run sheet handed over alongside
> this file; it is not committed.

**Date:** 2027-01-01 (set to the run day) · **Operator:** Garrett ·
**Issue:** #2569 (parent #449) ·
**Re-run of:** [2026-12-27 Kerberos-only constrained delegation, refused at S4U2Proxy](2026-12-27-kerberos-only-cd-s4u2proxy-refused.md)

## Objective

Re-run classic constrained delegation against the lab domain on the now-settled
Wazuh 5.0 estate, and close the three things the
[2026-12-27 run](2026-12-27-kerberos-only-cd-s4u2proxy-refused.md) left open when
the SOC was mid 5.x cutover and the graph step was skipped:

- **Read `homelab-100102` and `homelab-100123` server-side**, not inferred from
  Zeek and rule semantics. 100102 is the config tripwire at enable (a 4738/4742
  naming a target in `msDS-AllowedToDelegateTo`); 100123 is the S4U2Self leg (a
  4769 for `svc-web`'s own SPN, a user-account service, with *Transmitted
  Services* empty).
- **Make `homelab-100124` fire** — the use rule, a granted 4769 with *Transmitted
  Services* filled, which needs a **granted** S4U2Proxy. Kerberos-only CD refuses
  the naive `getST -impersonate` path (the 2026-12-27 result), so this run
  supplies an already-forwardable service ticket for the impersonated user to
  `getST -additional-ticket` and runs S4U2Proxy from it. This is the first live
  fire of 100124 on the constrained-delegation path; the `rbcd` sibling proved it
  on resource-based delegation on [2026-12-23](2026-12-23-rbcd.md).
- **Re-confirm the BloodHound edge** `SVC-WEB -[AllowedToDelegate]-> TITAN` while
  the tag is on, and that it is gone once the tag is off.

The weakness stays Kerberos-only: `TRUSTED_TO_AUTH_FOR_DELEGATION` (protocol
transition) is **not** set, as
[ADR-0083](../adr/0083-give-the-lab-domain-its-deliberate-weaknesses-as-switchable-tags.md)
ships it. ADR-0083 allows that variant as a one-line addition if an exercise
wants it; this run does not take it — the additional-ticket method grants
S4U2Proxy without mutating the deliberate design. The protocol-transition variant
is left as a named follow-up.

## Scope

- **Attacker:** `ragnarok` (Kali) at `10.0.30.32` on VLAN 30, from a domain
  foothold. Tooling: impacket's `getST` (with `-additional-ticket`) and
  `secretsdump`.
- **Collection host:** `carbuncle` (`10.0.30.54`), at the Proxmox console as
  `AD\acooper`, running SharpHound (CE) into `eden` — the lab's BloodHound guest
  ([ADR-0213](../adr/0213-give-the-range-its-own-bloodhound-guest-and-ship-zips-to-it.md)).
  Windows SSPI is the only collector that binds: the DCs enforce LDAP signing and
  carry no LDAPS certificate.
- **Targets:** `bahamut` (PDC emulator and KDC, `10.0.30.50`), which issues and
  logs the S4U tickets; the delegating service account `svc-web` (its own SPN
  `HTTP/web.ad.matrix.elysium`, AES-only per
  [ADR-0218](../adr/0218-make-the-lab-service-accounts-aes-only.md)); `titan`
  (file server, `10.0.30.52`), the delegation target `CIFS/titan.ad.matrix.elysium`.
  `titan` is never modified by the role.
- **Window:** set when the run happens; pull every detection by **UTC** (the lab
  Loki is UTC, the hypervisor clock is local — the 2026-12-27 lesson).
- **Lab state:** `weakness_cd` enabled (`present`) for the run, from a clean
  `absent`; the honey account on as always; nothing silenced; all other weakness
  tags off. Wazuh 5.0 on `odin`.

## Techniques

One row per step, in the order run. Describe the activity, not the payload.

| # | Time (UTC) | ATT&CK ID | Technique | Tool | What was done |
| --- | --- | --- | --- | --- | --- |
| 0 | — | — | Lab setup (enable) | ansible | Applied `cd=present`: created `svc-web` (own SPN, AES-only) and set `msDS-AllowedToDelegateTo = CIFS/titan…` — the enable run, not an attacker step |
| 1 | — | T1087.002 | Account discovery (domain) | SharpHound → BloodHound CE | Collected the domain into `eden`; asserted the `SVC-WEB -[AllowedToDelegate]-> TITAN` edge present |
| 2 | — | T1558 | S4U2Self (leg) | `impacket-getST` | As `svc-web`, the S4U2Self leg to its own SPN — the 4769 for a user-account service |
| 3 | — | T1558 | S4U2Proxy from an additional ticket | `impacket-getST -additional-ticket` | Fed an already-forwardable service ticket for `Administrator` (to `svc-web`'s SPN) to `getST`, which ran S4U2Proxy for `CIFS/titan` as `Administrator` — the **granted** delegated ticket |
| 4 | — | T1550.003 | Pass the ticket | `KRB5CCNAME` + `-k` | Presented the minted `CIFS/titan` ticket to `titan` over SMB as `Administrator` |
| 5 | — | T1003.002 | OS credential dumping (SAM) | `impacket-secretsdump -k` | Dumped `titan`'s local secrets through the impersonated session |
| 6 | — | — | Teardown (disable) | ansible | Applied `cd` default (`absent`): deleted `svc-web` and the delegation with it; `titan` untouched. Then re-collected the graph to confirm the edge is gone |

**Why the additional ticket.** Classic Kerberos-only CD (no
`TRUSTED_TO_AUTH_FOR_DELEGATION`) returns a non-forwardable S4U2Self ticket, and
a strict KDC refuses the following S4U2Proxy with `KDC_ERR_BADOPTION` — exactly
what 2026-12-27 recorded. Supplying an already-forwardable service ticket for the
target user to `getST -additional-ticket` gives S4U2Proxy a forwardable ticket to
work from, so it is granted and the delegated 4769 carries *Transmitted
Services*. Record which ticket was supplied and how it was obtained.

## Expected detections

Written before the run, from the live 5.0 rule set.

| # | Source | Expected rule or signal |
| --- | --- | --- |
| 0 | Wazuh | **`homelab-100102`** (level high, 4738/4742 naming a target in `msDS-AllowedToDelegateTo`) at enable: the config tripwire the 2026-12-27 run never read |
| 1 | BloodHound | The `SVC-WEB@AD.MATRIX.ELYSIUM -[AllowedToDelegate]-> TITAN.AD.MATRIX.ELYSIUM` edge present; `assert --present cd` row `ok` |
| 6 | BloodHound | After disabling `cd` and re-collecting: the same edge **absent** — plain `assert` (no `--present cd`) `ok`, and `diff` shows only the `cd` edge leaving. Clearing `msDS-AllowedToDelegateTo` writes a 5136 that `homelab-100102`'s `filter_unset` deliberately does **not** fire on, so "edge gone" rests on BloodHound + `verify.yml`, not a Wazuh clear alert |
| 2 | Wazuh | **`homelab-100123`** (level high, 4769 for a user-account service, *Transmitted Services* empty) on the S4U2Self leg to `svc-web`'s own SPN |
| 3 | Wazuh | **`homelab-100124`** (level high, 4769 `Status 0x0` with *Transmitted Services* filled) on the granted S4U2Proxy — the first live fire of this rule on the CD path |
| 5 | — | `secretsdump` as the impersonated `Administrator` on `titan`: expected a clean reuse with no scoped alert — the credential-access gap, as in the `rbcd` run |
| net | Zeek (`fenrir`) | **Network-evidence row — always present.** `kerberos.log` via the `alexander` Loki (`{job="zeek", log_type="kerberos"} \| json`, by UTC): the S4U exchange for `cifs/titan` from `10.0.30.32`, with S4U2Proxy now **granted** (contrast the 2026-12-27 `KDC_ERR_BADOPTION`), and `smb_mapping`/`dce_rpc` for the `.32 → .52` reuse |
| net | Suricata (`morpheus`) | **Network-evidence row — always present.** Expected: **nothing**. `ragnarok → bahamut → titan` is all intra-VLAN-30 and never crosses the chokepoint ([ADR-0006](../adr/0006-detect-at-the-chokepoint.md), [ADR-0014](../adr/0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md)) |

## Observed

> Fill from the run. The network sensors each get their own row below, even when
> nothing fired: a blank here is a gap in the exercise, not a clean result.

| # | Detected? | Where, and how long after the step | Notes |
| --- | --- | --- | --- |
| 0 | | | |
| 1 | | | |
| 2 | | | |
| 3 | | | |
| 5 | | | |
| 6 | | | |

| Source | Saw it? | Where, and how long after the step | Notes |
| --- | --- | --- | --- |
| Zeek (`fenrir`) | | | |
| Suricata (`morpheus`) | | | |

## Gaps and fixes

> For every *No* or *Partly* above: why it was missed, and what changes. Each fix
> links the issue or PR that makes it. If 100124 fired as intended and the edge
> appeared and cleared, say so — an exercise that finds no gap still proves the
> detections on a date.

## Lessons

> What this exercise taught, in a few lines.
