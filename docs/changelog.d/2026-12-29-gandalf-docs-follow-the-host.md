- **The documents about `gandalf` follow the host.** A read-only comparison of
  `gandalf` with `main` on 2026-12-29 found its `homelab-*` units and
  collectors byte-identical to the repository, and these sentences wrong:
  - **`ragnarok` is not backed up yet.** `build-the-backup-guest.md` said it
    was, and `security.md` said `golem` admits `gandalf` to `8007`. `gandalf`
    has no `golem` storage and no backup job, and its connection to `8007`
    timed out.
    [`back-up-the-attack-vm.md`](../runbooks/back-up-the-attack-vm.md) has not
    been run
    ([ADR-0211](../adr/0211-back-up-ragnarok-for-the-work-in-its-home-directory.md)).
    All three now say so, and the runbook's §7 warns against deleting a box
    before a backup exists.
  - **`thin-pool-state` runs on `gandalf` too.** Its requirement is
    `pveversion`, which both hypervisors have. It reports no pools there,
    because the guests are on ZFS. The two READMEs named `Saruman` alone.
  - **Templates 901, 911 and 912 are on both hypervisors.** Three build
    runbooks still said `Saruman` only.
  - **`network.md`'s list of `gandalf`'s guests** now names `fimbulwinter` and
    `gjallarhorn` where it starts, not only further down.
