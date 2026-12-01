#!/usr/bin/env python3
"""Read every documented release line against its end-of-life date (ADR-0158).

docs/network.md records each host's OS or firmware release line, and
scripts/check_versions.py proves, on the monitoring host, that the line is
what the host runs. Nothing asked whether that line is still supported. On
2026-08-31 Proxmox VE 8 left support, and nothing in this repository would
have said so for a host still on it.

So once a week, on GitHub's runner, this reads the OS column of every host
table in network.md, maps each value it can to an endoflife.date product and
cycle, and reads that product's lifecycle from https://endoflife.date/api/.

WHAT IT REPORTS, in the job summary and in one issue (`security`, `infra`):

  past     the line's end of life is today or earlier, or endoflife.date says
           only that it has ended
  soon     the end of life is within SOON_DAYS
  unknown  the product has no cycle by that name: the table or MAPPING is
           wrong. Summary only, because a wrong mapping is this script's
           defect, not the estate's.
  untracked a value with no lifecycle to read: pfSense's FreeBSD-CURRENT, BMC
           and appliance firmware, rolling distributions, and a release line
           too coarse to look up (RouterOS 7, when cycles are 7.25). Listed so
           that the gap is visible, never an issue.

The issue is created when something is past or soon, rewritten each week,
and closed with a comment when nothing is. The issue is the notification, as
in cve-scan.yml and wiki-watch.yml. A run that cannot read endoflife.date
fails, so ScheduledWorkflowStale and the run's own email say so.

Usage: scripts/eol_watch.py                      report to stdout
       scripts/eol_watch.py --sync-issue         also create/edit/close the issue
       scripts/eol_watch.py --sync-issue --dry-run
       scripts/eol_watch.py --self-test

Environment:
  GH_TOKEN              for --sync-issue (issues: write)
  GITHUB_REPOSITORY     the repo the issue lives in (default Gerrrt/HomeLab)
  GITHUB_SERVER_URL, GITHUB_RUN_ID   link the issue to the run that wrote it
"""

from __future__ import annotations

import datetime as dt
import json
import os
import pathlib
import re
import subprocess
import sys
import urllib.request
from dataclasses import dataclass

REPO = pathlib.Path(__file__).resolve().parent.parent
NETWORK_MD = REPO / "docs" / "network.md"
API = "https://endoflife.date/api/{}.json"
SOON_DAYS = 180
MARKER = "<!-- eol-watch -->"

# OS column value -> (endoflife.date product, the cycle as a regex group).
# The first match wins. A value that matches none is untracked.
MAPPING: list[tuple[re.Pattern[str], str]] = [
    (re.compile(r"^Ubuntu (\d+\.\d+)"), "ubuntu"),
    (re.compile(r"^Debian (\d+)$"), "debian"),
    # Raspberry Pi OS is Debian's release with the Foundation's packages on
    # top, and follows Debian's support.
    (re.compile(r"^Raspberry Pi OS (\d+)$"), "debian"),
    (re.compile(r"^Fedora(?: Server)? (\d+)$"), "fedora"),
    (re.compile(r"^Alpine Linux (\d+\.\d+)$"), "alpine-linux"),
    (re.compile(r"^NixOS (\d+\.\d+)$"), "nixos"),
    (re.compile(r"^Proxmox VE (\d+)$"), "proxmox-ve"),
    (re.compile(r"^Proxmox Backup Server (\d+)$"), "proxmox-backup-server"),
    (re.compile(r"^TrueNAS (\d+\.\d+)$"), "truenas"),
    (re.compile(r"^Windows Server (\d{4})$"), "windows-server"),
    (re.compile(r"^Android (\d+)$"), "android"),
    (re.compile(r"^macOS (\d+)$"), "macos"),
    (re.compile(r"^iOS (\d+)$"), "ios"),
    (re.compile(r"^watchOS (\d+)$"), "watchos"),
]

# Values known to have no lifecycle to read, with the reason the summary gives.
UNTRACKED: list[tuple[re.Pattern[str], str]] = [
    (re.compile(r"^FreeBSD "), "pfSense's base; endoflife.date does not track pfSense"),
    (re.compile(r"^RouterOS \d+$"), "the table records the major only; endoflife.date's cycles are minor releases"),
    (re.compile(r"^iLO "), "BMC firmware; no public lifecycle"),
    (re.compile(r"^Windows 11"), "the table records no feature release"),
    (re.compile(r"Rolling|^Arch Linux|^Gentoo|Tumbleweed"), "a rolling release has no end of life"),
]


@dataclass(frozen=True)
class Line:
    value: str  # the OS cell, markdown stripped
    hosts: tuple[str, ...]


@dataclass(frozen=True)
class Finding:
    kind: str  # past, soon, unknown, untracked, ok
    line: Line
    product: str = ""
    cycle: str = ""
    eol: str = ""  # a date, "yes" or ""
    detail: str = ""


