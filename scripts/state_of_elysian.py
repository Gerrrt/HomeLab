#!/usr/bin/env python3
"""Write the quarterly State of Elysian report from the repository and GitHub (ADR-0201).

Usage:
  scripts/state_of_elysian.py [--quarter 2026-Q4] [--offline]   print the report
  scripts/state_of_elysian.py [--quarter 2026-Q4] --write       write docs/state/<quarter>.md
  scripts/state_of_elysian.py --self-test                       run the fixtures below

With no --quarter it reports the last quarter that has ended.

WHAT IT SAYS

One page per calendar quarter: what was decided (the ADRs added), what was
exercised (the files added to docs/exercises/), how much changed (changelog
entries, pull requests merged, issues opened and closed), and where the
estate stands at the quarter's end against where it stood at its start
(ADRs, runbooks, alert rules, controls, VEX statements, the coverage floor
and the mutation floors, where that file existed at the commit).

Every number is counted from git at two commits, the last before the quarter
began and the last before it ended, and from GitHub's search API for the
quarter's dates — except the changelog entries, which are read by date from
the checkout's docs/changelog.md and docs/changelog.d/, so an uncommitted
entry file in a local run is counted. Nothing is estimated and no model writes or edits a word:
the prose around the numbers is fixed in this file. A report is a record
(docs/state/README.md): once committed it is never rewritten, and a later
correction is a new report or a changelog entry.

WHAT IT CANNOT SAY

Anything only a host knows: whether the controls were fresh, what the SLOs
attained, what fired. Those live in Prometheus on `prometheus`, which this
does not reach. --offline, or a GitHub that cannot be read, prints "not read"
for the GitHub rows rather than a zero. So does an answer of the wrong kind:
a token that cannot read issues is not refused an issue search, it is answered
with pull requests, and the first report counted 1,478 issues that way.
"""

from __future__ import annotations

import datetime as dt
import json
import pathlib
import re
import subprocess
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
OUT = "docs/state"
GH_REPO = "Gerrrt/HomeLab"
QUARTER = re.compile(r"^(\d{4})-Q([1-4])$")
ADR = re.compile(r"^docs/adr/(\d{4})-[^/]+\.md$")
RUNBOOK = re.compile(r"^docs/runbooks/[^/]+\.md$")
EXERCISE = re.compile(r"^docs/exercises/(\d{4}-\d{2}-\d{2})-[^/]+\.md$")
RULES = re.compile(r"^stacks/[^/]+/(prometheus|loki)/rules/[^/]+\.rules\.yaml$")
VEX = re.compile(r"^vex/[^/]+\.openvex\.json$")
ALERT = re.compile(r"^\s*-\s*alert:", re.MULTILINE)
CONTROL = re.compile(r"^\s*-\s*id:\s*[A-Z]+-\d+", re.MULTILINE)
DAY = re.compile(r"^## (\d{4}-\d{2}-\d{2})\s*$")
ENTRY = re.compile(r"^- ")


class StateError(Exception):
    pass


def bounds(quarter: str) -> tuple[dt.date, dt.date]:
    """The first day of the quarter and the first day after it."""
    m = QUARTER.match(quarter)
    if not m:
        raise StateError(f"a quarter is YYYY-QN, not {quarter!r}")
    year, q = int(m.group(1)), int(m.group(2))
    start = dt.date(year, 3 * q - 2, 1)
    end = dt.date(year + (q == 4), 1 if q == 4 else 3 * q + 1, 1)
    return start, end


def last_ended(today: dt.date) -> str:
    q = (today.month - 1) // 3 + 1
    return f"{today.year - 1}-Q4" if q == 1 else f"{today.year}-Q{q - 1}"


def git(root: pathlib.Path, *args: str) -> str:
    run = subprocess.run(["git", "-C", str(root), *args], capture_output=True, text=True, check=False)
    if run.returncode:
        raise StateError(f"git {' '.join(args)}: {run.stderr.strip()}")
    return run.stdout


