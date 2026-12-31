#!/usr/bin/env python3
"""Say, after an atomics run, which expected Wazuh findings the SOC raised (ADR-0189).

ansible/atomics.yml writes a timeline: for each test, the host, the rules
atomics/catalogue.yaml expects, and the UTC time on that host when the test's
commands started and when they finished. This reads it beside the Wazuh 5.0
indexer's findings (ADR-0219) and, for each test, looks for each expected
rule among the findings from that host whose event happened inside the
test's window.

A finding names its rule as wazuh.rule.id, with wazuh.integration.name beside
it. For a stock rule that id is the rule's own; for one of ours it is the id
the indexer gave it at load, so the live rules are read first to map it back
to the sigma_id. The catalogue writes ours as the sigma_id (homelab-...) and a
stock rule as <integration>/<rule id>, where the integration is the one the rule
belongs to. A finding names the integration that decoded the event instead, and
the two differ: windows-sysmon's rules are raised under windows. So a stock rule
is matched by its id alone. The host is wazuh.agent.name.

The window is in the guest's own clock, against the event's own time
(event.start, which the decoders take from the event itself; @timestamp, the
time the manager wrote the finding, only where an event has none), so neither
the controller's clock nor the agent's delivery delay can move a finding into
the wrong test. The playbook waits a few seconds between tests, so windows
never touch; a test's cleanup runs after its window closes, so what cleanup
raises is never credited to the test. A test whose prerequisite check failed
on the host (ADR-0195) did not run; the timeline marks it not_run and its row
says so.

The output is a Markdown table for the exercise record in docs/exercises/,
one row per test: what it is, what was expected, what was raised, and a
verdict. Exit 1 if any expected rule is missing.

Run it on odin, where the indexer is. It reads the findings itself, through
`docker exec` and the indexer's admin certificate as scripts/wazuh5_ruleset.py
does, from the run's first start to an hour after its last end:

  python3 scripts/assert_atomics.py atomics-<stamp>.json

One run writes a timeline per host; give them all to read them as one run.
--save-replay also writes that run, with the alert behind each expected rule, in
the shape the watch room plays (stacks/sensitive/kingdom/replays.json, ADR-0237).
It holds host, test and rule names and times, and no verdict: the page works
that out from the alerts.

Usage: assert_atomics.py TIMELINE... [--container NAME] [--save-replay FILE]
       assert_atomics.py TIMELINE... --findings FILE|-   a _search answer, or
                                                         one finding per line
       assert_atomics.py --self-test
"""

from __future__ import annotations

import argparse
import datetime as dt
import io
import json
import pathlib
import re
import sys
from collections.abc import Callable, Iterable
from typing import IO

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

CONTAINER = "soc-wazuh-indexer"
FINDINGS = "wazuh-findings-v5-*"
# Findings arrive after the event; an hour past the last window is far more
# than any delivery delay, and the window test below still uses event time.
SLACK = dt.timedelta(hours=1)
PAGE = 1000

FRACTION = re.compile(r"\.(\d+)")


def when(text: str) -> dt.datetime:
    """An ISO-8601 time, Windows' seven-digit fractions and a Z included."""
    text = FRACTION.sub(lambda m: "." + m.group(1)[:6].ljust(6, "0"), text.strip().replace("Z", "+00:00"), count=1)
    t = dt.datetime.fromisoformat(text)
    return t if t.tzinfo else t.replace(tzinfo=dt.UTC)


def dig(doc: dict, path: str) -> object:
    for key in path.split("."):
        doc = doc.get(key) if isinstance(doc, dict) else None
    return doc


Finding = tuple[str, frozenset[str], dt.datetime, dt.datetime | None]


def finding(src: dict, sigma: dict[str, str] | None = None) -> Finding | None:
    """(host, the names its rule answers to, event time, time written), or None.

    sigma maps the indexer's id for each rule of ours to its sigma_id, for a
    finding that carries only the former.
    """
    host = dig(src, "wazuh.agent.name") or dig(src, "host.hostname") or ""
    rule = dig(src, "wazuh.rule.id")
    stamp = dig(src, "event.start") or dig(src, "@timestamp")
    if not (host and rule and stamp):
        return None
    names = {str(rule)}
    if dig(src, "wazuh.rule.sigma_id"):
        names.add(str(dig(src, "wazuh.rule.sigma_id")))
    if sigma and str(rule) in sigma:
        names.add(sigma[str(rule)])
    if dig(src, "wazuh.integration.name"):
        names.add(f"{dig(src, 'wazuh.integration.name')}/{rule}")
    try:
        written = dig(src, "@timestamp")
        return (
            str(host).split(".")[0].lower(),
            frozenset(names),
            when(str(stamp)),
            when(str(written)) if written else None,
        )
    except ValueError:
        return None


