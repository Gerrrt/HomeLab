#!/usr/bin/env python3
"""Hold the Python suites under scripts/ to a mutation score that only goes up (ADR-0197).

Coverage (ADR-0179) says which lines the --self-test fixtures run. It does not
say whether a fixture would notice if a line were wrong. mutmut answers that:
it makes small changes to a script (a `<` becomes `<=`, a string changes, a
return value goes), runs the fixtures that reach the changed function, and
counts a mutant as killed when they fail. A mutant that survives is a change
the fixtures cannot see.

The tests here are not a pytest tree, and mutmut 3 runs pytest only. So this
script writes a one-file pytest shim that imports each suite and calls its
self_test() in-process, which is what lets mutmut see which fixtures reach
which function. It runs mutmut in a scratch copy of the tracked tree, never in
the checkout, and compares each suite's score with its floor in
scripts/mutation-floors.json:

  - a suite under its floor fails: a change added code the fixtures cannot
    tell from a broken version of itself, or took a fixture away;
  - a suite whose score would now record a floor two or more above the one
    recorded (a score at least three points over its floor) fails as a stale
    floor, until `make mutation-floor` records the gain. With --report-stale
    it is printed, with the floor it could rise to, and does not fail;
  - a suite with no floor, or a floor with no suite, fails, and this one is
    checked on every run, mutated or not (of a sharded run, by shard 1).

The score is killed / (killed + survived + no tests), as a percentage. A
timeout counts as killed. "No tests" is a mutant in a function no fixture
calls in-process, which counts against the score: it is code nothing checks.

WHICH SUITES A RUN MUTATES

The weekly workflow, mutation.yml, mutates every suite (ADR-0225): `--all`
split over eight runners by `--shard I/N`. Mutating them all made about 54,000
mutants when this was written, and the shards' first run took about three and
a half hours between them, so one job is not enough. The split is fixed by the
seconds each suite cost in an earlier run, in scripts/mutation-seconds.json
(ADR-0232), and every suite is in exactly one shard. A suite that file does not
name is weighed by its size, and a cost that has gone stale only makes the
shards less even. Each run prints the seconds to record there. `make mutation`
runs `--all` on one host with the cores for it.

`--base REF` mutates only the suites changed since REF, for an author who wants
the answer before the week is out. A change to this script or its pins mutates
this script's own suite, which proves the machinery end to end in minutes; it
does not re-measure the rest. A fixture file that lives outside its script (a
JSON under stacks/, say) does not by itself bring its suite into a --base run;
a full run does.

A MUTANT THAT NEVER STOPS

mutmut limits a mutant's time, to TIMEOUT times the suite's own plus a second.
Its default is fifteen, and at that hung mutants held a runner for 16 minutes
at a stretch (ADR-0232). It does not limit memory. A mutant that turns a loop's `i += 1` into `i = 1` can append
to a list for all of it, which is enough to take a hosted runner down with
every score it had (ADR-0230). So the shim lets each test grow by at most
MEMORY_CAP: the mutant raises MemoryError, its suite fails, and it counts as
killed. Generating the mutants is not capped, since for a large suite it needs
over 3 GB. The cap reads /proc, so it works on Linux only: watch memory when
mutating on a Mac.

WHAT IT CANNOT SEE

Shell, as for coverage. A fixture that needs a container: the run points
DOCKER_HOST at nothing, so the live halves of check_container_health.py and
check_mounted_config.py skip on every machine alike, rather than boot a
container for each mutant and score differently where a daemon happens to
run. Their coverage still counts those halves. Code that runs only in a child process a suite
starts: mutmut decides which fixtures reach a function by watching the test
process, so a function only a child reaches reads as "no tests". Equivalent
mutants, which change nothing a caller could observe, survive by nature; the
floor is measured, so they are already in it.

mutmut and pytest are pinned with hashes in scripts/requirements-mutation.txt.
On a CI runner they are installed into a scratch directory; anywhere else this
script uses importable ones or says how to get them.

Usage:
  scripts/check_mutation.py --all             mutate every suite, check every floor
  scripts/check_mutation.py --all --shard I/N mutate the Ith of N parts of them
  scripts/check_mutation.py --base REF        mutate the suites changed since REF
  scripts/check_mutation.py --report-stale [...]  print a floor that could rise, do not fail it
  scripts/check_mutation.py --update [...]    the same, then raise the floors measured
  scripts/check_mutation.py --self-test       run the fixtures below
"""

