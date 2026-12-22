- **Two Home Assistant automations now do what they say, and three alerts
  were corrected.** Turning *Someone else is home* off while no phone is home
  now starts the same ten-minute wait as a departure, and the
  everyone's-left actions follow (lights off, thermostat to away, *House is
  empty* on) unless a phone comes home or the switch goes back on first.
  Until now the house stayed as if someone were in until the next departure
  or restart. TV-room show time now stops when the TV has not come on within
  two minutes: it no longer dims the room to Mood and turns movie mode on
  with no TV to turn off, which had left the room dim and the sunset lights
  skipping it. It also waits five seconds before checking movie mode, so it
  does not snapshot the room a second time while movie mode is already
  dimming it. The bedtime volume ramp stays at about 40 minutes.
  `SshLoginFromUnexpectedSubnet` no longer pages critical for Saruman logging
  in to itself as root from `10.0.30.20`, which `SshLoginOutsideExpectedSet`
  already lists as expected; the same address on any other host still fires.
  `IoTAttemptedLateralMovement` now leaves out probes of the firewall's `.1`
  on every segment, as the guest, lab and media rules do. The lab gains
  `AlloyDown`, the estate's rule of the same name: garuda's, odin's,
  fenrir's or fimbulwinter's Alloy going quiet for ten minutes now shows in
  the lab. On-demand `eden` is left out, because the lab cannot tell its agent
  stopping from the guest being off. Found by the 2026-12-21 audit (F1181,
  F1183, F0995, F0997, X191).
