# ADR-0007: Split the security lab into a defensive estate and an offensive range

**Status:** Accepted · 2026-08

> [!NOTE]
> **The host's name.** The machine this ADR calls `ifrit` is named
> **`gandalf`** since 2026-11-07
> ([ADR-0106](0106-name-the-range-host-gandalf-and-leave-ifrit-to-its-disabled-amt.md)).
> The decision is unchanged. Only the label moved. `ifrit` now names the
> box's Intel AMT, which is disabled. The text below is left as written, per
> ADR-0001.
>
> The isolation mechanism this ADR defers in its Consequences — where `ifrit`
> goes, and whether the lab's egress is filtered — is settled by
> [ADR-0014](0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md).
> The text here is left as written, per ADR-0001.
>
> "Lab telemetry stays in the lab" (Decision, below) is amended by
> [#88](https://github.com/Gerrrt/HomeLab/issues/88), 2026-09: the
> hypervisor's *own* host agent on `Saruman` remote-writes to `10.0.99.20`
> over one unlogged pass, `10.0.30.110 → 10.0.99.20:9090,3100/tcp`, placed
> above the ADR-0014 tripwire. A DL360 with a mirrored pair of ageing disks
> is estate hardware whose health belongs with the rest of the estate's;
> what this ADR was protecting against is guest telemetry, and guests still
> get no such rule. `stacks/lab/` and its own stack are unchanged
> ([#101](https://github.com/Gerrrt/HomeLab/issues/101)). The text here is
> left as written, per ADR-0001.
>
> The two things the `stacks/lab/` sentence in the Decision leaves open — where
> a compose stack runs on a hypervisor that must not run Docker, and where
> `config.alloy`'s second `*_URL` points when no Prometheus is named — are
> settled by
> [ADR-0020](0020-run-the-lab-stack-in-a-guest-with-its-own-prometheus.md),
> 2026-09: the stack runs in a guest on `Saruman`, single-homed on VLAN 30, and
> carries its own Prometheus alongside Loki, Grafana and Alloy. Nothing here is
> amended — "lab telemetry stays in the lab" is what makes both answers follow.
> The text here is left as written, per ADR-0001.
>
> "A single mirrored pair of 7.2K disks" (Consequences, below) stopped being
> the whole of `Saruman`'s storage on 2026-09-19, when two SM863a SSDs became
> the P440ar's second logical drive, and on 2026-09-20 the constraint the
> sentence names was measured rather than assumed
> ([#527](https://github.com/Gerrrt/HomeLab/issues/527)): the mirror does
> 741 random write IOPS at queue depth 1 with the controller's cache in front
> of it, the SSD pair 7,952. The lab guest lives on the SSD pool since that
> day, and the domain [ADR-0029](0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md)
> sizes will too. The fleet is still sized against spindles, not RAM; the
> spindles are now a choice of pool. One word is wrong rather than stale: the
> pair is **SATA**, per `ssacli`'s `Interface Type`, not SAS. The text here is
> left as written, per ADR-0001.
>
> "Wazuh, Velociraptor" (Decision, below) is settled by
> [ADR-0030](0030-give-the-security-tooling-its-own-guest-and-its-own-stack.md),
> 2026-09: the two run together in `stacks/soc/` on **`odin`**, `10.0.30.60` —
> a second guest on `Saruman` beside `alexander`, not a directory under
> `stacks/lab/`, and not the hypervisor, which by ADR-0020 must not run Docker.
> "Lab telemetry stays in the lab" is **not** amended by this, which is half of
> why the note is worth writing: `stacks/soc`'s Alloy pushes to `alexander` at
> `10.0.30.40` and never to `10.0.99.20` — `stacks/soc/compose.yaml` says so in
> as many words — and the six Wazuh alert rules live in
> `stacks/lab/prometheus/rules/soc.rules.yaml`, because that is where the
> series arrive. As written here, `stacks/soc/` is authored and CI-validated
> ([#434](https://github.com/Gerrrt/HomeLab/issues/434), 2026-09-10) and `odin`
> is not built; [#266](https://github.com/Gerrrt/HomeLab/issues/266) and
> [#267](https://github.com/Gerrrt/HomeLab/issues/267) carry it, behind
> [#414](https://github.com/Gerrrt/HomeLab/issues/414). The text here is left
> as written, per ADR-0001.
>
> "Proxmox Backup Server" (Decision, below) is deferred by
> [ADR-0027](0027-defer-proxmox-backup-server-until-there-is-somewhere-to-send-it.md),
> 2026-09 — "a hypervisor backing up its own guests to itself is not a backup"
> — which calls this ADR's component list "one item lighter for now" and leaves
> the lab with **revert and not backup**. The trigger that deferral set itself
> has since fired: `smaug` answers on `10.0.40.30` since 2026-09-16, and
> `erebor` came ONLINE 2026-09-19. It did not become an install, for two
> reasons better recorded than rediscovered — ADR-0027's sync job was designed
> against a Linux host, and `smaug` runs TrueNAS, where that design is PBS in a
> VM or a change to an NFS/SMB datastore and not the same answer; and `erebor`
> has read `DEGRADED` on `ZVTBS4NL` alone since 2026-09-22, so there is no
> whole mirror to send to.
> [#485](https://github.com/Gerrrt/HomeLab/issues/485) carries the re-read and
> [#558](https://github.com/Gerrrt/HomeLab/issues/558) the mirror. The text
> here is left as written, per ADR-0001.
>
> "Lab telemetry stays in the lab" (Decision, below) is narrowed by
> [ADR-0070](0070-let-guest-disk-capacity-cross-read-through-the-hypervisor.md),
> 2026-10 ([#778](https://github.com/Gerrrt/HomeLab/issues/778)), after
> `odin`'s root reached 98% with nothing to page on it: how full each guest's
> filesystems are crosses, read by the hypervisor through the guest agent and
> sent over `Saruman`'s existing pass. No path is opened, and nothing else a
> guest produces crosses. The text here is left as written, per ADR-0001.
>
> **`Saruman`'s address.** `Saruman` moved from `10.0.30.110` to
> **`10.0.30.20`** on 2026-11-07, as
> [`build-the-playground.md`](../runbooks/build-the-playground.md) §3 has it
> ([#421](https://github.com/Gerrrt/HomeLab/issues/421)). Each rule, export,
> alias and command below that names `.110` now names `.20`, and the decision
> is unchanged. The text below is left as written, per ADR-0001.
>
> **"Single-homed on VLAN 30" is amended by
> [ADR-0224](0224-accept-sarumans-hicks-leg-and-what-it-gives-a-lab-escape.md),
> 2026-12.** Since 2026-12-18 `Saruman` also has a VLAN-50 leg, `vmbr2` on
> `eno3`, for the two dev VMs of
> [ADR-0216](0216-put-the-offensive-dev-vms-on-hicks-not-the-range.md). There
> is still no trunk and no VLAN-aware bridge. ADR-0224 says what the second
> leg gives a guest that escapes into the hypervisor. The text below is left
> as written, per ADR-0001.

## Context

This repository began as a place to practise security work. **ImaginationLAN
(30)** exists for that: it is the segment where things get broken on purpose.
[`roadmap.md`](../roadmap.md) has long carried an entry to procure a second
server, `ifrit`, for a deliberately-vulnerable playground.

`Saruman` — the ProLiant on VLAN 30 — has 48 threads and 128 GB and, at the time
of writing, runs no guests at all. So the question is not whether there is
capacity. It is what the lab is *for*, and how the pieces divide.

Three options:

1. **One box does everything.** Attack tooling and target estate share a
   hypervisor. Cheapest, and it needs no second machine. But the attacker and
   the victim then share a fault domain: a mis-scoped scan or a guest escape
   reaches the thing you were trying to observe, and you can never fully
   separate "my detection fired" from "my own tooling made that noise."
2. **`Saruman` as a general lab, `ifrit` as the vulnerable playground.** The
   roadmap's implicit plan. Better, but it leaves `Saruman` without a defined
   purpose — a hypervisor is not a role.
3. **`Saruman` as the defended estate, `ifrit` as the offensive range.** Each
   machine has one job, and the boundary between them is the thing being
   exercised.

There is a second, harder question underneath: whether lab telemetry should
reach the production log stack on VLAN 99. It would be convenient — Loki, the
dashboards and 40 alert rules already exist there. But
[`security.md`](../security.md) names "a lab VM escaping into the house" as a
threat this design defends against, and the control is that VLAN 30 is reachable
only *from* trusted, never *to* it. A remote-write path from the lab into
management inverts exactly that.

## Decision

**`Saruman` defends. `ifrit` attacks.**

- `Saruman` hosts the estate you practise defending: a small Windows domain,
  realistic endpoints, Wazuh, Velociraptor, and Proxmox Backup Server. It stays
  single-homed on VLAN 30 — no trunk, no VLAN-aware bridge.
- `ifrit` holds C2 and attack tooling, and the vulnerable targets. It is sized
  for on-demand use and powered off between sessions.
- **Lab telemetry stays in the lab.** `Saruman` runs its own Loki, Grafana and
  Alloy under `stacks/lab/`, reusing `alloy/config.alloy` unchanged — the two
  `*_URL` variables are the only difference. It does not remote-write to
  `10.0.99.20`. The lab's Grafana is reached from Hicks, which the existing
  50→30 rule already permits.
- Network detection scoped to the lab segment belongs on `Saruman`. Detection
  for the *house* does not, and lives on the firewall per
  [ADR-0006](0006-detect-at-the-chokepoint.md).

The vulnerable playground is deliberately the least important part. Popping a
box built to be popped teaches very little; detecting a real technique against a
realistic estate teaches a great deal.

## Consequences

- Attacker and target are separately owned, so "did the detection fire?" has a
  clean answer instead of a confounded one.
- The production log store never ingests potentially-hostile lab telemetry, and
  no inter-VLAN rule is needed to make the lab observable.
- **The lab runs a second observability stack.** That is duplicated
  infrastructure and duplicated upkeep, and it is the price of the isolation
  above. Mitigated by the stack being identical in form to the one that already
  exists — same agent config, same patterns, per ADR-0004.
- **It requires a second machine that does not yet exist.** Until `ifrit` is
  procured, the estate has nothing attacking it, so the loop this design exists
  to close stays open.
- `ifrit`'s isolation mechanism is **not settled here**. Whether it gets a
  dedicated VLAN or a physically separate network is deferred deliberately —
  adding a segment is a decision this project has declined once already, and it
  should be made on its own merits rather than assumed.
- The constraint on `Saruman` is storage, not compute: 128 GB and 48 threads
  against a single mirrored pair of 7.2K disks. The fleet is sized against
  spindles, not RAM.
- A DL360 Gen9 is loud and lives in an occupied office. Running the estate
  continuously has a comfort cost that a quieter box would not impose — which is
  a genuine argument for keeping house services off this machine entirely, and
  is part of why [ADR-0008](0008-place-services-by-data-trust.md) puts them
  elsewhere.
