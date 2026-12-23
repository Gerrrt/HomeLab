# ADR-0197: Hold the Python suites to a mutation score that only rises

**Status:** Accepted · 2026-12

> [!NOTE]
> **The repository is public, not private, 2026-12.** The run times below
> stand as measured; the runner's core count was not recorded. The decision is
> unchanged.
>
> **When it runs, and what a stale floor does, are amended by
> [ADR-0225](0225-measure-the-mutation-score-weekly-not-on-each-pull-request.md), 2026-12.**
> Every suite is mutated weekly in a workflow of its own, not on each pull
> request, and there a stale floor is reported, not failed. The score and the
> floors stand.

## Context

[ADR-0179](0179-hold-python-test-coverage-to-a-floor-that-only-rises.md)
holds each Python file under `scripts/` to a line-coverage floor, and names
its own limit: coverage says which lines the fixtures run, not whether a
fixture would notice the line being wrong. The 2026-11-30 audit handoff
planned mutmut for Q4 to answer that.

mutmut makes small changes to the code, one at a time (a `<` becomes `<=`, a
string changes, a return value goes), runs the tests, and counts a mutant as
killed when they fail. A survivor is a change the tests cannot see.

Two facts shaped the decision, both measured on 2026-12-08:

- **mutmut 3 runs pytest only**, and the tests here are the `--self-test`
  suites inside each script, with no pytest tree. Every Python suite exposes
  a `self_test()` function, and all 54 pass when a pytest shim imports the
  script and calls that function in-process. In-process matters: mutmut 3
  learns which tests reach which function by watching the test process, and
  runs only those per mutant.
- **The whole run is large.** The 54 suites make 54,438 mutants, and
  mutating all of them took 52 minutes on four cores. This private
  repository's hosted runner has two, and a first full run there was killed
  at 64 minutes. One checker,
  `check_vex.py`, is 1,053 mutants and 30 seconds.

## Decision

**`scripts/check_mutation.py` mutates the Python suites with mutmut, through
a pytest shim it writes, and holds each suite's mutation score to a floor in
`scripts/mutation-floors.json`. CI runs it in its own job, *Mutation score*,
on the suites the change touched.**

- **The score** is killed / (killed + survived + no tests). A timeout counts
  as killed. "No tests" is a mutant in a function no fixture calls
  in-process, and counts against the score: it is code nothing checks.
- **The same ratchet as coverage.** Each floor sits one point under the
  measure, rounded down. A suite under its floor fails; a suite two or more
  points over it fails as a stale floor until `make mutation-floor` records
  the gain; `--update` never lowers a floor; every suite has a floor, and
  every floor a suite, checked on every run.
- **Only what changed.** A pull request mutates the suites it changes,
  against its base commit; a push to `main`, against the commit before it. A
  change to the checker or its pins mutates the checker's own suite, a
  smoke test that the shim, the pins and the parsing still work end to end.
  `make mutation` mutates every suite, on a host with the cores for it.
- **In a scratch copy.** The tracked tree is copied to a temporary
  directory, with the shim and mutmut's `setup.cfg` written there, so the
  checkout never holds a `mutants/` tree or a config file for a tool it does
  not otherwise use.
- **No container.** The run points `DOCKER_HOST` at nothing, so the live
  halves of `check_container_health.py` and `check_mounted_config.py` skip on
  every machine alike. Booting a container per mutant would make the run
  hours long, and a score that depends on whether a daemon was up would make
  the floor meaningless. Coverage still counts those halves.
- **Pinned with hashes.** mutmut, pytest and every package they pull in are
  in `scripts/requirements-mutation.txt`, written by `uv pip compile
  --generate-hashes --universal`, and installed with `--no-deps
  --require-hashes` into a scratch directory, on a CI runner only, as
  ADR-0179 does for coverage.py.

## Consequences

- A pull request that changes a suite runs its mutants beside *Validate
  configs*; one checker is seconds to a few minutes. A change to the checker
  or its pins re-measures only the checker, so a pin bump that moves other
  suites' scores shows up at the next `make mutation`, not in its own pull
  request. A pull request that
  improves a suite's fixtures must record the gain in
  `mutation-floors.json`. `--base` with `--update` does that for just the
  suites changed, without a full run.
- The first floors are low in places. Over all 54 suites,
  28,848 of 54,438 mutants are killed (53%), 14,033 survive, and 11,557 sit
  in functions no fixture calls in-process. The lowest are
  `check_mounted_config.py` (11%), `check_docs.py` (17%) and
  `check_container_health.py` (17%): the first and last skip their live
  halves without a daemon, and most of `check_docs.py` is reached by no
  fixture. The highest is `check_services.py` (80%). They are where the suites
  stand, not a target, and the stale-floor rule makes every gain stick.
- **A fixture that lives outside its script** (a JSON under `stacks/`, say)
  does not bring its suite into a `--base` run. The next change to the
  script, or a full run, catches a fixture that has stopped killing mutants.
- **Code only a child process reaches** reads as "no tests": mutmut watches
  the test process only. Coverage (ADR-0179) measures children; this does
  not.
- **Equivalent mutants**, which change nothing a caller could observe,
  survive by nature. They are in the measured floor, so they cost nothing
  once recorded.
- Shell stays unmeasured, as under ADR-0179.
- *Mutation score* is not a required check. Making it one is an edit to the
  ruleset, a human-read path, and is left to the owner.
