- **`fimbulwinter` joined patch ring 1, and the other hosts left off the rings
  stay off ([#2353](https://github.com/Gerrrt/HomeLab/issues/2353)).** Audit
  finding F0394 asked whether unattended-upgrades runs on each. Read on
  2027-01-01 (UTC):
  - `fimbulwinter`, `gjallarhorn` and `devbox-linux` ran the template's stock
    daily run, and each had installed updates on 2026-12-30 or 2026-12-31.
  - `dot-debian` ran it daily too, with nothing pending and a reboot due. The
    other `dot-*` guests do not run apt.
  - `garuda`'s run matches nothing, because its origins are Debian's and its
    packages are Kali's. It had 115 upgrades pending, for the monthly upgrade
    by hand.
  - So a ring would add reboots and the two ring alerts, not patching.
    `fimbulwinter` is always on and has the patch-state collector, so it gained
    both, and its updates moved from daily to Thursday. `gjallarhorn` and
    `devbox-linux` stay out, because a ring's own reboot would cut off a live
    session.
  - [`patch-the-hosts.md`](../runbooks/patch-the-hosts.md) has the list and the
    reasons. The first ring run on `fimbulwinter` is due 2027-01-07.