from __future__ import annotations

import json
import math
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent
SCRIPTS = REPO / "scripts"
FLOORS = SCRIPTS / "mutation-floors.json"
SECONDS = SCRIPTS / "mutation-seconds.json"
REQUIREMENTS = SCRIPTS / "requirements-mutation.txt"
# A change to either of these mutates this script's own suite, as a smoke
# test of the machinery; re-measuring every suite is `make mutation`'s job.
SELF = ("scripts/check_mutation.py", "scripts/requirements-mutation.txt")
SLACK = 1
STALE = 2
# What one test may add to its process. mutmut runs one mutant a core, and a
# hosted runner has 4 GB a core.
MEMORY_CAP = 2 * 1024**3
# What a fixture's child process may use in all, cap or no cap. It is a hard
# limit because the child sets its own soft one: a mutant that multiplied a
# fixture's sizes by 1024 asked for 16 GB and took the runner down (ADR-0232).
CHILD_CAP = 1024**3
# How many times its suite's own time a mutant may run before it counts as hung.
TIMEOUT = 5
KILLED = {"killed", "timeout", "caught by type check"}
NOT_KILLED = {"survived", "no tests"}
# What mutmut can also say about a mutant, none of which counts either way:
# "suspicious" (slow but passed), "skipped", "not checked" (the run stopped).
HOST_HINT = "mutmut is required: in a venv, pip install --require-hashes -r scripts/requirements-mutation.txt"

# Relative to the process's size, because it already holds every mutant's code,
# and undone afterwards, because mutmut also runs the tests in its own process.
CAPPED = """\
import contextlib, os, resource


@contextlib.contextmanager
def capped(growth):
    try:
        with open("/proc/self/statm") as fh:
            size = int(fh.read().split()[0]) * os.sysconf("SC_PAGE_SIZE")
    except FileNotFoundError:
        yield
        return
    soft, hard = resource.getrlimit(resource.RLIMIT_AS)
    cap = size + growth
    if hard != resource.RLIM_INFINITY:
        cap = min(cap, hard)
    resource.setrlimit(resource.RLIMIT_AS, (cap, hard))
    try:
        yield
    finally:
        resource.setrlimit(resource.RLIMIT_AS, (soft, hard))
"""

SHIM = '''\
"""Written by scripts/check_mutation.py: each suite's self_test(), as a pytest test."""
import importlib.util, os, pathlib, sys

import pytest

from memory_cap import capped

ROOT = pathlib.Path(__file__).resolve().parent.parent
SUITES = os.environ["MUTATION_SUITES"].split()
MEMORY_CAP = int(os.environ["MUTATION_MEMORY_CAP"])
sys.path.insert(0, str(ROOT / "scripts"))


@pytest.mark.parametrize("suite", SUITES)
def test_self_test(suite, monkeypatch):
    path = ROOT / suite
    # mutmut names a mutant by the module path it mutated: scripts.<stem>.
    name = "scripts." + path.stem
    monkeypatch.chdir(ROOT)
    monkeypatch.setattr(sys, "argv", [str(path), "--self-test"])
    mod = sys.modules.get(name)
    if mod is None:
        spec = importlib.util.spec_from_file_location(name, path)
        mod = importlib.util.module_from_spec(spec)
        sys.modules[name] = mod
        spec.loader.exec_module(mod)
    try:
        with capped(MEMORY_CAP):
            rc = mod.self_test()
    except SystemExit as exc:
        rc = exc.code
    assert rc in (0, None)
'''


