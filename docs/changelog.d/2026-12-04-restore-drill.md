- **A restore of the newest volume set is drilled every month.**
  `homelab-restore-drill.timer`, on the first Sunday at 07:15, runs
  `scripts/restore-drill.sh`: the newest observability set is restored into
  scratch `restore-drill_*` volumes, read offline for data that predates its
  stamp (`promtool` lists the TSDB's blocks, `grafana.db` is a database,
  Alertmanager's state is there), and removed. The live stack is never
  touched. `RestoreDrillFailed` and `RestoreDrillMissed` (36 days) read its
  textfile; control BKP-08. Not yet installed or run on the host
  ([ADR-0176](../adr/0176-drill-a-restore-of-the-newest-set-every-month.md),
  [restore-the-stack.md](../runbooks/restore-the-stack.md)).
