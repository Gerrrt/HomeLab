#!/usr/bin/env python3
"""Hold every private row of the audit ledger to a tracked home in Lemmiwinks.

Usage:
  scripts/check_private_findings.py              check docs/audit/FINDINGS.md
  scripts/check_private_findings.py --self-test  run the fixtures below

WHY THIS EXISTS

The weekly audit writes a security-sensitive finding to docs/audit/FINDINGS.md
as a `private` row and nothing more, because this repository is public. The
detail belongs in an issue labelled `audit-private` in the private repository
Gerrrt/Lemmiwinks (ADR-0165). A private row with no such issue is a finding
nobody tracks. So for every row whose status is `private` this fails when:

  - the issue column is not `Lemmiwinks#<number>` or `Lemmiwinks#pending`;
  - the summary is anything but `security finding in <area>; operator review`,
    so no detail can ride along in the public ledger;
  - the table has no `id`, `status`, `area`, `issue` or `summary` column.

`Lemmiwinks#pending` is a warning, not a failure: the audit's tokens cannot
write to Lemmiwinks, so it writes `pending`. The audit-private-sync workflow
in Gerrrt/audit-sync opens the issue daily and proposes the number in a pull
request here (ADR-0166, ADR-0168); the warning stands until that PR merges.

WHAT IT DOES NOT CHECK

Whether Lemmiwinks#N exists, is open or carries the `audit-private` label. CI
has no token for the private repository, and asking would name it in a public
log for nothing.
"""

from __future__ import annotations

import pathlib
import re
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
LEDGER = "docs/audit/FINDINGS.md"
COLUMNS = ("id", "status", "area", "issue", "summary")
TRACKED = re.compile(r"Lemmiwinks#[1-9][0-9]*")
PENDING = "Lemmiwinks#pending"


UNESCAPED_PIPE = re.compile(r"(?<!\\)\|")


def _cells(line: str) -> list[str]:
    """Split a table row on its unescaped pipes; `\\|` stays inside a cell."""
    parts = UNESCAPED_PIPE.split(line.strip())
    if parts and parts[0] == "":
        parts = parts[1:]
    if parts and parts[-1] == "":
        parts = parts[:-1]
    return [c.strip() for c in parts]


def check(text: str) -> tuple[list[str], list[str], int]:
    """Return (problems, warnings, private row count) for a ledger's text."""
    rows = [ln for ln in text.splitlines() if ln.lstrip().startswith("|")]
    if not rows:
        return [f"{LEDGER} has no table"], [], 0
    header = [c.lower() for c in _cells(rows[0])]
    missing = [c for c in COLUMNS if c not in header]
    if missing:
        return [f"{LEDGER}'s header has no {', '.join(missing)} column"], [], 0
    col = {name: header.index(name) for name in COLUMNS}
    problems: list[str] = []
    warnings: list[str] = []
    count = 0
    for line in rows[1:]:
        cells = _cells(line)
        if all(set(c) <= set("-: ") for c in cells):
            continue  # the separator row
        if len(cells) != len(header):
            problems.append(f"row has {len(cells)} cells, header {len(header)}: {cells[0]}")
            continue
        if cells[col["status"]] != "private":
            continue
        count += 1
        rid, issue = cells[col["id"]], cells[col["issue"]]
        if issue == PENDING:
            warnings.append(
                f"private row {rid} is {PENDING}: merge audit-private-sync's PR, "
                "or run it by hand in Gerrrt/audit-sync (ADR-0168)"
            )
        elif not TRACKED.fullmatch(issue):
            problems.append(
                f"private row {rid} has issue {issue or '(empty)'!r}; it needs Lemmiwinks#<number> (ADR-0165)"
            )
        want = f"security finding in {cells[col['area']]}; operator review"
        if cells[col["summary"]] != want:
            problems.append(f"private row {rid}'s summary must be exactly {want!r}")
    return problems, warnings, count


HEAD = "| id | status | severity | area | first-seen | last-seen | issue | summary |\n| --- | --- | --- | --- | --- | --- | --- | --- |\n"
OK_SUMMARY = "security finding in wiki; operator review"


def _row(status: str, issue: str, summary: str = OK_SUMMARY, rid: str = "abc1234567") -> str:
    return f"| {rid} | {status} | high | wiki | 2026-12-01 | 2026-12-01 | {issue} | {summary} |\n"


def self_test() -> int:
    def outcome(text: str) -> tuple[int, int]:
        problems, warnings, _ = check(text)
        return len(problems), len(warnings)

    cases = [
        ("private row with Lemmiwinks#12 passes", outcome(HEAD + _row("private", "Lemmiwinks#12")), (0, 0)),
        ("private row with Lemmiwinks#pending warns", outcome(HEAD + _row("private", PENDING)), (0, 1)),
        (
            "open and fixed rows with an em dash are ignored",
            outcome(HEAD + _row("open", "—", "x") + _row("fixed", "—", "y")),
            (0, 0),
        ),
        (
            "an escaped pipe stays inside its cell",
            outcome(HEAD + _row("open", "—", r"regex foo\|bar was wrong") + _row("private", "Lemmiwinks#3")),
            (0, 0),
        ),
        # Negative fixtures: each must fail.
        ("private row with an em dash fails", outcome(HEAD + _row("private", "—")), (1, 0)),
        ("private row with an empty issue fails", outcome(HEAD + _row("private", "")), (1, 0)),
        ("private row with a bare #12 fails", outcome(HEAD + _row("private", "#12")), (1, 0)),
        ("private row with Lemmiwinks#abc fails", outcome(HEAD + _row("private", "Lemmiwinks#abc")), (1, 0)),
        ("private row naming another repo fails", outcome(HEAD + _row("private", "HomeLab#12")), (1, 0)),
        (
            "private row with detail in its summary fails",
            outcome(HEAD + _row("private", "Lemmiwinks#12", "security finding in wiki; port open")),
            (1, 0),
        ),
        (
            "header with no issue column fails",
            outcome(
                "| id | status | area | summary |\n| --- | --- | --- | --- |\n"
                "| abc1234567 | private | wiki | " + OK_SUMMARY + " |\n"
            ),
            (1, 0),
        ),
        (
            "row with a missing cell fails",
            outcome(HEAD + "| abc1234567 | private | high | wiki | 2026-12-01 | Lemmiwinks#1 | x |\n"),
            (1, 0),
        ),
        ("no table at all fails", outcome("no ledger here\n"), (1, 0)),
    ]
    failed = 0
    for name, got, want in cases:
        if got == want:
            print(f"  PASS {name}")
        else:
            failed += 1
            print(f"  FAIL {name} (got {got}, expected {want})")
    print(f"{len(cases) - failed}/{len(cases)} fixtures passed")
    return 1 if failed else 0


def main() -> int:
    if "--self-test" in sys.argv[1:]:
        return self_test()
    path = REPO / LEDGER
    if not path.exists():
        print(f"check_private_findings: {LEDGER} is missing", file=sys.stderr)
        return 1
    problems, warnings, count = check(path.read_text(encoding="utf-8"))
    for w in warnings:
        print(f"warning: {w}", file=sys.stderr)
    for p in problems:
        print(f"check_private_findings: {p}", file=sys.stderr)
    if problems:
        return 1
    print(f"private findings OK — {count} private rows, each with a Lemmiwinks issue or pending")
    return 0


if __name__ == "__main__":
    sys.exit(main())
