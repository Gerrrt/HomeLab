# ADR-0224: Accept Saruman's Hicks leg, and what it gives a lab escape

**Status:** Accepted · 2026-12 · amends
[ADR-0007](0007-defensive-estate-and-offensive-range.md) and
[ADR-0014](0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md)

## Context

[ADR-0007](0007-defensive-estate-and-offensive-range.md) says `Saruman` "stays
single-homed on VLAN 30 — no trunk, no VLAN-aware bridge".
[ADR-0014](0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md)
leans on that: `ifrit` is single-homed on VLAN 30 "the same way `Saruman`
is", with one physical NIC.

[ADR-0216](0216-put-the-offensive-dev-vms-on-hicks-not-the-range.md) put the
two offensive dev VMs on Hicks (VLAN 50), hosted on `Saruman`. Since
2026-12-18 `Saruman` has a third bridge, `vmbr2`, on its own NIC `eno3`,
carrying VLAN 50 untagged from an access port on `neo`
([`network.md`](../network.md)). `Saruman` is no longer single-homed. ADR-0216
did not name ADR-0007 or ADR-0014, so neither carried a note, and three
runbooks went on saying "single-homed" until the audit of 2026-12-21 (X086)
found them. The runbooks are corrected. This record is the decision they
point at.

The single-homed clause was part of how the lab is kept out of the house.
`security.md`'s row *A lab VM escaping into the house* rests on the firewall:
VLAN 30 is reached *from* trusted segments and never reaches *to* them. That
holds for any packet that leaves `Saruman` on its VLAN-30 NIC. It says nothing
about a host that is itself on both segments.

## Decision

**`Saruman` is dual-homed, by ADR-0216, and that is accepted.** ADR-0007's
"single-homed on VLAN 30" no longer holds for `Saruman`. The rest of that
clause does: there is still no trunk and no VLAN-aware bridge. Each segment
arrives untagged on a NIC and a bridge of its own: `vmbr0` on VLAN 30 for the
lab guests, `vmbr2` on VLAN 50 for the two dev VMs alone. `vmbr1`, the
port-less sensor span, is unchanged. ADR-0014's constraint on `ifrit`, now
`gandalf`, is unchanged: it is still one NIC on VLAN 30. Only the words "the
same way `Saruman` is" stopped being true.

**What it means for a lab machine escaping into the house:**

- **A lab guest that escapes over the network gains nothing new.** Lab guests
  attach to `vmbr0` only. Their packets reach Hicks only by routing through
  `morpheus`, which drops VLAN 30 to VLAN 50 as before, logged, with
  `LabAttemptedLateralMovement` and the lab tripwire behind it. Two Linux
  bridges on one host do not forward to each other. This holds only while
  `Saruman` itself does not route between them, that is, while the host holds
  no address on `vmbr2` or does not forward. That is not yet read off the
  host: `ip -br addr show vmbr2` and `sysctl net.ipv4.ip_forward` on `Saruman`
  settle it.
- **A guest that escapes into the hypervisor now lands one bridge from
  Hicks.** Root on `Saruman` can attach to `vmbr2` and speak on VLAN 50 at
  layer 2, past `morpheus`'s 30-to-50 block, and reach the workstations and
  the dev VMs' GitHub credentials. Before 2026-12-18 the same escape reached
  VLAN 30 and the passes the firewall gives `Saruman`. This is the price of
  hosting the dev VMs on `Saruman`, and it is accepted: a breakout from a KVM
  guest to the host is a rare, high-cost attack, the guests on `vmbr0` are the
  lab's own builds and not the range's targets, and the range's targets stay
  on `gandalf`, which has no Hicks leg.

## Consequences

- `security.md`'s row *A lab VM escaping into the house* names the hypervisor
  leg, so a reader sees that the firewall answer covers packets and not a
  breakout to `Saruman`'s root.
- ADR-0007 and ADR-0014 carry a note naming this record
  ([ADR-0115](0115-mark-partial-supersession-with-a-note-and-check-the-back-links.md)).
- The host check above is owed. If `Saruman` holds an address on `vmbr2` and
  forwards, the first point above is false and this decision is reopened.
- **This decision is reopened** if a range target or any guest built from
  outside code moves onto `Saruman`, or if `gandalf` gains a Hicks leg. Either
  would put a hostile guest one hypervisor escape from the house.
