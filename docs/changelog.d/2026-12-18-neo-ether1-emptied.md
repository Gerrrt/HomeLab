- **`neo`'s `ether1` emptied and disabled** (Refs [#1691](https://github.com/Gerrrt/HomeLab/issues/1691)).
  The old 1G trunk port came out of every VLAN entry and the bridge in Safe
  Mode, then was disabled like the switch's other unused ports, which ends
  Phase 3 of `move-the-wan-onto-neo.md`. A ping from `neo` timed out even to
  `10.7.7.1` while the trunk was demonstrably carrying traffic, so the runbook
  now proves the trunk with `neo`'s ARP entry for `morpheus` instead.
