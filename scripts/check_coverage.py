#!/usr/bin/env python3
"""Hold the Python under scripts/ to a line-coverage floor that only goes up (ADR-0179).

The tests here are the embedded --self-test suites that scripts/self-tests.sh
discovers, not a pytest tree. This script runs every Python suite among them
with coverage.py watching, Python processes they start included, and compares
each file's line coverage with its floor in scripts/coverage-floors.json:

  - a file below its floor fails: a change took tested lines away, or added
    untested ones;
  - a floor two or more points under the one --update would write fails too,
    as a stale floor (with SLACK at 1, a file measured three or more points
    above it): `make coverage-floor` raises it, so the gain is kept rather
    than left as room to slip back into;
  - a .py file with no floor, or a floor with no file, fails until
    `make coverage-floor` brings the two into line;
  - the total over every file is held the same way.

`--update` writes each floor one point under the measure, rounded down, so a
line that runs on one machine and not another does not fail a pull request.
It only raises: a file under its floor keeps it, so lowering a floor is a hand
edit to the JSON, which the diff shows.

In CI this is the only run of the Python suites: the step before it runs the
shell ones (self-tests.sh --shell-only), so each suite's fixture count is
printed here. A suite that fails fails this check, since its coverage means
nothing. A suite that prints SKIP measures less than it should; under
--require-all, as CI runs it, that fails too.

WHAT IT CANNOT SEE

Shell. Most of the scripts here are bash, and their fixtures are not
measured. Python that runs inside a container, or in a child whose
environment was cleared, is not measured either. Only scripts/ is: the Home
Assistant guards and the cdrip helper under stacks/ have no suites. A line
that runs is not a line that is checked: coverage says what the fixtures
reach, not whether they assert anything about it.

coverage.py is pinned with hashes in scripts/requirements-coverage.txt. On a
CI runner it is installed into a scratch directory; anywhere else this script
uses an importable one or says how to get it.

Usage:
  scripts/check_coverage.py                 measure, then check every floor
  scripts/check_coverage.py --require-all   the same, and a skipped fixture fails
  scripts/check_coverage.py --update        measure, then rewrite the floors
  scripts/check_coverage.py --self-test     run the fixtures below
"""

from __future__ import annotations

import json
import math
import os
import pathlib
import subprocess
import sys
import tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent
SCRIPTS = REPO / "scripts"
FLOORS = SCRIPTS / "coverage-floors.json"
REQUIREMENTS = SCRIPTS / "requirements-coverage.txt"
# The floor sits this far under the measure, so the noise of one line that
# runs here and not there does not fail a pull request.
SLACK = 1
# A floor this far under the floor --update would write is stale.
STALE = 2
TOTAL = "TOTAL"
HOST_HINT = "coverage.py is required: in a venv, pip install --require-hashes -r scripts/requirements-coverage.txt"


def floor_for(percent: float) -> int:
    return max(0, math.floor(percent) - SLACK)


def compare(measured: dict[str, float], floors: dict[str, int]) -> list[str]:
    """Every way the measure and the floors disagree, one line each."""
    problems = []
    for name in sorted(measured.keys() | floors.keys(), key=lambda n: (n == TOTAL, n)):
        if name not in floors:
            problems.append(f"{name}: {measured[name]:.1f}% has no floor; run make coverage-floor")
            continue
        if name not in measured:
            problems.append(f"{name}: has a floor but no longer exists; run make coverage-floor")
            continue
        got, floor = measured[name], floors[name]
        if got < floor:
            problems.append(f"{name}: {got:.1f}% is under its floor of {floor}%")
        elif floor_for(got) - floor >= STALE:
            problems.append(
                f"{name}: {got:.1f}% is well over its floor of {floor}%; run make coverage-floor to keep the gain"
            )
    return problems


def percents(report: dict) -> dict[str, float]:
    """File and total line coverage from `coverage json`, keyed as the floors are."""
    out = {}
    for path, data in report.get("files", {}).items():
        summary = data["summary"]
        rel = pathlib.Path(path)
        if rel.is_absolute():
            rel = rel.relative_to(REPO)
        out[rel.as_posix()] = _pct(summary["covered_lines"], summary["num_statements"])
    totals = report.get("totals", {})
    out[TOTAL] = _pct(totals.get("covered_lines", 0), totals.get("num_statements", 0))
    return out


def _pct(covered: int, statements: int) -> float:
    return 100.0 * covered / statements if statements else 100.0


