# ADR-0195: Let an atomic test run its prerequisite check, but never the fetch

**Status:** Accepted · 2026-12

## Context

[ADR-0189](0189-run-pinned-atomic-red-team-tests-and-assert-what-the-soc-raised.md)
runs pinned Atomic Red Team tests on `carbuncle` and has
`scripts/atomic_plan.py` refuse any test with prerequisites, because a
prerequisite is usually a download or an install, and a run that fetches
whatever upstream links that day is not repeatable.

The first run on 2026-12-07 (#2128) missed T1482. Its test, upstream's dsquery
query for trusts, declares no prerequisites, but `dsquery.exe` comes only with
the RSAT AD DS tools, which `carbuncle` does not have, so the command was not
recognized and Sysmon had nothing to log (#2160). The other T1482 test that
runs only built-in commands uses `nltest.exe`, which Windows 11 ships. At the
pinned commit it declares one dependency: a `WHERE nltest.exe` check, with a
`get_prereq_command` that only prints "Sorry RSAT must be installed manually".
The plan refused it for having a dependency at all.

An upstream dependency has two parts. `prereq_command` asks whether the thing
is there; `get_prereq_command` fetches or installs it. Only the second is what
ADR-0189 meant to keep out.

## Decision

**A catalogue entry may say `prereqs: check`.** Then `atomic_plan.py` plans
each dependency's `prereq_command`, with its inputs filled, as a check, and
never reads `get_prereq_command`. `ansible/tasks/atomic.yml` runs the checks on
the host before the test's window opens. If any fails, the test does not run,
and the timeline marks it `not_run`, which `assert_atomics.py` reports and
counts as a miss.

- **Opt-in per entry.** Without the flag, a test with prerequisites is still
  refused, so a reviewer sees each waiver in the catalogue. The flag on a test
  with no prerequisites fails `--check`, so it cannot outlive a re-vendor.
- **Checks are `command_prompt` only**, like the tests: a dependency whose
  `dependency_executor_name` is PowerShell is refused.
- **Before the window.** A check's own process (`where.exe` under `cmd /c`)
  would raise 92032. Running it before the guest's clock is read keeps it out
  of the test's window.
- **T1482 swaps to the nltest test**, `2e22641d-0498-48d2-b9ff-c71e496ccdbe`,
  with `prereqs: check`. It expects 92032 as the dsquery test did, and its
  replay case is a Sysmon 1 for `nltest /domain_trusts` under `cmd /c`.

## Consequences

- T1482 can run on `carbuncle` as it stands, with no RSAT added. An endpoint
  with admin tools a workstation would not have would be less like the one it
  stands for.
- A test whose check fails is recorded and missed, not silently skipped and
  not quietly passed.
- Upstream can still leave out a dependency a test needs, as the dsquery test
  does. The plan cannot see that; the first run on the lab does, as it did
  here.

## Alternatives considered

- **Install the RSAT AD DS tools on `carbuncle`** from the lab-domain role, so
  the dsquery test runs as vendored. It makes the endpoint less realistic for
  every exercise after this one, to suit one test.
- **Waive the nltest test's dependency by name in the plan**, with no flag.
  It hides the waiver in code rather than the catalogue, and the next test
  with a harmless check would need another special case.
- **Run `get_prereq_command` when it does not download.** Deciding that from
  upstream's free text is guesswork; never running it is a rule a reviewer can
  hold the plan to.