def findings_in(stream: IO[str]) -> list[Finding]:
    """A _search answer, or one finding (or hit) per line; anything else is skipped."""
    text = stream.read()
    try:
        whole = json.loads(text)
        hits = dig(whole, "hits.hits") if isinstance(whole, dict) and "hits" in whole else [whole]
        docs: Iterable = [h.get("_source", h) for h in hits or [] if isinstance(h, dict)]
    except ValueError:
        docs = []
        for line in text.splitlines():
            try:
                d = json.loads(line)
            except ValueError:
                continue
            if isinstance(d, dict):
                docs.append(d.get("_source", d))
    return [f for f in map(finding, docs) if f]


Api = Callable[[str, str, object], tuple[int, object]]


def search(api: Api, path: str, body: dict) -> dict:
    code, page = api("POST", path, body)
    if not 200 <= code < 300:
        raise SystemExit(f"assert_atomics: the indexer answered {code}: {json.dumps(page)[:400]}")
    return page


def sigma_ids(api: Api) -> dict[str, str]:
    """The indexer's id for each of our rules in the live (custom) space, to its sigma_id."""
    q = {
        "size": 1000,
        "_source": ["document.id", "document.sigma_id"],
        "query": {"term": {"space.name": "custom"}},
    }
    hits = dig(search(api, "/wazuh-threatintel-rules*/_search", q), "hits.hits") or []
    docs = [h.get("_source", {}).get("document", {}) for h in hits]
    return {d["id"]: d["sigma_id"] for d in docs if d.get("id") and d.get("sigma_id")}


def fetch(api: Api, timeline: dict) -> list[Finding]:
    """Every finding from the run's first start to SLACK after its last end."""
    tests = timeline.get("tests", [])
    if not tests:
        return []
    sigma = sigma_ids(api)
    lo = min(when(t["start"]) for t in tests).isoformat()
    hi = (max(when(t["end"]) for t in tests) + SLACK).isoformat()
    body: dict = {
        "size": PAGE,
        "sort": [{"@timestamp": "asc"}, {"_id": "asc"}],
        "query": {"range": {"@timestamp": {"gte": lo, "lte": hi}}},
        "_source": [
            "@timestamp",
            "event.start",
            "host.hostname",
            "wazuh.agent.name",
            "wazuh.integration.name",
            "wazuh.rule.id",
            "wazuh.rule.sigma_id",
        ],
    }
    out: list[Finding] = []
    while True:
        hits = dig(search(api, f"/{FINDINGS}/_search", body), "hits.hits") or []
        out += [f for f in (finding(h.get("_source", {}), sigma) for h in hits) if f]
        if len(hits) < PAGE:
            return out
        body["search_after"] = hits[-1]["sort"]


def answers(names: Iterable[str], rule: str) -> bool:
    """Whether these names of a finding's rule include the catalogue's: ours by
    sigma_id, a stock rule by the id after its integration."""
    return rule.rpartition("/")[2] in names


def shown(names: frozenset[str], expect: list[str]) -> str:
    """The name to print for a finding: the catalogue's own, else ours, else <integration>/<id>."""
    for rule in expect:
        if answers(names, rule):
            return rule
    for pick in (lambda n: n.startswith("homelab-"), lambda n: "/" in n):
        hit = sorted(n for n in names if pick(n))
        if hit:
            return hit[0]
    return min(names)


def assess(timeline: dict, found: list[Finding]) -> tuple[list[str], int]:
    rows = [
        "| Technique | Test | Host | Expected | Raised in its window | Verdict |",
        "| --- | --- | --- | --- | --- | --- |",
    ]
    missed = 0
    for t in timeline.get("tests", []):
        start, end, host = when(t["start"]), when(t["end"]), t["host"].lower()
        mine = [names for h, names, at, _ in found if h == host and start <= at <= end]
        heard = set().union(*mine)
        lacking = [r for r in t["expect"] if not answers(heard, r)]
        raised = sorted({shown(n, t["expect"]) for n in mine})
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


