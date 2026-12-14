- **`ragnarok`'s home directory gets a nightly backup, decided and not yet
  built.** The HackTheBox writeups, notes and loot that `dotfiles-Offense`
  keeps under `~/labs` and `~/engagements` were in no repository, and a
  rebuild of the range (ADR-0017) would delete them. `gandalf` backs the VM
  up to `golem` at `22:00`, encrypted, into a `range` namespace kept for up
  to five years, so retired boxes can be deleted locally. Mounting `smaug`
  on the attack VM was refused under ADR-0209, and `smaug` pulling was
  refused under ADR-0016. BloodHound for HackTheBox runs on `ragnarok`, so
  `eden`'s graph stays the lab domain's baseline
  ([ADR-0211](../adr/0211-back-up-ragnarok-for-the-work-in-its-home-directory.md),
  [`back-up-the-attack-vm.md`](../runbooks/back-up-the-attack-vm.md)).
