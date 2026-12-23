#!/usr/bin/env python3
"""Write the inventory tables in the READMEs from the files they describe.

Usage:
  scripts/gen_docs.py              rewrite every GENERATED block (make docs)
  scripts/gen_docs.py --check      fail, with a diff, if any block is stale
  scripts/gen_docs.py --self-test  run the fixtures below

WHY THIS EXISTS

check_docs.py catches a document that disagrees with a config, and a person
then fixes the prose. For an inventory that is the wrong way round: the table
restates what the files already say, so the fix is always the same mechanical
edit, and until somebody makes it main is red. systemd/README.md had already
lost `homelab-workflow-state` when this was written: the unit was installed and
alerting, and the table that claims to be the schedule did not list it.

So an inventory table is written, not checked. The source file is the only
place to edit, `make docs` rewrites the block, and `--check` (in validate.sh
and CI) fails when somebody edited the source and not the table, or the table
and not the source.

WHAT IT OWNS, AND WHAT IT DOES NOT

Only text between markers:

  <!-- BEGIN GENERATED name (make docs; edit the sources, not this block) -->
  ...
  <!-- END GENERATED name -->

and the inline form `<!-- GEN name -->text<!-- /GEN -->`. Everything outside
the markers is hand-written: why a job exists, what to do when it goes stale,
the links. Prose is never generated.

It refuses, rather than guesses:
  - a marker name that is not in GENERATORS;
  - a BEGIN with no END, an END with no BEGIN, nesting, or one block twice;
  - a source with nothing to say (a unit with no Description=);
  - an OnCalendar= it cannot put into words, so the table never prints a
    schedule it did not understand;
  - a version or digest in the output, which check_docs.py bans from prose.

Rows are sorted and carry no dates, so the output depends on the files alone.

COVERAGE, FOR THE TABLES THAT ARE PROSE

Some inventories cannot be written: scripts/README.md's rows and
.github/OVERVIEW.md's say why a thing exists. For those this asserts only that
every source has a row, in COVERAGE below, and the fix is a row by hand.
"""

from __future__ import annotations

import argparse
import contextlib
import difflib
import functools
import io
import pathlib
import re
import subprocess
import sys
import tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent

BLOCK = re.compile(
    r"(?P<begin><!-- BEGIN GENERATED (?P<name>[\w:.-]+)[^>]*-->\n)"
    r"(?P<body>.*?)"
    r"(?P<end><!-- END GENERATED (?P=name) -->)",
    re.DOTALL,
)
INLINE = re.compile(r"(<!-- GEN (?P<name>[\w:.-]+) -->)(?P<body>.*?)(<!-- /GEN -->)", re.DOTALL)
ANY_BEGIN = re.compile(r"<!-- BEGIN GENERATED ([\w:.-]+)")
ANY_END = re.compile(r"<!-- END GENERATED ([\w:.-]+) -->")
INLINE_TOKEN = re.compile(r"<!-- GEN [\w:.-]+ -->|<!-- /GEN -->")
VERSIONISH = re.compile(r"@sha256:|\bv?\d+\.\d+\.\d+\b")

DAYS = {
    "Mon": "Monday",
    "Tue": "Tuesday",
    "Wed": "Wednesday",
    "Thu": "Thursday",
    "Fri": "Friday",
    "Sat": "Saturday",
    "Sun": "Sunday",
}


class GenError(Exception):
    """A source or marker this script will not paper over."""


def unit_value(path: pathlib.Path, key: str) -> list[str]:
    return [
        line.split("=", 1)[1].strip()
        for line in path.read_text().splitlines()
        if line.startswith(f"{key}=") and line.split("=", 1)[1].strip()
    ]


