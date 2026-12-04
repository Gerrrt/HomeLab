- **A patch ring run now refreshes the package lists first.** This corrects
  the 2026-12-03 entry that read `prometheus`'s first ring 1 run as "nothing
  to upgrade": it ran at 03:30 UTC on lists from 2026-12-02 03:19 UTC, because
  `apt-daily.timer` refreshes at a random time, at 05:39 UTC that day. The
  metric then read 25 pending security updates. `robo` ran
  `apt-get full-upgrade` at 14:07 UTC, and none was left when read on
  2026-12-04 at 03:03 UTC. Any ring host could miss a slot this way; whether
  `golem` and `odin`, which also found nothing on 2026-12-03, did so was not
  checked. `configure-patching.sh` now writes a fourth file, a drop-in that
  runs `apt-get update` before the upgrade and carries on if it fails. It has
  not been installed on any host: every ring host reads one `MISSING` from
  `--check` until `--install` is run there again. The same entry's 33 packages
  on `fenrir` were 34, counted from its log.
