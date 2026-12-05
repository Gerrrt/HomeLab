#!/usr/bin/env python3
"""Find firewall rules that can never match, and count what each one matches (ADR-0181).

Two kinds of dead rule hide in a ruleset that grows by hand in pfSense's UI:

  - SHADOWED: a `quick` rule above it matches every packet it would, so pf
    decides before it is reached. It still reads as policy in the UI, and a
    person who edits it changes nothing. Worse, the rule above may do the
    opposite of what it says.
  - UNUSED: nothing has matched it in a month. It may be a path nobody uses
    any more, which is attack surface for nothing.

The first is a fact about the ruleset, read once. The second needs history:
pf's counters reset whenever pfSense reloads the filter, so this script only
reports each rule's packet count now, and Prometheus keeps the month.

The ruleset is read from the firewall's gate (scripts/firewall-gate.sh,
ADR-0150) with the verb `pf-counters`, `pfctl -a '*' -vsr`. It is parsed with
check_firewall_claims.py's reader, so the two checks agree on what a rule
says. Only user rules (pfSense marks them `label "tags=user_rule"`, or
`USER_RULE: <descr>` on older releases) are reported:
pfSense's own rules are not the operator's to fix. Output names a rule by its
interface and description, never by its body, and no address is printed:
docs/security.md does not publish rule bodies (ADR-0026).

WHAT COUNTS AS SHADOWED, deliberately narrowly: an earlier `quick` rule with
no condition this parser cannot vouch for, on the same interface or on every
interface, in the same direction or both, whose family, protocol, source,
destination and ports are each the later rule's or unrestricted, and whose
TCP flags are no narrower. A rule covered only by two rules together, or by a
table that happens to hold the later rule's addresses, is not reported. A
miss is a dead rule left alone; a false report would send someone to delete a
live one.

A UI RULE, NOT A PF RULE. pfSense turns one rule in its UI into several pf
rules (one per address family, one per alias entry), all with the UI rule's
tracker (`ridentifier`). A UI rule is reported as shadowed only when every
one of its pf rules is: an IPv4-only block above a dual-stack pass leaves the
IPv6 half live. Counts and findings are keyed by interface and tracker, so
two UI rules that share a description stay two.

WHAT IT CANNOT SEE. Rules inside an anchor (`anchor "x" ... { }`) take the
anchor's own conditions, which this parser does not carry, so they are left
out both ways: never reported, and never taken to shadow a rule outside.
That can miss a dead rule, never invent one. Traffic that matched a rule
between the last collection and a filter reload is never counted, so a rule
used for a few minutes a month can read as unused. PfRuleUnused is `info` for
that reason: a prompt to look, not a finding.

Usage:
  scripts/check_pf_hygiene.py               report shadowed and quiet rules; exit 1 on a shadowed one
  scripts/check_pf_hygiene.py --write-prom  write homelab-pf-hygiene.prom into $TEXTFILE_DIR
                                            (default /var/lib/node_exporter/textfile_collector)
  scripts/check_pf_hygiene.py --self-test   run the fixtures below
"""

from __future__ import annotations

import os
import pathlib
import re
import sys
from dataclasses import dataclass

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

import check_firewall_claims as fc

PROM_NAME = "homelab-pf-hygiene.prom"
LABELS = re.compile(r'label\s+"([^"]*)"')
TRACKER = re.compile(r"ridentifier\s+(\d+)")
COUNTERS = re.compile(r"Evaluations:\s*(\d+)\s+Packets:\s*(\d+)\s+Bytes:\s*(\d+)\s+States:\s*(\d+)")
FLAGS = re.compile(r"\bflags\s+(\S+)")
USER = "USER_RULE"


@dataclass
class Entry:
    rule: fc.Rule
    name: str  # the descr, or "tracker N" for a user rule without one
    user: bool
    tracker: str = ""
    packets: int = 0


def name_of(raw: str) -> tuple[str, bool]:
    """A rule's UI description, and whether it is a user rule. pfSense marks
    a user rule one of two ways: current releases add `label "tags=user_rule"`
    (a comma-separated list that holds `user_rule`) with the description in
    `label "descr=..."`, beside `label "id=<tracker>"`; older ones a single
    `label "USER_RULE: <descr>"`. The live ruleset (2026-12-05) uses only the
    first form: 249 rules carry exactly id=, tags=user_rule and descr=."""
    labels = LABELS.findall(raw)
    keyed = dict(lab.split("=", 1) for lab in labels if re.match(r"^(id|tags|descr)=", lab))
    if "user_rule" in keyed.get("tags", "").split(","):
        user, descr = True, keyed.get("descr", "").strip()
        text = descr
    else:
        text = next((lab for lab in labels if not re.match(r"^(id|tags|descr)=", lab)), "")
        user = text == USER or text.startswith(USER + ":")
        descr = text.split(":", 1)[1].strip() if ":" in text else ""
    if user and not descr:
        tracker = TRACKER.search(raw)
        descr = f"tracker {tracker.group(1)}" if tracker else "a user rule with no description"
    return descr or text, user


