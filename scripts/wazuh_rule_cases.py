#!/usr/bin/env python3
"""Replay Windows events (Security, Sysmon) through a running wazuh-analysisd.

Run by scripts/check_detection_config.sh inside the pinned wazuh.manager
image, with wazuh-db and wazuh-analysisd started and logall_json on. Not for
the host: it needs the manager's own queue socket.

wazuh-logtest cannot test these rules. It decodes any JSON with the generic
json decoder, and the Windows rules hang off windows_eventchannel, the
built-in decoder a Windows agent's events reach through the analysis queue.
So each case is wrapped in the XML an agent's logcollector sends, as
{"Message": ..., "Event": "<Event>...</Event>"}, and written to the queue
socket as an EventChannel message. Each gets its own EventRecordID; once
every one is in archives.json, alerts.json says which rule each raised.

That analysisd writes an event's alert no later than its archive line is not
something this script can see, so alerts.json is not read the moment the
archive is complete. It is re-read until every case that expects a rule has
its alert, for at most ALERT_WAIT seconds, and then, when any case expects
none, once more ALERT_GRACE seconds later: an absence passes only after a
late alert has had that long to land.

A case passes when its "expect" rule id is among the alerts for its event,
or, for "expect": null, when no alert for it names a rule in this file's
range (100100-100199). The stock rules may alert on it either way, unless the
case also says "silent": true, when no rule at all may. That is how a level 0
rule is tested: analysisd stops at one without recording it in either file, so
what shows it matched is that the stock alert it exists to quiet is missing.

Usage: wazuh_rule_cases.py CASES.json...   (exit 1 on any failed case)
       wazuh_rule_cases.py --self-test     (the XML wrapping, no manager)
"""

from __future__ import annotations

import json
import os
import socket
import sys
import tempfile
import time
from xml.sax.saxutils import escape

QUEUE = "/var/ossec/queue/sockets/queue"
ALERTS = "/var/ossec/logs/alerts/alerts.json"
ARCHIVES = "/var/ossec/logs/archives/archives.json"
FIRST_RECORD = 900000
# Seconds: how long alerts.json may trail archives.json before a case that
# expects a rule fails, and how long a case that expects none waits after.
ALERT_WAIT = 10
ALERT_GRACE = 2
# The audit keywords Windows sets: success 0x8020..., failure 0x8010....
# Operational channels such as Sysmon's carry no audit bit: 0x8000....
KEYWORDS = {
    "success": "0x8020000000000000",
    "failure": "0x8010000000000000",
    "info": "0x8000000000000000",
}
PROVIDERS = {
    "Security": ("Microsoft-Windows-Security-Auditing", "{54849625-5478-4994-a5ba-3e3b0328c30d}"),
    "Microsoft-Windows-Sysmon/Operational": ("Microsoft-Windows-Sysmon", "{5770385f-c22a-43e0-bf4c-06f5698ffbd9}"),
}


def event_xml(case: dict, record: int) -> str:
    # Single-quoted attributes, as the agent writes them: the manager's decoder
    # reads the XML out of the JSON string without undoing its \" escapes, so a
    # double-quoted attribute arrives as \"Name\" and the event is dropped as
    # unreadable. Field names are identifiers, so they need no escaping.
    data = "".join(f"<Data Name='{k}'>{escape(str(v))}</Data>" for k, v in case.get("data", {}).items())
    channel = case.get("channel", "Security")
    provider, guid = PROVIDERS.get(channel, PROVIDERS["Security"])
    outcome = case.get("outcome", "info")
    # The decoder reads AUDIT_SUCCESS or AUDIT_FAILURE from level 0 with an
    # audit keyword; an operational event is Information, level 4.
    level = 4 if outcome == "info" else 0
    return (
        "<Event xmlns='http://schemas.microsoft.com/win/2004/08/events/event'><System>"
        f"<Provider Name='{provider}' Guid='{guid}'/>"
        f"<EventID>{int(case['event'])}</EventID><Version>0</Version><Level>{level}</Level>"
        f"<Task>0</Task><Opcode>0</Opcode><Keywords>{KEYWORDS[outcome]}</Keywords>"
        "<TimeCreated SystemTime='2026-01-01T00:00:00.000000000Z'/>"
        f"<EventRecordID>{record}</EventRecordID><Correlation/>"
        f"<Execution ProcessID='4' ThreadID='8'/><Channel>{escape(channel)}</Channel>"
        f"<Computer>{escape(case.get('computer', 'bahamut'))}</Computer><Security/></System>"
        f"<EventData>{data}</EventData></Event>"
    )


