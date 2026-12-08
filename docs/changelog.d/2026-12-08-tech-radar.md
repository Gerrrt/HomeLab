- **The estate has a tech radar.** [`docs/radar.md`](../radar.md) places
  every tool, platform, technique and language the decisions name in adopt,
  trial, assess or hold, each citing the ADRs that put it there, or the
  2026-11-30 audit plan's reason for a decline with no ADR. It is written
  from `docs/radar.yaml` by `make docs` through `scripts/check_radar.py`,
  which refuses an ADR that does not exist or a blip in adopt or trial with
  none. It is reviewed once a quarter with
  [`review-the-tech-radar.md`](../runbooks/review-the-tech-radar.md), and the
  weekly End-of-life watch opens an issue when the review is overdue
  ([ADR-0198](../adr/0198-keep-a-quarterly-tech-radar-written-from-the-decisions.md)).
  That finishes the Q4 tech-radar item of the 2026-11-30 audit plan.
