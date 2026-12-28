# 2026-12-27: Classic constrained delegation (S4U2Self → S4U2Proxy) to CIFS/titan

**Date:** 2026-12-27 (lab-local evening; the S4U exchange lands 2026-12-28 UTC —
see *Scope*) · **Operator:** Garrett · **Issue:** #1480 (parent #449) ·
**Re-run of:** *none*

> Objective, Scope, Techniques and Expected detections were written before the
> run so the result could not shape the expectation. Observed, Gaps and Lessons
> are filled in from what the sensors actually showed.

## Objective

Run classic (Kerberos-only) constrained delegation abuse end to end against the
lab Active Directory — collect the path, mint a service ticket as a privileged
user through S4U2Self → S4U2Proxy, and reuse it against `CIFS/titan` — and check
the two detections the lab is built to raise:

- the **config tripwire** when `msDS-AllowedToDelegateTo` is set on the
  delegating account, as the weakness is enabled (Wazuh 100102); and
- the **use rule** when a delegated ticket is issued — a 4769 granted with the
  *Transmitted Services* field filled in, the S4U2Proxy hallmark (Wazuh 100124,
  MITRE T1558, shared with the `rbcd` exercise).

The weakness is deliberately Kerberos-only: `TRUSTED_TO_AUTH_FOR_DELEGATION`
(protocol transition) is **not** set on the account
([ADR-0083](../adr/0083-give-the-lab-domain-its-deliberate-weaknesses-as-switchable-tags.md)).
The run also tests what that means for the attack in practice (the caveat under
*Techniques*).

## Scope

- **Attacker:** `ragnarok` (Kali) at `10.0.30.32` on VLAN 30, from a domain
  foothold. Tooling: SharpHound (collection), BloodHound CE (path), impacket's
  `getST` and `secretsdump`.
- **Targets:** `bahamut` (PDC emulator, `10.0.30.50`), which issues the S4U
  tickets; the delegating service account `svc-web` (created and enabled for
  this run, SPN `HTTP/web.<lab domain>`, AES-only); `titan` (file server,
  `10.0.30.52`), the delegation target `CIFS/titan.<lab domain>`. `titan` itself
  is never modified by the role.
- **Window (UTC):** snapshots `2026-12-28 00:05Z`; weakness enabled shortly
  after; the S4U exchange at `2026-12-28T01:35:11Z`. Saruman's local clock read
  `17:05` at snapshot time — pull the lab Loki by **UTC**, which is what its
  streams carry.
- **Lab state:** `weakness_cd` enabled (`present`) for the run — this creates
  `svc-web` in `OU=Tier1` with its SPN and AES-only enctypes (`0x18`,
  [ADR-0218](../adr/0218-make-the-lab-service-accounts-aes-only.md)) and sets
  `msDS-AllowedToDelegateTo = CIFS/titan.<lab domain>`. Nothing silenced. All
  other weakness tags off. (Concurrent, unrelated: the SOC box was mid Wazuh-5
  cutover and six-guest Sysmon 15.31 / windows_exporter 0.32.2 upgrades had just
  completed — see *Gaps*.)

## Techniques

One row per step, in the order run. Describe the activity, not the payload.

| # | Time | ATT&CK ID | Technique | Tool | What was done |
| --- | --- | --- | --- | --- | --- |
| 1 | — | T1087.002 | Account discovery (domain) | SharpHound → BloodHound CE | Collected the domain; found the edge `SVC-WEB -[AllowedToDelegate]-> TITAN` |
| 2 | 01:35Z | T1558 | S4U2Self → S4U2Proxy | `impacket-getST` | As `svc-web`, `-spn cifs/titan… -impersonate Administrator`: minted a `CIFS/titan` service ticket as `Administrator` |
| 3 | — | T1550.003 | Pass the ticket | `KRB5CCNAME` + `-k` | Presented the minted ticket to `titan` over SMB as `Administrator` |
| 4 | — | T1003.002 | OS credential dumping (SAM) | `impacket-secretsdump -k` | Dumped `titan`'s local secrets through the impersonated session |

