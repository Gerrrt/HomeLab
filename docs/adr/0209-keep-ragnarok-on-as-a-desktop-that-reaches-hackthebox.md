# ADR-0209: Keep `ragnarok` on as a desktop that reaches HackTheBox

**Status:** Accepted · 2026-12 · supersedes the attack-VM half of
[ADR-0125](0125-keep-gandalf-on-and-stop-ragnarok-on-a-timer.md), and amends
[ADR-0014](0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md)'s
outbound scope for the attack VM

## Context

`ragnarok`, the Kali attack VM on `gandalf` (VMID 130), was built as a
headless box for short sessions against the three targets on `vmbr1`:

- **It stopped itself.** ADR-0125's timer shut it down six hours after it
  started, or at the last `range-extend`.
- **It could not reach the internet.** ADR-0014 limits its outbound traffic,
  on the VM itself, to `10.0.30.0/24` and `172.30.30.0/24`. Installing or
  updating anything meant deleting the scope's two tables by hand and putting
  them back.
- **It had no desktop and no password.** cloud-init made `kali` key-only, with
  `phoenix`'s key, so the only way in was SSH from `phoenix`.

On 2026-12-11 Garrett asked for something else: a console password, a desktop,
a remote desktop that is not laggy, and a VM that stays on, because the plan
is to use it for HackTheBox. HackTheBox labs are reached over its OpenVPN
service, which the scope refuses. A machine that stays on also has to take
updates, which the scope makes a manual chore every time.

## Decision

**`ragnarok` stays on, runs an XFCE desktop reached over RDP from Hicks, and
may reach HackTheBox's VPN and the web.**

- **Always on.** The VM starts with the host (`on_boot`) and loses its
  `on-demand` tag, so `GuestStopped` (ADR-0079) reports it when it is down.
  ADR-0125's timer, `scripts/ragnarok-stop.sh` and `range-extend` are
  retired, with the two alerts that watched them (`RagnarokStopTimerInactive`
  and `RagnarokPastDeadline`). `gandalf` stays on, as ADR-0125 decided.
- **A desktop, baked into the template.** `kali-desktop-xfce`, `xrdp` and
  `xorgxrdp` are installed by 902's preseed (`tpl-kali` on `gandalf`) and
  not by 910's, so `garuda` is unchanged. The range is rebuilt, not repaired
  (ADR-0017), so a desktop that came from the template survives a destroy and
  apply. 4 cores and 8 GiB become 6 and 12 GiB, of `gandalf`'s 16 threads and
  32 GB. The three targets use about 5 GB.
- **RDP, from Hicks only.** `xrdp` serves XFCE on `3389`. It is open source,
  in Kali's own archive, and works with the Windows App client on a Mac. Over
  a wired LAN it is the least laggy of the free options. The Proxmox console
  (noVNC) stays as the way in when RDP is broken. A new nftables table on the
  VM, `range_in`, accepts `3389` from `10.0.50.0/24` (Hicks) and drops it
  from everywhere else.
- **A console password, held by Garrett.** It is set over SSH at a prompt,
  never as an argument, and kept in his password manager, as `garuda`'s is
  (`build-the-analyst-workstation.md` §4). It is not in this repository, in
  SOPS or in OpenTofu's state. A rebuild means setting it again.
- **SSH stays key-only.** Kali's `sshd` takes passwords by default, and the
  VM now has one. A drop-in turns password and keyboard-interactive logins
  off, so the password opens the desktop and the console, not SSH.
- **Egress opens to the web and to HackTheBox's VPN.** `range_scope` keeps
  its drop policy and its two subnets, and adds:
  - `80/tcp` and `443/tcp` to anywhere, for `apt`, a browser and HackTheBox's
    TCP VPN profile;
  - `1337/udp` to anywhere, for HackTheBox's UDP VPN profile;
  - anything through `tun0` to `10.10.0.0/16` and `10.129.0.0/16`, the lab
    networks HackTheBox's VPN routes.

  `range_scope_l2` is unchanged: what the IP stack sends carries the mark, and
  a packet socket on `eth0` still reaches only the segment and the range.
- **The VPN cannot reach the VM's services.** `range_in` drops `22`, `3389`
  and Sliver's `31337` on `tun0`. Everything else on `tun0` is accepted, so a
  reverse shell from a HackTheBox machine reaches a listener.

## Consequences

- **The attack VM is on VLAN 30 all the time, not for a session.** ADR-0125
  bounded its time beside the estate at six hours. That bound is gone.
  What stands between it and the estate is what stood there during a
  session: no forwarding, no NAT, and Hicks's own rules.
- **It can reach most of the web.** A tool or implant that speaks HTTPS can
  now call home from `ragnarok`, which ADR-0014's scope was meant to stop. A
  mis-aimed scan on any other port is still refused at the VM. This is the
  cost of updates that work and of HackTheBox.
- **It joins a network of strangers.** HackTheBox's VPN carries other
  players. `range_in` keeps them off SSH, RDP and the C2, and `ragnarok`
  holds no estate credentials (ADR-0007), but anything else listening on the
  VM is reachable from the VPN. Start listeners on purpose and stop them after.
- **A packet socket on `tun0` is not filtered.** `range_scope_l2` sits on
  `eth0`. Whatever is written to `tun0` goes into the VPN, which routes only
  HackTheBox's networks, so it cannot reach the estate.
- **The template is rebuilt once.** 902 is rebuilt on `gandalf` with the
  desktop, then `ragnarok` is destroyed and applied again and
  `finish-attack-vm.sh` re-run. `build-the-lab-templates.md` §5 and
  `build-the-playground.md` §5 have the steps.
- **`range-state` loses its timer metrics** and keeps the host's barriers. It
  was gated on the stop helper, which no longer exists, so its gate is a
  marker, `/etc/homelab/range-host`, as `lab-cert-expiry`'s is on `alexander`.
- **This decision is reopened** if `ragnarok` is ever given a credential for
  anything in the estate, or if the VPN is ever bridged to `vmbr1`.