def floor_for(percent: float) -> int:
    return max(0, math.floor(percent) - SLACK)


def score(counts: dict[str, int]) -> float:
    killed = sum(counts.get(s, 0) for s in KILLED)
    judged = killed + sum(counts.get(s, 0) for s in NOT_KILLED)
    return 100.0 * killed / judged if judged else 100.0


def module_file(mutant: str) -> str | None:
    """scripts.check_vex.x_check__mutmut_3 -> scripts/check_vex.py."""
    m = re.match(r"scripts\.([^.]+)\.", mutant)
    return f"scripts/{m.group(1)}.py" if m else None


def parse_results(text: str) -> dict[str, dict[str, int]]:
    """Per-file status counts from `mutmut results --all true`."""
    out: dict[str, dict[str, int]] = {}
    for line in text.splitlines():
        name, sep, status = line.strip().rpartition(": ")
        path = module_file(name) if sep else None
        if path is None:
            continue
        counts = out.setdefault(path, {})
        counts[status] = counts.get(status, 0) + 1
    return out


def spent(meta: str) -> float:
    """The seconds a suite's mutants ran for, from the .meta file mutmut keeps beside it."""
    return sum(json.loads(meta)["durations_by_key"].values())


def check_floors(suites: list[str], floors: dict[str, int]) -> list[str]:
    """Every suite has a floor and every floor a suite, mutated or not."""
    problems = [f"{s}: has no mutation floor; run make mutation-floor" for s in suites if s not in floors]
    problems += [f"{f}: has a mutation floor but is not a Python suite; remove it" for f in floors if f not in suites]
    return sorted(problems)


def under(measured: dict[str, float], floors: dict[str, int]) -> list[str]:
    """The suites under their floor. One with no floor is check_floors' to name."""
    return [
        f"{name}: mutation score {got:.1f}% is under its floor of {floors[name]}%"
        for name, got in sorted(measured.items())
        if name in floors and got < floors[name]
    ]


def stale(measured: dict[str, float], floors: dict[str, int]) -> list[str]:
    """The suites whose floor could rise by STALE or more, and to what."""
    return [
        f"{name}: mutation score {got:.1f}% is well over its floor of {floors[name]}%; "
        f"run make mutation-floor to keep the gain, or set it to {floor_for(got)}"
        for name, got in sorted(measured.items())
        if name in floors and floor_for(got) - floors[name] >= STALE
    ]


def parse_shard(text: str) -> tuple[int, int] | None:
    """'3/8' -> (3, 8), or None when it does not name a real part."""
    m = re.fullmatch(r"([0-9]+)/([0-9]+)", text)
    if not m:
        return None
    index, total = int(m.group(1)), int(m.group(2))
    return (index, total) if 1 <= index <= total else None


def weigh(sizes: dict[str, int], seconds: dict[str, float]) -> dict[str, float]:
    """What each suite costs: its recorded seconds, or its size at the recorded suites' rate."""
    known = [s for s in sizes if s in seconds]
    size = sum(sizes[s] for s in known)
    rate = sum(seconds[s] for s in known) / size if size else 1.0
    return {s: seconds[s] if s in seconds else sizes[s] * rate for s in sizes}


def shard(sizes: dict[str, float], index: int, total: int) -> list[str]:
    """The suites in part `index` of `total`: largest first, each to the lightest part."""
    load = [0.0] * total
    mine = []
    for name in sorted(sizes, key=lambda s: (-sizes[s], s)):
        part = load.index(min(load))
        load[part] += sizes[name]
        if part == index - 1:
            mine.append(name)
    return sorted(mine)


def new_floors(measured: dict[str, float], old: dict[str, int], suites: list[str]) -> dict[str, int]:
    """Raise what was measured, keep the rest, add a missing suite at 0, drop a gone one."""
    out = {}
    for name in sorted(suites):
        base = old.get(name, 0)
        out[name] = max(base, floor_for(measured[name])) if name in measured else base
    return out


