#!/usr/bin/env python3
"""Check docs/network.md's host tables against what the firewall sees (ADR-0157).

docs/network.md is the authority for hosts and addresses (CLAUDE.md). Nothing
checked that against the network: a device given a static address and never
written down, or a documented address now answered by different hardware,
stayed invisible until someone read the ARP table by hand. The unknown-device
rules in loki/rules/security.rules.yaml (ADR-0019) see a new MAC take a DHCP
lease. They do not see an address set statically, and they do not read the
document.

So this asks morpheus, through the job key's gate (scripts/firewall-gate.sh),
for two things:

  - `arp-table`: `arp -an`, the neighbours on every interface right now;
  - `config-xml`: for each interface's DHCP pool ranges. The config holds
    hashes and keys. It is parsed in memory, never written, and nothing from
    it is printed but the pool bounds' segment.

For each VLAN interface (igc0.N) and the switch LAN (igc0) it reports:

  undocumented  a neighbour outside every DHCP pool of that segment, whose
                address no row of that segment's table in network.md holds.
                A static or a reservation nobody wrote down.
  different     a neighbour at a documented address whose MAC OUI is not the
                row's. Different hardware answering a documented address.
  absent        a documented address with no neighbour entry. Information
                only: an ARP entry expires after twenty minutes of silence,
                so a device that is off or idle is absent and is not wrong.

Exit 1 when there is anything undocumented or different, 0 otherwise, and 2
when the firewall cannot be read. Run by the network-inventory timer through
run-scheduled.sh, so a finding is a ScheduledJobFailed alert and nothing new.

The output goes to the journal on prometheus. It names segments and host
addresses, as `arp -an` on the firewall would, and never a full MAC: only
the OUI, which is what network.md itself publishes.

Usage:
  scripts/check_network_inventory.py              read the firewall and report
  scripts/check_network_inventory.py --self-test  run the fixtures
"""

from __future__ import annotations

import ipaddress
import os
import pathlib
import re
import subprocess
import sys
import xml.etree.ElementTree as ET
from dataclasses import dataclass

REPO = pathlib.Path(__file__).resolve().parent.parent
NETWORK_MD = REPO / "docs" / "network.md"

ARP_RE = re.compile(
    r"^\S+ \((?P<ip>\d+\.\d+\.\d+\.\d+)\) at (?P<mac>[0-9a-f:]{17}|\(incomplete\)) on (?P<iface>\S+)(?P<rest>.*)$"
)
IPV4_RE = re.compile(r"\b(\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3})\b")
# A full address, or the last octet alone (`.23`), as network.md abbreviates
# within a segment: `10.0.20.21`–`.23`, and `.103`, `.107` in a pool row.
ADDR_TOKEN_RE = re.compile(r"(?<![\d.])(\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}|\.\d{1,3})(?![\d.])")
RANGE_SEP_RE = re.compile(r"^[`\s]*[–-][`\s]*$")


def addresses(cell: str, prefix: str | None) -> list[str]:
    """Every address an IP cell names, with abbreviations and ranges expanded.

    `.N` takes the first three octets of the full address before it in the
    cell, or of `prefix`, the segment's. Two tokens joined by an en dash or a
    hyphen and nothing else are a range of last octets.
    """
    out: list[str] = []
    tokens = list(ADDR_TOKEN_RE.finditer(cell))
    for n, m in enumerate(tokens):
        tok = m.group(1)
        if tok.startswith("."):
            if prefix is None:
                continue
            ip = prefix + tok
        else:
            ip = tok
            prefix = tok.rsplit(".", 1)[0]
        if n and out and RANGE_SEP_RE.match(cell[tokens[n - 1].end() : m.start()]):
            lo, hi = int(out[-1].rsplit(".", 1)[1]), int(ip.rsplit(".", 1)[1])
            base = ip.rsplit(".", 1)[0]
            out += [f"{base}.{o}" for o in range(lo + 1, hi + 1)]
        else:
            out.append(ip)
    return out


OUI_RE = re.compile(r"\b([0-9a-f]{2}:[0-9a-f]{2}:[0-9a-f]{2}):xx:xx:xx\b")