def rev_before(root: pathlib.Path, day: dt.date) -> str | None:
    """The last commit on HEAD made before a day began (UTC), or None."""
    out = git(root, "rev-list", "-1", f"--before={day.isoformat()}T00:00:00Z", "HEAD").strip()
    return out or None


def snapshot(root: pathlib.Path, rev: str | None) -> dict:
    """Counts at one commit. A commit that does not exist yet counts as an empty tree."""
    if rev is None:
        return {"adrs": 0, "runbooks": 0, "alerts": 0, "controls": 0, "vex": 0, "coverage": None, "mutation": None}
    paths = git(root, "ls-tree", "-r", "--name-only", rev).split("\n")

    def show(path: str) -> str:
        return git(root, "show", f"{rev}:{path}")

    def floors(path: str) -> dict | None:
        return json.loads(show(path)) if path in paths else None

    coverage = floors("scripts/coverage-floors.json")
    mutation = floors("scripts/mutation-floors.json")
    return {
        "adrs": sum(bool(ADR.match(p)) for p in paths),
        "runbooks": sum(bool(RUNBOOK.match(p)) for p in paths),
        "alerts": sum(len(ALERT.findall(show(p))) for p in paths if RULES.match(p)),
        "controls": len(CONTROL.findall(show("controls/controls.yaml"))) if "controls/controls.yaml" in paths else 0,
        "vex": sum(bool(VEX.match(p)) for p in paths),
        "coverage": (coverage or {}).get("TOTAL"),
        "mutation": (round(sum(mutation.values()) / len(mutation)) if mutation else None),
    }


def added(root: pathlib.Path, start: dt.date, end: dt.date, pattern: re.Pattern[str]) -> list[str]:
    """Paths matching pattern that git added to HEAD's history inside the quarter, oldest first.

    A path gone from HEAD is left out, and a rename counts as adding the new
    path, so a file renamed in the quarter is listed once, by the name it has now.
    """
    out = git(
        root,
        "log",
        "--reverse",
        "--no-renames",
        "--diff-filter=A",
        "--name-only",
        "--format=",
        f"--since={start.isoformat()}T00:00:00Z",
        f"--until={end.isoformat()}T00:00:00Z",
        "HEAD",
    )
    kept = set(git(root, "ls-tree", "-r", "--name-only", "HEAD").split("\n"))
    seen: list[str] = []
    for p in out.split("\n"):
        if pattern.match(p) and p in kept and p not in seen:
            seen.append(p)
    return seen


def title(root: pathlib.Path, path: str) -> str:
    """A file's H1 at HEAD, or its name if it has gone."""
    try:
        text = git(root, "show", f"HEAD:{path}")
    except StateError:
        return pathlib.PurePath(path).stem
    m = re.search(r"^#\s+(.+)$", text, re.MULTILINE)
    return m.group(1).strip() if m else pathlib.PurePath(path).stem


def changelog_entries(text: str, start: dt.date, end: dt.date) -> int:
    """Top-level entries under the changelog's dated headings inside the quarter."""
    count, inside = 0, False
    for line in text.splitlines():
        m = DAY.match(line)
        if m:
            inside = start <= dt.date.fromisoformat(m.group(1)) < end
        elif inside and ENTRY.match(line):
            count += 1
    return count


def pending_entries(root: pathlib.Path, start: dt.date, end: dt.date) -> int:
    """Entry files in docs/changelog.d/ not folded yet, dated inside the quarter."""
    n = 0
    for p in (root / "docs/changelog.d").glob("*.md"):
        m = re.match(r"^(\d{4}-\d{2}-\d{2})-", p.name)
        if m and start <= dt.date.fromisoformat(m.group(1)) < end:
            n += 1
    return n


def search_total(answer: str, pulls: bool) -> int | None:
    """The count in a search answer, or None unless its first result is the kind asked for."""
    try:
        got = json.loads(answer)
        total, first_is_pull = got["n"], got["pr"]
    except (ValueError, KeyError, TypeError):
        return None
    if not isinstance(total, int):
        return None
    return total if total == 0 or first_is_pull is pulls else None


