- **Home Assistant controls the HomePods.** All four, at
  `10.0.20.21`–`.24`, were added by address through the Apple TV integration
  on 2026-12-31, under Home Assistant 2026.12.4 and pyatv 0.18.0 with
  `pyatv_scan_guard` in place
  ([ADR-0099](../adr/0099-control-the-homepods-from-home-assistant-and-leave-their-audio-out.md),
  [#1226](https://github.com/Gerrrt/HomeLab/issues/1226)). None asked for a
  PIN, and nothing was changed in the Home app. State and volume show for all
  four. Play, pause and volume were tried on `.21`, `.23` and `.24`, and not
  on `.22`, which was offline until that afternoon. After a restart of Home
  Assistant all four were connected again within 16 seconds.
- **The HomePods' port range cannot be narrowed.** Each session uses `7000/tcp`
  and two ports next to each other that the HomePod counts up from `49152`,
  higher every time, so `49152–65535/tcp` stays. Read from the connections in
  the Home Assistant container over five or more sessions on three HomePods,
  not from the firewall log.
- **Playing a HomePod from idle reports an error and works.**
  `media_player.media_play` failed with *Failed to send the command to the
  Apple TV* on each of the three tried, and each was playing about a second
  later. From paused, tried on one, there was no error. An automation that
  starts a HomePod needs `continue_on_error: true` on that step, or it stops
  there.