def plain(cell: str) -> str:
    cell = re.sub(r"\[\^[^\]]*\]", "", cell)  # footnotes
    cell = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", cell)  # links
    return re.sub(r"[`*]", "", cell).strip()


def documented(text: str) -> list[Line]:
    """Each distinct OS value in a host table, with the hosts that run it."""
    hosts: dict[str, list[str]] = {}
    header: list[str] | None = None
    for raw in text.splitlines():
        if not raw.startswith("|"):
            header = None
            continue
        cells = [c.strip() for c in raw.strip().strip("|").split("|")]
        if header is None:
            header = cells
            continue
        if set(raw.replace("|", "").strip()) <= set("-: "):
            continue
        if "Hostname" not in header or "OS" not in header or len(cells) != len(header):
            continue
        value = plain(cells[header.index("OS")])
        if value and value not in ("—", "-"):
            hosts.setdefault(value, []).append(plain(cells[header.index("Hostname")]))
    return [Line(v, tuple(sorted(set(h)))) for v, h in sorted(hosts.items())]


def assess(lines: list[Line], lifecycles: dict[str, list[dict]], today: dt.date) -> list[Finding]:
    out = []
    for line in lines:
        mapped = next(((p, m) for rx, p in MAPPING if (m := rx.match(line.value))), None)
        if mapped is None:
            reason = next((r for rx, r in UNTRACKED if rx.search(line.value)), "no product mapped")
            out.append(Finding("untracked", line, detail=reason))
            continue
        product, match = mapped
        cycle = match.group(1)
        record = next((r for r in lifecycles.get(product, []) if str(r.get("cycle")) == cycle), None)
        if record is None:
            out.append(Finding("unknown", line, product, cycle, detail="no cycle by that name"))
            continue
        eol = record.get("eol")
        if eol is True:
            out.append(Finding("past", line, product, cycle, "yes"))
        elif isinstance(eol, str):
            when = dt.date.fromisoformat(eol)
            if when <= today:
                out.append(Finding("past", line, product, cycle, eol))
            elif (when - today).days <= SOON_DAYS:
                out.append(Finding("soon", line, product, cycle, eol, f"{(when - today).days} days"))
            else:
                out.append(Finding("ok", line, product, cycle, eol))
        else:
            out.append(Finding("ok", line, product, cycle, ""))
    return out


def render(findings: list[Finding], today: dt.date) -> str:
    def rows(kind: str) -> list[str]:
        return [f for f in findings if f.kind == kind]

    out = [f"## End of life, read {today.isoformat()}", ""]
    headings = {
        "past": "Past end of life",
        "soon": f"End of life within {SOON_DAYS} days",
        "unknown": "No such release line on endoflife.date (fix the table or MAPPING)",
    }
    for kind, heading in headings.items():
        if rows(kind):
            out += [f"### {heading}", "", "| Release | Hosts | Product | End of life |", "| --- | --- | --- | --- |"]
            for f in rows(kind):
                eol = f.eol + (f" ({f.detail})" if f.detail and kind != "unknown" else "")
                out.append(f"| {f.line.value} | {', '.join(f.line.hosts)} | `{f.product}` {f.cycle} | {eol or '—'} |")
            out.append("")
    ok = rows("ok")
    out += [f"### Supported ({len(ok)})", ""]
    out += [f"- {f.line.value}: until {f.eol or 'no date set'} ({', '.join(f.line.hosts)})" for f in ok]
    out += ["", f"### Not tracked ({len(rows('untracked'))})", ""]
    out += [f"- {f.line.value}: {f.detail}" for f in rows("untracked")]
    out += ["", "Read from network.md's OS column and https://endoflife.date (ADR-0158)."]
    return "\n".join(out) + "\n"


def fetch(products: set[str]) -> dict[str, list[dict]]:
    out = {}
    for product in sorted(products):
        req = urllib.request.Request(API.format(product), headers={"User-Agent": "eol-watch"})
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                out[product] = json.load(resp)
        except OSError as e:
            sys.exit(f"error: {API.format(product)}: {e}")
    return out


def gh(*args: str, stdin: str | None = None) -> str:
    proc = subprocess.run(["gh", *args], input=stdin, text=True, capture_output=True, check=False)
    if proc.returncode != 0:
        sys.exit(f"error: gh {' '.join(args[:2])} failed: {proc.stderr.strip()}")
    return proc.stdout


