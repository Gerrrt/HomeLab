- **`heimdall`'s two collectors are installed and scraped.** Prometheus on
  `prometheus` holds a `homelab_pi_throttle_read` series and a
  `homelab_wifi_signal_dbm` series for `instance="heimdall"`, so both
  collectors' timers are writing and the exporter is serving them
  ([`build-heimdall.md`](../runbooks/build-heimdall.md) §4). That check
  counted the series and did not read their values. So it does not yet
  show that the throttle read parsed (`homelab_pi_throttle_read` 1), nor
  that the `homelab_pi_throttle_flag` series `DisplayPowerShort` reads
  exist. The wall's `wall-render` journey had already been passing on the
  probe.
