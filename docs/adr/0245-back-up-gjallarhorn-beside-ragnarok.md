# ADR-0245: Back up `gjallarhorn` beside `ragnarok`, in the same job

**Status:** Accepted · 2027-01 · amends
[ADR-0211](0211-back-up-ragnarok-for-the-work-in-its-home-directory.md)

## Context

`gjallarhorn` (VMID 132 on `gandalf`) is the durable Sliver team server of
[ADR-0214](0214-run-a-durable-sliver-team-server-behind-cloud-redirectors.md).
It keeps its state across reboots: the server's certificate authority, the
operator database, profiles, listeners and loot, all under `/var/lib/sliver`.

On 2026-12-22 the owner accepted that state as losable, in a note on
[ADR-0017](0017-buy-ifrit-for-iops-and-keep-the-range-disposable.md), and left
[#2369](https://github.com/Gerrrt/HomeLab/issues/2369) open to revisit it. On
2027-01-01 the owner decided the work is worth keeping.

[ADR-0211](0211-back-up-ragnarok-for-the-work-in-its-home-directory.md)
already designs a backup for the guest next to it, and says it is reopened "if
`ragnarok` stops being the only range guest worth keeping anything from". That
backup was still not built when this was written. Adding a guest to it now
costs one VMID.

Two other ways were weighed:

1. **A job, namespace, token and key of its own.** `gandalf` would hold both
   tokens and both keys, so separating them protects neither guest from a
   compromise of the host. It doubles the paper keys to keep. Refused.
2. **Copy `/var/lib/sliver` out over SSH.** An estate host would open sessions
   to, and parse files from, a server whose job is to talk to implants.
   ADR-0211 refused that for `ragnarok`, and the reason holds here. Refused.

## Decision

**`gandalf`'s one nightly job backs up both `ragnarok` and `gjallarhorn`, and
everything else in ADR-0211 stands.**

- **The job is `range-nightly`**, at `22:00`, selecting VMIDs `130,132`. It is
  named for the range because it no longer serves one guest.
- **What is shared is ADR-0211's:** the `range` namespace, the
  `gandalf@pbs!gandalf` token, `gandalf`'s encryption key with its paper copy,
  the line in `golem`'s firewall, and the retention of 7 daily, 4 weekly,
  12 monthly and 5 yearly.
- **It stays on demand.** Proxmox backs up a stopped VM without booting its
  operating system, so nobody has to leave the guest on for the job.
- **Nothing is installed on `gjallarhorn`.** Its fence is unchanged, and it
  holds no key, token or route to the backup.
- **What a restore is for depends on how the guest was lost.**
  - *Lost or broken:* the state goes back whole, certificate authority
    included, so the operator config already on Hicks still works.
  - *Possibly compromised:* the certificate authority and the keys are never
    restored. The server is rebuilt with new ones, and only loot and notes come
    back, handled as untrusted files.
- **`fimbulwinter` and the targets stay out.** Its graph is reloaded from the
  zips on `ragnarok`, and the targets are disposable.

## Consequences

- **The backups hold live secrets, with no expiry date.** They carry Sliver's
  certificate authority, the tunnel's WireGuard key and the guest's own age
  key, which opens `secrets/gjallarhorn.sops.yaml`. Until now losing the guest
  destroyed all of them. They are encrypted on `gandalf`, so reading them takes
  `gandalf`'s backup key or its paper copy. PBS's retention counts backups and
  not age: a year without a backup does not count towards the five yearly ones.
  So once backups stop, the last ones stay until someone removes them.
- **Destroying the guest no longer destroys its state.** Taking `gjallarhorn`
  out for good means removing its backups on `golem` as well.
- **A compromise of the server reaches back into the backups.** A backup taken
  after it carries whatever was planted, which is why a compromised server is
  rebuilt and not restored.
- **Each run reads the whole 40 GiB disk.** A VM that has been stopped has no
  record of which blocks changed. Only changed chunks are sent and stored.
- **Client data is still not covered.** ADR-0214 keeps paid work off this
  server altogether.
- **Until [`back-up-the-attack-vm.md`](../runbooks/back-up-the-attack-vm.md)
  has been run, neither guest has a backup**, and losing `gjallarhorn` still
  loses its state.
- **This decision is reopened** if `gjallarhorn` is ever allowed to carry paid
  client traffic, or if a contract or rules of engagement forbid keeping what
  it collects.
