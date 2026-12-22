#!/usr/bin/env python3
"""Check the game-day catalogue, and score a game day's record (ADR-0200).

Usage:
  scripts/gameday.py                 check gamedays/catalogue.yaml against the rules
  scripts/gameday.py report RECORD   score one run: a Markdown table, exit 1 on a miss
  scripts/gameday.py --self-test     run the fixtures below

WHAT IT CHECKS

gamedays/catalogue.yaml names, for each scenario, the alerts that must page
and a budget in minutes for each. A catalogue that has drifted from the rules
would send a person to break something and wait for a page that cannot come,
so this fails when:

  - an id is not GD-NN, or is used twice;
  - a scenario is missing a field, or `inject` is empty;
  - an expected alert is in no Prometheus or Loki rules file;
  - a budget does not exceed the rule's `for:` (a page cannot beat it), or a
    recovery budget is not a positive number of minutes;
  - a `runbook_url` on an expected alert names a file or a heading this
    repository does not have. An alert with no `runbook_url` is not a
    failure: the table in the runbook says so, because a page with no link is
    one of the things a game day is for finding.

`make docs` runs it, through gen_docs.py, to write that table into
docs/runbooks/run-a-game-day.md, and `make docs-check` in CI fails a
catalogue this rejects.

WHAT A RECORD IS

The person running the game day writes the times down as it happens, in UTC,
in a small YAML file kept beside the exercise record while it is written:

  scenario: GD-01
  injected: 2026-12-10T14:00:00Z
  paged:                       # when each expected alert reached a phone
    AdGuardNotAnswering: 2026-12-10T14:06:30Z
  resolved: 2026-12-10T14:12:00Z

A missing or null page is a miss. `report` prints one row per expected alert
and one for the recovery, each with its budget, what it took and a verdict,
for the exercise file's results section.

The times are a person's, from the phone and a clock. That is the point: the
game day measures when a human was told, not when a rule went pending.
"""

from __future__ import annotations

import datetime as dt
import pathlib
import re
import sys
import tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent
CATALOGUE = "gamedays/catalogue.yaml"
RULE_GLOBS = ("stacks/*/prometheus/rules/*.rules.yaml", "stacks/*/loki/rules/*.rules.yaml")
REPO_URL = "https://github.com/Gerrrt/HomeLab/blob/main/"
ID = re.compile(r"^GD-\d{2}$")
FIELDS = ("id", "title", "host", "impact", "inject", "revert", "expect", "recover")
UNITS = {"s": 1, "m": 60, "h": 3600, "d": 86400}


class GameDayError(Exception):
    pass


def yaml_load(path: pathlib.Path) -> object:
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
    from _deps import require_yaml

    return require_yaml().safe_load(path.read_text(encoding="utf-8"))


def seconds(duration: str | None) -> int:
    """A Prometheus duration ("5m", "1h30m", "0s") in seconds; absent is 0."""
    if not duration:
        return 0
    parts = re.findall(r"(\d+)([smhd])", str(duration))
    if not parts or "".join(n + u for n, u in parts) != str(duration):
        raise GameDayError(f"cannot read the duration {duration!r}")
    return sum(int(n) * UNITS[u] for n, u in parts)


def slug(heading: str) -> str:
    """GitHub's anchor for a Markdown heading."""
    text = re.sub(r"[^\w\- ]", "", heading.strip().lower())
    return text.replace(" ", "-")


def anchors(markdown: str) -> set[str]:
    return {slug(m.group(1)) for m in re.finditer(r"^#{1,6}\s+(.+?)\s*#*\s*$", markdown, re.MULTILINE)}


def rules(root: pathlib.Path) -> dict[str, list[dict]]:
    """Every alert by name: one entry per definition, with its `for:` and runbook_url."""
    found: dict[str, list[dict]] = {}
    for pattern in RULE_GLOBS:
        for path in sorted(root.glob(pattern)):
            doc = yaml_load(path) or {}
            for group in doc.get("groups") or []:
                for rule in group.get("rules") or []:
                    if "alert" in rule:
                        found.setdefault(rule["alert"], []).append(
                            {
                                "file": str(path.relative_to(root)),
                                "for": seconds(rule.get("for")),
                                "runbook": (rule.get("annotations") or {}).get("runbook_url"),
                            }
                        )
    return found


