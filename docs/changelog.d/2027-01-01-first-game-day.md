- **The first game day ran, and the page arrived in time.** GD-03: the
  blackbox prober was stopped on `prometheus` at 02:48 UTC,
  `BlackboxExporterDown` was on the phone at 02:53, and it was resolved at
  02:58. Both ten-minute budgets were met
  ([record](../exercises/2027-01-01-gameday-gd-03.md),
  [#2169](https://github.com/Gerrrt/HomeLab/issues/2169)).
  - What it found was in the runbooks.
    [`run-a-game-day.md`](../runbooks/run-a-game-day.md) never said what to
    type, and now opens with a worked example, which also says how to keep
    clear of a deploy, hourly or after a merge. *BlackboxExporterDown* in
    [`triage-a-critical-alert.md`](../runbooks/triage-a-critical-alert.md#blackboxexporterdown)
    now has the command that starts the prober.
  - By the kit's rule the next one is due by 2027-06-30.