def message(case: dict, record: int) -> bytes:
    body = json.dumps({"Message": case["name"], "Event": event_xml(case, record)})
    return f"f:EventChannel:{body}".encode()


def records_in(path: str) -> dict[str, list[dict]]:
    seen: dict[str, list[dict]] = {}
    if not os.path.exists(path):
        return seen
    with open(path, encoding="utf-8") as f:
        for line in f:
            try:
                doc = json.loads(line)
            except ValueError:
                continue
            rec = doc.get("data", {}).get("win", {}).get("system", {}).get("eventRecordID")
            if rec:
                seen.setdefault(rec, []).append(doc)
    return seen


def read_alerts(
    path: str, positives: dict[str, str], wait: float = ALERT_WAIT, grace: float = ALERT_GRACE
) -> dict[str, list[dict]]:
    """alerts.json, once every record in POSITIVES has its expected rule (or WAIT
    seconds pass), and then once more GRACE seconds later if GRACE is not 0."""
    deadline = time.monotonic() + wait
    alerts = records_in(path)
    while time.monotonic() < deadline and not all(
        rule in [a["rule"]["id"] for a in alerts.get(rec, [])] for rec, rule in positives.items()
    ):
        time.sleep(0.5)
        alerts = records_in(path)
    if grace:
        time.sleep(grace)
        alerts = records_in(path)
    return alerts


def verdict(case: dict, archived: bool, ids: list[str]) -> tuple[bool, str]:
    """Whether CASE passes, given the rule IDS its event raised, and what to print."""
    if not archived:
        return False, "the event never reached the archive"
    if case["expect"] is not None:
        return case["expect"] in ids, f"raised {ids or 'nothing'}"
    if case.get("silent"):
        return not ids, f"raised {ids}" if ids else "no alert"
    ours = [r for r in ids if r.isdigit() and 100100 <= int(r) <= 100199]
    return not ours, f"raised {ours}" if ours else "no local rule"


def run(paths: list[str]) -> int:
    cases = []
    for p in paths:
        with open(p, encoding="utf-8") as f:
            cases += [(os.path.basename(p), c) for c in json.load(f)["cases"]]
    # The socket file can be there before analysisd listens on it.
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
    deadline = time.monotonic() + 90
    while True:
        try:
            sock.connect(QUEUE)
            break
        except OSError:
            if time.monotonic() > deadline:
                print(f"FAIL wazuh-analysisd never listened on {QUEUE}")
                return 1
            time.sleep(1)
    for i, (_, case) in enumerate(cases):
        sock.send(message(case, FIRST_RECORD + i))
    want = {str(FIRST_RECORD + i) for i in range(len(cases))}
    deadline = time.monotonic() + 60
    while not want <= set(records_in(ARCHIVES)) and time.monotonic() < deadline:
        time.sleep(1)
    archived = records_in(ARCHIVES)
    positives = {str(FIRST_RECORD + i): c["expect"] for i, (_, c) in enumerate(cases) if c["expect"] is not None}
    any_null = any(c["expect"] is None for _, c in cases)
    alerts = read_alerts(ALERTS, positives, grace=ALERT_GRACE if any_null else 0)
    failed = 0
    for i, (src, case) in enumerate(cases):
        rec = str(FIRST_RECORD + i)
        ids = [a["rule"]["id"] for a in alerts.get(rec, [])]
        ok, got = verdict(case, rec in archived, ids)
        print(f"{'ok  ' if ok else 'FAIL'} {src}: {case['name']} ({got})")
        failed += not ok
    return 1 if failed else 0


