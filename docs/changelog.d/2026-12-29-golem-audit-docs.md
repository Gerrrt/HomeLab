- **The docs said `gandalf` backs `ragnarok` up to `golem`; that is not built.**
  A read-only audit of `golem` on 2026-12-29 found no `range` namespace, no
  `gandalf@pbs` user, no `range` prune job, no depth limit on `daily`, and no
  firewall line for `gandalf`.
  [ADR-0211](../adr/0211-back-up-ragnarok-for-the-work-in-its-home-directory.md)
  stands as decided. `gandalf`'s own side was not read.
  - **Marked as not built:** `security.md`'s `golem` row,
    `build-the-backup-guest.md` §2 and §8, `build-gjallarhorn.md` and
    `build-fimbulwinter.md`.
    [`back-up-the-attack-vm.md`](../runbooks/back-up-the-attack-vm.md) now
    opens by saying so, and says not to delete a box from `ragnarok` before
    its §6 has passed.
  - **The §2 ruleset lost `gandalf`'s line.** It matches the live
    `/etc/nftables.conf` again, and `back-up-the-attack-vm.md` §3, which
    inserts that line, no longer leaves a rebuilt `golem` with two.
  - **`golem` has a checkout**, 390 commits behind `main` when it was read, and
    no unit runs from it. `build-the-backup-guest.md` §2 no longer says it has
    none, and `schedule-maintenance.md`'s ISO-store paragraph no longer says
    that of every agent host.
  - **Left as found on the host:** Alloy 1.22.0, one release behind the
    1.23.0 that `compose.yaml` pins, and older copies of `config.alloy` and the
    `patch-state` collector's three files that differ from `main` in comments
    only. Its two timers, its patch ring and the absence of containers and
    converge are as documented.