def replay(timeline: dict, found: list[Finding]) -> dict:
    """The run as the watch room plays it: each test in order, and the first
    finding inside its window for each rule expected of it. A finding no test
    expected is left out: it is not evidence that the move was noticed."""

    def iso(t: dt.datetime | None) -> str | None:
        return t.astimezone(dt.UTC).isoformat(timespec="milliseconds").replace("+00:00", "Z") if t else None

    steps = []
    for t in sorted(timeline.get("tests", []), key=lambda t: when(t["start"])):
        start, end, host = when(t["start"]), when(t["end"]), t["host"].lower()
        alerts = []
        for rule in t["expect"]:
            mine = [
                (at, wrote)
                for h, names, at, wrote in found
                if h == host and answers(names, rule) and start <= at <= end
            ]
            if mine:
                at, wrote = min(mine, key=lambda m: m[0])
                alerts.append({"host": host, "rule": rule, "event": iso(at), "written": iso(wrote)})
        step = {"name": t["name"], "technique": t["technique"], "from": "phoenix", "to": host}
        step |= {"start": iso(start), "end": iso(end), "expect": t["expect"], "alerts": alerts}
        steps.append(step | ({"not_run": t["not_run"]} if t.get("not_run") else {}))
    day = (steps[0]["start"] or "")[:10] if steps else ""
    return {"id": f"{day}-atomics", "title": "The ten attack tests", "date": day, "attacker": "phoenix", "steps": steps}


