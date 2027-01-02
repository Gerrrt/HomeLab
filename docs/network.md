# Network

Six VLANs behind a pfSense firewall, default-deny between segments — seven
internal networks counting the untagged switch-management LAN, which the table
below records with a dash because it carries no tag. The WAN has a dash too:
it is not a segment, though since 2026-12-18 it reaches the firewall as VLAN 2
on the trunk ([WAN](#wan)). Each
section below lists the devices on a segment, how it is wired, and what it is
allowed to reach.

The **Rack** column is the physical patch-cable colour, and this table is the
authority for it. Colour runs down the visible spectrum as the VLAN id descends,
so the colour tells you where a segment sits in this list. It does **not** encode
trust — [ADR-0002](adr/0002-vlan-segmentation-strategy.md) ranks ImaginationLAN
above CasaBonita, which the spectrum does not. Reasoning in
[ADR-0009](adr/0009-colour-vlans-by-cable-not-by-trust.md).

> **On the data in this file.** MAC addresses are truncated to their OUI (the
> vendor half); personal devices are listed by role rather than by owner. This
> is a public repository, and a full device fingerprint of a house is an
> inventory for someone else. The rationale is in
> [`security.md`](security.md#what-this-repository-deliberately-does-not-publish).

| Segment | VLAN | Rack | Subnet | Purpose | Reaches |
| --- | --- | --- | --- | --- | --- |
| WAN | — | — | ISP-assigned | Uplink | — |
| LAN | — | — | `10.7.7.0/24` | Switch management only | The gateway's DNS, NTP and syslog[^lan] |
| [Winterfell](#winterfell--vlan-99--management) | 99 | 🔴 Red | `10.0.99.0/24` | Infrastructure management | Internet, named ports on 20, 30, 40, 50 and the switch LAN, ping to the eeros on 10, 20 and 50 |
| [Hicks](#hicks--vlan-50--trusted) | 50 | 🟠 Orange | `10.0.50.0/24` | Trusted workstations | Internet, 30, named ports on 40, 99 and the switch LAN[^hicks] |
| [CasaBonita](#casabonita--vlan-40--media) | 40 | 🟡 Yellow | `10.0.40.0/24` | TVs, consoles and the NAS | Internet |
| [ImaginationLAN](#imaginationlan--vlan-30--lab) | 30 | 🟢 Green | `10.0.30.0/24` | Hypervisor / lab | Internet |
| [Skids](#skids--vlan-20--iot) | 20 | 🔵 Blue | `10.0.20.0/24` | IoT and cameras | Internet |
| [Degens](#degens--vlan-10--guest) | 10 | 🟣 Purple | `10.0.10.0/24` | Guest Wi-Fi | Internet |

[^lan]: Closed in both directions since 2026-09-06, and in neither before
    2026-09-02. Outbound, the interface carried pfSense's stock *Default allow
    LAN to any* until 2026-09-02, when six logged blocks — one per VLAN — were
    placed above an egress rule renamed *Allow internet*, leaving DNS and NTP to
    the gateway as the only passes above them
    ([#229](https://github.com/Gerrrt/HomeLab/issues/229)). A third joined
    them on 2026-11-23: `neo`'s syslog to the gateway's own `10.7.7.1:5514/udp`
    ([ADR-0127](adr/0127-relay-neos-log-through-morpheus.md)). Inbound, nothing on
    Winterfell can reach it since 2026-09-06: `Gerrrt/Lemmiwinks#177` added a
    logged block from `10.0.99.0/24`, leaving SNMP from `10.0.99.20` as the one pass
    above that, and since 2026-11-11 `api-ssl` from `10.0.99.40` as a second
    ([ADR-0111](adr/0111-read-the-switch-from-home-assistant-over-api-ssl.md)).
    The firewall itself is closed to it since 2026-11-30: below the DNS, NTP
    and syslog passes, a logged *Block everything else to pfSense* covers
    every other port on every address the firewall holds, IPv4+IPv6. Above
    it, pfSense's generated anti-lockout rule still passes ssh, http and https
    to `10.7.7.1`, kept by decision
    ([ADR-0129](adr/0129-close-the-firewalls-own-addresses-and-take-passwords-off-its-ssh.md)).
    No `neo` port carries the switch LAN except the trunk to `morpheus`, and
    none is free. So using it as a way back means borrowing a port over
    `neo`'s serial console first;
    [`close-the-firewall-to-its-segments.md`](runbooks/close-the-firewall-to-its-segments.md)
    has the steps.
    An hour of state samples showed `neo` using only the NTP and syslog
    passes on the firewall.
    IPv6: the stock *Default allow LAN IPv6 to any* rule is disabled since
    2026-11-30, so this interface passes no IPv6 except what the anti-lockout
    rule above passes: ssh, http and https to the firewall's own link-local
    address. The catch-all had passed nothing: `igc0` has only a link-local address, `neo` has IPv6
    disabled, and the rule's counter read zero packets. Going the other way,
    CasaBonita, ImaginationLAN, Skids and Degens each carried paired
    `inet`/`inet6` blocks toward the six VLAN macros and neither toward this
    one, so their IPv6 catch-all reached it. By the evening of 2026-11-30 each
    of the four blocked this interface in both families, and their `inet6`
    rows in the claims file are empty. That half was latent rather than live,
    because `igc0` has only a link-local address, which does not route, and it
    went unrecorded until
    `make check-firewall` derived it
    ([#363](https://github.com/Gerrrt/HomeLab/issues/363)).
    [ADR-0013](adr/0013-segment-access-as-implemented.md) read the ruleset while
    this said "Nothing" and was wrong;
    [ADR-0025](adr/0025-close-the-switch-lan-to-winterfell.md) records the
    close.

[^hicks]: Hicks has the broadest path into management of any VLAN, and since
    2026-09-02 that path is a list of destinations rather than the segment: twelve
    passes sit above a logged *Block access to Winterfell*, everything else from
    50 to 99 is dropped, and the twelve are enumerated in the Hicks notes below. It
    is not the only way into 99 — two host-scoped passes carry ImaginationLAN
    to `10.0.99.20`. Going the other
    way, Hicks reaches ImaginationLAN entire, by a TCP rule of its own and the
    catch-all for the rest — decided, not inherited:
    [ADR-0031](adr/0031-narrow-hicks-to-a-named-list-on-winterfell-and-leave-the-lab-open.md)
    records both halves, and why the lab stays open until the lab exists.
    [ADR-0013](adr/0013-segment-access-as-implemented.md) read the ruleset on
    2026-09-01, the day before the narrowing landed, and describes the wider
    state; it is left as written, per
    [ADR-0001](adr/0001-record-architecture-decisions.md).

Hostnames are thematic rather than functional — `morpheus` is the firewall,
`mjolnir` the UPS, `Saruman` the hypervisor. The Role column is the source of
truth for what a box actually does.

---

## WAN

| Hostname | IP | MAC (OUI) | Device | OS | Location | Role |
| --- | --- | --- | --- | --- | --- | --- |
| morpheus | *(ISP-assigned)* | `02:26:26:xx:xx:xx` | HP ProDesk 600 G4 Mini | FreeBSD 16.0 | Rack U15 | pfSense |

### Notes

- **The WAN is VLAN 2 on `neo`, since 2026-12-18**
  ([ADR-0131](adr/0131-carry-the-wan-through-neos-sfp-cages-at-2-5g.md),
  [#1691](https://github.com/Gerrrt/HomeLab/issues/1691)). Cat6 runs from the
  cable modem[^modem]'s one Ethernet port, a 2.5G port, to a MikroTik S+RJ10 in
  `neo`'s `sfp-sfpplus2`. That port is PVID 2, admits untagged frames only,
  and is an edge port. `neo` carries VLAN 2 tagged to `sfp-sfpplus1` and
  nowhere else, and `morpheus` takes it as `igc0.2` (802.1Q, a c-tag) on the
  2.5G trunk below. Both copper links negotiate 2.5GBASE-T full duplex. The
  WAN's MAC is therefore `igc0`'s, which is why it shares the LAN's
  `02:26:26` prefix. The modem is a Hitron CODA56, owned, since 2026-11-22
  ([#1594](https://github.com/Gerrrt/HomeLab/issues/1594)); it replaced a
  rented Xfinity XB7.
- **VLAN 2 is the internet, and it is on exactly two bridge ports:**
  `sfp-sfpplus2` untagged and `sfp-sfpplus1` tagged. Not the bridge's own
  interface, and no other port. A port given PVID 2, or tagged into VLAN 2,
  gets a public DHCP lease from the ISP around the firewall;
  `SwitchPortVlanChanged` fires on any PVID change.
- **`em0`, the onboard I219, carries nothing and stays in the box,** cable-free
  and unassigned, as the rollback: the modem's cable back into it, WAN
  reassigned to it, and the modem power-cycled
  ([`move-the-wan-onto-neo.md`](runbooks/move-the-wan-onto-neo.md), Rollback
  B). It was the WAN until 2026-12-18 and the cause of the slow-internet
  incidents before that: from time to time it took inbound frames as CRC and
  fragment errors, which a reboot of `morpheus` cleared. `WanReceiveErrors`
  now reads `neo`'s `sfp-sfpplus2` and `morpheus`'s `igc0` instead.
- The modem is a modem only: no router and no Wi-Fi radio. All wireless is
  handled by eero units on tagged VLANs.
- **One inbound pass, and one only** — the WireGuard endpoint decided by
  [ADR-0042](adr/0042-terminate-the-remote-path-on-the-lab-and-route-it.md): a
  UDP `rdr` to the lab jumpbox, terminating on ImaginationLAN and reaching the
  lab only. The endpoint hostname and the listen port are withheld with the WAN
  address ([`security.md`](security.md#what-this-repository-deliberately-does-not-publish)).
  Before it, `morpheus` carried no `rdr` and no inbound WAN pass beyond DHCP
  client replies — the state ADR-0011 measured in 2026-08. **Built
  2026-09-22** ([#442](https://github.com/Gerrrt/HomeLab/issues/442)): the
  `rdr` and its associated WAN pass exist, to `phoenix` at `10.0.30.70`, and
  the dynamic DNS client of
  [ADR-0044](adr/0044-answer-the-endpoint-with-dynamic-dns-from-morpheus.md)
  is bound to this interface — a record in a free provider's zone, kept
  current by `morpheus` itself, on a WAN address measured to be public rather
  than carrier-grade NAT. What the rule admits is one UDP port to one host;
  what arrives through it is a keyed peer or nothing, and how far a peer
  reaches is decided on the ImaginationLAN interface, not here.

[^modem]: [Hitron CODA56](https://us.hitrontech.com/products/consumers/coda56/)
[^ProDesk]: [HP ProDesk 600 G4 Mini](https://www.microcenter.com/product/692358/)

---

## LAN

| Hostname | IP | MAC (OUI) | Device | OS | Location | Role |
| --- | --- | --- | --- | --- | --- | --- |
| morpheus | `10.7.7.1` | `02:26:26:xx:xx:xx` | HP ProDesk 600 G4 Mini | FreeBSD 16.0 | Rack U15 | Firewall |
| neo | `10.7.7.2` | `48:8f:5a:xx:xx:xx` | MikroTik CRS326-24G-2S+RM[^CRS326] | RouterOS 7 | Rack U21 | Switch |

### Notes

- Cat6 from the ProDesk's[^ProDesk] add-on NIC[^adapter] (`igc0`) to a MikroTik S+RJ10
  in the switch's `sfp-sfpplus1`, the trunk, at 2.5GBASE-T full duplex since
  2026-12-18. It carries the LAN, every segment VLAN tagged, and the WAN as
  VLAN 2. Until then the trunk was port 1 (`ether1`) at 1G. `sfp-sfpplus1` was
  given its PVID, frame types and VLAN memberships, and `ether1` was emptied
  and disabled the same day, like the switch's other unused ports.
- **This interface is the way back into the switch, and it stays on purpose.**
  It was built because the MokerLink that was `neo` until 2026-11-05 would not
  bind its UI to a tagged interface. The CRS326 that replaced it would, and the
  LAN is kept anyway, for a different reason: the way an operator locks
  themself out of a RouterOS switch is a bridge VLAN-filtering commit, and an
  untagged link from `igc0` to the trunk port needs no tag to be right on either end.
  It is **not** independent of the bridge: it rides the trunk port's PVID, its
  frame-admission setting and the switch-LAN VLAN's membership, so a commit
  that changes any of those can still cut it. The recovery path that depends
  on none of that is the switch's serial console. [ADR-0041](adr/0041-run-the-crs326-on-routeros-and-keep-neo-and-its-switch-lan.md)
  has the reasoning. Do not remove it because the original reason is gone.
- **`neo.matrix.elysium` resolves to `10.7.7.2`**, so the switch is reached by
  name like everything else — [ADR-0018](adr/0018-name-the-switch-and-leave-its-ui-on-plain-http.md).
  The address stays written down beside it on purpose: the name depends on
  Unbound on `morpheus`, and this is the device you open when `morpheus` is the
  suspect.
- **The UI is HTTPS only**, at `https://10.7.7.2/`. RouterOS's `www-ssl`
  serves a leaf from the estate's CA, and plain `www` is disabled
  ([ADR-0041](adr/0041-run-the-crs326-on-routeros-and-keep-neo-and-its-switch-lan.md)
  decision 3). The leaf is good for 825 days and the switch cannot renew it;
  its expiry is in [`schedule-maintenance.md`](runbooks/schedule-maintenance.md).
  The MokerLink's UI was plain HTTP and could not be anything else, which is
  what ADR-0018 recorded and the swap closed.
- **SNMP is v3 authPriv only**, user `prometheus` (SHA/AES), with the agent
  restricted to `10.0.99.20`. No v2c community is enabled. RouterOS's
  default `public` entry cannot be removed, so it is present and disabled.
- **The RouterOS API is `api-ssl` only, for Home Assistant, in force since
  2026-11-11.**
  [ADR-0111](adr/0111-read-the-switch-from-home-assistant-over-api-ssl.md)
  turned `api-ssl` on at `8729` for Home Assistant on `trinity` alone, with
  the same leaf as the UI, `tls-version=only-1.2` since 2026-11-23, and
  `available-from=10.0.99.40/32`. The user is
  `homeassistant`, in a group with `read,api,test` and nothing else, and it
  is also limited to `10.0.99.40`. Plain `api` is off. The integration
  does not verify the certificate, and ADR-0111 records why that is
  accepted.
  [#1388](https://github.com/Gerrrt/HomeLab/issues/1388) ran
  [`connect-the-switch-to-home-assistant.md`](runbooks/connect-the-switch-to-home-assistant.md).
- **What else is configured on the switch**, so a rebuild knows it was
  deliberate:
  - The switch LAN is internal VLAN 7 on the bridge: untagged on the trunk
    port (`sfp-sfpplus1`) with PVID 7, and
    tagged to the bridge's own interface, which admits tagged frames only. The
    number is arbitrary. Any VID unused elsewhere works, but the trunk port's
    PVID and the management interface must agree.
  - The switch has its own input filter, narrowed on 2026-11-23 to the same
    sources the morpheus rules above admit. It accepts replies and ICMP,
    admin from the address list `mgmt` (`10.7.7.0/24` and desktop-02 at
    `10.0.50.90`), SNMP from `10.0.99.20` and `api-ssl` from `10.0.99.40`,
    and drops the rest. `ssh`, `winbox` and `www-ssl` are available from the
    same two `mgmt` entries, and so is the admin user `gerrrt`. The morpheus
    rules are the outer gate, and this is the inner one. SSH reaches the
    switch only jumped through morpheus, which arrives from `10.7.7.1`. The
    nightly export from `prometheus` jumps as `swjump`, a tunnel-only pfSense
    user whose key may open `10.7.7.2:22` and nothing else
    ([ADR-0150](adr/0150-hold-the-job-key-to-a-forced-command-on-the-firewall-and-off-trinity.md)).
    The operator jumps from Hicks (`ssh -J admin@10.0.99.1 gerrrt@10.7.7.2`).
  - IPv6 is disabled on the switch (`disable-ipv6=yes`), so it has no
    address of either kind, link-local included.
  - Device-mode switches off the RouterOS features a switch never uses,
    since 2026-11-24: socks, fetch, pptp, l2tp, bandwidth-test, sniffer,
    ipsec, romon, proxy, hotspot, smb, email and zerotier. `scheduler`
    stays on for `log-heartbeat`. Changing device-mode takes a press of the
    reset button within five minutes, so it is set at the rack;
    [`swap-the-switch.md`](runbooks/records/swap-the-switch.md) §1.3 has the command.
  - Neighbour discovery (LLDP, CDP, MNDP) and MAC-WinBox are limited to the
    switch-LAN interface; MAC-Telnet is off. MAC-WinBox is how you reach the
    switch by MAC after a reset, as
    [`swap-the-switch.md`](runbooks/records/swap-the-switch.md) does.
  - NTP comes from `10.7.7.1`. The default `admin` user is disabled.
  - The log leaves the switch. Topics `info`, `warning`, `error` and
    `critical` go to syslog-ng on `10.7.7.1:5514` over UDP, from
    `10.7.7.2`, and morpheus relays them to Loki as `host="neo"`. A
    scheduler entry, `log-heartbeat`, logs a line every five minutes so that
    silence means the path broke. The `memory` rules stay.
    [ADR-0127](adr/0127-relay-neos-log-through-morpheus.md) records why, and
    [`ship-firewall-logs.md`](runbooks/ship-firewall-logs.md) §10 is the
    procedure.
  - The configuration leaves the switch too. A user `backup`, in a group
    with `read` and `ssh` and nothing else, limited to `10.7.7.1` and
    logging in by `prometheus`'s key only, is what `make backup-switch`
    runs `/export` as, daily at about 09:45, jumped through morpheus. The
    export is encrypted like the firewall's and copied to `oracle`; it
    leaves out users, certificates and the SNMPv3 passphrases.
    [`swap-the-switch.md`](runbooks/records/swap-the-switch.md) has the restore.
- DHCP disabled.
- **`morpheus` pins fourteen reservations in its ARP table, on every
  segment but Skids and Degens.** An ARP packet that tries to change one of
  them, or that claims one of the firewall's own addresses, is logged by the
  kernel and raises `FirewallAddressClaimed`. Each is a Kea reservation with *Create a
  static ARP table entry* set: `mjolnir`, `prometheus`, `oracle` and
  `trinity` on Winterfell; `laptop-01`, `desktop-01`, `workstation-01`, `workstation-02`,
  `laptop-02` and `desktop-02` on Hicks; `nibelheim`, `hyrule` and `mediatv`
  on CasaBonita; and `shiva`'s iLO on ImaginationLAN. `arp -an` shows 22
  permanent entries, these fourteen and the firewall's own eight interface
  addresses. Read on 2026-11-23 for the audit of 2026-11-13, and again on
  2026-11-30, when `trinity`'s was added. Two have a recorded reason:
  `mediatv`'s, the wake across the VLAN (CasaBonita, below), and `trinity`'s,
  because most of Winterfell's host-scoped passes name its address. The
  cost of the others: a host whose NIC or MAC changes keeps its address in
  DHCP and is still unreachable through the firewall until the reservation's
  MAC is edited, because the pinned entry never ages out. Check this list
  first when a replaced or re-imaged machine answers on its own segment and
  nowhere else.

> [!CAUTION]
> Do not re-enable DHCP on this interface. It races the DHCP servers on every
> tagged interface and takes the whole house offline.

[^adapter]: [Intel I226 2.5 GbE card on an M.2 B+M-key adapter](https://a.co/d/dJ4BD2N) — in the G4's second M.2 slot, `igc0` to FreeBSD. It was labelled "USB NIC adapter" here until 2026-09-09, and the restore runbook and the shopping list had inherited the label. Since 2026-12-18 it carries the WAN as well, as `igc0.2`.
[^CRS326]: [MikroTik CRS326-24G-2S+RM](https://mikrotik.com/product/CRS326-24G-2SplusRM)

---

## Winterfell — VLAN 99 — Management

🔴 **Red** on the rack.

Infrastructure. The only segment that can administer other segments. Hicks
reaches it for management on the named ports listed under
[Hicks](#hicks--vlan-50--trusted), and nothing else; Hicks' other management
paths are the switch's web UI on the switch LAN and ImaginationLAN entire.

| Hostname | IP | MAC (OUI) | Device | OS | Location | Role |
| --- | --- | --- | --- | --- | --- | --- |
| morpheus | `10.0.99.1` | `02:26:26:xx:xx:xx` | HP ProDesk 600 G4 Mini | FreeBSD 16.0 | Rack U15 | Firewall |
| mjolnir | `10.0.99.10` | `28:29:86:xx:xx:xx` | APC Smart-UPS[^UPS] | — | Rack U1–U2 | UPS |
| prometheus | `10.0.99.20` | `00:05:1b:xx:xx:xx` | Apple MacBook Pro (2012)[^MacBookPro] | Ubuntu 26.04 LTS | Rack U10 | **Observability stack** |
| oracle | `10.0.99.30` | `58:8a:5a:xx:xx:xx` | Dell Inspiron 15-3565[^Dell] | Ubuntu 26.04 LTS | Rack U12 | **Wiki**, and the off-host jobs |
| trinity | `10.0.99.40` | `c4:65:16:xx:xx:xx` | HP ProDesk 600 G4 DM | Ubuntu 26.04 LTS | Rack U16 | **Sensitive tier**, and AdGuard, the house's DNS filter |

### Notes

- `prometheus` runs the whole monitoring stack from
  [`stacks/observability`](../stacks/observability) — a 2012 MacBook Pro with
  Ubuntu Server on it, which is exactly the sort of hardware a homelab should be
  built from.
- `ether2` of the main switch (read from its forwarding table on 2026-11-07)
  feeds the MokerLink that was the main switch until 2026-11-05, now at U14
  in place of the 5-port TP-Link TL-SG605, as a plain switch that
  `prometheus` and `oracle` hang off. It draws from a UPS-fed outlet, so on a mains cut the
  two laptops keep their network as well as their batteries
  ([#110](https://github.com/Gerrrt/HomeLab/issues/110)).
- **`mjolnir`'s network card is on `ether5` of the main switch**, untagged
  with PVID 99. This was read from `neo`'s forwarding table on 2026-11-29,
  where the card's MAC is learned on `ether5`, VLAN 99.
- **`trinity` polls the internet on a timer.** Miniflux ([#147](https://github.com/Gerrrt/HomeLab/issues/147)) fetches every
  subscribed feed about once an hour, so a steady trickle of outbound HTTPS
  from `10.0.99.40` on the WAN graphs is that and not something to chase. It
  leaves by Winterfell's existing egress rule, and its fetcher refuses every
  private address, this segment's included ([ADR-0057](adr/0057-add-miniflux-to-the-sensitive-tier-with-its-fetcher-kept-off-winterfell.md)).
  Wealthfolio ([#2059](https://github.com/Gerrrt/HomeLab/issues/2059)) is a second source since
  2026-12-04: price and exchange-rate requests to Yahoo Finance, OpenFIGI,
  Börse Frankfurt and the US Treasury, on its own schedule, by the same
  egress rule. Its custom price providers would reach private addresses,
  so none is created ([ADR-0177](adr/0177-add-wealthfolio-to-the-sensitive-tier-for-investments.md)).
- **The firewall answers on its own addresses to two places, since
  2026-11-23:** its admin UI to Hicks, at `10.0.99.1:443`, and `sshd` to Hicks
  and `prometheus`, at `10.0.99.1:22`. Every interface blocks ssh, http and
  https to *This Firewall (self)*, every address the firewall holds, the WAN's
  included. The blocks sit above everything but three named passes: Hicks'
  *Allow HTTPS to pfSense on its management address* and *Allow SSH to
  Winterfell*, and Winterfell's *Allow SSH to pfSense from prometheus*,
  `10.0.99.20 → 10.0.99.1:22`, for the collectors, the nightly export and
  `make check-firewall`. The key that pass carries runs only a forced command
  of read verbs, and the switch export jumps as a tunnel-only user
  ([ADR-0150](adr/0150-hold-the-job-key-to-a-forced-command-on-the-firewall-and-off-trinity.md)).
  Nothing else on Winterfell reaches either. Until then
  each interface's blocks named only its own address, so every segment
  reached both on the WAN address; the 2026-11-13 audit proved it from
  `prometheus`. `sshd` takes keys only.
  [ADR-0129](adr/0129-close-the-firewalls-own-addresses-and-take-passwords-off-its-ssh.md)
  records the decision, and `docs/firewall-claims.yaml`'s `firewall` entries
  are what `make check-firewall` holds the ruleset to. Since 2026-11-30 those
  entries also cover every other TCP and UDP port (`other`): Degens and Skids
  each reach DHCP, DNS, NTP and ping on their own gateway, `10.0.10.1` and
  `10.0.20.1`, and nothing else of the firewall, by passes above a logged
  *Block everything else to pfSense*. Hicks has the same shape on
  `10.0.50.1`, below its passes to `10.0.99.1`, so its `other` row
  names only the management address, for the resolver and NTP there.
  ImaginationLAN has it too since the same day, with `Saruman`'s NUT pass kept
  above it; its block's source is any, so it covers the WireGuard peers.
  CasaBonita has the same shape since the same evening, with `smaug`'s NUT
  pass above the block. By that evening Skids and Winterfell read `other: []`
  as well; Winterfell's is described in the next note. The switch LAN's has
  read `other: []` since the same day too, so Hicks' is the one row that
  names anything.
- **Winterfell reaches the firewall on named passes only, since
  2026-11-30.** Below the three ssh, http and https blocks and the NUT pair,
  the segment has *Allow DNS to the gateway* (TCP/UDP 53), *Allow NTP to the
  gateway* (UDP 123) and *Allow ping to the gateway* (ICMP echo), all to
  `10.0.99.1`. Next comes one host-scoped pass, *Allow SNMP to pfSense from
  prometheus*, `10.0.99.20 → 10.0.99.1:161/udp`, for the `snmp` job's scrape
  of bsnmpd
  ([ADR-0036](adr/0036-poll-the-ilo-and-the-ups-card-over-snmpv3-and-keep-the-firewall-on-bsnmpd.md)).
  Under those sits a logged *Block everything else to pfSense* to *This
  Firewall (self)*, IPv4+IPv6. Until then the scrape and every other port
  rode *Allow internet*, which also carried the segment to the WAN address.
  pf states sampled every five minutes for an hour before the change showed
  the segment using the firewall for DNS, `prometheus`'s ssh and SNMP,
  `trinity`'s NUT and a ping from the UPS card, and nothing else. No host on
  the segment takes its time from `10.0.99.1`, so the NTP pass is kept for a
  host that does. Winterfell's `other` row in `docs/firewall-claims.yaml` is
  empty.
- **One pass into Skids, in force since 2026-09-28:**
  `10.0.99.40 → 10.0.20.20` on `80,443/tcp` — `trinity`'s Home Assistant to
  `bifrost`, the Hue bridge, and nothing else on 20 — **above** *Block access
  to Skids*, beside the two SNMP passes that already sit above that block.
  It is two rows, one per port. `.20` rather than the `.104` ADR-0035 wrote:
  by build day the bridge had drifted to `.113` and another device held `.104`,
  so the reservation went below the pool instead, where no lease can take it. Read on 2026-09-09: every other device on Skids is reached
  through a vendor's cloud or not at all, so the segment-wide row ADR-0008
  wrote as `99 → 20` narrows to one host on two ports, and a second device
  with a local API is a second row rather than a wider one.
  [ADR-0035](adr/0035-scope-the-99-to-20-rule-to-the-hue-bridge.md) records
  the reading and the reasons. It is created under
  [#404](https://github.com/Gerrrt/HomeLab/issues/404), in the same sitting as
  the reservation that pins `bifrost`, and tested from `trinity` the same day:
  Home Assistant paired, the pass carried 430 packets on 443, and all four #223
  tripwires stayed at 0.
- **Three more rows into Skids, in force since 2026-10-21:** `10.0.99.40 →
  10.0.20.21–.24` (alias `HomePods`) on `5353/udp`, `7000/tcp` and
  `49152–65535/tcp`, above *Block access to Skids*, for Home Assistant's
  control of the HomePods. An outbound NAT on the Skids interface sends that
  traffic as `10.0.20.1`, because the HomePods ignore discovery from another
  subnet. The
  Skids notes and
  [ADR-0099](adr/0099-control-the-homepods-from-home-assistant-and-leave-their-audio-out.md)
  give the reasons.
- **One row into Hicks, Skids and Degens, in force since 2026-11-11:**
  `10.0.99.20 →` alias `eeros` (the eight eero reservations, `10.0.50.11–.13`,
  `10.0.20.11–.13` and `10.0.10.11–.12`) on ICMP `echoreq` only, above the
  *Block access to …* rows. It is for the `blackbox-eero` job, which pings each
  unit every minute so `EeroUnreachable` notices a dead one within about six
  minutes, not the two hours Home Assistant's lease check takes. These are the
  first passes from Winterfell into Hicks or Degens, and they are host- and
  protocol-scoped, so Winterfell's catch-all still reaches no segment.
  [ADR-0112](adr/0112-probe-the-eeros-by-icmp-from-prometheus.md) records the
  decision. It was created under
  [#1228](https://github.com/Gerrrt/HomeLab/issues/1228), and `ping -c3` from
  `prometheus` got an answer from an eero on each of the three segments the
  same day, before the job's targets were enabled.
- **A second row into Hicks, in force since 2026-11-17:** `10.0.99.20 →
  10.0.50.15:9100/tcp`, above the *Block access to …* rows, so `prometheus`
  scrapes `node_exporter` on `heimdall`, the office wall dashboard. It is
  host- and port-scoped like the `eeros` row above, so Winterfell's catch-all
  still reaches no segment.
  [ADR-0119](adr/0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md)
  records the decision, and
  [`build-heimdall.md`](runbooks/build-heimdall.md) §4 created it. `curl` from
  `prometheus` read the exporter the same day.
- **Three rules into CasaBonita for the TV, in force since 2026-10-19:**
  `10.0.99.40 → 10.0.40.40` on `3001/tcp` and `9/udp` (pass) and `3000/tcp`
  (reject), above *Block access to CasaBonita*. They let Home Assistant drive
  and wake `mediatv`, as tested on 2026-10-19 from standby. The CasaBonita notes and
  [ADR-0097](adr/0097-reach-the-lg-tv-from-home-assistant-and-wake-it-across-the-vlan.md)
  give the reasons.
- **One pass into the switch LAN, in force since 2026-11-11:**
  `10.0.99.40 → 10.7.7.2:8729/tcp`, *Allow HA API to LAN Switch*, **above**
  *Block access to the untagged LAN*. It is for Home Assistant's read-only
  view of `neo` over `api-ssl`. It is the second pass from Winterfell into
  the switch LAN, beside SNMP from `10.0.99.20`.
  [ADR-0111](adr/0111-read-the-switch-from-home-assistant-over-api-ssl.md)
  records the reasons, and
  [#1388](https://github.com/Gerrrt/HomeLab/issues/1388) created it with
  [`connect-the-switch-to-home-assistant.md`](runbooks/connect-the-switch-to-home-assistant.md).
- DHCP enabled, with static reservations for everything listed.
- `oracle` runs the Lemmiwinks wiki and its Postgres — it has since 2025-11-12,
  and [ADR-0011](adr/0011-keep-the-wiki-internal.md) depends on it — and holds
  the off-host copies of the firewall export that `make backup-firewall` pushes
  to it, of `neo`'s export that `make backup-switch` pushes, of the weekly volume sets that `make backup` pushes
  ([#535](https://github.com/Gerrrt/HomeLab/issues/535)), of Jellyfin's
  state that `make backup-nas` pulls off `smaug` and pushes on
  ([ADR-0045](adr/0045-pull-jellyfins-state-from-a-snapshot-over-ssh.md)), and
  of `trinity`'s nightly sensitive-tier volume sets and Immich's library
  ([ADR-0064](adr/0064-copy-immichs-library-to-oracle-until-the-off-estate-copy-exists.md)),
  as ciphertext with no key. Its role is the estate's small off-host
  jobs: [ADR-0015](adr/0015-give-oracle-the-off-host-jobs.md). Its NIC
  supports 10/100 only, so that link runs at 100 Mb/s — measured 2026-09-03 —
  and no cable will lift it. `prometheus` links at a gigabit through the same
  switch. Its sshd takes keys only, since 2026-11-23
  ([#1500](https://github.com/Gerrrt/HomeLab/issues/1500)). Nothing deploys
  that, so a rebuilt `oracle` needs the step in
  [`stacks/wiki/README.md`](../stacks/wiki/README.md#the-hosts-ssh-once)
  again. UFW is enabled on `oracle`, but it does not guard the wiki. Docker
  publishes `80` and `443` through its own chains, ahead of UFW's. UFW does
  limit `22` to `prometheus`, `trinity` and Hicks. What keeps the wiki
  internal
  ([ADR-0011](adr/0011-keep-the-wiki-internal.md)) is this firewall's rules
  alone.
- **One pair lets `trinity` reach its own gateway for NUT, and nothing else
  on the segment does, in force since 2026-11-20.** `Allow NUT from trinity`,
  `10.0.99.40 → 10.0.99.1:3493`, sits above `Block NUT to pfSense`,
  Winterfell net → `10.0.99.1:3493`, and both sit with *Block HTTPS to
  pfSense*, above Winterfell's egress rule. They were created by
  [`shut-down-on-the-ups.md`](runbooks/shut-down-on-the-ups.md) §4b.1,
  before §4b.2 added the `10.0.99.1` listener, so that `trinity` can
  subscribe to the firewall's NUT server
  ([ADR-0107](adr/0107-subscribe-trinity-to-the-ups-and-bound-saruman-s-guest-stop.md)).
  The destination is the firewall's address on this segment, so the
  *Reaches* column is unchanged. The block is what keeps `prometheus`,
  `oracle` and the UPS card off the listener. Since 2026-11-30 *Block
  everything else to pfSense* below it would do the same.

[^UPS]: [APC Smart-UPS](https://www.apc.com/us/en/product-range/61913-smart-ups/)
[^MacBookPro]: [Apple MacBook Pro (2012)](https://support.apple.com/en-us/111958)
[^Dell]: [Dell Inspiron 15](https://www.dell.com/support/home/en-us/product-support/product/inspiron-15-3565-laptop)

---

## Hicks — VLAN 50 — Trusted

🟠 **Orange** on the rack.

Personal and work machines. The VLAN with the broadest path into management,
though not the only one — ImaginationLAN has two host-scoped passes to
`10.0.99.20`.

| Hostname | IP | MAC (OUI) | Device | OS | Zone | Role |
| --- | --- | --- | --- | --- | --- | --- |
| morpheus | `10.0.50.1` | `02:26:26:xx:xx:xx` | HP ProDesk 600 G4 Mini | FreeBSD 16.0 | Rack U15 | Firewall |
| eero-trusted-1 | `10.0.50.11` | `9c:57:bc:xx:xx:xx` | eero Pro 6E[^eero] | eeroOS | Main floor | Wi-Fi |
| eero-trusted-2 | `10.0.50.12` | `9c:57:bc:xx:xx:xx` | eero Pro 6E[^eero] | eeroOS | Main floor | Wi-Fi |
| eero-trusted-3 | `10.0.50.13` | `fc:3f:a6:xx:xx:xx` | eero Pro 6E[^eero] | eeroOS | Basement | Wi-Fi |
| desktop-01 | `10.0.50.20` | `04:42:1a:xx:xx:xx` | ASUS ROG Strix X570-E[^Desktop1] | Windows 11 | Main floor | Desktop |
| desktop-02 | `10.0.50.90` | `04:42:1a:xx:xx:xx` | ASUS ROG Crosshair VIII[^Desktop2] | Windows 11 | Basement | Desktop |
| laptop-01 | `10.0.50.10` | `04:ed:33:xx:xx:xx` | HP Pavilion Gaming[^Pavillion] | Windows 11 | Roaming | Laptop |
| laptop-02 | `10.0.50.80` | `4c:ea:41:xx:xx:xx` | Apple MacBook Pro[^MacBook] | macOS 26 | Roaming | Laptop |
| workstation-01 | `10.0.50.69` | `e8:f6:73:xx:xx:xx` | Microsoft Surface Laptop 6[^Surface] | Windows 11 | Roaming | Corporate |
| workstation-02 | `10.0.50.70` | `4c:ea:41:xx:xx:xx` | Microsoft Surface Laptop 6[^Surface] | Windows 11 | Roaming | Corporate |
| mobile-01 | pool | `ce:2a:e8:xx:xx:xx` | Apple iPhone[^iPhone16] | iOS 27 | Roaming | Phone |
| mobile-02 | pool | `fa:cc:aa:xx:xx:xx` | Google Pixel[^Pixel] | Android 17 | Roaming | Phone |
| wearable-01 | `10.0.50.14` | `f6:b8:72:xx:xx:xx` | Apple Watch[^Watch10] | watchOS 27 | Roaming | Watch |
| heimdall | `10.0.50.15` | `88:a2:9e:xx:xx:xx` | Raspberry Pi 5 | Raspberry Pi OS 13 | Office, in the basement | Wall dashboard |
| devbox-linux | `10.0.50.30` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Ubuntu 26.04 LTS | Rack U3 | Offensive dev workstation (Linux), on demand ([ADR-0216](adr/0216-put-the-offensive-dev-vms-on-hicks-not-the-range.md)) |
| devbox-win | `10.0.50.31` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Windows 11 | Rack U3 | Offensive dev workstation (Windows + Visual Studio), on demand ([ADR-0216](adr/0216-put-the-offensive-dev-vms-on-hicks-not-the-range.md)) |

### Notes

- Desktops are wired Cat6. `eero-trusted-1`, in the media room, is wired as
  backhaul on the switch's `ether6`; the other two mesh.
- **The three eeros advertise IPv6 on this segment, and pfSense does not.**
  Measured 2026-11-17: as Thread border routers, they send router
  advertisements with a ULA on-link prefix (hosts SLAAC an address from it), a
  route to their Thread mesh's ULA prefix, and router lifetime 0, so no v6
  default route. None of it reaches `morpheus`
  ([`security.md`](security.md#segmentation);
  [#1554](https://github.com/Gerrrt/HomeLab/issues/1554) holds the decision).
- **The pool is `.100–.200`, and `wearable-01` is a Kea reservation at `.14`,
  below it, since 2026-11-11.** It held `.114` by lease before that. The
  reservation is on the watch's private Wi-Fi address, so it holds only while
  the watch keeps that address *Fixed* rather than *Rotating* for this network.
- **Two KVM guests on `Saruman` sit on this segment, not on ImaginationLAN
  where the rest of its guests live**, since 2026-12-18
  ([ADR-0216](adr/0216-put-the-offensive-dev-vms-on-hicks-not-the-range.md)):
  `devbox-linux` (`.30`) and `devbox-win` (`.31`), the offensive dev
  workstations. They reach the segment through a third bridge on `Saruman`,
  `vmbr2`, carrying untagged VLAN-50 frames over an orange wire from `neo`'s
  `ether8` (a PVID-50 access port) into `Saruman`'s `eno3`. `vmbr2` is a real
  second segment on the host, unlike `vmbr1`, the port-less `fenrir` span
  below — so these two take Kea reservations below the pool like every other
  static. They are on Hicks deliberately: the operator's GitHub credentials
  live on them, and Hicks reaches the range (ImaginationLAN) while the range
  cannot reach Hicks, so a popped target never reaches the dev boxes.
- **Three pool leases the audit of 2026-11-13 could not name were identified on
  2026-11-24.** `.101` was `mobile-02`, which held `.109` when its row was
  written; on 2026-12-01 Kea had it at `.102`, under the hostname `pixel-7`,
  so its row says pool, as `mobile-01`'s does. `.100` is `laptop-02` on Wi-Fi, under a private address, so it
  takes a pool lease while its reservation at `.80` is on the wired MAC.
  `.105` was `desktop-01` on its board's second Ethernet port, whose MAC is one
  above the one its reservation at `.20` named, so it took a pool lease. The
  operator re-pointed the reservation to that port's MAC the same day, and
  `morpheus`'s static ARP entry for `.20` ([LAN](#lan)'s notes) followed; the
  desktop moves to `.20` when its lease renews. `mobile-01` held `.105` when its row was
  written; it was not on the network on 2026-11-24. On 2026-12-01 it held
  `.101`, on a private Wi-Fi address its row now gives; the row had
  `fe:ee:aa`. The owner confirmed it by turning the phone's Wi-Fi off and on
  while `.101` was pinged. iOS can rotate a private address, so the row holds
  only while the phone keeps it *Fixed* for this network.
- **What this segment reaches on Winterfell is a list of destinations, not the
  segment.** Twelve passes sit above a logged *Block access to Winterfell*, and
  everything else from 50 to 99 is dropped. Two of them, to the UPS card, are
  `desktop-02`'s alone; the rest are the segment's:

  | Destination | Ports |
  | --- | --- |
  | `10.0.99.0/24` — the segment | `22/tcp`, ICMP echo |
  | `10.0.99.1` — `morpheus` | `443/tcp` admin UI, `53/tcp+udp` resolver, `123/udp` NTP |
  | `10.0.99.10` — `mjolnir` | `443/tcp` and `22/tcp`, from `desktop-02` (`10.0.50.90`) only, since 2026-11-30. A logged block above the segment's `22` row takes the card out of it for every other Hicks host. Until then both ports were open to the whole segment. `80/tcp` was passed too until 2026-11-23, to a port the card keeps closed |
  | `10.0.99.20` — `prometheus` | `3000/tcp` Grafana, `8443/tcp` speedtest-tracker's UI (since 2026-10-06, [#914](https://github.com/Gerrrt/HomeLab/issues/914)), from the admin workstations only, since 2026-12-10. The row's source is the `Admin_Workstations` alias, not the segment. The owner checked that `desktop-02` still reaches both ports and that a phone on the trusted Wi-Fi times out on both |
  | `10.0.99.30` — `oracle` | `443/tcp` the wiki, served by its Caddy since [#847](https://github.com/Gerrrt/HomeLab/issues/847)'s cutover on 2026-10-07, and `80/tcp`, which only redirects to it ([`stacks/wiki/README.md`](../stacks/wiki/README.md#tls)). 443 had been dropped on 2026-09-30, when nothing listened on it ([#251](https://github.com/Gerrrt/HomeLab/issues/251)) |
  | `10.0.99.40` — `trinity` | `443/tcp` the sensitive tier, since 2026-09-28 |

  **The firewall itself answers Hicks at `10.0.99.1` and nowhere else.** The
  three *Block … to pfSense* rows name *This Firewall (self)* and sit directly
  under the `22` and admin-UI passes, above *Allow Hicks access to
  ImaginationLAN*. That rule passes TCP to all of `10.0.30.0/24`, the lab's
  gateway included, and until 2026-11-23 it was a second way to the UI and
  `sshd` ([ADR-0129](adr/0129-close-the-firewalls-own-addresses-and-take-passwords-off-its-ssh.md)).
  `sshd` takes keys only, so the `22` pass gets a corporate laptop a prompt it
  cannot answer.

  **Every other port of the firewall is closed to Hicks too, since
  2026-11-30**, apart from the gateway's services on `10.0.50.1` and the
  enumerated passes to `10.0.99.1` above. Below the three blocks, *Allow DNS
  to the gateway* (`53/tcp+udp`), *Allow NTP to the gateway* (`123/udp`) and
  *Allow ping to the gateway* (ICMP echo) pass the segment to `10.0.50.1`, and
  a logged *Block everything else to pfSense*, IPv4+IPv6, follows them. A week
  of firewall logs and samples of pf's state table showed Hicks using DNS and
  ping on its gateway and nothing else of the box; NTP is passed with them as
  the gateway's third service, as it is on Degens. Hicks reached nothing on
  the lab's gateway or the WAN address, so neither has a pass. Until then
  Hicks reached its gateway, the lab's gateway and the WAN address on every
  other port. One port gets a reset rather than silence: *Reject DNS over TLS
  to the gateway* answers `853/tcp` on `10.0.50.1` with a reset, just above
  the block, and does not log. Android's automatic Private DNS tries `853` on
  the resolver it is given. Nothing serves `853` on `morpheus`, so the reset
  makes the phone fall back to plain DNS at once, where a dropped SYN would
  make it wait for a timeout first.

  **The source is the segment, not named hosts, with two exceptions.** Every
  pass but the UPS card's is `vlan50 → …`, so any device on Hicks may use it,
  except the corporate laptops (below). This note used to say the opposite —
  "only specific hosts, and only on management ports" — and had the narrowing
  backwards in both halves: it is by destination and port, and by host only
  for the UPS card and the corporate laptops.
- **Corporate laptops reach no management segment, and the firewall enforces
  it since 2026-11-30.** The host alias `WORK_PC` holds both, `10.0.50.69` and
  `10.0.50.70`. Three logged blocks at the top of Hicks' rules stop it from
  reaching Winterfell, the switch LAN and ImaginationLAN, above every pass to
  them. The firewall's own `22`, `80` and `443` were already blocked to all of
  Hicks. So a corporate laptop keeps the internet, the rest of Hicks, DNS and
  NTP from `10.0.50.1`, and the media host's passes on CasaBonita. It no
  longer reaches the wiki, Grafana or `trinity`'s `443`. Until 2026-11-30 this
  was a policy and not a control: `WORK_PC` held `10.0.50.69` alone, no rule
  used it, and `pfctl -t WORK_PC -T show` printed nothing, because pf never
  loads an alias no rule uses. This and the UPS card's scoping are the
  follow-up [ADR-0031](adr/0031-narrow-hicks-to-a-named-list-on-winterfell-and-leave-the-lab-open.md)
  left for when the devices had reservations. Every other pass keeps the whole
  segment as its source.
- **The two corporate machines' model strings are unverified.** The table
  above calls both a Surface Laptop 6 for Business, citing the product page
  rather than the hardware. Until 2026-11-30 `WORK_PC`'s description on
  `morpheus` called `10.0.50.69` a Surface Pro 6, a different machine from a
  different generation; it now reads *Corporate laptops* and names no model. Both strings arrived in a
  bulk restructure with no measurement behind either, and nothing here has read
  a model off either device. Treat both rows as unconfirmed until someone does.
- **Prometheus' and Loki's ingest ports are not on the list above.** `9090` and
  `3100` were reachable from this segment for as long as the catch-all was the
  only rule between them; *Block access to Winterfell* now drops them. They are
  also authenticated since [#182](https://github.com/Gerrrt/HomeLab/issues/182):
  an ingest proxy holds both, and serves a push only to an agent token and a
  query, or Alertmanager's alert list (ADR-0202), only to the reader token,
  over TLS since
  [#764](https://github.com/Gerrrt/HomeLab/issues/764). So the firewall is no
  longer the only thing between a Hicks workstation and the metric and log
  stores.
  `10.0.30.20` keeps its explicit pass for `Saruman`'s Alloy agent, which now
  presents `Saruman`'s own token.
- **ImaginationLAN is reached entire**, on every protocol and port, by
  decision: [ADR-0031](adr/0031-narrow-hicks-to-a-named-list-on-winterfell-and-leave-the-lab-open.md)
  kept it open until the lab build produced the list of what a workstation
  needs there. That list now exists
  ([`build-the-lab-domain.md`](runbooks/build-the-lab-domain.md) §10,
  observed 2026-10-02), and whether to narrow the pass to it is not yet
  decided. The one address on it Hicks does not reach is the lab's
  gateway, `10.0.30.1`, which is the firewall and is closed on every port
  (above). *Allow Hicks access to ImaginationLAN* now sits on **this**
  interface — ADR-0013 found it on the ImaginationLAN interface, where a rule
  can never match traffic that enters on Hicks — and is TCP-only, so the
  catch-all below still carries UDP and ICMP to the lab. Widen it before any
  block for private ranges lands above the catch-all.
- The switch LAN is blocked apart from `10.7.7.2:443`, the switch's own web UI
  (*Allow HTTPS to LAN Switch*; the `:80` pass it replaced was deleted when
  plain `www` went off, #444); the block below that pass is logged. The pass
  names the whole segment, but `neo`'s own input filter admits `www-ssl` only
  from its `mgmt` list, so of the Hicks hosts only `desktop-02` gets an
  answer. Measured by the segmentation proof on 2026-12-07: the Mac at
  `10.0.50.100` was silent, `desktop-02` connected.

[^Desktop1]: [Build 1](https://pcpartpicker.com/b/KXv323)
[^Desktop2]: [Build 2](https://pcpartpicker.com/list/XgZpfd)
[^Surface]: [Microsoft Surface Laptop 6 for Business](https://www.microsoft.com/en-us/surface/business/surface-laptop-6-for-business)
[^MacBook]: [Apple MacBook Pro](https://www.apple.com/macbook-pro/)
[^iPhone16]: [Apple iPhone](https://www.apple.com/iphone/)
[^Watch10]: [Apple Watch Series 10](https://www.apple.com/apple-watch-series-10/)
[^Pavillion]: [HP Pavilion Gaming](https://www.hp.com/us-en/shop/cat/laptops/gaming-laptops)
[^Pixel]: [Google Pixel](https://store.google.com/category/phones)
[^eero]: [eero Pro 6E](https://eero.com/shop/eero-pro-6e)

---

## CasaBonita — VLAN 40 — Media

🟡 **Yellow** on the rack.

Televisions, consoles and the NAS, `smaug`. Internet only.

| Hostname | IP | MAC (OUI) | Device | OS | Zone | Role |
| --- | --- | --- | --- | --- | --- | --- |
| morpheus | `10.0.40.1` | `02:26:26:xx:xx:xx` | HP ProDesk 600 G4 Mini | FreeBSD 16.0 | Rack U15 | Firewall |
| nibelheim | `10.0.40.10` | `78:c8:81:xx:xx:xx` | Sony PlayStation 5[^PS5] | — | Basement | Console |
| hyrule | `10.0.40.20` | `00:05:1b:xx:xx:xx` | Nintendo Switch[^Nintendo] | — | Basement | Console |
| smaug | `10.0.40.30` | `4c:cc:6a:xx:xx:xx` | Lenovo ThinkServer TS150 | TrueNAS 25.10 | Rack U5–U9 | NAS |
| mediatv | `10.0.40.40` | `58:fd:b1:xx:xx:xx` | LG OLED[^OLEDTV] | webOS | Media room | TV |
| streambox | `10.0.40.50` | `f0:46:3b:xx:xx:xx` | Xumo Stream Box[^StreamBox] | entOS | Media room | Streaming |

### Notes

- All wired with Cat6.
- Internet only, no path to any other segment. Smart TVs run unauditable
  firmware with a permanent internet connection and no patch guarantee, so they
  get the same trust level as a guest.
- **Closed to the firewall itself since 2026-11-30**, in the shape Degens got
  the same day. The segment reaches DHCP, DNS, NTP and ping on `10.0.40.1`,
  `smaug` alone reaches NUT there (the pair in the NUT bullet below, moved up
  above the new block), and a logged *Block everything else to pfSense*
  stops every other port on every address the firewall holds, both families.
  The six segment blocks log, a seventh stops the WireGuard peer subnet
  (`Tunnel_Peers`), which the catch-all passed toward `phoenix` until then,
  and the block to the switch LAN is IPv4+IPv6. The #223 tripwire points at
  `CasaBonita_Tripwire`, every internal prefix but this one plus `fc00::/7`,
  in both families. A run of blocked attempts to open a connection toward the
  house raises `MediaAttemptedLateralMovement`. None of it touches the
  inbound passes ADR-0016 decided: they sit on the other segments'
  interfaces, and their replies leave this one on the state they created.
- **`streambox` has a Kea reservation at `.50` since 2026-11-29**, below the
  pool, as ADR-0097 placed the television's at `.40`. Before it, the box held
  a lease that moved: `.101` on 2026-11-11 and `.100` on 2026-11-28. Its MAC
  is learned on `ether16`, VLAN 40. The reservation carries no static ARP
  entry, which only the television needs, for Wake-on-LAN.
- **The NAS is here and addressed since 2026-09-16** — `smaug` at
  `10.0.40.30`, decided by
  [ADR-0016](adr/0016-open-casabonita-inward-and-keep-it-terminal-outward.md)
  and running TrueNAS by
  [ADR-0040](adr/0040-run-truenas-on-smaug-and-keep-the-media-stack-in-this-repository.md)
  ([#413](https://github.com/Gerrrt/HomeLab/issues/413)). Its ZFS mirror
  `erebor` exists since 2026-09-18 and `stacks/media` runs on it since
  2026-09-19, publishing `8096` to this segment. **It does not change the
  *Reaches* column**, and that is the point ADR-0016 made in advance: nothing
  on this segment initiates anywhere, and the rules created that day all let a
  more trusted segment reach **in**. That is the direction this row records,
  and it is the one that is unchanged. **They are counted in the next bullet
  and nowhere else** — this bullet used to count them too, the two drifted
  apart, and this one still said three long after four existed.
- **`smaug` is on `ether17` of the switch**, untagged with PVID 40, read from
  the CRS326's forwarding table on 2026-11-07 (its MAC learned on bridge port
  17, VLAN 40). On the MokerLink it was port 15, which was ImaginationLAN's when
  that map was read on 2026-09-04 and was moved for the install
  ([#481](https://github.com/Gerrrt/HomeLab/issues/481)); the rack move put it
  on a different port. It is
  recorded because a single-NIC host on an access port has its segment decided
  at the switch and nowhere else: put it back on 30 and the address, the
  reservation and every inbound rule are silently pointless.
- **Inbound is no longer nothing, and that is deliberate.** Since 2026-09-16
  Hicks reaches `10.0.40.30` on `443` and `8096`, and `10.0.99.20` reaches it
  on `9100` and `22` — four host-scoped, port-scoped passes above *Block access
  to CasaBonita* on their interfaces. Everything else on every other segment is
  still refused, and the televisions need no rule at all because they share this
  broadcast domain with the server. **Two more are written for the phones on
  Hicks, and both exist.** `Allow 4533 to smaug`, Hicks →
  `10.0.40.30:4533`, for Navidrome's Subsonic apps
  ([#141](https://github.com/Gerrrt/HomeLab/issues/141)), was created on
  2026-09-22 ahead of the service and verified in position from `morpheus`,
  and a Hicks workstation and phone reached Navidrome through it on
  2026-09-30. `Allow 13378 to smaug`, Hicks → `10.0.40.30:13378`, for
  Audiobookshelf
  ([ADR-0050](adr/0050-add-audiobookshelf-to-the-media-tier-behind-a-fifth-hicks-pass.md)),
  was created by §6.5 and reached from a Hicks workstation on 2026-09-29.
  ADR-0050 calls it the fifth; 4533 and 445 were made first, so it is the
  seventh.
  [`build-the-nas.md`](runbooks/build-the-nas.md) §6.5 and §6.6 deploy the
  two services. **One more is for workstations, and it exists.** `Allow SMB to
  smaug`, Hicks → `10.0.40.30:445`, lets a Hicks workstation mount the `media`
  share as `samwise`, a second SMB user kept apart from the televisions'
  `bilbo` ([ADR-0051](adr/0051-let-hicks-workstations-mount-the-media-share-as-a-user-of-their-own.md),
  [#523](https://github.com/Gerrrt/HomeLab/issues/523)). It was created on
  2026-09-23 by `build-the-nas.md` §5, and a Hicks workstation has mounted the
  share through it. With 4533 and 13378, seven exist from Hicks and
  Winterfell. **Two more are from ImaginationLAN, and both exist, which
  makes nine.** `Allow NFS from Saruman to smaug`,
  `10.0.30.20 → 10.0.40.30:2049`, lets the hypervisor mount `erebor/iso` as
  its ISO store for Packer
  ([ADR-0072](adr/0072-put-the-iso-store-on-smaug-over-nfs-to-saruman-alone.md),
  [#446](https://github.com/Gerrrt/HomeLab/issues/446)). It was created on
  2026-10-01 by `build-the-nas.md` §5b, directly above `igc0.30`'s *Block
  access to CasaBonita*. `Saruman` has mounted the share through it, and
  `alexander` is refused. `Allow NFS from golem to smaug`,
  `10.0.30.80 → 10.0.40.30:2049`, carries `golem`'s PBS datastore on
  `erebor/pbs`
  ([ADR-0053](adr/0053-run-pbs-on-saruman-with-its-datastore-on-smaug-over-nfs.md),
  [#485](https://github.com/Gerrrt/HomeLab/issues/485)). It was created on
  2026-10-03 by [`build-the-backup-guest.md`](runbooks/build-the-backup-guest.md)
  §4, directly above the same block. `golem` has mounted the share through
  it, and `alexander` is refused. **A tenth is in force, and no document
  declared it until the audit of `morpheus` on 2026-11-13 found it:** an
  SSH pass on Hicks' interface, `desktop-02` (`10.0.50.90`) →
  `10.0.40.30:22`. It is host-scoped, so `make check-firewall`'s wholesale
  question cannot see it. It stays, by the operator's decision on
  2026-11-23: `desktop-02` is where `smaug` is administered from by hand, as
  the administrator `gerrrt`, and `prometheus`'s own pass carries the
  automation. `gerrrt` logged in by password from 2026-11-13 until
  2026-11-24, when both TrueNAS settings that allowed it (the user's and the
  SSH service's *Password Login Groups*) were cleared; `smaug` now offers
  every user `publickey` alone.
- **One more from Hicks is for ripping discs.**
  `Allow 5800 to smaug`, Hicks → `10.0.40.30:5800`, is for MakeMKV's web GUI,
  the disc ripper that runs on `smaug` only while someone is ripping
  ([ADR-0114](adr/0114-rip-discs-on-smaug-with-makemkv-started-only-to-rip.md)).
  [`build-the-nas.md`](runbooks/build-the-nas.md) §6.11 created it on
  2026-11-28, above *Block access to CasaBonita*.
- **One more from Winterfell is for the Jellyfin probe.**
  `Allow 8096 to smaug`, `10.0.99.20 → 10.0.40.30:8096`, goes above
  *Block access to CasaBonita* on `igc0.99`, and the probe was first answered
  through it on 2026-12-31. Hicks has a rule of the same name
  on its own interface. It lets `prometheus` ask Jellyfin's `/health` each
  minute, which is what its availability objective is measured from
  ([ADR-0240](adr/0240-probe-jellyfin-from-prometheus-through-one-pass.md),
  [#2326](https://github.com/Gerrrt/HomeLab/issues/2326)).
- **One pair lets `smaug` initiate, and only to its own gateway.**
  `Allow NUT from smaug`, `10.0.40.30 → 10.0.40.1:3493`, sits above
  `Block NUT to pfSense`, CasaBonita net → `10.0.40.1:3493`, and both sit
  above *Allow internet* on `igc0.40`, in the shape of the existing *Block SSH
  to pfSense*. They were created on 2026-09-23 by
  [`shut-down-on-the-ups.md`](runbooks/shut-down-on-the-ups.md) §2.3, so that
  TrueNAS's UPS service can subscribe to the firewall's NUT server
  ([ADR-0049](adr/0049-shut-down-on-the-ups-from-a-nut-server-on-the-firewall.md)).
  The destination is the firewall's address on this segment, not another
  segment, so the *Reaches* column is unchanged. The pass narrows rather than
  opens: before it, *Allow internet* already passed the whole segment to that
  address, and the block is what keeps the televisions off the listener.
  **Its internet egress carried TrueNAS Connect until 2026-11-25**, the
  vendor's cloud service, registered on `smaug` since its first boot.
  [ADR-0133](adr/0133-turn-truenas-connect-off-on-smaug.md) turned it off,
  by [`build-the-nas.md`](runbooks/build-the-nas.md) §6.12, and the
  registration is gone. **Two smaller vendor contacts went the same way
  until the same day**, TrueNAS's usage collection and Docker's image-update
  check, when §6.13 turned them off.
- **Three rules from `trinity` to `mediatv`, in force since 2026-10-19:**
  `10.0.99.40 → 10.0.40.40`, passing `3001/tcp` for Home Assistant's LG
  webOS integration and `9/udp` for the magic packet that wakes the TV, and
  **rejecting** `3000/tcp` so the integration falls back to TLS instead of
  sending its pairing key in clear. All three sit above *Block access to
  CasaBonita* on Winterfell's interface. `morpheus` also holds a static ARP
  entry for the TV, on its reservation, so the unicast wake can reach it
  asleep. The entry was added on 2026-10-19. The TV's address is a Kea reservation
  at `.40` since 2026-10-19, below the pool. Before that it held `.100`, the
  pool's first address, by lease.
  [ADR-0097](adr/0097-reach-the-lg-tv-from-home-assistant-and-wake-it-across-the-vlan.md)
  records the reading. They were created under
  [#1218](https://github.com/Gerrrt/HomeLab/issues/1218) and probed from
  `trinity` the same day: `3001` answers TLS 1.2, `3000` is refused at once,
  and Home Assistant paired with every connection on `3001`. The wake
  (`packages/mediatv.yaml`) was deployed the same evening, and it woke the
  TV from standby. A capture in Home Assistant's network namespace showed
  one magic packet to `10.0.40.40:9/udp` per press. With *Quick Start+* on,
  the TV keeps its network up in standby, so that test never needed the
  static ARP entry. A wake with the TV's network fully down has not been
  tried.
- **What answers on `9100` is `node_exporter`**, which makes this one of the two hosts
  in the estate that Prometheus *scrapes* rather than is pushed to, with
  `heimdall` since 2026-11-17
  ([#256](https://github.com/Gerrrt/HomeLab/issues/256),
  [ADR-0016](adr/0016-open-casabonita-inward-and-keep-it-terminal-outward.md)).
  It has answered since 2026-09-19, and the target in
  `prometheus/targets/node.yaml` has been live since the same morning
  ([#522](https://github.com/Gerrrt/HomeLab/pull/522)). Port `22` was inert
  for a different reason — TrueNAS ships SSH disabled — until 2026-09-19,
  when [`build-the-nas.md`](runbooks/build-the-nas.md) §6.2 switched it on
  for the backup pull [ADR-0045](adr/0045-pull-jellyfins-state-from-a-snapshot-over-ssh.md)
  decided: key-only, one read-only user, `frodo`, and the rule already scopes
  it to `10.0.99.20`. The first pull landed on 2026-09-20. A second user, the
  administrator `gerrrt`, reaches it from `desktop-02` through the Hicks pass
  above, key-only since 2026-11-24.

[^OLEDTV]: [LG OLED TV](https://www.lg.com/us/tvs/oled)
[^PS5]: [PlayStation 5](https://www.playstation.com/en-us/ps5/)
[^Nintendo]: [Nintendo Switch](https://www.nintendo.com/us/switch/)
[^StreamBox]: [Xumo Stream Box](https://www.xfinity.com/learn/xumostreambox)

---

## ImaginationLAN — VLAN 30 — Lab

🟢 **Green** on the rack.

Where things get broken on purpose.

| Hostname | IP | MAC (OUI) | Device | OS | Location | Role |
| --- | --- | --- | --- | --- | --- | --- |
| morpheus | `10.0.30.1` | `02:26:26:xx:xx:xx` | HP ProDesk 600 G4 Mini | FreeBSD 16.0 | Rack U15 | Firewall |
| shiva | `10.0.30.10` | `94:57:a5:xx:xx:xx` | HPE iLO 4 (DL360 Gen9 BMC)[^Shiva] | iLO 2.82 | Rack U3 | Out-of-band management |
| Saruman | `10.0.30.20` | `14:02:ec:xx:xx:xx` | HPE ProLiant DL360 Gen9[^Shiva] | Proxmox VE 9 | Rack U3 | Hypervisor |
| gandalf | `10.0.30.30` | `90:2e:16:xx:xx:xx` | Lenovo ThinkCentre M80q | Proxmox VE 9 | Rack U18 | Range hypervisor, always on ([ADR-0125](adr/0125-keep-gandalf-on-and-stop-ragnarok-on-a-timer.md)), and so is its attack VM, a desktop reached over RDP from Hicks ([ADR-0209](adr/0209-keep-ragnarok-on-as-a-desktop-that-reaches-hackthebox.md)). Its Intel AMT, the name `ifrit`, is disabled ([ADR-0106](adr/0106-name-the-range-host-gandalf-and-leave-ifrit-to-its-disabled-amt.md)) |
| fimbulwinter | `10.0.30.31` | `bc:24:11:xx:xx:xx` | KVM guest on `gandalf` | Ubuntu 26.04 LTS | Rack U18 | The range's BloodHound CE, always on, built 2026-12-15 ([ADR-0213](adr/0213-give-the-range-its-own-bloodhound-guest-and-ship-zips-to-it.md), [`build-fimbulwinter.md`](runbooks/build-fimbulwinter.md)) |
| ragnarok | `10.0.30.32` | `bc:24:11:xx:xx:xx` | KVM guest on `gandalf` | Kali Linux Rolling | Rack U18 | Attack VM, a DHCP reservation so `fimbulwinter`'s filter can name it ([ADR-0213](adr/0213-give-the-range-its-own-bloodhound-guest-and-ship-zips-to-it.md)) |
| gjallarhorn | `10.0.30.33` | `bc:24:11:xx:xx:xx` | KVM guest on `gandalf` | Ubuntu 26.04 LTS | Rack U18 | Durable Sliver C2, on demand, dials out over WireGuard to a disposable redirector ([ADR-0214](adr/0214-run-a-durable-sliver-team-server-behind-cloud-redirectors.md), [`build-gjallarhorn.md`](runbooks/build-gjallarhorn.md)) |
| garm | `172.30.30.106` | `bc:24:11:xx:xx:xx` | KVM guest on `gandalf` | Ubuntu 26.04 LTS | Rack U18 | Planned: the Elastic EDR trial server, on `vmbr1` only, for one 30-day campaign then destroyed ([ADR-0250](adr/0250-trial-elastic-defend-on-the-range-for-one-campaign.md), [`trial-an-edr-on-the-range.md`](runbooks/trial-an-edr-on-the-range.md)) |
| alexander | `10.0.30.40` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Ubuntu 26.04 LTS | Rack U3 | Lab observability |
| phoenix | `10.0.30.70` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Ubuntu 26.04 LTS | Rack U3 | Deployment host |
| golem | `10.0.30.80` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Proxmox Backup Server 4 | Rack U3 | Backups (PBS) |
| odin | `10.0.30.60` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Ubuntu 26.04 LTS | Rack U3 | Security tooling (SOC) |
| bahamut | `10.0.30.50` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Windows Server 2025 | Rack U3 | Lab domain controller (PDC) |
| leviathan | `10.0.30.51` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Windows Server 2025 | Rack U3 | Lab domain controller |
| titan | `10.0.30.52` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Windows Server 2025 | Rack U3 | Lab file server |
| ramuh | `10.0.30.53` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Windows Server 2025 | Rack U3 | Lab application server |
| carbuncle | `10.0.30.54` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Windows 11 Pro | Rack U3 | Lab domain endpoint |
| siren | `10.0.30.55` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Windows 11 Pro | Rack U3 | Lab domain endpoint |
| fenrir | `10.0.30.90` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Ubuntu 26.04 LTS | Rack U3 | Zeek sensor |
| eden | `10.0.30.41` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Ubuntu 26.04 LTS | Rack U3 | BloodHound CE (on demand) |
| garuda | `10.0.30.62` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Kali Linux Rolling | Rack U3 | Analyst workstation (Kali Purple, without its SOC) |
| dot-bazzite | `10.0.30.87` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Bazzite 45 (KDE) | Rack U3 | Dotfiles test VM, on demand |
| dot-void | `10.0.30.88` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Void Linux (glibc) | Rack U3 | Dotfiles test VM, on demand |
| dot-freebsd | `10.0.30.89` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | FreeBSD 15.2 | Rack U3 | Dotfiles test VM, on demand |
| dot-debian | `10.0.30.91` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Debian 13 | Rack U3 | Dotfiles test VM, on demand |
| dot-fedora | `10.0.30.92` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Fedora Server 44 | Rack U3 | Dotfiles test VM, on demand |
| dot-opensuse | `10.0.30.93` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | openSUSE Tumbleweed | Rack U3 | Dotfiles test VM, on demand |
| dot-arch | `10.0.30.94` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Arch Linux | Rack U3 | Dotfiles test VM, on demand |
| dot-alpine | `10.0.30.95` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Alpine Linux 3.24, until it is re-cloned | Rack U3 | Dotfiles test VM, on demand |
| dot-gentoo | `10.0.30.96` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Gentoo Linux (systemd) | Rack U3 | Dotfiles test VM, on demand |
| dot-nixos | `10.0.30.97` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | NixOS 26.11 | Rack U3 | Dotfiles test VM, on demand |
| dot-windows | `10.0.30.98` | `bc:24:11:xx:xx:xx` | KVM guest on `Saruman` | Windows 11 Pro (unactivated) | Rack U3 | Dotfiles test VM, on demand |

### Notes

- Reachable from Hicks, from the WireGuard peers through `phoenix`, and from
  `prometheus` for its SNMP poll of `shiva`; outbound internet permitted,
  except for `shiva`.
- **`shiva` reaches nothing off the segment.** A block on `igc0.30` from
  `10.0.30.10` to anything outside `10.0.30.0/24` sits above *Allow
  internet*, since 2026-11-29, and blocked an iLO-initiated connection to
  `1.1.1.1:80` the same day. The iLO takes the segment's gateway by DHCP and
  had the lab's outbound internet until then. Its SNMP replies to the
  monitoring host still pass, because pf state carries them, as it did for the
  return-path rule deleted on 2026-09-09.
- **The block that stops it reaching CasaBonita is *Block access to
  CasaBonita*** on `igc0.30`, one of a run of per-segment blocks (Degens,
  Skids, CasaBonita, Hicks, Winterfell, the untagged LAN) that sit above the
  #223 tripwire and *Allow internet*. All six log, both families, since
  2026-11-30; before that only the untagged LAN's did, so a probe of the
  house from the lab left no line. More than 10 in ten minutes, from the lab
  or the peers, raises `LabAttemptedLateralMovement`. A pass from this segment to `smaug`
  goes directly above it. `Allow NFS from Saruman to smaug` does, since
  2026-10-01 ([ADR-0072](adr/0072-put-the-iso-store-on-smaug-over-nfs-to-saruman-alone.md)),
  and `Allow NFS from golem to smaug` does, since 2026-10-03
  ([ADR-0053](adr/0053-run-pbs-on-saruman-with-its-datastore-on-smaug-over-nfs.md)).
  [`build-the-backup-guest.md`](runbooks/build-the-backup-guest.md) §4
  asked for this block to be named here.
- **`Saruman` reaches its own gateway for NUT, and nothing else on the segment
  does.** `Allow NUT from Saruman`, `10.0.30.20 → 10.0.30.1:3493`, sits above
  `Block NUT to pfSense`, ImaginationLAN net → `10.0.30.1:3493`, both above
  *Allow internet* on `igc0.30`. They were created on 2026-09-23 by
  [`shut-down-on-the-ups.md`](runbooks/shut-down-on-the-ups.md) §2.1–2.2
  ([ADR-0049](adr/0049-shut-down-on-the-ups-from-a-nut-server-on-the-firewall.md))
  with `.110` as the source, and replaced by a `.20` copy when the hypervisor
  moved on 2026-11-07. The block is what covers the lab's guests, the attack
  VM included.
- **The rest of the firewall is closed to the lab, since 2026-11-30.** Below
  the NUT pair, *ImaginationLAN net* passes to *ImaginationLAN address* for
  DNS (TCP/UDP 53), NTP (UDP 123) and ICMP echo, and then *Block everything
  else to pfSense* drops anything else to **This Firewall (self)**, IPv4+IPv6,
  logged. Its source is **any**, so it also covers the WireGuard peers, which
  arrive on this interface from another network and have no pass to the
  gateway at all. Those three and `Saruman`'s NUT are what the lab was
  measured using on the day: Kea hands the segment `10.0.30.1` as its
  resolver, the domain controllers forward to it and take time from it, and
  `Saruman` is the one NUT client. Until then the segment reached every port
  of the gateway and of the WAN address but ssh, http and https. The block
  to the untagged LAN is IPv4+IPv6 since the same change, so nothing on this
  interface falls through the IPv6 catch-all to the switch LAN.
- `shiva` and `Saruman` are the same physical box: `shiva` is the iLO BMC on its
  dedicated port, `Saruman` is the Proxmox install. They are separate addresses
  and separate names, and conflating them is a mistake this document previously
  made.
- `Saruman` runs every row in the table above whose device is "KVM guest on
  `Saruman`". The table is the count, so this note does not repeat it. Several
  of them are described below. `alexander`, built 2026-09-05
  ([#262](https://github.com/Gerrrt/HomeLab/issues/262)), runs
  [`stacks/lab`](../stacks/lab) — the lab's own Prometheus, Loki, Grafana and
  Alloy. **It is a guest and not the hypervisor for a reason**: a compose stack
  is Docker, and Docker would rewrite the iptables of the box whose own
  firewall ADR-0014 relies on — the same fact that put the native `.deb` agent
  on `Saruman` rather than a container
  ([ADR-0020](adr/0020-run-the-lab-stack-in-a-guest-with-its-own-prometheus.md)).
  It gets **no** pass into Winterfell: the rule below is the hypervisor's, and
  ADR-0007's "guests get no such rule" covers this one too. Nothing in that
  stack remote-writes off the segment, so nothing outside the lab sees it — and
  nothing outside the lab can tell it apart from a lab nobody is using
  ([#257](https://github.com/Gerrrt/HomeLab/issues/257)).
- `carbuncle` and `siren` are [ADR-0029](adr/0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md)'s
  two endpoints. They were built and activated, reported 2026-09-26, and are
  joined to `ad.matrix.elysium`, which `bahamut`, `leviathan`, `titan` and
  `ramuh` serve. Those four were built by hand on 2026-09-24 and 2026-09-25
  ([#414](https://github.com/Gerrrt/HomeLab/issues/414)), and all six were
  rebuilt from the templates on 2026-10-07
  ([`build-the-lab-domain.md`](runbooks/build-the-lab-domain.md),
  [#448](https://github.com/Gerrrt/HomeLab/issues/448)), and again on
  2026-12-09 in the first Phoenix drill
  ([`run-the-phoenix-drill.md`](runbooks/run-the-phoenix-drill.md)). The four
  that are not DCs hold DHCP reservations, read from `morpheus`'s
  `config.xml` on 2026-09-26; the two DCs, `bahamut` and `leviathan`, set
  their addresses statically inside Windows (`roles/base`). They run per session, so an absence from the
  segment is normal.
- **DNS on this segment has two answers, by decision.** The six domain members
  resolve at the two DCs, `bahamut` and `leviathan`, which are authoritative
  for `ad.matrix.elysium` and forward everything else to `10.0.30.1`.
  Everything else on the segment (`alexander`, `odin`, `phoenix`, `fenrir`,
  `Saruman`) still resolves at the gateway, as ADR-0010 has it. There is **no
  domain override for the AD zone on Unbound**, and that is deliberate
  ([ADR-0029](adr/0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md)).
  An override would put a nameserver on the attackers' segment into the house
  resolver's path. So an AD name that resolves from `alexander` is a design
  regression, not a fix.
- `10.0.30.58` and VMID 158 are reserved for `zodiark`, the one domain controller
  of a second forest, `ivalice.internal`
  ([ADR-0249](adr/0249-build-the-second-forest-as-one-dc-with-the-trust-as-a-switch.md)),
  which is declared in `tofu/` and not built yet
  ([`build-the-second-forest.md`](runbooks/build-the-second-forest.md)). It will
  be a static set inside Windows, with a reservation for its first boot, as
  `bahamut` and `leviathan` have. It resolves at itself and forwards to
  `10.0.30.1`. Each forest forwards the other's zone only while the trust between
  them is switched on, and Unbound has an override for neither.
- `10.0.30.61` and VMID 161 are reserved for `diabolos`, the disposable
  investigation guest of
  [ADR-0071](adr/0071-run-disposable-investigations-on-a-guest-that-is-destroyed.md)
  ([#438](https://github.com/Gerrrt/HomeLab/issues/438)). It is not in the table
  above because most of the time it does not exist: it is built for one
  investigation and destroyed at the end of it
  ([`run-a-scratch-investigation.md`](runbooks/run-a-scratch-investigation.md)).
  `.61` breaks the decade spacing on purpose, since every `.x0` from `.10` to
  `.90` is taken or reserved, and sits in `odin`'s decade because it runs
  `odin`'s stack. While it exists it is a static below the DHCP pool, like
  `odin`, and it gets no firewall rule the segment does not already have.
- `garuda` is at `10.0.30.62`, VMID 162, Defense's analyst workstation of
  [ADR-0091](adr/0091-put-a-kali-purple-analyst-workstation-on-saruman.md),
  **built 2026-10-10** as a full clone of template 910
  ([#921](https://github.com/Gerrrt/HomeLab/issues/921),
  [`build-the-analyst-workstation.md`](runbooks/build-the-analyst-workstation.md)).
  It is off-decade for `diabolos`'s reason, in `odin`'s decade beside the SOC it
  works from. It is a Kea reservation by the MAC `tofu/` pins,
  always on and not tagged `on-demand`. It is not a lab-domain member, so it
  resolves at `10.0.30.1`. It needs no rule of its own: Hicks reaches its
  console through `Saruman` and its desktop over RDP, which a table on
  `garuda` keeps from the rest of the segment
  ([ADR-0234](adr/0234-reach-garuda-over-rdp-from-hicks.md)), its Alloy pushes to `alexander` within the
  segment, its Wazuh agent and Velociraptor client report to `odin` within
  the segment
  ([ADR-0092](adr/0092-enrol-garuda-in-odins-soc-with-debian-packages-staged-on-odin.md)),
  and it reaches the internet for packages. OpenVAS scans the lab domain's six,
  `.50`–`.55`, from here and nothing else: while a scan runs, the scanner runs
  in a network namespace whose only interface to the segment is a macvlan at
  **`10.0.30.63`**, filtered by an nftables `netdev` egress rule that drops
  every frame — IP, ARP or raw — to any other address, ARP replies included:
  the macvlan answers for `.63` only to the six
  ([ADR-0093](adr/0093-run-openvas-on-garuda-on-demand-scoped-to-the-domain-by-nftables.md)).
  `.63` is below the DHCP pool and set statically, so morpheus needs no
  reservation; it answers ARP only while a scan is up. A scan that reached
  another segment would be a `LabSegmentReachedInternalNetwork`, which is never
  silenced for a scan.
- `10.0.30.91`–`.98`, VMIDs 191–198, are the dotfiles test VMs of
  [ADR-0090](adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md)
  ([#920](https://github.com/Gerrrt/HomeLab/issues/920),
  [`test-the-dotfiles-layers.md`](runbooks/test-the-dotfiles-layers.md)), one
  per dotfiles OS layer: `.91` `dot-debian`, `.92` `dot-fedora`, `.93`
  `dot-opensuse`, `.94` `dot-arch`, `.95` `dot-alpine`, `.96` `dot-gentoo`,
  `.97` `dot-nixos`, `.98` `dot-windows`. `.91`, `.92` and `.98` were built
  on 2026-10-08 and `.93`–`.97` on 2026-10-09, and are in the table above.
  `.97` was re-cloned with NixOS 26.11 on 2026-12-31.
  `dot-alpine` runs Alpine Linux 3.24 (3.24.2, read 2026-12-30). Its template,
  907 (`tpl-alpine`), was rebuilt with Alpine 3.25 on 2026-12-22, and a full
  clone does not follow its template, so the guest stays on 3.24 until 195 is
  re-cloned ([`test-the-dotfiles-layers.md`](runbooks/test-the-dotfiles-layers.md)
  §5).
  They are off-decade for `diabolos`'s reason,
  in `fenrir`'s decade because it is the one with eight free addresses. Each
  is a Kea reservation by the MAC `tofu/` pins. They are off
  between runs and tagged `on-demand`, and are not lab-domain members, so
  they resolve at `10.0.30.1`. They need no rule of their own: a run reaches
  the internet for packages and `git clone`, and `phoenix` reaches them
  within the segment.
- `10.0.30.87`–`.89`, VMIDs 187–189, are three more dotfiles test VMs, in the
  table above: `.87` `dot-bazzite`, `.88` `dot-void`, `.89` `dot-freebsd`.
  They were made by hand on 2026-12-31 and are not in `tofu/`. Each has a
  `clean` and a `ready` snapshot and is tagged `on-demand`, like
  `.91`–`.98`. Unlike those, they have **no Kea reservation** (read from the
  firewall 2027-01-01): each address is set in the guest, below the DHCP
  pool. No backup job selects them.
- `10.0.30.99` is held only while template 907, 908 or 909 builds: those
  builds (`packer/alpine.pkr.hcl`, `packer/gentoo.pkr.hcl`,
  `packer/nixos.pkr.hcl`) give their machine this fixed address, because
  neither the cloud images nor the NixOS ISO carry a guest agent to report a
  DHCP one. It is otherwise unused. Give it to nothing else, or those
  builds collide with it (#920 phase 3).
- `dotgibson`, VMID 199 on `Saruman`, boots the dotgibson live ISO to test it.
  The image comes from
  [`dotfiles-Debian`](https://github.com/dotgibson/dotfiles-Debian), and the
  guest's CD is changed for each new one. It is run by hand and is not in
  `tofu/guests.tf`: the module there only clones templates. It is not in the
  table above because no address is recorded for it. It has no guest agent to
  report one, and nothing had been written to its disk when it was read on
  2026-12-30. Its VMID suggests `10.0.30.99`, which it must not have, for the
  reason above. Tag it `on-demand` whenever it is made
  (`qm set 199 --tags on-demand`, as root on `Saruman`), or
  `HypervisorGuestStopped` fires once it has been off for an hour. It holds
  nothing worth a backup.
- `eden` is at `10.0.30.41`, VMID 141, the BloodHound CE server of
  [ADR-0081](adr/0081-run-bloodhound-ce-on-a-saruman-guest.md), **built
  2026-10-07** as a full clone of template 901
  ([#451](https://github.com/Gerrrt/HomeLab/issues/451),
  [`build-the-bloodhound-guest.md`](runbooks/build-the-bloodhound-guest.md)).
  It is off-decade for `diabolos`'s reason: every `.x0` is taken. It sits in
  `alexander`'s decade, beside the other lab guest that serves a UI to a human.
  It is off between sessions and tagged `on-demand`, so an absence from the
  segment is normal. Every path it needs is already open:
  - a collector on the domain uploads to it within the segment;
  - Hicks reaches its UI on `8443` over the existing rule;
  - its Alloy pushes to `alexander`.

  So it adds no firewall rule. It resolves at the gateway like `alexander`. It
  reads nothing from AD's DNS, because the collector does the domain's
  lookups and uploads the result.
- `odin` is at `10.0.30.60` — a static below `.100`, continuing the decade
  spacing — for [`stacks/soc`](../stacks/soc): Wazuh and Velociraptor, the
  security half of ADR-0007, placed there by
  [ADR-0030](adr/0030-give-the-security-tooling-its-own-guest-and-its-own-stack.md).
  Built 2026-09-27 ([`build-the-soc-guest.md`](runbooks/build-the-soc-guest.md));
  its stack runs and its Velociraptor metrics are scraped by `alexander`. Its
  Alloy pushes to `alexander` and not to Winterfell — "guests get no such rule"
  covers it — and ADR-0029's six machines enrol to it as agents by GPO, the
  step that closes [#266](https://github.com/Gerrrt/HomeLab/issues/266) and
  [#267](https://github.com/Gerrrt/HomeLab/issues/267). Every path it needs is
  intra-segment, so it adds no firewall rule. The same fact cuts the other
  way: no firewall stands between it and the rest of the lab either. So its
  two web UIs, the Wazuh dashboard on `443` and Velociraptor on `8889`, are
  published by its Caddy, which answers Hicks only
  ([#1139](https://github.com/Gerrrt/HomeLab/issues/1139)).
- A third guest, `phoenix`, is at `10.0.30.70` — the next decade — as
  the deployment host: the Proxmox API token, the SSH key and the checkout
  that the Packer, OpenTofu and Ansible work after
  [#436](https://github.com/Gerrrt/HomeLab/issues/436) runs from, placed by
  [ADR-0043](adr/0043-keep-the-ca-on-prometheus-and-build-phoenix-as-the-deployment-host.md)
  and built 2026-09-20 by
  [`build-the-jumpbox.md`](runbooks/build-the-jumpbox.md). It runs no stack
  and holds no key that signs anything — the estate's CA stays on
  `prometheus`, and that ADR says why. It is also where
  [ADR-0042](adr/0042-terminate-the-remote-path-on-the-lab-and-route-it.md)'s
  WireGuard tunnel terminates, built 2026-09-22
  ([#442](https://github.com/Gerrrt/HomeLab/issues/442)); the peers reach the
  lab through it and nothing else. Its inbound policy is
  [ADR-0117](adr/0117-give-phoenix-a-key-only-sshd-and-a-default-deny-inbound-policy.md)'s,
  applied 2026-11-19 ([#1496](https://github.com/Gerrrt/HomeLab/issues/1496)):
  `ufw` is default-deny, with `22` admitting Hicks and the peers and nothing
  else on this segment, the tunnel's port open, and `8800` open to the segment
  only while a Debian or Kali template builds. Its Alloy pushes to
  `alexander` and
  not to Winterfell, and it gets no pass out of this segment: a rule from it
  into 99 would make it the bastion ADR-0002 and ADR-0012 declined. Everything
  it adds on `morpheus` belongs to the tunnel and nothing else: a gateway and a
  static route for `172.31.0.0/24` toward `10.0.30.70`, the one WAN `rdr`
  above, and on this interface the `Tunnel_Peers` alias with six logged IPv4
  blocks, one per house segment, and one tripwire — the peers' copy of the
  segment's own rules. Nothing from it into another segment. What it adds on `Saruman` is
  one line in the hypervisor's own firewall admitting `10.0.30.70` to `8006`,
  which
  `firewall-claims.yaml` cannot see because it lives in `/etc/pve` and not in
  pf. That line is written, and the firewall it sits in was turned on the same
  day it was found off: `phoenix`'s build on 2026-09-20 discovered `Saruman`'s
  Proxmox firewall disabled with ADR-0014's rules never applied, and
  [#566](https://github.com/Gerrrt/HomeLab/issues/566) closed it that day with
  all four rules, verified from `morpheus`. **Enabling it was not sufficient on
  its own, which is the part worth carrying:** Proxmox builds a `management`
  address set out of the node's own subnet, so `10.0.30.0/24` reached the API,
  SSH, VNC, the SPICE proxy and the migration range through a rule nobody
  wrote, underneath a `DROP` policy that looked closed. The `local_network`
  alias is pinned to `10.0.30.20` so that the four rules above are the only
  way in. Hicks reaches `8006`, `8007` and `22`; `phoenix` reaches `8006`;
  nothing else on this segment reaches the hypervisor at all.
- `fenrir` is at `10.0.30.90`, the next free decade, built 2026-09-30 as the
  Zeek sensor of
  [ADR-0068](adr/0068-mirror-the-lab-bridge-to-zeek-with-tc-not-open-vswitch.md)
  ([#437](https://github.com/Gerrrt/HomeLab/issues/437),
  [`build-the-sensor-guest.md`](runbooks/build-the-sensor-guest.md)). It has a
  second NIC with no address, alone on a bridge `vmbr1` on `Saruman` that has
  no physical port, no address and no VLAN awareness. That bridge carries only
  the copies of `vmbr0`'s traffic the hypervisor's `tc` mirror sends it, so it
  is not a second segment and needs no row in this document's tables. Every
  path `fenrir` needs is intra-segment — its Alloy pushes to `alexander` — so
  it adds no firewall rule.
- `Saruman` and `gandalf` are the two hosts on this segment with a path into
  Winterfell. `Saruman` runs an Alloy agent: a single pass,
  `10.0.30.20 → 10.0.99.20` on 9090 and 3100 TCP, unlogged and above the
  ADR-0014 tripwire. The hypervisor's own telemetry
  only; guests get no such rule (ADR-0007, as amended by #88). Past the rule,
  the ingest proxy wants `Saruman`'s agent token (#182), so the pass lets the
  host try and the token is what gets it served. The push is TLS under the
  estate CA (#764), so the token is not readable at the firewall that forwards
  it. `gandalf`, the range hypervisor, is the second: its agent is
  metrics-only, so its pass, `Allow metrics from gandalf`, is
  `10.0.30.30 → 10.0.99.20` on 9090 alone, in force since 2026-11-23. The
  ingest proxy wants its own agent token
  ([ADR-0126](adr/0126-monitor-gandalf-now-that-it-stays-on.md),
  [#1651](https://github.com/Gerrrt/HomeLab/issues/1651)).
- **`Saruman` is at `.20`, below the pool, like every other static.** Until
  2026-11-07 it was at `.110`, the one fixed address in the estate inside a
  DHCP pool (ImaginationLAN's runs `.100–.200`). Only Kea's
  reservation kept that address from being leased to another device, and only
  because Kea consults reservations on every allocation. ISC dhcpd, whose
  binaries are still on the box, would not have. The move, in
  [`build-the-playground.md`](runbooks/build-the-playground.md) §3
  ([#421](https://github.com/Gerrrt/HomeLab/issues/421)), took that dependency
  away before the attack VM starts taking leases from the same pool.
- A second hypervisor, `gandalf`, carries the attack tooling and the
  deliberately-vulnerable targets. It is installed (Proxmox VE 9,
  2026-11-07). Its guests are the attack VM `ragnarok` (VMID 130, first made
  2026-11-09, rebuilt 2026-12-11), `fimbulwinter` (131) and `gjallarhorn`
  (132), both described below, and the targets on `vmbr1`: three hand-built Linux targets,
  VMIDs 100–102 at `172.30.30.100`–`.102` (made 2026-11-10), a working list
  kept in [`build-the-playground.md`](runbooks/build-the-playground.md) §6, and
  the two Defender-on Windows targets `grendel` (103, Windows 11 Pro) and
  `fafnir` (104, Server 2025) at `172.30.30.103`–`.104`, declared in
  [`tofu/`](../tofu/README.md) and built by
  [`build-the-range-targets.md`](runbooks/build-the-range-targets.md) with
  Microsoft Defender left on
  ([ADR-0215](adr/0215-add-defender-on-windows-targets-on-gandalfs-no-egress-bridge.md)).
  A sixth target, `nidhogg` (105) at `172.30.30.105`, is OWASP crAPI with Juice
  Shop beside it. It is declared in `tofu/` and not built yet
  ([`build-nidhogg.md`](runbooks/build-nidhogg.md)). A further `vmbr1` guest is
  planned but is not a target: `garm` (106) at `172.30.30.106`, an Elastic
  Defend server for one 30-day EDR trial, built and destroyed by
  [`trial-an-edr-on-the-range.md`](runbooks/trial-an-edr-on-the-range.md)
  ([ADR-0250](adr/0250-trial-elastic-defend-on-the-range-for-one-campaign.md)).
  `gandalf` sits on this segment single-homed, on
  `neo`'s untagged `ether20`, at `10.0.30.30`: a static below `.100`, with a
  reservation. Its Intel AMT, which would be the name `ifrit`, is disabled
  ([ADR-0106](adr/0106-name-the-range-host-gandalf-and-leave-ifrit-to-its-disabled-amt.md)).
  The targets live on a bridge inside it with no physical port, on
  a subnet `morpheus` does not route, so they have no path anywhere. Egress
  from this segment stays open by decision, not omission —
  [ADR-0014](adr/0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md).
  That bridge is `172.30.30.0/24` and nothing on it has a default route, per
  [ADR-0017](adr/0017-buy-ifrit-for-iops-and-keep-the-range-disposable.md); it
  is the third private block in the house and the only one that is not routed
  anywhere, which is what makes a `172.30.30.x` source in a firewall block a
  leak reporting itself. The attack VM holds `172.30.30.10`
  on the bridge and, on this segment, a DHCP reservation at `10.0.30.32`,
  below the pool.
  [ADR-0213](adr/0213-give-the-range-its-own-bloodhound-guest-and-ship-zips-to-it.md)
  gives it that so `fimbulwinter`'s filter can name it, and adds
  `fimbulwinter` at `10.0.30.31`, the range's own BloodHound CE, on VLAN 30
  only. Both are in place since 2026-12-15:
  [`build-fimbulwinter.md`](runbooks/build-fimbulwinter.md) built them. It
  stays on, and its own filter passes outbound `80`/`443`, `1337/udp` and
  HackTheBox's VPN through `tun0`, and RDP in from Hicks alone
  ([ADR-0209](adr/0209-keep-ragnarok-on-as-a-desktop-that-reaches-hackthebox.md)).
  The build is [`build-the-playground.md`](runbooks/build-the-playground.md).
  A third range guest, `gjallarhorn` (VMID 132) at `10.0.30.33`, is the durable
  Sliver team server ([ADR-0214](adr/0214-run-a-durable-sliver-team-server-behind-cloud-redirectors.md),
  [`build-gjallarhorn.md`](runbooks/build-gjallarhorn.md)): on VLAN 30 only, not
  on `vmbr1`, on demand rather than always on. For an exercise it brings
  up an outbound WireGuard tunnel to a disposable cloud redirector over this
  segment's already-open egress, so implants reach the redirector's public
  `:443` and no inbound hole opens on the house. That tunnel is the one
  sanctioned off-estate C2 path, outbound only, and runs the opposite direction
  to the remote-access path below, which it should not be confused with. It is
  not configured as of 2026-12-30: Sliver runs, but there is no `wg-c2.conf`.

- **The WireGuard peers live on `172.31.0.0/24`, and it is routed rather than
  translated**
  ([ADR-0042](adr/0042-terminate-the-remote-path-on-the-lab-and-route-it.md);
  built 2026-09-22, [#442](https://github.com/Gerrrt/HomeLab/issues/442), one
  peer, pinned to a `/32`).
  `morpheus` carries one static route for it toward the jumpbox, so a peer's
  own address is what arrives on this interface and what a firewall log
  carries — which is what lets a rule name a peer and an alert say which one.
  The blocks and the tripwire on this interface are therefore doubled: one set
  sourced from the segment, one from the peers. It is the fourth private block
  in the house and the second that is not a VLAN. **The lab reaches the peers
  through the firewall, not past it.** `alexander`, checked that day, has no
  route for `172.31.0.0/24` but its default gateway, so its packet to a peer
  arrives on `igc0.30`, passes *Allow internet* and goes back out the same
  interface to `phoenix`: a hairpin, recorded 2026-11-30 and left as it is.
  That is why `Lab_Tripwire` and `LabSegmentReachedInternalNetwork` leave the
  peer subnet out as a destination, where Degens' tripwire names it. **`172.30.` is `gandalf`'s
  range bridge; `172.31.` is the tunnel** — they mean opposite things in a log
  line, and the second octet is the only thing that distinguishes them.

> [!NOTE]
> `10.0.30.10` is the iLO BMC, not the hypervisor, and it is what
> `stacks/observability/prometheus/targets/snmp.yaml` polls — the `hypervisor-bmc`
> role label there is accurate. The BMC takes its address by DHCP, so it is held
> by a reservation on pfSense; without one, a new lease would silently break the
> SNMP target, which hard-codes the address.

[^Shiva]: [HPE ProLiant DL360 Gen9](https://buy.hpe.com/us/en/servers/rack-servers/proliant-dl300-servers/proliant-dl360-server/p/1010026922)

---

## Skids — VLAN 20 — IoT

🔵 **Blue** on the rack.

Everything with a cloud dependency and no patch story. The largest segment and
the least trusted.

| Hostname | IP | MAC (OUI) | Device | OS | Zone | Role |
| --- | --- | --- | --- | --- | --- | --- |
| morpheus | `10.0.20.1` | `02:26:26:xx:xx:xx` | HP ProDesk 600 G4 Mini | FreeBSD 16.0 | Rack U15 | Firewall |
| eero-iot-1 | `10.0.20.11` | `fc:3f:a6:xx:xx:xx` | eero Pro 6E | eeroOS | Main floor | Wi-Fi mesh |
| eero-iot-2 | `10.0.20.12` | `9c:57:bc:xx:xx:xx` | eero Pro 6E | eeroOS | Basement | Wi-Fi mesh |
| eero-iot-3 | `10.0.20.13` | `fc:3f:a6:xx:xx:xx` | eero Pro 6E | eeroOS | Main floor | Wi-Fi mesh |
| bifrost | `10.0.20.20` | `ec:b5:fa:xx:xx:xx` | Philips Hue Bridge[^Huebridge] | — | Main floor | Lighting |
| speaker-01…04 | `10.0.20.21`–`.24` | `d4:90:9c:xx:xx:xx`, `94:ea:32:xx:xx:xx`, `f4:34:f0:xx:xx:xx` | Apple HomePod[^homepod] | audioOS | Various | Assistant |
| assistant-01…05 | pool | `74:d4:23:xx:xx:xx`, `58:a8:e8:xx:xx:xx`, `1c:fe:2b:xx:xx:xx`, `4c:ef:c0:xx:xx:xx`, `68:b6:91:xx:xx:xx` | Amazon Echo[^echo] | FireOS | Various | Assistant |
| camera-01…09 | pool | `10:08:2c:xx:xx:xx`, `b4:bc:7c:xx:xx:xx`, `3c:e1:a1:xx:xx:xx`, `54:e0:19:xx:xx:xx`, `5c:47:5e:xx:xx:xx`, `18:7f:88:xx:xx:xx` | Ring cameras, floodlights, doorbell[^floodlight] [^doorbell] [^camera] | — | Interior & exterior | Camera |
| alarm-hub | pool | `2c:6b:7d:xx:xx:xx` | Ring Alarm Base Station[^basestation] | — | Main floor | Hub |
| monitor-01…02 | pool | `a4:97:5c:xx:xx:xx` | VTech camera and tablet[^Monitor] | — | Main floor | Baby monitor |
| appliance-01 | pool | `c0:49:ef:xx:xx:xx` | Litter-Robot 4[^litterrobot] | — | Utility | Appliance |
| appliance-02 | pool | `50:8b:b9:xx:xx:xx` | Tuya white-noise machine[^Whitenoise] | — | Main floor | Appliance |
| appliance-03 | pool | `00:d0:2d:xx:xx:xx` | Honeywell THM6000R RedLINK internet gateway, for the thermostat; wired to an eero's port | — | Bedroom | Appliance |

### Notes

- Wireless, apart from `appliance-03`, wired to an eero's port, and
  `bifrost`, the Hue bridge, which has no Wi-Fi. `eero-iot-1`, in the bedroom, is wired as backhaul on the
  switch's `ether21`; the other two mesh.
- Internet only. No device here can initiate a connection to any other segment,
  which is the entire reason this VLAN exists. A camera or a $20 Tuya device
  with a hardcoded credential is a foothold, not a light switch.
- On `morpheus` since 2026-11-30, the shape Degens took the same day: the six
  segment blocks log, a seventh blocks the WireGuard peer subnet
  (`Tunnel_Peers`), which the catch-all passed toward `phoenix` until then,
  and the block to the switch LAN is IPv4+IPv6. Above them the segment reaches
  DNS, NTP and ping on `10.0.20.1` and a logged block takes everything else to
  the firewall's own addresses, the WAN address included. The one exception to
  the logging is the Ring cameras' bursts of UDP to the gateway, dropped by an
  unlogged block just above it since 04:18 UTC on 1 December, because nothing
  serves them and they were 14,017 lines an hour. Kea hands out
  `10.0.20.1` as the segment's DNS server and no NTP server. The #223 tripwire
  points at `Skids_Tripwire`, every internal prefix but this one plus
  `fc00::/7`, in both families. A blocked probe of the house raises
  `IoTAttemptedLateralMovement`.
- **Inbound, one exception, in force since 2026-09-28.** `trinity`'s Home
  Assistant reaches `bifrost` on `80,443/tcp` — the Hue bridge's local API,
  the only one on this segment; everything else here is reached through its
  vendor's cloud or not at all
  ([ADR-0035](adr/0035-scope-the-99-to-20-rule-to-the-hue-bridge.md)). The
  rule sits on Winterfell's interface, so nothing here changes: the blocks
  above, the [#223](https://github.com/Gerrrt/HomeLab/issues/223) tripwire and
  the egress rule stay as they are, and the tripwire's counter — zero — is
  the test that the return traffic rides state and never reaches them. Skids
  stays terminal outbound. It is no longer terminal inbound, for `trinity`
  alone: to the Hue bridge on two ports since 2026-09-28, and to the HomePods
  on ADR-0099's three rows since 2026-10-21. Home Assistant
  has been connected to all four HomePods over them since 2026-12-31.
- **Eight addresses here are reserved, all below the `.100–.200` pool:**
  `bifrost` at `10.0.20.20` since 2026-09-28, the three eeros at
  `.11`–`.13` since 2026-10-20
  ([#1228](https://github.com/Gerrrt/HomeLab/issues/1228)), three
  HomePods at `.21`–`.23` since 2026-10-21
  ([#1226](https://github.com/Gerrrt/HomeLab/issues/1226)), and the fourth
  HomePod's reservation at `.24`, which the audit of 2026-11-13 found. Every other
  device above sits inside the pool by lease, so since 2026-12-04 its row says
  pool and gives no address, as `mobile-01`'s does. That day's
  `network-inventory` run found five of the addresses then listed answering
  with another row's prefix. The build proved why the rule's destination could
  not be one of those: between 2026-09-09 and 2026-09-28 the bridge moved from `.104` to
  `.113`, and `.104` went to another device.
- **Three more rows from `trinity`, in force since 2026-10-21:** `10.0.99.40 →
  10.0.20.21–.24` on `5353/udp`, `7000/tcp` and `49152–65535/tcp`, so Home
  Assistant can control the HomePods (play, pause, volume, what's playing)
  and not stream audio to them. Three are reserved at `.21`–`.23`, beside
  `bifrost`, since 2026-10-21. They were reset and set up again that day,
  and the fourth is reserved at `.24`, which the rows cover already. It
  held a lease there when `morpheus` was audited on 2026-11-13 and none on
  2026-11-23. On 2026-12-04 a device with an Apple prefix the HomePod row
  already carried answered at `.24`, so it is in the table as the fourth.
  Traffic matching them is translated on its way out of the Skids interface,
  from `10.0.99.40` to `10.0.20.1`, because the HomePods ignore mDNS queries
  from another subnet. With that, discovery from `trinity` finds all four.
  [ADR-0099](adr/0099-control-the-homepods-from-home-assistant-and-leave-their-audio-out.md)
  records the reading, the NAT and why audio stays out.
  [#1226](https://github.com/Gerrrt/HomeLab/issues/1226) created them.
  Home Assistant added all four by address on 2026-12-31. Its Apple TV scan
  by address asks only for a service HomePods do not answer
  ([postlund/pyatv#2929](https://github.com/postlund/pyatv/issues/2929)),
  so adding them, and every reconnect, depends on the local patch in
  [ADR-0113](adr/0113-patch-pyatvs-unicast-scan-locally-until-upstream-ships-a-fix.md)
  until upstream ships the fix. Each connection uses `7000/tcp` and two
  ports the HomePod takes from a counter that climbs from `49152`, so the
  third row cannot be narrower. The Home app's *Allow Speaker & TV Access* is
  *Anyone on the Same Network*, and Home Assistant connects with it.
- Device addresses and rooms are collapsed above deliberately. The exact
  camera-to-room mapping is not something a public repository needs to carry.
- **The pool rows' prefixes were read from `morpheus`'s lease table on
  2026-10-27 and again on 2026-10-28.** The rows held addresses then, and
  all but two of those had changed since they were written, the base
  station's with its re-enrolment of 2026-10-25. The eighth Ring camera, added
  2026-10-25,
  and the ninth, a floodlight connected 2026-10-28, are in the camera row;
  the first read's eight Ring leases were matched to Home Assistant's eight
  Ring devices by prefix, the ninth is the one lease the second read added,
  and neither new camera brought a prefix the row did not already list. One
  Echo held no lease at either read. The two VTech units share a prefix and
  cannot be told apart in
  a lease table, so they share a row. One lease at each read matched no
  row: a locally administered address, which is how a phone or watch joins
  a Wi-Fi network it does not trust. It is not in the table.

[^Huebridge]: [Philips Hue Bridge](https://www.philips-hue.com/en-us/p/hue-bridge/046677458478)
[^echo]: [Amazon Echo](https://www.amazon.com/dp/B07XKF5RM3)
[^litterrobot]: [Litter-Robot 4](https://www.litter-robot.com/litter-robot-4.html)
[^floodlight]: [Ring Floodlight Cam](https://ring.com/products/floodlight-cam-plus-wired)
[^doorbell]: [Ring Doorbell](https://ring.com/products/battery-doorbell)
[^basestation]: [Ring Alarm Base Station](https://ring.com/products/alarm-base-station-v2)
[^camera]: [Ring Indoor Cam](https://ring.com/products/indoor-camera)
[^homepod]: [Apple HomePod](https://www.apple.com/homepod/)
[^Whitenoise]: [White noise machine](https://a.co/d/9NG05GM)
[^Monitor]: [VTech baby monitor](https://www.vtechkids.com/monitors)

---

## Degens — VLAN 10 — Guest

🟣 **Purple** on the rack.

| Hostname | IP | MAC (OUI) | Device | OS | Zone | Role |
| --- | --- | --- | --- | --- | --- | --- |
| morpheus | `10.0.10.1` | `02:26:26:xx:xx:xx` | HP ProDesk 600 G4 Mini | FreeBSD 16.0 | Rack U15 | Firewall |
| eero-guest-1 | `10.0.10.11` | `fc:3f:a6:xx:xx:xx` | eero Pro 6E | eeroOS | Main floor | Wi-Fi mesh |
| eero-guest-2 | `10.0.10.12` | `9c:57:bc:xx:xx:xx` | eero Pro 6E | eeroOS | Main floor | Wi-Fi mesh |

### Notes

- Wired and wireless. A small unmanaged switch on the main floor serves wired
  guests. Its uplink is a port on `neo`, by the owner's trace of the cable
  on 2026-12-11; which port is not recorded. It is the one part of this
  segment that could be moved behind isolated ports.
- `eero-guest-1`, in the kitchen, is wired as backhaul on the switch's
  `ether23`; `eero-guest-2` meshes.
- On `morpheus` since 2026-11-30: the six segment blocks log, a seventh
  blocks the WireGuard peer subnet (`Tunnel_Peers`), which the catch-all
  passed toward `phoenix` until then, and the block to the switch LAN is
  IPv4+IPv6. The #223 tripwire points at `Degens_Tripwire`, every internal
  prefix but this one plus `fc00::/7`, in both families. A blocked probe of
  the house raises `GuestAttemptedLateralMovement`.
- Internet only, no access to any other segment. **Guests are not isolated
  from each other.** Tested on 2026-12-11 from two guest Wi-Fi devices
  (`10.0.10.104` and `.105`): a page served on one loaded on the other, and
  ping answered at TTL 64, so directly and not through `morpheus`. The eeros
  are bridged, and the isolating *Guest network* feature is a router-mode
  one. The wired
  guests share the unmanaged switch, which forwards between its ports
  whatever the eeros do, so a wired guest can reach every other wired guest
  and can answer ARP for `10.0.10.1`. Nothing on `morpheus` pins an entry
  here, because the clients change every week; a device claiming one of the
  firewall's addresses on any segment raises `FirewallAddressClaimed`, when
  the claim is broadcast where `morpheus` hears it.

---

## Rack and hardware

See [`hardware.md`](hardware.md).

## Diagrams

- [Current network diagram](diagrams/current/network.svg) — drawn from this
  file and [`hardware.md`](hardware.md), so a change to a table here touches
  it in the same pull request ([`diagrams/README.md`](diagrams/README.md)).
  An inline Mermaid version is in [`architecture.md`](architecture.md).
- Previous diagrams, kept for comparison:
  [`matrix_elysium.png`](diagrams/previous/matrix_elysium.png) (2025) and
  [`Network_Diagram.png`](diagrams/previous/Network_Diagram.png).
