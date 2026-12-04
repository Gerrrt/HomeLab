- **`heimdall`'s throttle reading parses, and its supply has not sagged
  since boot.** This completes the 2026-12-03 entry on `heimdall`'s two
  collectors, which counted the series but did not read their values. On
  `prometheus`, `homelab_pi_throttle_read{instance="heimdall"}` reads 1, and
  all eight `homelab_pi_throttle_flag` series exist and read 0, including
  `under_voltage_now` and `under_voltage_since_boot`. So `DisplayPowerShort`
  has its input and nothing for it to fire on
  ([`build-heimdall.md`](../runbooks/build-heimdall.md) §4).
