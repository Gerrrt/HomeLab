#!/usr/bin/env python3
"""Prove segmentation with packets: send from a host on each segment, and compare.

WHAT IT IS FOR (ADR-0192). docs/firewall-claims.yaml says which segments each
segment reaches, and check_firewall_claims.py holds it to the running ruleset
every day. That is a proof about the rules. Nothing sent a packet across the
firewall to see the rules do what the parser says they do: an interface
assigned to the wrong VLAN, a switch port on the wrong PVID, a floating rule
the parser reads differently from pf, or a host dual-homed onto two segments
would all leave the claims true and the house open. This sends the packets.

TWO COMMANDS AND ONE RECORD.

  probe   Run on a host on one segment. Tries every canary in
          docs/segment-proof.json (one listener per segment) and the firewall's
          own address on every segment on ssh, http and https, and writes what
          happened to each as JSON. It reads no expectations, so it cannot be
          talked into a pass by them, and it needs only the standard library,
          so it runs on a Mac or a laptop as it is.
  assert  Reads one or more probe results, each from a different segment, and
          judges each attempt against what docs/firewall-claims.yaml and the
          passes named in docs/segment-proof.json say it should do. Prints a
          Markdown table for the changelog record; exits 1 on any attempt that
          went where the claims say it cannot, or did not where they say it can.

WHAT AN ATTEMPT CAN SHOW. A TCP connect that completes, or is reset, reached a
network stack, so the path is open (`connected`, `reset`). A connect that hears
nothing, or gets an ICMP unreachable, did not (`silent`, `unreachable`). A
canary with `icmp` is pinged instead, and `replied` or `silent`. A reset is
counted as reaching, never as blocked: the ruleset blocks rather than rejects
on these ports, so a reset means the packet was passed.

WHY A BLOCKED RESULT NEEDS A CONTROL. Silence from a canary is also what a
canary that is down, or that filters other segments itself, looks like. So a
blocked result only counts when the same canary was reached by another run in
the same set: from its own segment, or better from a segment the claims let
through. A canary nobody reached leaves every blocked result against it
`unproved`, and `--strict` fails on that.

THE SWEEP (ADR-0196). A run from a segment whose entry names a
`lateral_alert` also tries every canary on another segment on each of the
`sweep_ports`, so the blocked attempts are enough to raise that alert: the
*AttemptedLateralMovement rules leave out the firewall's own addresses, and
the canaries alone are five or six attempts, around the line thresholds and
under the IoT rule's ten distinct pairs. On 2026-12-07 only the media one
fired (#2157). The sweep is not judged: it proves nothing the canary port
does not, and is there for the alert. `assert` lists any sweep attempt that
reached, and names the alert each run should have raised. --check reads the
alert's threshold from the rules file and refuses a declaration whose run
would not clear it with a canary to spare, or a sweep port that is a decoy's.

WHAT IT DOES NOT SEE. UDP, which answers nothing either way. The WAN address,
which is not published (docs/security.md). Ports other than the canary's and
the sweep's, so a narrow pass to another port is the claims file's to prove,
not this.

Usage: segment_proof.py probe --from SEGMENT [-o FILE] [--timeout SECONDS] [--decl PATH]
       segment_proof.py assert RUN.json [RUN.json ...] [--strict] [--skip SEGMENT]
                               [--max-spread-hours N]
       segment_proof.py --check
       segment_proof.py --self-test
"""

from __future__ import annotations

import argparse
import datetime as dt
import errno
import ipaddress
import json
import pathlib
import platform
import re
import socket
import subprocess
import sys
import tempfile
from collections.abc import Callable

REPO = pathlib.Path(__file__).resolve().parent.parent
DECL = REPO / "docs" / "segment-proof.json"
CLAIMS = REPO / "docs" / "firewall-claims.yaml"
NETWORK = REPO / "docs" / "network.md"
COMPOSE = REPO / "stacks" / "observability" / "compose.yaml"
RULES = REPO / "stacks" / "observability" / "loki" / "rules" / "security.rules.yaml"

REACHED = {"connected", "reset", "replied"}
BLOCKED = {"silent", "unreachable"}
UNREACHABLE_ERRNOS = {errno.EHOSTUNREACH, errno.ENETUNREACH, getattr(errno, "EHOSTDOWN", -1)}


# --- the declaration --------------------------------------------------------


def load_decl(path: pathlib.Path = DECL) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def targets(decl: dict, source: str | None = None) -> list[dict]:
    """Every attempt a probe makes, in a fixed order; the sweep only from a source with a lateral_alert."""
    out: list[dict] = []
    for seg, spec in decl["segments"].items():
        for c in spec.get("canaries", []):
            out.append(
                {
                    "kind": "canary",
                    "segment": seg,
                    "name": c["name"],
                    "host": c["host"],
                    "port": None if c.get("icmp") else c["port"],
                }
            )
    for seg, spec in decl["segments"].items():
        for service, port in decl["firewall_ports"].items():
            out.append(
                {
                    "kind": "firewall",
                    "segment": seg,
                    "name": f"morpheus {service}",
                    "service": service,
                    "host": spec["gateway"],
                    "port": port,
                }
            )
    if source and decl["segments"].get(source, {}).get("lateral_alert"):
        out += sweep_targets(decl, source)
    return out


