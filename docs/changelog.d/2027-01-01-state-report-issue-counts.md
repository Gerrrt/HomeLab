- **The State of Elysian report counts issues, not pull requests.** The first
  run opened a report saying 1,478 issues were opened in Q4 2026 and 1,473
  closed. Those were the pull requests; the issues were 311 and 244. The
  workflow's token could not read issues, and GitHub's search answers such a
  token with pull requests and no error. `state-report.yml` now has
  `issues: read`, and `scripts/state_of_elysian.py` prints "not read" when the
  results are not the kind it asked for. The wrong report was never merged.
