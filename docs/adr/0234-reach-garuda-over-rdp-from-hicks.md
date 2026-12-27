# ADR-0234: Reach `garuda` over RDP from Hicks

**Status:** Accepted · 2026-12 · amends
[ADR-0091](0091-put-a-kali-purple-analyst-workstation-on-saruman.md)'s
desktop, which was reached through the Proxmox console alone

## Context

`garuda` (VMID 162, `10.0.30.62`) is the analyst workstation of ADR-0091: Kali
Purple's XFCE desktop, Wireshark and CyberChef, the OpenVAS of
[ADR-0093](0093-run-openvas-on-garuda-on-demand-scoped-to-the-domain-by-nftables.md),
and a seat for reading the SOC. The runbook reaches its desktop only through
`Saruman`'s Proxmox console from Hicks (`build-the-analyst-workstation.md` §9).
Installing this decision on 2026-12-27 found `xrdp` 0.10.7 already installed and
running on `garuda`, outside the runbook and with nothing in front of it:
`3389` answered every host on VLAN 30.
That console is noVNC in a browser tab. It has no shared clipboard and no
resizing, and it is a poor place to read alerts or a capture for an hour.

`ragnarok`, the attack VM on `gandalf`, got the better answer in
[ADR-0209](0209-keep-ragnarok-on-as-a-desktop-that-reaches-hackthebox.md):
XFCE served by `xrdp` on `3389`, reached from Hicks only, with a table on the
VM that drops `3389` from anywhere else. On 2026-12-27 Garrett asked for the
same on `garuda`: it is the blue half of the pair `ragnarok` is the red half
of, and an exercise runs both at once.

What makes the fence necessary is the same on both VMs. `garuda` shares VLAN 30
with the lab domain's six, which exist to be compromised, and traffic inside
the segment crosses no firewall. `xrdp` signs in with `analyst`'s console
password. Left open, `3389` is a password prompt for every host on the
segment, on the box that holds the case notes ADR-0091 keeps off the domain.

## Decision

**`garuda` serves its XFCE desktop over RDP, to Hicks alone.**

- **`xrdp` and `xorgxrdp` from Kali's archive.** They are installed on the
  running VM, by hand, beside the desktop §5 of
  [`build-the-analyst-workstation.md`](../runbooks/build-the-analyst-workstation.md)
  already installs that way (§16). They are not baked into template 910: the
  desktop itself is not, and a rebuild of `garuda` follows the runbook.
- **A fence on the VM, loaded by `xrdp` itself.** An nftables table of its
  own, `inet garuda_in`, drops `3389` from any source outside
  `10.0.50.0/24` and drops it over IPv6. It is
  [`stacks/analyst/rdp/garuda-in.nft`](../../stacks/analyst/rdp/garuda-in.nft),
  and a drop-in on `xrdp.service` loads it as an `ExecStartPre`, so `xrdp`
  does not start if the fence does not load. It is not written into
  `/etc/nftables.conf`: Debian's default file, which Kali ships, begins with
  `flush ruleset`, and
  `garuda` runs Docker, which keeps its own rules in the same nftables.
- **No rule on `morpheus`.** Hicks already reaches VLAN 30
  ([`network.md`](../network.md)), so the path exists. The fence is what
  narrows it.
- **SSH does not change.** `10-garuda.conf` keeps SSH on keys from Hicks and
  `phoenix` (ADR-0091, §4). The password opens the desktop, on the console or
  over RDP, and `sudo`; it does not open SSH.
- **The console stays** as the way in when RDP is broken, as it is on
  `ragnarok`.

## Consequences

- One user, one desktop at a time. An XFCE session already open on the
  console and a second one started by `xrdp` for the same `analyst` fight over
  the same session bus. Sign out of one before using the other.
- RDP sends the password over TLS with `xrdp`'s self-signed certificate. The
  client will ask to trust it the first time, and again if it changes.
- `garuda`'s login now has two front doors that take a password: the console,
  which needs `Saruman`'s web UI first, and `3389`, which needs a Hicks
  address. A host on the domain's segment reaches neither.
- Nothing watches the fence. If the table is missing, `xrdp` will not start,
  which shows as no desktop rather than an open port. §16's check proves the
  drop from a VLAN 30 address after any change.
- **This decision is reopened** if Hicks stops being the only segment
  `garuda` is used from, or if `garuda` joins the domain.
