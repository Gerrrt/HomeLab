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
says. Only user rules (pfSense labels them `USER_RULE: <descr>`) are reported:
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

WHAT IT CANNOT SEE. Rules inside an anchor are read in the order pfctl prints
them, which is where pf evaluates the anchor. Traffic that matched a rule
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
LABEL = re.compile(r'label\s+"([^"]*)"')
TRACKER = re.compile(r"ridentifier\s+(\d+)")
COUNTERS = re.compile(r"Evaluations:\s*(\d+)\s+Packets:\s*(\d+)\s+Bytes:\s*(\d+)\s+States:\s*(\d+)")
FLAGS = re.compile(r"\bflags\s+(\S+)")
USER = "USER_RULE"


@dataclass
class Entry:
    rule: fc.Rule
    name: str  # the descr, or "tracker N" for a user rule without one
    user: bool
    packets: int = 0


def name_of(raw: str) -> tuple[str, bool]:
    label = LABEL.search(raw)
    text = label.group(1) if label else ""
    user = text == USER or text.startswith(USER + ":")
    descr = text.split(":", 1)[1].strip() if ":" in text else ""
    if user and not descr:
        tracker = TRACKER.search(raw)
        descr = f"tracker {tracker.group(1)}" if tracker else "a user rule with no description"
    return descr or text, user


def parse(text: str) -> tuple[list[Entry], list[str]]:
    """Every pass and block rule, in order, with its packet count."""
    entries: list[Entry] = []
    unreadable: list[str] = []
    for raw in text.splitlines():
        line = raw.strip()
        if line.startswith("["):
            m = COUNTERS.search(line)
            if m and entries and entries[-1] is not None:
                entries[-1].packets += int(m.group(2))
            continue
        if not re.match(r"^(pass|block)\b", line):
            continue
        rules, bad = fc.parse_rules(fc.clean([line]))
        if bad:
            unreadable.append(line)
        if not rules:
            # An outbound rule the parser tolerates without reading. Its
            # counters must not land on the rule above it.
            entries.append(Entry(rule=None, name="", user=False))  # type: ignore[arg-type]
            continue
        name, user = name_of(line)
        entries.append(Entry(rule=rules[0], name=name, user=user))
    return [e for e in entries if e.rule is not None], unreadable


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


def shadowed(entries: list[Entry]) -> list[tuple[Entry, Entry]]:
    """Every user rule with the first earlier rule that covers it."""
    found = []
    for j, later in enumerate(entries):
        if not later.user:
            continue
        for earlier in entries[:j]:
            if covers(earlier.rule, later.rule):
                found.append((later, earlier))
                break
    return found


def iface_of(e: Entry) -> str:
    return e.rule.iface or "any"


def totals(entries: list[Entry]) -> dict[tuple[str, str], int]:
    """Packets per user rule, by (interface, name). pfSense makes several pf
    rules of one UI rule (one per family, one per alias entry), and the UI rule
    is the thing a person keeps or deletes."""
    out: dict[tuple[str, str], int] = {}
    for e in entries:
        if e.user:
            key = (iface_of(e), e.name)
            out[key] = out.get(key, 0) + e.packets
    return out


def _esc(value: str) -> str:
    return value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ")


def render_prom(entries: list[Entry]) -> str:
    lines = [
        "# HELP homelab_pf_rule_packets Packets each user rule has matched since pfSense last loaded the filter.",
        "# TYPE homelab_pf_rule_packets counter",
    ]
    for (iface, name), packets in sorted(totals(entries).items()):
        lines.append(f'homelab_pf_rule_packets{{iface="{_esc(iface)}",rule="{_esc(name)}"}} {packets}')
    lines += [
        "# HELP homelab_pf_rule_shadowed 1 for each user rule an earlier quick rule makes unreachable.",
        "# TYPE homelab_pf_rule_shadowed gauge",
    ]
    seen = set()
    for later, earlier in shadowed(entries):
        key = (iface_of(later), later.name)
        if key in seen:
            continue
        seen.add(key)
        labels = f'iface="{_esc(key[0])}",rule="{_esc(later.name)}",by="{_esc(earlier.name)}"'
        lines.append(f"homelab_pf_rule_shadowed{{{labels}}} 1")
    lines += [
        "# HELP homelab_pf_hygiene_shadowed_rules How many user rules are shadowed, so that none reads as 0, not absent.",
        "# TYPE homelab_pf_hygiene_shadowed_rules gauge",
        f"homelab_pf_hygiene_shadowed_rules {len(seen)}",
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
    for iface, name in quiet:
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
        # An outbound rule the parser does not read; its counters stay its own.
        'pass out on em0 route-to (em0 192.0.2.1) inet from 192.0.2.10 to ! 192.0.2.0/23 keep state label "let out anything"',
        C.format(e=1, p=99999, b=1),
    ]
)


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
        ("one UI rule's pf rules are counted together", count[("igc0.30", "Default allow Imagination")], 10),
        ("an unnamed user rule is named by its tracker", ("igc0.30", "tracker 12") in count, True),
        ("pfSense's own rules are not counted", any(k[1].startswith("Default deny") for k in count), False),
        ("an unread rule's counters do not land on the rule above it", count[("igc0.30", "tracker 12")], 0),
        (
            "the textfile carries a zero count, not absence",
            'homelab_pf_rule_packets{iface="igc0.50",rule="Allow Hicks ssh"} 0' in prom,
            True,
        ),
        ("the textfile counts the shadowed rules", "homelab_pf_hygiene_shadowed_rules 3" in prom, True),
        ("the report says when a shadowed rule does the opposite", "the opposite: pass" in text, True),
        ("the report prints no address", re.search(r"\d+\.\d+\.\d+\.\d+", text) is None, True),
        ("a shadowed rule makes the default run fail", n, 3),
        ("a quoted description stays one label", _esc('a "b"'), 'a \\"b\\"'),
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
    if not entries:
        print("check_pf_hygiene: the firewall answered with no rules; stopping rather than passing", file=sys.stderr)
        return 1
    if "--write-prom" in argv:
        write_prom(render_prom(entries))
        return 0
    text, dead = report(entries)
    print(text)
    return 1 if dead else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