@dataclass(frozen=True)
class Neighbour:
    segment: str
    ip: str
    oui: str


# --------------------------------------------------------------------------
# The document
# --------------------------------------------------------------------------


def documented(text: str) -> dict[str, dict[str, set[str]]]:
    """{segment: {ip: {oui, ...}}} from each `## ... VLAN N` and `## LAN` table.

    The segment is the VLAN number as a string, or "lan". The OUIs are the
    row's `xx:xx:xx`-masked MAC column; a row with no OUI gives an empty set,
    which matches any hardware.
    """
    out: dict[str, dict[str, set[str]]] = {}
    headings = list(re.finditer(r"^##\s+(.+)$", text, re.MULTILINE))
    for i, h in enumerate(headings):
        title = h.group(1).strip()
        vlan = re.search(r"VLAN\s+(\d+)", title)
        if vlan:
            seg = vlan.group(1)
        elif title.upper() == "LAN":
            seg = "lan"
        else:
            continue
        end = headings[i + 1].start() if i + 1 < len(headings) else len(text)
        body = text[h.end() : end]
        rows: list[str] = []
        for line in body.splitlines():
            if line.startswith("|"):
                rows.append(line)
            elif rows:
                break  # the first table only: a later one is notes, not hosts
        if len(rows) < 3:
            continue
        header = [c.strip() for c in rows[0].strip("|").split("|")]
        if "IP" not in header:
            continue
        ip_col = header.index("IP")
        mac_col = next((n for n, c in enumerate(header) if c.startswith("MAC")), None)
        hosts = out.setdefault(seg, {})
        full = IPV4_RE.search("\n".join(r.strip("|").split("|")[ip_col] for r in rows[2:] if r.count("|") > ip_col))
        prefix = full.group(1).rsplit(".", 1)[0] if full else None
        for row in rows[2:]:
            cells = [c.strip() for c in row.strip("|").split("|")]
            if len(cells) <= ip_col:
                continue
            ouis = (
                set(OUI_RE.findall(cells[mac_col].lower())) if mac_col is not None and len(cells) > mac_col else set()
            )
            for ip in addresses(cells[ip_col], prefix):
                hosts.setdefault(ip, set()).update(ouis)
    return out


# --------------------------------------------------------------------------
# The firewall
# --------------------------------------------------------------------------


def wan_interfaces(config_xml: str) -> set[str]:
    """The interface config.xml assigns to the WAN: igc0.2 since 2026-12-18,
    em0 before it and again on a rollback. Read, not named here, because the WAN
    is now a VLAN on the same parent as the segments, and igc0.2 would
    otherwise read as a segment "2" whose ISP gateway is undocumented."""
    root = ET.fromstring(config_xml)
    return {el.findtext("if") or "" for el in root.findall("./interfaces/wan")} - {""}


def wan_or_refuse(config_xml: str) -> set[str]:
    """The WAN interfaces, or an empty set after saying why the run stops."""
    wan = wan_interfaces(config_xml)
    if not wan:
        print("config.xml names no WAN interface, so its neighbours cannot be told from a segment's", file=sys.stderr)
    return wan


def segment_of(iface: str, wan: frozenset[str] | set[str] = frozenset()) -> str | None:
    """igc0.30 -> "30", igc0 -> "lan"; the WAN, or anything else -> None."""
    if iface in wan:
        return None
    m = re.fullmatch(r"igc0(?:\.(\d+))?", iface)
    if not m:
        return None
    return m.group(1) or "lan"


def neighbours(arp_text: str, wan: frozenset[str] | set[str] = frozenset()) -> list[Neighbour]:
    out = []
    for line in arp_text.splitlines():
        m = ARP_RE.match(line.strip())
        if not m or m.group("mac") == "(incomplete)" or "permanent" in m.group("rest"):
            # Unresolved, or the firewall's own address. A DHCP static mapping
            # with Static ARP ticked also prints `permanent`, so such a host
            # would be dropped here too and could only ever read as absent.
            continue
        seg = segment_of(m.group("iface"), wan)
        if seg is not None:
            out.append(Neighbour(seg, m.group("ip"), m.group("mac")[:8]))
    return out