def sync(findings: list[Finding], body: str, dry_run: bool) -> None:
    repo = os.environ.get("GITHUB_REPOSITORY", "Gerrrt/HomeLab")
    run = ""
    if os.environ.get("GITHUB_RUN_ID"):
        server = os.environ.get("GITHUB_SERVER_URL", "https://github.com")
        run = f"\n\nWritten by {server}/{repo}/actions/runs/{os.environ['GITHUB_RUN_ID']}."
    full = f"{MARKER}\n{body}{run}"
    act = [f for f in findings if f.kind in ("past", "soon")]
    past = [f for f in act if f.kind == "past"]
    title = (
        f"End of life: {', '.join(f.line.value for f in past)} past support"
        if past
        else f"End of life: {', '.join(f.line.value for f in act)} within {SOON_DAYS} days"
    )
    issues = json.loads(
        gh(
            "issue",
            "list",
            "-R",
            repo,
            "--state",
            "open",
            "--label",
            "infra",
            "--limit",
            "200",
            "--json",
            "number,body",
        )
    )
    mine = [i for i in issues if MARKER in (i.get("body") or "")]
    if act and mine:
        print(f"edit #{mine[0]['number']}")
        if not dry_run:
            gh("issue", "edit", str(mine[0]["number"]), "-R", repo, "--title", title, "--body-file", "-", stdin=full)
    elif act:
        print("create")
        if not dry_run:
            gh(
                "issue", "create", "-R", repo, "--title", title,
                "--label", "security", "--label", "infra", "--body-file", "-", stdin=full,
            )  # fmt: skip
    elif mine:
        print(f"close #{mine[0]['number']}")
        if not dry_run:
            gh(
                "issue", "close", str(mine[0]["number"]), "-R", repo,
                "--comment", f"Every documented release line is supported for more than {SOON_DAYS} days.",
            )  # fmt: skip


def self_test() -> int:
    md = """
| Hostname | IP | OS | Role |
| --- | --- | --- | --- |
| a | `10.0.0.2` | Ubuntu 26.04 LTS | x |
| b | `10.0.0.3` | Ubuntu 26.04 LTS | x |
| hv | `10.0.0.4` | Proxmox VE 8 | x |
| nas | `10.0.0.5` | TrueNAS 25.10[^n] | x |
| dc | `10.0.0.6` | Windows Server 2025 | x |
| fw | `10.0.0.1` | FreeBSD 16.0 | x |
| sw | `10.0.0.7` | RouterOS 7 | x |
| new | `10.0.0.8` | Debian 99 | x |
| tv | `10.0.0.9` | — | x |

| Segment | VLAN | OS |
| --- | --- | --- |
| not a host table | 1 | Ubuntu 1.0 |
"""
    life = {
        "ubuntu": [{"cycle": "26.04", "eol": "2031-04-30"}],
        "proxmox-ve": [{"cycle": "9", "eol": False}, {"cycle": "8", "eol": "2026-08-31"}],
        "truenas": [{"cycle": "25.10", "eol": False}],
        "windows-server": [{"cycle": "2025", "eol": "2027-03-01"}],
        "debian": [{"cycle": "13", "eol": "2030-06-30"}],
    }
    today = dt.date(2026, 12, 1)
    lines = documented(md)
    found = {f.line.value: f for f in assess(lines, life, today)}
    ended = assess([Line("Proxmox VE 7", ("x",))], {"proxmox-ve": [{"cycle": "7", "eol": True}]}, today)
    cases = [
        (
            "one line per distinct OS, hosts grouped",
            [line.hosts for line in lines if "Ubuntu" in line.value],
            [("a", "b")],
        ),
        ("a table without Hostname is not read", any(line.value == "Ubuntu 1.0" for line in lines), False),
        ("an em dash is no OS", any(line.value == "—" for line in lines), False),
        ("a footnote is stripped", "TrueNAS 25.10" in found, True),
        ("a date in the past is past", found["Proxmox VE 8"].kind, "past"),
        ("eol true is past", ended[0].kind, "past"),
        ("a date within the window is soon", found["Windows Server 2025"].kind, "soon"),
        ("soon carries the days left", found["Windows Server 2025"].detail, "90 days"),
        ("a date beyond the window is ok", found["Ubuntu 26.04 LTS"].kind, "ok"),
        ("eol false is ok", found["TrueNAS 25.10"].kind, "ok"),
        ("a cycle endoflife.date does not have is unknown", found["Debian 99"].kind, "unknown"),
        ("pfSense's FreeBSD is untracked", found["FreeBSD 16.0"].kind, "untracked"),
        ("a major-only RouterOS is untracked, with the reason", "minor" in found["RouterOS 7"].detail, True),
        ("the report names the hosts", "| Proxmox VE 8 | hv |" in render(list(found.values()), today), True),
        ("unknown is reported but is not a reason for an issue", found["Debian 99"].kind in ("past", "soon"), False),
    ]
    failed = 0
    for name, got, want in cases:
        if got == want:
            print(f"  PASS {name}")
        else:
            failed += 1
            print(f"  FAIL {name} (got {got!r}, want {want!r})")
    return 1 if failed else 0


def main(argv: list[str]) -> int:
    if "--self-test" in argv:
        return self_test()
    lines = documented(NETWORK_MD.read_text(encoding="utf-8"))
    products = {p for line in lines for rx, p in MAPPING if rx.match(line.value)}
    today = dt.datetime.now(dt.UTC).date()
    findings = assess(lines, fetch(products), today)
    body = render(findings, today)
    print(body)
    if "--sync-issue" in argv:
        sync(findings, body, "--dry-run" in argv)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