def github(start: dt.date, end: dt.date) -> dict[str, int | None]:
    """Counts from GitHub's search API, or None for each one that could not be read."""
    span = f"{start.isoformat()}..{(end - dt.timedelta(days=1)).isoformat()}"
    queries = {
        "merged": f"repo:{GH_REPO} is:pr is:merged merged:{span}",
        "opened": f"repo:{GH_REPO} is:issue created:{span}",
        "closed": f"repo:{GH_REPO} is:issue closed:{span}",
    }
    shape = '{n: .total_count, pr: (.items[0] | if . then has("pull_request") else null end)}'
    out: dict[str, int | None] = {}
    for key, q in queries.items():
        run = subprocess.run(
            ["gh", "api", "-X", "GET", "search/issues", "-f", f"q={q}", "-f", "per_page=1", "--jq", shape],
            capture_output=True,
            text=True,
            check=False,
        )
        out[key] = search_total(run.stdout, pulls=key == "merged") if run.returncode == 0 else None
    return out


def facts(root: pathlib.Path, quarter: str, offline: bool) -> dict:
    start, end = bounds(quarter)
    head = git(root, "rev-parse", "--short", "HEAD").strip()
    changelog = (root / "docs/changelog.md").read_text(encoding="utf-8")
    return {
        "quarter": quarter,
        "start": start,
        "end": end,
        "head": head,
        "before": snapshot(root, rev_before(root, start)),
        "after": snapshot(root, rev_before(root, end)),
        "adrs": [(p, title(root, p)) for p in added(root, start, end, ADR)],
        "exercises": [(p, title(root, p)) for p in added(root, start, end, EXERCISE)],
        "entries": changelog_entries(changelog, start, end) + pending_entries(root, start, end),
        "github": {"merged": None, "opened": None, "closed": None} if offline else github(start, end),
    }


def render(f: dict, written: dt.date) -> str:
    def n(v: int | None, unit: str = "") -> str:
        return "not read" if v is None else f"{v}{unit}"

    def change(key: str, unit: str = "") -> str:
        a, b = f["before"][key], f["after"][key]
        if a is None and b is None:
            return "| — | — | — |"
        delta = "—" if a is None or b is None else f"{b - a:+d}{unit}"
        return f"| {n(a, unit) if a is not None else 'none'} | {n(b, unit)} | {delta} |"

    gh = f["github"]
    last = f["end"] - dt.timedelta(days=1)
    out = [
        f"# State of Elysian, {f['quarter']}",
        "",
        (
            f"{f['start'].isoformat()} to {last.isoformat()}. Written by `scripts/state_of_elysian.py` on "
            f"{written.isoformat()} from the repository at `{f['head']}` and GitHub's search API. Every "
            "number is counted; no model wrote or edited any of it (ADR-0201)."
        ),
        "",
        "## The quarter in numbers",
        "",
        "| Measure | Count |",
        "| --- | --- |",
        f"| Decisions recorded (ADRs added) | {len(f['adrs'])} |",
        f"| Exercises recorded | {len(f['exercises'])} |",
        f"| Changelog entries | {f['entries']} |",
        f"| Pull requests merged | {n(gh['merged'])} |",
        f"| Issues opened | {n(gh['opened'])} |",
        f"| Issues closed | {n(gh['closed'])} |",
        "",
        "## Where it stands",
        "",
        "At the last commit before the quarter began, and the last before it ended.",
        "",
        "| Measure | At the start | At the end | Change |",
        "| --- | --- | --- | --- |",
        f"| ADRs {change('adrs')}",
        f"| Runbooks {change('runbooks')}",
        f"| Alert rules, every stack {change('alerts')}",
        f"| Controls in the catalogue {change('controls')}",
        f"| VEX statements {change('vex')}",
        f"| Python coverage floor {change('coverage', '%')}",
        f"| Mean mutation floor {change('mutation', '%')}",
        "",
        "## Decisions",
        "",
    ]
    out += [f"- [{t}](../adr/{pathlib.PurePath(p).name})" for p, t in f["adrs"]] or ["None this quarter."]
    out += ["", "## Exercises", ""]
    out += [f"- [{t}](../exercises/{pathlib.PurePath(p).name})" for p, t in f["exercises"]] or ["None this quarter."]
    out += [
        "",
        "## What this does not say",
        "",
        (
            "Whether the controls stayed fresh, what the SLOs attained, and what paged. Those are in "
            "Prometheus on `prometheus`: `docs/controls.md` says where to read the controls, and the SLOs "
            "are `homelab_slo_error_ratio` and `homelab_slo_error_budget_remaining_ratio`."
        ),
    ]
    return "\n".join(out) + "\n"


