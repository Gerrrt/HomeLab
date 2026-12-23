- **The docs, dashboards and one checker now match the 2026-12-18 WAN move
  onto `neo`.** The 2026-12-21 audit found 16 places still describing the WAN
  on `em0` and the trunk on port 1.
  - **The daily network inventory no longer counts the ISP's gateway as an
    undocumented host.** `check_network_inventory.py` read every `igc0.N` as a
    segment, so the WAN's `igc0.2` became a segment "2" whose gateway was in no
    table, and the run failed and printed the WAN-side address. It now takes
    the WAN interface from the firewall's own `config.xml`, so a rollback to
    `em0` needs no edit.
  - **The packet proof in
    [`close-the-firewall-to-its-segments.md`](../runbooks/close-the-firewall-to-its-segments.md)
    tests something again.** It read the WAN address off `em0`, which has
    none, so both probes printed their expected answers untested. It reads
    `igc0.2` and refuses to probe an empty address.
  - **Runbooks name the cages:**
    [`swap-the-switch.md`](../runbooks/records/swap-the-switch.md) and
    [`rotate-snmp-community.md`](../runbooks/rotate-snmp-community.md) put the
    trunk on `sfp-sfpplus1` and the modem on `sfp-sfpplus2`, and
    [`triage-a-warning.md`](../runbooks/triage-a-warning.md) reads the WAN
    errors on `igc0` and `neo`.
  - [`architecture.md`](../architecture.md)'s diagram draws the modem into
    `neo` on VLAN 2. [`hardware.md`](../hardware.md) lists the two S+RJ10s.
    The dashboards, `observability.md` and the `crs326` SNMP module's comments
    state the 2000 Mbit/s ceiling and `igc0.2`.
