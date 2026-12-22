- **The last of the audit's host readings, 2026-12-22.** `smaug`'s
  replacement disk `ZVTLQEZ7` passed its extended self-test (read at 28
  lifetime hours; when it ran was not recorded), so `hardware.md` and
  `replace-the-nas-disk.md` stop saying *not yet read*. `gandalf`'s VGA card
  is fitted: KVM port 4 shows its console. Jellyfin idled at 420 MiB of its
  2 GiB ceiling and held at 621 MiB while transcoding one film to 720p;
  Audiobookshelf idled at 99 MiB and Navidrome at 127 MiB of 1 GiB. The Actual image running on
  `trinity` has body-parser 2.4.0, the release that fixes CVE-2026-111181;
  so the 415 rule for compressed bodies in front of it is removed.
