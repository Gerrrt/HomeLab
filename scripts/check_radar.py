#!/usr/bin/env python3
"""Hold the tech radar to the decisions it cites, and say when it is due a review (ADR-0198).

docs/radar.yaml places every tool, platform, practice and language the estate
has decided about in one of four rings: adopt, trial, assess, hold. This
script is the radar's only reader:

  - `render()` writes the tables in docs/radar.md. scripts/gen_docs.py calls
    it for the GENERATED block there, so `make docs` writes it and `make
    docs-check` fails a stale one in CI. It refuses a radar that is wrong
    rather than print it: a blip with no ring, quadrant or name, a ring or
    quadrant that is not one of the four, an ADR that does not exist, a blip
    in adopt or trial with no ADR, a blip in hold or assess with neither an
    ADR nor a `why`, the same name twice, or no `reviewed` date.
  - `--due` says whether the last review is more than REVIEW_DAYS old.
  - `--sync-issue` does what `--due` says on GitHub: opens one issue when the
    review is due, edits it while it stays due, and closes it once
    `reviewed` moves. It runs from the weekly End-of-life watch
    (.github/workflows/eol-watch.yml), which already holds an issue-writing
    token, so the radar needs no workflow of its own.

WHAT IT CANNOT SEE

Whether a ring is right. It checks that a blip cites a decision that exists,
not that the decision says what the ring claims, and not that nothing new
has arrived that the radar should name. That is the quarterly review, done by
a person with docs/runbooks/review-the-tech-radar.md.

Usage:
  scripts/check_radar.py                check the radar, print its counts
  scripts/check_radar.py --due          exit 1 when the review is due
  scripts/check_radar.py --sync-issue   open, edit or close the review issue
  scripts/check_radar.py --self-test    run the fixtures below
"""

from __future__ import annotations

import datetime as dt
import json
import os
import pathlib
import subprocess
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
RADAR = REPO / "docs" / "radar.yaml"
ADRS = REPO / "docs" / "adr"
# A quarter, with a week's grace so a review done on the same date each
# quarter is never due early.
REVIEW_DAYS = 92 + 7
RINGS = ("adopt", "trial", "assess", "hold")
QUADRANTS = ("platforms", "tools", "techniques", "languages-and-frameworks")
MARKER = "<!-- tech-radar -->"
RING_WORDS = {
    "adopt": "Adopt: in use and proven",
    "trial": "Trial: in use, not yet proven over a quarter",
    "assess": "Assess: worth deciding about, not in use",
    "hold": "Hold: declined or retired",
}


class RadarError(Exception):
    pass


def load(path: pathlib.Path = RADAR) -> dict:
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
    from _deps import require_yaml

    return require_yaml().safe_load(path.read_text(encoding="utf-8")) or {}


def adr_file(number: str, adrs: pathlib.Path) -> pathlib.Path | None:
    found = sorted(adrs.glob(f"{number}-*.md"))
    return found[0] if found else None


def problems(radar: dict, adrs: pathlib.Path = ADRS) -> list[str]:
    """Every way the radar is wrong, one line each."""
    out = []
    reviewed = radar.get("reviewed")
    if not isinstance(reviewed, dt.date):
        out.append("`reviewed` is missing or not a date (YYYY-MM-DD)")
    blips = radar.get("blips") or []
    if not blips:
        out.append("the radar has no blips")
    seen = set()
    for i, b in enumerate(blips):
        name = str(b.get("name") or "").strip()
        where = name or f"blip {i + 1}"
        if not name:
            out.append(f"{where}: has no name")
        elif name.lower() in seen:
            out.append(f"{where}: is on the radar twice")
        seen.add(name.lower())
        ring, quadrant = b.get("ring"), b.get("quadrant")
        if ring not in RINGS:
            out.append(f"{where}: ring {ring!r} is not one of {', '.join(RINGS)}")
        if quadrant not in QUADRANTS:
            out.append(f"{where}: quadrant {quadrant!r} is not one of {', '.join(QUADRANTS)}")
        cited = [str(a) for a in (b.get("adr") or [])]
        for number in cited:
            if not (len(number) == 4 and number.isdigit()) or adr_file(number, adrs) is None:
                out.append(f"{where}: ADR {number!r} does not exist under docs/adr/")
        if ring in ("adopt", "trial") and not cited:
            out.append(f"{where}: a blip in {ring} must cite the ADR that decided it")
        if ring in ("assess", "hold") and not cited and not str(b.get("why") or "").strip():
            out.append(f"{where}: a blip in {ring} needs an ADR or a `why`")
    return out


