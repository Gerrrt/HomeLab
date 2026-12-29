- **The documents about `gjallarhorn` catch up with the guest.** A read of it on
  2026-12-29 found the host as designed, and four documents behind it.
  - [`2026-12-22-gjallarhorn-sliver-service.md`](2026-12-22-gjallarhorn-sliver-service.md)
    said the Sliver service was not yet set up. It was, on 2026-12-23, and it
    came back by itself after a reboot on 2026-12-29.
    [`build-gjallarhorn.md`](../runbooks/build-gjallarhorn.md) §2 now says so.
  - [`security.md`](../security.md) called the guest's `.sops.yaml` rule a
    placeholder. It has held the guest's own key since 2026-12-23, and
    `secrets/README.md` now says the encrypted file is in the repository.
  - [`patch-the-hosts.md`](../runbooks/patch-the-hosts.md) said the guest is
    kept up by hand. Its stock unattended-upgrades runs daily.
  - [`security.md`](../security.md) now records that agent sessions run on the
    guest and leave a Claude login there. That is open, not accepted: no ADR
    covers it.
