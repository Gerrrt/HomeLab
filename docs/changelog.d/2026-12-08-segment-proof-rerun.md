- **The segmentation proof re-run with the sweep: 168 pass, 0 fail, 0
  unproved, and all four lateral-movement alerts tripped.** One run from a
  host on each of six segments, 05:26 to 06:01 UTC, the same hosts as on
  2026-12-07: Hicks from `desktop-02`, Winterfell from `oracle`,
  ImaginationLAN from `phoenix`, Degens and Skids from the Mac on their
  Wi-Fi, CasaBonita from the Mac on `streambox`'s cable. The Switch LAN was
  skipped on purpose. `assert --strict --skip "Switch LAN"` exited 0, and no
  sweep attempt reached anything. Each terminal run's alert went pending
  about a minute after it:
  `LabAttemptedLateralMovement` (`igc0.30`) at 05:42:53,
  `GuestAttemptedLateralMovement` (`igc0.10`) at 05:47:53,
  `IoTAttemptedLateralMovement` (`igc0.20`) at 05:52:53 and
  `MediaAttemptedLateralMovement` (`igc0.40`) at 06:01:53 UTC.
  All four then fired, at 21:48, 21:53, 21:58 and 22:07 Pacific (05:48 to
  06:07 UTC), and paged the security ntfy topic: Lab on 34 lines, Guest on
  48, Media on 44, and IoT on its breadth arm, which names no count.
  On 2026-12-07, before the sweep
  ([ADR-0196](../adr/0196-sweep-two-ports-per-canary-so-the-segment-proof-trips-its-alert.md)),
  only Media did.
  Loki confirms what ADR-0196 inferred: over the three hours around the
  runs, no block line from Degens, Skids, ImaginationLAN or CasaBonita to
  any of the firewall's `.1` addresses on 22, 80 or 443, so the *Block SSH*,
  *Block HTTP* and *Block HTTPS to pfSense* rows do not log.
  [`prove-the-segmentation.md`](../runbooks/prove-the-segmentation.md).
  This closes the loop that
  [#2157](https://github.com/Gerrrt/HomeLab/issues/2157) opened.