def due(radar: dict, today: dt.date) -> int | None:
    """Days since the review when it is due, else None."""
    reviewed = radar.get("reviewed")
    if not isinstance(reviewed, dt.date):
        return 0
    age = (today - reviewed).days
    return age if age > REVIEW_DAYS else None


def render(root: pathlib.Path = REPO) -> str:
    """The Markdown tables for docs/radar.md, one per ring, quadrant by quadrant."""
    radar = load(root / "docs" / "radar.yaml")
    found = problems(radar, root / "docs" / "adr")
    if found:
        raise RadarError("docs/radar.yaml: " + "; ".join(found))
    blips = radar["blips"]
    lines = [f"Last reviewed {radar['reviewed'].isoformat()}. {len(blips)} blips.", ""]
    for ring in RINGS:
        rows = [b for b in blips if b["ring"] == ring]
        if not rows:
            continue
        lines += [f"### {RING_WORDS[ring]}", "", "| Blip | Quadrant | Decided by |", "| --- | --- | --- |"]
        rows.sort(key=lambda b: (QUADRANTS.index(b["quadrant"]), b["name"].lower()))
        for b in rows:
            cited = []
            for number in b.get("adr") or []:
                f = adr_file(str(number), root / "docs" / "adr")
                cited.append(f"[ADR-{number}](adr/{f.name})" if f else f"ADR-{number}")
            decided = ", ".join(cited) or str(b.get("why", "")).replace("|", "\\|")
            lines.append(f"| {b['name']} | {b['quadrant'].replace('-', ' ')} | {decided} |")
        lines.append("")
    return "\n".join(lines).rstrip("\n") + "\n"


def gh(*args: str, stdin: str | None = None) -> str:
    proc = subprocess.run(["gh", *args], input=stdin, text=True, capture_output=True, check=False)
    if proc.returncode != 0:
        sys.exit(f"error: gh {' '.join(args[:2])} failed: {proc.stderr.strip()}")
    return proc.stdout


def sync(age: int | None, reviewed: str, dry_run: bool = False) -> str:
    """Open, edit or close the one review issue. Returns what it did."""
    repo = os.environ.get("GITHUB_REPOSITORY", "Gerrrt/HomeLab")
    issues = json.loads(gh("issue", "list", "-R", repo, "--state", "open", "--limit", "200", "--json", "number,body"))
    mine = [i for i in issues if MARKER in (i.get("body") or "")]
    body = (
        f"{MARKER}\nThe tech radar was last reviewed on {reviewed}, {age} days ago: more than a quarter.\n\n"
        "Read every row of `docs/radar.yaml` against the repository, move what has changed, add what "
        "is new, set `reviewed` to today and run `make docs` "
        "([runbook](https://github.com/Gerrrt/HomeLab/blob/main/docs/runbooks/review-the-tech-radar.md)). "
        "The weekly End-of-life watch closes this issue once `reviewed` moves."
    )
    if age is not None and mine:
        action = f"edit #{mine[0]['number']}"
        if not dry_run:
            gh("issue", "edit", str(mine[0]["number"]), "-R", repo, "--body-file", "-", stdin=body)
    elif age is not None:
        action = "create"
        if not dry_run:
            gh("issue", "create", "-R", repo, "--title", "Tech radar review is due", "--body-file", "-", stdin=body)
    elif mine:
        action = f"close #{mine[0]['number']}"
        if not dry_run:
            gh("issue", "close", str(mine[0]["number"]), "-R", repo, "--comment", f"Reviewed on {reviewed}.")
    else:
        action = "nothing to do"
    return action