def when(spec: str) -> str:
    """One OnCalendar= value in the words the README uses, or GenError."""
    m = re.fullmatch(r"(?:(\w{3}) )?\*-\*-\* (\d\d):(\d\d)(?::00)?", spec)
    if m:
        day, hh, mm = m.groups()
        if day and day not in DAYS:
            raise GenError(f"unknown weekday in OnCalendar={spec}")
        return f"{DAYS[day] if day else 'daily'} {hh}:{mm}"
    # The first <weekday> of each month: days 1 to 7 hold exactly one.
    m = re.fullmatch(r"(\w{3}) \*-\*-01\.\.07 (\d\d):(\d\d)(?::00)?", spec)
    if m:
        day, hh, mm = m.groups()
        if day not in DAYS:
            raise GenError(f"unknown weekday in OnCalendar={spec}")
        return f"first {DAYS[day]} of the month {hh}:{mm}"
    m = re.fullmatch(r"\*-\*-\* \*:(\d\d)(?::00)?", spec)
    if m:
        return f"hourly, at :{m.group(1)}"
    m = re.fullmatch(r"\*:(\d\d?)/(\d\d?)", spec)
    if m:
        start, step = int(m.group(1)), int(m.group(2))
        text = f"every {step} min"
        return text if start == 0 else f"{text}, at :{start:02d}"
    raise GenError(f"OnCalendar={spec} has no wording here; add a rule to when()")


def timers(root: pathlib.Path, subdir: str) -> str:
    """The Unit | When | Does table for one directory of timer/service pairs."""
    rows = []
    directory = root / "systemd" / subdir if subdir else root / "systemd"
    for timer in sorted(directory.glob("*.timer")):
        service = timer.with_suffix(".service")
        rel = timer.relative_to(root)
        if not service.exists():
            raise GenError(f"{rel} has no .service beside it")
        cal = unit_value(timer, "OnCalendar")
        if len(cal) != 1:
            raise GenError(f"{rel} needs exactly one OnCalendar= (has {len(cal)})")
        desc = unit_value(service, "Description")
        if not desc:
            raise GenError(f"{service.relative_to(root)} has no Description=")
        does = re.sub(r"^HomeLab:\s*", "", desc[0])
        does = (does[:1].upper() + does[1:]).replace("|", "\\|")
        rows.append(f"| `{timer.stem}` | {when(cal[0])} | {does} |")
    if not rows:
        raise GenError(f"{directory.relative_to(root)} has no timers")
    return "| Unit | When | Does |\n| --- | --- | --- |\n" + "\n".join(rows) + "\n"


def services(root: pathlib.Path, stack: str) -> str:
    """The readiness table for one stack, from stacks/<stack>/services.yaml.

    check_services.py holds the ledger to compose.yaml; this only prints it.
    A null review prints as "not yet", so an unreviewed service is visible
    rather than blank.
    """
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
    from _deps import require_yaml

    path = root / "stacks" / stack / "services.yaml"
    if not path.is_file():
        raise GenError(f"{path.relative_to(root)} does not exist")
    rows = (require_yaml().safe_load(path.read_text()) or {}).get("services") or {}
    if not rows:
        raise GenError(f"{path.relative_to(root)} has no services")
    out = [
        "| Service | Holds | Data lives | Restore proven | Reviewed | Open |",
        "| --- | --- | --- | --- | --- | --- |",
    ]
    for name in sorted(rows):
        row = rows[name] or {}
        if not row.get("role"):
            raise GenError(f"{path.relative_to(root)}: {name} has no role")
        open_items = row.get("open") or []
        out.append(
            f"| `{name}` | {row.get('data', '?')} | {row.get('state', '?')} | "
            f"{row.get('restore_proven') or 'never'} | {row.get('review') or 'not yet'} | "
            f"{len(open_items) if open_items else '—'} |"
        )
    return "\n".join(out) + "\n"


def privacy(root: pathlib.Path) -> str:
    """The household data map, from stacks/sensitive/services.yaml and compose.yaml.

    check_services.py decides which services have a route off the host and
    holds the ledger's `holds` and `egress` to it; this prints the result, and
    lists last the routes no declared egress needs.
    """
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
    import check_services

    try:
        rows = check_services.privacy_rows(root)
    except (OSError, ValueError) as err:
        raise GenError(f"privacy: {err}") from err
    if not rows:
        raise GenError(f"{check_services.LEDGER} has no services")

    def cell(text: str) -> str:
        return text.replace("|", "\\|")

    routed = [r for r in rows if r["route"]]
    sending = [r for r in rows if r["egress"]]
    unneeded = [r for r in rows if r["unneeded"]]
    out = [
        (
            f"{len(rows)} services. {len(routed)} have a route off their host, {len(sending)} of them send "
            f"something out of the house, and {len(unneeded)} {'has' if len(unneeded) == 1 else 'have'} a route nothing they do needs."
        ),
        "",
        "| Service | Holds | Class | Kept | Route off the host | Sends out of the house |",
        "| --- | --- | --- | --- | --- | --- |",
    ]
    for r in rows:
        if not r["holds"]:
            raise GenError(f"{check_services.LEDGER}: {r['name']} has no holds")
        sends = "<br>".join(cell(e) for e in r["egress"]) or "nothing"
        route = "yes" if r["route"] else "no, internal networks only"
        out.append(f"| `{r['name']}` | {cell(r['holds'])} | {r['data']} | {r['state']} | {route} | {sends} |")
    out += ["", "Routes nothing needs:", ""]
    out += [f"- `{r['name']}` ({r['data']})" for r in unneeded] or ["- none"]
    return "\n".join(out) + "\n"


