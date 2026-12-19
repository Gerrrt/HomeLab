- **Defender-on Windows targets join the range.** `grendel` (VMID 103,
  Windows 11 Pro) and `fafnir` (VMID 104, Windows Server 2025) join `tofu/` as
  two on-demand `module.range_target` guests on `gandalf`, cloned from templates
  911 and 912 onto the routeless internal bridge `vmbr1` (`172.30.30.103`/`.104`)
  beside the hand-built Linux targets. Microsoft Defender is left on and nothing
  watches them, so a loader built on `devbox-win` either beats a live endpoint
  defence or does not, with no attacker noise reaching the SOC baseline the lab
  domain feeds ([ADR-0215](../adr/0215-add-defender-on-windows-targets-on-gandalfs-no-egress-bridge.md)).
  They have no route off `vmbr1`, so a popped target reaches nothing. The build,
  including the templates on `gandalf`, the in-guest static address and the
  deliberate signature-refresh NIC move, is
  [`build-the-range-targets.md`](../runbooks/build-the-range-targets.md).
