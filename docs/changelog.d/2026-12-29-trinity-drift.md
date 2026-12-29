- **`trinity` was compared with the repository, and what the docs got wrong
  about it is corrected.** Its 24 `sensitive` containers matched its checkout
  on digest and compose config, and converge was applying. The drift was in
  what converge does not manage. `install-timers.sh --check` called
  `homelab-patch-state.timer` and `homelab-prune-images.timer` orphans there
  and printed commands to delete them, although
  [`build-the-sensitive-tier-host.md`](../runbooks/build-the-sensitive-tier-host.md)
  §9 installs both. The check now knows those two by name
  (`SENSITIVE_AGENT_UNITS`), still reports the agent `homelab-smart-state`
  there, and has a `--self-test`. The runbooks said a merge deploys within the
  hour; code has waited four hours since
  [ADR-0207](../adr/0207-hold-code-merges-before-a-host-runs-them.md), and a
  hand-run `make converge` waits too. The docs also said every agent runs the
  same config, and that cron changes alert, without saying that each host has
  only what was last installed on it. Still open on `trinity`, by hand: its
  Alloy agent is on the image and config from before the last bump, three
  units and one collector script differ from the repository in comments and
  usage text, the audit rules are probably from before the cron directories
  were added (the sudo log's last `--install` is 2026-12-11; the rules
  themselves were not read), and a `homelab-applied-observability.prom` from
  2026-12-01 names a stack it does not run.
