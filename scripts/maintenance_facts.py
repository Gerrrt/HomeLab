#!/usr/bin/env python3
"""Write the dates Glance's Maintenance page shows, from the repository.

Usage:
  scripts/maintenance_facts.py              print the facts (gen_docs.py writes them)
  scripts/maintenance_facts.py --self-test  run the fixtures below

WHY THIS EXISTS

Three things the estate keeps on a calendar live only in this repository, not
in Prometheus, so Glance could not show them:

  rings      which patch ring each Linux host is on, when its security
             updates run and whether it reboots itself, from the HOST_RING
             table and the two case blocks of scripts/configure-patching.sh
             (ADR-0160)
  vex        each VEX statement in vex/, the day it was dated and the day it
             lapses: check_vex.py stops applying one MAX_AGE_DAYS after its
             timestamp (ADR-0186), and the finding it answered comes back
  gamedays   how many scenarios gamedays/catalogue.yaml holds, each game-day
             record in docs/exercises/, and the day the next one is due:
             ADR-0200 asks for one a quarter, so the end of the quarter after
             the last run's. With no run yet there is no date to give.

This writes `stacks/sensitive/wall/maintenance.json`, which trinity's Caddy
serves beside the wall page and Glance fetches. Each date is also given in
Unix seconds, so a template can compare it with Prometheus's time(). Nothing
in it depends on the day it is written, so gen_docs.py --check stays stable.
"""

from __future__ import annotations

import datetime as dt
import json
import pathlib
import re
import sys
import tempfile

# PyYAML from the one pinned bootstrap, scripts/_deps.py (#848).
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from _deps import require_yaml

REPO = pathlib.Path(__file__).resolve().parent.parent
PATCHING = "scripts/configure-patching.sh"
VEX_DIR = "vex"
CATALOGUE = "gamedays/catalogue.yaml"
EXERCISES = "docs/exercises"
OUTPUT = "stacks/sensitive/wall/maintenance.json"
GAMEDAY_FILE = re.compile(r"^(\d{4}-\d{2}-\d{2})-gameday-gd-(\d+)\.md$")


class FactsError(Exception):
    pass


def source(root: pathlib.Path, rel: str) -> str:
    """A source file's text, or FactsError naming the one that is missing."""
    path = root / rel
    if not path.is_file():
        raise FactsError(f"{rel}: not found")
    return path.read_text(encoding="utf-8")


def max_age_days(root: pathlib.Path) -> int:
    """check_vex.py's MAX_AGE_DAYS, read from the file so the two cannot differ."""
    m = re.search(r"^MAX_AGE_DAYS = (\d+)$", source(root, "scripts/check_vex.py"), re.MULTILINE)
    if not m:
        raise FactsError("scripts/check_vex.py: no `MAX_AGE_DAYS = N` line")
    return int(m.group(1))


def case_block(text: str, func: str) -> dict[str, str]:
    """`N) printf 'VALUE' ;;` lines of one shell function's case block."""
    m = re.search(rf"^{func}\(\) \{{.*?^\}}", text, re.MULTILINE | re.DOTALL)
    if not m:
        raise FactsError(f"{PATCHING}: no {func}()")
    found = dict(re.findall(r"^\s*(\d+)\) printf '([^']*)' ;;", m.group(0), re.MULTILINE))
    if not found:
        raise FactsError(f"{PATCHING}: {func}() has no `N) printf '...' ;;` cases")
    return found


def rings(root: pathlib.Path) -> dict:
    text = source(root, PATCHING)
    m = re.search(r"^declare -A HOST_RING=\((.*?)^\)", text, re.MULTILINE | re.DOTALL)
    if not m:
        raise FactsError(f"{PATCHING}: no `declare -A HOST_RING=(...)`")
    table = re.findall(r"\[([A-Za-z0-9_-]+)\]=(\d+)", m.group(1))
    if not table:
        raise FactsError(f"{PATCHING}: HOST_RING names no host")
    calendar, reboot = case_block(text, "ring_calendar"), case_block(text, "ring_reboot")
    out = {}
    for host, ring in table:
        if ring not in calendar or ring not in reboot:
            raise FactsError(f"{PATCHING}: {host} is on ring {ring}, which has no calendar or reboot case")
        # systemd's OnCalendar: "*-*-* 03:30" is daily, "Thu *-*-* 03:30" weekly.
        when = calendar[ring].replace("*-*-* ", "")
        updates = f"daily {when}" if re.fullmatch(r"\d\d:\d\d", when) else when
        r = reboot[ring].split()
        out[host] = {"ring": int(ring), "updates": updates, "reboot": r[1] if r[0] == "true" else None}
    return dict(sorted(out.items(), key=lambda kv: (kv[1]["ring"], kv[0])))