def runbook_problem(root: pathlib.Path, url: str) -> str | None:
    """Why a runbook_url does not resolve in this repository, or None."""
    if not url.startswith(REPO_URL):
        return f"runbook_url {url} is not a file in this repository"
    rel, _, anchor = url[len(REPO_URL) :].partition("#")
    path = root / rel
    if not path.is_file():
        return f"runbook_url names {rel}, which does not exist"
    if anchor and anchor not in anchors(path.read_text(encoding="utf-8")):
        return f"runbook_url names #{anchor}, which {rel} has no heading for"
    return None


def scenarios(root: pathlib.Path) -> list[dict]:
    doc = yaml_load(root / CATALOGUE) or {}
    days = doc.get("gamedays") if isinstance(doc, dict) else None
    if not days:
        raise GameDayError(f"{CATALOGUE} has no game days")
    return days


def check(root: pathlib.Path) -> list[str]:
    problems: list[str] = []
    known = rules(root)
    seen: set[str] = set()
    for day in scenarios(root):
        sid = str(day.get("id", "?"))
        where = f"{CATALOGUE}: {sid}"
        if not ID.match(sid):
            problems.append(f"{where}: an id is GD-NN")
        if sid in seen:
            problems.append(f"{where}: the id is used twice")
        seen.add(sid)
        for field in FIELDS:
            if field not in day:
                problems.append(f"{where}: missing {field!r}")
        if not day.get("inject"):
            problems.append(f"{where}: inject is empty, so nothing breaks")
        if not isinstance(day.get("revert", []), list):
            problems.append(f"{where}: revert is a list, [] for nothing to undo")
        recover = day.get("recover")
        if not isinstance(recover, int | float) or isinstance(recover, bool) or recover <= 0:
            problems.append(f"{where}: recover is a positive number of minutes")
        expect = day.get("expect") or []
        if not expect:
            problems.append(f"{where}: expect names no alert, so nothing is measured")
        for e in expect:
            name = (e or {}).get("alert")
            within = (e or {}).get("within")
            if name not in known:
                problems.append(f"{where}: {name} is in no rules file")
                continue
            if not isinstance(within, int | float) or isinstance(within, bool):
                problems.append(f"{where}: {name} needs a budget in minutes")
                continue
            slowest = max(d["for"] for d in known[name])
            if within * 60 <= slowest:
                problems.append(
                    f"{where}: {name} has a {within} min budget, but its rule waits {slowest // 60} min before firing"
                )
            for d in known[name]:
                if d["runbook"]:
                    why = runbook_problem(root, d["runbook"])
                    if why:
                        problems.append(f"{where}: {name} in {d['file']}: {why}")
    return problems


def render(root: pathlib.Path) -> str:
    """The catalogue as a table, for gen_docs; raises on any problem check finds."""
    problems = check(root)
    if problems:
        raise GameDayError("; ".join(problems))
    known = rules(root)
    out = [
        "| Game day | Host | Breaks | Must page | Runbook on the page | Recover in |",
        "| --- | --- | --- | --- | --- | --- |",
    ]
    for day in scenarios(root):
        pages, books = [], []
        for e in day["expect"]:
            pages.append(f"`{e['alert']}` in {e['within']} min")
            urls = sorted({d["runbook"] for d in known[e["alert"]] if d["runbook"]})
            books.append(
                ", ".join(
                    f"[{u[len(REPO_URL) :].split('/')[-1].split('#')[0]}](../../{u[len(REPO_URL) :]})" for u in urls
                )
                or "none: a gap"
            )
        out.append(
            f"| {day['id']} | {day['host']} | {day['title']} | {'<br>'.join(pages)} | "
            f"{'<br>'.join(books)} | {day['recover']} min |"
        )
    return "\n".join(out) + "\n"