def gamedays(root: pathlib.Path) -> str:
    """The game-day catalogue as a table; gameday.py refuses one that disagrees with the rules."""
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
    import gameday

    try:
        return gameday.render(root)
    except (gameday.GameDayError, OSError) as err:
        raise GenError(f"gamedays: {err}") from err


def radar(root: pathlib.Path) -> str:
    """docs/radar.md's tables, from docs/radar.yaml (ADR-0198).

    check_radar.py owns the radar's rules; this only asks it to render, and
    turns its refusal into this script's.
    """
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
    import check_radar

    try:
        return check_radar.render(root)
    except check_radar.RadarError as err:
        raise GenError(str(err)) from err


@functools.cache
def _facts(root: pathlib.Path) -> dict[str, int]:
    """check_docs.py's counts for one tree, so the two scripts cannot count differently."""
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
    import check_docs

    f = dict(check_docs.facts(root))
    f["assertions"] = len(check_docs.registry(f))
    return f


def count(root: pathlib.Path, key: str, phrase: str) -> str:
    """One number with its noun: check_docs.py only sees a count that touches its noun."""
    n = _facts(root).get(key)
    if not n:
        raise GenError(f"count: {key} is {n}, so the documents would claim none")
    return f"{n} {phrase}"


def purchases(root: pathlib.Path) -> str:
    """README's outstanding purchases, from the roadmap's buy table."""
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
    import check_docs

    counts = check_docs.buy_counts(root)
    if counts is None:
        raise GenError("docs/roadmap.md has no table under 'Everything still to buy'")
    now, later = counts
    return f"{now} item{'' if now == 1 else 's'} now, {later} later"


def root_services(_root: pathlib.Path) -> str:
    """How many services run as root, from the exemptions check_compose_health.py holds."""
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
    import check_compose_health

    n = sum("root" in rules for rules in check_compose_health.HARDENING_EXEMPT.values())
    return f"{n} services"


def networks(root: pathlib.Path, stack: str) -> str:
    """One stack's Docker networks and their members, from its compose.yaml.

    Only networks the file declares: a service on the implicit `default` is a
    tool behind a profile, not part of the running stack.
    """
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
    from _deps import require_yaml

    rel = f"stacks/{stack}/compose.yaml"
    try:
        compose = require_yaml().safe_load((root / rel).read_text())
    except OSError as err:
        raise GenError(f"networks: {err}") from err
    declared = compose.get("networks") or {}
    if not declared:
        raise GenError(f"{rel} declares no networks")
    out = ["| Network | Members | Route out |", "| --- | --- | --- |"]
    for net, options in declared.items():
        members = sorted(n for n, svc in compose["services"].items() if net in (svc.get("networks") or ()))
        if not members:
            raise GenError(f"{rel}: no service joins the network {net}")
        route = "no, internal" if (options or {}).get("internal") else "yes"
        out.append(f"| `{net}` | {', '.join(f'`{m}`' for m in members)} | {route} |")
    return "\n".join(out) + "\n"


