# State of Elysian

One report per calendar quarter, `<year>-Q<n>.md`, saying what the quarter
decided, exercised and changed, and where the estate stood at its end against
its start ([ADR-0201](../adr/0201-write-a-quarterly-state-of-elysian-report-by-counting.md)).

- **Counted, not written.** `scripts/state_of_elysian.py` counts git at the
  last commit before the quarter began and the last before it ended, and
  GitHub's search API for the quarter's dates. The sentences around the
  numbers are fixed in that script. No model writes or edits a report.
- **Written on the first of the next quarter** by
  [`state-report.yml`](../../.github/workflows/state-report.yml), as a pull
  request a person merges. `python3 scripts/state_of_elysian.py` prints the
  last ended quarter's report anywhere; `--quarter 2026-Q4` names one, and
  a quarter still running prints its numbers so far but is never written.
- **A report is a record.** Like the changelog and the exercises, it is never
  rewritten. A number found wrong later is corrected by a changelog entry
  that names the report.
- **What it cannot say.** Whether the controls stayed fresh, what the SLOs
  attained and what paged live in Prometheus on `prometheus`, which the
  report does not reach. [`controls.md`](../controls.md) says where to read
  the controls'. The SLOs' attainment is the series
  `homelab_slo_error_ratio` and `homelab_slo_error_budget_remaining_ratio`,
  recorded by
  [`slo.rules.yaml`](../../stacks/observability/prometheus/rules/slo.rules.yaml);
  [`slos.md`](../slos.md) gives each objective.

The first report, `2026-Q4.md`, is written on 2027-01-01.
