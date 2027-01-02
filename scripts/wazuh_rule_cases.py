#!/usr/bin/env python3
"""What an agent would send for a replay case.

ruleset/tests/*.json under stacks/soc/wazuh/ is a list of cases, each an event
and the rule it must raise. message() turns a case into what an agent's
logcollector sends and the location it sends it from, and
scripts/wazuh5_ruleset.py replays that through the 5.0 engine. A case is one
of two kinds:

  event, data   a Windows event (Security or Sysmon), sent as XML: event_xml()
  audit         a Linux audit event (ADR-0245), sent as its records joined
                with spaces, as logcollector joins them: audit_event()

This file once also ran the cases through a 4.14 wazuh-analysisd's queue
socket. Wazuh 5.0 has no analysisd (ADR-0219), and that runner went with the
4.14 rules in phase 6; the format and its XML are what is left.

Usage: wazuh_rule_cases.py --self-test     (the XML and the audit records)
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

# What each kind of case must carry, for wazuh5_ruleset.py check.
WINDOWS_KEYS = ("event", "data")
AUDIT_KEYS = ("key", "call", "auid", "user", "uid", "exe")
AUDIT_LOG = "/var/log/audit/audit.log"
# x86_64's numbers for the calls the audit rules in ansible/roles/linux_audit
# watch, and one (listxattr, what `ls -l` makes) they record and no rule wants.
CALLS = {"openat": 257, "execve": 59, "listxattr": 194}


def missing(case: dict) -> list[str]:
    """The fields a case lacks for its kind."""
    lacks = [k for k in ("name",) if k not in case]
    if "audit" in case:
        return lacks + [f"audit.{k}" for k in AUDIT_KEYS if k not in case["audit"]]
    return lacks + [k for k in WINDOWS_KEYS if k not in case]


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


def audit_event(case: dict, record: int) -> str:
    """One audit event as the agent sends it, modelled on events captured from
    an SSSD member with auditd's enriched log format (ADR-0245). A record's
    enriched half follows a group separator, and the agent keeps it."""
    a = case["audit"]
    ok = a.get("success", True)
    auid, uid = int(a["auid"]), int(a["uid"])
    # uid 0 in a domain session is root; any other uid here is the session's own.
    who = "root" if uid == 0 else a["user"]
    stamp = f"msg=audit(1767225600.000:{record}):"
    comm = a["exe"].rsplit("/", 1)[-1][:15]
    ids = " ".join(f"{k}={uid}" for k in ("uid", "gid", "euid", "suid", "fsuid", "egid", "sgid", "fsgid"))
    names = " ".join(f'{k}="{who}"' for k in ("UID", "GID", "EUID", "SUID", "FSUID", "EGID", "SGID", "FSGID"))
    syscall = (
        f"type=SYSCALL {stamp} arch=c000003e syscall={CALLS[a['call']]} success={'yes' if ok else 'no'} "
        f"exit={0 if ok else -13} a0=0 a1=0 a2=0 a3=0 items=1 ppid=100 pid=101 auid={auid} {ids} tty=(none) ses=5 "
        f'comm="{comm}" exe="{a["exe"]}" key="{a["key"]}"\x1dARCH=x86_64 SYSCALL={a["call"]} AUID="{a["user"]}" {names}'
    )
    records = [syscall]
    if a["call"] == "execve":
        records.append(f'type=EXECVE {stamp} argc=1 a0="{comm}"')
    records.append(f'type=CWD {stamp} cwd="/"')
    path, owner = a.get("path", a["exe"]), int(a.get("owner", 0))
    records.append(
        f'type=PATH {stamp} item=0 name="{path}" inode=9 dev=08:01 mode=0100600 ouid={owner} ogid={owner} rdev=00:00 '
        "nametype=NORMAL cap_fp=0 cap_fi=0 cap_fe=0 cap_fver=0 cap_frootid=0"
    )
    records.append(f"type=PROCTITLE {stamp} proctitle={comm.encode().hex().upper()}")
    return " ".join(records)


def message(case: dict, record: int) -> tuple[str, str]:
    """(location, event): what the agent sends for this case."""
    if "audit" in case:
        return AUDIT_LOG, audit_event(case, record)
    return "EventChannel", event_xml(case, record)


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
    read = {"key": "k", "call": "openat", "auid": 200001, "user": "u@d", "uid": 0, "exe": "/usr/bin/cat", "path": "/p"}
    where, line = message({"name": "r", "audit": read}, 9)
    refused = audit_event({"name": "r", "audit": {**read, "uid": 200001, "success": False, "owner": 7}}, 9)
    ran = audit_event({"name": "r", "audit": {**read, "call": "execve"}}, 9)
    checks += [
        (message(case, 7) == ("EventChannel", xml), "a Windows case goes out as XML on EventChannel"),
        (where == AUDIT_LOG, "an audit case goes out from audit.log"),
        ("\n" not in line and line.count("audit(1767225600.000:9):") == 4, "one line, every record one event"),
        ("syscall=257 success=yes exit=0 " in line and ' key="k"\x1d' in line, "the call, its outcome and the key"),
        ("auid=200001 uid=0 " in line and 'AUID="u@d" UID="root"' in line, "root keeps the sign-in's auid"),
        ('name="/p"' in line and "ouid=0 " in line, "the path read, root's by default"),
        ("success=no exit=-13 " in refused and "ouid=7 " in refused, "a refused read, and the file's owner"),
        ('UID="u@d" GID="u@d"' in refused and "euid=200001 " in refused, "without sudo the uid is the session's"),
        ("syscall=59 " in ran and "type=EXECVE" in ran and "type=EXECVE" not in line, "only a start has EXECVE"),
        (missing({"name": "n", "event": 1, "data": {}}) == [], "a whole Windows case lacks nothing"),
        (missing({"event": 1}) == ["name", "data"], "a Windows case's missing fields are named"),
        (missing({"name": "n", "audit": read}) == [], "a whole audit case needs no event or data"),
        (missing({"name": "n", "audit": {"key": "k"}})[:2] == ["audit.call", "audit.auid"], "an audit case's are too"),
    ]
    # One PASS line per check: scripts/self-tests.sh counts them.
    for ok, n in checks:
        print(f"{'PASS' if ok else 'FAIL'} {n}")
    return 0 if all(ok for ok, _ in checks) else 1


if __name__ == "__main__":
    if "--self-test" in sys.argv[1:]:
        sys.exit(self_test())
    sys.exit(__doc__)