def parse(text: str) -> tuple[list[Entry], list[str]]:
    """Every top-level pass and block rule, in order, with its packet count.

    Every other line pfctl prints (an anchor, a match or nat rule, a closing
    brace) gets a placeholder, so that the counter lines under it are never
    added to the rule above it."""
    entries: list[Entry | None] = []
    unreadable: list[str] = []
    depth = 0
    for raw in text.splitlines():
        line = raw.strip()
        if not line:
            continue
        if line.startswith("["):
            m = COUNTERS.search(line)
            if m and entries and entries[-1] is not None:
                entries[-1].packets += int(m.group(2))
            continue
        if line == "}":
            depth = max(0, depth - 1)
            entries.append(None)
            continue
        opens = line.endswith("{")
        if opens or depth or not re.match(r"^(pass|block)\b", line):
            entries.append(None)
            depth += opens
            continue
        rules, bad = fc.parse_rules(fc.clean([line]))
        if bad:
            unreadable.append(line)
        if not rules:
            # An outbound rule the parser tolerates without reading.
            entries.append(None)
            continue
        name, user = name_of(line)
        tracker = TRACKER.search(line)
        entries.append(Entry(rule=rules[0], name=name, user=user, tracker=tracker.group(1) if tracker else ""))
    return [e for e in entries if e is not None], unreadable


def _flags(rule: fc.Rule) -> str:
    m = FLAGS.search(rule.text)
    return m.group(1) if m else "any"


def covers(a: fc.Rule, b: fc.Rule) -> bool:
    """Does quick rule `a` match every packet rule `b` would?"""
    if not a.quick or a.conditional:
        return False
    if a.direction is not None and a.direction != b.direction:
        return False
    if a.iface is not None and (a.iface_negated or b.iface_negated or a.iface != b.iface):
        return False
    if a.family is not None and a.family != b.family:
        return False
    if a.proto is not None and a.proto != b.proto:
        return False
    if a.src != "any" and a.src != b.src:
        return False
    if a.dst != "any" and a.dst != b.dst:
        return False
    if a.sport is not None and a.sport != b.sport:
        return False
    if a.dport is not None and a.dport != b.dport:
        return False
    # `flags S/SA` matches only a TCP connection's first packet, so it covers
    # a TCP rule with the same flags and not one that matches any packet. pf
    # ignores flags for a packet that is not TCP, so a UDP rule is covered.
    if b.proto is not None and b.proto != "tcp":
        return True
    return _flags(a) == _flags(b) or _flags(a) == "any"


def iface_of(e: Entry) -> str:
    return e.rule.iface or "any"


def key_of(e: Entry) -> tuple[str, str, str]:
    """One UI rule: its interface, its tracker, and its name for display."""
    return (iface_of(e), e.tracker, e.name)


def shadowed(entries: list[Entry]) -> list[tuple[Entry, Entry]]:
    """Every user UI rule all of whose pf rules an earlier rule covers, with
    the rule that covers its first one."""
    per: dict[tuple[str, str, str], list[tuple[Entry, Entry | None]]] = {}
    for j, later in enumerate(entries):
        if not later.user:
            continue
        by = next((earlier for earlier in entries[:j] if covers(earlier.rule, later.rule)), None)
        per.setdefault(key_of(later), []).append((later, by))
    return [(rows[0][0], rows[0][1]) for rows in per.values() if all(b is not None for _, b in rows)]  # type: ignore[misc]


def totals(entries: list[Entry]) -> dict[tuple[str, str, str], int]:
    """Packets per user UI rule, by (interface, tracker, name). pfSense makes
    several pf rules of one UI rule, and the UI rule is the thing a person
    keeps or deletes."""
    out: dict[tuple[str, str, str], int] = {}
    for e in entries:
        if e.user:
            out[key_of(e)] = out.get(key_of(e), 0) + e.packets
    return out


def _esc(value: str) -> str:
    return value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ")


