#!/usr/bin/env python3
"""The Windows event XML a replay case stands for.

ruleset/tests/*.json under stacks/soc/wazuh/ is a list of cases, each a
Windows event (Security or Sysmon) and the rule it must raise. event_xml()
turns a case into the XML an agent's logcollector sends, and
scripts/wazuh5_ruleset.py replays that through the 5.0 engine.

This file once also ran the cases through a 4.14 wazuh-analysisd's queue
socket. Wazuh 5.0 has no analysisd (ADR-0219), and that runner went with the
4.14 rules in phase 6; the format and its XML are what is left.

Usage: wazuh_rule_cases.py --self-test     (the XML wrapping)
"""

from __future__ import annotations

import sys
from xml.sax.saxutils import escape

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
        ("Microsoft-Windows-Security-Auditing" in xml and "<Level>0</Level>" in xml, "audit event: provider, level 0"),
    ]
    sysmon = event_xml({"name": "s", "event": 1, "channel": "Microsoft-Windows-Sysmon/Operational"}, 8)
    checks += [
        ("Name='Microsoft-Windows-Sysmon'" in sysmon and "{5770385f-" in sysmon, "Sysmon channel: its provider"),
        ("<Level>4</Level>" in sysmon and "0x8000000000000000" in sysmon, "operational event: level 4, no audit bit"),
    ]
    # One PASS line per check: scripts/self-tests.sh counts them.
    for ok, n in checks:
        print(f"{'PASS' if ok else 'FAIL'} {n}")
    return 0 if all(ok for ok, _ in checks) else 1


if __name__ == "__main__":
    if "--self-test" in sys.argv[1:]:
        sys.exit(self_test())
    sys.exit(__doc__)
