- **The State of Elysian report is built.** `scripts/state_of_elysian.py`
  counts a calendar quarter from git and GitHub's search API, with no AI:
  the ADRs and exercises it added, its changelog entries, pull requests
  merged and issues opened and closed, and ADRs, runbooks, alert rules,
  controls, VEX statements and the coverage floor at both ends.
  `state-report.yml` writes `docs/state/<quarter>.md` on the first of each
  quarter as a pull request
  ([ADR-0201](../adr/0201-write-a-quarterly-state-of-elysian-report-by-counting.md),
  [#2171](https://github.com/Gerrrt/HomeLab/issues/2171)). Q4 2026 so far:
  129 ADRs, 1,065 pull requests merged, 262 issues opened and 207 closed. The
  first report is written on 2027-01-01.