def unix(day: dt.date) -> int:
    return int(dt.datetime(day.year, day.month, day.day, tzinfo=dt.UTC).timestamp())


def vex(root: pathlib.Path) -> list[dict]:
    keep = max_age_days(root)
    out = []
    for path in sorted((root / VEX_DIR).glob("*.openvex.json")):
        doc = json.loads(path.read_text(encoding="utf-8"))
        image = path.name.removesuffix(".openvex.json")
        for st in doc.get("statements") or []:
            stamp = st.get("timestamp") or doc.get("timestamp")
            try:
                dated = dt.datetime.fromisoformat(str(stamp)).date()
            except ValueError as err:
                raise FactsError(f"{VEX_DIR}/{path.name}: timestamp {stamp!r} is not RFC 3339") from err
            lapses = dated + dt.timedelta(days=keep)
            out.append(
                {
                    "image": image,
                    "cve": (st.get("vulnerability") or {}).get("name", ""),
                    "dated": dated.isoformat(),
                    "lapses": lapses.isoformat(),
                    "lapses_unix": unix(lapses),
                }
            )
    return sorted(out, key=lambda v: (v["lapses"], v["image"], v["cve"]))


def quarter_end(day: dt.date, ahead: int = 0) -> dt.date:
    q = (day.month - 1) // 3 + ahead
    year, q = day.year + q // 4, q % 4
    first_of_next = dt.date(year + (q == 3), 1 if q == 3 else 3 * (q + 1) + 1, 1)
    return first_of_next - dt.timedelta(days=1)


def gamedays(root: pathlib.Path) -> dict:
    doc = require_yaml().safe_load(source(root, CATALOGUE)) or {}
    runs = []
    for path in sorted((root / EXERCISES).glob("*.md")):
        m = GAMEDAY_FILE.match(path.name)
        if m:
            runs.append(
                {"date": m.group(1), "scenario": f"GD-{int(m.group(2)):02d}", "file": f"{EXERCISES}/{path.name}"}
            )
    last = runs[-1]["date"] if runs else None
    due = quarter_end(dt.date.fromisoformat(last), 1) if last else None
    return {
        "scenarios": len(doc.get("gamedays") or []),
        "runs": runs,
        "last": last,
        "due_by": due.isoformat() if due else None,
        "due_by_unix": unix(due) if due else None,
    }


def render(root: pathlib.Path) -> str:
    facts = {
        "_": "Written by scripts/maintenance_facts.py through `make docs`, from the repository. Do not edit.",
        "rings": rings(root),
        "vex": vex(root),
        "gamedays": gamedays(root),
    }
    return json.dumps(facts, indent=1, ensure_ascii=False) + "\n"


