# Security

The lab is a security project, so the interesting question is not "is it
secure" but "what is it defending against, and what is it knowingly not."

## Threat model

What this network is actually built to survive:

| Threat | Control |
| --- | --- |
| A compromised IoT device pivoting to a workstation | VLAN 20 is terminal — no route to any other segment — and, since 2026-11-30, closed to the firewall past DHCP, DNS, NTP and ping on its own gateway. Its blocked probes of the house log, and `IoTAttemptedLateralMovement` warns on them ([`network.md`](network.md#skids--vlan-20--iot)) |
| A guest on the Wi-Fi enumerating the LAN | VLAN 10 is terminal and closed to the firewall past DHCP, DNS, NTP and ping; its blocked probes log and `GuestAttemptedLateralMovement` warns on them. Between guests there is no control: a test from two guest Wi-Fi devices on 2026-12-11 found they reach each other directly, since the bridged eeros do not isolate clients, and the wired guests share an unmanaged switch that cannot isolate them. The owner accepted this on 2026-12-11 as a residual: a guest can reach only other guests, and the eeros cannot be changed to isolate them in the current setup. A guest claiming the gateway's address raises `FirewallAddressClaimed` when `morpheus` hears it ([`network.md`](network.md#degens--vlan-10--guest)) |
| A smart TV's firmware phoning somewhere unexpected | VLAN 40 is terminal **outward** — egress only, and nothing on it initiates into another segment. Since 2026-09-16 two more-trusted segments reach one host on it on named ports ([ADR-0016](adr/0016-open-casabonita-inward-and-keep-it-terminal-outward.md)), which changes what reaches *in* and not what gets *out*; the `igc0.40` tripwire still reads zero packets. Since 2026-11-30 the segment is closed to the firewall past DHCP, DNS, NTP, ping and `smaug`'s NUT, and its blocked attempts toward the house log and raise `MediaAttemptedLateralMovement` ([`network.md`](network.md#casabonita--vlan-40--media)) |
| A corporate laptop carrying something in from outside | Sits on VLAN 50 but has no management access, **enforced on `morpheus` since 2026-11-30.** Both corporate laptops are in the `WORK_PC` alias, and logged blocks above every Hicks pass stop it from reaching Winterfell, the switch LAN and ImaginationLAN. The firewall's own admin ports were already closed to all of Hicks. Until then this row stated a policy that no rule enforced ([`network.md`](network.md#hicks--vlan-50--trusted)) |
| A lab VM escaping into the house | VLAN 30 reachable only *from* trusted, never *to* it; its blocks toward the house log and `LabAttemptedLateralMovement` warns on a run of them, and the lab tripwire logs anything that gets past them, IPv6 to a ULA included ([#234](https://github.com/Gerrrt/HomeLab/issues/234)). Since 2026-11-30 the lab and the tunnel peers are closed to the firewall itself past DHCP, DNS, NTP, ping and `Saruman`'s NUT, by a logged block ([`network.md`](network.md#imaginationlan--vlan-30--lab)). That answers a packet, not a breakout: since 2026-12-18 `Saruman` also has a Hicks leg for the dev VMs, so a guest that escapes into the hypervisor's root is one bridge from VLAN 50, past the firewall. Accepted ([ADR-0224](adr/0224-accept-sarumans-hicks-leg-and-what-it-gives-a-lab-escape.md)); whether the host holds an address on that bridge is not yet read off it |
| A lost or stolen tunnel peer | **Accepted.** A WireGuard peer is a device with a key and no second factor ([ADR-0042](adr/0042-terminate-the-remote-path-on-the-lab-and-route-it.md)); the firewall, not the key, bounds what it reaches — the lab and nothing else — with a `/32` pin on the server and a preshared key per peer. Revocation is a `wg0.conf` edit on `phoenix` ([runbook](runbooks/open-the-remote-path.md#rollback)), proportionate at two or three devices and recorded as the thing that stops being so |
| An attacker on the lab segment reaching the hypervisor's BMC | **Accepted.** `shiva` stays on VLAN 30 by decision ([ADR-0033](adr/0033-keep-the-ilo-on-the-lab-segment.md)), hardened on 2026-09-09 — IPMI-over-LAN, SSH and Federation off, and its rule to the monitoring host deleted — and again on 2026-11-13, when a re-read found what that missed: a second administrator account, now deleted, the unauthenticated XML reply and SSDP, now off, and the lab's outbound internet through its DHCP gateway, blocked on `morpheus` since 2026-11-29 and tested by traffic, so it reaches nothing off the segment ([`hardware.md`](hardware.md#management)); a BMC compromise in the lab costs the lab, and the tripwire watches what it initiates |
| An attacker on the lab segment reaching the hypervisor's management plane | **Closed at the host, and watched.** `Saruman`'s Proxmox firewall admits `8006`, `8007` and `22` from Hicks and `8006` from the deployment host only. Nothing on `Saruman` listens on `8007`: ADR-0014 wrote one rule for two hypervisors ([ADR-0014](adr/0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md), [ADR-0043](adr/0043-keep-the-ca-on-prometheus-and-build-phoenix-as-the-deployment-host.md)). It was found disabled and turned on on 2026-09-20 ([#566](https://github.com/Gerrrt/HomeLab/issues/566)); since [#576](https://github.com/Gerrrt/HomeLab/issues/576) `homelab_pve_firewall_enabled` is read every five minutes and `PveFirewallDisabled` pages after ten, so a `pve-firewall stop` left in place is noticed rather than found. `PveFirewallPolicyAccept` does the same for `policy_in` left at `ACCEPT`, which reads as enabled and admits the whole segment. Behind the firewall, an audit on 2026-11-13 found `sshd` taking root's password and `root@pam` with no second factor on `8006`. Since 2026-11-25 `sshd` takes keys only and refuses X11 forwarding ([`harden-saruman.md`](runbooks/harden-saruman.md) §1), and since 2026-11-30 `root@pam` has a TOTP factor (§2). Every section's check is re-run hourly by `homelab-hardening-state`, and `HardeningCheckFailed` says which one has drifted |
| Someone on the lab segment reaching the domain's configuration path | **Scoped, key-only, and accepted for `phoenix` itself.** Each of ADR-0029's six listens on `22` for `ansible/` ([ADR-0077](adr/0077-configure-the-lab-domain-with-ansible-from-phoenix.md)). The rule admits `10.0.30.70` alone, `sshd` refuses passwords, and the only administrators' key is `phoenix`'s, installed by the template and never by hand on a clone. The residual: whoever owns `phoenix` owns the lab domain. That was already true through its Proxmox token, so it adds reach to nothing. Host keys are not pinned, because every rebuild replaces them. `phoenix`'s own way in is narrowed to match by [ADR-0117](adr/0117-give-phoenix-a-key-only-sshd-and-a-default-deny-inbound-policy.md): its `sshd` takes keys only, and its `ufw` admits `22` from Hicks and the tunnel's peers and nothing from the rest of VLAN 30. Applied 2026-11-19 ([#1496](https://github.com/Gerrrt/HomeLab/issues/1496)): `sshd -T` reads `no` for password, keyboard-interactive and root login, and `22` from `alexander` times out. [ADR-0135](adr/0135-turn-forwarding-off-on-phoenixs-sshd-and-remove-cloud-inits-file.md) adds `DisableForwarding yes`, so no key tunnels through `phoenix` to `8006` or anywhere else, and removes cloud-init's `50-cloud-init.conf`. Applied 2026-11-26: `sshd -T` reads `disableforwarding yes`, `10-phoenix.conf` is the only drop-in, and an `ssh -L` from a workstation is refused as administratively prohibited |
| Someone on the lab segment logging in to the sensor | **Closed at `sshd`.** `fenrir` sees every frame on `Saruman`'s lab bridge, and its `sshd` answers all of VLAN 30 with no host firewall. [`build-the-sensor-guest.md`](runbooks/build-the-sensor-guest.md) §3 makes `sshd` key-only for one user through a drop-in that outranks cloud-init's, refuses root and X11 forwarding, and keeps `authorized_keys` to the machines that administer the guest. The audit of 2026-11-13 found it very likely taking passwords, with X11 forwarding on and 18 distinct keys authorized, most imported from GitHub. The step was applied on 2026-11-17: `sshd -T` read `no` for all four settings with `allowusers atreus`, and `authorized_keys` went from 20 lines to the 2 keys that had logged in. The source address stays open: anyone on the segment can still offer a key |
| Someone who takes the sensor reaching beyond its traffic | **Closed by clearing the guest, and re-checked hourly for drift by accident.** `fenrir` is an appliance ([`build-the-sensor-guest.md`](runbooks/build-the-sensor-guest.md) §0): the sensor stack, the agent collectors, the repository checkout and the stack's age key, and nothing else. The audit of 2026-11-13 found it used as a workstation as well: dotfiles, a stored Claude Code login with npm MCP servers reaching the internet, a `gh` token, the 1Password CLI and development packages, 4.8 GB in `$HOME`. All of it was removed on 2026-11-17, and a read the same evening found none of it: no user services beyond the distribution's, no TCP connection on the host's own sockets but inbound SSH from Hicks, and 180 MB in `$HOME`, nearly all of it the checkout. That read covered the host's network namespace only. The sensor's own Alloy, in its container, still pushes logs and metrics to `alexander`, as it is meant to. Since #1577 an hourly collector on `fenrir` re-reads what the runbook leaves (`sshd`, the keys, accounts and groups, user units, snaps, apt sources, host listeners, the size of `$HOME`) and the lab's `ApplianceCheckFailed` names a check that fails. That catches drift by accident only: whoever has root on `fenrir` can make it read clean, and the lab's Prometheus pages no one (ADR-0020), so it is seen by someone looking at the lab |
| Someone on the lab segment logging in to `alexander` | **Closed at `sshd`.** `alexander` holds the lab's only age key, and its `sshd` answers all of VLAN 30 with no host firewall. It is installed by hand from the ISO, so it does not inherit the template's `allow-pw: false`. [`build-the-lab-guest.md`](runbooks/build-the-lab-guest.md) §2 makes `sshd` key-only through a drop-in, refuses root and X11 forwarding, and keeps `garnet`'s `authorized_keys` to named machines: Hicks, `phoenix`, the operator's desktop and laptop, and `Saruman`'s root for deploys. §7 checks `sshd` with `sshd -T`. On 2026-11-30 the file held five keys, each tied to one of those machines and each used in the previous 30 days. A read on 2026-11-15 found it taking passwords; the step was applied the same day, and `sshd -T` read `no` for all four settings. The source address stays open: anyone on the segment can still offer a key |
| Someone on the lab segment logging in to `odin` | **Closed at `sshd`.** `odin` holds the SOC's certificate authority key and its own age key, and its `sshd` answers all of VLAN 30 with no host firewall. It is installed by hand from the ISO, so OpenSSH's default of taking passwords stood. [`build-the-soc-guest.md`](runbooks/build-the-soc-guest.md) §2 makes `sshd` key-only through a drop-in that outranks cloud-init's, and refuses root and X11 forwarding; §10 checks it with `sshd -T`. A read on 2026-11-15 found it taking passwords and X11 forwarding; the step was applied on 2026-11-16, and `sshd -T` read `no` for all four settings. The source address stays open: anyone on the segment can still offer a key |
| Someone on the lab segment logging in to `golem` | **Closed at `sshd`, with a second factor on `root@pam`, since 2026-11-25, and fenced to `Saruman` and Hicks by a host firewall since 2026-11-26.** `golem` can delete every backup the lab has; the TrueNAS snapshots of `erebor/pbs` are the copy it cannot. Its `sshd` and PBS's UI on `8007` answered all of VLAN 30 until the host firewall. It is installed by hand from the PBS ISO, whose installer lets root log in by password and starts `rpcbind` on every address. [`build-the-backup-guest.md`](runbooks/build-the-backup-guest.md) §2 does three things. A drop-in keeps root to keys and refuses passwords and X11 forwarding. `rpcbind` and `nfs-blkmap` are turned off. `root@pam` gets a TOTP second factor. The audit of 2026-11-13 found all of it open. The drop-in and the services were applied on 2026-11-25. `sshd -T` read `without-password`, `no`, `no`, a password login was refused with `Permission denied (publickey)`, and nothing listened on `111`. After a reboot the datastore was mounted again. The TOTP second factor was enrolled later the same day. §2's `nftables` ruleset closed the source address on 2026-11-26: it admits `22` and `8007` from `Saruman` and Hicks only. A fresh SSH login from the Mac and `Saruman`'s request to `8007` worked under it, and the same request from `alexander` timed out. [ADR-0211](adr/0211-back-up-ragnarok-for-the-work-in-its-home-directory.md) adds `gandalf` to `8007` alone, on a line of its own, for `ragnarok`'s nightly backup into the `range` namespace; its token can back up into that namespace and nothing else. [`back-up-the-attack-vm.md`](runbooks/back-up-the-attack-vm.md) builds it |
| Someone on the lab segment reading the domain's metrics | **Scoped, unauthenticated, and accepted.** `windows_exporter` listens on `9182` on all six of ADR-0029's guests, on the segment that exists to hold attackers. Each guest's Windows Firewall admits `10.0.30.40` (`alexander`) alone ([`build-the-lab-domain.md`](runbooks/build-the-lab-domain.md) §7). That rule is the difference between an endpoint a `/24` sweep finds and one you have to go looking for, and it is a residual, not a control: the exporter has no authentication, so whoever owns `alexander` reads every gauge. It has no write API, so what leaks is the shape of the host (services, disks, uptime, the licence clock), the same class as `node_exporter` on the NAS below |
| Someone on the lab segment fetching a Velociraptor client package | **Scoped by address, and accepted.** `odin`'s `caddy` service (container `soc-agent-msi`) serves the two agent MSIs `ansible/` installs, and the two Debian packages `garuda` installs, on `8448` ([#1068](https://github.com/Gerrrt/HomeLab/issues/1068), [ADR-0092](adr/0092-enrol-garuda-in-odins-soc-with-debian-packages-staged-on-odin.md)). Its Caddyfile answers the six domain addresses, `.50`–`.55`, and `garuda`'s `.62`, and refuses everyone else, Hicks's route from VLAN 50 included. The Velociraptor MSI and the Velociraptor `.deb` each carry the client config: the server URL, its CA, and the enrolment nonce. Whoever holds either can enrol a rogue client, which is why #864 took the MSI out of SYSVOL. The residual: an address on this segment can be spoofed, and any of the seven can fetch either package. What the nonce buys is noise in Velociraptor's client list, the same class as the Wazuh enrolment password. Rotating it means a new server config, a rebuilt MSI with the role's pin moved, and the staged `.deb` deleted so that `scripts/stage-agent-msis.sh` builds it again. The two Wazuh packages carry no secret |
| An OpenVAS plugin on `garuda` reaching a non-target | **Fenced at layer 2** ([ADR-0093](adr/0093-run-openvas-on-garuda-on-demand-scoped-to-the-domain-by-nftables.md)). OpenVAS scans the domain's six only. While a scan runs, the scanner runs in a network namespace whose one route to the segment is a macvlan, `scan0` at `10.0.30.63`, behind an nftables `netdev` egress hook that drops every frame — IP, ARP (`send_arp_request`) and raw (`send_frame`) — to anything but the six. So the AF_PACKET paths that bypass an IP filter are caught here. Proved: a GVM scan of an out-of-scope host raised the egress drop counter with 0 open ports, and an `arping` from the namespace to an out-of-scope host was dropped while an in-scope host answered. `gvmd`, `notus`, `redis` and `mosquitto` stay on the host; only MQTT crosses to the namespace, on a veth that routes nowhere else |
| Someone on the lab segment logging in to `garuda` | **Closed at `sshd`.** `garuda` shares VLAN 30 with the domain's six, and nothing between them filters. Its `sshd` takes keys only, admits `analyst` from Hicks's `10.0.50.0/24` and `phoenix`'s `10.0.30.70` alone, and forwards nothing; `sudo` asks for the console password ([`stacks/analyst/ssh/10-garuda.conf`](../stacks/analyst/ssh/10-garuda.conf), [`build-the-analyst-workstation.md`](runbooks/build-the-analyst-workstation.md) §4). It holds no GitHub write credential, so taking it does not reach the repository the estate converges from. The audit of 2026-11-13 found it taking passwords from the whole segment, with passwordless `sudo` and an owner-scoped GitHub token on it. Both were applied and checked on 2026-11-14 |
| Someone on the lab segment reaching the SOC's web UIs | **Scoped by address, and accepted.** The Wazuh dashboard (`443`) and the Velociraptor GUI (`8889`) on `odin` are published by the stack's `caddy` service (container `soc-agent-msi`), not by their own containers, and its Caddyfile answers Hicks's `10.0.50.0/24` and refuses everyone else ([#1139](https://github.com/Gerrrt/HomeLab/issues/1139)). Until then both answered all of VLAN 30, the six domain guests included, because traffic between VLAN 30 hosts never crosses pfSense — so no firewall rule could have narrowed them. WireGuard peers are not in the list. The residuals: Hicks is a whole /24 with no per-host source yet ([ADR-0031](adr/0031-narrow-hicks-to-a-named-list-on-winterfell-and-leave-the-lab-open.md)), and an address on VLAN 30 can be spoofed, so this narrows who reaches the login pages and does not replace them. Both hops behind Caddy verify their certificates: the dashboard's against the Wazuh generator's root, and the Velociraptor GUI's against the CA in the gitignored `server.config.yaml` on `odin`, by the name `VelociraptorServer` its certificate carries. A one-shot `velociraptor-ca` service copies that CA's certificate, and not its key, out of the config on each `up` ([ADR-0183](adr/0183-verify-the-velociraptor-gui-against-its-own-ca.md)) |
| Someone on the lab segment reaching `eden`'s SSH | **Key-only, unfenced, and accepted.** `eden` holds the map of the weak domain's attack paths, and its `sshd` answers all of VLAN 30, the six domain guests included: the guest runs with `firewall=0` and no host firewall, and nothing in this repository fences `sshd` on any Linux lab guest. What bounds it is the key. `sshd` refuses passwords, and `garnet` takes two keys, the operator's and `phoenix`'s, which `tofu/` installs; `root`'s copies are command-restricted by cloud-init. `garnet`'s sudo is `NOPASSWD`, from the default user Proxmox's cloud-init makes on every Linux guest `tofu/` builds, and is accepted with it: on `eden` `garnet` is in the `docker` group, which is root already. A fence by source address, as the domain's six have for `phoenix`, would be its own decision for every Linux guest, not `eden`'s alone |
| Someone on the lab segment reaching the lab's Grafana or BloodHound, or a detonation reaching `diabolos`'s UIs | **Scoped by address, as the SOC's are.** `alexander`'s Grafana (`3000`) is published by the lab stack's `caddy`, and `eden`'s BloodHound (`8443`) by the bloodhound stack's own `caddy`; each answers Hicks's `10.0.50.0/24` and refuses the rest of VLAN 30, the six domain guests included. `fimbulwinter`'s BloodHound adds one address to that list, `ragnarok`'s reservation `10.0.30.32`, for its uploads ([ADR-0213](adr/0213-give-the-range-its-own-bloodhound-guest-and-ship-zips-to-it.md)). `diabolos`, not yet built, has soc's fence for its dashboard and GUI. Until then Grafana and BloodHound answered all of VLAN 30, where BloodHound's graph is the domain's attack-path map ([#1428](https://github.com/Gerrrt/HomeLab/issues/1428)). The residuals are the SOC row's: Hicks is a whole /24, and an address on VLAN 30 can be spoofed for a one-way packet but not for the TLS session the UIs need |
| The attack VM calling home, or someone on HackTheBox's VPN reaching it | **Narrowed on the VM, and accepted.** `ragnarok` is on VLAN 30 all the time and may reach the web and HackTheBox's VPN since [ADR-0209](adr/0209-keep-ragnarok-on-as-a-desktop-that-reaches-hackthebox.md). Its own nftables scope passes `80` and `443/tcp`, `1337/udp`, and `tun0` to HackTheBox's lab networks, and drops every other new outbound connection, packet sockets on `eth0` included, so anything speaking HTTPS can call out and a mis-aimed scan on another port cannot. Inbound, `range_in` accepts RDP from Hicks only and drops SSH, RDP and the C2 on `tun0`; `sshd` takes keys only. It holds no estate credentials (ADR-0007), forwards nothing and has no NAT, which `finish-attack-vm.sh` proves after every apply |
| A range target with a path out | It has none — `gandalf`'s targets sit on a bridge with no physical port, on `172.30.30.0/24`, which the firewall does not route and on which nothing has a default route at all ([ADR-0014](adr/0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md), [ADR-0017](adr/0017-buy-ifrit-for-iops-and-keep-the-range-disposable.md)) |
| A rooted range target reaching `gandalf` itself | **Dropped at `vmbr1`, before the host firewall.** The host has no address on the range bridge, but Linux answers ARP for its addresses on any interface and accepts a packet for them on any interface. So a target that adds an on-link route to `10.0.30.30` was reaching the host, and only the Proxmox firewall dropped it. `gandalf`'s own `pve-firewall-state` collector watches that firewall now ([ADR-0126](adr/0126-monitor-gandalf-now-that-it-stays-on.md), [#1651](https://github.com/Gerrrt/HomeLab/issues/1651)). A netdev `ingress` table on `vmbr1` now drops every frame the bridge passes up to the host, ARP included, without touching guest-to-guest traffic ([`build-the-playground.md`](runbooks/build-the-playground.md) §2, proved by §8 check four). Behind it, `gandalf` holds no estate credential, no GitHub login, no personal tooling and no third-party apt repository (§4, *Nothing else on `gandalf`*), so the host gives nothing beyond itself. The audits of 2026-11-13 and 2026-11-22 found credentials, then tooling and two third-party repositories. The credentials were gone by 2026-11-22 and the `.claude` footprint by 2026-11-23. **The `vmbr1` table is applied (verified live).** Root's SSH key is Proxmox's node key; the audit found it had reached github, so it was regenerated fresh on 2026-11-23, minutes after a too-broad deletion that day briefly broke self-SSH ([changelog](changelog.md)). The new key is not one github recognises, so no host credential reaches the repository — revoking the old key on github, if it was ever a deploy key, is off-host |
| `grendel` or `fafnir` rooted, which is what they are for | **Contained by `vmbr1`, and unwatched by decision.** The two Defender-on Windows targets ([ADR-0215](adr/0215-add-defender-on-windows-targets-on-gandalfs-no-egress-bridge.md)) are on `vmbr1` alone with no default route, and the two rows above hold for them: no path out, and no frame to the host. What they can reach is the other targets and `ragnarok`'s leg on the bridge. Nothing collects from them, so Defender's verdict on the box is the only record of an attack. They join no domain and hold no estate credential. Two residuals. Their local Administrator has the lab's Windows build password, never rotated, which is also Administrator's on a fresh domain clone until #448's rotation, so whoever dumps a target holds a password that works for that window on VLAN 30. And refreshing Defender's signatures moves the NIC to `vmbr0` by hand ([`build-the-range-targets.md`](runbooks/build-the-range-targets.md) §4): for as long as that lasts the target is on VLAN 30 with open egress, along with anything an earlier exercise left on it. Nothing enforces a re-clone first, or the move back |
| Someone on the lab segment reaching `gjallarhorn`, or taking it over | **Fenced on the guest since 2026-12-22, key-only at `sshd` and certificate-only at the console, and nothing else on it is the estate's.** The durable Sliver team server ([ADR-0214](adr/0214-run-a-durable-sliver-team-server-behind-cloud-redirectors.md)) is on VLAN 30 on demand. Its `sshd` refuses passwords, and `gerrrt`'s sudo is `NOPASSWD`, as on `eden`. ADR-0214 has the operator console answer Hicks only, and `morpheus` never sees traffic between two hosts on VLAN 30, so that takes a firewall on the guest. **It has one, applied 2026-12-22 and loaded at boot**: [`build-gjallarhorn.md`](runbooks/build-gjallarhorn.md) §4's nftables table drops by default and admits `sshd` from Hicks and `phoenix`, the console from Hicks, and ping. Tested that day before and after a reboot: another VLAN 30 host got no answer on `22` or `31337`, `phoenix` none on `31337`, and Hicks reached both. No console was listening. The fence goes by address, so a host that forges an admitted one still gets as far as the SSH key, or Sliver's mutual TLS and operator token. Nothing alerts if the table is unloaded, and a rebuilt guest has none until §4 is run again. Whoever takes the guest holds its implants, its loot and the tunnel's key, and has VLAN 30's open egress. They do not get the house: VLAN 30 initiates nothing into it, and the guest's age key opens `secrets/gjallarhorn.sops.yaml` alone. It has no leg on `vmbr1`. Its state has no backup, by decision ([`build-gjallarhorn.md`](runbooks/build-gjallarhorn.md)) |
| Someone taking over `gjallarhorn`'s redirector | **Disposable, and holding nothing of the estate's; fenced to one port of `gjallarhorn`'s, by rules no tunnel has tested yet.** The redirector is a rented host that answers the internet on `443`, so it is the part of the range most likely to be taken. It is made for one exercise and destroyed after it, from `redteam-c2-infra`, which carries no estate secret. `gjallarhorn` dials out to it, so there is no inbound pass on `morpheus` and no second way into the house ([ADR-0042](adr/0042-terminate-the-remote-path-on-the-lab-and-route-it.md)). What it has is the far end of a live tunnel. The table in the row above admits the implant listener's port from it and nothing else, and only on an interface named `wg-c2`. Without that table it could reach every port `gjallarhorn` listens on, `sshd` and the console included, whichever address they are bound to. The table has been live since 2026-12-22, but no tunnel has been up behind it, so these rules are tested only in a network namespace on `phoenix`. It reaches no other host on VLAN 30 through the tunnel, because `gjallarhorn` forwards nothing (`ip_forward` 0, read 2026-12-22) and the table drops forwarding too. Destroying it between sessions is a step in the runbook that nothing checks. A tunnel was up unfenced on 2026-12-22, an interface named `wg0` raised by hand, whose one peer had last answered about 20 hours before; it was removed that day, before the fence went on |
| Someone on Winterfell or Hicks logging in to `trinity` | **Key-only `sshd` since 2026-11-20; no host firewall by decision.** `trinity` holds the household's data and the sensitive tier's age key, and its `sshd` answers Hicks (by [ADR-0031](adr/0031-narrow-hicks-to-a-named-list-on-winterfell-and-leave-the-lab-open.md)'s list) and every host on VLAN 99, between which pfSense never filters. [`build-the-sensitive-tier-host.md`](runbooks/build-the-sensitive-tier-host.md) §3 now makes `sshd` key-only through a drop-in that outranks cloud-init's, refuses root and X11 forwarding, and keeps `authorized_keys` to Hicks's key and the operator's laptop's. The audit of 2026-11-13 found it taking passwords, with X11 forwarding on and 17 keys imported from GitHub. The step was applied on 2026-11-20: a password-only login is refused with `Permission denied (publickey)`, and three keys remained, `prometheus`'s, Hicks's and the operator's laptop, the last kept by decision. `prometheus`'s came off on 2026-11-30: it is its unattended jobs' key, and none of them logs in here ([ADR-0150](adr/0150-hold-the-job-key-to-a-forced-command-on-the-firewall-and-off-trinity.md)). Agent sessions run on `trinity` as the operator, by decision ([ADR-0123](adr/0123-keep-agent-sessions-on-trinity.md)). `ufw` is installed and stays disabled, unlike `phoenix`'s ([ADR-0117](adr/0117-give-phoenix-a-key-only-sshd-and-a-default-deny-inbound-policy.md)): the other two ports `trinity` answers, `443` and `53`, are published by Docker, whose rules run ahead of `ufw`'s, so a policy would govern `22` alone, which the drop-in already closes to anything without a key. Nothing routes through `trinity`, and as the spare firewall a host policy is one more thing to get in the way the day it stands in for `morpheus`. What reaches `443` and `53` is set by pfSense and by the stack's bind addresses |
| Someone on Winterfell or Hicks logging in to `prometheus` | **Key-only `sshd` since 2026-11-23; a host firewall decided on 2026-12-10, not yet started.** `prometheus` holds the estate's CA key and the age key that opens its own stack's secrets, and converge runs as the operator, who is in `sudo` and `docker`. Its `sshd` answers all of Hicks (by `morpheus`'s pass for `22` to the segment) and every host on VLAN 99. The audit's root-only reads on 2026-11-23 found it taking passwords, with X11 forwarding on and `ufw` inactive. [ADR-0128](adr/0128-give-prometheus-a-key-only-sshd-and-no-host-firewall.md) makes `sshd` key-only through a drop-in that outranks cloud-init's, refusing root and X11 forwarding ([`restore-the-stack.md`](runbooks/restore-the-stack.md#make-sshd-key-only)). It adds no host firewall, because Docker's rules run ahead of `ufw`'s for the published ports, so a policy would cover `22` alone. Those ports stay fenced as before: by `morpheus` by destination, by the ingest proxy's tokens on `9090` and `3100`, and on `6514` by the syslog listener's pinned client certificate and its sender list. The step was applied the same day. `sshd -T` read `no` for all four settings, a password login and a keyboard-interactive login were each refused with `Permission denied (publickey)`, and a key login from Hicks succeeded after the reload. [ADR-0203](adr/0203-fence-prometheus-with-an-nftables-table-of-its-own.md) replaces the "no host firewall" half: an nftables table of its own, `inet homelab_host`, admits `22` and Grafana's and speedtest-tracker's UIs from three Hicks workstations, the ingest ports from the four agents, `6514` from `morpheus`, and the decoy's ports from anywhere, and logs the rest, which `HostFirewallRefused` alerts on. It is installed and started by hand, in log mode for a week and then enforcing ([`restore-the-stack.md`](runbooks/restore-the-stack.md#fence-the-host)). Until that step is run the host has none, and every host on VLAN 99 reaches every port. |
| A login on `prometheus`, `trinity` or `oracle` staying in or taking a key | **Watched by kernel audit rules, decided on 2026-12-11; installed on each host by hand.** [ADR-0208](adr/0208-audit-the-key-hosts-into-loki.md): a write to any `authorized_keys` or to sshd's configuration, a move of a `.ssh`, a read of the sops age key by anything but sops, or a sudoers change pages as `HostCredentialTouched`. A new account, unit, cron entry or preload, or a change to the audit configuration, warns as `HostPersistenceChanged`. The records reach Loki through the journal, and the installer's `--check` proves that path with a canary read. Root can unload the rules, and nothing alerts when a host's audit lines stop. Not Wazuh: its manager is on the lab segment and can run commands on its agents. Until a host's step is run ([`respond-to-a-security-alert.md`](runbooks/respond-to-a-security-alert.md#install-the-audit-rules)), it has no rules. |
| Someone on Hicks or Winterfell logging in to `smaug` | **Key-only `sshd` since 2026-11-24.** `smaug` holds the household's media and the `erebor` pool. Two hosts reach its `22`, each by a host-scoped pass on `morpheus` ([`network.md`](network.md)): `prometheus`, as the read-only backup user `frodo`, and `desktop-02` on Hicks, as the administrator `gerrrt`. From 2026-11-13 `gerrrt` logged in by password, allowed both on the user and in the SSH service's *Password Login Groups*, while the documents said `frodo` was the only user. Both settings were cleared in the TrueNAS UI on 2026-11-24. `sshd_config` then had no `Match` block left, and a connection as `gerrrt` or `root` was offered `publickey` alone. `gerrrt` is kept by [ADR-0138](adr/0138-keep-gerrrt-as-smaugs-administrator-account.md): `FULL_ADMIN` and sudo for all commands, with the password asked every time, and a checkout of this repository that can neither push nor decrypt. Its key and its password together are root on `smaug`; that is the residual. Since [ADR-0148](adr/0148-converge-smaug-from-a-root-owned-checkout-on-the-pool.md) root also holds a checkout, at `/mnt/erebor/apps/converge/HomeLab`, which converges `stacks/media` and the root-run collectors on `main` hourly. So a merge to `main` runs as root on `smaug` within the hour, behind the signature and CI gates `prometheus` and `trinity` have. It needs no key: the keyring holds GitHub's public signing key, and the stack has no secrets. [ADR-0139](adr/0139-keep-the-mcp-servers-api-key-on-smaug.md) keeps `ClaudeCode2`, an API key on `truenas_admin` with no expiry, which the TrueNAS MCP server on the operator's Windows desktop uses. The key alone is `FULL_ADMIN` over the API. The UI allowlist limits it to Hicks: on 2026-11-30 a request to the API from `morpheus`'s CasaBonita address, `10.0.40.1`, was refused with `403`, while the same request from `desktop-02` on Hicks reached it and was answered `401` for want of a key. |
| Someone who holds `prometheus` or `trinity` deleting the copies on `oracle` | **Closed at `oracle` since 2026-12-11.** Both hosts push their backups to `atropos` on `oracle` with a key limited only by `from=`, which runs any command, `docker` included, so whoever holds either host can delete every off-host copy. [ADR-0204](adr/0204-let-the-backup-keys-add-to-oracle-and-never-delete.md) pins both keys to `homelab-backup-gate`, a forced command that lists, reads and adds copies, seals a set once its `MANIFEST` lands, and has no verb that deletes; `oracle`'s own timer ages them out by the time it wrote them, and `BackupGateRefusedRequest` fires on anything else a key asks for. The gate was installed on 2026-12-10 and both keys pinned to it on 2026-12-11 ([`stacks/wiki/README.md`](../stacks/wiki/README.md#pin-the-backup-keys-to-the-gate-once)); a `--check` from each host found no shell, and `prometheus`'s backup jobs then ran through it. What stays open: a held key can still fill `oracle`'s disk with new sets. |
| Someone who takes the owner's GitHub account running code in the house | **Held for four hours, with a page, since [ADR-0207](adr/0207-hold-code-merges-before-a-host-runs-them.md).** `prometheus`, `trinity` and `smaug` each converge `main` on their own ([ADR-0021](adr/0021-converge-on-a-timer-instead-of-deploying-over-ssh.md)): a merge runs as the operator on the first two and as root on `smaug`. The signature and CI gates prove a merge came through GitHub and passed, which is just as true of one made from a stolen session, and the ruleset's review cannot help a repository with one person in it. So a merge whose own change reaches anything a deploy runs waits four hours on each host from the first run that sees it, and `DeployCodeHeld` sends it to the phone at once; a host with the hold turned off sends `DeployHoldOff`. The owner releases it early, or freezes every host, only from a shell on that host, which the GitHub account does not give ([`converge-the-host.md`](runbooks/converge-the-host.md#when-code-is-held)). Docs-only merges are not held. What stays open: a merge the owner does not look at in four hours runs; and the paths a deploy never reads, `ansible/` and `tofu/` among them, are not held, because nothing runs them but a person on `phoenix`, who reads the diff then. |
| Someone with the trusted Wi-Fi key quietly joining | Kea's lease log reaches Loki; `UnknownDeviceOnTrustedSegment` fires the first time a MAC appears on VLAN 50 in seven days ([ADR-0019](adr/0019-read-device-joins-from-the-dhcp-server.md)) |
| Losing visibility of a failure | 255 alert rules, 30 days of metrics and logs |
| Someone on a reachable VLAN silencing an alert to hide a failure | Alertmanager binds to `127.0.0.1`, and shares a Docker network with neither published app (Grafana, speedtest-tracker); silences are made on `prometheus` itself |
| Mains power loss | **The rack, yes; the monitoring path, yes — on two laptop cells that were measured for the first time on 2026-09-12.** A pack fitted to `mjolnir` on 2026-08-28 passed its self-test; the switch carrying `prometheus` and `oracle` has been on UPS power since 2026-09-08 ([#110](https://github.com/Gerrrt/HomeLab/issues/110)): a TP-Link at first, and now the MokerLink at U14 on UPS outlet group 3; the laptops ride a cut out on their own batteries, which `HostBatteryHealthLow` in `host.rules.yaml` now reads — `prometheus`'s cell was replaced on 2026-09-18 and reads 101 % of design, `oracle`'s was replaced on 2026-09-29 and reads 100 %, its design figure rather than a learned one ([#531](https://github.com/Gerrrt/HomeLab/issues/531)) — and **each runtime was measured once: `prometheus`'s on 2026-09-19, about 2.5 hours from full at the stack's load, and `oracle`'s on 2026-09-29, about 5.2 hours**; since the same day the projection is recorded on every cut and pages under thirty minutes (`HostBatteryRuntimeLow`, [#532](https://github.com/Gerrrt/HomeLab/issues/532)), but neither pack reports a moving cell temperature, so this row is answered for both hosts' runtime and for neither's cell temperature — see below. **What happens when the cut outlasts the pack is configured and accepted without a live test.** Since 2026-09-23 the firewall's NUT server reads `mjolnir`, and `Saruman` and `smaug` subscribe to it on their own gateway addresses, so a real cut would now try to run the sequence [ADR-0049](adr/0049-shut-down-on-the-ups-from-a-nut-server-on-the-firewall.md) decides: `Saruman` and `smaug` halt first and `morpheus` last. Since the move into the 32U rack on 2026-11-06 the PDU also carries `trinity`, `gandalf` and the console, with `smaug` racked and on the PDU directly rather than by its old long cord to the media room. [ADR-0107](adr/0107-subscribe-trinity-to-the-ups-and-bound-saruman-s-guest-stop.md) makes `trinity` a third subscriber and bounds `Saruman`'s guest stop. `Saruman`'s half was applied on 2026-11-13 (`down=90` on the four ordered guests, and its monitor stays logged in until they are down); `trinity`'s subscription, `HOSTSYNC 600` on `morpheus` and the card's 16-minute threshold followed on 2026-11-20, so all three subscribers would now halt before the pack empties; `gandalf`, the console and `neo` are left to the pack by decision. The pack itself is unmeasured: about 47 minutes at 21 % load is the card's own estimate. Neither the forced-shutdown proof nor a mains pull will be run ([ADR-0121](adr/0121-accept-the-ups-shutdown-without-a-live-test.md)) |
| The estate being down while the person who runs it is unavailable | **Documentation, yes; data, no copy outside the house, by decision.** ADR-0011 puts the emergency tier on paper; [ADR-0023](adr/0023-keep-the-household-recovery-path-outside-the-estate.md) extends the same reasoning to the sensitive tier's data. That tier has held real photographs since 2026-09-28. [ADR-0122](adr/0122-drop-the-household-copy.md) dropped their copy outside the estate, so a loss of the house loses them — see below |

What it explicitly does **not** defend against: a determined attacker with
physical access to the rack, a supply-chain compromise in an upstream container
image, or a vulnerability in pfSense itself. There is no egress filtering by
domain or by port
([ADR-0014](adr/0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md)
says why not for the lab, and the reason generalises), and no MFA on the
internal services.

**The MFA gap has an expiry now, and it is not one gap.**
[ADR-0022](adr/0022-expire-the-sso-deferral-when-the-tier-holds-real-data.md)
ends [ADR-0008](adr/0008-place-services-by-data-trust.md)'s SSO deferral on a
state rather than leaving it open: the first real secret, photo or document in
the sensitive tier, any reachability from outside the house, or a third account
holder — whichever comes first. **The second of those has now fired and the
deferral was re-accepted**, not ended:
[ADR-0042](adr/0042-terminate-the-remote-path-on-the-lab-and-route-it.md) opens
a WireGuard path terminating on the lab, which takes ADR-0008's *no external
exposure* premise with it. Nothing in the tier became reachable — it is on
Winterfell, and the tunnel reaches the lab only — but the lab's own Grafana on
`alexander` did, and that is one of the three below that cannot carry a factor
at all. **The first trigger fired on 2026-09-28**, with Immich's first real
photographs, **and the deferral was re-accepted again**
([ADR-0075](adr/0075-re-accept-the-sso-deferral-once-the-tier-holds-real-data.md)):
no identity provider, and Immich named as the residual that matters. The third
trigger keeps its full force, and so does the second for anything on the tier.
The floor is per-application TOTP. It is enrolled on Home Assistant
(2026-09-28), Stirling-PDF (2026-09-29), and Vaultwarden and Paperless-ngx
(reported 2026-10-02). It does not reach everything. Vaultwarden, Paperless-ngx and Home Assistant
can each carry a second factor; **Grafana, Immich and AdGuard Home cannot** —
Grafana OSS has no MFA in any edition, Immich's upstream has declined it and
points at OAuth, and AdGuard has one password-only admin account. For those
three an identity provider is the only route to a second factor rather than a
heavier alternative to one. Miniflux joins them ([ADR-0057](adr/0057-add-miniflux-to-the-sensitive-tier-with-its-fetcher-kept-off-winterfell.md)): it has no TOTP, and
its passkeys are a second way to log in rather than a second step, so they
are left off. Memos joins them too
([ADR-0059](adr/0059-add-memos-to-the-sensitive-tier-for-notes-and-keep-documentation-in-docs.md)): passwords
and SSO, nothing between. So does Mealie
([ADR-0060](adr/0060-add-mealie-to-the-sensitive-tier-as-recipes.md)): it has
OIDC and LDAP and no factor of its own, accepted because recipes are the only
thing it holds. So does linkding
([ADR-0061](adr/0061-add-linkding-to-the-sensitive-tier-behind-one-factor.md)),
which offers OIDC or a trusted proxy header and nothing of its own. Actual is
another ([ADR-0062](adr/0062-add-actual-to-the-sensitive-tier.md)): its only factor beyond the one household
password is OpenID, and in password mode every signed-in device shares one
session that a password change does not end.
Wealthfolio is another, since 2026-12-04 ([ADR-0177](adr/0177-add-wealthfolio-to-the-sensitive-tier-for-investments.md)): one
household password, OIDC as the only route to more, and sessions that a
password change does not end either.
[ADR-0222](adr/0222-re-accept-the-sso-deferral-for-wealthfolio-and-memos.md)
answers ADR-0075's third reopen condition for Memos and Wealthfolio: the
deferral is re-accepted, with both named beside Immich and Actual.
**Every one of these is deployed and holds real data
today**, which makes "no MFA" a standing property of the estate rather than a
pending piece of work — for Grafana, Immich, AdGuard Home and the others with
no factor of their own, it closes when an identity provider exists and not
before.

**Availability of the data is a separate question from access to it, and it now
has an answer too.** ADR-0008's tier holds the household's credentials,
photographs and documents on one mini PC behind a private CA, so if that box is
down and the person who runs it is unreachable, the credentials for recovering
everything else sit behind the thing that broke — and step-ca means the browser
refuses the handshake rather than degrading.
[ADR-0023](adr/0023-keep-the-household-recovery-path-outside-the-estate.md)
declines to make any of it highly available and constrains the path instead:
**nothing the household needs in an emergency may have the estate on its only
route.** The household's own credentials are recoverable without Vaultwarden;
nothing on the break-glass card depends on a certificate this estate issues;
and nothing physical may be operable only through Home Assistant. Those fall
due on ADR-0022's triggers — the first real credential, photo or document.
ADR-0023 also required an encrypted copy of Immich, Paperless-ngx and Actual
outside the estate. [ADR-0122](adr/0122-drop-the-household-copy.md) dropped
that requirement on 2026-11-21. **The residual is the whole house**: the
photographs, documents and budget are on `trinity` and, encrypted, on
`oracle`, in the same room and on the same power, and a fire, flood or theft
that takes the rack takes every copy
([*What backs Immich up*](../stacks/sensitive/README.md#what-backs-immich-up-and-what-does-not-yet)).
Accepted by the operator.

**The estate's own backup sets leave the house too, without a key.** Decided
2026-09-20 ([ADR-0048](adr/0048-carry-the-estates-backup-sets-with-the-second-recipient.md))
and moved on 2026-11-24
([ADR-0132](adr/0132-carry-the-offsite-copy-on-the-spare-drive.md)): the
newest firewall export, volume set, NAS set and wiki set are carried onto the
offsite drive, the spare `HOUSEHOLD` drive, which holds no key. **Losing that
drive discloses ciphertext only.** Until 2026-11-24 the sets rode on the
offline medium that holds the second age recipient, beside a key that opens
them. That medium may still hold those older sets until its holder deletes
them, so **losing the key medium still carries the old disclosure delta**:
the key alone already means rotating every credential in the repository, and
those sets add the firewall's rule bodies and WAN address, the device password
hashes in the export, and `grafana.db`. Accepted. The cost of the move is
that a successor needs the drive and a key, two things rather than one.

**Intrusion detection has been running** on **Skids (VLAN 20)** since
2026-08-21 and on **Degens (VLAN 10)** since 2026-09-02, one Suricata process
per interface.
Suricata sits on `morpheus` rather than the hypervisor because it is the only
device that sees the IoT and guest segments, per
[ADR-0006](adr/0006-detect-at-the-chokepoint.md). Alerts reach Loki through the
firewall's syslog pipe, with `classification`, `priority` and `interface`
parsed into labels; `SuricataHighPriorityAlert` and `SuricataAlertStorm` are
armed against them per interface, and the `homelab-security` dashboard charts
them next to the firewall's own block decisions.
[`runbooks/enable-suricata.md`](runbooks/enable-suricata.md) covers the setup
and the tuning.

Three limits, stated rather than implied:

- **It is alert-only.** `Block Offenders` is off on both interfaces and stays
  off until a fortnight of understood alerts on each, and probably not on VLAN
  20 even then — an auto-block there can take out a camera or the alarm hub.
  On VLAN 10 it would hit a guest's device whose owner cannot be told why.
- **It watches two segments.** Skids and Degens; the rest are unwatched. WAN
  deliberately never will be.
- **It sees plaintext only.** Suricata cannot inspect inside TLS, so the useful
  signal is DNS, SNI, JA3 and the diminishing share of traffic still in the
  clear.

**Suricata dying is detected as of 2026-09-03, and Suricata going mute as of
2026-09-12.** A quiet IDS and a stopped one produce identical log output for an
hour at a time, so `SuricataStopped` in `prometheus/rules/ids.rules.yaml` reads
the firewall's process table over SNMP and fires per declared interface within
ten minutes ([#90](https://github.com/Gerrrt/HomeLab/issues/90)). It proves the
process is alive, not that it is inspecting anything. `SuricataLogsStopped` in
`loki/rules/security.rules.yaml` covers the rest of that gap slowly: it fires
once both interfaces have been silent for nine hours, a window read from 22 days
of the stream whose longest silence was 75 minutes, and it cannot see one
interface going quiet on its own — the guest segment is silent for days at a
time ([#441](https://github.com/Gerrrt/HomeLab/issues/441)). Re-measured on
2026-09-17 over 27.7 days, the worst aggregate silence was 80 minutes and the
guest segment alone crossed nine hours seven times, so the window holds and the
decision to aggregate is what keeps the rule quiet. The runbook's test alert is
still the only proof that it detects.

**A limit none of the three names, and no rule here closes: Suricata is not a
protocol logger, and the lab is out of reach.** SNI, TLS fingerprints and certificate metadata — the
ground the plaintext limit gives up — are Zeek's (JA4+ since
[#776](https://github.com/Gerrrt/HomeLab/issues/776), by
[ADR-0069](adr/0069-vendor-the-ja4-scripts-into-the-sensor-stack-rather-than-build-an-image.md)), and east-west traffic between
the lab's domain guests crosses no router, so `morpheus` never sees a packet of
it ([#437](https://github.com/Gerrrt/HomeLab/issues/437),
[ADR-0006](adr/0006-detect-at-the-chokepoint.md)). The sensor's
logs stay on `alexander` and never reach `10.0.99.20`, which ADR-0007 requires
and [ADR-0020](adr/0020-run-the-lab-stack-in-a-guest-with-its-own-prometheus.md)
enforces by giving the lab no Alertmanager for a ruler to deliver to. So the
absence rule this section describes has no estate-side Zeek equivalent. The
lab's own Prometheus has `ZeekConnLogStopped`, and the estate's
`GuestServiceUnhealthy` reads the guest's services, but whether that sensor is
still running is answered first on the hypervisor, as guest
state crossing under
[ADR-0028](adr/0028-let-guest-liveness-cross-but-not-guest-telemetry.md), by the
`homelab_zeek_mirror_active` gauge #437 builds alongside the mirror. That mirror
is `tc` on `Saruman`'s existing Linux bridge, not Open vSwitch, and the gauge
reads 1 only while every port of the bridge mirrors to the sensor and packets
arrive
([ADR-0068](adr/0068-mirror-the-lab-bridge-to-zeek-with-tc-not-open-vswitch.md));
`ZeekMirrorInactive` pages when it does not. It proves the mirror, not the Zeek
process inside the guest, and says so.

**Device joins are detected as of 2026-09-04**, from the DHCP server rather
than from the wireless. `morpheus` ships Kea's lease log to Loki, and the first
lease a MAC takes on Hicks or Winterfell in seven days raises an alert —
warning on the trusted segment, critical on management, where nothing has
joined in the 13 days of logs the rules were written against. The eero cloud
was rejected as the source: it is a two-minute poll of Amazon for an event the
firewall logs in the same second, and it is unavailable exactly when the WAN
is ([ADR-0019](adr/0019-read-device-joins-from-the-dhcp-server.md)).

Three limits here too. **It sees leases, not associations** — a device with a
static address never asks, and never appears. **It sees the segment, not the
radio**: on Hicks it cannot tell a new laptop on the cable from a new phone on
the Wi-Fi, and it never knows which access point. And **the noise floor is
private MAC addresses**: iOS and Android rotate them per network, so a
rotation reads as a new device, which is accepted rather than filtered out
because filtering it would blind the rule to the addresses an intruder would
present.

## Segmentation

Default deny holds for **Switch LAN**, **Winterfell (99)**,
**ImaginationLAN (30)**, **CasaBonita (40)**, **Skids (20)** and
**Degens (10)**. Each blocks every other segment explicitly before its egress
rule, and the narrow exceptions that exist — SNMP to the iLO and to the switch,
SSH to the firewall, the enumerated passes from Hicks into management — are
listed in [`network.md`](network.md) and in
[ADR-0013](adr/0013-segment-access-as-implemented.md).

**It does not hold for Hicks (50)**, and since 2026-09-08 that is a decision
rather than an omission. Hicks reaches management on a named list above a
logged block, and reaches all of ImaginationLAN by a rule that says so — the
lab is meant to be reachable from trusted workstations, and cannot be narrowed
until there is a list of what a workstation needs in it. The lab exists now;
the list is what ADR-0031 waits on.
[ADR-0031](adr/0031-narrow-hicks-to-a-named-list-on-winterfell-and-leave-the-lab-open.md) records
both, and the two deviations it deliberately left in place: the lab rule is
TCP-only, with the catch-all carrying the rest, and the DNS and NTP passes to
`10.0.99.1` carry nothing because Hicks resolves at its own gateway.

**The switch LAN was the other exception and is not any more.** Since 2026-09-02
that interface carries six logged blocks — one per VLAN — above an egress rule
renamed *Allow internet*, with DNS, NTP and, since 2026-11-23, `neo`'s syslog
to the gateway the only passes above them
([#229](https://github.com/Gerrrt/HomeLab/issues/229),
[ADR-0127](adr/0127-relay-neos-log-through-morpheus.md)); since 2026-09-06
nothing on Winterfell can reach it either
([ADR-0025](adr/0025-close-the-switch-lan-to-winterfell.md)), apart from
SNMP from `10.0.99.20`. A second pass has been in force since 2026-11-11:
`trinity`'s Home Assistant to the switch's `api-ssl` on `8729`
([ADR-0111](adr/0111-read-the-switch-from-home-assistant-over-api-ssl.md),
[#1388](https://github.com/Gerrrt/HomeLab/issues/1388)).

**What the claims say is proved from the ruleset every day, and from packets
by hand.** `check_firewall_claims.py` derives
[`firewall-claims.yaml`](firewall-claims.yaml) from `pfctl` and fails on a
difference. That cannot see a VLAN interface on the wrong segment, a switch
port on the wrong PVID, or a host with a leg on two segments, so
`segment_proof.py` sends the packets: one run from a host on each segment to
one listener in every segment and to the firewall's own addresses, judged
against the same file
([ADR-0192](adr/0192-prove-segmentation-with-packets-from-each-segment.md),
[`prove-the-segmentation.md`](runbooks/prove-the-segmentation.md)). The
first full set, on 2026-12-07, passed with nothing unproved; the lateral
movement alerts it was meant to trip mostly did not
([#2157](https://github.com/Gerrrt/HomeLab/issues/2157)), so a run from a
segment with one of those alerts now also tries each canary on two more
ports, unjudged, to raise it
([ADR-0196](adr/0196-sweep-two-ports-per-canary-so-the-segment-proof-trips-its-alert.md)). The re-run on 2026-12-08 passed
again and raised all four.

**pfSense terminates IPv6 at the WAN and routes none of it inside the
estate.** That was never written down and is now measured rather than assumed
([#353](https://github.com/Gerrrt/HomeLab/issues/353), 2026-09-07): the WAN
interface holds one global v6 address and a working v6 default route — the
firewall itself reaches the v6 internet in about 11 ms — while **no VLAN
interface has a global v6 address, and neither `radvd` nor `dhcpd6` is
running**. So `morpheus` offers nothing inside an IPv6 address or route, and
nothing inside can prefer a v6 default route that does not work, which is the
failure a half-configured v6 stack usually causes. The estate is addressed in
RFC1918 IPv4 by decision, and this paragraph is that decision.

**The eeros on Hicks do offer IPv6, measured 2026-11-17.** pfSense is not the
only thing that can send router advertisements. `rdisc6` on a Linux host on
Hicks heard three advertisers, all three eero Pro 6Es on that segment (OUIs
`9c:57:bc` and `fc:3f:a6`), acting as Thread border routers. Each advertises a
ULA on-link prefix that hosts take a SLAAC address from, and a route to a
second ULA prefix, the eeros' Thread mesh. Each sets router lifetime 0. Hicks
hosts therefore hold a ULA address, and those that accept route-information
options (macOS, iOS and Windows do; Linux does not by default) hold a working
route into the Thread mesh through an eero. **No v6 default route is offered**,
so the point above about preferring a broken route still holds. None of this
reaches `morpheus`. It stays on Hicks' layer 2 and the eeros' Thread radios,
so no firewall rule sees it. Whether the eeros may keep doing this, and
whether their Thread network is the one the HomePods on Skids also serve, is
[#1554](https://github.com/Gerrrt/HomeLab/issues/1554).

**The guest eeros do the same on Degens, measured 2026-11-30.** A five-minute
capture of ICMPv6 type 134 on `morpheus`'s `igc0.10` heard both guest eeros
(OUIs `fc:3f:a6` and `9c:57:bc`), each every minute or two, with the Hicks
shape exactly: router lifetime 0, one ULA on-link prefix with the autonomous
flag, and a route-information option to a second ULA prefix. A week of
`filterlog` agrees: the mDNS that reaches the firewall from Degens comes from
addresses in that on-link prefix. So guests hold a ULA address and, on macOS, iOS and Windows, a
route into a Thread mesh through an eero, and no v6 default route. None of it
crosses `morpheus`: the Degens network table holds no IPv6 prefix, so a v6
packet from a guest matches no pass and falls to the default deny, and the
tripwire is IPv4+IPv6 toward `fc00::/7` for the day that changes.

**The `WAN_DHCP6` gateway's monitor answers, since 2026-09-30.** From
2026-09-07 it reported 100% loss while the link was fine. `dpinger` was
monitoring the ISP gateway's link-local address, which does not answer
ICMPv6 echo, while traffic went through that same gateway. `make
gateway-state` collects both the status pfSense reports and whether each
family actually reaches the internet, and `GatewayMonitorUnreliable` fired
on that disagreement for three weeks.

The fix was a firewall change. The gateway's Monitor IP now points at
`2606:4700:4700::1111`, the address the collector's own v6 probe uses. The
next collection read status 1, 14 ms, and forwarding 1. The monitor now
measures the uplink, so a real v6 outage shows as `GatewayDown` and not as
the same alert that fired for a working link.

**IPv6 is where the segmentation pattern was finished last**, and both halves of the gap are
worth naming because the documents recorded only one of them for a while. The
first half is closed: the switch LAN interface carried pfSense's stock *Default
allow LAN IPv6 to any* with no IPv6 blocks above it, so on paper it reached
every VLAN, until the rule was disabled on 2026-11-30. Its counter read zero
packets when it went. The other half is closed too. CasaBonita,
ImaginationLAN, Skids and Degens each carried paired `inet`/`inet6` blocks
toward the six VLAN macros and neither toward the switch LAN, so their IPv6
catch-all reached it. Each one's switch-LAN block became IPv4+IPv6 on
2026-11-30, and by that evening the claims file reads all four segments' IPv6
rows empty. Both halves were latent rather than live, because `igc0` has only
a link-local address, which does not route, and on the far side `neo` has
IPv6 disabled since 2026-11-23, so the switch LAN holds no v6 address of the
switch's to reach. Whether IPv6 is carried inside at all was settled when
[#353](https://github.com/Gerrrt/HomeLab/issues/353) closed: pfSense does not
carry it, as the paragraph headed *pfSense terminates IPv6 at the WAN*
records, so neither half had anything to route. A third v6 path is not a
firewall rule at all. It is the
eeros' Thread mesh on Hicks and Degens, described above, which pfSense does
not mediate.
Whether it also reaches Skids is open on
[#1554](https://github.com/Gerrrt/HomeLab/issues/1554).

Every firewall claim in the paragraphs above is checked against the running
firewall rather than reviewed. The eero advertisements are the exception: they
are a layer-2 fact that `pfctl` cannot see, measured by hand with `rdisc6`. `docs/firewall-claims.yaml` states the posture in the form
`pfctl` can answer and `make check-firewall` diffs it against the live ruleset;
`make check-docs` asserts this section names the same segments the claims file
does. Neither can run in CI's sandbox — the ruleset is not in this repository
and deliberately never will be — so the first runs at deploy time and on a
timer. [ADR-0026](adr/0026-check-the-documents-where-the-truth-is.md) records
why that is the shape, and
[#363](https://github.com/Gerrrt/HomeLab/issues/363) is what built it.

**The firewall's own addresses are closed to every segment on ssh, http and
https**, apart from the admin UI and `sshd` at `10.0.99.1` to Hicks, `sshd`
there to `prometheus`, and the anti-lockout rule pfSense generates on the
switch LAN, which passes all three to that interface's own address and is
kept as the way back in
([ADR-0129](adr/0129-close-the-firewalls-own-addresses-and-take-passwords-off-its-ssh.md)).
The key `prometheus` logs in with runs one forced command there, a gate that
takes a fixed list of read verbs and refuses anything else, and the switch
export jumps through a tunnel-only user
([ADR-0150](adr/0150-hold-the-job-key-to-a-forced-command-on-the-firewall-and-off-trinity.md)).
That key is the jobs' own, `~/.ssh/id_ed25519_jobs`, on no account and
authorised only on the five logins the jobs make. `robo`'s default key is
also a key on the GitHub account, so a `gh:` import would trust it, and it
is authorised on none of them
([ADR-0152](adr/0152-give-prometheuss-jobs-a-key-of-their-own.md)).
Until 2026-11-23 each interface's *Block … to pfSense* rows named only that
interface's address. Every segment reached both on the WAN address, and Hicks
reached them on the lab's gateway as well. The question above could not see
it, because the WAN address is in no segment, so the claims file now asks a
second one: per interface, which of the firewall's addresses a host there
reaches on each of the three ports. `sshd` accepts keys only, and the console
at the rack is the one place a password still opens it. Since 2026-11-30 the
claims file asks a third question, `other`, of every other TCP and UDP port.
Every segment's `other` row is empty but Hicks's, which names Winterfell's
address: each reaches nothing of the firewall on those ports but its own
gateway's services, behind a logged block of everything else to (self).

**On Hicks the rest of the firewall is closed too, since 2026-11-30.** The
segment's own gateway passes DNS, NTP and ping, and a logged block of
everything else to *This Firewall (self)*, IPv4+IPv6, sits below them and
above the rule that opens the lab to Hicks. So the workstation segment the
operator administers from reaches the firewall on its management address, by
the enumerated passes [`network.md`](network.md#hicks--vlan-50--trusted)
lists, and on its gateway's services, and nowhere else: not the lab's gateway
and not the WAN address, on any port. `firewall-claims.yaml`'s `other` row for
Hicks reads `[Winterfell]`.

**On every other port, Winterfell is closed to the firewall since
2026-11-30**, as Degens is. The segment passes DNS, NTP and ping to
`10.0.99.1`; `prometheus` alone passes SNMP to it and `trinity` alone NUT;
then a logged block stops everything else to *This Firewall (self)*. Until
then the segment's catch-all carried every port but the three blocked ones to
`10.0.99.1` and to the WAN address. The
claims file's `other` row for Winterfell is empty, and `make check-firewall`
holds it there. So are the rows for the switch LAN, CasaBonita,
ImaginationLAN, Skids and Degens, closed the same day.

**Winterfell is the half that has since been narrowed.** On 2026-09-02 the Hicks
interface gained ten host- and port-scoped passes into 99 and a logged *Block
access to Winterfell* under them, so Hicks now reaches management on an
enumerated list — SSH and ping to the segment, the firewall's admin UI, resolver
and NTP, the wiki, Grafana, and the UPS card — and nothing else. Since
2026-11-30 two parts of that list name hosts rather than the segment: the UPS
card answers `desktop-02` alone, and the two corporate laptops reach none of
it. [`network.md`](network.md#hicks--vlan-50--trusted) holds the list and is
the document to read for it. ADR-0013 read the ruleset the day before that landed
and describes the wider state; it is left as written, per ADR-0001, and this
section is where the current posture lives.

This section previously said "three exceptions", ADR-0002 said two, and ADR-0008
said five. All three were counts, and a count cannot express "reachable because
a catch-all was reached". ADR-0013 supersedes ADR-0002's rule count and replaces
it with a list; the audit behind it is recorded there. **A document that overstates
a control is worse than one that admits the exception**, and this one overstated
it for as long as it was a number.

Everything else — IoT, media, guest — gets internet and nothing more.

That sentence is about what those segments *initiate*, and two decisions now
reach into them without touching it.
[ADR-0016](adr/0016-open-casabonita-inward-and-keep-it-terminal-outward.md)
writes passes into CasaBonita for the NAS and
[ADR-0035](adr/0035-scope-the-99-to-20-rule-to-the-hue-bridge.md) one into
Skids, and they are at different stages — this paragraph said neither was
created, and half of that stopped being true on 2026-09-16. **CasaBonita's
exist.** Hicks reaches `10.0.40.30` on `443` and `8096`, and `10.0.99.20`
reaches it on `9100` and `22`: four host- and port-scoped passes above *Block
access to CasaBonita*, verified in position with `pfctl` rather than read off
the web UI, where an appended rule looks present while matching nothing.
ADR-0016 wrote three and four exist, because the Hicks pass is split rather
than carrying a port list, and the `22` was inert until 2026-09-19, when
[`build-the-nas.md`](runbooks/build-the-nas.md) §6.2 switched SSH on for the
backup pull — TrueNAS ships it disabled
([ADR-0040](adr/0040-run-truenas-on-smaug-and-keep-the-media-stack-in-this-repository.md)),
and [ADR-0045](adr/0045-pull-jellyfins-state-from-a-snapshot-over-ssh.md) is
the decision that turned it on: key authentication only, one unprivileged
read-only user, reachable from `10.0.99.20` alone by the rule that already
existed. The residual it leaves, accepted, is one more service on the NAS
with one more key that reads it — a key that lives on the host already
holding the estate's age identity, and reads a directory that includes
Jellyfin's users' password hashes — and, since Audiobookshelf was deployed
on 2026-09-29, its users' hashes too, in the same pull
([ADR-0050](adr/0050-add-audiobookshelf-to-the-media-tier-behind-a-fifth-hicks-pass.md)),
and since Navidrome's on 2026-09-30, the hashes in its `navidrome.db`
([#141](https://github.com/Gerrrt/HomeLab/issues/141)).
**Two more are for the phones on Hicks, and both exist.** The
issues that proposed Audiobookshelf and Navidrome each said no new rule
would be needed; the Hicks passes are per port, so each needs one.
`Allow 4533 to smaug`, for Navidrome
([#141](https://github.com/Gerrrt/HomeLab/issues/141)), was created on
2026-09-22 ahead of the service, and what could be proved without a listener
was: its position above the block, read from `morpheus`, and the monitoring
host still refused on `4533`. That Hicks reaches it was proved at the deploy
on 2026-09-30 ([`build-the-nas.md`](runbooks/build-the-nas.md) §6.6). `vlan50 net →
10.0.40.30:13378`, for Audiobookshelf, was created by §6.5 and a Hicks
workstation reached it on 2026-09-29 — ADR-0050 calls it the fifth; it is the
seventh. Neither adds a residual `8096` did
not already have: each first admin is made before a phone is pointed at it,
and the libraries behind both are mounted read-only.
**One more is for workstations, and it writes.** `vlan50 net →
10.0.40.30:445`, `Allow SMB to smaug`, lets a Hicks workstation mount the
`media` share ([ADR-0051](adr/0051-let-hicks-workstations-mount-the-media-share-as-a-user-of-their-own.md)).
It was created on 2026-09-23, and a Hicks workstation has mounted the share
through it. Its residual is the one write access always
carries: a workstation holding the password can delete or encrypt the library.
The library is replaceable (ADR-0008), so this is accepted. Since
2026-11-29, [`build-the-nas.md`](runbooks/build-the-nas.md) §4.2 snapshots
`erebor/media` nightly and keeps two weeks, so a deletion or an encryption
through the share can be undone from the root shell. An SMB client cannot
change or delete a snapshot. What limits it is the user: `samwise` is a second SMB
user, typed on workstations and never stored on a television, so the
televisions' `bilbo` and the workstations' credential are revoked apart.
Only `samwise` can write the library. Since 2026-11-25
[ADR-0134](adr/0134-make-the-televisions-smb-user-read-only-on-the-media-share.md)
has made `bilbo` read-only and granted write to `samwise` by name, by
[`build-the-nas.md`](runbooks/build-the-nas.md) §5 *Make `bilbo` read-only*.
The same pass puts an SMB login prompt in front of everything on Hicks, the
corporate laptop included, as `443` already puts the TrueNAS one.
**One more is from ImaginationLAN, and it exists.**
`10.0.30.20 → 10.0.40.30:2049`, `Allow NFS from Saruman to smaug`, lets the
hypervisor mount `erebor/iso`, the ISO store Packer builds templates from
([ADR-0072](adr/0072-put-the-iso-store-on-smaug-over-nfs-to-saruman-alone.md)).
It was created on 2026-10-01. `Saruman` mounts the share through it, and
`alexander`, on the same segment, is refused.
Its residual is the one NFS with `sec=sys` always carries: the export trusts
an address. Anything on VLAN 30 that took `Saruman`'s address could replace
an installer, and every template built from it afterwards would carry the
change. The control is not the rule. It is a daily hash of every file on
the store against the list in `scripts/collect-iso-store-state.sh`, run on
`Saruman`, which pages `IsoChecksumMismatch` if a listed ISO changes and
warns on any file the list does not name. `phoenix`, which runs Packer, holds
read-only `PVEAuditor` on the store and cannot write to it. The gap this
leaves is up to a day between a replacement and the page; a template built
inside that day is the one to suspect. Root on `Saruman` maps to
`pippin`, which owns that one directory, so the hypervisor is not root on
the NAS.
**And one more from ImaginationLAN, for the backups, and it exists.**
`10.0.30.80 → 10.0.40.30:2049`, `Allow NFS from golem to smaug`, carries
`golem`'s PBS datastore on `erebor/pbs`
([ADR-0053](adr/0053-run-pbs-on-saruman-with-its-datastore-on-smaug-over-nfs.md)).
It was created on 2026-10-03 by
[`build-the-backup-guest.md`](runbooks/build-the-backup-guest.md) §4;
`golem` mounts the share through it, and `alexander` is refused. Its
residual is the same address trust as `Saruman`'s export, and two things
bound it: every backup is encrypted on `Saruman` before it leaves, so a host
that took `golem`'s address reads ciphertext, and what it could still do,
destroy the datastore, is what the fourteen daily snapshots TrueNAS keeps of
`erebor/pbs` are for. Root on `golem` maps to `backup`, uid 34, which owns
that one dataset.
**One more from Hicks writes.**
`vlan50 net → 10.0.40.30:5800`, `Allow 5800 to smaug`, is for MakeMKV, the
disc ripper
([ADR-0114](adr/0114-rip-discs-on-smaug-with-makemkv-started-only-to-rip.md));
[`build-the-nas.md`](runbooks/build-the-nas.md) §6.11 created it on 2026-11-28. The GUI
behind it has **no login**, and while it runs everything on CasaBonita
reaches it too, the game consoles included. Whoever reaches it can read the
disc in the drive and write into `erebor/media/rips`, the one library folder
it mounts, and no other. That is a way to fill the pool, not to reach the
films, and the other services' read-only mounts are unchanged. The control is
time: the service sits behind a compose profile, a session ends with the
container removed, and between sessions nothing listens on `5800`. Its
restart policy is `"no"`, so a reboot does not reopen it, and every start
first checks that the SCSI-generic node it is handed is still the DVD drive
and not a pool disk. Accepted
on those terms. A container left running is the failure to watch for, and
[`rip-a-disc.md`](runbooks/rip-a-disc.md) ends every session with its removal.
**Three more, for the television, exist since 2026-10-19.**
`10.0.99.40 → 10.0.40.40` passes `3001/tcp` and `9/udp` and rejects
`3000/tcp`, so Home Assistant can drive `mediatv` and wake it
([ADR-0097](adr/0097-reach-the-lg-tv-from-home-assistant-and-wake-it-across-the-vlan.md),
[#1218](https://github.com/Gerrrt/HomeLab/issues/1218)). The source is the
most trusted tier and the destination is a guest-trust device. The residual
is that Home Assistant parses whatever the TV sends back, and the integration
does not verify the TV's self-signed certificate, so a device that took the
TV's address would get a key that controls the TV and nothing else. There is
also a request-forgery residual. `aiowebostv` connects to whatever input-socket
URL the TV returns, so a compromised TV can make Home Assistant send a blind,
unauthenticated websocket `GET` anywhere `trinity` reaches. The firewall rules
for the TV do not limit that connection. All three are accepted: the first two
as ADR-0035 accepted the Hue bridge's, and the third on the condition that
nothing `trinity` reaches acts on an anonymous `GET`. That was
checked on 2026-10-19 from inside the Home Assistant container, before the TV
was paired. Every service that can act refused an anonymous `GET` with 401,
403 or 405, or redirected it to a login. The rest only read. ADR-0097 records
the bound, and that the fix belongs in `aiowebostv`.
[`network.md`](network.md) holds the current list. **Skids has one, since
2026-09-28:** `10.0.99.40 → 10.0.20.20:80,443/tcp` — Home Assistant to the Hue
bridge, the one device on that segment with a local API — above the block that
has stood between 99 and 20 since the segments existed
([#134](https://github.com/Gerrrt/HomeLab/issues/134),
[ADR-0035](adr/0035-scope-the-99-to-20-rule-to-the-hue-bridge.md)). Nothing on
Skids can start a connection through it; the #223 tripwire read 0 after
pairing. **Three more, for the HomePods, exist since 2026-10-21**
([ADR-0099](adr/0099-control-the-homepods-from-home-assistant-and-leave-their-audio-out.md),
[#1226](https://github.com/Gerrrt/HomeLab/issues/1226)). They run from
`trinity` to four reserved addresses on `5353/udp`, `7000/tcp` and the dynamic
range `49152–65535/tcp`, because each HomePod picks its AirPlay 2 event and
data ports per session. They are outbound only. Audio is left out because
pyatv's stream needs the HomePod to send to random ports on Home Assistant's
side, which would have Skids initiating into Winterfell. The HomePods ignore
discovery from another subnet, so that traffic is NATed to `10.0.20.1` on its
way into Skids. The HomePods therefore see the firewall's address, not
`trinity`'s, and they treat it as a device on their own network.

**One more, into Hicks, Skids and Degens, exists since 2026-11-11**
([ADR-0112](adr/0112-probe-the-eeros-by-icmp-from-prometheus.md),
[#1228](https://github.com/Gerrrt/HomeLab/issues/1228)): `prometheus` to the
alias `eeros`, the eight eero units' reserved addresses, on ICMP `echoreq` and
nothing else. It is the first pass from Winterfell into Hicks or Degens. It
gives the units nothing to start a connection with, and no port is opened on
them, so the residual is that `prometheus` learns whether each is up. The
exporter that sends the echo keeps `cap_drop: [ALL]`. It pings over an
unprivileged datagram socket, not a raw one.

**A second into Hicks exists since 2026-11-17**
([ADR-0119](adr/0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md)):
`prometheus` to `heimdall`, the office wall dashboard, at
`10.0.50.15:9100/tcp`, for `node_exporter`. It carries the same residual as
`smaug`'s below. The endpoint is unauthenticated, but the Pi's own
`nftables` admits 9100 from `10.0.99.20` alone, and drops everything but SSH
besides (`build-heimdall.md` §2), since 2026-11-25. The Pi itself holds no
credentials: the pages it shows are served by `trinity`, and their tokens are
added there.

One of CasaBonita's passes is a monitoring pass, and it carries a residual worth
naming. `10.0.99.20 → 10.0.40.30:9100` lets Prometheus scrape `node_exporter`
on the NAS ([#256](https://github.com/Gerrrt/HomeLab/issues/256)), and that
endpoint is **unauthenticated**. The firewall rule is what stops other segments
reading it; nothing stops CasaBonita itself, because the televisions and the
game consoles share that broadcast domain and the firewall never sees those
packets — the same property that lets them reach Jellyfin, working the other
way. node_exporter has no write API, so the exposure is disclosure of the
host's shape: filesystems, uptime, load. Accepted, and the same class as the
unauthenticated ports the observability stack publishes. Audiobookshelf's
`13378` is reachable the same way and is not the same residual: everything
there but its health and status endpoints wants a login.

The same broadcast domain reaches everything else `smaug` listens on, and the
read-only audit of 2026-11-13 listed it. Each port, and what stands in its
place of a firewall rule:

- **`22`**: `sshd` offers `publickey` alone, since 2026-11-24.
- **`80` and `443`**: the web UI. Since 2026-11-25
  [`build-the-nas.md`](runbooks/build-the-nas.md) §6.13 has set an allowlist
  and an HTTPS redirect, so only Hicks' addresses get the UI. The allowlist
  is a check on the source address, but a television cannot complete a TCP
  connection while claiming a Hicks address, because the replies route off
  the segment.
- **`139` and `445`**: the `media` share, behind an SMB login. The
  televisions hold `bilbo`'s credential anyway, and since 2026-11-25 it
  reads and cannot write
  ([ADR-0134](adr/0134-make-the-televisions-smb-user-read-only-on-the-media-share.md)).
- **`111` and `2049`**: NFSv4, whose two exports name `10.0.30.20` and
  `10.0.30.80`. A host on CasaBonita is neither, and cannot claim to be, for
  the same reason as for the UI.
- **`4533`** is Navidrome, behind its own login, and **`8096`** is Jellyfin,
  which the televisions are there to reach.
- **NetBIOS, mDNS and WS-Discovery** announced the host, its name `truenas`
  and its share to the segment until §6.13 turned them off on 2026-11-25.

Accepted while the televisions share the segment, as §6.13 narrowed it. The
alternative is a segment of `smaug`'s own, which would put every television
stream through the firewall.

The row ADR-0008 wrote as `99 → 20` is narrower than it read: one host,
`trinity`, to the Hue bridge on two ports and, since 2026-10-21, to the
HomePods on ADR-0099's three rows, with every other device on Skids still
unreachable from anywhere, and both segments still initiating nothing. The
HomePod rows reach the devices today. Home Assistant has not added them yet,
because of a pyatv bug that
[ADR-0113](adr/0113-patch-pyatvs-unicast-scan-locally-until-upstream-ships-a-fix.md)
patches locally, and that is not a firewall matter. The tripwire below is the check
that the second half holds — waiting on Skids, and since 2026-09-16 actually
checking on CasaBonita.

That sentence is now checked rather than asserted. Four **tripwire** rules
sit below the block rules that stop each cross-segment path and above the
`→ any` egress rule: three on the terminal interfaces
([#223](https://github.com/Gerrrt/HomeLab/issues/223)), `pass` + `log` for
`<terminal net> → Internal_Segments`, and a fourth on ImaginationLAN
([#234](https://github.com/Gerrrt/HomeLab/issues/234), decided by ADR-0014),
`pass` + `log` for `<lab net> → House_Segments`. Degens', Skids' and
CasaBonita's rules have each pointed at an alias of their own since
2026-11-30, `Degens_Tripwire`, `Skids_Tripwire` and `CasaBonita_Tripwire`:
every internal prefix but the segment's own, which adds the other terminal
segments and the WireGuard peers to what `Internal_Segments` names, and
`fc00::/7`, with the rule IPv4+IPv6. The lab's rule points at a
different alias on purpose: `Internal_Segments` names the lab itself, so
against it every DNS query from the lab to its own gateway logs as a crossing
— 1,239 such lines in the rule's first three days after 2026-09-06, none of
them real, which is why #234 is not closed by the rule existing. Since
2026-11-30 that alias is `Lab_Tripwire`, which nests `House_Segments` unchanged
and adds `fc00::/7`, with the rule IPv4+IPv6. It leaves the WireGuard peers out
on purpose: the lab reaches them through the firewall, by a hairpin on
`igc0.30` that [`network.md`](network.md) records. They log nothing while
the design holds, and cost nothing; if one ever logs a line,
`TerminalSegmentReachedInternalNetwork` or `LabSegmentReachedInternalNetwork`
fires on it. Before them the first of those alerts matched `action="pass"`
against a firewall that logged only blocks, so it could not fire for any input
— the control was described here and not actually watched. Note that a
firewall restore from a backup older than 2026-09-01 drops them silently; the
restore runbook checks for them.

**On CasaBonita that tripwire is now the only control watching the segment**,
and since 2026-09-16 there is something on it worth watching. `smaug` at
`10.0.40.30` is scraped rather than pushing, by the same ADR-0016 decision that
keeps the segment terminal outward: it runs no Alloy agent, and with the agent
go its logs, because Loki has no pull — ingest is a push or it is nothing — so
the only rule that would centralise them is the `40 → 99:3100` the ADR
refused, and refusing it is the residual recorded in
[*Known exposure*](#known-exposure)
([#255](https://github.com/Gerrrt/HomeLab/issues/255)). Its SMART attributes
were the same residual until
[ADR-0047](adr/0047-collect-smaug-smart-through-a-root-cron-and-the-textfile-collector.md)
put them under the scrape instead — a root cron job in TrueNAS's UI runs the
estate's collector from a copy on `erebor/apps`, which root writes, `frodo`
reads and the SMB share does not reach, and the exporter serves a
world-readable `.prom` with no serial numbers in it; the disclosure that adds
to the unauthenticated `9100` is the host's disk models and their health,
which is accepted for the same reason the port is. Its patch state is
deliberately not collected — an appliance with no `apt` to ask — and the ADR
records that ([#483](https://github.com/Gerrrt/HomeLab/issues/483)). Suricata
does not watch `igc0.40` either; it runs on Skids and Degens only. So the
tripwire is what is left, and it is worth being exact about what that buys:
`TerminalSegmentReachedInternalNetwork` fires on a `pass` from 10, 20 or 40
toward any other internal prefix, the switch LAN or the WireGuard peers, which
is a compromise *leaving* the segment. Since 2026-11-30 the segment's blocks
log as well, so a probe that the blocks stop leaves a line too, and
`MediaAttemptedLateralMovement` warns on a run of them. `igc0.40`'s tripwire
points at `CasaBonita_Tripwire` in both families, so a pass toward Degens,
Skids or the peers is logged, where `Internal_Segments` named none of them. Anything `smaug` does that stays on CasaBonita, or goes straight out
to the internet, is not merely unalerted — it is unrecorded.

**There is no alert for that and there cannot be one**, which is a decision and
not an omission. A rule reading "no logs from `smaug`" is an absence rule, and
an absence rule needs a declared expectation to measure the silence against —
`homelab_suricata_expected_interface` is that pattern, and `SuricataLogsStopped`
only became writable once somebody measured what a normal silence looks like:
22 days of stream, a worst gap of 75 minutes, nine hours chosen as seven times
it. Here the expected volume is zero and always was, so silence is the design
working and no threshold separates it from a compromise. The two
collection-completeness rules are no help for the same reason.
`JournalSourceStopped` and `LogEntriesDropped` are both keyed on an agent that
exists, and `check_loki_coverage.py` takes its denominator from the hosts Loki
is already hearing from — so a host that has never shipped a line is absent
from the question rather than failing it. The firewall and the tripwire are the
control. This paragraph is the record that there is nothing else.

Segmentation used to do more work here than it should have had to. Prometheus
and Loki published unauthenticated ingest ports for the agents to use, so
anything that could route to `10.0.99.20:9090` or `10.0.99.20:3100` could read
and write the metric and log stores, and delete logs, without a credential.
That is exactly the failure ADR-0002 predicted when it recorded that "a
compromised workstation reaches Winterfell". The firewall narrowed who
"anything" was: since 2026-09-02 Hicks reaches `10.0.99.20` on `3000` only,
and `10.0.30.20` on ImaginationLAN has one explicit pass for `Saruman`'s
agent. But a control that depends on one un-reviewed rule ordering is not
authentication.

**Since [#182](https://github.com/Gerrrt/HomeLab/issues/182) it is
authenticated** ([ADR-0067](adr/0067-authenticate-the-ingest-ports-with-a-token-per-client.md)).
Prometheus and Loki are on `127.0.0.1`. The host's address on both ports is an
ingest proxy with an allowlist:

- an agent token, one per host, may push and do nothing else;
- the reader token may query, and GET Alertmanager's alert list
  ([ADR-0202](adr/0202-let-the-reader-token-read-alertmanagers-alert-list.md)),
  and do nothing else;
- the admin API, the lifecycle endpoints and Loki's delete API are refused to
  every token.

**A token is also bound to its host**
([ADR-0149](adr/0149-bind-each-ingest-token-to-its-host-through-a-relay.md),
2026-11). The proxy forwards an agent's push to ports of that token's own on
an ingest relay, which sets `host` and `instance` to the token's host before
Prometheus or Loki store anything, and drops a series under a job that is not
the host's own. A credential vouches for the data it carries, not only for
the right to send it. `IngestRelayDroppingSeries` says when the relay refuses
a series.

Reaching the port now grants nothing. The firewall still narrows who can try,
and the two layers are independent: a bad rule ordering no longer hands over
the stores, and a stolen token still has to come from a segment that can
route. The blackbox probes in `targets/blackbox.yaml` ask the published
address for a query and a delete with no token, and `IngestAuthNotEnforced`
pages if either is ever answered by anything but the proxy's 401.

Since [#764](https://github.com/Gerrrt/HomeLab/issues/764) both ports serve TLS
under the estate CA
([ADR-0086](adr/0086-serve-the-ingest-ports-over-tls-under-the-estate-ca.md)),
and every client verifies the chain, so no token crosses VLAN 99, or Saruman's
pass from VLAN 30, in cleartext. What remains is deliberate, and
[*Known exposure*](#known-exposure) records it: loopback is unauthenticated, for a local user who already holds
the SOPS key.

**The lab's stores got the same treatment second, and needed it more**
([#834](https://github.com/Gerrrt/HomeLab/issues/834)). That exposure is closed:
the rollout put a token on every request, and the last plain-HTTP ports closed
on 2026-11-12. Until the rollout, from 2026-09 (#436), `alexander` published
its Prometheus and Loki to all of VLAN 30, unauthenticated. VLAN 30 is the
segment that exists to hold attackers. From there, anything could:

- `POST /-/quit` to the lab's Prometheus;
- forge series through remote-write;
- delete log ranges through Loki's live delete API, in the store that holds the
  segment's own evidence.

**Rolled out by hand, as none of these hosts converges:** the ordered steps
in `stacks/lab/README.md`, closed by the plain ports going on 2026-11-12.
The fix is the estate's proxy, moved one segment down: the stores on loopback,
and `stacks/lab/Caddyfile` on `10.0.30.40` with one token per lab agent and a
reader token. Those tokens are the lab's own, in
`secrets/lab.sops.yaml`. A lab host never holds an estate token, and
`deploy-agent.sh` refuses to decrypt the estate's file for a lab target.

Two weaknesses were fixed after it, and one residual is recorded rather than
fixed:

- **The tokens no longer cross the segment in plain HTTP.** VLAN 30 is built
  for ARP spoofing, so a token sent in the clear was a token any foothold
  could take. Since [#1430](https://github.com/Gerrrt/HomeLab/issues/1430) the
  proxy serves TLS under the estate CA on `9443` and `13100`, as the estate's
  does (ADR-0086), with `alexander`'s Grafana leaf, which names `10.0.30.40`.
  Every lab agent pushes there; the six of the day had moved, and the plain
  `9090` and `3100` were closed, on 2026-11-12 (`stacks/lab/README.md`,
  *The move to TLS*). A stolen token could only ever push, or read; it cannot
  quit or delete.
- **Each lab token is bound to its guest** since the estate's were
  ([ADR-0149](adr/0149-bind-each-ingest-token-to-its-host-through-a-relay.md)).
  The lab's proxy sends a push to that token's own ports on the lab's ingest
  relay, which sets `host` and `instance` to the token's guest and keeps only
  that guest's jobs, with the estate's mechanism mounted unchanged.
- **Nothing pages if the proxy is bypassed.** The lab has no blackbox exporter
  and no Alertmanager (ADR-0020), so its version of `IngestAuthNotEnforced` is
  a step in the rollout check, not a rule.
  [#858](https://github.com/Gerrrt/HomeLab/issues/858), closed 2026-10-07, made
  a crashed lab service page through the estate; it does not cover a bypass.

What has been taken off the firewall's shoulders is Alertmanager. It had no
off-host client, so it now binds to `127.0.0.1` and reaching VLAN 99 no longer
lets anyone silence an alert; see
[ADR-0012](adr/0012-publish-only-ports-with-an-off-host-consumer.md).

The IoT segment is the one that justifies the whole exercise. It holds cameras,
a doorbell, an alarm hub, smart speakers, a baby monitor and a $20 Tuya
white-noise machine. Every one of those is a network-connected computer running
firmware nobody outside its vendor has audited, several with no update
mechanism at all. Treating them as untrusted is not paranoia; it is the only
assumption consistent with what they are.

## Secrets

- Credentials are encrypted with [SOPS](https://github.com/getsops/sops) + age
  and committed in encrypted form. See [`secrets/README.md`](../secrets/README.md).
- The private key lives at `~/.config/sops/age/keys.txt` on `prometheus`, the
  host that deploys the estate's stacks, and is never in the repository. (ADR-0043
  calls `phoenix` "the deployment host" too. `phoenix` builds machines, holds no
  age key, and is covered below.) That host's disk is not encrypted — see
  [below](#everything-above-sits-on-an-unencrypted-disk).
- That key is the single point of failure for every encrypted secret here, so it
  is copied off the host. `make secrets-verify-backup KEY=<copy>` can check a
  copy decrypts — it refuses to run against the live key and blanks the
  environment first, because the obvious hand-typed equivalent passes even for
  an unrelated keypair. The check is optional and nothing alerts on it
  ([ADR-0120](adr/0120-drop-the-age-key-proof-deadline.md)). See
  [`runbooks/back-up-the-age-key.md`](runbooks/back-up-the-age-key.md).
- **The backups `prometheus` writes are encrypted to keys it does not hold**
  ([ADR-0206](adr/0206-encrypt-the-backups-to-keys-no-host-holds.md)). The
  volume sets, the media tier's and the wiki's, and the firewall and switch
  exports go to the operator's key on `desktop-02` and the second on the
  offline medium, the backup rule in `.sops.yaml`. Each is checked as
  plaintext in the stream before it is encrypted, and the nightly verify
  checks the recipients and the MANIFEST's sha256 without a key. A restore,
  `--prove` and the monthly drill bring the operator's key to `/dev/shm` for
  one run and shred it after. **Residuals:** sets written before the change
  stay readable by `prometheus`'s key until retention ages them out (seven
  weekly volume and NAS sets, fourteen wiki dumps, thirty nightly exports);
  `prometheus` still sees each backup's plaintext as it passes, so a host
  taken over can read what it backs up from then on; and `trinity`'s own sets
  stay on `trinity`'s key. The escrow of `tofu/`'s state passphrase joined the
  backup rule on 2026-12-11 under a new passphrase
  (`scripts/rotate-tofu-passphrase.sh`), because every old escrow in git
  history opens with `prometheus`'s key. The old passphrase still opens the
  copies of `phoenix`'s state in backups taken before then, until `golem`
  ages them out.
- `scripts/render-config.sh` decrypts at deploy time into gitignored files.
  Nothing writes a plaintext secret into a tracked path.
- `make secrets-edit` hardens `$EDITOR` before handing it the decrypted file, so
  the editor cannot persist the plaintext in an undo file, swap file or backup
  that sops does not shred. See [`secrets/README.md`](../secrets/README.md).
- CI runs `gitleaks` with rules specifically for SNMP communities, inline
  Grafana passwords, PEM private keys, age secret keys and unencrypted
  OpenTofu state. It separately asserts that every `secrets/*.sops.yaml` is
  genuinely encrypted, and that no state, plan or `.terraform/` is tracked.
- **`phoenix` is a secret-bearing host, and holds no age key.** Its secrets
  are all mode 600 and owned by its operator:
  - the Proxmox API token `phoenix@pve!builder` on `Saruman`, and its
    namesake on `gandalf`, the range hypervisor, which is in `phoenix.env` as
    `TF_VAR_gandalf_api_token` and in `gandalf.env` for the curl scripts
    ([ADR-0116](adr/0116-build-the-range-attack-vm-with-opentofu-and-prove-it-with-a-script.md));
  - the Windows build password, which is also a fresh clone's Administrator
    password until #448 rotates it;
  - `tofu/`'s state passphrase, all three in `~/.config/proxmox/phoenix.env`
    ([ADR-0074](adr/0074-build-the-lab-templates-with-packer-from-phoenix.md)
    §4);
  - the encrypted state itself, `tofu/state/lab.tfstate`
    ([ADR-0076](adr/0076-provision-lab-guests-with-opentofu-and-encrypt-its-state-from-the-first-apply.md));
  - the lab domain's three, also in `phoenix.env`: `LAB_ADMIN_PASSWORD`, which
    is Domain Admin, `LAB_DSRM_PASSWORD`
    ([ADR-0077](adr/0077-configure-the-lab-domain-with-ansible-from-phoenix.md)),
    and `LAB_POPULATION_SEED`, from which every population password is derived
    ([ADR-0078](adr/0078-populate-the-lab-domain-from-a-committed-file-and-a-seed.md)).
    The seed adds no reach: the first of the three already owns the domain.
    Four more, also in `phoenix.env`, add none either
    ([`build-the-lab-domain.md`](runbooks/build-the-lab-domain.md)):
    `LAB_TIER_ADMIN_PASSWORD` and `LAB_ENDPOINT_ADMIN_PASSWORD`, which a
    rebuild creates accounts with, `LAB_WEAK_PASSWORD`, the deliberately
    crackable one (ADR-0083), and `LAB_WAZUH_REGISTRATION_PASSWORD`, a copy
    of the SOC manager's enrolment password.

  The state is the one that would have been quiet. A Terraform state holds
  every value a provider touched in cleartext, the cloud-init password of every
  guest among them. OpenTofu encrypts it, `enforced = true` refuses a plaintext
  write, and `scripts/check-tofu-state-encryption.sh` proves both, in CI against
  a canary and on `phoenix` against the real file. The passphrase is escrowed in
  `secrets/tofu.sops.yaml` to the backup rule's two keys, the operator's on
  `desktop-02` and the offline medium's, so `phoenix` wrote that copy and
  cannot read it, and `prometheus` cannot either. What protects all four on the host is file
  permissions and the token's scope: `PhoenixBuilder` on named paths, never at
  `/`. That scope is the sentence to argue with, because whoever holds the
  token can create and destroy guests.

  [ADR-0143](adr/0143-back-up-phoenix-for-its-opentofu-state.md) adds
  `phoenix` to the nightly backup for the state, so a copy of all of them
  leaves the host every night, encrypted on `Saruman` with `golem.enc` before
  it reaches `smaug`. That key's holders, `Saruman`'s `root` and the lab's
  SOPS file, already reach everything `phoenix` holds. Applied 2026-11-29:
  `golem-nightly` selects VMID 170, which carries the `backup` tag, and the
  first backup completed that night.
- **Agent sessions on `phoenix` are accepted, and launch no MCP server**
  ([ADR-0144](adr/0144-allow-agent-sessions-on-phoenix-and-launch-no-mcp-servers-there.md)).
  A session runs as the operator, with all of the reach above. What it may
  not do is run a package fetched at launch: a root-owned Claude Code
  managed-settings file refuses every MCP server a plugin or a
  configuration names. `phoenix` has no GitHub credential, so a session's
  changes leave as a patch the operator pushes. Applied 2026-11-29; a session
  started after the file launched no MCP server.
- **The alert path's credentials are in SOPS on two hosts, and one of them
  crosses the CA boundary on purpose.** Since
  [#136](https://github.com/Gerrrt/HomeLab/issues/136) Alertmanager delivers to
  the tier's own ntfy. ntfy is deny-all, and the users, access list, token and
  topic names are all `NTFY_*` keys in `secrets/sensitive.sops.yaml`.
  Alertmanager's copy of the token is `ALERTMANAGER_NTFY_TOKEN` in the
  observability file. It is sent as a header and never as ntfy's `?auth=`
  parameter, because Caddy's access log records the URL and Alloy ships that
  log to Loki. To verify the leaf, the estate's Alertmanager trusts the
  **tier's** root, which
  [ADR-0037](adr/0037-give-the-sensitive-tier-its-own-root-and-issue-beneath-it-over-acme.md)
  otherwise keeps apart from the estate's. The trust is scoped: a `ca_file`
  on those three webhook configs and on one blackbox module, not the
  container's trust store. Nothing else on `prometheus` is asked to believe
  that root. The `urgent` and `security` channels also keep their ntfy.sh
  topics, where the name alone is the credential, as before.
- **One service on the sensitive tier keeps its credentials outside SOPS, by
  necessity and on the record.** Home Assistant obtains device credentials
  through its own pairing flows — the Hue application key, the Ring token —
  and writes them to its store inside the `home-assistant-config` volume; no
  environment variable or rendered file is a way to hand them in. So the rule
  above covers what that stack takes from outside, and the tier's most
  numerous credentials are protected instead by the disk-encryption decision
  [#404](https://github.com/Gerrrt/HomeLab/issues/404) makes and by the
  encrypted volume archive — which therefore carries live credentials, as
  `grafana-data` already does.
  [ADR-0035](adr/0035-scope-the-99-to-20-rule-to-the-hue-bridge.md) records
  the deviation and what would retire it.
- **The media tier keeps its admin credential outside SOPS too, and has no
  secrets file at all.** Jellyfin's `admin` is created by its own setup wizard
  and kept as a hash in `jellyfin.db` under its `/config` bind mount, and
  Audiobookshelf's `root` is created on its first-run screen and kept as a
  hash in `absdatabase.sqlite`
  ([ADR-0050](adr/0050-add-audiobookshelf-to-the-media-tier-behind-a-fifth-hicks-pass.md));
  no environment variable or rendered file is a way to hand either in, so
  `stacks/media` has no `secrets/media.*` and no `.sops.yaml` rule — on
  purpose, decided on [#528](https://github.com/Gerrrt/HomeLab/issues/528),
  and not because the stack was deployed by hand. The plaintext is in the
  operator's password manager, where pfSense's and iLO's already are. What
  protects it is a hash at rest, VLAN 40's terminal property, the `50 → 40`
  passes being the only way in, and
  [ADR-0008](adr/0008-place-services-by-data-trust.md)'s blast radius — a
  media server whose data is replaceable. Navidrome
  ([#141](https://github.com/Gerrrt/HomeLab/issues/141)) is the same class:
  its admin is made by `navidrome user create --admin` in the container,
  prompted for on the TrueNAS shell, and kept as a hash in `navidrome.db` on
  the bind mount `backup-nas.sh` pulls. What would retire
  it: a service on that tier taking a credential from outside. Then the tier
  gets `secrets/media.sops.yaml` and a rule of its own under
  [ADR-0020](adr/0020-run-the-lab-stack-in-a-guest-with-its-own-prometheus.md),
  and because `smaug` runs no `sops` the key would be the operator's rather
  than the host's — a decision for that day and not before. Recovering the
  admin without the password is in
  [`stacks/media/README.md`](../stacks/media/README.md).
- **The sensor stack has had a secrets file since
  [#834](https://github.com/Gerrrt/HomeLab/issues/834), and it holds one key.**
  Until then it had none, because it had no secrets: Zeek takes no credential,
  and `fenrir`'s Alloy pushed to the lab's unauthenticated Loki and
  Prometheus. It was brought up with `docker compose` rather than `make up`
  ([#437](https://github.com/Gerrrt/HomeLab/issues/437),
  [ADR-0068](adr/0068-mirror-the-lab-bridge-to-zeek-with-tc-not-open-vswitch.md)).
  - **What retired that** is the trigger this entry named: a service there
    taking a credential from outside. The lab's stores now sit behind an
    ingest proxy, and `fenrir` needs a token to push.
  - **So it took the shape this entry prescribed.** `secrets/sensor.sops.yaml`
    has a rule of its own above the catch-all, and `make secrets-init
    STACK=sensor` on `fenrir` writes its key there. The stack is now brought up
    with `make up STACK=sensor`.
- **The scratch stack's secrets exist only on its guest, and are never
  committed.** `diabolos` is built for one investigation and destroyed at the
  end of it ([#438](https://github.com/Gerrrt/HomeLab/issues/438),
  [ADR-0071](adr/0071-run-disposable-investigations-on-a-guest-that-is-destroyed.md)).
  It has its own `.sops.yaml` rule above the catch-all, so it can never open
  the estate's credentials or `odin`'s. The rule's
  `REPLACE_WITH_SCRATCH_AGE_PUBLIC_KEY` placeholder is permanent in git. Each
  incarnation runs `make secrets-init STACK=scratch` on itself, which writes
  its key into its own checkout and encrypts `secrets/scratch.sops.yaml`
  there, and `.gitignore` keeps that file out of git. The key has no backup,
  unlike every other key in ADR-0024, on purpose: the key, the secrets and the
  data they protect are destroyed together by `qm destroy 161 --purge`.
- **`gjallarhorn`'s two secrets are its own, with one recipient and no backup.**
  The operator config and the WireGuard key of the durable Sliver server go in
  `secrets/gjallarhorn.sops.yaml`, under a `.sops.yaml` rule of its own above
  the catch-all. Until 2026-12-22 it had no rule, so the file would have been
  encrypted to the estate's keys. None had been committed. The rule holds a
  placeholder until `make secrets-init STACK=gjallarhorn` is run on the guest,
  and sops refuses to encrypt to a placeholder. It gets no second recipient for
  `eden`'s reason, below: a rebuilt server refuses the old operator config, and
  the tunnel's key is made again
  ([`build-gjallarhorn.md`](runbooks/build-gjallarhorn.md) §9).
- **The BloodHound stack's key is one recipient on one guest, and has no
  backup** ([#451](https://github.com/Gerrrt/HomeLab/issues/451),
  [ADR-0081](adr/0081-run-bloodhound-ce-on-a-saruman-guest.md)).
  - **How it is held.** `eden`'s rule sits above the catch-all, with
    `eden`'s own key since 2026-10-07. So the host holding a map of the lab
    domain's weaknesses opens its own four secrets and nothing else.
  - **Why it gets no second recipient, unlike ADR-0024's other keys.** What
    the key guards is all re-issuable:
    - the database's password, which guards data that is itself one
      collection run from rebuilt;
    - a first admin, which matters only on the first start;
    - a session signing key;
    - an ingest token, whose other copy is on `alexander`.
  - **What losing it costs.** New values, a fresh data disk and a collection
    run. `check_sops_rules.py`'s list of stacks whose key guards data
    therefore leaves it out.
  - **The graph itself never leaves the guest.** Not to a backup, and not to
    VLAN 99. Its Alloy ships the guest's telemetry to `alexander`, not the
    graph.

## Known exposure

This is the one record of what has been exposed and what is accepted;
[`SECURITY.md`](../SECURITY.md) holds the reporting policy and links here.
Exposures are documented rather than quietly fixed, because a known and
written-down exposure is a very different thing from an overlooked one.

This repository previously committed real credentials. Removing them from `HEAD`
does not remove them from history, and anything ever pushed to a public
repository must be treated as compromised.

| What | Status |
| --- | --- |
| A used server arrived with Intel AMT enabled on the factory-default credential | Found 2026-09-16 on `smaug`, the ThinkServer TS150 of [#413](https://github.com/Gerrrt/HomeLab/issues/413), during the pre-build firmware pass: the MEBx accepted Intel's default `admin`, so no password had ever been set, and `Manageability Feature Selection` read `Enabled`. The ME network name and domain were blank, which is evidence it had never been provisioned rather than proof. **Closed the same day and before the host carried anything**: a new ME password, `Unconfigure Network Access` → `Full Unprovision` while the feature was still enabled, then the feature disabled, verified by the `<CTRL-P>` prompt no longer being offered at boot. Disabled rather than hardened, unlike `shiva` under [ADR-0033](adr/0033-keep-the-ilo-on-the-lab-segment.md): that BMC serves a headless hypervisor in a rack, where a remote console earns its keep; this is a tower with a monitor beside it, and an out-of-band plane on the segment with the televisions buys it nothing. The general lesson is the one [`hardware.md`](hardware.md) already records for the CRS326 — a second-hand device arrives carrying whatever its last owner left on it, and the management plane is the part nobody thinks to look at. |
| SNMP community committed in plaintext in `snmp.yaml` (from commit `ee3d443`, since rewritten), shared across firewall, switch, UPS and BMC | Removed from `HEAD` and replaced with four distinct per-device SOPS-encrypted values. Rotated on all four devices; each answers to its own new community. The firewall, the UPS and the BMC additionally refuse the old one — and **neither the BMC nor the UPS card answers a community at all any more**, both being polled over SNMPv3 authPriv with SNMPv1 switched off and the former community proved refused, the BMC on 2026-09-20 and the card on 2026-09-21 ([#85](https://github.com/Gerrrt/HomeLab/issues/85)). Two of the four values this row is about are therefore retired rather than rotated. **The switch's copy closed on 2026-11-05 by the hardware leaving, not by a measurement:** the MokerLink served GETBULK to any short community without checking, so whether it still held this original string was never measured, and the CRS326 that replaced it has no enabled v2c community. The 2026-11-07 refusal test below is of the later per-device value, not this one — see below. The original shared string has been purged from git history, though it must still be treated as public — it was reachable in a public repository and cannot be un-seen. |
| The pfSense and MokerLink SNMP communities, in local Claude Code session transcripts | Found 2026-09-21, at the moment it happened: a command inspecting one auth block printed the whole of `snmp-exporter/.rendered/snmp.yaml`, whose redaction covered the `password` fields and not the `community` ones, putting both live v2c values into this repository's session transcript and a cached tool-result file. A value-level sweep of `~/.claude/projects` found them in a third file as well — a session from an unrelated project, which predates 2026-09-21 and makes the exposure older than the command that revealed it. All three were redacted in place and set to mode 600, and a re-sweep finds nothing. Never committed, never synced, never off the host. **Deliberately not rotated.** The MokerLink's value retires with the hardware within days, on the reasoning the row below already sets out; the firewall's stays, its blast radius being what [*Why SNMPv2c is still a weak point*](#why-snmpv2c-is-still-a-weak-point) describes for a poll that never leaves Winterfell. The two SNMPv3 devices were unaffected — their four passphrases were checked individually against every file under `~/.claude/projects` and appear in none. |
| Grafana `admin`/`admin` with anonymous Admin access enabled, in the compose file | Fixed — anonymous auth off, password from SOPS |
| Passphrase-encrypted TLS private keys under `certificates/`, added in `efb2632` and deleted in `647d90a` | Removed from `HEAD` and purged from history. A new CA and leaf have been generated with [`scripts/gen-certs.sh`](../scripts/gen-certs.sh); the old keys are superseded and should be treated as compromised wherever they were ever trusted, and anything that trusted the old CA must be re-pointed at the new one ([runbook](runbooks/generate-certificates.md)). |
| Decrypted secrets in editor undo files, written by `make secrets-edit` | Found 2026-08-20: three files under `~/.local/state/nvim/undodir/` holding the live pfSense, APC and iLO SNMP communities in plaintext, mode 664, on an unencrypted disk. Shredded. `make secrets-edit` now hardens `$EDITOR` before handing it plaintext, so it cannot recur. Never committed and never left the host, so those three communities were not rotated on that basis. |
| Alertmanager webhook URL and the MokerLink SNMP community, in a local Claude Code session transcript | Found 2026-08-20 by a value-level sweep of the host. Redacted in place; mode 600, never committed or synced. The webhook topic was rotated — on the public ntfy instance the topic name *is* the credential, there is nothing to revoke — and delivery re-verified end to end. The switch community deliberately was not: rotating it means the `neo` residual below all over again. **That reasoning is spent, and this value now retires with the hardware.** The overwrite it was afraid of was done on 2026-09-12 and persisted, and the MokerLink is being replaced by a switch commissioned with SNMP v2c off entirely — so what retires this community is not a fresh community but the absence of one. The thing that must not be carried across is any value the MokerLink held, passphrases included. **Retired 2026-11-05**, when the CRS326 replaced it with no enabled v2c community and v3 passphrases generated fresh ([#444](https://github.com/Gerrrt/HomeLab/issues/444)); [the switch section](#the-switch-was-the-honest-gap-and-it-closed) has the proof. |
| Pre-purge objects still served by GitHub after the history rewrite | The 2026-08-19 rewrite (`021d2b6`) removed both secrets above from every *reachable* commit, but GitHub still serves the orphaned objects by SHA. **Pending, checked 2026-12-22:** `647d90a`, `21afcad`, `efb2632` and `ee3d443` all still resolve through the API, as they did on 2026-08-26, when the tree at `21afcad` still listed `certificates/Gandalf.Gondor.Lab/ca-key.pem` and `cert-key.pem`. Garbage collection was requested from GitHub Support on 2026-08-26 (ticket 4699862). They replied that 27 old pull requests (1-8, 13-21 and 23-32) still reference the old commits, which blocks it, and asked whether to delete those pull requests or only their internal references. That ticket was archived with the question unanswered. Ticket 5193747 follows it up, asking for the references alone to go, which keeps the comments and loses the diffs. It is tracked on [#2389](https://github.com/Gerrrt/HomeLab/issues/2389); it is the last step outstanding of the [purge runbook](runbooks/records/purge-git-history.md)'s *Afterwards*. The repository has one fork, created 2026-10-26, after the rewrite. Its only ref points at one of this repository's own post-rewrite commits, so no ref of the fork holds the old objects, though they resolve through its URL too. Both credentials were rotated *before* the rewrite, so this changes nothing about their status: the old keys and the old community remain superseded and must still be treated as public. Re-check with `gh api repos/Gerrrt/HomeLab/commits/647d90a --jq .sha` — a `404` means GitHub has collected them. |
| Alertmanager published on `0.0.0.0`, letting anyone who could reach it silence an alert | Fixed 2026-08-30 — 9093 now binds to `127.0.0.1` ([#70](https://github.com/Gerrrt/HomeLab/issues/70), [ADR-0012](adr/0012-publish-only-ports-with-an-off-host-consumer.md)). This was the sharpest of the three because a silence switches off monitoring and the record of it lives in the system being switched off. Nothing off-host ever used the port: silences are reached through Grafana, which proxies Alertmanager over the compose network behind a login, so closing it cost no capability. |
| Prometheus and Loki published on `0.0.0.0` with no authentication | Fixed — [#182](https://github.com/Gerrrt/HomeLab/issues/182), [ADR-0067](adr/0067-authenticate-the-ingest-ports-with-a-token-per-client.md). Until then anything that could route to `10.0.99.20:9090` or `:3100` could read every metric and log line, inject metrics through the remote-write receiver, and delete log ranges through Loki's delete API, with firewall default-deny as the whole control. Prometheus and Loki now publish on `127.0.0.1` only. The host's address on both ports is an ingest proxy that serves a push to one token per agent (`oracle`, `trinity` and `Saruman`, and `gandalf` for metrics only), a query to one reader token (Glance, Home Assistant, the deploy script's arrival check), and the admin and delete APIs to nobody. `IngestAuthNotEnforced` pages if the published address ever answers a token-less request with anything but the proxy's 401. The tokens no longer cross the wire in cleartext: both ports serve TLS under the estate CA, and every client verifies it ([#764](https://github.com/Gerrrt/HomeLab/issues/764), [ADR-0086](adr/0086-serve-the-ingest-ports-over-tls-under-the-estate-ca.md)). **One thing remains, deliberately:** loopback is unauthenticated, because a local user on the monitoring host already holds the SOPS key. The firewall still narrows who can try: Winterfell (99) itself and `Saruman`'s one pass from `10.0.30.20`. |
| The lab's Prometheus and Loki published to VLAN 30 with no authentication | **Closed 2026-11-12**, when the last plain ports went — [#834](https://github.com/Gerrrt/HomeLab/issues/834), rolled out by `stacks/lab/README.md`'s ordered steps. `alexander` published both to the segment that exists to hold attackers (#436, 2026-09). Anything on it could `POST /-/quit`, forge series and delete log ranges in the lab's evidence store. They are now on `127.0.0.1`, behind `stacks/lab/Caddyfile`: one token per lab agent and a reader token, all the lab's own and never the estate's. The tokens no longer cross VLAN 30 in plain HTTP: the proxy serves TLS under the estate CA on `9443` and `13100`, and the plain `9090` and `3100` were closed on 2026-11-12 ([#1430](https://github.com/Gerrrt/HomeLab/issues/1430)). **One residual:** nothing pages if the proxy is bypassed, because the lab has no blackbox exporter and no Alertmanager (ADR-0020). The check is the three `curl`s in [`stacks/lab/README.md`](../stacks/lab/README.md), re-run after any change to the Caddyfile. [#858](https://github.com/Gerrrt/HomeLab/issues/858), closed 2026-10-07, made a crashed lab service page through the estate; it does not cover this. |
| The monitoring host's disk and swap are unencrypted | **Accepted residual, not a fix in progress** — see [below](#everything-above-sits-on-an-unencrypted-disk). |
| Loki's log volume has no size ceiling | **Accepted residual, not a fix in progress** — see [below](#loki-has-no-size-ceiling-and-rate-limits-would-not-give-it-one). Prometheus has a byte ceiling since [#184](https://github.com/Gerrrt/HomeLab/issues/184); Loki has no size-based retention to set, only time. `HostDiskWillFillIn24h` is the control. |
| The hypervisor's BMC shares a broadcast domain with the attack VM | **Accepted residual, not a fix in progress.** `shiva`, the iLO 4 at `10.0.30.10` on firmware 2.82, sits on ImaginationLAN, the segment [ADR-0014](adr/0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md) gives to `gandalf`'s Kali VM, and a BMC does not get patched the way a guest does. [ADR-0033](adr/0033-keep-the-ilo-on-the-lab-segment.md) keeps it there on purpose: the iLO is part of the estate under attack, and a BMC compromise in the lab costs the lab. Moving it to Winterfell would put an end-of-line BMC beside the firewall's admin UI and open three more ports on the Hicks list to reach its console. Controls: the BMC's own hardening (IPMI-over-LAN and unused services off, a credential shared with nothing in the house), and the lab tripwire — anything the BMC initiates toward another segment is a logged pass and a `LabSegmentReachedInternalNetwork` alert. Both done 2026-09-09: IPMI-over-LAN, SSH and iLO Federation off on the BMC, its account's credential shared with nothing in the house, its security log read for a baseline; and the `10.0.30.10 → 10.0.99.20/udp` "return path" rule deleted from `morpheus` — it had been evaluated 7.4 million times and matched zero packets, because pf state carries the scrape's replies, and it was the BMC's only path to the monitoring host's syslog listener. The scrape failed once at the reload and has been clean since; the lab interface now passes nothing across a segment except `Saruman`'s two agent ports. Re-read 2026-09-22, when [ADR-0042](adr/0042-terminate-the-remote-path-on-the-lab-and-route-it.md)'s tunnel changed who can be on this segment: the residual was written against an attacker the operator starts on purpose, and it now also covers a remote peer — the operator's own devices, keyed and pinned to a `/32`, behind the same tripwire. It stands on the same reasoning; a peer that is not the operator's is ADR-0022's third trigger, not a widening of this row. Re-read 2026-11-13 over Redfish: the 2026-09-09 settings held, and the control had been weaker than this row described, because the tripwire watches the other segments and not the internet. A second local account with every privilege was deleted; the unauthenticated XML reply, SSDP and Federation's multicast discovery were turned off; the clock now comes from SNTP and every failed login is logged; and a block on `morpheus`, in place and tested by traffic since 2026-11-29, takes away the outbound internet the BMC had through its DHCP gateway. Detail in [`docs/hardware.md`](hardware.md#management). |
| `smaug` ships no logs, and no absence rule can say so | **Accepted residual, not a fix in progress.** [ADR-0016](adr/0016-open-casabonita-inward-and-keep-it-terminal-outward.md) reverses the monitoring direction for CasaBonita (40) so that nothing on that segment initiates upward: `prometheus` scrapes `10.0.40.30` over `99 → 40:9100`, and `smaug` runs no Alloy agent. Loki has no pull — ingest is a push or it is nothing — so the NAS ships no logs. Its SMART attributes went the same way until [ADR-0047](adr/0047-collect-smaug-smart-through-a-root-cron-and-the-textfile-collector.md) put them under the scrape — a root cron job on the host writes a textfile the exporter serves, nothing initiating from 40 — and its patch state is deliberately not collected, an appliance having no `apt` to ask ([#483](https://github.com/Gerrrt/HomeLab/issues/483)). It is the one host in the estate whose compromise is invisible: Prometheus shows it alive and busy, and nothing shows what it did — on the segment whose stated assumption is that everything on it is already compromised. That is already true with nothing deployed on it: the blind spot is a property of the direction rather than of what runs there, and Jellyfin's network-facing indexer will land on a host that was invisible before it arrived. **Collecting the logs costs more than the gap.** A `40 → 99:3100` rule would be the first upward path in the estate, and it would put an agent token, which is write access to the log store, on the one segment whose stated assumption is that everything on it is already compromised. The ingest ports are authenticated since #182; that makes the token the thing a compromise of `smaug` would take, and it does not make handing one over cheaper. What still watches the segment is the `igc0.40` tripwire and nothing else — Suricata runs on Skids and Degens, not on 40. **No new alert is warranted, and that is the second half of this row.** `TerminalSegmentReachedInternalNetwork` fires on a `pass` from a terminal VLAN toward `30`, `50`, `99` or the switch LAN, which catches a compromise *leaving*; anything that stays on CasaBonita or egresses to the internet leaves no record at all, and a rule cannot be written against a record that does not exist. Decided under [#255](https://github.com/Gerrrt/HomeLab/issues/255); the detail is in [*Segmentation*](#segmentation). |

A row that is still pending links the issue that tracks it. The procedures are in
[`rotate-snmp-community.md`](runbooks/rotate-snmp-community.md) and
[`purge-git-history.md`](runbooks/records/purge-git-history.md).

### The history scan has no exceptions

CI scans both the working tree and the full history, with no ignore file. Both
must be clean unconditionally.

There was a `.gitleaksignore` listing nine historical findings, each annotated
with what it was and why it was still there. It was an acknowledgement, not a
fix, and it existed because a CI job that is permanently red for a known reason
gets ignored — and then a genuinely new leak goes unnoticed alongside it. The
purge removed what it acknowledged, so the file was deleted. A history scan
that passes with no exceptions is the evidence the purge worked — and since
2026-10-14 the history scan reads a configuration with no path allowlist for
anything gitignored. The working-tree scans read `.gitleaks-worktree.toml`,
which extends it with `.rendered/`, `certificates/` and the rest; those were
allowlisted in the one shared file before, and a path allowlist applies to
every commit a history scan walks, so the purged key under `certificates/`
was exactly the path that scan could not see.

One path allowlist stays in the history configuration: the files directly
under `secrets/` that end in `.sops.yaml` or `.example.yaml`. SOPS ciphertext
trips the entropy rules, so the scan cannot read those files. A past revision
of one that held a value in the clear is checked instead by
`scripts/check-sops-encrypted.sh --history`, which reads every `*.sops.yaml`
blob ever committed, at any path, and runs beside the history scan in CI
([#1417](https://github.com/Gerrrt/HomeLab/issues/1417)).

### The switch was the honest gap, and it closed

It closed on 2026-11-05 with the hardware that caused it
([#444](https://github.com/Gerrrt/HomeLab/issues/444),
[ADR-0041](adr/0041-run-the-crs326-on-routeros-and-keep-neo-and-its-switch-lan.md)).
`neo` (10.7.7.2) was a MokerLink 26-port managed switch until that day. Its
firmware did not persist a deletion from the SNMP community table, dropped its
agent on every attempt, and — measured 2026-09-12 — did not check the community
on GETBULK at all when the string was sixteen characters or fewer: any such
string was served a full walk of every table, from any host that could reach
UDP/161. Every earlier sighting of `public`, `private` or the old community
"still accepted", the readings of 2026-09-06 and 2026-09-09 among them, was that
GETBULK answer, and those measurements are withdrawn. Over GET, after the stale rows were
overwritten on 2026-09-12, `public`, `private` and a junk string were refused,
and the previous community's row stayed unmeasured: that string was not to
hand. It was accepted as a residual bounded by the pfSense rule
that lets only `10.0.99.20` reach UDP/161 on the switch, with the replacement as
the fix.

The replacement is a MikroTik CRS326-24G-2S+RM on RouterOS 7.24.7, under the
same name and address. It has no enabled v2c community (RouterOS's default
`public` row cannot be removed, so it is there and disabled): SNMP is v3 authPriv for
one user, `prometheus` (SHA/AES), and the agent answers only `10.0.99.20`. The
passphrases were generated fresh at the bench on 2026-10-05; nothing the
MokerLink held was carried across, so the community that leaked on 2026-08-20
(above, in the table) did not survive the swap. **The proof, 2026-11-07:**
`scripts/snmp-verify.sh` passes `neo` over v3, and the device refuses a short
and a long junk community over both GET and GETBULK and refuses `public` and
`private`. The retired community is refused too: from `10.0.99.20`, the
pre-cutover `snmp-verify.sh` on `main`, which reads the old community from
the sops file rather than from a prompt, got no answer from `neo`, while the
same switch returned a 121-row SNMPv3 walk of its forwarding table that
minute. A GETBULK answer to a junk community is now `FAIL` in
that script rather than `WARN`, because no device on the estate needs the
exception any more. The MokerLink is back in the rack at U14 as a plain
switch for the two laptops on Winterfell. Nothing polls it, and `10.7.7.2`
now routes to `neo`. It was factory-reset before it went back in, which
cleared the old community from it, and its SNMP agent is off (reported by the
owner on 2026-11-07).

### Everything above sits on an unencrypted disk

Most entries in that table happened once and have a date. This one is a
standing property of the host, which is why its row points here.

Measured on `prometheus` (10.0.99.20):

- `/dev/mapper` holds `control` and `ubuntu--vg-ubuntu--lv` and nothing else —
  no LUKS anywhere. The root filesystem is plain ext4 on LVM.
- `/boot` and the EFI partition are likewise plain.
- `/swap.img` is 4 GiB, unencrypted, on that same root filesystem, and in use.
  Anything the stack has held in memory can have been paged into it.

Since [#114](https://github.com/Gerrrt/HomeLab/issues/114) the stack's
default services no longer contribute to that last line. Every service in
`stacks/observability/compose.yaml`'s default profile sets `memswap_limit`
equal to its `mem_limit`, which is `memory.swap.max = 0` — they cannot page
out at all. The services behind a profile set neither, so they can:
`renderer`, `probe` (which, once started, runs continuously and holds the login
probe's credentials), `archiver`, and the scan and lint tools.
Left unset, `memswap_limit` defaults to twice `mem_limit`, so setting a memory
limit without one would have *increased* what reaches this file: a constrained
container spills to swap rather than being killed, and Grafana's admin password,
Alertmanager's receiver URLs and the SNMP community string are all resident in
those processes. The measured cost of switching it off is small — peak
`container_memory_swap` over the fourteen days that sized the limits was 70 MiB
for Prometheus, 17 for Alloy, 12 for Loki and under 5 for the rest.

This narrows the exposure; it does not close it. Swap is only one of the ways
memory reaches the disk, the host's own processes still swap freely, and
anything already paged out before this change was deployed is still in
`/swap.img`. The files below remain the substance of this section.

So the age private key at `~/.config/sops/age/keys.txt`, the rendered artefacts
under `snmp-exporter/.rendered/` and `alertmanager/.rendered/`, and
`stacks/observability/.env` — the last three hold plaintext by design, because
something has to hand the containers a usable credential — are protected by
nothing but file permissions. They are all mode 600 and owned by `robo`, which
is the right setting and is also the entire control. Permissions are enforced by
the running kernel; they mean nothing to a disk read on another machine.

Which makes anything that can ignore file permissions worth naming. Until
2026-08-31 the Alloy container was one: uid 0, every capability, and `/` mounted
read-only, so it could read the age key outright. It now holds no capabilities
and cannot ([#188](https://github.com/Gerrrt/HomeLab/issues/188)). The Docker
socket it mounted was the remaining path, since that API can start a container
with `/` mounted read-write. It is no longer mounted into Alloy: an allowlisting
proxy holds it and refuses `POST`
([#193](https://github.com/Gerrrt/HomeLab/issues/193)). That moves the boundary
rather than removing it, and the proxy is now the container to look at.

This is accepted, not scheduled. The threat model above already excludes an
attacker with physical access to the rack, and this is that exclusion restated
where it actually bites. Full-disk encryption on a headless host has its own
failure mode — either a passphrase nobody is present to type after a power cut,
or a key stored on the same machine, which is most of the way back to where this
started.

It is recorded because it changes the severity of things that would otherwise
look minor. The undo-file leak above is the worked example: three community
strings at mode 664 in `~/.local/state/nvim/undodir/` were a real finding
*because* the disk beneath them is readable. On an encrypted disk that is a much
smaller problem. Neither fact is interesting alone.

### Loki has no size ceiling, and rate limits would not give it one

`--storage.tsdb.retention.size=12GB` bounds Prometheus. Loki has
`retention_period: 720h` and no size equivalent, because Loki has no
size-based retention to configure — so it is the only store on this disk
bounded by time alone
([#189](https://github.com/Gerrrt/HomeLab/issues/189)).

**Rate limits are the obvious response and they do not solve it.** The lab
produces roughly 0.012 MB/s of logs, so even a deliberately tight 0.5 MB/s
`ingestion_rate_mb` is 40x headroom — and 0.5 MB/s still fills 59 GiB inside a
day and a half. Any limit loose enough not to drop real logs is loose enough to
fill the disk. There is no clean number, which is why one has not been picked.

What actually bounds this is **who can write**, not how fast, and since
[#182](https://github.com/Gerrrt/HomeLab/issues/182) that is authentication:
the push endpoint behind `10.0.99.20:3100` takes an agent token, and there are
three, one each for `oracle`, `trinity` and `Saruman`; `gandalf`'s token pushes
metrics only and is refused here. The volume is bounded
by trust in those three hosts rather than in every host that can route to the
port. A compromise of one of them could still fill the disk, and revoking its
line in the ingest proxy's Caddyfile is what stops it.

The measured position, so a later reader can tell drift from noise:
`loki-data` was 461 MB on 2026-08-31 and 549 MB on 2026-09-04 — about 22 MB a
day against 53 GiB free, which is years rather than months. Nothing here is
urgent; it is unbounded, which is a different property from close.

`HostDiskWillFillIn24h` is the whole control if that ever changes, so it is no
longer an untested rule: `stacks/observability/prometheus/tests/host.test.yaml` asserts it fires on a
disk that is filling, and stays quiet both on one that is full but stable and on
one that is filling with room to spare. That file was added with this residual
and for it — a residual is only as good as the control it leans on, and that
control had no test at all.

### The UPS reported a battery it did not have

Until 2026-08-28 `mjolnir` had no battery installed. Its Network Management Card
nonetheless reported 100% state of charge, 48.0 VDC, a battery temperature, an
hour of runtime, a 2030 replacement date, and `upsAlarmsPresent = 0`. Every one
of those values was derived rather than measured.

The single honest signal it emits is the self-test result. The management card
rendered it as **Refused — internal fault**; over SNMP it is
`upsTestResultsSummary = 4` (aborted), from the standard UPS-MIB the `apc_ups`
module already walks. No extra OIDs were needed to see it.

Any alert rule keyed on charge, runtime or alarm count therefore could not fire,
no matter how bad things got. `UpsSelfTestFailed` and `UpsBatteryUnproven` in
`ups.rules.yaml` key on the self-test instead, and are the only two rules in
that file that can detect this condition.

This is worth stating carefully: the monitoring did not fail, and neither did
the rules. The device lied, and the rules trusted it.

**A pack was fitted on 2026-08-28, and that closed this.** A card that cannot
see a pack which *is* present — badly seated, or faulty out of the box — emits
the same five fabricated values as one sitting over an empty bay, so a
healthy-looking dashboard distinguished nothing. Only a passing self-test and
readings that have left the pre-fit baseline do, and both now hold:
`upsTestResultsSummary` went `4` (aborted) to `1` (donePass), `upsBatteryVoltage`
left `480` for a float reading that varies, and the runtime estimate no longer
sits on exactly `63`. The silence on `UpsSelfTestFailed` was deleted the same day
rather than left to expire in September, so that rule is live again.

Two things outlast the fix. Stored metrics older than 2026-08-28 *are* the
fabricated values rather than measurements, so a dashboard or query whose range
crosses that date is reading fiction on one side of it. And the card's test
schedule is on but unwatched. Read off the NMC on 2026-09-03,
`upsAdvTestDiagnosticSchedule` is `8` (biweeklySinceLastTest), which is what
keeps `1` from being a frozen last-known result — and as of
[#249](https://github.com/Gerrrt/HomeLab/issues/249) that is confirmed rather
than assumed. The `apc_ups` module now walks `1.3.6.1.4.1.318.1.1.1.7.2`
alongside the standard UPS-MIB, and two rules watch it: `UpsSelfTestScheduleOff`
fires the moment the schedule reads unknown, at-turn-on or never, and
`UpsSelfTestStale` fires when the last-test date has not moved in 21 days.

That closes a gap worth naming for its shape rather than its size. The missing
battery pack was visible in a MIB already walked — `upsTestResultsSummary = 4`
needed no new OIDs — and the missing *schedule* would not have been.
`upsTestResultsSummary` would have held `1` forever and every rule would have
stayed correctly quiet; `UpsBatteryUnproven` could not have caught it either,
because it matches `6` (noTestsInitiated) and this card reads `1`. A
healthy-looking metric with nothing underneath it is the failure this estate
keeps finding, one level up each time.

### Why SNMPv2c is still a weak point

The firewall is still polled with SNMPv2c, which transmits the community string in
cleartext, and whoever can see the poll's last hop can read it off a single
packet. Two mitigations are in place, and the third is decided per device
rather than for the fleet:

- **Done:** no two devices share a credential, so one captured packet no
  longer grants read access to the whole fleet. Only the firewall still has
  a community; the other three are v3-only, and the switch's residual of
  accepting its previous community closed with the MokerLink on 2026-11-05
  ([above](#the-switch-was-the-honest-gap-and-it-closed)).
- **Done:** SNMP is reachable only on the management VLAN, the
  switch-management LAN and — for the iLO — the lab segment, and only from
  the monitoring host.
- **SNMPv3 authPriv, per poll**
  ([ADR-0036](adr/0036-poll-the-ilo-and-the-ups-card-over-snmpv3-and-keep-the-firewall-on-bsnmpd.md)).
  The iLO's poll is the one that matters: it is delivered into ImaginationLAN,
  where [ADR-0014](adr/0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md)
  puts the attack VM on purpose, so a guest there that ARP-spoofs `10.0.30.10`
  reads the community every minute. **`shiva` has been polled over v3 with
  SHA and AES since 2026-09-20, and its *SNMPv1 Request* switch is off** —
  the iLO refuses its own former community over v2c, proved with
  `snmp-verify.sh --old` the same day, so that poll is no longer readable
  from the lab segment. **The UPS card followed on the same procedure** —
  its profile created the same day, its poll over authPriv from 2026-09-21,
  its SNMPv1 access switched off the same day and its former community
  proved refused. **Both devices ADR-0036 names are done**, and neither
  answers a community at all now. **The switch followed on 2026-11-05**,
  when the CRS326 replaced the MokerLink with v3 authPriv as its only SNMP
  ([#444](https://github.com/Gerrrt/HomeLab/issues/444), ADR-0041). So
  three of the four polls are encrypted, and the one that is not rides on
  Winterfell. The firewall **cannot** move without losing what it is polled
  for: bsnmpd is the only daemon that
  serves the pf MIB, and pfSense writes no v3 user for it — checked on the box
  on 2026-09-09. Which devices
  have actually moved is recorded on
  [#85](https://github.com/Gerrrt/HomeLab/issues/85) and in the
  [runbook](runbooks/rotate-snmp-community.md#4-move-a-device-to-snmpv3).

The remaining community is read-only, but "read-only" on a firewall means the
complete state table and interface topology. It is a credential. It rides on
Winterfell only, where anything that can sniff is already on the segment that
holds the firewall's admin UI and the monitoring host. The MokerLink that was
the switch until 2026-11-05 did not check a short community on GETBULK at all;
[The switch section](#the-switch-was-the-honest-gap-and-it-closed) has the
measurement and the proof that its replacement does.

### The switch's management UI is HTTPS only

`neo` serves its management UI at `https://10.7.7.2/` and nowhere else:
RouterOS's `www-ssl` with a leaf from the estate's CA, and plain `www`
disabled ([ADR-0041](adr/0041-run-the-crs326-on-routeros-and-keep-neo-and-its-switch-lan.md)
decision 3, in service since 2026-11-05,
[#444](https://github.com/Gerrrt/HomeLab/issues/444)). The only firewall
pass to it is *Allow HTTPS to LAN Switch* on Hicks.

This closes the residual
[ADR-0018](adr/0018-name-the-switch-and-leave-its-ui-on-plain-http.md)
recorded on 2026-09-04: the MokerLink served its UI on port 80 with no TLS
listener and no certificate import, so the switch admin password — a
read-write credential — crossed the wire in cleartext through `neo` itself, the
device it protects. ADR-0018 named a TLS management interface as the selection
criterion for the replacement, and that is the property the CRS326 was bought
for.

What is left is the leaf's lifetime. It is good for 825 days from 2026-10-05,
the switch cannot renew it, and nothing pages for its expiry: there is no
switch-UI probe, by the decision recorded in
[`blackbox.yaml`](../stacks/observability/prometheus/targets/blackbox.yaml),
because adding one would need a new `10.0.99.20 → 10.7.7.2:443` pass. The date
is in [`schedule-maintenance.md`](runbooks/schedule-maintenance.md) and
[`successor-handover.md`](runbooks/successor-handover.md) instead.

### Home Assistant reads the switch without verifying it

[ADR-0111](adr/0111-read-the-switch-from-home-assistant-over-api-ssl.md)
gives Home Assistant on `trinity` a read-only view of `neo` through the core
MikroTik integration. The switch serves `api-ssl` on `8729` with the UI's
leaf, to `10.0.99.40` alone. Plain `api` stays off. The user is in a group
with `read,api,test`, so the switch refuses any write, reboot, backup, upgrade or port change
Home Assistant offers. It has no `sensitive` policy, so the SNMPv3
passphrases stay hidden from it.

**The residual is that the integration encrypts and does not
authenticate.** Its *Verify SSL certificate* option turns TLS on with
`CERT_NONE` and no hostname check, in the pinned image and upstream alike.
Anything that answers on `10.7.7.2` gets the password. To answer there, an
attacker must already own `morpheus`, `neo` or a host on Winterfell that can
poison `trinity`'s ARP entry for the gateway. What they would get is a
read-only login that works from `10.0.99.40` only.
[`connect-the-switch-to-home-assistant.md`](runbooks/connect-the-switch-to-home-assistant.md)
§5 verifies the certificate once, by hand, when the integration is set up.
The residual is reopened by an integration release whose option verifies.
In force since 2026-11-11
([#1388](https://github.com/Gerrrt/HomeLab/issues/1388)): §5 verified the
leaf and the name, and the switch refused both §5's write and a port toggle
from Home Assistant with *not enough permissions*.

## Hardening applied to the stack

- Anonymous Grafana access disabled; sign-up disabled; admin password from SOPS.
- In this stack, every service except Alloy and speedtest-tracker runs as a
  non-root uid. docker-socket-proxy runs as 65534 and reaches the socket
  through its group, `DOCKER_GID`, which `render-config.sh` reads from the
  socket on each host. Across all ten stacks, 23
  long-running services run as root, each with every capability dropped
  except the ones it adds back. Each is listed with its reason under
  `HARDENING_EXEMPT` in `scripts/check_compose_health.py`, and a new root
  service without a reason fails CI. The media stack's MakeMKV is not
  long-running. Its image starts `/init` as root, which runs
  the ripper itself as 65534. It is cut to six capabilities, keeps
  no-new-privileges, and runs only while a disc is being ripped
  ([ADR-0114](adr/0114-rip-discs-on-smaug-with-makemkv-started-only-to-rip.md)).
  The set was measured on 2026-11-28, one trial per capability
  ([`build-the-nas.md`](runbooks/build-the-nas.md) §6.11): `FOWNER` was
  dropped, and `NET_BIND_SERVICE` was added for the front end's nginx.
  speedtest-tracker's image is built on s6-overlay, which must start as root
  and as PID 1; s6 then runs nginx, php-fpm and the test itself as the
  operator's `${RENDER_UID}`. Its capabilities are cut to the six that drop
  needs (#914, measured in compose.yaml), and no-new-privileges holds.
  Prometheus and
  blackbox-exporter run as `nobody` (65534), Loki and Grafana as their own
  unprivileged UIDs (10001, 472), and Alertmanager and snmp-exporter as the
  operator's `${RENDER_UID}` because each mounts a 0600 file that
  `scripts/render-config.sh` wrote. blackbox-exporter needs its `user:` written
  out because its image sets none — it was uid 0 until #330, which is how it
  went unnoticed for as long as it did. Alloy is uid 0 on purpose and is
  covered separately below: it reads the host's logs, and the capability drop
  rather than the uid is what bounds it.
- **speedtest-tracker saturates the WAN for ~20 seconds every 30 minutes**,
  to Ookla's servers, from VLAN 99 — the same deliberate egress path as the
  probes below, and far larger: a test at the port's ~940 Mbit/s moves around
  a gigabyte each way ([#914](https://github.com/Gerrrt/HomeLab/issues/914)).
  What leaves is test traffic; what Ookla learns is the public address and
  its speed. Its UI on `:8443` wants the app's own login, but
  `/prometheus` and `/api/healthcheck` on the same port answer without one,
  and the first discloses the ISP's name and the latest result — nothing a
  client on a segment that can reach `10.0.99.20` could not measure for itself.
- **Outbound probes leave VLAN 99 for the public internet**, and that is a
  deliberate new egress path rather than a side effect
  ([#166](https://github.com/Gerrrt/HomeLab/issues/166)). blackbox-exporter
  makes TCP connects to `1.1.1.1:443` and `8.8.8.8:53` every 30 seconds so the
  estate can answer "is the internet slow, and is it us or the ISP". They are
  connects only — nothing is sent, nothing about the estate is disclosed beyond
  the fact that this address exists, which the ISP knows anyway. `tcp_connect`
  rather than an ICMP prober, by choice: TCP already provides the
  measurement. The choice no longer guards a capability. The `icmp_echo`
  module that [ADR-0112](adr/0112-probe-the-eeros-by-icmp-from-prometheus.md)
  added pings over an unprivileged datagram socket, not a raw one, so
  blackbox-exporter keeps `cap_drop: [ALL]` either way.
- **Miniflux polls the internet from `trinity`, on the same kind of path**
  ([#147](https://github.com/Gerrrt/HomeLab/issues/147), [ADR-0057](adr/0057-add-miniflux-to-the-sensitive-tier-with-its-fetcher-kept-off-winterfell.md)). Every subscribed feed is fetched about once an hour, and that
  is the service working. What it may not do is fetch inward:
  `FETCHER_ALLOW_PRIVATE_NETWORKS=0` refuses every private, loopback and
  link-local address after DNS, measured against a container by name and
  against `localhost`. That flag is the only thing between a feed URL and the
  rest of Winterfell, because hosts on one segment do not cross the firewall
  to reach each other. It is written out in `compose.yaml` rather than
  defaulted for that reason. Its REST API, which takes the admin's password
  without the login page, is off.
- **Wealthfolio fetches prices from `trinity`, and its custom providers
  are not used** ([#2059](https://github.com/Gerrrt/HomeLab/issues/2059), [ADR-0177](adr/0177-add-wealthfolio-to-the-sensitive-tier-for-investments.md)). Deployed 2026-12-04.
  Four keyless price providers are on by default and reach out on its own
  schedule, by Winterfell's egress rule, as Miniflux does. Its custom
  scraper is the problem: it accepts any http(s) URL, private addresses
  included, on purpose, and no setting turns that off. So no custom
  provider is created, and the stack README says so where a reviewer of
  the service reads it. Only a signed-in client could create one, so the
  exposure is the one household password. Wealthfolio Connect, the AI
  assistant and addons stay off. The MCP server is on since
  [ADR-0220](adr/0220-turn-on-wealthfolios-mcp-server-for-the-households-own-tools.md),
  pinned to the service's own `Host` and audited: `/mcp` takes a Personal
  Access Token that only a signed-in session can make, one per household
  tool and machine, scoped to what that tool needs and given an expiry. The
  stack README holds the rules for a token.
- **Mealie fetches the page a user pastes, from `trinity`**
  ([#146](https://github.com/Gerrrt/HomeLab/issues/146), [ADR-0060](adr/0060-add-mealie-to-the-sensitive-tier-as-recipes.md)).
  It fetches on request, not on a timer. It does not fetch inward: its
  `safehttp` transport refuses private, loopback, link-local, reserved and
  CGNAT addresses after DNS. That was measured against a recipe page on the
  compose network, by name and by address, and against `127.0.0.1`,
  `10.0.99.1`, `10.0.99.20:9090` and `169.254.169.254`. None of those requests
  arrived. `HTTP_ALLOW_LIST` is what would open it, so it is written out
  empty in `compose.yaml`.
- **Glance fetches a fixed list from `trinity`**
  ([#1223](https://github.com/Gerrrt/HomeLab/issues/1223), [ADR-0098](adr/0098-add-glance-as-the-operators-start-page-beside-homepage.md),
  [ADR-0100](adr/0100-grow-glance-into-a-homelab-page-and-keep-the-operators-lists-in-sops.md)):
  Reddit, Hacker News, Lobsters, Open-Meteo, Yahoo Finance, CNBC's two
  market feeds, ESPN, GitHub, Google Sheets, YouTube's feeds, the podcasts'
  own feeds and uselessfacts, on its
  cache schedule. Every URL it asks is written
  in `glance/` or in the operator's lists in SOPS, and nothing a visitor
  types becomes a fetch, so it has no inward-fetch flag to set. The one
  third-party request the browser makes is for YouTube thumbnails. The feeds people follow are
  fetched by Miniflux's fetcher, under the flag above, and Glance reads them
  from Miniflux; CNBC's two feeds on the markets page are the exception,
  fetched by Glance's own RSS widget. It has no login. It shows the names of
  firing alerts, which Grafana shows to the same networks behind a login, and
  that difference is accepted. Every credential it holds but one reads one
  thing: the reader token, which can only query and read Alertmanager's
  alert list (ADR-0202); a Fever key that can only
  mark items read for a Miniflux user that follows public feeds; a Google
  API key restricted to the Sheets API, which can read only
  sheets already shared by link; and a GitHub token with no permissions.
  The one that can write is the token of Mealie's `glance` user, for the
  meal plan: Mealie has no read-only token, so it can edit the household's
  recipes and plans, and
  [ADR-0146](adr/0146-let-glance-read-mealies-meal-plan-with-a-user-of-its-own.md)
  accepts that.
- **The wall page answers fourteen fixed questions**
  ([ADR-0119](adr/0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md)):
  `wall.matrix.elysium` on `trinity`'s Caddy. Each `/api/q/NAME` is one PromQL
  query written in the Caddyfile, sent with the reader token, which Caddy
  adds. The caller picks a name, never a query, and its own query string is
  discarded. Only GET and HEAD are served, because Prometheus would take a
  POST body's `query=` over the URL's. Like Glance it has no login, so
  anything that reaches `trinity:443` can read those fourteen answers: the
  firing alerts and when each warning and critical one became active, per-host CPU, SNMP reachability, which eero units answer
  their ping, WAN traffic, the last speed test and when it ran, the UPS, `heimdall`'s temperature, when each backup, restore test and
  off-site copy last succeeded, how many security updates and reboots
  each host is waiting for, and which controls in the catalogue hold and how
  much of each one's window has gone. One more, `/api/am/alerts`, is
  Alertmanager's list of active alerts that are not silenced, with a fixed
  query string the caller cannot change
  ([ADR-0202](adr/0202-let-the-reader-token-read-alertmanagers-alert-list.md)):
  the Loki ruler's alerts are only there. That is less than Glance's Homelab and
  Maintenance pages already show, and the page and the Pi hold no credential.
  **Its household half reads nineteen Home Assistant entities the same way**,
  their IDs committed because none names a person
  ([ADR-0223](adr/0223-publish-home-assistant-entity-ids-that-name-no-person.md)).
  Each `/api/ha/NAME` is one `GET /api/states/<entity>` written in the
  Caddyfile: the weather, today's forecast, the alarm's mode, four door
  contacts, two window contacts, whether the house is empty, the thermostat, the
  Litter-Robot's summary, the next drive, the Shabbat times, the open to-do
  items, the next trash pickup, the packages to collect by their own labels,
  what the labelled players are playing (title, artist and app, never the
  player's name or room), and `sensor.wall_today`,
  which holds the next seven days' calendar events. Caddy adds the token of HA's non-admin
  `wall` user. Home Assistant has no read-only role, so that token could call
  services, the alarm's included. It is read-only only because it lives in
  Caddy's environment alone and Caddy forwards nothing but those GETs. The
  residual is that whoever can read that container's environment holds a
  token that can operate the house. They would already be root on the host
  that runs Home Assistant. Anything that reaches `trinity:443` can read
  whether the doors are open, whether the alarm is set, whether anyone's
  phone is home (one boolean, never whose), the family's
  schedule for the coming week (each event's title, time and location), the
  open to-do items, and the labels of packages waiting to be collected. That
  is the same as the Home Assistant app shows to the household, without its
  login. The calendars' names, descriptions and attendees are not passed on,
  nor are tracking numbers. One thing leaves the house for the wall: the
  location of the next event with an address, which
  `home-assistant/packages/wall_commute.yaml` sends to Waze to be routed from
  the home zone. It reads only the calendars labelled `wall_commute`, and none
  when no calendar carries that label, so a calendar is routed only once
  someone chooses it.
- `snmp-exporter` is never published to a host interface — it is reachable only
  on the stack's core `observability` network.
- **The stack is split across six Docker networks**, a split begun on
  2026-11-30. Until then every service shared one. Now Grafana shares a
  network with its two datasources, Prometheus and Loki, and the renderer;
  speedtest-tracker with Prometheus alone, for its scrape; the OpenCanary
  decoy and the login probe each have one of their own; and
  `docker-socket-proxy` shares one with Alloy alone, which is internal.
  `oracle`'s `alloy-socket-proxy`, which `deploy-agent.sh` starts with
  `docker run`, is not on an internal network: it shares Alloy's own bridge,
  which Alloy needs to reach the ingest proxy, so it has a route out that the
  compose proxies do not. Neither published app shares a network with
  Alertmanager or the socket proxy.
  Grafana's Alertmanager datasource was removed with it, and Loki's delete API
  is off (`deletion_mode: disabled`), since nothing used it. Prometheus and
  Loki stay on Grafana's network by decision, because Grafana cannot query
  them otherwise. The table is in
  [architecture.md](architecture.md#networks-inside-the-stack).
- **The lab stack on `alexander` is split the same way** (2026-11-30), across
  three networks: `lab` for Alloy, Prometheus and Loki; `grafana` for Grafana,
  its two datasources and the lab's ingest proxy; and an internal
  `socket-proxy` for `docker-socket-proxy` and Alloy alone. Grafana and the
  ingest proxy, the two services published off that host, share no network
  with the socket proxy or Alloy. The lab's Loki has its delete API off
  (`deletion_mode: disabled`) as well; nothing used it.
- **So are the socket proxies on `odin`, `eden` and `fimbulwinter`**
  (2026-12-21, deployed 2026-12-22). The soc and bloodhound stacks each ran
  one network, and their `docker-socket-proxy` was on it with every service.
  The proxy allows `GET /containers/{id}/json`, which returns a container's
  whole environment, so the indexer, the dashboard or
  BloodHound's Postgres could read every secret passed that way, the
  indexer's password and the ingest token among them. Each proxy is now on an
  internal `socket-proxy` network with Alloy alone. `check_compose_health.py`
  fails any stack where a socket proxy shares a network with a service other
  than Alloy, so the analyst and sensor stacks, where the proxy's network
  holds only the two, are held to it as well.
- Alertmanager binds to `127.0.0.1` only. It is unauthenticated, and a silence
  is how monitoring gets switched off — quietly, since the record lives in the
  system being switched off. Nothing off-host used the port; silences are
  made on this host, over loopback.
- Prometheus and Loki bind to `127.0.0.1` only, since #182. Their off-host
  clients (four agents, Glance and Home Assistant) reach them
  through the ingest proxy on `10.0.99.20`, which wants a token and serves
  each token one role. An agent token's pushes go on through the ingest
  relay, which binds them to that token's host
  ([ADR-0149](adr/0149-bind-each-ingest-token-to-its-host-through-a-relay.md)).
  See [ADR-0012](adr/0012-publish-only-ports-with-an-off-host-consumer.md)
  for which ports are published and
  [ADR-0067](adr/0067-authenticate-the-ingest-ports-with-a-token-per-client.md)
  for what a client must prove.
- The Alloy debug UI binds to `127.0.0.1` only.
- **The Docker socket is no longer mounted into Alloy** (#193). It was, marked
  `:ro`, which was worth less than it looked: read-only applies to the socket
  *file*, not to the API behind it, and anything that can talk to that API can
  start a container with the host filesystem mounted read-write. Alloy now
  reaches the API through `docker-socket-proxy`, which allowlists the reads its
  three components need — containers, images, info, version, events and networks
  — and refuses everything else. Verified rather than assumed:
  `POST /containers/create` through the proxy returns `403 Forbidden`, while
  `GET /containers/json` works.

  **This moves the trust boundary rather than removing it.** The proxy container
  holds the socket now. What it buys is that Alloy — the component with a
  network listener, a read-only mount of the whole rootfs and by far the largest
  attack surface here — no longer has a path to `POST`. It is not "the socket is
  now safe".

  **The lab's three Docker guests got the same proxy in
  [#836](https://github.com/Gerrrt/HomeLab/issues/836).** Until then,
  `alexander`, `odin` and `fenrir` each handed Alloy the socket itself, and
  this paragraph named only `oracle`, so it was wrong about three hosts. Two of
  those guests hold keys: `alexander` the lab's only age key, and `odin` the
  SOC's key and Velociraptor's CA. `check_compose_health.py` now fails on any
  `docker.sock` mount in a compose file outside the proxy image, which is how
  they would have been caught.

  **The proxy was not the whole fix, and review of #836 said why.** Every
  Alloy also mounts the host's `/` at `/rootfs:ro` for node metrics, and that
  carries `/rootfs/run/docker.sock` with it. A read-only mount does not stop
  `connect()` on a socket, and Alloy runs as uid 0, which owns it, so any
  Alloy, the estate's behind #193's proxy included, could reach the full API
  around the proxy with no capability at all. `/rootfs/run` is now an empty
  tmpfs in all four. smaug's node-exporter gets the same mask at `/host/run`,
  although as uid 65534 it could not open the socket anyway. The check now
  fails three shapes:

  - the socket itself, under either spelling, `/var/run` or `/run`;
  - its directory;
  - the host's `/` with no mask over `<target>/run`.

  **`oracle`'s agent has its own proxy too.** It was the last Alloy holding
  the socket. It is started by `deploy-agent.sh` as a `docker run`, not from a
  compose file, so no compose check could see it. The script now starts
  `alloy-socket-proxy` beside it, with the same image and allowlist, on a
  bridge it shares with Alloy alone and that publishes nothing; unlike the
  compose proxies' network it is not internal, because Alloy pushes through
  it. Its `/rootfs/run` is an empty tmpfs, because
  `/:/rootfs:ro` otherwise carries the socket past the proxy: a read-only
  mount does not stop `connect()`, and Alloy is the socket's owner.
  `check_image_pins.py` refuses any `docker run` it scans, other than the
  proxy's (traced by image), that reaches the socket. It scans `scripts/*.sh`
  and the Markdown at the root and under `docs/`, not a stack's README or
  shell elsewhere. It looks for three
  things:

  - the socket under either spelling;
  - its directory;
  - the host's `/` with no `--tmpfs` over `<target>/run`.
  `docker.alloy` still falls back to the socket when `DOCKER_API` is unset, so
  an agent deployed before this keeps working until its next `deploy-agent.sh`
  run.

  **"Refuses everything else" was not true of `/containers` until
  2026-10-10.** The image's rule for `CONTAINERS=1` is a prefix match on
  `/containers`, so it also allowed four GETs that `POST=0` does not touch:
  `archive`, which returns any file from any container, `export`, which returns
  a whole container filesystem, `top` and `changes`
  ([Tecnativa/docker-socket-proxy#182](https://github.com/Tecnativa/docker-socket-proxy/issues/182),
  unfixed upstream). The daemon serves them as root, so a client trusted only
  to list containers could read through the proxy what `cap_drop` keeps it from
  reading through `/rootfs`. All four answered 200 on `prometheus`.
  - **Every proxy now runs the repository's HAProxy config,**
    [`stacks/observability/docker-socket-proxy/haproxy.cfg`](../stacks/observability/docker-socket-proxy/haproxy.cfg).
    It is upstream's template with that one rule replaced by the three
    `/containers` paths the clients send, read from three days of the proxy's
    own request log. That covers the six compose stacks and `deploy-agent.sh`'s
    `alloy-socket-proxy`. It also holds a log follow open past upstream's
    ten-minute idle timeouts, for that path only
    ([#1552](https://github.com/Gerrrt/HomeLab/issues/1552)); that widens no
    path, and only lets an allowed stream stay up.
  - **`check_socket_proxy.sh` boots the pinned image on it in CI.** Alloy's
    paths must answer, and `archive`, `export`, `top`, `changes`, `stats`,
    `attach` and the `..` and encoded-slash spellings must be refused by the
    proxy itself. A follow on a quiet container must outlast the idle timeouts.
    It also fails when an image bump changes upstream's template under the
    committed copy.
  - **`check_compose_health.py` fails a proxy that does not mount the config or
    is not started on it,** because either one alone falls back to the image's
    template without any visible change.
- Alloy holds no capabilities. It runs as uid 0 with `cap_drop: [ALL]` and
  `no-new-privileges`, so root inside it is subject to file permissions like any
  other user. It joins three groups: the one that owns `/var/log/syslog`, so
  the auth and syslog sources stay readable (#188); the image's own `alloy`
  group, for its data directory; and the operator's, for the TLS syslog key
  (#1049). The last widens what it reads through `/:/rootfs:ro` to anything
  on the host the operator's group may read, the 0640 TLS keys under
  `certificates/` among them; the age key is 0600 and stays out of reach.
  `scripts/deploy-agent.sh` applies the same flags to every Docker host it
  deploys to, so `oracle`'s agent is no longer the privileged copy it was until #88; on `Saruman` the native
  package runs as its own unprivileged `alloy` user. That includes the
  read-only root and tmpfs below, and its `alloy-socket-proxy` runs as 65534
  with the socket's group, as the compose proxies do. No compose check reads
  a `docker run`, so the script is kept in step by hand.
- Every service runs with a read-only root filesystem (#186) but one.
  speedtest-tracker is an s6-overlay image that starts as root and prepares its
  own runtime before dropping to `PUID`. docker-socket-proxy and the screenshot
  renderer joined the rest on 2026-11-30, each measured read-only against a
  writable control. On the others, writable state is
  confined to the named volumes and, where a process genuinely needs scratch
  space, to a sized `tmpfs`: 64 MiB on Grafana, which extracts plugins into
  `/tmp`, 32 + 16 MiB on Alloy for `/tmp` and `/root/.cache`, 1 + 8 MiB on
  docker-socket-proxy for its pidfile in `/run` and `/tmp`, and 256 MiB on the
  renderer for Chromium's `/tmp`. The sizes are
  set rather than defaulted because a tmpfs is memory, and the default is half
  of host RAM — an unbounded one would be a second memory budget beside the
  `mem_limit` each service already has.

  This was established by running, not by reading: a missing `tmpfs` is a crash
  loop that `restart: unless-stopped` retries forever, so each service was
  booted read-only from its pinned digest with its real mounts before the line
  was written. Grafana got the full soak the issue asked for — login, all three
  datasources, all eight dashboards fetched by uid, an annotation written and a
  folder created. Alloy is included too: #186 proposed skipping it as
  performative next to `privileged: true`, and that reason left with #188.

- Every service carries `cap_drop: [ALL]` and `no-new-privileges:true`
  (#187), and two add capabilities back: caddy adds `NET_BIND_SERVICE`, and
  speedtest-tracker, which starts as root, adds `CHOWN`, `DAC_OVERRIDE`,
  `FOWNER`, `SETGID`, `SETUID` and `NET_BIND_SERVICE`. The rest hold none.
  When #187 landed the stack had six services besides Alloy, and for five of
  them this was belt and braces, and the honest description matters: they
  already ran non-root with an effective set of zero, so what the drop clears is the
  *bounding* set — the capabilities a process could regain, not any it held.
  What that buys is that a future image bump shipping a setuid or
  file-capability binary cannot be used to gain one, which `no-new-privileges`
  independently forecloses. None of the six pinned images contained such a
  binary then; each container's filesystem was exported and scanned for the
  setuid and setgid bits. blackbox-exporter was the exception when #187 landed:
  it was running as uid 0 with the full effective set, so there the drop removed
  something real. #330 then gave it a non-root uid as well, which puts it in the
  same belt-and-braces position as the other five — the position to be in, and
  not a reason to drop either setting.
- Every service but speedtest-tracker runs under a real init
  (`init: true`); speedtest-tracker's s6-overlay is its own PID 1, so `init`
  is false there. Every service has a chosen task ceiling (`pids_limit`: 512;
  1024 for Alloy; 4096 for the renderer and the login probe, which run a
  browser) rather than the inherited systemd default of 9056. This was not
  theoretical: Grafana's https healthcheck was leaking two unreaped
  `ssl_client` children every 30 seconds and would have exhausted the
  inherited ceiling about three days after each start (#71).
- Prometheus carries a byte ceiling as well as a time one, so a change that
  quietly multiplies the series count cannot consume the disk unnoticed.
- All images are pinned to explicit versions, so an upstream compromise cannot
  arrive silently via `:latest`. Dependabot proposes the bumps; CI validates
  them.
- Every GitHub Actions `uses:` names an exact release tag, and every workflow
  is onboarded to `.github/workflows/actions.lock`, which pins each action,
  and the actions those actions call, to a commit and checks the source
  repository's id at each job start; the runner refuses a moved tag
  ([ADR-0170](adr/0170-lock-every-workflows-actions-in-actions-lock.md)).
  CI fails a pull request whose lockfile is stale.
  Three images are built rather than pulled, each from a tracked Dockerfile
  whose base is pinned by digest, scanned and bumped like every image. What
  each installs on top is pinned too, and a fix to it lands only with a bump:
  - The media stack's `cdrip`, whipper for audio CDs, built on `smaug` from
    Debian's package
    ([ADR-0147](adr/0147-build-the-cd-ripper-on-smaug-from-debians-whipper.md)).
    Its packages come from the Debian archive snapshot its base names, not
    the archive as it stands on the day of the build
    ([ADR-0184](adr/0184-install-built-images-packages-from-the-snapshot-their-base-names.md)),
    so one base digest always installs the same whipper and a fix waits for
    the base to move. It runs as 65534 with no capabilities and no port, only
    when a person runs it, and writes only into `erebor/media/rips/`.
  - The observability stack's `probe`, the login-journey runner: `certutil`
    from the Ubuntu archive snapshot its base names, by the same ADR, and the
    `playwright` library from its `package-lock.json` by `npm ci`.
  - The observability stack's `opencanary`, the decoy: the slim Python base
    and the release from PyPI, every package pinned by hash in its
    `requirements.txt`.
- Grafana telemetry and update checks disabled.
- Stirling-PDF's analytics, PostHog, Scarf and update checks disabled, and its
  heap dump on OOM too, because a dump would put the document being processed
  on a disk ([ADR-0063](adr/0063-add-stirling-pdf-to-the-sensitive-tier-and-keep-its-documents-in-memory.md)).
- The sensitive tier's MQTT broker, which carries the Ring Alarm's arming
  commands, is on an internal network that only Home Assistant and ring-mqtt
  join. Each signs in as its own user, and an ACL keeps ring-mqtt to its own
  topics. ring-mqtt is community code holding the Ring location owner's
  refresh token, as Home Assistant's Ring entry does. It runs non-root and
  read-only, and the token can be revoked in Ring's Control Center. Its one
  listener, an unauthenticated sign-in page that runs while it has no working
  token, is out of reach of the tier's other services: ring-mqtt is not on
  `sensitive`, only on the broker's network, shared with Home Assistant, and
  an egress network of its own
  ([ADR-0104](adr/0104-bring-the-ring-alarm-into-home-assistant-through-ring-mqtt.md)).
- Immich's machine learning is not on `sensitive` either. Its `/predict`
  takes an image with no authentication and decodes it with Pillow, in any
  format Pillow supports. It shares an internal network with immich-server
  alone, and has an egress network of its own for model downloads. A
  compromise of another service in the tier therefore cannot reach those
  decoders
  ([#978](https://github.com/Gerrrt/HomeLab/issues/978)).
- Paperless's broker and database are not on `sensitive` either. The broker,
  a Valkey, has no password, and Paperless accepts Celery tasks as JSON, so
  any client that reached it could queue Paperless's own tasks, a hard delete
  from the trash among them. Both share an internal network with Paperless
  alone, so another service in the tier can reach neither
  ([#1377](https://github.com/Gerrrt/HomeLab/issues/1377)).
- Immich's job queue and database are off `sensitive` the same way, on an
  internal network shared with immich-server alone. The queue, another Valkey
  with no password, is what Immich's workers obey, and one of its jobs deletes
  the files it names
  ([#1377](https://github.com/Gerrrt/HomeLab/issues/1377)).
- Five services in the tier that send nothing out of the house have no route
  out at all ([#2190](https://github.com/Gerrrt/HomeLab/issues/2190)).
  step-ca, Actual, Paperless and Stirling-PDF each share an internal network
  with Caddy alone, and Miniflux's database one with Miniflux alone, so none
  of them is on `sensitive`. A compromise of one of them reaches neither the
  internet nor the tier's other services, and the CA is out of reach of
  everything but Caddy. Actual's bank sync, if it is ever turned on, now
  needs a route as well as the decision
  ([ADR-0062](adr/0062-add-actual-to-the-sensitive-tier.md)). Memos keeps its
  route: it fetches the page behind a link in a note for its preview card, and
  `services.yaml` declares it.

Alloy no longer runs `privileged: true`. It never needed it: `cgroup: host` is
what makes cAdvisor see the host's cgroups, and dropping every capability
changed no container metric and cost six unused series —
`node_rapl_*_joules_total` and `node_cpu_{core,package}_throttles_total`, which
read root-only sysfs and which nothing here references. Before that change Alloy
ran as uid 0 with the full capability set, a read-only mount of `/`, and could
therefore read `~/.config/sops/age/keys.txt` directly. It can no longer.

The Docker socket was the larger half, and it is closed too (#193). Access to
that API is enough to create a container with `/` mounted read-write, which is
root on the host and the age key with it. Alloy no longer mounts it: in every
stack, and on every host `deploy-agent.sh` reaches, it goes through
`docker-socket-proxy`, which permits only the handful of GETs cAdvisor and the
log discovery use and refuses `POST`, and Alloy's `/rootfs/run` is masked so
the read-only root mount does not carry the socket past the proxy. That moves
the boundary rather than removing it: the proxy is now the container to look
at, as [the disk section](#everything-above-sits-on-an-unencrypted-disk) says.

### Image signatures

Every image is pinned by digest, which proves the bytes have not changed and
not who built them. For the five publishers that sign keylessly with
Sigstore, CI verifies the pinned digest against the release workflow that
`stacks/image-signers.yaml` names, inside *Validate configs*. A digest its
publisher did not sign cannot merge, so `converge` never deploys it
([ADR-0161](adr/0161-verify-the-signer-of-every-signed-image-in-ci.md)). The
other 50 image repositories are not signed by their publishers, and
Stirling-PDF's key signature is not verified.

### OpenSSF Scorecard

`.github/workflows/scorecard.yml` scores the repository against the OpenSSF
Scorecard checks every Monday, and on a push to `main` that touches a file a
check reads: the workflows, a Dockerfile, `SECURITY.md` or `LICENSE`. It publishes the
result to the public Scorecard API and uploads the findings to code scanning,
beside CodeQL's default setup. Two checks score low by construction:
Code-Review, because one maintainer merges their own PRs, and
Branch-Protection, because required reviews would block every merge. A drop
in any other check is worth reading.

### OpenSSF Best Practices badge

The repository holds itself to the OpenSSF Best Practices passing criteria
([ADR-0171](adr/0171-hold-the-repository-to-the-openssf-best-practices-passing-criteria.md)).
[`.bestpractices.json`](../.bestpractices.json) answers each of the 67, with
the evidence, and bestpractices.dev reads it when the project is assessed.
A change that makes an answer untrue changes the answer in the same pull
request. The project is
[project 17454](https://www.bestpractices.dev/projects/17454) there, registered
by the owner, and has held the passing badge since 2026-12-03. The site
reads the file when a level's edit page is first opened, and fills only the
answers that are still unknown, highlighted yellow. It never replaces an
answer already given. To find answers that have since changed in the file,
open the edit page with `?reanalyze=1` on its URL (for Silver,
`https://www.bestpractices.dev/en/projects/17454/silver/edit?reanalyze=1`):
each answer that differs from the file is marked ≠, and is updated by hand
before saving. There is no re-assess button.

The file also answers the 55 Silver criteria
([ADR-0178](adr/0178-work-toward-the-openssf-best-practices-silver-criteria.md)).
One maintainer does not rule Silver out: two-person review is a Gold
criterion, and a bus factor of two is a SHOULD at Silver, answered Unmet with
its reason. Silver is not held yet. Four MUSTs are answered Unmet until
they are done: a second person able to run the GitHub project
(`access_continuity`), SNMPv3 authentication stronger than HMAC-SHA-1
(`crypto_weaknesses`), 80% statement coverage
(`test_statement_coverage80`), and regression tests for half of fixed bugs
(`regression_tests_added50`). The argument that the security requirements
are met is [`assurance-case.md`](assurance-case.md).

### The controls catalogue

[`controls.md`](controls.md) lists each control this estate claims and what
proves it, generated from `controls/controls.yaml`
([ADR-0154](adr/0154-keep-a-controls-catalogue-joined-to-existing-evidence.md)).
CI fails when a control names evidence that does not exist, or when a
scheduled job backs no control and gives no reason. Prometheus records when
each control backed by a job, a workflow or a proof metric was last proven, as
`homelab_control_last_proven_timestamp_seconds`. A control backed only by a
required check has no series: it is proven by every merge, since `main` takes
nothing that failed it.

### ATT&CK coverage

[`attack/coverage.md`](attack/coverage.md) lists the ATT&CK techniques the
detections are for, and [`attack/layer.json`](attack/layer.json) draws them in
the ATT&CK Navigator. Both are written from the rules and the exercises: the
Wazuh rules' `<mitre>` tags, the Loki rules' `attack` annotations, and the
recorded exercises, which credit some techniques no rule tags. Each technique is
scored by its best evidence: configured, proved in CI on a replayed or fixture
event, or seen on the lab in a recorded exercise
([ADR-0190](adr/0190-write-the-attack-coverage-map-from-the-rules.md)). CI
fails when the map is stale or names a technique ATT&CK no longer has.

### Configuration assessment and vulnerability detection

The SOC's Wazuh manager runs SCA every 12 hours on each enrolled agent, and
vulnerability detection against Wazuh's CVE feed, refreshed hourly.
`check_detection_config.sh` fails CI if `ossec.conf` turns either off.
`scripts/collect-wazuh-posture-state.sh` on `odin` writes each agent's SCA
score and its open vulnerabilities by severity to the lab's Prometheus every
hour. There `WazuhScaScoreRegressed` fires when a score falls more than five
points under its week's best, and `WazuhSevereVulnerabilitiesRose` fires when
an agent's High or Critical count goes above anything in the week before. It
leaves out the lab domain's six Windows guests, which are unpatched by
decision ([ADR-0137](adr/0137-leave-the-lab-domain-unpatched-and-refresh-it-by-rebuild.md))
and so climb with every feed refresh.
Neither pages ([ADR-0020](adr/0020-run-the-lab-stack-in-a-guest-with-its-own-prometheus.md)).
Only those counts leave the SOC: which check fails and which CVE is open stay
in the indexer and its dashboard.

The first measured baseline, on 2026-11-30, was 25–27% for the domain's
Windows guests on the CIS Windows Server 2025 and Windows 11 Enterprise
policies, and 46% for `garuda` on Wazuh's distribution-independent Linux
policy. Low scores are expected on a domain built to carry deliberate
weaknesses ([#449](https://github.com/Gerrrt/HomeLab/issues/449)); the alerts
watch for change, not level. No agent runs Debian, so Wazuh's known false
fails in `cis_debian12` and `cis_debian13` (wazuh/wazuh#37766) do not apply
yet. A Debian agent will need a suppression list for them.

### A writable directory inside Alloy's read scope

Scheduling the maintenance jobs ([#77](https://github.com/Gerrrt/HomeLab/issues/77))
put `/var/lib/node_exporter/textfile_collector` on the host, owned by the
deploying user and read by Alloy's textfile collector through the `/rootfs`
mount that already existed. It is `0755` with `0644` files, and it has to be:
Alloy runs as root with every capability dropped, so it obeys the mode like
anyone else and a `0600` file would simply be invisible to it.

It began as four numeric gauges per job — timestamps, a duration and an exit
code — and is now where every collector's `.prom` file lands: the state
collectors under `scripts/` write theirs beside `run-scheduled.sh`'s, and the
units that run as root to read what only root can, such as the SMART
collector, write there as root. Nothing secret is written there, and nothing
decrypted passes through it. What it does create is a path from *write access
as that user or root* to *arbitrary metric names and label values in
Prometheus*, since the collector will parse whatever it finds. Two things bound
that: only the deploying user and root can write, and the label values are
each collector's to bound; `scripts/run-scheduled.sh`, for one, constrains the one
operator-supplied field to `^[a-z][a-z0-9-]{0,30}$` before it becomes either a
filename or a label value.

Anyone who can write there can already run the jobs themselves, so this adds no
privilege — but it is a new file-backed input to the metrics pipeline, and that
is worth stating rather than discovering.

### The weekly audit cannot read its own token

The weekly audit (`.github/workflows/weekly-audit.yml`) runs Claude in a
GitHub Actions job that holds `CLAUDE_CODE_OAUTH_TOKEN`, and the repository is
public, so whatever that job prints is public too. Every command Claude starts
has those values stripped from its environment
(`CLAUDE_CODE_SUBPROCESS_ENV_SCRUB`). The action does that by itself only when
it serves people without write access, which this job does not. The scrub
also runs each command in Claude Code's sandbox, so the job installs the
sandbox's two packages itself. The sandbox fails closed: the settings turn it
on with `failIfUnavailable` and `allowUnsandboxedCommands: false`, and
`autoAllowBashIfSandboxed: false` keeps the Bash allow list in force, so a
sandbox that cannot start stops Claude Code rather than letting commands run
without it. Before Claude starts, a step unloads the runner's AppArmor
profiles that stop bubblewrap nesting a user namespace, and fails the job if
one still cannot be made. The job then proves the sandbox was on. Claude's
first command is `git ls-remote https://example.com/probe.git`, which the
permission rules allow and the sandbox's network proxy does not, and a step
with no AI in it fails the run unless the transcript shows Claude Code's own
report of that block, "deny network-outbound example.com". Deny rules refuse reads of `/proc`, `/sys`, the
runner's `_temp` directory and the home config directories, which hold the
same values on disk. The pinned Claude Code release also refuses to read
`/proc` by itself (Microsoft Threat Intelligence's report of June 2026).

The audit may edit `scripts/` one week in six, so nothing it edited may run
beside a secret
([ADR-0231](adr/0231-let-the-weekly-audit-prune-one-area-in-place-of-a-ledger.md)).
The project's hooks run outside the sandbox and call `scripts/lint.sh`, so the
job turns them off. That week it may not run `check_docs.py`. When Claude
finishes, a step takes the patch and puts the committed tree back before the
seal and scan scripts run. The patched tree is checked in a job with no secret,
and the job that holds the write token runs `scripts/check-audit-patch.sh` from
`main` before it applies the patch, and nothing from the tree after. The
audit's own token only reads this repository: it files no issues.

Nothing the audit publishes leaves the job until gitleaks has read it
([ADR-0174](adr/0174-scan-the-audits-transcript-before-it-publishes.md)).
After Claude finishes, `scripts/prepare-audit-scan.sh` decodes the execution
transcript, every result Claude saw, into plain text beside the patch and
`pr-body.md`, and gitleaks scans all three with `.gitleaks-audit.toml` (the
repository's rules plus a content-only SNMP rule), from the same pinned image
as CI's secret scan. The tools-and-denials report is scanned before it reaches
the summary, and the log names only each finding's file, line and rule. A finding fails the job before the
artifact is uploaded or the job summary shows `pr-body.md`, so no pull
request opens. The scan first has to report a token planted for it, or the
job fails: a gitleaks that reads nothing would pass everything.

A finding that would publish a weakness never reaches an issue here. The
audit writes it to `docs/audit/FINDINGS.md` as a `private` row: the ledger id,
the word `private`, the placeholder summary and, in the issue column,
`Lemmiwinks#N`, an issue labelled `audit-private` in the private repository
that holds the detail ([ADR-0165](adr/0165-track-private-audit-findings-in-lemmiwinks.md)).
The job cannot write to that repository, deliberately, so a new row says
`Lemmiwinks#pending`. A workflow with no AI in it, `audit-private-sync.yml`
in the private repository Gerrrt/audit-sync, opens the issue every day and
proposes its number here in a pull request that a person merges
([ADR-0166](adr/0166-open-pending-private-findings-from-lemmiwinks.md)). Its
token, `HOMELAB_LEDGER_TOKEN`, reaches only this repository. It is held in a
repository that nothing but its owner writes to, because any workflow pushed
to a repository can read that repository's secrets, and a deploy key can push
one ([ADR-0168](adr/0168-hold-the-ledger-token-in-a-repository-nothing-else-writes.md)). It cannot push to `main`, which the ruleset admits only through a
pull request with green required checks, but it could merge such a pull
request: the ruleset asks for no approving review, so nothing in GitHub keeps
the merge to a person. The workflow never merges. A leaked token is as strong
as a collaborator who can merge a green pull request, so revoke it at once.
`scripts/check_private_findings.py` fails CI on a private row with no
reference or with any summary but the placeholder, and warns on `pending`.

### A risky pull request waits for the owner to read it

Claude acts through the owner's token, so GitHub cannot tell a review or a
label of Claude's from the owner's. A pull request that changes a merge gate,
Claude's rules, a secret or `ansible/` or `tofu/` fails the required check
*Human read* until the owner adds the `human-read` label, and a push takes the
label off again ([ADR-0175](adr/0175-hold-risky-pull-requests-for-the-owners-human-read-label.md)).
The checker is read from the base commit, so a pull request cannot shorten
its own list, and a label older than the latest push does not count. A pull
request can still edit the job, or add a workflow that reports *Human read*
itself, as it could for any required check here; only a check from outside
Actions, or a separate account for Claude, would close that. Claude is barred from the label by `CLAUDE.md`, with deny rules
in `.claude/settings.json` behind it. That is a rule, not a permission: a
session that broke it would be stopped by nothing in GitHub, and the label's
event, which the job summary prints, is the trail.

### The WAN is scanned from outside every week

Every other perimeter check here looks from inside. Once a week a workflow in
the private Gerrrt/audit-sync scans every TCP port of the address the dynamic
DNS name answers with, from a GitHub-hosted runner, and files an issue in
Lemmiwinks for any open port not on its expected list
([ADR-0182](adr/0182-scan-the-wan-from-outside-weekly-from-audit-sync.md)).
The name, the address and the result stay there, for the reasons below. It
sees TCP over IPv4 only, so an inbound UDP forward would pass it, and a WAN
that drops everything reads the same as a house that is off. The first run,
on 2026-12-05, swept all 65,535 TCP ports and found none open.

## What this repository deliberately does not publish

Being able to describe a network precisely is useful; publishing a complete
fingerprint of a house is not. Withheld on purpose:

- **Full MAC addresses.** Truncated to the OUI, which keeps the useful
  information (vendor, and therefore what the device is) and drops the unique
  identifier. Full MACs enable device tracking and, on some networks, MAC-based
  access control bypass. This is also why the unknown-device rules hold no
  allowlist: the set of known devices is whatever Loki has seen in the last
  seven days, so nothing in this repository has to enumerate them. The lab
  guests' MACs, and the domain guests' SMBIOS UUIDs with them, are read by
  `tofu/` from a gitignored file on `phoenix` and escrowed in
  `secrets/tofu.sops.yaml`
  ([#1420](https://github.com/Gerrrt/HomeLab/issues/1420)). Until 2026-11-11
  they were committed in `tofu/guests.tf`, so git history still holds them.
- **Owner-linked device names.** Personal devices are listed by role
  (`laptop-01`) rather than by person, and a child's bedroom is not labelled.
- **Camera-to-room mapping.** Knowing there are nine cameras is fine. Knowing
  which one covers which door is a physical-security detail.
- **The WAN address**, firewall rule bodies, and Wi-Fi configuration.
- **The WireGuard endpoint and its listen port**, for the same reason and with
  the same instinct: a repository that withholds the WAN address and then
  publishes the port a VPN answers on has withheld nothing. The design, the
  peer subnet and the rules are published
  ([ADR-0042](adr/0042-terminate-the-remote-path-on-the-lab-and-route-it.md));
  where to send a packet is not. That now includes **the dynamic DNS
  hostname, its provider, the account and the update token**
  ([ADR-0044](adr/0044-answer-the-endpoint-with-dynamic-dns-from-morpheus.md)):
  naming the provider narrows the search for the name to one zone, and the
  token lives in `config.xml`, which this repository already keeps out of
  the tree.
- **Anything in an image besides its pixels.** EXIF from a phone photo carries
  a GPS fix and the camera's serial, and a draw.io PNG carries the whole
  editable diagram, labels and all, which can say more than the picture.
  `scripts/check_image_metadata.py`, run by `lint.sh`, fails a tracked PNG
  with any chunk a renderer does not need, or with bytes after its end marker.
  A JPEG is held to a weaker denylist (no EXIF, XMP, IPTC or comment segment),
  and none is tracked. SVG is neither checked nor refused, so a drawn SVG is
  read by eye before it is committed. Until 2026-11-29 two diagrams under `docs/diagrams/previous/`
  had their draw.io source embedded, one of them 9.9 MB appended after IEND,
  naming devices by room. Both were stripped without changing a pixel, and
  git history still holds the old files.

The public IP was already redacted in the original inventory — the rest of this
is the same instinct applied consistently.

**Rack patch-cable colours are published**, and that is a deliberate exception
worth defending rather than an oversight. It is the same *shape* of information
as the camera-to-room mapping above — a physical-security detail — but not the
same *reach*. A room mapping is useful remotely: you learn which camera covers
which door straight off this page, without ever approaching the house. A cable
colour is useful only to someone already standing at the rack, who can see the
cables, read the switch port labels and reach the firewall's console port
regardless. It tells an attacker nothing their position has not already given
them, and it tells a maintainer a great deal. See
[ADR-0009](adr/0009-colour-vlans-by-cable-not-by-trust.md).

**The SSH login allow-list, the accounts and the key names are published**,
and that is accepted, not missed. `SshLoginOutsideExpectedSet` in
`stacks/observability/loki/rules/security.rules.yaml` lists every (host, user,
source) that may log in without paging, and prose here and in the runbooks
names the jobs' key and the accounts it reaches. A review in December 2026
rated the list as help to an attacker planning a move before a foothold: it
says which logins will not alert. It stays, for three reasons. Git history
already holds it, so withholding it now would hide only later changes. The
scripts and units the hosts run, the backups among them, name the same
accounts and hosts, and cannot be withheld without templating every one. And
the list is not the only thing holding those logins. The ones from `prometheus` and
`trinity` use keys held to one job: the jobs' key runs one forced command on `morpheus`
([ADR-0150](adr/0150-hold-the-job-key-to-a-forced-command-on-the-firewall-and-off-trinity.md)),
and the backup keys on `oracle` run only the gate, which cannot delete
([ADR-0204](adr/0204-let-the-backup-keys-add-to-oracle-and-never-delete.md)).
Most of the rest come from the three admin workstations, and need one of
them and the operator's key as well. Every login outside the list still pages.