**The protocol-transition caveat.** Because `svc-web` has classic constrained
delegation only (no `TRUSTED_TO_AUTH_FOR_DELEGATION`), it cannot do protocol
transition. `getST -impersonate` drives S4U2Self to obtain a ticket for the
impersonated user, but without protocol transition that S4U2Self ticket is **not
forwardable**, and a strict KDC can refuse the following S4U2Proxy. If step 2 is
refused on that ground, the fallback is to supply an already-forwardable service
ticket for the target user (captured, or minted where that user has
authenticated to `svc-web`) and let `getST` run S4U2Proxy from it. Both paths end
in the same S4U2Proxy 4769 at `bahamut` — so the 100124 detection below is the
same either way. Record which path step 2 actually took.

## Expected detections

Written before the run, from the lab's design.

| # | Source | Expected rule or signal |
| --- | --- | --- |
| enable | Wazuh | 100102 (level 10, event 5136 — `allowedToDelegateTo` set on `svc-web`) as the weakness is enabled: the config tripwire. Added via the enable run, not by the attacker |
| 1 | — | SharpHound's LDAP pull raises no rule; archived only, as for a roast's enumeration |
| 2 | Wazuh | 100124 (level 12, event 4769 granted with *Transmitted Services* filled) on `bahamut` when the delegated ticket is issued — the S4U2Proxy leg. MITRE T1558 |
| 2 | — | The S4U2Self leg alone leaves *Transmitted Services* empty and is **not** seen (the rule's own premise); only S4U2Proxy trips 100124 |
| 4 | — | `secretsdump` as the impersonated `Administrator` on `titan`: expected to be a clean reuse with no scoped alert — the credential-access gap to confirm |
| net | Zeek (`fenrir`) | **Network-evidence row — always present.** `kerberos.log` should carry the TGS-REQ/REP for `cifs/titan` from `10.0.30.32` (the S4U exchange). Query the **lab's Loki on `alexander`** (`localhost:3100`), `{job="zeek", log_type="kerberos"} \| json` — the SMB reuse shows under `log_type="smb_mapping"`/`dce_rpc`. Not `prometheus`'s Loki, which carries no Zeek stream |
| net | Suricata (`morpheus`) | **Network-evidence row — always present.** Expected: **nothing**. `ragnarok → bahamut → titan` is all intra-VLAN-30 and never crosses `morpheus` (no `igc0.30` interface), so Suricata has no traffic to alert on |

## Observed

The attack reached step 2 and **stopped there**: the S4U2Proxy was refused, so
steps 3–4 were never run. Step 1 (graph collection) was skipped this run — the
edge was taken as given from `verify.yml` and the role, not re-confirmed in
BloodHound. The headline result is the protocol-transition caveat made real:
**S4U2Self granted, S4U2Proxy refused with `KDC_ERR_BADOPTION`.**

| # | Detected? | Where, and how long after the step | Notes |
| --- | --- | --- | --- |
| enable | Not confirmed server-side | — | The delegation was set (role `changed=2`; `verify.yml -e weakness_cd_state=present` passes `cd matches its toggle`). The 100102 alert itself was **not** read: the Wazuh manager was mid 5.x cutover and `/var/ossec/logs/alerts/` was absent from the CLI. Confirm on the `soc-wazuh-dashboard` (odin) |
| 1 | Not run | — | SharpHound/BloodHound collection skipped this run |
| 2 | **No (100124)** | — | S4U2Proxy was **refused**, so there is no granted 4769 with *Transmitted Services* for 100124 to match. The S4U2Self leg (TGS to `svc-web`'s own SPN) **was** granted and may have raised **100123** (a 4769 for a user-account service) — confirm on the dashboard |
| 4 | Not reached | — | No minted ticket → no pass-the-ticket, no `secretsdump`. The credential-access reuse never happened |

| Source | Saw it? | Where, and how long after the step | Notes |
| --- | --- | --- | --- |
| Zeek (`fenrir`) | **Yes** | lab Loki on `alexander`, in near-real-time | `kerberos.log`, `10.0.30.32 → 10.0.30.50` at `2026-12-28T01:35:11Z`: `AS` TGT for `svc-web` (after the normal `KDC_ERR_PREAUTH_REQUIRED`) → **granted**; `TGS svc-web → Administrator/ad.matrix.elysium` (**S4U2Self**) → **granted**; `TGS cifs/titan.ad.matrix.elysium` (**S4U2Proxy**) → **false, `KDC_ERR_BADOPTION`**. No `smb_mapping`/`dce_rpc` from `.32` to `.52` — the reuse never occurred. (The benign `cifs/titan` TGS+AP from `.54`/`.55` in the window is normal authgen traffic.) |
| Suricata (`morpheus`) | Expected nothing; not confirmed this run | — | Intra-VLAN-30, so none expected. Confirm the pfSense *Services → Suricata → Alerts* view is empty for the window |

**Rollback — complete.** `ansible-playbook lab-domain.yml --tags cd` (default
`absent`): the one delete task ran `changed` on `bahamut` while the enable-guard
and the `allowedToDelegateTo` write both skipped — `svc-web` removed, `titan`
untouched (`bahamut ok=3 changed=1 skipped=2 failed=0`). Plain
`verify.yml`: `titan: 32 checks hold`, `leviathan: 43`, and `cd matches its
toggle` holds — now because both the account and the attribute are gone (the
four failing hosts are again the by-design LAPS/gMSA set, not `cd`). Snapshots
`pre-cd` on VMs 150–155 then dropped on Saruman (`qm delsnapshot`); `qm
listsnapshot` shows only `current` on each, releasing the COW pressure on the
`large_data` thin pool. The domain is back to baseline.

What rollback does **not** show: the SOC-side "signal goes away" confirmation.
Removing `allowedToDelegateTo` writes another 5136, so the clean state is
attested here by `verify.yml`, not by a Wazuh query — that re-check stays
dashboard-pending behind the Wazuh-5 cutover (see *Gaps*).

## Gaps and fixes

- **100124 was not exercised — by design, not a detector miss.** Kerberos-only
  CD refuses the naive S4U2Self → S4U2Proxy path, so the use rule has no granted
  S4U2Proxy to fire on. Lighting 100124 **live** needs either the
  protocol-transition variant (`TRUSTED_TO_AUTH_FOR_DELEGATION`, the ADR-0083
  note) or an already-forwardable evidence ticket fed to `getST -additional-ticket`
  — neither available in this `cd`-only config. 100124 therefore remains proved
  only on replayed events (`weakness-use.json`) for the `cd` path. A dedicated
  follow-up run (captured ticket, or the protocol-transition variant) would close
  this; tracked under #1480 / #449.
- **Wazuh confirmation was blocked by the Wazuh-5 cutover.** The manager
  container had no `/var/ossec/logs/alerts/` and `wazuh-control`/`VERSION`
  returned nothing from the CLI, so 100102 / 100123 / 100124 presence was
  **inferred from Zeek and rule semantics, not confirmed server-side**. Fix:
  re-pull the alerts from the dashboard once the cutover settles, and re-validate
  all three `cd` rules against live events post-cutover (the replayed-event tests
  alone do not cover the new pipeline).
- **The graph-level check was skipped.** The `SVC-WEB -[AllowedToDelegate]-> TITAN`
  edge was not re-confirmed in BloodHound this run (collector run is #451); only
  `verify.yml` and the role attest the attribute.

## Lessons

- **Kerberos-only constrained delegation resists the naive `getST -impersonate`
  abuse.** S4U2Self succeeds but returns a **non-forwardable** ticket, and the
  KDC refuses S4U2Proxy with `KDC_ERR_BADOPTION`. The block is the
  forwardable-flag check from the missing `TRUSTED_TO_AUTH_FOR_DELEGATION`, not
  the AES-only enctype — enctype is incidental here.
- **The detection that actually fires for this weakness in practice is the enable
  tripwire (100102), not the use rule (100124).** 100124 needs a granted
  S4U2Proxy, which this configuration deliberately denies.
- **A stalled S4U attempt still leaves a secondary signal.** The S4U2Self leg to
  `svc-web`'s own SPN is a 4769 for a user-account service and can raise 100123,
  even when 100124 stays silent — worth watching for CD attempts that fail at
  S4U2Proxy.
- **Network telemetry carried the exercise when the SOC box could not.** Zeek on
  the lab Loki (`alexander`) gave a complete, KDC-independent view of the whole
  S4U exchange — including the exact `KDC_ERR_BADOPTION` — while the Wazuh
  manager was unavailable mid-cutover. It earned its standing network-evidence row.
- **Operational:** pull lab detections by **UTC** (the lab Loki is UTC; the
  hypervisor clock is local), and do not run heavy writes while `pre-cd`
  snapshots sit on the overprovisioned `large_data` thin pool (66% full, VG has
  no free extents to auto-extend).