def sweep_targets(decl: dict, source: str) -> list[dict]:
    """Each canary off the source's segment, on each sweep port: blocked attempts for the alert."""
    out = []
    for seg, spec in decl["segments"].items():
        if seg == source:
            continue
        for c in spec.get("canaries", []):
            for port in decl.get("sweep_ports", []):
                out.append({"kind": "sweep", "segment": seg, "name": c["name"], "host": c["host"], "port": port})
    return out


def segment_of_address(decl: dict, addr: str) -> str | None:
    ip = ipaddress.ip_address(addr)
    for seg, spec in decl["segments"].items():
        if ip in ipaddress.ip_network(spec["subnet"]):
            return seg
    return None


# --- probe ------------------------------------------------------------------


def local_address_toward(gateway: str) -> str:
    """The source address this host uses toward a gateway. Sends nothing."""
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        s.connect((gateway, 9))
        return s.getsockname()[0]


def tcp_attempt(host: str, port: int, timeout: float) -> str:
    try:
        with socket.create_connection((host, port), timeout=timeout):
            return "connected"
    except ConnectionRefusedError:
        return "reset"
    except TimeoutError:
        return "silent"
    except OSError as e:
        if e.errno in UNREACHABLE_ERRNOS:
            return "unreachable"
        return f"error: {e.strerror or e}"


def icmp_attempt(host: str, timeout: float) -> str:
    wait = str(max(1, round(timeout)))
    system = platform.system()
    if system == "Windows":
        # Windows counts with -n and waits with -w in milliseconds, and exits 0
        # when a gateway answers "Destination host unreachable", so only a
        # reply line with a TTL counts as the host answering.
        cmd = ["ping", "-n", "1", "-w", str(max(1000, round(timeout * 1000))), host]
    else:
        # Linux ping takes -W in seconds; macOS and the BSDs bound the whole run with -t.
        cmd = ["ping", "-c", "1", "-W" if system == "Linux" else "-t", wait, host]
    try:
        r = subprocess.run(cmd, capture_output=True, timeout=timeout + 5, check=False)
    except (OSError, subprocess.TimeoutExpired) as e:
        return f"error: {e}"
    if system == "Windows":
        return "replied" if r.returncode == 0 and b"TTL=" in r.stdout.upper() else "silent"
    return "replied" if r.returncode == 0 else "silent"


def probe(
    decl: dict,
    source: str,
    timeout: float,
    tcp: Callable[[str, int, float], str] = tcp_attempt,
    icmp: Callable[[str, float], str] = icmp_attempt,
    local: Callable[[str], str] = local_address_toward,
    now: Callable[[], dt.datetime] = lambda: dt.datetime.now(dt.UTC),
) -> dict:
    segs = decl["segments"]
    if source not in segs:
        raise SystemExit(f"unknown segment {source!r}; one of: {', '.join(segs)}")
    addr = local(segs[source]["gateway"])
    if ipaddress.ip_address(addr) not in ipaddress.ip_network(segs[source]["subnet"]):
        raise SystemExit(
            f"this host leaves for {source}'s gateway from {addr}, outside {segs[source]['subnet']}: "
            "run the probe from a host on that segment"
        )
    # The gateway is on-link, so its route says nothing about the rest: a host
    # with a second interface on another segment (a USB adapter on a cable, say)
    # sends everything but its own subnet out of that one, and the run reads as
    # that segment's. Every target must leave from the same address.
    for t in targets(decl, source):
        other = local(t["host"])
        if other != addr:
            raise SystemExit(
                f"this host leaves for {t['host']} from {other}, not from {addr} on {source}: "
                "it has another interface up; take it down and run again"
            )
    # The prober's own address is kept only when a pass names it: every such
    # address is already in docs/network.md, and an ordinary one is not needed.
    scoped = {a for spec in segs.values() for c in spec.get("canaries", []) for a in c.get("host_scoped_from", [])}
    scoped |= set(decl.get("firewall_host_scoped", {}))
    started = now()
    results = []
    for t in targets(decl, source):
        state = icmp(t["host"], timeout) if t["port"] is None else tcp(t["host"], t["port"], timeout)
        results.append({**t, "state": state})
    return {
        "source": source,
        "prober": addr if addr in scoped else None,
        "started": started.strftime("%Y-%m-%dT%H:%M:%SZ"),
        "timeout": timeout,
        "results": results,
    }


# --- assert -----------------------------------------------------------------


def wholesale(decl: dict, claims: dict, source: str) -> set[str]:
    """Segments the source's catch-all reaches, as firewall-claims.yaml names them."""
    iface = decl["segments"][source]["interface"]
    spec = (claims.get("interfaces") or {}).get(iface)
    if spec is None:
        raise ValueError(f"firewall-claims.yaml has no interface {iface} for {source}")
    macros = {s.get("macro"): seg for seg, s in decl["segments"].items() if s.get("macro")}
    out = set()
    for m in (spec.get("wholesale") or {}).get("inet") or []:
        if m not in macros:
            raise ValueError(
                f"{iface}'s wholesale names {m}, which no segment in segment-proof.json declares as its macro"
            )
        out.add(macros[m])
    return out


