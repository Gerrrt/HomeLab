- **`fimbulwinter` was compared with the repository, and four docs corrected.**
  A read-only check on 2026-12-29. Its five containers run the digests
  `stacks/bloodhound/compose.yaml` pins, and it has no converge unit, by design.
  - `homelab-prune-images` was never installed there, so two superseded images
    were still on its disk. [`systemd/README.md`](../../systemd/README.md) said
    the timer runs on every Docker host. It now says where it has been
    installed, and
    [`build-fimbulwinter.md`](../runbooks/build-fimbulwinter.md) §7 has the step.
  - The installed `homelab-patch-state` script and units predate #2331. Only
    comments differ.
  - `systemd/README.md` said agent hosts have no checkout. The lab guests that
    run a stack do.
  - It also said converge installs report-only. The unit applies unless
    `HOMELAB_CONVERGE_APPLY=0` is set, and the installer does not set it.
  - [`patch-the-hosts.md`](../runbooks/patch-the-hosts.md) said the guest is kept
    up by hand. Stock unattended-upgrades installs its security updates.
