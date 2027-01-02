# ADR-0246: Trial Elastic Defend on the range for one campaign

**Status:** Accepted · 2027-01 · builds item 6 of
[ADR-0226](0226-order-the-red-team-additions-to-the-lab.md), the EDR beyond
Defender, and sets a time-limited exception to
[ADR-0215](0215-add-defender-on-windows-targets-on-gandalfs-no-egress-bridge.md)'s
"Defender stays enabled" for the trial's two targets

## Context

[ADR-0226](0226-order-the-red-team-additions-to-the-lab.md) is the order for
the lab's red-team additions. Item 6, last in that order, is an EDR beyond
Defender: a target that detects process, memory and behaviour, not just
signatures, which is what a red team meets on a real estate. ADR-0226 lists
three options and leaves the choice, the current prices and the trial terms to
this record. Issue [#2417](https://github.com/Gerrrt/HomeLab/issues/2417) asks
for one time-limited campaign on a trial, with nothing bought until it has
shown its worth.

Two things already decided bound the answer:

- [ADR-0215](0215-add-defender-on-windows-targets-on-gandalfs-no-egress-bridge.md)
  put the Windows targets `grendel` and `fafnir` on `gandalf`'s routeless
  `vmbr1` with Microsoft Defender left on, and is reopened only if a target is
  asked to sit on the estate network or to feed the SOC. Reading an EDR's
  alerts in its **own** console does neither, so a self-hosted EDR on `vmbr1`
  leaves ADR-0215 standing; a cloud EDR would give the targets a route out and
  reopen it.
- [ADR-0014](0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md)
  and [ADR-0017](0017-buy-ifrit-for-iops-and-keep-the-range-disposable.md) make
  `vmbr1` portless and routeless, and keep the range disposable.

### What the vendor pages say, read 2027-01-01

Vendor sites are not reachable from a cloud session; these come from search
results, and the runbook re-checks each against the live page before the trial
starts.

| Option | Licence | What it gives, and the catch |
| --- | --- | --- |
| **Elastic Defend, self-hosted** | 30-day trial unlocks all paid features; then Basic | Basic has malware prevention only. Behaviour, memory and ransomware protection — the point of the exercise — need Platinum, which is **closed to new self-managed customers**; only Enterprise remains, quote-only. So a "buy" is not cheap |
| LimaCharlie, cloud | Free for two sensors, then about $3 a sensor a month | Needs outbound `443` from each sensor. That is a route off `vmbr1` for two deliberately vulnerable targets, reopening ADR-0215. Mostly telemetry plus free Sigma rules, less a behavioural blocker to evade |
| Defender for Business servers, cloud | Add-on to a base plan, $3 a server a month | Cloud, same egress problem, and the same vendor as the Defender already on the targets |

The self-hosted Elastic trial is the one that teaches behavioural evasion
without giving the targets a way out. Its endpoints take their protection
artifacts from a **local mirror** (`advanced.artifacts.global.base_url` per OS
in the Defend policy), so the agents on `grendel` and `fafnir` need no internet
even while the paid protections are on.

### The one snag the design has to handle

Elastic's "Register as antivirus" makes the agent the registered AV and
**disables Microsoft Defender** — but only on Windows client editions, through
Windows Security Center, which Windows Server does not have. So on `grendel`
(Windows 11) Elastic replaces Defender cleanly, while on `fafnir` (Server 2025)
Defender keeps running unless it is removed by hand. Two AVs on one host is a
muddled test: Defender may block a step before Elastic's behavioural engine
ever sees it. The trial therefore controls Defender on both targets, which is
the exception to ADR-0215 this record sets.

## Decision

**Run one 30-day Elastic Defend campaign against `grendel` and `fafnir` from a
self-hosted Elastic server, `garm`, on `vmbr1`, then decide keep, buy or drop.
Nothing is bought, and nothing is fed to the SOC.**

### 1. The server: `garm`

- `garm`, VMID 106, a clone of Ubuntu template 901 on `gandalf`, at
  `172.30.30.106` on `vmbr1` with **no gateway**. The hound at Hel's gate,
  beside the range's other Norse names; VMID 106 is its last octet, as the
  targets' are. Declared in `tofu/guests.tf` as a `range_guest`, sitting on
  `vmbr1` through the per-guest `bridge` field that `nidhogg` (#2414) added to
  that module.
- 4 cores, 12 GiB, 100 GiB on `range`. On demand, tagged `edr`, `range`,
  `on-demand`; not `on_boot`, not backed up. The size is an estimate: Elastic
  publishes no single-node minimum, so the runbook measures it and the trial
  runs with `gjallarhorn` and the three Linux targets off.
- It runs Elasticsearch, Kibana, Fleet Server and an nginx artifact mirror from
  Elastic's own packages. It gets **no `stacks/` entry**: a 30-day trial should
  not add images to CI, the image-pin checks or the CVE tracking (ADR-0242).
- Its own host firewall: Kibana and SSH from `ragnarok` only; Fleet,
  Elasticsearch and the mirror from `.103` and `.104` only.

### 2. Off the bridge once, to seal it

`vmbr1` has no egress, so `garm` is built during one window on `vmbr0` (VLAN
30), with both Windows targets off, long enough to install the stack, the
Defend integration, the prebuilt rules and the endpoint artifacts. Then its NIC
moves back to `vmbr1` by the same procedure `grendel` and `fafnir` use
([`build-the-range-targets.md`](../runbooks/build-the-range-targets.md) §4),
and the targets' agents pull artifacts from the mirror on `garm`, not the
internet. What is declared in `tofu/` is the sealed `vmbr1` state.

### 3. Defender, the exception to ADR-0215

For the length of the trial only, and recorded here so the deviation is not
silent:

- **`grendel` (Windows 11):** Elastic is registered as antivirus, which puts
  Defender into disabled mode through Security Center.
- **`fafnir` (Server 2025):** Defender's feature is removed
  (`Uninstall-WindowsFeature Windows-Defender`), because Server has no Security
  Center for the automatic hand-off.
- Both targets are snapshotted `clean` first and rolled back after, so
  ADR-0215's "Defender stays enabled" is the state both return to. The runbook's
  teardown proves Defender is running again before `garm` is destroyed.

### 4. The campaign: one chain, two rounds

About eight steps, each named by ATT&CK ID and never by payload, run on both
targets. Round 1 in **Detect** mode records what Elastic notices; round 2 in
**Prevent** mode repeats each step and then retries it with evasion, recording
blocked, alerted or silent. Zeek and Suricata are blind to `vmbr1` by design
and are recorded as such. The chain and the blank results sheet live in the
runbook; the finished record is a new file in `docs/exercises/`.

### 5. The verdict, fixed before the run

- **Drop** if Elastic shows little beyond what Defender already did.
- **Keep on Basic** if malware prevention and the endpoint telemetry alone earn
  their 12 GiB as a range fixture.
- **Buy** only if the paid behavioural protections caught what Defender missed
  *and* the cost is acceptable — and "buy" here means an Enterprise quote or a
  cloud tier, since self-managed Platinum is closed to new customers. A buy is
  a new purchase, so it enters `docs/roadmap.md`'s *Everything still to buy*
  with its own decision.

## Alternatives considered

- **LimaCharlie, cloud.** No guest and little setup, and free for two sensors.
  Rejected: it needs outbound `443` from each sensor, which is a standing route
  off `vmbr1` for two deliberately vulnerable targets and reopens ADR-0215, and
  it leans on telemetry and Sigma rather than a behavioural blocker to evade.
- **Defender for Business servers, cloud.** Same egress problem, and it is the
  same vendor as the Defender already on the targets, so it teaches least.
- **Run it last, after items 2 to 5.** ADR-0226 lists this item sixth because
  it costs the most. It depends on none of the others, runs on `gandalf` not
  `Saruman`, and touches no shared baseline, so preparing and running it early
  blocks nothing. ADR-0226's order is unchanged; this is the one item in it
  that can move freely.
- **Feed Elastic's alerts to Wazuh.** That is the SOC integration ADR-0215
  keeps off these targets, and a 30-day trial is the wrong thing to wire into
  the SOC. Alerts are read in Kibana only.

## Consequences

- **One guest is added to `tofu/` and the current-state docs**, marked planned,
  and removed again on a *drop* or *buy* verdict. It reuses the per-guest
  `bridge` field the module already carries for `nidhogg`; `ragnarok`,
  `fimbulwinter` and `gjallarhorn` keep `vmbr0`, so their plans do not change.
- **ADR-0215 stands**, with the single, recorded, time-limited exception above.
  ADR-0029's guest count is unaffected: `garm` is a range guest on `gandalf`,
  not a lab-domain guest, and it is temporary.
- **The campaign is gated on nothing but the five preflight checks** in the
  runbook (plan creates only `garm`; `garm` and both targets have no default
  route; agents healthy and artifacts from the mirror; EICAR caught on Basic;
  memory measured with headroom).
- **Work may be wasted if the verdict is drop**, which is the trial's whole
  point: nothing is bought, and `garm` is re-clonable.

### Not confirmed, to re-check against the live pages before the trial

- Elastic's real single-node memory use, hence `garm`'s 12 GiB;
- whether Windows 11 26H2 and Server 2025 are in Elastic Defend's support
  matrix at the trial's version;
- whether starting the 30-day trial needs internet, or works offline on the
  sealed `garm`;
- the current Enterprise price, since Platinum is closed to new customers;
- that the offline artifact mirror serves `grendel` and `fafnir` with the paid
  protections on.
