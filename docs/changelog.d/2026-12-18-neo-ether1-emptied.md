- **`neo`'s `ether1` emptied and disabled** (Refs [#1691](https://github.com/Gerrrt/HomeLab/issues/1691)).
  The old 1G trunk port came out of every VLAN entry and the bridge in Safe
  Mode, then was disabled like the switch's other unused ports, which ends
  Phase 3 of `move-the-wan-onto-neo.md`. A ping from `neo` timed out even to
  `10.7.7.1` while the trunk was demonstrably carrying traffic, so the runbook
  now proves the trunk with `neo`'s ARP entry for `morpheus` instead.
- **IPv6 was out for three hours after the WAN cutover** (Refs
  [#1691](https://github.com/Gerrrt/HomeLab/issues/1691)). From 12:20 PT,
  `morpheus` kept its IPv6 address and a default route on `igc0.2`, and the
  ISP's router announcements still arrived, but nothing sent over IPv6 got a
  reply, not even a ping to the next hop's link-local address. IPv4 carried
  everything. `GatewayDown` fired for `WAN_DHCP6` at about 14:40, and a
  *Relinquish Lease* and *Renew* on WAN brought IPv6 back at 15:20. The
  runbook's §2.2 now checks that IPv6 forwards after the modem's power cycle.