def when(value: object) -> dt.datetime | None:
    if value is None:
        return None
    if isinstance(value, dt.datetime):
        return value if value.tzinfo else value.replace(tzinfo=dt.UTC)
    try:
        t = dt.datetime.fromisoformat(str(value))
    except ValueError as err:
        raise GameDayError(f"cannot read the time {value!r}") from err
    return t if t.tzinfo else t.replace(tzinfo=dt.UTC)


def minutes(a: dt.datetime, b: dt.datetime) -> str:
    return f"{(b - a).total_seconds() / 60:.1f} min"


def report(day: dict, record: dict) -> tuple[str, int]:
    """The results table for one run, and how many budgets it missed."""
    injected = when(record.get("injected"))
    if injected is None:
        raise GameDayError("the record has no injected time")
    paged = record.get("paged") or {}
    rows = ["| Measure | Budget | Took | Verdict |", "| --- | --- | --- | --- |"]
    misses = 0
    first = None
    for e in day["expect"]:
        at = when(paged.get(e["alert"]))
        if at is None:
            misses += 1
            rows.append(f"| `{e['alert']}` paged | {e['within']} min | never | missed |")
            continue
        first = at if first is None or at < first else first
        ok = at >= injected and (at - injected).total_seconds() <= e["within"] * 60
        misses += not ok
        rows.append(
            f"| `{e['alert']}` paged | {e['within']} min | {minutes(injected, at)} | {'met' if ok else 'missed'} |"
        )
    resolved = when(record.get("resolved"))
    if first is None or resolved is None:
        misses += 1
        rows.append(
            f"| Recovered after the page | {day['recover']} min | {'no page' if first is None else 'never'} | missed |"
        )
    else:
        ok = resolved >= first and (resolved - first).total_seconds() <= day["recover"] * 60
        misses += not ok
        rows.append(
            f"| Recovered after the page | {day['recover']} min | {minutes(first, resolved)} | {'met' if ok else 'missed'} |"
        )
    return "\n".join(rows) + "\n", misses