def render_prom(entries: list[Entry]) -> str:
    lines = [
        "# HELP homelab_pf_rule_packets Packets each user rule has matched since pfSense last loaded the filter.",
        "# TYPE homelab_pf_rule_packets counter",
    ]
    for (iface, tracker, name), packets in sorted(totals(entries).items()):
        labels = f'iface="{_esc(iface)}",tracker="{_esc(tracker)}",rule="{_esc(name)}"'
        lines.append(f"homelab_pf_rule_packets{{{labels}}} {packets}")
    lines += [
        "# HELP homelab_pf_rule_shadowed 1 for each user rule an earlier quick rule makes unreachable.",
        "# TYPE homelab_pf_rule_shadowed gauge",
    ]
    dead = shadowed(entries)
    for later, earlier in dead:
        labels = (
            f'iface="{_esc(iface_of(later))}",tracker="{_esc(later.tracker)}",'
            f'rule="{_esc(later.name)}",by="{_esc(earlier.name)}"'
        )
        lines.append(f"homelab_pf_rule_shadowed{{{labels}}} 1")
    lines += [
        "# HELP homelab_pf_hygiene_shadowed_rules How many user rules are shadowed, so that none reads as 0, not absent.",
        "# TYPE homelab_pf_hygiene_shadowed_rules gauge",
        f"homelab_pf_hygiene_shadowed_rules {len(dead)}",
    ]
    return "\n".join(lines) + "\n"


def write_prom(text: str) -> None:
    directory = pathlib.Path(os.environ.get("TEXTFILE_DIR", "/var/lib/node_exporter/textfile_collector"))
    if not (directory.is_dir() and os.access(directory, os.W_OK)):
        return
    tmp = directory / f"{PROM_NAME}.{os.getpid()}"
    tmp.write_text(text, encoding="utf-8")
    tmp.chmod(0o644)
    tmp.replace(directory / PROM_NAME)


def report(entries: list[Entry]) -> tuple[str, int]:
    lines = []
    dead = shadowed(entries)
    for later, earlier in dead:
        verdict = (
            "the same action" if later.rule.action == earlier.rule.action else f"the opposite: {earlier.rule.action}"
        )
        lines.append(
            f"shadowed: {iface_of(later)} '{later.name}' never matches; "
            f"'{earlier.name}' above it takes every packet it would, with {verdict}"
        )
    quiet = sorted(k for k, v in totals(entries).items() if v == 0)
    for iface, _tracker, name in quiet:
        lines.append(f"no packets since the filter last loaded: {iface} '{name}'")
    users = len(totals(entries))
    lines.append(
        f"pf hygiene: {users} user rules, {len(dead)} shadowed, {len(quiet)} with no packets since the last load"
    )
    return "\n".join(lines), len(dead)


# --------------------------------------------------------------------------
# Synthetic, in the shape `pfctl -vsr` prints, from the documentation ranges.

C = "  [ Evaluations: {e:<8} Packets: {p:<8} Bytes: {b:<10} States: 0     ]\n  [ Inserted: uid 0 pid 1 State Creations: 0     ]"


def _rule(body: str, label: str, packets: int = 0, tracker: int = 1) -> str:
    return f'{body} ridentifier {tracker} label "{label}"\n' + C.format(e=10, p=packets, b=packets * 60)


