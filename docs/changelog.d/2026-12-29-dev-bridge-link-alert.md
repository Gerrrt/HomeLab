- **An alert for the dev workstations' network link.** `DevBridgeLinkDown`
  warns when `Saruman`'s `eno3` has had no link for fifteen minutes. That port
  is the only uplink of `vmbr2`, so without it `devbox-linux` and `devbox-win`
  keep running and cannot be reached. Prometheus shows it down from the boot
  after the 2026-12-24 RAM install
  ([`2026-12-24-saruman-256-gb.md`](2026-12-24-saruman-256-gb.md)) until it was
  noticed on 2026-12-29. `SwitchInterfaceDown` could not report it, because
  `neo`'s `ether8` came back up when the cables went back in.
  [`triage-a-warning.md`](../runbooks/triage-a-warning.md) has the fix.
