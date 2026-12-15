- **`build-fimbulwinter.md` §7 no longer assumes `ragnarok` has the
  watcher.** The first build found no `~/.config/bh-autoingest` on a
  `ragnarok` last finished before `finish-attack-vm.sh` learned to install it
  on 2026-12-14, so the CA copy failed. §7 now reruns the script first.