FIXTURE = "\n".join(
    [
        _rule("block drop in log inet all", "Default deny rule IPv4", 900),
        _rule("block drop in log quick on igc0.50 inet from any to 192.0.2.10", "USER_RULE: Block WAN address", 5, 2),
        _rule(
            "pass in quick on igc0.50 inet proto tcp from <OPT2__NETWORK> to 10.0.30.5 port = https flags S/SA keep state",
            "USER_RULE: Allow Hicks to the NAS",
            40,
            3,
        ),
        # Same match as the rule above, a block: dead, and it says the opposite.
        _rule(
            "block drop in quick on igc0.50 inet proto tcp from <OPT2__NETWORK> to 10.0.30.5 port = https flags S/SA",
            "USER_RULE: Block Hicks to the NAS",
            0,
            4,
        ),
        # Narrower than the catch-all below it would be, but it comes first: live.
        _rule(
            "pass in quick on igc0.50 inet proto tcp from <OPT2__NETWORK> to 10.0.30.6 port = ssh flags S/SA keep state",
            "USER_RULE: Allow Hicks ssh",
            0,
            5,
        ),
        _rule(
            "pass in quick on igc0.50 inet from <OPT2__NETWORK> to any flags S/SA keep state",
            "USER_RULE: Default allow Hicks",
            700,
            6,
        ),
        # Below the catch-all on the same interface and family: dead.
        _rule(
            "pass in quick on igc0.50 inet proto udp from <OPT2__NETWORK> to 10.0.30.7 port = domain keep state",
            "USER_RULE: Allow Hicks DNS to the NAS",
            0,
            7,
        ),
        # Another interface: the Hicks catch-all does not reach it.
        _rule(
            "pass in quick on igc0.30 inet proto udp from <OPT4__NETWORK> to 10.0.30.7 port = domain keep state",
            "USER_RULE: Allow Imagination DNS",
            12,
            8,
        ),
        # Same body as Imagination DNS, but `tagged` is a condition: the first
        # cannot be vouched for, so the second is not reported as shadowed by it.
        _rule(
            "pass in quick on igc0.30 inet proto udp from <OPT4__NETWORK> to 10.0.30.8 port = domain tagged X keep state",
            "USER_RULE: Tagged DNS",
            0,
            9,
        ),
        _rule(
            "pass in quick on igc0.30 inet proto udp from <OPT4__NETWORK> to 10.0.30.8 port = domain keep state",
            "USER_RULE: Untagged DNS",
            3,
            10,
        ),
        # pfSense makes one UI rule into one pf rule per family: counted together.
        _rule(
            "pass in quick on igc0.30 inet6 from <OPT4__NETWORK> to any flags S/SA keep state",
            "USER_RULE: Default allow Imagination",
            4,
            11,
        ),
        _rule(
            "pass in quick on igc0.30 inet from <OPT4__NETWORK> to any flags S/SA keep state",
            "USER_RULE: Default allow Imagination",
            6,
            11,
        ),
        _rule("pass in quick on igc0.30 inet from <OPT4__NETWORK> to any flags S/SA keep state", "USER_RULE", 0, 12),
        # pfSense's IPv4-only block above a dual-stack UI rule: the IPv6 half
        # is live, so the UI rule is not shadowed.
        _rule("block drop in quick on igc0.40 inet from any to any", "USER_RULE: Block CasaBonita v4", 2, 13),
        _rule("pass in quick on igc0.40 inet6 from any to any keep state", "USER_RULE: Allow CasaBonita", 0, 14),
        _rule("pass in quick on igc0.40 inet from any to any keep state", "USER_RULE: Allow CasaBonita", 0, 14),
        # Two UI rules with one description are two rules.
        _rule(
            "pass in quick on igc0.20 inet proto udp from any to 10.0.20.1 port = ntp keep state",
            "USER_RULE: NTP",
            9,
            15,
        ),
        _rule(
            "pass in quick on igc0.20 inet proto udp from any to 10.0.20.2 port = ntp keep state",
            "USER_RULE: NTP",
            0,
            16,
        ),
        # A quick rule inside an anchor carries the anchor's conditions, which
        # this parser does not: it shadows nothing, and the anchor's counters
        # are not the rule's above it.
        'anchor "scoped/*" in on igc0.30 all {',
        C.format(e=1, p=55555, b=1),
        "  pass in quick inet proto udp from any to 10.0.20.9 port = snmp keep state",
        C.format(e=1, p=1, b=1),
        "}",
        _rule(
            "pass in quick on igc0.20 inet proto udp from any to 10.0.20.9 port = snmp keep state",
            "USER_RULE: SNMP",
            4,
            17,
        ),
        # The current pfSense form: id, type and descr labels, no USER_RULE.
        (
            "pass in quick on igc0.60 inet proto tcp from any to 10.0.60.2 port = https flags S/SA keep state"
            ' ridentifier 1733000001 label "id=1733000001" label "tags=user_rule" label "descr=Allow web: new form"'
        ),
        C.format(e=3, p=21, b=1),
        (
            "block drop in quick on igc0.60 inet proto tcp from any to 10.0.60.2 port = https flags S/SA"
            ' ridentifier 1733000002 label "id=1733000002" label "tags=user_rule" label "descr=Block web: new form"'
        ),
        C.format(e=0, p=0, b=0),
        # A system rule in the same form is not the operator's.
        'block drop in quick on igc0.60 inet from any to 10.0.60.9 ridentifier 1000000105 label "Block snort2c hosts"',
        C.format(e=1, p=1, b=1),
        # An outbound rule the parser does not read; its counters stay its own.
        'pass out on em0 route-to (em0 192.0.2.1) inet from 192.0.2.10 to ! 192.0.2.0/23 keep state label "let out anything"',
        C.format(e=1, p=99999, b=1),
    ]
)