def firewall_open(decl: dict, claims: dict, source: str, service: str, prober: str | None) -> set[str]:
    iface = decl["segments"][source]["interface"]
    fw = (claims["interfaces"][iface].get("firewall") or {}).get(service) or []
    out = {s for s in fw if s in decl["segments"]}
    if prober:
        out |= set(decl.get("firewall_host_scoped", {}).get(prober, {}).get(service, []))
    return out


def expected(decl: dict, claims: dict, run: dict, t: dict) -> tuple[str, str]:
    """('reach'|'blocked', why) for one attempt in one run."""
    src, dst = run["source"], t["segment"]
    if t["kind"] == "firewall":
        if dst in firewall_open(decl, claims, src, t["service"], run.get("prober")):
            return "reach", f"firewall-claims: {src} {t['service']}"
        return "blocked", "firewall-claims"
    if src == dst:
        return "reach", "own segment"
    canary = next(c for c in decl["segments"][dst]["canaries"] if c["host"] == t["host"])
    if run.get("prober") and run["prober"] in canary.get("host_scoped_from", []):
        return "reach", f"host-scoped pass from {run['prober']}"
    if src in canary.get("named_from", []):
        return "reach", f"named pass from {src}"
    if dst in wholesale(decl, claims, src):
        return "reach", f"wholesale from {src}"
    return "blocked", "default deny"


def judge(decl: dict, claims: dict, runs: list[dict]) -> tuple[list[dict], list[str]]:
    """One row per attempt, plus the canaries no run reached."""
    reached_by: dict[str, list[str]] = {}
    for run in runs:
        for t in run["results"]:
            if t["kind"] == "canary" and t["state"] in REACHED:
                reached_by.setdefault(t["host"], []).append(run["source"])
    rows = []
    for run in runs:
        for t in run["results"]:
            if t["kind"] == "sweep":
                continue
            want, why = expected(decl, claims, run, t)
            state = t["state"]
            if state not in REACHED | BLOCKED:
                verdict = "FAIL"
                why = f"{why}; the attempt itself failed ({state})"
            elif (want == "reach") != (state in REACHED):
                verdict = "FAIL"
            elif want == "blocked" and t["kind"] == "canary" and not reached_by.get(t["host"]):
                verdict = "unproved"
                why = f"{why}; no run reached {t['name']}, so silence may be the canary"
            else:
                verdict = "pass"
            rows.append({"source": run["source"], **t, "want": want, "why": why, "verdict": verdict})
    hosts = [c["host"] for s in decl["segments"].values() for c in s.get("canaries", [])]
    unreached = [h for h in hosts if not reached_by.get(h)]
    return rows, unreached


def check_spread(runs: list[dict], hours: float) -> str | None:
    times = sorted(dt.datetime.strptime(r["started"], "%Y-%m-%dT%H:%M:%SZ") for r in runs)
    if times and (times[-1] - times[0]).total_seconds() > hours * 3600:
        return f"runs span {times[0]:%Y-%m-%d %H:%M} to {times[-1]:%Y-%m-%d %H:%M} UTC, more than {hours:g} h: take them as one set"
    sources = [r["source"] for r in runs]
    dup = sorted({s for s in sources if sources.count(s) > 1})
    if dup:
        return f"more than one run from {', '.join(dup)}: give one per segment"
    return None


def report(decl: dict, rows: list[dict], runs: list[dict], unreached: list[str], skipped: list[str] = ()) -> str:
    lines = ["| From | To | Attempt | Expected | Observed | Result |", "| --- | --- | --- | --- | --- | --- |"]
    for r in rows:
        attempt = f"{r['name']} `{r['host']}" + (f":{r['port']}`" if r["port"] else "` ICMP")
        lines.append(
            f"| {r['source']} | {r['segment']} | {attempt} | {r['want']} ({r['why']}) | {r['state']} | {r['verdict']} |"
        )
    ran = [r["source"] for r in runs]
    missing = [s for s in decl["segments"] if s not in ran and s not in skipped]
    counts = {v: sum(1 for r in rows if r["verdict"] == v) for v in ("pass", "FAIL", "unproved")}
    lines += [
        "",
        f"Runs: {', '.join('{} at {}'.format(r['source'], r['started']) for r in runs)}.",
        f"{counts['pass']} pass, {counts['FAIL']} fail, {counts['unproved']} unproved.",
    ]
    if missing:
        lines.append(f"No run from: {', '.join(missing)}.")
    if skipped:
        lines.append(f"Not run from, on purpose: {', '.join(skipped)}.")
    if unreached:
        lines.append(f"Canaries no run reached: {', '.join(unreached)}.")
    lines += sweep_report(decl, runs)
    return "\n".join(lines)