GENERATORS = {
    "radar": radar,
    "count:alert-rules": lambda root: count(root, "total_rules", "alert rules"),
    "count:metric-rules": lambda root: count(root, "prometheus_rules", "metric-based"),
    "count:log-rules": lambda root: count(root, "loki_rules", "log-based"),
    "count:dashboards": lambda root: count(root, "dashboards", "provisioned dashboards"),
    "count:panels": lambda root: count(root, "panels", "panels"),
    "count:adrs": lambda root: count(root, "adrs", "ADRs"),
    "count:runbooks": lambda root: count(root, "runbooks", "runbooks"),
    "count:assertions": lambda root: count(root, "assertions", "assertions"),
    "count:purchases": purchases,
    "count:root-services": root_services,
    "networks:observability": lambda root: networks(root, "observability"),
    "networks:lab": lambda root: networks(root, "lab"),
    "timers:monitoring": lambda root: timers(root, ""),
    "timers:sensitive": lambda root: timers(root, "sensitive"),
    "services:sensitive": lambda root: services(root, "sensitive"),
    "privacy": privacy,
    "gamedays": gamedays,
}


def alert_guide(root: pathlib.Path) -> str:
    """The wall's and Glance's alert guide, from the alert rules (alert_guide.py)."""
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
    import alert_guide as guide

    try:
        return guide.render(root)
    except guide.GuideError as err:
        raise GenError(f"alert-guide: {err}") from err


def maintenance_facts(root: pathlib.Path) -> str:
    """Glance's patch rings, VEX lapse dates and game days (maintenance_facts.py)."""
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
    import maintenance_facts as facts

    try:
        return facts.render(root)
    except facts.FactsError as err:
        raise GenError(f"maintenance-facts: {err}") from err


# Whole files, not blocks: data a page reads, written from its sources the
# same way. Each is overwritten by `make docs` and compared by --check.
FILES = {
    "stacks/sensitive/wall/alert-guide.json": alert_guide,
    "stacks/sensitive/wall/maintenance.json": maintenance_facts,
}

# Inventories whose rows are curated prose, so they are not written, only
# required to be complete: every source matched here must be named, in
# backticks, somewhere in its README. scripts/README.md's "Does" column and
# .github/OVERVIEW.md's "Jobs" column say why a thing exists, which no header
# can generate; what drifts is a new file with no row at all. When this was
# written, four had none: cloud-setup.sh, collect-workflow-state.py, the
# homelab-wazuh-posture-state agent timer, and scorecard.yml.
#
#   (README, glob relative to the repository, how a match is named)
COVERAGE = (
    ("scripts/README.md", "scripts/*.sh", "name"),
    ("scripts/README.md", "scripts/*.py", "name"),
    ("systemd/README.md", "systemd/**/*.timer", "stem"),
    (".github/OVERVIEW.md", ".github/workflows/*.yml", "name"),
    (".github/OVERVIEW.md", ".github/workflows/*.yaml", "name"),
)


def tracked(root: pathlib.Path, pattern: str) -> list[pathlib.Path]:
    """Files matching the glob that git tracks (every match, outside a repo)."""
    found = sorted(p for p in root.glob(pattern) if p.is_file())
    try:
        out = subprocess.run(
            ["git", "-C", str(root), "ls-files", "-z"], check=True, capture_output=True, text=True
        ).stdout
    except (OSError, subprocess.CalledProcessError):
        return found
    names = set(out.split("\0"))
    if not names - {""}:
        return found
    return [p for p in found if str(p.relative_to(root)) in names]


def coverage(root: pathlib.Path) -> list[str]:
    problems = []
    for readme, pattern, how in COVERAGE:
        text = (root / readme).read_text()
        for path in tracked(root, pattern):
            name = path.stem if how == "stem" else path.name
            if f"`{name}`" not in text:
                problems.append(f"{readme} has no row naming `{name}` ({path.relative_to(root)})")
    return problems


def markdown_files(root: pathlib.Path) -> list[pathlib.Path]:
    try:
        out = subprocess.run(
            ["git", "-C", str(root), "ls-files", "-z", "--", "*.md"],
            check=True,
            capture_output=True,
            text=True,
        ).stdout
        names = [n for n in out.split("\0") if n]
    except (OSError, subprocess.CalledProcessError):
        names = [str(p.relative_to(root)) for p in root.rglob("*.md")]
    return [root / n for n in sorted(names) if (root / n).is_file()]


