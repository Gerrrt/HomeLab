#!/usr/bin/env python3
"""Say, after an atomics run, which expected Wazuh alerts the SOC raised (ADR-0189).

ansible/atomics.yml writes a timeline: for each test, the host, the rules
atomics/catalogue.yaml expects, and the UTC time on that host when the test's
commands started and when they finished. This reads it beside the manager's
alerts.json and, for each test, looks for each expected rule among the alerts
from that host whose event happened inside the test's window.

The window is in the guest's own clock, against the event's own time
(win.system.systemTime), so neither the controller's clock nor the agent's
delivery delay can move an alert into the wrong test. The playbook waits a few
seconds between tests, so windows never touch; a test's cleanup runs after its
window closes, so what cleanup raises is never credited to the test. A test
whose prerequisite check failed on the host (ADR-0195) did not run; the
timeline marks it not_run and its row says so.

The output is a Markdown table for the exercise record in docs/exercises/,
one row per test: what it is, what was expected, what was raised, and a
verdict. Exit 1 if any expected rule is missing.

Run it on odin, where the manager is:

  docker exec soc-wazuh-manager cat /var/ossec/logs/alerts/alerts.json \\
    | python3 scripts/assert_atomics.py atomics-<stamp>.json -

Usage: assert_atomics.py TIMELINE ALERTS|-
       assert_atomics.py --self-test
"""

from __future__ import annotations

import argparse
import datetime as dt
import io
import json
import re
import sys
from typing import IO

FRACTION = re.compile(r"\.(\d+)")


def when(text: str) -> dt.datetime:
    """An ISO-8601 time, Windows' seven-digit fractions and a Z included."""
    text = FRACTION.sub(lambda m: "." + m.group(1)[:6].ljust(6, "0"), text.strip().replace("Z", "+00:00"), count=1)
    t = dt.datetime.fromisoformat(text)
    return t if t.tzinfo else t.replace(tzinfo=dt.UTC)


def host_of(alert: dict) -> str:
    agent = (alert.get("agent") or {}).get("name") or ""
    if agent:
        return agent.lower()
    computer = alert.get("data", {}).get("win", {}).get("system", {}).get("computer", "")
    return computer.split(".")[0].lower()


def alerts_in(stream: IO[str]) -> list[tuple[str, str, dt.datetime]]:
    """(host, rule id, event time) for each Windows alert; anything else is skipped."""
    out = []
    for line in stream:
        try:
            a = json.loads(line)
        except ValueError:
            continue
        stamp = a.get("data", {}).get("win", {}).get("system", {}).get("systemTime")
        rule = (a.get("rule") or {}).get("id")
        if stamp and rule:
            try:
                out.append((host_of(a), str(rule), when(stamp)))
            except ValueError:
                continue
    return out


def assess(timeline: dict, alerts: list[tuple[str, str, dt.datetime]]) -> tuple[list[str], int]:
    rows = [
        "| Technique | Test | Host | Expected | Raised in its window | Verdict |",
        "| --- | --- | --- | --- | --- | --- |",
    ]
    missed = 0
    for t in timeline.get("tests", []):
        start, end, host = when(t["start"]), when(t["end"]), t["host"].lower()
        raised = sorted({r for h, r, at in alerts if h == host and start <= at <= end}, key=int)
        lacking = [r for r in t["expect"] if r not in raised]
        missed += bool(lacking)
        verdict = "seen" if not lacking else f"**missed {', '.join(lacking)}**"
        if t.get("not_run"):
            verdict += f" (not run: {t['not_run']})"
        elif t.get("failed"):
            verdict += " (a command failed)"
        rows.append(
            f"| {t['technique']} | {t['name']} | {t['host']} | {', '.join(t['expect'])} "
            f"| {', '.join(raised) or 'nothing'} | {verdict} |"
        )
    return rows, missed


def self_test() -> int:
    failed = 0

    def expect(cond: bool, what: str) -> None:
        nonlocal failed
        print(f"{'PASS' if cond else 'FAIL'} {what}")
        failed += not cond

    def alert(rule: str, at: str, agent: str = "carbuncle") -> str:
        return json.dumps(
            {"rule": {"id": rule}, "agent": {"name": agent}, "data": {"win": {"system": {"systemTime": at}}}}
        )

    expect(
        when("2026-12-06T18:00:01.1234567Z") == dt.datetime(2026, 12, 6, 18, 0, 1, 123456, dt.UTC),
        "a seven-digit Windows fraction parses",
    )
    expect(
        when("2026-12-06T18:00:01") == dt.datetime(2026, 12, 6, 18, 0, 1, tzinfo=dt.UTC),
        "a time with no zone is UTC",
    )
    timeline = {
        "tests": [
            {
                "technique": "T1",
                "name": "a",
                "host": "carbuncle",
                "expect": ["92036"],
                "start": "2026-12-06T18:00:00Z",
                "end": "2026-12-06T18:00:10Z",
            },
            {
                "technique": "T2",
                "name": "b",
                "host": "carbuncle",
                "expect": ["60109", "92036"],
                "start": "2026-12-06T18:01:00Z",
                "end": "2026-12-06T18:01:10Z",
                "failed": True,
            },
        ]
    }
    log = "\n".join(
        [
            alert("92036", "2026-12-06T18:00:05.5000000Z"),
            alert("60109", "2026-12-06T18:01:02.0000000Z"),
            alert("92036", "2026-12-06T18:01:11.0000000Z"),  # cleanup, after the window
            alert("92036", "2026-12-06T18:01:05.0000000Z", agent="siren"),  # another host
            "not json",
            json.dumps({"rule": {"id": "5501"}, "agent": {"name": "odin"}}),  # not Windows
        ]
    )
    got = alerts_in(io.StringIO(log))
    expect(len(got) == 4, "non-JSON and non-Windows lines are skipped")
    rows, missed = assess(timeline, got)
    expect(missed == 1, "one test missed a rule")
    expect("| seen |" in rows[2], "a rule inside its window is seen")
    expect("**missed 92036**" in rows[3], "an alert after the window, or on another host, does not count")
    expect("(a command failed)" in rows[3], "a failed command is said")
    skipped = dict(timeline["tests"][0], not_run="a prerequisite check failed", failed=True)
    rows, missed = assess({"tests": [skipped]}, [])
    expect(
        missed == 1 and "(not run: a prerequisite check failed)" in rows[2] and "command failed" not in rows[2],
        "a test whose prerequisite check failed is said to be not run, and counts as missed",
    )
    upper = alerts_in(io.StringIO(alert("92036", "2026-12-06T18:00:05Z", agent="CARBUNCLE")))
    expect(assess({"tests": timeline["tests"][:1]}, upper)[1] == 0, "the agent name is matched without case")
    return 1 if failed else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("timeline", nargs="?")
    ap.add_argument("alerts", nargs="?", help="alerts.json, or - for stdin")
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    if not args.timeline or not args.alerts:
        ap.error("give the timeline and the alerts (or -)")
    with open(args.timeline, encoding="utf-8") as f:
        timeline = json.load(f)
    if args.alerts == "-":
        alerts = alerts_in(sys.stdin)
    else:
        with open(args.alerts, encoding="utf-8") as f:
            alerts = alerts_in(f)
    rows, missed = assess(timeline, alerts)
    print("\n".join(rows))
    tests = len(timeline.get("tests", []))
    print(f"\n{tests - missed} of {tests} tests raised every alert expected of them.")
    return 1 if missed else 0


if __name__ == "__main__":
    sys.exit(main())