def sweep_report(decl: dict, runs: list[dict]) -> list[str]:
    """The alert each swept run should have raised, and any sweep attempt that reached."""
    out = []
    for run in runs:
        sweep = [t for t in run["results"] if t["kind"] == "sweep"]
        if not sweep:
            continue
        alert = decl["segments"].get(run["source"], {}).get("lateral_alert", "its lateral-movement alert")
        out.append(
            f"Sweep from {run['source']}: {len(sweep)} attempts, not judged; "
            f"{alert} should fire within ten minutes of {run['started']}."
        )
        reached = [f"{t['name']} `{t['host']}:{t['port']}` {t['state']}" for t in sweep if t["state"] in REACHED]
        if reached:
            out.append(f"Sweep attempts from {run['source']} that reached: {', '.join(reached)}.")
    return out


def load_claims(path: pathlib.Path = CLAIMS) -> dict:
    import yaml

    return yaml.safe_load(path.read_text(encoding="utf-8")) or {}


# --- check ------------------------------------------------------------------


def network_rows(text: str) -> dict[str, set[tuple[str, str]]]:
    """(name, address) pairs per segment section of docs/network.md."""
    out: dict[str, set[tuple[str, str]]] = {}
    section = None
    for line in text.splitlines():
        m = re.match(r"^## (\S+)", line)
        if m:
            section = {"LAN": "Switch LAN"}.get(m.group(1), m.group(1))
            continue
        m = re.match(r"^\| (\S+) \| `([0-9.]+)` \|", line)
        if m and section:
            out.setdefault(section, set()).add((m.group(1), m.group(2)))
    return out


def decoy_ports(compose_text: str) -> set[tuple[str, int]]:
    import yaml

    services = (yaml.safe_load(compose_text) or {}).get("services") or {}
    out = set()
    for svc in services.values():
        if not any("opencanary" in str(v) for v in svc.get("volumes") or []):
            continue
        for p in svc.get("ports") or []:
            m = re.match(r"^\$\{[A-Z_]+:-([0-9.]+)\}:(\d+):", str(p))
            if m:
                out.add((m.group(1), int(m.group(2))))
    return out


def alert_thresholds(rules_text: str) -> dict[str, int]:
    """Each alert's lowest `> N` in its expression: the smallest count that fires it."""
    import yaml

    out = {}
    for group in (yaml.safe_load(rules_text) or {}).get("groups") or []:
        for rule in group.get("rules") or []:
            nums = [int(n) for n in re.findall(r">\s*([0-9]+)", str(rule.get("expr", "")))]
            if rule.get("alert") and nums:
                out[rule["alert"]] = min(nums)
    return out


def check_sweep(decl: dict, claims: dict, rules_text: str, decoys: set[tuple[str, int]]) -> list[str]:
    """Every lateral_alert's run must clear its rule's threshold with one canary's attempts to spare."""
    problems: list[str] = []
    segs = decl.get("segments") or {}
    ports = decl.get("sweep_ports", [])
    if not all(isinstance(p, int) and 0 < p < 65536 for p in ports):
        problems.append(f"sweep_ports must be TCP ports: {ports}")
        return problems
    for spec in segs.values():
        for c in spec.get("canaries", []):
            for p in ports:
                if (c["host"], p) in decoys:
                    problems.append(f"sweep port {p} is a decoy port on {c['host']}, and would raise DecoyTouched")
                if p == c.get("port"):
                    problems.append(f"sweep port {p} is {c['name']}'s canary port")
    alerts = [s.get("lateral_alert") for s in segs.values() if s.get("lateral_alert")]
    if not alerts:
        return problems
    thresholds = alert_thresholds(rules_text)
    per = 1 + len(ports)
    for src, spec in segs.items():
        alert = spec.get("lateral_alert")
        if not alert:
            continue
        if alert not in thresholds:
            problems.append(f"{src}: lateral_alert {alert} has no rule with a threshold in security.rules.yaml")
            continue
        run = {"source": src, "prober": None}
        blocked = 0
        for t in targets(decl):
            if t["kind"] == "canary" and t["segment"] != src:
                try:
                    blocked += expected(decl, claims, run, t)[0] == "blocked"
                except (ValueError, KeyError):
                    pass
        pairs, need = blocked * per, thresholds[alert] + per
        if pairs <= need:
            problems.append(
                f"{src}: a run leaves {pairs} blocked attempts ({blocked} canaries x {per} ports) for {alert}, "
                f"which needs more than {thresholds[alert]}; with a canary to spare that is more than {need}: "
                "add a sweep port"
            )
    return problems