def refusal(entries: list[Entry]) -> str | None:
    """Why a read cannot be trusted, or None. A ruleset with no user rule in
    it is one this parser has misread (every pfSense estate has some), and
    reporting it would read as a clean bill (first run, 2026-12-05)."""
    if not entries:
        return "the firewall answered with no rules"
    if not any(e.user for e in entries):
        return f"read {len(entries)} rules and none of them is a user rule, so the parse is wrong"
    return None


def self_test() -> int:
    entries, unreadable = parse(FIXTURE)
    dead = {(later.name, earlier.name) for later, earlier in shadowed(entries)}
    count = totals(entries)
    prom = render_prom(entries)
    text, n = report(entries)
    cases = [
        ("every rule in the fixture is read", unreadable, []),
        (
            "a later block with the same match as a quick pass is shadowed",
            ("Block Hicks to the NAS", "Allow Hicks to the NAS") in dead,
            True,
        ),
        (
            "a rule below its interface's catch-all is shadowed",
            ("Allow Hicks DNS to the NAS", "Default allow Hicks") in dead,
            True,
        ),
        ("a narrow rule above the catch-all is not", any(d[0] == "Allow Hicks ssh" for d in dead), False),
        (
            "another interface's rule is not shadowed by this one's catch-all",
            any(d[0] == "Allow Imagination DNS" for d in dead),
            False,
        ),
        ("a conditional rule shadows nothing", any(d[0] == "Untagged DNS" for d in dead), False),
        ("a non-quick default rule shadows nothing", any(d[1] == "Default deny rule IPv4" for d in dead), False),
        ("one UI rule's pf rules are counted together", count[("igc0.30", "11", "Default allow Imagination")], 10),
        ("an unnamed user rule is named by its tracker", ("igc0.30", "12", "tracker 12") in count, True),
        ("pfSense's own rules are not counted", any(k[2].startswith("Default deny") for k in count), False),
        ("an unread rule's counters do not land on the rule above it", count[("igc0.30", "12", "tracker 12")], 0),
        ("a UI rule with one live pf rule is not shadowed", any(d[0] == "Allow CasaBonita" for d in dead), False),
        (
            "two UI rules with one name are counted apart",
            (count[("igc0.20", "15", "NTP")], count[("igc0.20", "16", "NTP")]),
            (9, 0),
        ),
        ("a rule in an anchor shadows nothing outside it", any(d[0] == "SNMP" for d in dead), False),
        ("an anchor's counters do not land on the rule above it", count[("igc0.20", "16", "NTP")], 0),
        (
            "the textfile carries a zero count, not absence",
            'homelab_pf_rule_packets{iface="igc0.50",tracker="5",rule="Allow Hicks ssh"} 0' in prom,
            True,
        ),
        ("the textfile counts the shadowed rules", "homelab_pf_hygiene_shadowed_rules 4" in prom, True),
        ("the report says when a shadowed rule does the opposite", "the opposite: pass" in text, True),
        ("the report prints no address", re.search(r"\d+\.\d+\.\d+\.\d+", text) is None, True),
        ("a shadowed rule makes the default run fail", n, 4),
        ("a quoted description stays one label", _esc('a "b"'), 'a \\"b\\"'),
        ("the current label form is a user rule", count.get(("igc0.60", "1733000001", "Allow web: new form")), 21),
        (
            "a current-form rule is shadowed like any other",
            ("Block web: new form", "Allow web: new form") in dead,
            True,
        ),
        ("a system rule is not a user rule", any("snort2c" in k[2] for k in count), False),
        ("a read with user rules is trusted", refusal(entries), None),
        ("a read with no rules is refused", refusal([]) is not None, True),
        (
            "a read with only pfSense's own rules is refused",
            refusal([e for e in entries if not e.user]) is not None,
            True,
        ),
    ]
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
    entries, unreadable = parse(fc.ssh("pf-counters"))
    if unreadable:
        # Same stance as check_firewall_claims.py: a rule this cannot read
        # might be the one that shadows another, so stop rather than pass.
        print(
            f"check_pf_hygiene: {len(unreadable)} rule(s) this parser cannot read; stopping rather than passing",
            file=sys.stderr,
        )
        return 1
    why = refusal(entries)
    if why:
        print(f"check_pf_hygiene: {why}; stopping rather than passing", file=sys.stderr)
        return 1
    if "--write-prom" in argv:
        write_prom(render_prom(entries))
        return 0
    text, dead = report(entries)
    print(text)
    return 1 if dead else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
