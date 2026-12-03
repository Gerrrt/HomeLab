- **`heimdall`'s two collectors are installed and scraped.** Prometheus on
  `prometheus` holds a series of `homelab_pi_throttle_read` and of
  `homelab_wifi_signal_dbm` for `instance="heimdall"`, so the under-voltage
  and Wi-Fi signal readings that `DisplayPowerShort` and `DisplayWifiPoor`
  read are now arriving
  ([`build-heimdall.md`](../runbooks/build-heimdall.md) §4). The wall's
  `wall-render` journey had already been passing on the probe.