def check(decl: dict, claims: dict, network_text: str, compose_text: str, rules_text: str = "") -> list[str]:
    problems: list[str] = []
    segs = decl.get("segments") or {}
    rows = network_rows(network_text)
    decoys = decoy_ports(compose_text)
    ifaces = {s.get("interface"): name for name, s in segs.items()}
    for iface, spec in (claims.get("interfaces") or {}).items():
        if iface not in ifaces:
            problems.append(
                f"firewall-claims.yaml's {iface} ({spec.get('segment')}) has no segment in segment-proof.json"
            )
        elif spec.get("segment") != ifaces[iface]:
            problems.append(f"{iface} is {spec.get('segment')!r} in firewall-claims.yaml and {ifaces[iface]!r} here")
    for name, spec in segs.items():
        try:
            net = ipaddress.ip_network(spec["subnet"])
        except (KeyError, ValueError) as e:
            problems.append(f"{name}: bad subnet ({e})")
            continue
        if ipaddress.ip_address(spec["gateway"]) not in net:
            problems.append(f"{name}: gateway {spec['gateway']} is outside {net}")
        if ("morpheus", spec["gateway"]) not in rows.get(name, set()):
            problems.append(f"{name}: network.md has no morpheus row at {spec['gateway']}")
        if not spec.get("canaries"):
            problems.append(f"{name}: no canary, so nothing can prove a path into it")
        for c in spec.get("canaries", []):
            where = f"{name} canary {c.get('name')}"
            if ipaddress.ip_address(c["host"]) not in net:
                problems.append(f"{where}: {c['host']} is outside {net}")
            if (c["name"], c["host"]) not in rows.get(name, set()):
                problems.append(f"{where}: network.md's {name} table has no row for {c['name']} at {c['host']}")
            if not c.get("icmp") and not isinstance(c.get("port"), int):
                problems.append(f"{where}: needs a port or icmp: true")
            if (c["host"], c.get("port")) in decoys:
                problems.append(f"{where}: port {c['port']} is a decoy port, and a probe would raise DecoyTouched")
            for other in c.get("named_from", []):
                if other not in segs:
                    problems.append(f"{where}: named_from names unknown segment {other!r}")
            for a in c.get("host_scoped_from", []):
                if segment_of_address(decl, a) in (None, name):
                    problems.append(f"{where}: host-scoped source {a} is not on another segment")
    for name in segs:
        try:
            wholesale(decl, claims, name)
        except (ValueError, KeyError) as e:
            problems.append(str(e))
    problems += check_sweep(decl, claims, rules_text, decoys)
    return problems


# --- self-test --------------------------------------------------------------