def check_markers(text: str, rel: str) -> None:
    begins = ANY_BEGIN.findall(text)
    ends = ANY_END.findall(text)
    for name in set(begins) | set(ends):
        if begins.count(name) != ends.count(name):
            raise GenError(f"{rel}: GENERATED {name} has unbalanced markers")
        if begins.count(name) > 1:
            raise GenError(f"{rel}: GENERATED {name} appears more than once")
    matched = [m.group("name") for m in BLOCK.finditer(text)]
    if sorted(matched) != sorted(begins):
        raise GenError(f"{rel}: GENERATED blocks are nested or out of order")
    for m in BLOCK.finditer(text):
        if ANY_BEGIN.search(m.group("body")):
            raise GenError(f"{rel}: GENERATED {m.group('name')} contains another block")
    # The inline form must alternate open, close, open, close. An open with no
    # close would leave its stale text in place and pass --check; an open
    # closed by a LATER span's close would swallow the prose between them.
    expect_open = True
    for token in INLINE_TOKEN.findall(text):
        is_open = token != "<!-- /GEN -->"
        if is_open != expect_open:
            what = "a <!-- GEN --> inside another" if is_open else "a <!-- /GEN --> with no <!-- GEN -->"
            raise GenError(f"{rel}: {what}")
        expect_open = not expect_open
    if not expect_open:
        raise GenError(f"{rel}: a <!-- GEN --> with no <!-- /GEN -->")
    for m in INLINE.finditer(text):
        if "\n\n" in m.group("body"):
            raise GenError(f"{rel}: inline GEN {m.group('name')} spans a paragraph break; use a BEGIN/END block")


def render(text: str, rel: str, root: pathlib.Path) -> str:
    check_markers(text, rel)

    def body(name: str) -> str:
        if name not in GENERATORS:
            raise GenError(f"{rel}: no generator called {name!r}")
        out = GENERATORS[name](root)
        if VERSIONISH.search(out):
            raise GenError(f"{rel}: {name} would print a version or digest")
        return out

    text = BLOCK.sub(lambda m: m.group("begin") + body(m.group("name")) + m.group("end"), text)
    return INLINE.sub(lambda m: m.group(1) + body(m.group("name")).strip() + m.group(4), text)


def sync_file(root: pathlib.Path, rel: str, new: str, write: bool) -> int:
    """Write, or show the diff to, one generated file; 1 if it was stale."""
    path = root / rel
    old = path.read_text() if path.is_file() else ""
    if new == old:
        return 0
    if write:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(new)
        print(f"wrote {rel}")
    else:
        sys.stdout.writelines(difflib.unified_diff(old.splitlines(True), new.splitlines(True), rel, rel))
    return 1


def run(root: pathlib.Path, write: bool) -> int:
    stale = 0
    for path in markdown_files(root):
        text = path.read_text()
        if "GENERATED" not in text and "<!-- GEN " not in text and "<!-- /GEN -->" not in text:
            continue
        rel = str(path.relative_to(root))
        new = render(text, rel, root)
        if new == text:
            continue
        stale += 1
        if write:
            path.write_text(new)
            print(f"wrote {rel}")
        else:
            sys.stdout.writelines(difflib.unified_diff(text.splitlines(True), new.splitlines(True), rel, rel))
    for rel, make in FILES.items():
        stale += sync_file(root, rel, make(root), write)
    missing = coverage(root)
    for line in missing:
        print(f"gen_docs: {line}", file=sys.stderr)
    if missing:
        print("add a row for each, by hand: these tables are prose, not generated", file=sys.stderr)
    if stale and not write:
        print(f"\n{stale} file(s) have stale GENERATED blocks: run `make docs`", file=sys.stderr)
        return 1
    return 1 if missing else 0


