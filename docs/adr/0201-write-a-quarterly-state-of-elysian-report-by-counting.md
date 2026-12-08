# ADR-0201: Write a quarterly State of Elysian report by counting

**Status:** Accepted · 2026-12

## Context

The 2026-11-30 audit plan's last Q4 item is a *State of Elysian report*: one
page a quarter saying what changed and where the estate stands
([#2171](https://github.com/Gerrrt/HomeLab/issues/2171)). The plan asks for
it to be written with no AI, so that the page is a measurement rather than a
summary someone has to trust.

The numbers already exist, scattered: the ADRs and runbooks are files, the
alert rules and controls are counted by `check_docs.py` and
`check_controls.py`, the coverage floor is a JSON file, and every pull request
and issue is in GitHub. What none of them says is how any of it moved over a
quarter. `docs/changelog.md` says what happened, day by day, at a length no
one reads at once; in Q4 2026 alone it gained 677 entries and the estate 129
ADRs.

## Decision

**`scripts/state_of_elysian.py` counts one calendar quarter from git and
GitHub's search API into `docs/state/<quarter>.md`, and
`.github/workflows/state-report.yml` runs it on the first of each quarter and
opens a pull request.**

- **Both ends of the quarter, from git.** Each standing figure (ADRs,
  runbooks, alert rules in every stack, controls, VEX statements, the coverage
  floor, the mean mutation floor once it exists) is counted at the last commit
  before the quarter began and the last before it ended, so the change is
  exact and a report can be rewritten for any past quarter to check it.
- **What the quarter added, from git.** ADRs and exercise records added in the
  quarter, listed by their titles, and the changelog entries dated inside it,
  folded or still waiting in `docs/changelog.d/`.
- **What moved, from GitHub.** Pull requests merged and issues opened and
  closed, from the search API. When GitHub cannot be read the rows say "not
  read", never zero.
- **No model, by construction.** The sentences around the numbers are fixed
  strings in the script; the workflow runs nothing else.
- **A report is a record.** The script refuses to overwrite one and to write
  a quarter that has not ended. The workflow opens a pull request, so a person
  reads it before it lands.
- **Repository and GitHub only.** It runs with no host and no person, and
  CI holds it; live figures are an alternative below.

## Alternatives

- **Live figures from the hosts.** Control freshness, SLO attainment and what
  paged are the most interesting numbers and live only in Prometheus on
  `prometheus`. Reaching them means a host-side half that someone runs each
  quarter, or a path from GitHub into the house. Left out; a later decision
  can add them as an input file the script reads.
- **A summary written by Claude.** Readable, and exactly what the plan ruled
  out: a reader could not tell a counted claim from a phrased one.
- **Fold it into the weekly audit.** The audit reads and judges; this only
  counts. Keeping it separate keeps the report reproducible.

## Consequences

- The first report, for 2026-Q4, is written on 2027-01-01. Until then
  `python3 scripts/state_of_elysian.py --quarter 2026-Q4` prints the quarter so
  far.
- A new workflow means `actions.lock` must be regenerated on a workstation
  (ADR-0170), and the pull request that adds it needs the `human-read` label.
- The report's figures and `check_docs.py`'s differ where they count
  different things: the report counts alert rules in every stack, the README
  those of the observability stack. Each says what it counts.