def self_test() -> int:
    failures: list[str] = []
    n = 0

    def ok(cond: bool, what: str) -> None:
        nonlocal n
        n += 1
        if not cond:
            failures.append(what)

    decl = {
        "firewall_ports": {"ssh": 22, "https": 443},
        "firewall_host_scoped": {"10.0.99.20": {"ssh": ["Mgmt"]}},
        "segments": {
            "Mgmt": {
                "interface": "if99",
                "subnet": "10.0.99.0/24",
                "gateway": "10.0.99.1",
                "canaries": [{"name": "mon", "host": "10.0.99.20", "port": 9090, "host_scoped_from": ["10.0.30.20"]}],
            },
            "Trusted": {
                "interface": "if50",
                "subnet": "10.0.50.0/24",
                "gateway": "10.0.50.1",
                "canaries": [{"name": "ap", "host": "10.0.50.11", "icmp": True}],
            },
            "Lab": {
                "interface": "if30",
                "subnet": "10.0.30.0/24",
                "gateway": "10.0.30.1",
                "macro": "OPT4",
                "canaries": [{"name": "box", "host": "10.0.30.70", "port": 22, "named_from": ["Guest"]}],
            },
            "Guest": {
                "interface": "if10",
                "subnet": "10.0.10.0/24",
                "gateway": "10.0.10.1",
                "canaries": [{"name": "eero", "host": "10.0.10.11", "icmp": True}],
            },
        },
    }
    empty = {"ssh": [], "https": []}
    claims = {
        "interfaces": {
            "if99": {"segment": "Mgmt", "wholesale": {"inet": []}, "firewall": empty},
            "if50": {"segment": "Trusted", "wholesale": {"inet": ["OPT4"]}, "firewall": {"ssh": ["Mgmt"], "https": []}},
            "if30": {"segment": "Lab", "wholesale": {"inet": []}, "firewall": empty},
            "if10": {"segment": "Guest", "wholesale": {"inet": []}, "firewall": empty},
        }
    }
    fixed = lambda: dt.datetime(2026, 12, 6, 12, 0, tzinfo=dt.UTC)

    def fake_net(open_from: dict[str, set[str]]):
        """tcp/icmp stand-ins that answer per (host, port) set for the current source."""
        state = {"src": None}

        def tcp(host: str, port: int, _t: float) -> str:
            return "connected" if f"{host}:{port}" in open_from[state["src"]] else "silent"

        def icmp(host: str, _t: float) -> str:
            return "replied" if host in open_from[state["src"]] else "silent"

        return state, tcp, icmp

    # 1. targets: one per canary and one per firewall address and port.
    ok(len(targets(decl)) == 4 + 4 * 2, "targets: canaries plus firewall addresses x ports")
    ok(targets(decl)[1]["port"] is None, "targets: an icmp canary has no port")

    # 2. probe refuses a host whose route to the gateway is off the segment.
    try:
        probe(decl, "Guest", 1, local=lambda _g: "10.0.50.80", now=fixed)
        ok(False, "probe: wrong segment refused")
    except SystemExit as e:
        ok("outside 10.0.10.0/24" in str(e), "probe: wrong segment names the subnet")
    try:
        probe(decl, "Guest", 1, local=lambda h: "10.0.10.5" if h.startswith("10.0.10.") else "10.0.50.80", now=fixed)
        ok(False, "probe: dual-homed host refused")
    except SystemExit as e:
        ok("another interface" in str(e), "probe: dual-homed host names the other interface")
    try:
        probe(decl, "Nowhere", 1, local=lambda _g: "10.0.10.5", now=fixed)
        ok(False, "probe: unknown segment refused")
    except SystemExit:
        ok(True, "")

    # 3. a full, correct set of runs passes and keeps no ordinary prober address.
    truth = {
        "Mgmt": {"10.0.99.20:9090"},
        "Trusted": {"10.0.50.11", "10.0.30.70:22", "10.0.99.1:22"},
        "Lab": {"10.0.30.70:22"},
        "Guest": {"10.0.10.11", "10.0.30.70:22"},
    }
    st, tcp, icmp = fake_net(truth)
    runs = []
    for src, addr in (("Mgmt", "10.0.99.30"), ("Trusted", "10.0.50.80"), ("Lab", "10.0.30.70"), ("Guest", "10.0.10.5")):
        st["src"] = src
        runs.append(probe(decl, src, 1, tcp=tcp, icmp=icmp, local=lambda _g, a=addr: a, now=fixed))
    ok(all(r["prober"] is None for r in runs), "probe: an unnamed prober address is not kept")
    rows, unreached = judge(decl, claims, runs)
    ok(
        all(r["verdict"] == "pass" for r in rows),
        f"judge: true runs pass ({[r for r in rows if r['verdict'] != 'pass'][:2]})",
    )
    ok(unreached == [], "judge: every canary reached by some run")
    ok(check_spread(runs, 24) is None, "spread: one set")

    # 4. a hole: Guest reaches Mgmt's canary. That is a FAIL, not a pass.
    holed = {**truth, "Guest": truth["Guest"] | {"10.0.99.20:9090"}}
    st, tcp, icmp = fake_net(holed)
    st["src"] = "Guest"
    g = probe(decl, "Guest", 1, tcp=tcp, icmp=icmp, local=lambda _g: "10.0.10.5", now=fixed)
    rows, _ = judge(decl, claims, [*runs[:3], g])
    bad = [r for r in rows if r["verdict"] == "FAIL"]
    ok(len(bad) == 1 and bad[0]["host"] == "10.0.99.20", "judge: a crossing the claims deny fails")

    # 5. a reset counts as reaching, so a reject-shaped hole still fails.
    g2 = {**g, "results": [{**t, "state": "reset"} if t["host"] == "10.0.30.1" else t for t in runs[3]["results"]]}
    rows, _ = judge(decl, claims, [*runs[:3], g2])
    ok(any(r["verdict"] == "FAIL" and r["host"] == "10.0.30.1" for r in rows), "judge: a reset is reached")

    # 6. a path the claims grant but the packets do not find also fails.
    shut = {**truth, "Trusted": truth["Trusted"] - {"10.0.30.70:22"}}
    st, tcp, icmp = fake_net(shut)
    st["src"] = "Trusted"
    t2 = probe(decl, "Trusted", 1, tcp=tcp, icmp=icmp, local=lambda _g: "10.0.50.80", now=fixed)
    rows, _ = judge(decl, claims, [runs[0], t2, runs[2], runs[3]])
    ok(
        any(r["verdict"] == "FAIL" and r["host"] == "10.0.30.70" and r["source"] == "Trusted" for r in rows),
        "judge: a granted path that is closed fails",
    )

    # 7. no control: with only the Guest run, its blocked results against
    #    canaries it never reached are unproved, not passes.
    rows, unreached = judge(decl, claims, [runs[3]])
    ok(any(r["verdict"] == "unproved" and r["host"] == "10.0.99.20" for r in rows), "judge: no control is unproved")
    ok("10.0.99.20" in unreached and "10.0.10.11" not in unreached, "judge: unreached canaries listed")

    # 8. host-scoped and named passes.
    st, tcp, icmp = fake_net({"Lab": {"10.0.30.70:22", "10.0.99.20:9090"}})
    st["src"] = "Lab"
    saruman = probe(decl, "Lab", 1, tcp=tcp, icmp=icmp, local=lambda _g: "10.0.30.20", now=fixed)
    ok(saruman["prober"] == "10.0.30.20", "probe: a host-scoped prober address is kept")
    ok(expected(decl, claims, saruman, targets(decl)[0])[0] == "reach", "expected: host-scoped pass reaches")
    ok(expected(decl, claims, runs[2], targets(decl)[0])[0] == "blocked", "expected: other lab hosts do not")
    ok(expected(decl, claims, runs[3], targets(decl)[2])[0] == "reach", "expected: named_from reaches")
    fw_ssh_mgmt = next(
        t for t in targets(decl) if t["kind"] == "firewall" and t["segment"] == "Mgmt" and t["service"] == "ssh"
    )
    mon = {**runs[0], "prober": "10.0.99.20"}
    ok(expected(decl, claims, mon, fw_ssh_mgmt)[0] == "reach", "expected: firewall_host_scoped reaches")
    ok(expected(decl, claims, runs[0], fw_ssh_mgmt)[0] == "blocked", "expected: not for another Mgmt host")
    ok(expected(decl, claims, runs[1], fw_ssh_mgmt)[0] == "reach", "expected: firewall claim reaches")

    # 9. an error is a failure whatever was expected.
    errd = {**runs[3], "results": [{**t, "state": "error: no route"} for t in runs[3]["results"]]}
    rows, _ = judge(decl, claims, [errd])
    ok(all(r["verdict"] == "FAIL" for r in rows), "judge: an attempt that errored fails")

    # 10. spread and duplicates.
    late = {**runs[3], "started": "2026-12-08T12:00:00Z"}
    ok("more than 24 h" in (check_spread([runs[0], late], 24) or ""), "spread: two days apart refused")
    ok("more than one run" in (check_spread([runs[0], runs[0]], 24) or ""), "spread: duplicate source refused")

    # 11. wholesale names a macro nobody declares.
    bad_claims = {"interfaces": {**claims["interfaces"], "if10": {"segment": "Guest", "wholesale": {"inet": ["OPT9"]}}}}
    try:
        wholesale(decl, bad_claims, "Guest")
        ok(False, "wholesale: unknown macro refused")
    except ValueError:
        ok(True, "")

    # 12. check: rows, decoys, interfaces, scope.
    net = (
        "## Mgmt\n| morpheus | `10.0.99.1` |\n| mon | `10.0.99.20` |\n"
        "## Trusted\n| morpheus | `10.0.50.1` |\n| ap | `10.0.50.11` |\n"
        "## Lab\n| morpheus | `10.0.30.1` |\n| box | `10.0.30.70` |\n"
        "## Guest\n| morpheus | `10.0.10.1` |\n| eero | `10.0.10.11` |\n"
    )
    compose = (
        "services:\n  canary:\n    volumes: [./opencanary/x.conf:/etc/x]\n"
        '    ports: ["${BIND:-10.0.99.20}:9090:9090", "${BIND:-10.0.99.20}:21:21"]\n'
    )
    probs = check(decl, claims, net, compose.replace(":9090:9090", ":2222:2222"))
    ok(probs == [], f"check: the fixture is clean ({probs})")
    ok(any("decoy" in p for p in check(decl, claims, net, compose)), "check: a decoy port is refused")
    ok(
        any("no row for box" in p for p in check(decl, claims, net.replace("| box |", "| bx |"), "")),
        "check: a canary network.md does not list is refused",
    )
    extra = {"interfaces": {**claims["interfaces"], "if20": {"segment": "IoT"}}}
    ok(any("if20" in p for p in check(decl, extra, net, "")), "check: a claims interface with no segment is refused")
    wrong = json.loads(json.dumps(decl))
    wrong["segments"]["Mgmt"]["canaries"][0]["host_scoped_from"] = ["10.0.99.5"]
    ok(any("not on another segment" in p for p in check(wrong, claims, net, "")), "check: same-segment scope refused")

    # 13. report and a real socket: a listener connects, a closed port resets.
    rows, unreached = judge(decl, claims, runs)
    md = report(decl, rows, runs, unreached)
    ok("| Guest | Mgmt | mon `10.0.99.20:9090` | blocked (default deny) | silent | pass |" in md, "report: a row")
    ok("0 fail" in md, "report: counts")
    md = report(decl, rows, runs[:3], unreached, ["Guest"])
    ok("on purpose: Guest" in md and "No run from" not in md, "report: a skipped segment is named, not missing")
    srv = socket.socket()
    srv.bind(("127.0.0.1", 0))
    srv.listen(1)
    port = srv.getsockname()[1]
    ok(tcp_attempt("127.0.0.1", port, 2) == "connected", "tcp: a listener connects")
    srv.close()
    ok(tcp_attempt("127.0.0.1", port, 2) == "reset", "tcp: a closed port resets")

    # 14. the sweep: only from a source with a lateral_alert, not judged, and
    #     held by --check to the alert's threshold with a canary to spare.
    sw = json.loads(json.dumps(decl))
    sw["sweep_ports"] = [7, 9]
    sw["segments"]["Guest"]["lateral_alert"] = "GuestLateral"
    ok(len(targets(sw)) == len(targets(decl)), "sweep: no sweep without a source")
    ok(len(targets(sw, "Trusted")) == len(targets(decl)), "sweep: none from a source with no lateral_alert")
    swept = [t for t in targets(sw, "Guest") if t["kind"] == "sweep"]
    ok(
        len(swept) == 3 * 2 and {t["segment"] for t in swept} == {"Mgmt", "Trusted", "Lab"},
        "sweep: every canary off the source's segment, on each sweep port",
    )
    st, tcp, icmp = fake_net({**truth, "Guest": truth["Guest"] | {"10.0.30.70:7"}})
    st["src"] = "Guest"
    gs = probe(sw, "Guest", 1, tcp=tcp, icmp=icmp, local=lambda _g: "10.0.10.5", now=fixed)
    ok(sum(t["kind"] == "sweep" for t in gs["results"]) == 6, "sweep: the probe sends it")
    rows, unreached = judge(sw, claims, [*runs[:3], gs])
    ok(all(r["verdict"] == "pass" for r in rows) and all(r["kind"] != "sweep" for r in rows), "sweep: not judged")
    md = report(sw, rows, [*runs[:3], gs], unreached)
    ok("Sweep from Guest: 6 attempts" in md and "GuestLateral should fire" in md, "sweep: report names the alert")
    ok("that reached: box `10.0.30.70:7` connected" in md, "sweep: a sweep attempt that reached is listed")
    rules = (
        "groups:\n- name: g\n  rules:\n  - alert: GuestLateral\n    expr: |\n"
        "      count(x) > {n}\n      or\n      sum(y) > 200\n"
    )
    ok(alert_thresholds(rules.format(n=2)) == {"GuestLateral": 2}, "sweep: the threshold is the expression's lowest")
    ok(check_sweep(sw, claims, rules.format(n=2), set()) == [], "sweep: 2 blocked canaries x 3 clear 2 + 3")
    ok(
        any("add a sweep port" in p for p in check_sweep(sw, claims, rules.format(n=3), set())),
        "sweep: a run that would not clear the threshold with a canary to spare is refused",
    )
    ok(
        any("no rule" in p for p in check_sweep(sw, claims, rules.replace("GuestLateral", "Other"), set())),
        "sweep: an alert the rules file does not hold is refused",
    )
    ok(
        any("decoy" in p for p in check_sweep(sw, claims, rules.format(n=2), {("10.0.99.20", 9)})),
        "sweep: a decoy port is refused",
    )
    sw["sweep_ports"] = [7, 22]
    ok(
        any("canary port" in p for p in check_sweep(sw, claims, rules.format(n=2), set())),
        "sweep: a canary port refused",
    )

    # 15. the repository's own files.
    try:
        real = check(
            load_decl(),
            load_claims(),
            NETWORK.read_text(encoding="utf-8"),
            COMPOSE.read_text(encoding="utf-8"),
            RULES.read_text(encoding="utf-8"),
        )
        ok(real == [], f"check: the repository's declaration ({real})")
    except ImportError:
        print("SKIP segment_proof.py repository check: PyYAML not installed")

    # 16. a round trip through a file, as probe -o and assert use it.
    with tempfile.TemporaryDirectory() as d:
        p = pathlib.Path(d) / "run.json"
        p.write_text(json.dumps(runs[0]), encoding="utf-8")
        ok(json.loads(p.read_text(encoding="utf-8")) == runs[0], "file: round trip")

    for f in failures:
        print(f"FAIL {f}")
    print(f"{'FAIL' if failures else 'PASS'} segment_proof.py --self-test ({n} checks)")
    return 1 if failures else 0