def self_test() -> int:
    patching = """declare -A HOST_RING=(
  [odin]=0
  [prometheus]=1 [oracle]=1
  [trinity]=2
)
ring_calendar() {
  case "$1" in
    0) printf '*-*-* 03:30' ;;
    1) printf 'Thu *-*-* 03:30' ;;
    2) printf 'Sun *-*-* 04:00' ;;
    *) return 1 ;;
  esac
}
ring_reboot() {
  case "$1" in
    0) printf 'true 04:00' ;;
    1) printf 'true 04:15' ;;
    2) printf 'false' ;;
    *) return 1 ;;
  esac
}
"""
    vexdoc = {
        "timestamp": "2026-12-01T00:00:00Z",
        "statements": [
            {"vulnerability": {"name": "CVE-1"}, "timestamp": "2026-12-07T00:00:00Z"},
            {"vulnerability": {"name": "CVE-2"}},
        ],
    }

    def tree(d: pathlib.Path, patch: str = patching, exercises=(), vexes=None, max_age="180") -> pathlib.Path:
        for sub in ("scripts", "vex", "gamedays", "docs/exercises"):
            (d / sub).mkdir(parents=True, exist_ok=True)
        (d / PATCHING).write_text(patch, encoding="utf-8")
        (d / "scripts/check_vex.py").write_text(f"MAX_AGE_DAYS = {max_age}\n", encoding="utf-8")
        for name, doc in (vexes if vexes is not None else {"glance": vexdoc}).items():
            (d / VEX_DIR / f"{name}.openvex.json").write_text(json.dumps(doc), encoding="utf-8")
        (d / CATALOGUE).write_text("gamedays:\n  - id: GD-01\n  - id: GD-02\n", encoding="utf-8")
        for name in exercises:
            (d / EXERCISES / name).write_text("# x\n", encoding="utf-8")
        return d

    def raises(fn) -> bool:
        try:
            fn()
        except FactsError:
            return True
        return False

    cases = []
    with tempfile.TemporaryDirectory() as tmp:
        d = tree(pathlib.Path(tmp) / "ok", exercises=("2026-12-20-gameday-gd-01.md", "2026-11-30-restore.md"))
        f = json.loads(render(d))
        cases += [
            (
                "a canary updates daily and reboots",
                f["rings"]["odin"] == {"ring": 0, "updates": "daily 03:30", "reboot": "04:00"},
            ),
            ("a weekly ring keeps its day", f["rings"]["oracle"]["updates"] == "Thu 03:30"),
            ("ring 2 never reboots itself", f["rings"]["trinity"]["reboot"] is None),
            ("hosts come in ring order", list(f["rings"]) == ["odin", "oracle", "prometheus", "trinity"]),
            (
                "a statement lapses MAX_AGE_DAYS after its own timestamp",
                [v["lapses"] for v in f["vex"] if v["cve"] == "CVE-1"] == ["2027-06-05"],
            ),
            (
                "a statement with no timestamp takes the document's",
                [v["dated"] for v in f["vex"] if v["cve"] == "CVE-2"] == ["2026-12-01"],
            ),
            ("the soonest to lapse comes first", f["vex"][0]["cve"] == "CVE-2"),
            ("the lapse is also in Unix seconds", f["vex"][0]["lapses_unix"] == unix(dt.date(2027, 5, 30))),
            ("only game-day records count as runs", [r["scenario"] for r in f["gamedays"]["runs"]] == ["GD-01"]),
            ("the next is due by the end of the following quarter", f["gamedays"]["due_by"] == "2027-03-31"),
            ("the catalogue's scenarios are counted", f["gamedays"]["scenarios"] == 2),
        ]
        none = json.loads(render(tree(pathlib.Path(tmp) / "none")))
        cases.append(
            ("no run yet gives no due date", none["gamedays"]["last"] is None and none["gamedays"]["due_by"] is None)
        )
        cases.append(("a Q3 run is due by the end of Q4", quarter_end(dt.date(2026, 8, 1), 1) == dt.date(2026, 12, 31)))
        with tempfile.TemporaryDirectory() as empty:
            cases.append(("a tree with no patching script names it", raises(lambda: render(pathlib.Path(empty)))))
        cases.append(
            ("a Q4 run is due by the end of next Q1", quarter_end(dt.date(2026, 12, 1), 1) == dt.date(2027, 3, 31))
        )
        cases.append(
            (
                "a host on a ring with no case is refused",
                raises(
                    lambda: render(tree(pathlib.Path(tmp) / "r3", patch=patching.replace("[trinity]=2", "[trinity]=3")))
                ),
            )
        )
        cases.append(
            (
                "a missing HOST_RING is refused",
                raises(
                    lambda: render(
                        tree(
                            pathlib.Path(tmp) / "nr", patch=patching.replace("declare -A HOST_RING", "declare -A OTHER")
                        )
                    )
                ),
            )
        )
        cases.append(
            (
                "a bad timestamp is refused",
                raises(
                    lambda: render(
                        tree(pathlib.Path(tmp) / "bt", vexes={"x": {"statements": [{"timestamp": "yesterday"}]}})
                    )
                ),
            )
        )
        cases.append(
            (
                "MAX_AGE_DAYS is read, not assumed",
                json.loads(render(tree(pathlib.Path(tmp) / "m", max_age="90")))["vex"][-1]["lapses"] == "2027-03-07",
            )
        )
        cases.append(("the real repository renders", bool(json.loads(render(REPO))["rings"])))
    failed = [name for name, ok in cases if not ok]
    for name, ok in cases:
        print(f"  {'PASS' if ok else 'FAIL'} {name}")
    print(f"maintenance_facts self-test: {len(cases) - len(failed)}/{len(cases)} passed")
    return 1 if failed else 0


def main() -> int:
    if "--self-test" in sys.argv[1:]:
        return self_test()
    if sys.argv[1:]:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        sys.stdout.write(render(REPO))
    except FactsError as err:
        print(f"maintenance_facts: {err}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