def pick(suites: list[str], changed: list[str] | None) -> list[str]:
    """The suites a run mutates: all of them, or those a change touched."""
    if changed is None:
        return list(suites)
    touched = set(changed)
    if touched & set(SELF):
        touched.add(SELF[0])
    return [s for s in suites if s in touched]


def python_suites(listed: list[str]) -> list[str]:
    return sorted(s for s in listed if s.endswith(".py"))


def suites() -> list[str]:
    listed = subprocess.run(
        [str(SCRIPTS / "self-tests.sh"), "--list"], cwd=REPO, capture_output=True, text=True, check=True
    ).stdout.split()
    found = python_suites(listed)
    if not found:
        sys.exit("check_mutation: self-tests.sh --list named no Python suite; discovery is broken, not the tree")
    return found


def changed_since(base: str) -> list[str] | None:
    """The files changed since base, or None when this clone cannot see it."""
    run = subprocess.run(
        ["git", "diff", "--name-only", f"{base}...HEAD"], cwd=REPO, capture_output=True, text=True, check=False
    )
    return None if run.returncode else run.stdout.split()


def tool_path() -> str:
    """A PYTHONPATH entry that makes mutmut and pytest importable, or '' when they are."""
    probe = subprocess.run([sys.executable, "-c", "import mutmut, pytest"], capture_output=True, check=False)
    if probe.returncode == 0:
        return ""
    if os.environ.get("GITHUB_ACTIONS") != "true":
        sys.exit(HOST_HINT)
    target = pathlib.Path(os.environ.get("RUNNER_TEMP") or "/tmp") / "homelab-mutation"
    if not (target / "mutmut" / "__init__.py").is_file():
        print(f"installing pinned mutmut and pytest from {REQUIREMENTS.name}", file=sys.stderr)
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


def config(picked: list[str], top: list[str]) -> str:
    """mutmut's setup.cfg: the suites to mutate, the shim, and the rest of the tree beside them."""
    cfg = ["[mutmut]", "source_paths="]
    cfg += [f"    {s}" for s in picked]
    cfg += [f"timeout_multiplier={TIMEOUT}", "pytest_add_cli_args_test_selection=mutation_shim/", "also_copy="]
    cfg += [f"    {name}" for name in top]
    return "\n".join(cfg) + "\n"


def stage(work: pathlib.Path, picked: list[str]) -> None:
    """A scratch copy of the tracked tree, with mutmut's config and the shim."""
    tracked = (
        subprocess.run(["git", "ls-files", "-z"], cwd=REPO, capture_output=True, check=True).stdout.decode().split("\0")
    )
    for rel in filter(None, tracked):
        src = REPO / rel
        if src.is_file() and not src.is_symlink():
            dst = work / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)
    (work / "mutation_shim").mkdir()
    (work / "mutation_shim" / "test_self_tests.py").write_text(SHIM, encoding="utf-8")
    (work / "mutation_shim" / "memory_cap.py").write_text(CAPPED, encoding="utf-8")
    top = sorted(p.name for p in work.iterdir() if p.name not in {"mutants", ".git"})
    (work / "setup.cfg").write_text(config(picked, top), encoding="utf-8")
    # Some suites ask git about the tree they run in.
    subprocess.run(["git", "init", "-q"], cwd=work, check=True)
    subprocess.run(["git", "add", "-A"], cwd=work, check=True)


def allocates(body: str) -> bool:
    """Whether this code, run in a child process that has capped(), gets the memory it asks for."""
    ceiling = f"import resource\nresource.setrlimit(resource.RLIMIT_AS, ({CHILD_CAP}, {CHILD_CAP}))\n"
    run = subprocess.run([sys.executable, "-c", ceiling + CAPPED + body], capture_output=True, check=False)
    return run.returncode == 0