def self_test() -> int:
    # Every fixture tree goes under one directory, removed when the run ends.
    scratch = tempfile.TemporaryDirectory()

    rule_file = """groups:
  - name: g
    rules:
      - alert: Fast
        expr: up == 0
        for: 5m
        annotations:
          runbook_url: "https://github.com/Gerrrt/HomeLab/blob/main/docs/rb.md#fast-alert"
      - alert: Bare
        expr: up == 0
        for: 1h30m
"""
    catalogue = """gamedays:
  - id: GD-01
    title: t
    host: h
    impact: i
    inject: [stop]
    revert: [start]
    expect: [{alert: Fast, within: 10}]
    recover: 15
  - id: GD-02
    title: t2
    host: h
    impact: i
    inject: [stop]
    revert: []
    expect: [{alert: Bare, within: 95}]
    recover: 5
"""

    def tree(cat: str = catalogue, rb: str = "# RB\n\n## Fast alert\n", rf: str = rule_file) -> pathlib.Path:
        root = pathlib.Path(tempfile.mkdtemp(dir=scratch.name))
        for rel, text in (
            (CATALOGUE, cat),
            ("stacks/x/prometheus/rules/x.rules.yaml", rf),
            ("docs/rb.md", rb),
        ):
            (root / rel).parent.mkdir(parents=True, exist_ok=True)
            (root / rel).write_text(text, encoding="utf-8")
        return root

    def fails(needle: str, **kw: str) -> bool:
        return any(needle in p for p in check(tree(**kw)))

    def raises(fn) -> bool:
        try:
            fn()
        except GameDayError:
            return True
        return False

    good = tree()
    table = render(good)
    day = scenarios(good)[0]
    t0 = "2026-12-10T14:00:00Z"
    met, met_misses = report(
        day, {"injected": t0, "paged": {"Fast": "2026-12-10T14:06:30Z"}, "resolved": "2026-12-10T14:12:00Z"}
    )
    late, late_misses = report(
        day, {"injected": t0, "paged": {"Fast": "2026-12-10T14:11:00Z"}, "resolved": "2026-12-10T14:20:00Z"}
    )
    none, none_misses = report(day, {"injected": t0, "paged": {}, "resolved": None})
    slow, slow_misses = report(
        day, {"injected": t0, "paged": {"Fast": "2026-12-10T14:05:00Z"}, "resolved": "2026-12-10T14:30:00Z"}
    )
    cases = [
        ("the good catalogue passes", check(good) == []),
        ("a duration in parts is read", seconds("1h30m") == 5400),
        ("no for: is zero", seconds(None) == 0),
        ("a duration that is not one is refused", raises(lambda: seconds("5 minutes"))),
        ("a heading's anchor is GitHub's", "fast-alert" in anchors("## Fast alert\n")),
        ("the table links an alert's runbook", "[rb.md](../../docs/rb.md#fast-alert)" in table),
        ("an alert with no runbook_url shows the gap", "none: a gap" in table),
        ("a page and recovery inside budget are met", met_misses == 0 and "6.5 min | met" in met),
        ("a late page is missed", late_misses == 1 and "11.0 min | missed" in late),
        ("no page misses the page and the recovery", none_misses == 2 and "| never | missed |" in none),
        ("a slow recovery is missed", slow_misses == 1 and "25.0 min | missed" in slow),
        ("a record with no inject time is refused", raises(lambda: report(day, {"paged": {}}))),
        ("a time that is not one is refused", raises(lambda: report(day, {"injected": "soon"}))),
        # Negative fixtures: each must fail.
        ("an id not GD-NN fails", fails("an id is GD-NN", cat=catalogue.replace("GD-02", "G2"))),
        ("an id used twice fails", fails("used twice", cat=catalogue.replace("GD-02", "GD-01"))),
        ("an alert in no rules file fails", fails("Gone is in no rules file", cat=catalogue.replace("Fast", "Gone"))),
        (
            "a budget inside the rule's for: fails",
            fails("waits 5 min", cat=catalogue.replace("within: 10", "within: 5")),
        ),
        ("a runbook file that is missing fails", fails("does not exist", rf=rule_file.replace("rb.md", "gone.md"))),
        ("a runbook heading that is missing fails", fails("has no heading for", rb="# RB\n")),
        (
            "an empty inject fails",
            fails(
                "nothing breaks",
                cat=catalogue.replace("inject: [stop]\n    revert: [start]", "inject: []\n    revert: [start]"),
            ),
        ),
        ("a missing field fails", fails("missing 'impact'", cat=catalogue.replace("    impact: i\n", "", 1))),
        (
            "a recovery that is not minutes fails",
            fails("recover is a positive", cat=catalogue.replace("recover: 15", "recover: soon")),
        ),
        (
            "no expected alert fails",
            fails("expect names no alert", cat=catalogue.replace("expect: [{alert: Fast, within: 10}]", "expect: []")),
        ),
        ("an empty catalogue is refused", raises(lambda: check(tree(cat="gamedays: []\n")))),
        ("render refuses a catalogue check rejects", raises(lambda: render(tree(rb="# RB\n")))),
    ]
    failed = 0
    for name, ok in cases:
        failed += not ok
        print(f"  {'PASS' if ok else 'FAIL'} {name}")
    print(f"{len(cases) - failed}/{len(cases)} fixtures passed")
    scratch.cleanup()
    return 1 if failed else 0


def main(argv: list[str]) -> int:
    if "--self-test" in argv:
        return self_test()
    try:
        if argv[:1] == ["report"] and len(argv) == 2:
            record = yaml_load(pathlib.Path(argv[1])) or {}
            day = next((d for d in scenarios(REPO) if d.get("id") == record.get("scenario")), None)
            if day is None:
                print(f"gameday: {record.get('scenario')!r} is not in {CATALOGUE}", file=sys.stderr)
                return 2
            table, misses = report(day, record)
            print(table, end="")
            return 1 if misses else 0
        if argv:
            print(__doc__.split("\n\n")[1], file=sys.stderr)
            return 2
        problems = check(REPO)
    except GameDayError as err:
        print(f"gameday: {err}", file=sys.stderr)
        return 1
    for p in problems:
        print(f"gameday: {p}", file=sys.stderr)
    if problems:
        return 1
    print(f"gamedays OK — {len(scenarios(REPO))} scenarios agree with the rules")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
