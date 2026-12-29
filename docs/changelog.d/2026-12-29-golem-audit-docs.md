- **`golem`'s side of `ragnarok`'s backup is not built either.** A read-only
  audit of `golem` on 2026-12-29 found no `range` namespace, no `gandalf@pbs`
  user, no `range` prune job, no depth limit on `daily`, and no firewall line
  for `gandalf`. The comparison of `gandalf` the same day found the other half
  missing and corrected most of the documents.
  [ADR-0211](../adr/0211-back-up-ragnarok-for-the-work-in-its-home-directory.md)
  stands as decided.
  - **Also marked as not built:** `build-gjallarhorn.md` and
    `build-fimbulwinter.md`.
    [`back-up-the-attack-vm.md`](../runbooks/back-up-the-attack-vm.md) now
    names what `golem` lacks, and its §8 lists what to change once it is built.
  - **`build-the-backup-guest.md` §2's ruleset lost `gandalf`'s line.** It
    matches the live `/etc/nftables.conf` again, and `back-up-the-attack-vm.md`
    §3, which inserts that line, no longer leaves a rebuilt `golem` with two.
  - **`golem` has a checkout**, 390 commits behind `main` when it was read, and
    no unit runs from it. `build-the-backup-guest.md` §2 no longer says it has
    none.
  - **Left as found on the host:** Alloy 1.22.0, one release behind the
    1.23.0 that `compose.yaml` pins, and older copies of `config.alloy` and the
    `patch-state` collector's three files that differ from `main` in comments
    only. Its two timers, its patch ring and the absence of containers and
    converge are as documented.
