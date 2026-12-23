- **The mutation score is measured weekly, not on each pull request.** In its
  first two weeks in `ci.yml` the job failed 23 times and never for a weakened
  suite: 20 were floors missing or due to rise, and three were runners shut
  down part-way. `mutation.yml` now mutates every Python suite each Tuesday, in
  eight shards. A suite under its floor or without one fails it; a floor that
  could rise is printed. `check_mutation.py` gains `--shard I/N` and
  `--report-stale`
  ([ADR-0225](../adr/0225-measure-the-mutation-score-weekly-not-on-each-pull-request.md)).
  The `human-read` list was weighed against the paths converge applies and is
  unchanged: code already waits four hours on the host, with a page (ADR-0207).