def pools(config_xml: str) -> dict[str, list[tuple[ipaddress.IPv4Address, ipaddress.IPv4Address]]]:
    """{segment: [(from, to), ...]} from config.xml's <dhcpd> ranges."""
    root = ET.fromstring(config_xml)
    iface_of = {el.tag: (el.findtext("if") or "") for el in root.findall("./interfaces/*")}
    wan = wan_interfaces(config_xml)
    out: dict[str, list[tuple[ipaddress.IPv4Address, ipaddress.IPv4Address]]] = {}
    for el in root.findall("./dhcpd/*"):
        seg = segment_of(iface_of.get(el.tag, ""), wan)
        if seg is None or el.find("enable") is None:
            continue
        for rng in el.iter("range"):
            lo, hi = rng.findtext("from"), rng.findtext("to")
            if lo and hi:
                out.setdefault(seg, []).append((ipaddress.IPv4Address(lo), ipaddress.IPv4Address(hi)))
    return out


def in_pool(ip: str, ranges: list[tuple[ipaddress.IPv4Address, ipaddress.IPv4Address]]) -> bool:
    a = ipaddress.IPv4Address(ip)
    return any(lo <= a <= hi for lo, hi in ranges)


# --------------------------------------------------------------------------
# The diff
# --------------------------------------------------------------------------


def diff(
    docs: dict[str, dict[str, set[str]]],
    seen: list[Neighbour],
    pool: dict[str, list[tuple[ipaddress.IPv4Address, ipaddress.IPv4Address]]],
) -> dict[str, list[str]]:
    found: dict[str, list[str]] = {"undocumented": [], "different": [], "absent": []}
    present: set[tuple[str, str]] = set()
    for n in sorted(seen, key=lambda n: (n.segment, ipaddress.IPv4Address(n.ip))):
        present.add((n.segment, n.ip))
        rows = docs.get(n.segment, {})
        if n.ip in rows:
            if rows[n.ip] and n.oui not in rows[n.ip]:
                found["different"].append(
                    f"segment {n.segment}: {n.ip} answers with OUI {n.oui}, network.md says {'/'.join(sorted(rows[n.ip]))}"
                )
        elif not in_pool(n.ip, pool.get(n.segment, [])):
            found["undocumented"].append(
                f"segment {n.segment}: {n.ip} (OUI {n.oui}) is outside the DHCP pool and in no row of network.md"
            )
    for seg in sorted(docs, key=str):
        if seg not in {n.segment for n in seen}:
            continue  # a segment the firewall has no interface on, or none up
        for ip in sorted(docs[seg], key=ipaddress.IPv4Address):
            if (seg, ip) not in present and not ip.endswith(".1"):
                found["absent"].append(f"segment {seg}: {ip} is documented and has no neighbour entry")
    return found


def gate_refusal(verb: str, detail: list[str]) -> str:
    """What to say when the gate refuses VERB.

    The install hint is for arp-table only: config-xml is the older verb, so a
    gate that refuses it is not one that predates this checkout, and pointing
    at the installer there would send the reader after the wrong cause.
    """
    message = f"cannot ask the firewall's gate for {verb}: {detail[-1] if detail else 'ssh failed'}"
    if verb == "arp-table":
        message += (
            "\nA gate older than this checkout refuses arp-table: install it with"
            " scripts/install-firewall-gate.sh (ADR-0157)."
        )
    return message


def gate(verb: str) -> str:
    host = os.environ.get("FW_HOST", "10.0.99.1")
    user = os.environ.get("FW_USER", "root")
    result = subprocess.run(
        ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", f"{user}@{host}", verb],
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        check=False,
    )
    if result.returncode != 0:
        detail = (result.stderr or result.stdout).strip().splitlines()
        print(gate_refusal(verb, detail), file=sys.stderr)
        sys.exit(2)
    return result.stdout