def self_test() -> int:
    service = "[Unit]\nDescription=HomeLab: back up the {x}\n"

    def tree(d: pathlib.Path, units: dict[str, tuple[str, str | None]]) -> None:
        (d / "systemd" / "sensitive").mkdir(parents=True)
        for name, (cal, desc) in units.items():
            (d / "systemd" / f"{name}.timer").write_text(f"[Timer]\nOnCalendar={cal}\n")
            if desc is not None:
                (d / "systemd" / f"{name}.service").write_text(service.format(x=desc))

    good = {"b-job": ("Sat *-*-* 03:30:00", "vault"), "a-job": ("*:5/15", "x | y")}
    doc = (
        "# t\n\nHand prose.\n\n<!-- BEGIN GENERATED timers:monitoring (edit units) -->\n"
        "| stale |\n<!-- END GENERATED timers:monitoring -->\n\nMore prose.\n"
    )
    cases: list[tuple[str, bool]] = []

    def raises(fn) -> bool:
        try:
            fn()
        except GenError:
            return True
        return False

    with tempfile.TemporaryDirectory() as d:
        root = pathlib.Path(d)
        tree(root, good)
        out = render(doc, "README.md", root)
        cases += [
            ("rows are sorted by unit", out.index("a-job") < out.index("b-job")),
            ("a weekly timer is worded", "| Saturday 03:30 |" in out),
            ("an offset quarter-hour is worded", "| every 15 min, at :05 |" in out),
            (
                "a first-weekday-of-the-month timer is worded",
                when("Sun *-*-01..07 07:15:00") == "first Sunday of the month 07:15",
            ),
            ("an unknown weekday in a monthly timer is refused", raises(lambda: when("Xyz *-*-01..07 07:15:00"))),
            ("the HomeLab: prefix goes, the first letter is raised", "| Back up the vault |" in out),
            ("a pipe in a description is escaped", "x \\| y" in out),
            ("prose outside the markers is kept", "Hand prose." in out and "More prose." in out),
            ("the stale body is replaced", "| stale |" not in out),
            ("a second render changes nothing", render(out, "README.md", root) == out),
            ("an unknown block fails", raises(lambda: render(doc.replace("monitoring", "nope"), "R", root))),
            ("a BEGIN with no END fails", raises(lambda: render(doc.split("<!-- END")[0], "R", root))),
            ("a block twice fails", raises(lambda: render(doc + doc, "R", root))),
            ("an empty directory fails", raises(lambda: timers(root, "sensitive"))),
        ]
        inline = render("We run <!-- GEN timers:monitoring -->old<!-- /GEN --> now.", "R", root)
        cases.append(("an inline span is filled", "old" not in inline and "a-job" in inline))
        cases += [
            (
                "an inline open with no close fails",
                raises(lambda: render("a <!-- GEN timers:monitoring -->stale\n", "R", root)),
            ),
            ("an inline close with no open fails", raises(lambda: render("a <!-- /GEN --> b\n", "R", root))),
            (
                "an inline open closed by a later span's close fails",
                raises(
                    lambda: render(
                        "<!-- GEN timers:monitoring -->old\nprose\n<!-- GEN timers:sensitive -->y<!-- /GEN -->",
                        "R",
                        root,
                    )
                ),
            ),
            (
                "an inline span across a paragraph break fails",
                raises(lambda: render("<!-- GEN timers:monitoring -->a\n\nb<!-- /GEN -->", "R", root)),
            ),
        ]
        GENERATORS["fx:versioned"] = lambda _root: "| image 1.2.3 |\n"
        try:
            cases.append(
                (
                    "a version in the output fails",
                    raises(lambda: render(doc.replace("timers:monitoring", "fx:versioned"), "R", root)),
                )
            )
        finally:
            del GENERATORS["fx:versioned"]

    for label, units in [
        ("a timer with no service fails", {"x": ("*-*-* 04:00:00", None)}),
        ("a schedule with no wording fails", {"x": ("Mon..Fri 04:00", "x")}),
        ("an unknown weekday fails", {"x": ("Xyz *-*-* 04:00:00", "x")}),
    ]:
        with tempfile.TemporaryDirectory() as d:
            root = pathlib.Path(d)
            tree(root, units)
            cases.append((label, raises(lambda root=root: timers(root, ""))))
    with tempfile.TemporaryDirectory() as d:
        root = pathlib.Path(d)
        tree(root, {"x": ("*-*-* 04:00:00", "x")})
        (root / "systemd" / "x.service").write_text("[Unit]\n")
        cases.append(("a service with no Description= fails", raises(lambda: timers(root, ""))))

    with tempfile.TemporaryDirectory() as d:
        root = pathlib.Path(d)
        (root / "scripts").mkdir()
        (root / "systemd" / "agent").mkdir(parents=True)
        (root / ".github" / "workflows").mkdir(parents=True)
        for f in ("scripts/a.sh", "scripts/b.py", "systemd/agent/homelab-x.timer", ".github/workflows/ci.yml"):
            (root / f).write_text("")
        (root / "scripts" / "README.md").write_text("| `a.sh`, `b.py` | x |\n")
        (root / "systemd" / "README.md").write_text("| `homelab-x` | x |\n")
        (root / ".github" / "OVERVIEW.md").write_text("| [`ci.yml`](workflows/ci.yml) |\n")
        cases.append(("every source named passes coverage", coverage(root) == []))
        (root / "scripts" / "c.sh").write_text("")
        (root / "systemd" / "agent" / "homelab-y.timer").write_text("")
        (root / ".github" / "workflows" / "new.yml").write_text("")
        (root / ".github" / "workflows" / "other.yaml").write_text("")
        got = " ".join(coverage(root))
        cases += [
            ("a script with no row fails", "`c.sh`" in got),
            ("an agent timer with no row fails", "`homelab-y`" in got),
            ("a workflow with no row fails", "`new.yml`" in got),
            ("a .yaml workflow with no row fails too", "`other.yaml`" in got),
            ("a name inside a longer one does not count", "`a.sh`" not in got),
        ]
        (root / "scripts" / "README.md").write_text("| `a.sh`, `b.py` | uses a.sh.bak and c.sh in prose |\n")
        cases.append(("an unquoted mention is not a row", "`c.sh`" in " ".join(coverage(root))))

    with tempfile.TemporaryDirectory() as d:
        root = pathlib.Path(d)
        (root / "stacks" / "x").mkdir(parents=True)
        cases.append(("a stack with no services.yaml fails", raises(lambda: services(root, "x"))))
        (root / "stacks" / "x" / "services.yaml").write_text(
            "services:\n  b: {role: r, data: none, state: none, review: 2026-11-30, open: [one]}\n"
            "  a: {role: r, data: secret, state: volumes, restore_proven: null, review: null, open: []}\n"
        )
        table = services(root, "x")
        cases += [
            ("ledger rows are sorted", table.index("`a`") < table.index("`b`")),
            ("an unreviewed service says not yet", "| never | not yet | — |" in table),
            ("a reviewed one shows its date and open count", "| 2026-11-30 | 1 |" in table),
        ]
        (root / "stacks" / "x" / "services.yaml").write_text("services:\n  a: {data: none}\n")
        cases.append(("a row with no role fails", raises(lambda: services(root, "x"))))

    with tempfile.TemporaryDirectory() as d:
        root = pathlib.Path(d)
        tier = root / "stacks" / "sensitive"
        tier.mkdir(parents=True)
        (tier / "compose.yaml").write_text(
            "services:\n  web: {}\n  db: {networks: [back]}\n  idle: {}\n  gone: {}\nnetworks:\n  back: {internal: true}\n"
        )
        (tier / "services.yaml").write_text("services: {}\n")
        cases.append(("an empty ledger fails", raises(lambda: privacy(root))))
        (tier / "services.yaml").write_text(
            "services:\n  web: {data: personal, state: none, holds: a | b, egress: [one, two]}\n"
            "  db: {data: personal, state: volumes, holds: rows, egress: []}\n"
            "  idle: {data: none, state: none, holds: nothing, egress: []}\n"
        )
        mapped = privacy(root)
        cases += [
            ("the map counts routes, senders and unneeded routes", mapped.startswith("3 services. 2 have a route")),
            (
                "one sender and one unneeded route are counted",
                "1 of them send something out" in mapped and "1 has a route" in mapped,
            ),
            ("a pipe in a cell is escaped", "a \\| b" in mapped),
            ("several destinations share a cell", "| one<br>two |" in mapped),
            (
                "an internal-only service says so",
                "`db` | rows | personal | volumes | no, internal networks only | nothing |" in mapped,
            ),
            ("a route nothing needs is listed", "- `idle` (none)" in mapped and "- `web`" not in mapped),
        ]
        (tier / "services.yaml").write_text("services:\n  db: {data: personal, state: volumes, egress: []}\n")
        cases.append(("a row with no holds fails", raises(lambda: privacy(root))))
        (tier / "services.yaml").write_text("services:\n  db: {data: none, state: none, holds: x, egress: []}\n")
        cases.append(("no unneeded route prints none", "- none" in privacy(root)))

    with tempfile.TemporaryDirectory() as d:
        root = pathlib.Path(d)
        compose = root / "stacks" / "x" / "compose.yaml"
        compose.parent.mkdir(parents=True)
        cases.append(("a stack with no compose.yaml has no networks table", raises(lambda: networks(root, "x"))))
        compose.write_text(
            "services:\n  b: {networks: [front]}\n  a: {networks: {front: {aliases: [z]}, back: {}}}\n  tool: {}\n"
            "networks:\n  front:\n  back: {internal: true}\n"
        )
        table = networks(root, "x")
        cases += [
            ("members are sorted, and a network map counts like a list", "| `front` | `a`, `b` | yes |" in table),
            ("an internal network has no route out", "| `back` | `a` | no, internal |" in table),
            ("a service on no declared network is left out", "tool" not in table),
        ]
        compose.write_text("services:\n  a: {}\nnetworks:\n  lonely: {}\n")
        cases.append(("a network nothing joins fails", raises(lambda: networks(root, "x"))))
        compose.write_text("services:\n  a: {}\n")
        cases.append(("a stack that declares no networks fails", raises(lambda: networks(root, "x"))))

    with tempfile.TemporaryDirectory() as d:
        root = pathlib.Path(d)
        (root / "docs").mkdir()
        roadmap = root / "docs" / "roadmap.md"
        roadmap.write_text("# r\n\n## Other\n")
        cases.append(("a roadmap with no buy table fails", raises(lambda: purchases(root))))
        table = "## Everything still to buy\n\n| Item | Gate |\n| --- | --- |\n| a | Now |\n"
        roadmap.write_text(table)
        cases.append(("one purchase is singular", purchases(root) == "1 item now, 0 later"))
        roadmap.write_text(table + "| b | Now |\n\n**One more, later:** c.\n")
        cases.append(("rows and gated purchases are counted apart", purchases(root) == "2 items now, 1 later"))

    with tempfile.TemporaryDirectory() as d:
        cases.append(("a tree with no game-day catalogue fails", raises(lambda: gamedays(pathlib.Path(d)))))
    here = pathlib.Path(__file__).resolve().parent.parent
    cases.append(("the game-day table has a row per scenario", gamedays(here).count("| GD-") >= 1))
    cases += [
        (
            "a count sits beside its noun",
            re.fullmatch(r"[1-9]\d* alert rules", count(here, "total_rules", "alert rules")) is not None,
        ),
        ("a count of nothing fails", raises(lambda: count(here, "no-such-fact", "x"))),
        ("the assertions are the checker's registry", _facts(here)["assertions"] > 1),
        ("root services come from the exemptions", re.fullmatch(r"[1-9]\d* services", root_services(here)) is not None),
    ]
    cases.append(("the alert guide has an entry per paging rule", '"SiteDown"' in alert_guide(here)))
    cases.append(("the maintenance facts name each ring's hosts", '"trinity"' in maintenance_facts(here)))
    with tempfile.TemporaryDirectory() as d:
        root = pathlib.Path(d)
        cases.append(("a tree with no alert rules fails the guide", raises(lambda: alert_guide(root))))
        cases.append(("a tree with no patch rings fails the facts", raises(lambda: maintenance_facts(root))))
        with contextlib.redirect_stdout(io.StringIO()) as shown:
            first = sync_file(root, "a/b.json", "{}\n", write=False)
        cases.append(("a missing generated file is stale and not written", first == 1 and not (root / "a").exists()))
        cases.append(("--check shows the diff of a stale file", "+{}" in shown.getvalue()))
        with contextlib.redirect_stdout(io.StringIO()):
            wrote = sync_file(root, "a/b.json", "{}\n", write=True)
        cases.append(("make docs writes a stale file", wrote == 1 and (root / "a/b.json").read_text() == "{}\n"))
        cases.append(("a current generated file is left alone", sync_file(root, "a/b.json", "{}\n", write=False) == 0))

    failed = [label for label, ok in cases if not ok]
    for label, ok in cases:
        print(f"  {'PASS' if ok else 'FAIL'} {label}")
    print(f"{len(cases) - len(failed)}/{len(cases)} fixtures passed")
    return 1 if failed else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true", help="fail if a block is stale")
    mode.add_argument("--self-test", action="store_true", help="run the fixtures")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    try:
        return run(REPO, write=not args.check)
    except GenError as err:
        print(f"gen_docs: {err}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
