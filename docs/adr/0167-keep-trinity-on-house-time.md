# ADR-0167: Keep trinity on house time

**Status:** Accepted · 2026-12

## Context

Most of the estate's Linux hosts run on UTC. Every Packer template sets `Etc/UTC`, and
the lab's `base` role keeps it there, so that event times line up across hosts
and logs. The schedule in `systemd/` was written against that: an
`OnCalendar=` time is the host's local time, so on a UTC host it is a UTC time,
and the timers that depend on each other across hosts were ordered in UTC.
Backups come first, then their verification, then the wiki's drift check.
Not every box is UTC. `Saruman` keeps Pacific, and the agent timers it runs
(`systemd/README.md`, *On agent hosts*) are Pacific times. `smaug` and
`morpheus` keep Pacific too, each for a reason of its own. Those zones stay
as they are; this decision is about `trinity` alone.

`trinity` runs the sensitive tier: Home Assistant, Vaultwarden, Immich and the
rest of what the household uses. Its schedule is about the house, not about
the estate. Convergence's quiet window, `HOMELAB_CONVERGE_QUIET`, holds a
deploy that would restart something until the household is awake, and it is
read in the host's local time. The house wants `21:30-06:30` in its own
time. On a UTC host that has to be written as `05:30-14:30` in winter and
`04:30-13:30` in summer, so a fixed UTC value is an hour wrong for half of
every year, and a correct one has to be edited at each change of daylight
saving. The same holds for the rest of `trinity`'s night: its backup quiesces
the tier at 04:30, and patch ring 2 runs at Sunday 04:00. Both are meant to
happen while the house sleeps.

## Decision

**`trinity`'s system zone is `America/Los_Angeles`, the house's. Every
`OnCalendar=` time on it, and its quiet window, is house time. Every other
host keeps the zone it has: UTC on `prometheus`, `oracle` and the
Packer-built guests, Pacific on `Saruman`, `smaug` and `morpheus`.**

- Set on 2026-12-01 with `timedatectl set-timezone America/Los_Angeles`.
- The units in `systemd/sensitive/` and the agent units on `trinity` keep their
  written times. They now mean Pacific, and the docs that list them say so.
- No other host changes zone. A new Linux host is UTC unless an ADR says
  otherwise.

## Consequences

- **The quiet window, the nightly backup and patch ring 2 follow the house
  through daylight saving** with no edits twice a year.
- **`trinity`'s chain stays in order, because it is all on `trinity`.** The
  volume backup at 04:30, the library copy at 05:15 and the verification at
  06:30 move together. Immich's own 02:00 dump moves with them, because
  `immich-server` mounts the host's `/etc/localtime`.
- **Its one cross-host link moves, and gets further from trouble.** The
  volume backup's copy to `oracle` now leaves at 04:30 house time, 12:30 UTC
  in winter and 11:30 in summer, and the library copy at 05:15, 13:15 or 12:15
  UTC. The monitoring host's traffic on that link is its Sunday backup at
  03:30 UTC and its wiki pull at 04:45 UTC, so the nearest pair, the volume
  copy after the wiki pull, is 7 h 45 min apart in winter and 6 h 45 min in
  summer, before either timer's jitter. Before the change it was 15 minutes.
- **Its morning readings no longer sit beside the other hosts'.** SMART at
  08:30 and patch state at 08:00 are seven or eight hours after the UTC
  hosts' readings.
  The collectors' staleness thresholds are durations, so no alert changes.
- **Daylight saving touches only the hourly converge.** None of `trinity`'s
  daily or weekly timers falls between 01:00 and 03:00. At the spring change
  the 02:25 run does not exist and is skipped; at the autumn change 01:25 may
  run twice. Both are harmless, and the converge job's three-hour threshold
  covers the gap.
- **`trinity`'s own logs read in Pacific.** `journalctl` and `date` on it
  print house time, as `Saruman`'s already do, while `prometheus`, `oracle`
  and the Packer-built guests print UTC. Prometheus and Loki
  store instants, so dashboards and alerts are unaffected. Name the zone when
  quoting a time from `trinity`.
- **Changing a host's zone fires every calendar timer at once.** It did on
  `trinity` at 19:08:46 PST: both backups, their verification, the image
  prune and the SMART and patch-state collectors ran together, and the backup
  stopped the tier in the evening. All exited 0.
  [`converge-the-host.md`](../runbooks/converge-the-host.md) warns of it
  beside the quiet window.
- **Rejected: keep `trinity` on UTC and write the window in UTC.** It is an
  hour wrong for half the year, or an edit at every change of daylight saving
  that nothing reminds anyone to make.
- **Rejected: give convergence a zone of its own for the window**, with the
  host left on UTC. That fixes the window alone. The backup and ring 2 would
  still drift an hour against the house each spring and autumn.