def main() -> int:
    docs = documented(NETWORK_MD.read_text(encoding="utf-8"))
    config_xml = gate("config-xml")
    wan = wan_or_refuse(config_xml)
    if not wan:
        return 2
    seen = neighbours(gate("arp-table"), wan)
    pool = pools(config_xml)
    found = diff(docs, seen, pool)
    for kind in ("undocumented", "different", "absent"):
        for line in found[kind]:
            print(f"{kind}: {line}")
    counts = ", ".join(f"{len(found[k])} {k}" for k in ("undocumented", "different", "absent"))
    print(f"network inventory: {len(seen)} neighbours on {len({n.segment for n in seen})} segments; {counts}")
    return 1 if found["undocumented"] or found["different"] else 0


def self_test() -> int:
    md = """
## LAN

| Hostname | IP | MAC (OUI) | Device |
| --- | --- | --- | --- |
| morpheus | `10.7.7.1` | `02:26:26:xx:xx:xx` | Firewall |
| neo | `10.7.7.2` | `48:8f:5a:xx:xx:xx` | Switch |

## ImaginationLAN — VLAN 30 — Lab

| Hostname | IP | MAC (OUI) | Device |
| --- | --- | --- | --- |
| Saruman | `10.0.30.20` | `14:02:ec:xx:xx:xx` | Hypervisor |
| phone | pool | `ce:2a:e8:xx:xx:xx` | Phone |
| quiet | `10.0.30.90` | `bc:24:11:xx:xx:xx` | Sensor |
| speaker-01…03 | `10.0.30.21`–`.23` | `d4:90:9c:xx:xx:xx`, `94:ea:32:xx:xx:xx` | Speaker |
| assistant-01…02 | `.103`, `.107` | `74:d4:23:xx:xx:xx` | Echo |

| Notes | IP |
| --- | --- |
| a later table | `10.0.30.250` |

## Rack and hardware

| Hostname | IP |
| --- | --- |
| ignored | `10.9.9.9` |
"""
    arp = """? (10.7.7.1) at 02:26:26:00:00:01 on igc0 permanent [ethernet]
? (10.7.7.2) at 48:8f:5a:11:22:33 on igc0 expires in 1180 seconds [ethernet]
? (10.0.30.1) at 02:26:26:00:00:02 on igc0.30 permanent [vlan]
? (10.0.30.20) at 14:02:ec:aa:bb:cc on igc0.30 expires in 900 seconds [vlan]
? (10.0.30.120) at ce:2a:e8:01:02:03 on igc0.30 expires in 300 seconds [vlan]
? (10.0.30.33) at 3c:22:fb:01:02:03 on igc0.30 expires in 300 seconds [vlan]
? (10.0.30.44) at (incomplete) on igc0.30 expired [vlan]
? (203.0.113.1) at 00:11:22:33:44:55 on igc0.2 expires in 1000 seconds [vlan]
? (198.51.100.1) at 00:11:22:33:44:66 on em0 expires in 1000 seconds [ethernet]
"""
    arp_swapped = arp.replace("14:02:ec:aa:bb:cc", "00:50:56:aa:bb:cc")
    xml = """<?xml version="1.0"?>
<pfsense>
  <interfaces>
    <wan><if>igc0.2</if></wan>
    <lan><if>igc0</if></lan>
    <opt3><if>igc0.30</if></opt3>
    <opt4><if>igc0.50</if></opt4>
  </interfaces>
  <dhcpd>
    <lan><range><from>10.7.7.100</from><to>10.7.7.200</to></range></lan>
    <opt3><enable></enable><range><from>10.0.30.100</from><to>10.0.30.200</to></range></opt3>
    <opt4><range><from>10.0.50.100</from><to>10.0.50.200</to></range></opt4>
  </dhcpd>
</pfsense>"""
    docs = documented(md)
    wan = wan_interfaces(xml)
    seen = neighbours(arp, wan)
    pool = pools(xml)
    found = diff(docs, seen, pool)
    swapped = diff(docs, neighbours(arp_swapped, wan), pool)
    unknown_oui = diff({**docs, "30": {**docs["30"], "10.0.30.20": set()}}, neighbours(arp_swapped, wan), pool)
    cases = [
        ("network.md: LAN and VLAN tables, other headings ignored", sorted(docs), ["30", "lan"]),
        (
            "network.md: ranges and abbreviations expand, a pool row and a later table add nothing",
            sorted(docs["30"], key=ipaddress.IPv4Address),
            ["10.0.30.20", "10.0.30.21", "10.0.30.22", "10.0.30.23", "10.0.30.90", "10.0.30.103", "10.0.30.107"],
        ),
        ("network.md: a range's rows carry the row's OUIs", docs["30"]["10.0.30.22"], {"d4:90:9c", "94:ea:32"}),
        ("addresses: a list of last octets", addresses("`.103`, `.107`", "10.0.20"), ["10.0.20.103", "10.0.20.107"]),
        (
            "addresses: an en-dash range",
            addresses("`10.0.20.21`–`.23`", None),
            ["10.0.20.21", "10.0.20.22", "10.0.20.23"],
        ),
        ("addresses: a comma is not a range", addresses("`10.0.20.21`, `.23`", None), ["10.0.20.21", "10.0.20.23"]),
        ("addresses: an abbreviation with no prefix is skipped", addresses("`.5`", None), []),
        ("network.md: the OUI is read", docs["30"]["10.0.30.20"], {"14:02:ec"}),
        (
            "arp: own, incomplete and WAN entries are dropped",
            sorted((n.segment, n.ip) for n in seen),
            [("30", "10.0.30.120"), ("30", "10.0.30.20"), ("30", "10.0.30.33"), ("lan", "10.7.7.2")],
        ),
        ("config.xml: the WAN interface is read", wan, {"igc0.2"}),
        (
            "config.xml with no WAN is refused, not guessed",
            wan_or_refuse(xml.replace("<wan><if>igc0.2</if></wan>", "")),
            set(),
        ),
        (
            "arp: a WAN that is a VLAN of the trunk is not segment 2",
            any(n.segment == "2" for n in seen),
            False,
        ),
        ("the ISP side is never printed", any("203.0.113" in line for v in found.values() for line in v), False),
        ("arp: only the OUI is kept", {n.oui for n in seen if n.ip == "10.0.30.20"}, {"14:02:ec"}),
        ("config.xml: only enabled pools", sorted(pool), ["30"]),
        (
            "an address outside the pool and the document is undocumented",
            found["undocumented"],
            ["segment 30: 10.0.30.33 (OUI 3c:22:fb) is outside the DHCP pool and in no row of network.md"],
        ),
        ("a pool lease is not undocumented", any("10.0.30.120" in f for f in found["undocumented"]), False),
        ("matching hardware is not different", found["different"], []),
        (
            "a documented host with no entry is absent",
            [f for f in found["absent"] if "10.0.30.90" in f],
            ["segment 30: 10.0.30.90 is documented and has no neighbour entry"],
        ),
        ("a disabled pool does not excuse the LAN", any("lan" in f for f in found["undocumented"]), False),
        ("different hardware at a documented address is different", len(swapped["different"]), 1),
        (
            "the different line names both OUIs",
            "00:50:56" in swapped["different"][0] and "14:02:ec" in swapped["different"][0],
            True,
        ),
        ("a row with no OUI matches any hardware", unknown_oui["different"], []),
        ("no full MAC is ever printed", any(":aa:bb:cc" in line for v in swapped.values() for line in v), False),
        ("findings fail; absence alone does not", bool(found["undocumented"] or found["different"]), True),
        ("a clean network passes", diff(docs, [n for n in seen if n.ip != "10.0.30.33"], pool)["undocumented"], []),
        (
            "a refused arp-table names the gate installer",
            "install-firewall-gate.sh" in gate_refusal("arp-table", []),
            True,
        ),
        (
            "a refused config-xml does not blame arp-table",
            gate_refusal("config-xml", ["Permission denied"]),
            "cannot ask the firewall's gate for config-xml: Permission denied",
        ),
    ]
    failed = 0
    for name, got, want in cases:
        if got == want:
            print(f"  PASS {name}")
        else:
            failed += 1
            print(f"  FAIL {name} (got {got!r}, want {want!r})")
    return 1 if failed else 0


if __name__ == "__main__":
    if "--self-test" in sys.argv[1:]:
        sys.exit(self_test())
    sys.exit(main())