def measure(picked: list[str]) -> tuple[dict[str, float], list[str]]:
    path = tool_path()
    problems: list[str] = []
    with tempfile.TemporaryDirectory(prefix="homelab-mutation-") as tmp:
        work = pathlib.Path(tmp)
        stage(work, picked)
        # No daemon, on purpose: see WHAT IT CANNOT SEE.
        env = dict(os.environ, MUTATION_SUITES=" ".join(picked), DOCKER_HOST="unix:///nonexistent/docker.sock")
        env["MUTATION_MEMORY_CAP"] = str(MEMORY_CAP)
        env["PYTHONPATH"] = os.pathsep.join(p for p in (path, env.get("PYTHONPATH", "")) if p)
        tool = [sys.executable, "-m", "mutmut"]
        children = str(max(1, os.cpu_count() or 1))
        # Not captured: mutmut's progress reaches the log as it goes, so a run
        # that dies part-way shows how far it got.
        run = subprocess.run([*tool, "run", "--max-children", children], cwd=work, env=env, check=False)
        if run.returncode:
            return {}, ["mutmut run failed; a suite that fails in-process cannot be mutated"]
        res = subprocess.run(
            [*tool, "results", "--all", "true"], cwd=work, env=env, capture_output=True, text=True, check=True
        )
        counts = parse_results(res.stdout)
        cost = {s: spent((work / "mutants" / f"{s}.meta").read_text(encoding="utf-8")) for s in picked}
    measured = {}
    for s in picked:
        measured[s] = score(counts.get(s, {}))
        c = counts.get(s, {})
        print(
            f"  {s}: {measured[s]:.1f}% "
            f"({sum(c.get(k, 0) for k in KILLED)} killed, {c.get('survived', 0)} survived, "
            f"{c.get('no tests', 0)} no tests) in {cost[s]:.0f}s"
        )
    return measured, problems


