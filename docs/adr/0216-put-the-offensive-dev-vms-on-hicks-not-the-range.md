# ADR-0216: Put the offensive dev VMs on Hicks, not the range

**Status:** Accepted · 2026-12

## Context

On 2026-12-14 Garrett asked for two development VMs so he is not doing
developer work on his Kali box: a Linux dev box and a Windows dev box for
OSEP-style loader, injection and C# work. The question this ADR settles is not
whether to build them but *which segment they sit on*, because the answer turns
on where credentials are allowed to live.

The dev VMs hold GitHub credentials and build artifacts. The range does not:
`gandalf` deliberately holds no estate credentials (`security.md`), and
`ragnarok` sits on the HackTheBox VPN
([ADR-0209](0209-keep-ragnarok-on-as-a-desktop-that-reaches-hackthebox.md)),
whose reopening clause fires the moment it is given a credential for anything
in the estate. Putting a credential-bearing dev box in the range's broadcast
domain, beside a host that faces a hostile VPN, is exactly the exposure the
range's no-credential posture exists to avoid.

The estate's VLAN layout already draws the line this needs. Hicks (VLAN 50,
trusted workstations) reaches VLAN 30; VLAN 30 (lab and range) reaches only the
internet, not Hicks. That asymmetry is the whole argument: a dev box on Hicks
can push a payload *down* to a range target, while a compromised range host —
or `ragnarok`'s HTB exposure — cannot pivot *up* to the dev box and its GitHub
credentials.

## Decision

**The two offensive dev VMs sit on Hicks (VLAN 50), hosted on `Saruman`,
reached over a dedicated physical leg from `neo`.**

### The guests

- **A Linux dev VM, cloned from the Ubuntu template (VMID 901),** ~8 GiB — the
  daily development box off the Kali machine.
- **A Windows dev VM, cloned from the Windows 11 Pro template (VMID 911) with
  Visual Studio,** ~16 GiB — for OSEP-style loader/injection/C# development.

Both are on `Saruman`. `Saruman`'s 128 GB holds them in normal use (≈ 24 GiB on
top of the estate, and they do not all run at once); the lab's reach to 256 GB,
tracked in its own thread, is headroom for running a full exercise *and* the
dev VMs at the same time, not a prerequisite for these.

### The leg — the "orange wire"

- **A dedicated cable from `neo` to a second `Saruman` NIC, as a VLAN-50
  access port** (orange for Hicks). This keeps VLAN 30 and VLAN 50 on separate
  physical ports on `Saruman` rather than trunking both down the existing
  uplink, which is simpler and leaves `Saruman`'s VLAN-30 uplink untouched. It
  assumes `Saruman` has a spare NIC — the DL360 Gen9's 4-port 331FLR usually
  leaves ports free; the build confirms it first.
- **A new Proxmox bridge on `Saruman` bound to that NIC** carries VLAN 50. The
  two dev VMs attach there; the lab VMs stay on the VLAN-30 bridge, unmoved.
- **Each dev VM gets a Hicks reservation (`10.0.50.x`) on `morpheus`.** No new
  firewall rule is needed to reach the range: Hicks → 30 already passes, and
  30 → 50 already does not.

## Consequences

- **A popped range host cannot reach the dev credentials.** 30 → 50 is already
  denied, so neither a compromised target nor `ragnarok`'s VPN exposure can
  pivot to the dev VMs. The payload path (Hicks → range) is the only one open,
  which is the direction development actually needs.
- **`ragnarok`'s reopening clause is not tripped.** The dev boxes are not in
  the range and give `ragnarok` no estate credential; ADR-0209 is unaffected.
- **`Saruman` grows a second segment.** It gains a VLAN-50 NIC and bridge
  beside its VLAN-30 one. The lab domain, SOC, `eden`, `phoenix`, `golem` and
  the dotfiles test VMs stay exactly where they are.
- **The build touches the firewall, so its PR carries `human-read`.** The
  pfSense reservations and any rule confirmation live in `ansible/`/`tofu/`,
  which is a reviewed path; `network.md` (the VLAN-50 host table and `Saruman`'s
  interfaces) and `hardware.md` (`Saruman`'s NIC count) get their current-state
  updates in that same PR.
- **Alternatives not taken.** A dedicated dev VLAN 60 gives the strongest
  isolation but costs a new VLAN, Kea scope and rules for two machines — more
  than the asymmetry already buys. Dev VMs on `gandalf`/VLAN 30 are the lowest
  effort but put credentials in the range, which is the thing this ADR exists
  to prevent.
- **This is authored ahead of the build.** The NIC and bridge on `Saruman`, the
  guests in `tofu/`, the reservations and the clones come in the pull request
  that builds them, with an explicit runbook per the operator's standing rule.
- **This decision is reopened** if the dev VMs ever need to be reachable *from*
  the range, or if credential-bearing work moves back onto a range host.