def self_test() -> int:
    import tempfile

    cases: list[tuple[str, bool]] = []

    def raises(fn) -> bool:
        try:
            fn()
        except StateError:
            return True
        return False

    cases += [
        ("Q1 runs January to March", bounds("2027-Q1") == (dt.date(2027, 1, 1), dt.date(2027, 4, 1))),
        ("Q4 ends at the new year", bounds("2026-Q4") == (dt.date(2026, 10, 1), dt.date(2027, 1, 1))),
        ("a quarter that is not one is refused", raises(lambda: bounds("2026-Q5"))),
        ("in January the last quarter is last year's Q4", last_ended(dt.date(2027, 1, 5)) == "2026-Q4"),
        ("in May it is Q1", last_ended(dt.date(2027, 5, 1)) == "2027-Q1"),
    ]
    issue, pull = '{"n": 3, "pr": false}', '{"n": 3, "pr": true}'
    cases += [
        ("an issue count answered with issues is read", search_total(issue, pulls=False) == 3),
        ("a pull request count answered with pull requests is read", search_total(pull, pulls=True) == 3),
        ("an issue count answered with pull requests is not read", search_total(pull, pulls=False) is None),
        ("a pull request count answered with issues is not read", search_total(issue, pulls=True) is None),
        ("no results is zero", search_total('{"n": 0, "pr": null}', pulls=False) == 0),
        ("a count with no first result is not read", search_total('{"n": 3, "pr": null}', pulls=False) is None),
        ("an empty answer is not read", search_total("", pulls=False) is None),
        ("an answer of another shape is not read", search_total("[]", pulls=False) is None),
    ]
    log = "# C\n\n## 2027-01-02\n\n- **a.** x\n  - nested\n- **b.** y\n\n## 2026-12-31\n\n- **old.** z\n"
    cases.append(
        (
            "changelog entries inside the quarter count, nested bullets do not",
            changelog_entries(log, *bounds("2027-Q1")) == 2,
        )
    )

    with tempfile.TemporaryDirectory() as d:
        root = pathlib.Path(d)

        def commit(when: str, files: dict[str, str]) -> None:
            for rel, text in files.items():
                (root / rel).parent.mkdir(parents=True, exist_ok=True)
                (root / rel).write_text(text, encoding="utf-8")
            env = {"GIT_AUTHOR_DATE": when, "GIT_COMMITTER_DATE": when}
            subprocess.run(["git", "-C", d, "add", "-A"], check=True)
            subprocess.run(
                ["git", "-C", d, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", when],
                check=True,
                env={**env, "PATH": "/usr/bin:/bin"},
            )

        subprocess.run(["git", "init", "-q", d], check=True)
        rules = "groups:\n  - rules:\n      - alert: A\n      - alert: B\n"
        commit(
            "2026-12-15T12:00:00Z",
            {
                "docs/adr/0001-first.md": "# ADR-0001: First\n",
                "docs/runbooks/one.md": "# One\n",
                "stacks/x/prometheus/rules/x.rules.yaml": rules,
                "controls/controls.yaml": "controls:\n  - id: BKP-01\n",
                "scripts/coverage-floors.json": '{"TOTAL": 60}',
                "docs/changelog.md": "# C\n",
            },
        )
        commit(
            "2027-02-01T12:00:00Z",
            {
                "docs/adr/0002-second.md": "# ADR-0002: Second\n",
                "docs/exercises/2027-02-01-drill.md": "# A drill\n",
                "vex/a.openvex.json": "{}",
                "scripts/coverage-floors.json": '{"TOTAL": 62}',
                "scripts/mutation-floors.json": '{"scripts/a.py": 40, "scripts/b.py": 61}',
                "docs/changelog.md": "# C\n\n## 2027-02-01\n\n- **one.** x\n",
                "docs/changelog.d/2027-03-01-later.md": "- **two.** y\n",
            },
        )
        f = facts(root, "2027-Q1", offline=True)
        page = render(f, dt.date(2027, 4, 1))
        cases += [
            (
                "an ADR added in the quarter is listed by its H1",
                f["adrs"] == [("docs/adr/0002-second.md", "ADR-0002: Second")],
            ),
            ("an ADR from before is not", all("0001" not in p for p, _ in f["adrs"])),
            ("an exercise is listed", f["exercises"] == [("docs/exercises/2027-02-01-drill.md", "A drill")]),
            ("folded and waiting entries both count", f["entries"] == 2),
            (
                "the start is the last commit before the quarter",
                f["before"]["adrs"] == 1 and f["before"]["alerts"] == 2,
            ),
            ("the end counts what the quarter added", f["after"]["adrs"] == 2 and f["after"]["vex"] == 1),
            ("a floor's change is signed", "| 60% | 62% | +2% |" in page),
            ("a floor that did not exist yet reads none", "| none | 50% | — |" in page),
            ("offline GitHub reads not read, never zero", "| Pull requests merged | not read |" in page),
            ("a decision links its ADR", "[ADR-0002: Second](../adr/0002-second.md)" in page),
            (
                "a quarter before the first commit counts an empty tree",
                facts(root, "2026-Q3", True)["before"]["adrs"] == 0,
            ),
            (
                "an empty quarter says none",
                "None this quarter." in render(facts(root, "2026-Q3", True), dt.date(2026, 10, 1)),
            ),
        ]
        # Two pull requests took one number, so the second ADR was renumbered.
        body = "The same decision, in the same words, under a new number.\n" * 5
        commit("2027-05-01T12:00:00Z", {"docs/adr/0003-third.md": "# ADR-0003: Third\n\n" + body})
        (root / "docs/adr/0003-third.md").unlink()
        commit("2027-05-02T12:00:00Z", {"docs/adr/0004-third.md": "# ADR-0004: Third\n\n" + body})
        cases.append(
            (
                "an ADR renumbered in the quarter is listed once, by its new name",
                facts(root, "2027-Q2", True)["adrs"] == [("docs/adr/0004-third.md", "ADR-0004: Third")],
            )
        )
    failed = 0
    for name, ok in cases:
        failed += not ok
        print(f"  {'PASS' if ok else 'FAIL'} {name}")
    print(f"{len(cases) - failed}/{len(cases)} fixtures passed")
    return 1 if failed else 0


def main(argv: list[str]) -> int:
    if "--self-test" in argv:
        return self_test()
    today = dt.datetime.now(dt.UTC).date()
    quarter = (
        argv[argv.index("--quarter") + 1]
        if "--quarter" in argv and argv.index("--quarter") + 1 < len(argv)
        else last_ended(today)
    )
    try:
        _, end = bounds(quarter)
        if end > today and "--write" in argv:
            print(f"state_of_elysian: {quarter} has not ended; a report is written once it has", file=sys.stderr)
            return 2
        page = render(facts(REPO, quarter, "--offline" in argv), today)
    except StateError as err:
        print(f"state_of_elysian: {err}", file=sys.stderr)
        return 1
    if "--write" in argv:
        path = REPO / OUT / f"{quarter}.md"
        if path.exists():
            print(
                f"state_of_elysian: {path.relative_to(REPO)} exists, and a report is never rewritten", file=sys.stderr
            )
            return 1
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(page, encoding="utf-8")
        print(f"wrote {path.relative_to(REPO)}")
    else:
        print(page, end="")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