def self_test() -> int:
    floors = {"scripts/a.py": 59, "scripts/b.py": 30}
    ok = {"scripts/a.py": 60.4, "scripts/b.py": 31.0}

    def n(measured, fl=floors) -> int:
        return len(under(measured, fl) + stale(measured, fl))

    results = (
        "    scripts.a.x_f__mutmut_1: killed\n"
        "    scripts.a.x_f__mutmut_2: survived\n"
        "    scripts.a.x_g__mutmut_1: timeout\n"
        "    scripts.collect-pbs-task-state.x_f__mutmut_1: no tests\n"
        "    scripts.a.x_g__mutmut_2: suspicious\n"
        "not a result line\n"
    )
    parsed = parse_results(results)
    suites_ = ["scripts/a.py", "scripts/b.py"]
    sizes = {"a": 9, "b": 5, "c": 4, "d": 3, "e": 1}
    costs = {"a": 2.0, "e": 98.0, "gone": 7.0}
    parts = [shard(sizes, i, 3) for i in (1, 2, 3)]
    cases = [
        ("scores at their floors pass", n(ok), 0),
        ("a floor sits one point under the score, rounded down", floor_for(60.9), 59),
        ("a gain of one point is not yet stale", n(ok | {"scripts/a.py": 61.2}), 0),
        ("a suite left out of a run is not compared", n({"scripts/a.py": 60.0}), 0),
        (
            "results are counted per file",
            parsed["scripts/a.py"],
            {"killed": 1, "survived": 1, "timeout": 1, "suspicious": 1},
        ),
        (
            "a dashed script name maps to its file",
            sorted(parsed),
            ["scripts/a.py", "scripts/collect-pbs-task-state.py"],
        ),
        ("a timeout counts as killed and suspicious not at all", round(score(parsed["scripts/a.py"]), 1), 66.7),
        ("a file with no judged mutant scores 100", score({"skipped": 3}), 100.0),
        ("every suite with a floor passes the inventory", check_floors(suites_, floors), []),
        (
            "a --base run mutates only the suites it changed",
            pick(suites_, ["scripts/b.py", "README.md"]),
            ["scripts/b.py"],
        ),
        (
            "a change to the pins mutates this checker's own suite",
            pick([*suites_, SELF[0]], [SELF[1]]),
            [SELF[0]],
        ),
        ("--all mutates every suite", pick(suites_, None), suites_),
        (
            "only Python suites are mutated, in order",
            python_suites(["scripts/b.py", "scripts/run.sh", "scripts/a.py"]),
            suites_,
        ),
        (
            "mutmut is told what to mutate, which tests to run and what they need beside them",
            config(suites_, ["docs", "scripts"]),
            (
                "[mutmut]\nsource_paths=\n    scripts/a.py\n    scripts/b.py\ntimeout_multiplier=5\n"
                "pytest_add_cli_args_test_selection=mutation_shim/\nalso_copy=\n    docs\n    scripts\n"
            ),
        ),
        ("--update raises a measured floor", new_floors({"scripts/a.py": 80.0}, floors, suites_)["scripts/a.py"], 79),
        ("--update keeps an unmeasured floor", new_floors({}, floors, suites_)["scripts/b.py"], 30),
        ("--update never lowers a floor", new_floors({"scripts/a.py": 20.0}, floors, suites_)["scripts/a.py"], 59),
        ("--update adds a new suite at zero", new_floors({}, {}, ["scripts/c.py"]), {"scripts/c.py": 0}),
        ("an unknown base is reported, not guessed at", changed_since("no-such-ref"), None),
        ("a --base run against an unknown base is refused", main(["--base", "no-such-ref"]), 2),
        ("a run with neither --all nor --base is refused", main(["--update"]), 2),
        ("the shards are balanced by size, largest first", parts, [["a"], ["b", "e"], ["c", "d"]]),
        ("the shards together hold every suite exactly once", sorted(s for p in parts for s in p), sorted(sizes)),
        (
            "a suite is weighed by its recorded seconds, or by its size at the same rate",
            weigh(sizes, costs),
            {"a": 2.0, "b": 50.0, "c": 40.0, "d": 30.0, "e": 98.0},
        ),
        ("with nothing recorded the suites are weighed by size", weigh(sizes, {}), sizes),
        (
            "a suite's cost is the time all its mutants ran",
            spent('{"exit_code_by_key": {"x": 1}, "durations_by_key": {"x": 1.5, "y": 2.0}}'),
            3.5,
        ),
        ("one shard of one is every suite", shard(sizes, 1, 1), sorted(sizes)),
        ("a shard is read as part and total", [parse_shard("1/8"), parse_shard("8/8")], [(1, 8), (8, 8)]),
        (
            "a stale floor names the floor to set",
            stale({"scripts/b.py": 40.0}, floors)[0].endswith("or set it to 39"),
            True,
        ),
        ("a stale floor is not a suite under its floor", under({"scripts/b.py": 40.0}, floors), []),
        # Negative fixtures: each must fail.
        ("a suite under its floor is not merely stale", len(under({"scripts/a.py": 58.9}, floors)), 1),
        (
            "a shard that names no real part is refused",
            [parse_shard(s) for s in ("0/8", "9/8", "1/0", "8", "a/b", "-1/8", "")],
            [None] * 7,
        ),
        ("a run with a bad shard is refused", main(["--all", "--shard", "9/8"]), 2),
        ("a run with --shard and no value is refused", main(["--all", "--shard"]), 2),
        ("a shard of a --base run is refused", main(["--base", "HEAD", "--shard", "1/8"]), 2),
        ("a suite under its floor fails", n(ok | {"scripts/a.py": 58.9}), 1),
        ("a gain of two points is a stale floor", n(ok | {"scripts/b.py": 33.0}), 1),
        (
            "no survivor or untested mutant is a perfect score, one survivor is not",
            score({"killed": 3, "survived": 1}),
            75.0,
        ),
        ("an untested mutant counts against the score", score({"killed": 1, "no tests": 1}), 50.0),
        ("a suite with no floor fails", len(check_floors([*suites_, "scripts/c.py"], floors)), 1),
        ("a floor with no suite fails", len(check_floors(["scripts/a.py"], floors)), 1),
    ]
    if sys.platform == "linux":
        # Under mutation this suite is capped itself, so the sizes stay small.
        mb = 1024**2
        cases += [
            (
                "a capped test can use memory under its cap",
                allocates(f"with capped({64 * mb}): bytearray({16 * mb})"),
                True,
            ),
            (
                "the cap is lifted after the test",
                allocates(f"with capped({64 * mb}): pass\nbytearray({128 * mb})"),
                True,
            ),
            (
                "a fixture's child cannot grow past its ceiling, whatever cap it sets",
                allocates(f"with capped({16 * CHILD_CAP}): bytearray({2 * CHILD_CAP})"),
                False,
            ),
            (
                "a capped test cannot grow past its cap",
                allocates(f"with capped({64 * mb}): bytearray({128 * mb})"),
                False,
            ),
        ]
    else:
        print("  SKIP the memory cap: it reads /proc, which only Linux has")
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
    part = (1, 1)
    if "--shard" in argv:
        at = argv.index("--shard") + 1
        parsed = parse_shard(argv[at]) if at < len(argv) else None
        if parsed is None or "--all" not in argv:
            print("check_mutation: --shard needs I/N with 1 <= I <= N, and --all", file=sys.stderr)
            return 2
        part = parsed
    if "--all" in argv:
        changed = None
    elif "--base" in argv and argv.index("--base") + 1 < len(argv):
        base = argv[argv.index("--base") + 1]
        changed = changed_since(base)
        if changed is None:
            # A base this clone cannot see (a shallow checkout, a force-pushed
            # branch) must neither shrink the run to nothing nor grow it to
            # every suite: say so and stop.
            print(f"check_mutation: cannot diff against {base}; fetch full history", file=sys.stderr)
            return 2
    else:
        print(
            "usage: check_mutation.py (--all [--shard I/N] | --base REF) [--report-stale] [--update]", file=sys.stderr
        )
        return 2
    every = suites()
    floors = json.loads(FLOORS.read_text(encoding="utf-8")) if FLOORS.is_file() else {}
    picked = pick(every, changed)
    if part[1] > 1:
        seconds = json.loads(SECONDS.read_text(encoding="utf-8")) if SECONDS.is_file() else {}
        picked = shard(weigh({s: (REPO / s).stat().st_size for s in picked}, seconds), *part)
    measured: dict[str, float] = {}
    problems: list[str] = []
    if picked:
        print(f"mutating {len(picked)} of {len(every)} Python suites")
        measured, problems = measure(picked)
    else:
        print("no Python suite changed; checking the floor inventory only")
    if "--update" in argv:
        if problems:
            print("\n".join(f"check_mutation: {p}" for p in problems), file=sys.stderr)
            print("check_mutation: floors not written from a run that went wrong", file=sys.stderr)
            return 1
        FLOORS.write_text(json.dumps(new_floors(measured, floors, every), indent=2) + "\n", encoding="utf-8")
        print(f"wrote {FLOORS.relative_to(REPO)} from {len(measured)} measured suites")
        return 0
    # The inventory is the same in every shard, so one of them reports it.
    if part[0] == 1:
        problems += check_floors(every, floors)
    problems += under(measured, floors)
    could_rise = stale(measured, floors)
    if "--report-stale" not in argv:
        problems += could_rise
    elif could_rise:
        print("\n".join(could_rise))
    notes = problems + [s for s in could_rise if s not in problems]
    text = "\n".join([f"Mutation score of {len(measured)} Python suites against their floors", *notes])
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as fh:
            fh.write(f"```\n{text}\n```\n")
    if problems:
        print(text, file=sys.stderr)
        return 1
    print(f"mutation OK — {len(measured)} suites mutated, every floor held")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
