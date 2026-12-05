- **The first restore drill passed on the host.** `make restore-drill`
  restored set `20261129T033026Z` into six scratch volumes, and every check
  passed: the manifest and decryption checks, about 5 GiB restored, the
  Prometheus TSDB read by `promtool`, `grafana.db` sound, and Alertmanager's
  state present. The scratch volumes were then removed. The timer is
  installed. Recorded in
  [the exercise file](../exercises/2026-12-04-first-restore-drill.md)
  ([ADR-0176](../adr/0176-drill-a-restore-of-the-newest-set-every-month.md)).
