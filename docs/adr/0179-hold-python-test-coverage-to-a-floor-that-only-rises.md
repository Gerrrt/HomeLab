# ADR-0179: Hold Python test coverage under scripts/ to a per-file floor that only rises

**Status:** Accepted · 2026-12 · numbered after ADR-0178, which an open pull
request claims

## Context

The 2026-11-30 audit handoff planned a coverage ratchet for Q2: the Python
here should not lose tested lines without anyone seeing it. There is no
pytest tree. The tests are the `--self-test` suites built into each script,
which `scripts/self-tests.sh` discovers and CI runs with `--require-all`. A
pass says every fixture agreed. It does not say how much of the script the
fixtures reach, and a refactor can move a branch out of their reach with the
suite still green.

Measured on 2026-12-05 with coverage.py over every discovered Python suite,
Python processes they start included: 68.5% of 9,800 statements across 47
files. Files range from 0% (`export_dashboards.py` and
`loki_scratch_config.py`, which no suite runs) to 95%. A first measure
without the child processes read 68%, and one checker that runs another as a
child read 59% instead of 87%, so the children have to be measured.

## Decision

**`scripts/check_coverage.py` runs every Python suite with coverage.py
watching and holds each file under `scripts/`, and the total, to a floor in
`scripts/coverage-floors.json`. CI runs it in *Validate configs*, after the
fixture suites, with `--require-all`.**

- **Per file, not just the total.** A total can hold while one checker loses
  half its tests and another gains them. Each file has its own floor.
- **The floor only rises.** A file under its floor fails. A file two or more
  points over the floor `make coverage-floor` would write also fails, as a
  stale floor, so a gain is recorded rather than left as room to slip back
  into. `make coverage-floor` raises floors and never lowers one, so
  lowering a floor is a hand edit that the diff shows.
- **One point of slack.** Each floor is written one point under the measure,
  rounded down, so a line that runs on one machine and not another does not
  fail an unrelated pull request.
- **Every .py file under scripts/ has a floor, even at zero.** A new file
  fails until it has one, and a removed file until its floor goes. That
  includes a file in a subdirectory with no `__init__.py`, which coverage.py
  leaves out of its report unless `include_namespace_packages` is set.
- **Children are measured** through a `sitecustomize` hook on the suites'
  `PYTHONPATH`. coverage.py's own subprocess patch needs its `.pth` file in a
  site directory, and the CI install is a `--target` directory.
- **A failed suite, or a skipped fixture under `--require-all`, fails the
  check**, because the number would describe a run that did not happen.
- **coverage.py is pinned with hashes** in
  `scripts/requirements-coverage.txt`, installed only on a CI runner into a
  scratch directory, as `_deps.py` does for PyYAML. It is kept out of
  `requirements.txt` so the cloud environment's snapshot is unaffected.

## Consequences

- A pull request that adds fixtures to a script may need to run `make
  coverage-floor` and commit the JSON. That is the cost of a ratchet. The
  fixture count in `self-tests.sh` stays unpinned, as it says.
- Shell is not measured. Most scripts here are bash, and their fixtures
  remain the only evidence they are tested. kcov could measure them; it is
  not adopted here.
- The Python under `stacks/` (the Home Assistant guards and the cdrip
  helper) has no suites and is not measured.
- Coverage says which lines the fixtures run, not whether the fixtures check
  them. Mutation testing (mutmut, a Q4 item) is the answer to that.
- `make validate` does not run it, because coverage.py is not on a host by
  default. `make coverage` does, from a venv that has it.
