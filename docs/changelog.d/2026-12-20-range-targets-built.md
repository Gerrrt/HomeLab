- **The Defender range targets are built and live.** `grendel` (VMID 103) and
  `fafnir` (VMID 104), declared in `tofu/` the day before, are now running on
  `gandalf`'s routeless `vmbr1` at `172.30.30.103` and `.104`: templates 911 and
  912 were built on `gandalf`, both `module.range_target` guests applied, and
  each given its static address in-guest. Defender is on, each is isolated with
  no route off the bridge, and signatures sit at the ISO baseline until a
  deliberate refresh ([ADR-0215](../adr/0215-add-defender-on-windows-targets-on-gandalfs-no-egress-bridge.md),
  [`build-the-range-targets.md`](../runbooks/build-the-range-targets.md)).