def suites() -> list[str]:
    listed = subprocess.run(
        [str(SCRIPTS / "self-tests.sh"), "--list"], cwd=REPO, capture_output=True, text=True, check=True
    ).stdout.split()
    found = [s for s in listed if s.endswith(".py")]
    if not found:
        sys.exit("check_coverage: self-tests.sh --list named no Python suite; discovery is broken, not the tree")
    return found


def ran(suite: str, out: str) -> str:
    """The line self-tests.sh prints for a suite that passed, counted the same way."""
    count = sum("PASS" in line for line in out.splitlines())
    return f"  PASS {pathlib.Path(suite).name} --self-test ({count} fixtures)"


def coverage_path() -> str:
    """A PYTHONPATH entry that makes `import coverage` work, or '' when it already does."""
    probe = subprocess.run([sys.executable, "-c", "import coverage"], capture_output=True, check=False)
    if probe.returncode == 0:
        return ""
    if os.environ.get("GITHUB_ACTIONS") != "true":
        sys.exit(HOST_HINT)
    target = pathlib.Path(os.environ.get("RUNNER_TEMP") or "/tmp") / "homelab-coverage"
    if not (target / "coverage" / "__init__.py").is_file():
        print(f"installing pinned coverage.py from {REQUIREMENTS.name}", file=sys.stderr)
        subprocess.run(
            [
                sys.executable,
                "-m",
                "pip",
                "install",
                "--quiet",
                "--disable-pip-version-check",
                "--no-deps",
                "--require-hashes",
                "--target",
                str(target),
                "-r",
                str(REQUIREMENTS),
            ],
            check=True,
        )
    return str(target)


def measure(require_all: bool) -> tuple[dict[str, float], list[str]]:
    """Run every Python suite under coverage. Returns the percents and what went wrong."""
    covpath = coverage_path()
    problems = []
    with tempfile.TemporaryDirectory(prefix="homelab-coverage-") as tmp:
        work = pathlib.Path(tmp)
        rc = work / "coveragerc"
        rc.write_text(
            # include_namespace_packages: a file in a subdirectory with no
            # __init__.py that no suite runs is otherwise left out of the
            # report, and so escapes both its floor and the total.
            f"[run]\nparallel = true\nsource = {SCRIPTS}\ndata_file = {work / '.coverage'}\n"
            "[report]\ninclude_namespace_packages = true\n",
            encoding="utf-8",
        )
        # sitecustomize starts coverage in every Python process that inherits
        # this environment, which is what measures a checker a suite runs as a
        # child. coverage's own `patch = subprocess` needs its .pth file in a
        # site directory, and a --target install is not one.
        hook = work / "hook"
        hook.mkdir()
        (hook / "sitecustomize.py").write_text("import coverage\n\ncoverage.process_startup()\n", encoding="utf-8")
        env = dict(os.environ, COVERAGE_PROCESS_START=str(rc))
        env["PYTHONPATH"] = os.pathsep.join(p for p in (covpath, str(hook), env.get("PYTHONPATH", "")) if p)
        for suite in suites():
            run = subprocess.run(
                [sys.executable, suite, "--self-test"], cwd=REPO, env=env, capture_output=True, text=True, check=False
            )
            out = run.stdout + run.stderr
            if run.returncode:
                problems.append(f"{suite} --self-test failed; its coverage means nothing until it passes")
                print(out, file=sys.stderr)
                continue
            print(ran(suite, out), flush=True)
            if "SKIP" in out:
                msg = f"{suite} --self-test skipped fixtures, so it measures less than it should"
                if require_all:
                    problems.append(msg)
                else:
                    print(f"warning: {msg}", file=sys.stderr)
        tool = [sys.executable, "-m", "coverage"]
        quiet = {"cwd": REPO, "env": env | {"COVERAGE_PROCESS_START": ""}, "capture_output": True}
        subprocess.run([*tool, "combine", f"--rcfile={rc}"], check=True, **quiet)
        out = work / "coverage.json"
        subprocess.run([*tool, "json", f"--rcfile={rc}", "-o", str(out)], check=True, **quiet)
        return percents(json.loads(out.read_text(encoding="utf-8"))), problems


def new_floors(measured: dict[str, float], old: dict[str, int]) -> dict[str, int]:
    """The floors --update writes: raised where the measure allows, never lowered.

    A file under its floor keeps it, so the check still fails; lowering one is a
    hand edit to the JSON. A file with no floor gets one, and a floor whose file
    is gone is dropped.
    """
    order = sorted(measured, key=lambda n: (n == TOTAL, n))
    return {name: max(old.get(name, 0), floor_for(measured[name])) for name in order}


def write_floors(floors: dict[str, int]) -> None:
    FLOORS.write_text(json.dumps(floors, indent=2) + "\n", encoding="utf-8")