def self_test() -> int:
    import tempfile

    with tempfile.TemporaryDirectory(prefix="radar-") as tmp:
        return _self_test_in(pathlib.Path(tmp))


def _self_test_in(tmp: pathlib.Path) -> int:
    adrs = tmp / "docs" / "adr"
    adrs.mkdir(parents=True)
    (adrs / "0001-record.md").write_text("# ADR-0001\n")
    good = {
        "reviewed": dt.date(2026, 12, 8),
        "blips": [
            {"name": "A", "quadrant": "tools", "ring": "adopt", "adr": ["0001"]},
            {"name": "B", "quadrant": "platforms", "ring": "hold", "why": "Declined | for a reason."},
        ],
    }

    def with_blip(**kw) -> dict:
        return {**good, "blips": [*good["blips"], {"name": "C", "quadrant": "tools", "ring": "adopt", **kw}]}

    def n(radar: dict) -> int:
        return len(problems(radar, adrs))

    (tmp / "docs" / "radar.yaml").write_text(
        "reviewed: 2026-12-08\nblips:\n"
        "  - {name: A, quadrant: tools, ring: adopt, adr: ['0001']}\n"
        "  - {name: B, quadrant: platforms, ring: hold, why: 'Declined | for a reason.'}\n"
    )
    text = render(tmp)
    today = dt.date(2026, 12, 8)
    cases = [
        ("a well-formed radar passes", n(good), 0),
        ("the tables link each ADR", "[ADR-0001](adr/0001-record.md)" in text, True),
        ("a ring with no blip prints no table", "### Trial" in text, False),
        ("a pipe in a reason is escaped", "Declined \\| for a reason." in text, True),
        ("a review a quarter old is not yet due", due(good, today + dt.timedelta(days=REVIEW_DAYS)), None),
        ("a review a day past the quarter is due", due(good, today + dt.timedelta(days=REVIEW_DAYS + 1)), 100),
        # Negative fixtures: each must fail.
        ("an ADR that does not exist fails", n(with_blip(adr=["0999"])), 1),
        ("an ADR number that is not four digits fails", n(with_blip(adr=["1"])), 1),
        ("a blip in adopt with no ADR fails", n(with_blip()), 1),
        ("a blip in hold with neither ADR nor why fails", n(with_blip(ring="hold")), 1),
        ("a ring that is not one of the four fails", n(with_blip(ring="maybe", adr=["0001"])), 1),
        ("a quadrant that is not one of the four fails", n(with_blip(quadrant="gadgets", adr=["0001"])), 1),
        ("a name twice fails", n({**good, "blips": [*good["blips"], good["blips"][0]]}), 1),
        ("a radar with no review date fails", n({"blips": good["blips"]}), 1),
        ("a radar with no review date is due", due({"blips": []}, today), 0),
    ]
    try:
        render_bad = tmp / "bad"
        (render_bad / "docs" / "adr").mkdir(parents=True)
        (render_bad / "docs" / "radar.yaml").write_text("reviewed: 2026-12-08\nblips: []\n")
        render(render_bad)
        refused = False
    except RadarError:
        refused = True
    cases.append(("render refuses a radar it would print wrong", refused, True))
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
    radar = load()
    found = problems(radar)
    if found:
        print("\n".join(f"docs/radar.yaml: {p}" for p in found), file=sys.stderr)
        return 1
    age = due(radar, dt.datetime.now(dt.UTC).date())
    reviewed = radar["reviewed"].isoformat()
    if "--sync-issue" in argv:
        print(sync(age, reviewed))
        return 0
    if "--due" in argv:
        print(f"the radar was reviewed {reviewed}: " + (f"due, {age} days ago" if age is not None else "not due"))
        return 1 if age is not None else 0
    counts = {r: sum(1 for b in radar["blips"] if b["ring"] == r) for r in RINGS}
    print(
        f"radar OK — {len(radar['blips'])} blips ({', '.join(f'{v} {k}' for k, v in counts.items())}), reviewed {reviewed}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
