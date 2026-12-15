# ADR-0214: Run a durable Sliver team server behind cloud redirectors

**Status:** Accepted · 2026-12 · amends
[ADR-0095](0095-run-sliver-as-the-range-c2-on-the-attack-vm.md)

## Context

On 2026-12-14 Garrett set out what `gandalf` is for: *"this is where I'll be
doing all my offensive related testing and development"* — not only
HackTheBox. Part of that is standing up real red-team C2 infrastructure as a
development project, versioned in
[`redteam-c2-infra`](https://github.com/Gerrrt/redteam-c2-infra): a team
server that keeps its state, fronted by disposable cloud redirectors, built
and torn down from Terraform.

[ADR-0095](0095-run-sliver-as-the-range-c2-on-the-attack-vm.md) already fixed
Sliver as the range C2, but for a different job. There it is the *disposable
exercise* C2, run on the attack VM, reached only from Hicks, with "nothing
reaches the house" and the server never phoning home off the estate. Evasion
is explicitly not a goal there: it exists for the SOC to catch. That ADR made
two things true that this work breaks — there is one Sliver server, and its
traffic never leaves the estate. A durable second server whose implants
answer over the internet contradicts both, so it needs its own decision that
amends ADR-0095 rather than quietly leaving it false.

Two constraints shape the design. First, VLAN 30's egress is already open
([ADR-0014](0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md)),
so a server there can dial out without a new rule. Second, the estate has one
sanctioned inbound path and one only — the remote-access WireGuard endpoint
([ADR-0042](0042-terminate-the-remote-path-on-the-lab-and-route-it.md)) — and
a C2 listener on the house's WAN would be a second. A redirector exists
precisely so the controller never has to be reachable from the internet, which
is also how the real infrastructure this is modelling works.

## Decision

**A durable Sliver team server, `thanatos`, on `gandalf`, that dials out over
WireGuard to a disposable cloud redirector. Implants reach the redirector's
public `:443`; the redirector forwards down the established tunnel. No inbound
hole is opened on the house.**

### The team server

- **`thanatos`, VMID 132, on `gandalf`, on VLAN 30 (`vmbr0`).** It sits in the
  range's VMID range beside `ragnarok` (130) and `fimbulwinter` (131). The name
  is a placeholder in the estate's convention; it can be renamed before it is
  built.
- **Durable, not disposable.** Unlike the exercise C2 of ADR-0095, which lives
  and dies with the attack VM, `thanatos` keeps its state across reboots —
  operator config, profiles, implant listeners and loot persist. It is not
  snapshot-reverted. It is powered on when Garrett is developing or exercising,
  not necessarily 24/7, so it is tagged on demand and reports to the lab's
  observability as the other range guests do.
- **4–8 GiB.** A Sliver team server is light; the range's RAM headroom comes
  from `gandalf` reaching 64 GB (the resize that amends
  [ADR-0017](0017-buy-ifrit-for-iops-and-keep-the-range-disposable.md), bought
  2026-12-14), which is what lets a durable C2 sit alongside the always-on
  `ragnarok` and `fimbulwinter` and a couple of targets.
- **Its operator console answers Hicks only,** as `ragnarok`'s RDP does
  ([ADR-0209](0209-keep-ragnarok-on-as-a-desktop-that-reaches-hackthebox.md)).
  The multiplayer gRPC listener is not exposed to the range or the internet.
- **Its secrets are its own,** in `secrets/thanatos.sops.yaml` when it is
  built — operator config and the WireGuard key, never in
  `redteam-c2-infra` and never rendered to a tracked file.

### The outbound tunnel and the redirector

- **The server dials out.** `thanatos` brings up a WireGuard tunnel *to* the
  redirector VPS. The redirector listens on a public `:443`, and a reverse
  path forwards implant traffic down the tunnel the server established. Because
  the tunnel is outbound over already-open VLAN 30 egress, there is no `rdr` on
  the house firewall and no second inbound path: ADR-0042's "one inbound pass"
  holds.
- **The redirector is disposable, per exercise.** A cheap hourly VPS stood up
  for a session and destroyed after it — matching ADR-0095's "cheap to stand
  up and tear down" ethos and leaving no standing internet-exposed host between
  sessions. It is `redteam-c2-infra`'s to define as IaC; one `terraform apply`
  brings it up and `terraform destroy` removes it.
- **DigitalOcean is the recommended provider,** because its Terraform provider
  and snapshots are the most mature, which suits an IaC project. **Vultr** is a
  fine cheaper alternative (also hourly, more regions). Either costs pennies
  per session. The choice is the project's, not this ADR's; the ADR fixes only
  that the redirector is disposable and reached outbound.

### What it controls, and what it does not

- **`thanatos` controls external implants only** — OSEP-style practice
  targets and authorized training boxes reached through the redirector. It
  does **not** beacon the lab domain. The lab-domain C2 stays the disposable
  in-range Sliver of ADR-0095, so the SOC's detection baseline does not drift:
  the thing the blue side watches for is still the thing ADR-0095 described.
  Two Sliver servers, two purposes, one of them deliberately kept off the
  estate's own network.
- **Lab, authorized training and HackTheBox traffic only.** Paid client work
  does not ride the home range: it would route through its own infrastructure
  under its own scope and contract, and gets its own ADR closer to Garrett's
  transition out of the service. This decision does not authorize that.

## Consequences

- **The estate still has one inbound path.** The C2 channel is outbound to a
  redirector, so ADR-0042's single sanctioned ingress is unchanged and no
  listener sits on the house WAN.
- **ADR-0095 still stands for the exercise C2.** It is amended, not replaced:
  the in-range disposable Sliver and its "nothing reaches the house, the SOC
  catches it" purpose are intact. This ADR adds a second, differently-purposed
  server beside it.
- **Off-estate C2 traffic now exists, by design, and is scoped.** It leaves
  the estate to a redirector and carries only lab/training/HTB implants. A log
  reader seeing a WireGuard tunnel from VLAN 30 to a cloud host should read it
  here, not confuse it with the remote-access path of ADR-0042, which runs the
  other direction (an operator dialling *into* the lab, peers on
  `172.31.0.0/24`) for a different reason.
- **`gandalf` runs another guest.** On demand, not always on, but it is part of
  why the host went to 64 GB. `GuestStopped`-class observability covers it as
  it does the other range guests once it is built.
- **This is authored ahead of the build.** The guest in `tofu/`, the per-host
  secret, the Sliver install and listener profiles wired from
  `redteam-c2-infra`, and the per-exercise redirector + tunnel come in the pull
  requests that build it, each with an explicit runbook per the operator's
  standing rule that a hand-run step is written out in full.
- **This decision is reopened** if `thanatos` is ever asked to carry paid
  client traffic, to beacon anything in the estate, or to run a standing
  (non-disposable) internet-exposed redirector.