def summary(measured: dict[str, float], floors: dict[str, int], problems: list[str]) -> str:
    lines = [f"Python line coverage under scripts/: {measured.get(TOTAL, 0.0):.1f}% (floor {floors.get(TOTAL, '-')}%)"]
    lines += [f"  {p}" for p in problems]
    return "\n".join(lines)


def self_test() -> int:
    floors = {"scripts/a.py": 79, "scripts/b.py": 49, TOTAL: 64}
    ok = {"scripts/a.py": 80.4, "scripts/b.py": 50.0, TOTAL: 65.9}

    def n(measured, fl=floors) -> int:
        return len(compare(measured, fl))

    report = {
        "files": {
            str(REPO / "scripts" / "a.py"): {"summary": {"covered_lines": 3, "num_statements": 4}},
            "scripts/empty.py": {"summary": {"covered_lines": 0, "num_statements": 0}},
        },
        "totals": {"covered_lines": 3, "num_statements": 4},
    }
    cases = [
        ("a measure at its floors passes", n(ok), 0),
        ("a floor sits one point under the measure, rounded down", floor_for(80.9), 79),
        ("a floor never goes below zero", floor_for(0.4), 0),
        ("a measure within the slack of its floor passes", n(ok | {"scripts/a.py": 79.0}), 0),
        ("a gain of one point is not yet stale", n(ok | {"scripts/a.py": 81.2}), 0),
        (
            "the report keys files by repository path",
            sorted(percents(report)),
            ["TOTAL", "scripts/a.py", "scripts/empty.py"],
        ),
        ("--update raises a floor the measure has passed", new_floors({"x": 90.0}, {"x": 70})["x"], 89),
        ("--update adds a floor for a new file and drops a gone one", new_floors({"y": 50.0}, {"x": 70}), {"y": 49}),
        ("--update never lowers a floor", new_floors({"x": 60.0}, {"x": 79})["x"], 79),
        ("a file with no statements counts as covered", percents(report)["scripts/empty.py"], 100.0),
        ("the total is read from the report", percents(report)[TOTAL], 75.0),
        (
            "a suite's passing fixtures are counted, and only those",
            ran("scripts/a.py", "  PASS one\n  SKIP two\n  PASS three\n2/3 fixtures passed\n"),
            "  PASS a.py --self-test (2 fixtures)",
        ),
        # Negative fixtures: each must fail.
        ("a file under its floor fails", n(ok | {"scripts/a.py": 78.9}), 1),
        ("a total under its floor fails", n(ok | {TOTAL: 63.0}), 1),
        ("a gain of two points is a stale floor", n(ok | {"scripts/b.py": 52.0}), 1),
        ("a new file with no floor fails", n(ok | {"scripts/c.py": 90.0}), 1),
        ("a floor whose file is gone fails", n({k: v for k, v in ok.items() if k != "scripts/b.py"}), 1),
    ]
    failed = 0
    for name, got, want in cases:
        if got == want:
            print(f"  PASS {name}")
        else:
            failed += 1
            print(f"  FAIL {name} (got {got!r}, expected {want!r})")
    print(f"{len(cases) - failed}/{len(cases)} fixtures passed")
    return 1 if failed else 0


def main(argv: list[str]) -> int:
    if "--self-test" in argv:
        return self_test()
    measured, problems = measure("--require-all" in argv)
    if "--update" in argv:
        if problems:
            print("\n".join(f"check_coverage: {p}" for p in problems), file=sys.stderr)
            print("check_coverage: floors not written from a run that went wrong", file=sys.stderr)
            return 1
        old = json.loads(FLOORS.read_text(encoding="utf-8")) if FLOORS.is_file() else {}
        floors = new_floors(measured, old)
        write_floors(floors)
        for name in sorted(n for n in floors if n in old and measured[n] < old[n]):
            print(
                f"warning: {name}: {measured[name]:.1f}% is under its floor of {old[name]}%, which stays",
                file=sys.stderr,
            )
        print(f"wrote {FLOORS.relative_to(REPO)}: total {measured[TOTAL]:.1f}%, floor {floors[TOTAL]}%")
        return 0
    floors = json.loads(FLOORS.read_text(encoding="utf-8"))
    problems += compare(measured, floors)
    text = summary(measured, floors, problems)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as fh:
            fh.write(f"```\n{text}\n```\n")
    if problems:
        print(text, file=sys.stderr)
        return 1
    print(f"coverage OK — {text.splitlines()[0]}, {len(measured) - 1} files at or over their floors")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