# --- main -------------------------------------------------------------------


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--self-test", action="store_true", help="run the fixtures and exit")
    ap.add_argument(
        "--check", action="store_true", help="hold segment-proof.json to network.md and firewall-claims.yaml"
    )
    sub = ap.add_subparsers(dest="cmd")
    p = sub.add_parser("probe", help="send the attempts from this host")
    p.add_argument("--from", dest="source", required=True, help="the segment this host is on")
    p.add_argument("--timeout", type=float, default=2.0)
    p.add_argument("-o", "--output", type=pathlib.Path, help="write JSON here (default stdout)")
    p.add_argument(
        "--decl", type=pathlib.Path, default=DECL, help="segment-proof.json, when copied without the checkout"
    )
    a = sub.add_parser("assert", help="judge probe results against the claims")
    a.add_argument("runs", nargs="+", type=pathlib.Path)
    a.add_argument("--strict", action="store_true", help="also fail on an unproved result or a segment with no run")
    a.add_argument("--max-spread-hours", type=float, default=24.0)
    a.add_argument(
        "--skip",
        action="append",
        default=[],
        metavar="SEGMENT",
        help="a segment not run from on purpose; --strict does not count it, and the report names it",
    )
    args = ap.parse_args(argv)

    if args.self_test:
        return self_test()
    if args.check:
        problems = check(
            load_decl(),
            load_claims(),
            NETWORK.read_text(encoding="utf-8"),
            COMPOSE.read_text(encoding="utf-8"),
            RULES.read_text(encoding="utf-8"),
        )
        for pr in problems:
            print(f"segment-proof: {pr}", file=sys.stderr)
        return 1 if problems else 0
    if args.cmd == "probe":
        out = json.dumps(probe(load_decl(args.decl), args.source, args.timeout), indent=2) + "\n"
        if args.output:
            args.output.write_text(out, encoding="utf-8")
        else:
            sys.stdout.write(out)
        return 0
    if args.cmd == "assert":
        decl = load_decl()
        runs = [json.loads(pathlib.Path(r).read_text(encoding="utf-8")) for r in args.runs]
        spread = check_spread(runs, args.max_spread_hours)
        if spread:
            print(f"segment-proof: {spread}", file=sys.stderr)
            return 2
        rows, unreached = judge(decl, load_claims(), runs)
        print(report(decl, rows, runs, unreached, args.skip))
        failed = any(r["verdict"] == "FAIL" for r in rows)
        if args.strict:
            ran = {r["source"] for r in runs}
            failed |= any(r["verdict"] == "unproved" for r in rows)
            failed |= any(s not in ran and s not in args.skip for s in decl["segments"])
        return 1 if failed else 0
    ap.print_help()
    return 2


if __name__ == "__main__":
    sys.exit(main())
