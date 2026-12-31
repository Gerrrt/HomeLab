- **`PbsSnapshotUnencrypted` no longer fires every night on a backup that is
  still being written.** The hourly collector on `golem` runs at about 21:17,
  inside the 21:00 backup. The snapshot in progress lists no data archive yet,
  so it counts as unencrypted until the next run. Prometheus shows the metric
  at 1 for about an hour on each of the 15 nights to 2026-12-30, and the
  critical alert fired after 5 minutes. On 2026-12-30 all 116 snapshots were
  encrypted once the run had finished.
  - The rule now waits two hours, longer than one collector interval. A
    snapshot that really is unencrypted stays, so it still fires, two hours
    later than before.
  - The collector is unchanged: it still counts a snapshot with no data
    archive, which is right for one left behind by a failed run.
