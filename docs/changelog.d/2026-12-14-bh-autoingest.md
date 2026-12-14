- **`ragnarok` gets the BloodHound zip watcher.** `scripts/bh_autoingest.py`
  is the first build step of
  [ADR-0213](../adr/0213-give-the-range-its-own-bloodhound-guest-and-ship-zips-to-it.md).
  It watches `~/labs` and `~/engagements` with `inotifywait`, and uploads
  each zip written under a box's `loot/bloodhound/` through BloodHound CE's
  file-upload API. It clears the graph first when the zip comes from a
  different box, waits for the ingest to finish, and then sends a desktop
  notification. Zips that are already on disk when it starts are marked as
  seen, so a restart does not load an old box again. `finish-attack-vm.sh`
  now installs inotify-tools, copies the script to `~kali/.local/bin`, turns
  on lingering, and runs the watcher as `kali`'s systemd user service. It
  also runs the watcher's self-test. The service starts only once
  `~kali/.config/bh-autoingest/config` exists. That file holds the watcher's
  login and is written by hand when `fimbulwinter` is built, which comes in
  the next pull request. Until then nothing uploads.
  [`build-the-playground.md`](../runbooks/build-the-playground.md) §5 no
  longer says the range is rebuilt rather than repaired, since
  [ADR-0212](../adr/0212-repair-ragnarok-in-place-and-rebuild-it-only-when-wrecked.md)
  changed that.