def self_test() -> int:
    failed = 0

    def expect(cond: bool, what: str) -> None:
        nonlocal failed
        print(f"{'PASS' if cond else 'FAIL'} {what}")
        failed += not cond

    def hit(rule: str, at: str, agent: str = "carbuncle", integration: str = "homelab", sigma: str = "") -> dict:
        r = {"id": rule, **({"sigma_id": sigma} if sigma else {})}
        return {
            "_source": {
                "@timestamp": "2026-12-06T18:30:00Z",
                "event": {"start": at},
                "wazuh": {"agent": {"name": agent}, "integration": {"name": integration}, "rule": r},
            },
            "sort": [at],
        }

    expect(
        when("2026-12-06T18:00:01.1234567Z") == dt.datetime(2026, 12, 6, 18, 0, 1, 123456, dt.UTC),
        "a seven-digit Windows fraction parses",
    )
    expect(
        when("2026-12-06T18:00:01") == dt.datetime(2026, 12, 6, 18, 0, 1, tzinfo=dt.UTC),
        "a time with no zone is UTC",
    )
    sysmon = "windows-sysmon/e7dab51d-f393-5402-b943-bd293ac8cf7a"
    timeline = {
        "tests": [
            {
                "technique": "T1",
                "name": "a",
                "host": "carbuncle",
                "expect": ["homelab-net-domain-discovery"],
                "start": "2026-12-06T18:00:00Z",
                "end": "2026-12-06T18:00:10Z",
            },
            {
                "technique": "T2",
                "name": "b",
                "host": "carbuncle",
                "expect": [sysmon, "homelab-net-user-add"],
                "start": "2026-12-06T18:01:00Z",
                "end": "2026-12-06T18:01:10Z",
                "failed": True,
            },
        ]
    }
    hits = [
        hit("u-1", "2026-12-06T18:00:05.5000000Z", sigma="homelab-net-domain-discovery"),
        hit(sysmon.split("/")[1], "2026-12-06T18:01:02Z", integration="windows"),
        hit("u-2", "2026-12-06T18:01:11Z", sigma="homelab-net-user-add"),  # cleanup, after the window
        hit("u-2", "2026-12-06T18:01:05Z", agent="siren", sigma="homelab-net-user-add"),  # another host
        {"_source": {"wazuh": {"rule": {"id": "x"}}}},  # no host, no time
    ]
    answer = json.dumps({"hits": {"hits": hits}})
    got = findings_in(io.StringIO(answer))
    expect(len(got) == 4, "a finding with no host or time is skipped")
    lines = "\n".join([json.dumps(h["_source"]) for h in hits] + ["not json"])
    expect(len(findings_in(io.StringIO(lines))) == 4, "one finding per line reads the same, and junk is skipped")
    rows, missed = assess(timeline, got)
    expect(missed == 1, "one test missed a rule")
    expect("| seen |" in rows[2], "one of ours inside its window is seen, by sigma_id")
    expect(sysmon in rows[3].split("|")[5], "a stock rule is matched by its id, whatever integration raised it")
    other = [("carbuncle", frozenset({"u-3", "windows-sysmon/u-3"}), when("2026-12-06T18:01:02Z"), None)]
    expect(assess(timeline, other)[1] == 2, "another rule of the same integration is not a match")
    expect(
        "**missed homelab-net-user-add**" in rows[3], "a finding after the window, or on another host, does not count"
    )
    expect("(a command failed)" in rows[3], "a failed command is said")
    no_start = dict(hits[0]["_source"], event={})
    expect(finding(no_start)[2] == when("2026-12-06T18:30:00Z"), "an event with no start falls back to @timestamp")
    skipped = dict(timeline["tests"][0], not_run="a prerequisite check failed", failed=True)
    rows, missed = assess({"tests": [skipped]}, [])
    expect(
        missed == 1 and "(not run: a prerequisite check failed)" in rows[2] and "command failed" not in rows[2],
        "a test whose prerequisite check failed is said to be not run, and counts as missed",
    )
    upper = findings_in(
        io.StringIO(
            json.dumps(
                hit("u-1", "2026-12-06T18:00:05Z", agent="CARBUNCLE", sigma="homelab-net-domain-discovery")["_source"]
            )
        )
    )
    expect(assess({"tests": timeline["tests"][:1]}, upper)[1] == 0, "the agent name is matched without case")

    # fetch pages with search_after and bounds the query by the run.
    asked: list[dict] = []
    pages = [hits[:2], hits[2:4]]

    rules = {"hits": {"hits": [{"_source": {"document": {"id": "u-9", "sigma_id": "homelab-reg-save-hive"}}}]}}
    pages.append([hit("u-9", "2026-12-06T18:00:06Z")])

    def api(method: str, path: str, body: object) -> tuple[int, object]:
        if path.startswith("/wazuh-threatintel-rules"):
            return 200, rules
        asked.append(json.loads(json.dumps(body)))
        return 200, {"hits": {"hits": pages.pop(0) if pages else []}}

    global PAGE
    saved, PAGE = PAGE, 2
    try:
        got = fetch(api, timeline)
    finally:
        PAGE = saved
    expect(len(got) == 5 and len(asked) == 3, "fetch pages until a short page")
    expect(
        "homelab-reg-save-hive" in got[-1][1],
        "a finding that names one of ours only by the indexer's id is matched by its sigma_id",
    )
    expect(asked[1].get("search_after") == hits[1]["sort"], "the next page starts after the last hit")
    rng = asked[0]["query"]["range"]["@timestamp"]
    expect(
        rng["gte"].startswith("2026-12-06T18:00:00") and rng["lte"].startswith("2026-12-06T19:01:10"),
        "the query runs from the first start to an hour after the last end",
    )

    # The replay carries the evidence, in order, and never a verdict.
    turned = {"tests": timeline["tests"][::-1]}
    seen = findings_in(io.StringIO(answer))
    run = replay(turned, [(h, n, at + dt.timedelta(seconds=1), w) for h, n, at, w in seen[:1]] + seen)
    first, second = run["steps"]
    expect((first["technique"], second["technique"]) == ("T1", "T2"), "a replay's moves are in the order they ran")
    expect(
        first["alerts"]
        == [
            {
                "host": "carbuncle",
                "rule": "homelab-net-domain-discovery",
                "event": "2026-12-06T18:00:05.500Z",
                "written": "2026-12-06T18:30:00.000Z",
            }
        ],
        "a move keeps the first alert of its rule, with when it happened and when it was written",
    )
    expect(
        [a["rule"] for a in second["alerts"]] == [sysmon],
        "an alert after the window or from another host is not in the replay",
    )
    expect(
        (first["start"], first["end"], first["to"])
        == ("2026-12-06T18:00:00.000Z", "2026-12-06T18:00:10.000Z", "carbuncle"),
        "a move keeps its window and its host",
    )
    expect(run["date"] == "2026-12-06" and run["id"] == "2026-12-06-atomics", "a replay is dated by its first move")
    expect(
        replay({"tests": [skipped]}, [])["steps"][0]["not_run"] == skipped["not_run"] and "not_run" not in first,
        "a test that did not run says so in the replay, and only that one",
    )
    return 1 if failed else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("timeline", nargs="*")
    ap.add_argument("--findings", help="a _search answer or one finding per line, or - for stdin")
    ap.add_argument("--container", default=CONTAINER, help=f"the indexer's container (default {CONTAINER})")
    ap.add_argument("--save-replay", metavar="FILE", help="also write the run for the watch room to play")
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    if not args.timeline:
        ap.error("give the timeline")
    timeline: dict = {"tests": []}
    for path in args.timeline:
        with open(path, encoding="utf-8") as f:
            timeline["tests"] += json.load(f).get("tests", [])
    if args.findings == "-":
        found = findings_in(sys.stdin)
    elif args.findings:
        with open(args.findings, encoding="utf-8") as f:
            found = findings_in(f)
    else:
        from wazuh5_ruleset import docker_api

        found = fetch(docker_api(args.container), timeline)
    if args.save_replay:
        with open(args.save_replay, "w", encoding="utf-8") as f:
            json.dump(replay(timeline, found), f, indent=2)
            f.write("\n")
    rows, missed = assess(timeline, found)
    print("\n".join(rows))
    tests = len(timeline.get("tests", []))
    print(f"\n{tests - missed} of {tests} tests raised every finding expected of them.")
    return 1 if missed else 0


if __name__ == "__main__":
    sys.exit(main())