def self_test() -> int:
    case = {
        "name": "n",
        "event": 4769,
        "outcome": "failure",
        "computer": "a<b",
        "data": {"ServiceName": "svc-x", "Odd": "x&y"},
    }
    xml = event_xml(case, 7)
    checks = [
        ("<EventID>4769</EventID>" in xml, "event id"),
        ("0x8010000000000000" in xml, "failure keywords"),
        ("<EventRecordID>7</EventRecordID>" in xml, "record id"),
        ("<Data Name='ServiceName'>svc-x</Data>" in xml, "data field"),
        ('"' not in xml, "no double quote anywhere in the XML"),
        ("x&amp;y" in xml and "a&lt;b" in xml, "escaping"),
        (message(case, 7).startswith(b"f:EventChannel:{"), "queue prefix"),
        ("Microsoft-Windows-Security-Auditing" in xml and "<Level>0</Level>" in xml, "audit event: provider, level 0"),
    ]
    sysmon = event_xml({"name": "s", "event": 1, "channel": "Microsoft-Windows-Sysmon/Operational"}, 8)
    checks += [
        ("Name='Microsoft-Windows-Sysmon'" in sysmon and "{5770385f-" in sysmon, "Sysmon channel: its provider"),
        ("<Level>4</Level>" in sysmon and "0x8000000000000000" in sysmon, "operational event: level 4, no audit bit"),
    ]
    with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
        f.write('{"data":{"win":{"system":{"eventRecordID":"7"}}},"rule":{"id":"100120"}}\n')
        f.write("not json\n")
        f.write('{"data":{"win":{"system":{"eventRecordID":"7"}}},"rule":{"id":"60106"}}\n')
        f.write('{"rule":{"id":"5760"}}\n')
    try:
        seen = records_in(f.name)
    finally:
        os.unlink(f.name)
    checks += [
        ([a["rule"]["id"] for a in seen.get("7", [])] == ["100120", "60106"], "alerts grouped by record"),
        (set(seen) == {"7"}, "lines without a record, or not JSON, ignored"),
        (records_in(f.name) == {}, "a missing file reads as empty"),
    ]
    # An alert that lands after the first read is still seen: by the wait when
    # a case expects it, and by the grace re-read when the case expects none.
    import threading

    with tempfile.TemporaryDirectory() as d:
        late = os.path.join(d, "alerts.json")

        def land(rec: str, rule: str) -> None:
            with open(late, "a", encoding="utf-8") as out:
                out.write(
                    json.dumps({"data": {"win": {"system": {"eventRecordID": rec}}}, "rule": {"id": rule}}) + "\n"
                )

        threading.Timer(0.2, land, ("8", "100121")).start()
        waited = read_alerts(late, {"8": "100121"}, wait=5, grace=0)
        threading.Timer(0.2, land, ("9", "100122")).start()
        graced = read_alerts(late, {}, wait=0, grace=1)
        checks += [
            ([a["rule"]["id"] for a in waited.get("8", [])] == ["100121"], "an expected alert is waited for"),
            ("9" in graced, "an alert after the first read is seen before a null case passes"),
        ]
    fires, none, silent = {"expect": "100120"}, {"expect": None}, {"expect": None, "silent": True}
    checks += [
        (verdict(fires, True, ["60106", "100120"])[0], "an expected rule among others passes"),
        (not verdict(fires, True, ["60106"])[0], "an expected rule that did not fire fails"),
        (verdict(none, True, ["60106"])[0], "a stock alert passes a case that expects no local rule"),
        (not verdict(none, True, ["100199"])[0], "a local alert fails it"),
        (verdict(silent, True, [])[0], "no alert at all passes a silent case"),
        (not verdict(silent, True, ["92213"])[0], "a stock alert fails a silent case"),
        (not verdict(silent, False, [])[0], "an event that never arrived is not silence"),
    ]
    # One PASS line per check: scripts/self-tests.sh counts them.
    for ok, n in checks:
        print(f"{'PASS' if ok else 'FAIL'} {n}")
    return 0 if all(ok for ok, _ in checks) else 1


if __name__ == "__main__":
    if "--self-test" in sys.argv[1:]:
        sys.exit(self_test())
    if not sys.argv[1:]:
        sys.exit(__doc__)
    sys.exit(run(sys.argv[1:]))
