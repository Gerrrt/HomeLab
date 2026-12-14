- **`ragnarok` is kept, its work is backed up, and the range gets its own
  BloodHound, decided and not yet built.** The HackTheBox writeups, notes and
  loot that `dotfiles-Offense` keeps under `~/labs` and `~/engagements` were
  in no repository. `gandalf` backs the VM up to `golem` at `22:00`,
  encrypted, into a `range` namespace kept for up to five years, so retired
  boxes can be deleted locally
  ([ADR-0211](../adr/0211-back-up-ragnarok-for-the-work-in-its-home-directory.md),
  [`back-up-the-attack-vm.md`](../runbooks/back-up-the-attack-vm.md)).
  Mounting `smaug` on the attack VM was refused under ADR-0209, and `smaug`
  pulling was refused under ADR-0016. `ragnarok` is now repaired in place
  and rebuilt only when wrecked
  ([ADR-0212](../adr/0212-repair-ragnarok-in-place-and-rebuild-it-only-when-wrecked.md)).
  A second BloodHound CE guest, `fimbulwinter` on `gandalf`, takes range work,
  and a watcher on `ragnarok` uploads each `bhce` zip to it as it is written,
  so `eden`'s graph stays the lab domain's baseline
  ([ADR-0213](../adr/0213-give-the-range-its-own-bloodhound-guest-and-ship-zips-to-it.md)).
