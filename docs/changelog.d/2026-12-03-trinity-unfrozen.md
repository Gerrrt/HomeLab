- **`trinity`'s sensitive stack is unfrozen and deploying again.** This
  follows the 2026-12-03 entry on the false stale mount. Once converge on
  `trinity` had pulled the fix, `make converge-unfreeze STACK=sensitive` at
  about 21:05 UTC removed the freeze record
  ([ADR-0164](../adr/0164-freeze-a-stack-after-a-failed-deploy.md)). Its
  one run then applied nothing: CI on `main`'s tip had failed "Validate
  configs", only because `check_gosu_skip.sh` hit the container registry's
  rate limit pulling Immich's Postgres image. One re-run of the failed job
  passed. The converge run at 21:40 UTC applied the tip with `unapplied=0`
  and `frozen=0`, and the mounted-config check raised nothing. So
  `DeployFrozen` has cleared, and the day's Home Assistant, Mealie and
  Miniflux updates are live
  ([`converge-the-host.md`](../runbooks/converge-the-host.md)).
