#!/usr/bin/env python3
"""Build the public docs site from site/, and refuse to publish what the estate keeps private (ADR-0221).

WHAT THIS IS. The source of the user guide served at homelab.g3rt.com is the
Markdown under site/pages/, in the order site/nav.txt lists it. This script
renders it to plain HTML with one stylesheet, into a directory GitHub Pages
serves as it is (.github/workflows/pages.yml). No theme, no JavaScript, no
generator to keep current beyond the one Markdown parser pinned with hashes in
scripts/requirements-site.txt.

WHY THE SITE IS NOT docs/. docs/network.md is the authority for every host,
address and segment in the house, and the repository publishes that on
purpose, to a reader who came looking for the source. A site is read by
whoever a search engine sends. So the site is a separate, curated set of
pages, and this script holds the line in code rather than in a reviewer's
attention: --check reads every file of the BUILT output, the bytes that
would be served, and fails on

  - any IPv4 literal, and any IPv6 unique-local or link-local prefix;
  - a MAC address, whole or truncated to its OUI;
  - a host name: every name in a `| Hostname |` table of docs/network.md
    and a `| Host |` table of docs/hardware.md, and every guest tofu/guests.tf
    declares, read at check time so a host added there is refused here
    without an edit; plus the segment names, the BMC, and the internal DNS
    zone, listed below;
  - anything shaped like a credential: a private key, an age secret key, a
    GitHub, Slack or AWS token, or `password=`/`token:` with a value.

It fails closed, source by source: each of the three files must be there and
yield names, and every host table of docs/network.md (one with a MAC column)
must start with `Hostname`, so a moved file or one renamed header is an error
and not a shorter deny-list. The build runs the check on its own output before
it says it succeeded.

Product names that are also host names (the observability host is named for
the metrics server it runs) are refused only in the host's own lower-case
spelling, so the site can still say what software the estate runs.

Usage: scripts/build_site.py [--out DIR]   build into DIR (default _site/), then check it
       scripts/build_site.py --check DIR   check an already built directory, and nothing else
       scripts/build_site.py --self-test   run the embedded fixtures

The build needs markdown-it-py, from scripts/requirements-site.txt:

    python3 -m pip install --require-hashes --no-deps --target /tmp/site-deps -r scripts/requirements-site.txt
    PYTHONPATH=/tmp/site-deps python3 scripts/build_site.py

--check and --self-test need nothing but python3.
"""

from __future__ import annotations

import argparse
import html
import os
import re
import shutil
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SITE = ROOT / "site"
PAGES = SITE / "pages"
NAV = SITE / "nav.txt"
ASSETS = SITE / "assets"
REPO_URL = "https://github.com/Gerrrt/HomeLab"
SITE_NAME = "HomeLab"

# Names the inventory tables do not carry but which point into the house all
# the same: the segment names, the BMC's name, and the internal DNS zone.
EXTRA_NAMES = (
    "Winterfell",
    "Hicks",
    "CasaBonita",
    "ImaginationLAN",
    "Skids",
    "Degens",
    "shiva",
    "elysium",
)

# A host named after the product it runs: refused only as the host is spelled,
# so "Prometheus" the software may be named and "prometheus" the host may not.
PRODUCT_NAMES = frozenset({"prometheus"})

IPV4 = re.compile(r"(?<![\w.])(?:\d{1,3}\.){3}\d{1,3}(?!\w|\.\d)")
IPV6_PRIVATE = re.compile(r"(?i)(?<![\w:])(?:f[cd][0-9a-f]{2}|fe80):[0-9a-f:]*")
MAC = re.compile(r"(?i)(?<![\w:])[0-9a-f]{2}(?:[:-][0-9a-fx]{2}){2,5}(?![\w:])")
SECRETS = (
    ("private key", re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----")),
    ("age secret key", re.compile(r"AGE-SECRET-KEY-1[0-9A-Z]{20,}")),
    ("GitHub token", re.compile(r"\b(?:gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})")),
    ("Slack token", re.compile(r"\bxox[abposr]-[A-Za-z0-9-]{10,}")),
    ("AWS key id", re.compile(r"\bAKIA[0-9A-Z]{16}\b")),
    ("assigned credential", re.compile(r"(?i)\b(?:password|passwd|secret|token|api_key)\s*[:=]\s*['\"]?[^\s'\"<]{6,}")),
)

TEXT_SUFFIXES = {".html", ".css", ".txt", ".xml", ".svg", ".json", ".js", ".md"}


# --------------------------------------------------------------------------
# The deny-list, read from the inventory
# --------------------------------------------------------------------------


def names_from_tables(text: str, header: str) -> set[str]:
    """First-column names of every Markdown table whose header row starts with `header`."""
    names: set[str] = set()
    in_table = False
    for line in text.splitlines():
        cells = [c.strip() for c in line.strip().strip("|").split("|")] if line.lstrip().startswith("|") else []
        if not cells:
            in_table = False
            continue
        if cells[0] == header:
            in_table = True
            continue
        if not in_table or set(cells[0]) <= set("-: "):
            continue
        name = re.sub(r"[`*\[\]]", "", cells[0]).split("(")[0].strip()
        # "camera-01…09" and "monitor-01…02" are ranges. The match below is
        # whole-word, so the first member alone would let camera-05 through:
        # add every member, padded as the first one is.
        rng = re.fullmatch(r"(.*?)(\d+)\s*(?:…|\.\.\.)\s*(\d+)", name)
        if rng:
            stem, first, last = rng.group(1), rng.group(2), int(rng.group(3))
            names.update(f"{stem}{n:0{len(first)}d}" for n in range(int(first), max(int(first), last) + 1))
            continue
        name = re.split(r"[…]|\.\.\.", name)[0].strip()
        if name and name != "—":
            names.add(name)
    return names


def names_from_tofu(text: str) -> set[str]:
    """Guest names from tofu/guests.tf: every map key whose block sets a vm_id.

    Some guests (the range's targets, behind a routeless bridge) appear in
    docs/network.md's notes but in no inventory table, and every guest is
    declared here, so this is the source that cannot lag a new one.
    """
    lines = text.splitlines()
    names = set()
    for i, line in enumerate(lines):
        m = re.match(r"^\s*([a-z][a-z0-9-]*)\s*=\s*\{(.*)$", line)
        if not m:
            continue
        if re.search(r"\bvm_id\s*=", m.group(2)):
            names.add(m.group(1))
            continue
        # A block of its own: vm_id among its first lines, before any nested block opens or this one closes.
        for following in lines[i + 1 : i + 4]:
            if re.match(r"^\s*vm_id\s*=", following):
                names.add(m.group(1))
                break
            if "{" in following or "}" in following:
                break
    return names


def unread_host_tables(text: str) -> list[int]:
    """Line numbers of the host tables names_from_tables() skips: a MAC column, and no `Hostname` first.

    docs/network.md has one host table per segment, so with one header renamed
    the others still yield names and an emptiness test passes.
    """
    found = []
    for number, line in enumerate(text.splitlines(), start=1):
        if not line.lstrip().startswith("|"):
            continue
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if cells[0] != "Hostname" and any(re.match(r"MAC\b", c) for c in cells):
            found.append(number)
    return found


def inventory_names(root: Path = ROOT) -> set[str]:
    """Every host name the estate's inventory documents, plus EXTRA_NAMES.

    Every source must yield something: a deny-list missing one passes a page
    that names a host, and looks exactly like a clean run.
    """
    sources = (
        ("docs/network.md", lambda text: names_from_tables(text, "Hostname")),
        ("docs/hardware.md", lambda text: names_from_tables(text, "Host")),
        ("tofu/guests.tf", names_from_tofu),
    )
    names: set[str] = set()
    for rel, read in sources:
        path = root / rel
        if not path.is_file():
            raise SystemExit(f"FAIL {rel} is missing: refusing to check against a list without its host names")
        text = path.read_text(encoding="utf-8")
        found = read(text)
        if not found:
            raise SystemExit(f"FAIL no host names read from {rel}: has its table header or layout changed?")
        unread = unread_host_tables(text) if rel == "docs/network.md" else []
        if unread:
            at = ", ".join(map(str, unread))
            raise SystemExit(f"FAIL {rel}: the host table at line {at} does not start with `Hostname`, so is not read")
        names |= found
    return names | set(EXTRA_NAMES)


def name_pattern(names: set[str]) -> re.Pattern[str]:
    """One pattern for every name: whole words, case-blind except for PRODUCT_NAMES."""
    parts = []
    for name in sorted(names, key=lambda n: (-len(n), n)):
        esc = re.escape(name)
        if name.lower() in PRODUCT_NAMES:
            parts.append(f"(?-i:{re.escape(name.lower())})")
        else:
            parts.append(esc)
    return re.compile(r"(?i)(?<![\w-])(?:" + "|".join(parts) + r")(?![\w-])")


# --------------------------------------------------------------------------
# The check
# --------------------------------------------------------------------------


def scan_text(text: str, names: re.Pattern[str]) -> list[str]:
    """Every finding in one file's text, as 'line N: kind: match'."""
    findings = []
    for number, line in enumerate(text.splitlines(), start=1):
        for kind, pattern in (("IPv4 address", IPV4), ("private IPv6", IPV6_PRIVATE), ("MAC address", MAC)):
            for m in pattern.finditer(line):
                findings.append(f"line {number}: {kind}: {m.group(0)}")
        for m in names.finditer(line):
            findings.append(f"line {number}: host or segment name: {m.group(0)}")
        for kind, pattern in SECRETS:
            for m in pattern.finditer(line):
                findings.append(f"line {number}: {kind}: {m.group(0)[:12]}…")
    return findings


def check_dir(out: Path, names: re.Pattern[str]) -> list[str]:
    """Every finding in every text file under `out`, prefixed with its path."""
    if not out.is_dir():
        return [f"{out}: not a directory"]
    findings = []
    files = sorted(p for p in out.rglob("*") if p.is_file())
    if not files:
        return [f"{out}: empty, nothing would be published"]
    for path in files:
        rel = path.relative_to(out)
        if path.suffix.lower() not in TEXT_SUFFIXES:
            findings.append(f"{rel}: not a text file; the site publishes none, and this check cannot read one")
            continue
        findings += [f"{rel}: {f}" for f in scan_text(path.read_text(encoding="utf-8"), names)]
    return findings


# --------------------------------------------------------------------------
# The build
# --------------------------------------------------------------------------


def read_nav(text: str) -> list[str]:
    """Page paths in reading order. Blank lines and # comments are ignored."""
    paths = []
    for raw in text.splitlines():
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        if not line.endswith(".md") or line.startswith("/") or ".." in Path(line).parts:
            raise ValueError(f"nav.txt: {line!r} is not a relative .md path under site/pages/")
        paths.append(line)
    if len(set(paths)) != len(paths):
        raise ValueError("nav.txt: a page is listed twice")
    return paths


def slugify(text: str) -> str:
    """GitHub's heading anchor: lower case, punctuation dropped, spaces to hyphens."""
    text = re.sub(r"[^\w\- ]", "", text.strip().lower())
    return text.replace(" ", "-")


def out_path(page: str) -> str:
    return re.sub(r"\.md$", ".html", page)


def rewrite_href(href: str, page: str) -> str:
    """A relative link to another page's .md becomes its .html; everything else is left alone."""
    if re.match(r"^[a-z][a-z0-9+.-]*:|^#|^/", href, re.IGNORECASE):
        return href
    target, _, anchor = href.partition("#")
    if target.endswith(".md"):
        target = target[:-3] + ".html"
    return target + (f"#{anchor}" if anchor else "")


def relative(from_page: str, to_path: str) -> str:
    """The relative URL from one output page to another output file."""
    start = os.path.dirname(out_path(from_page)) or "."
    return os.path.relpath(to_path, start).replace(os.sep, "/")


def root_links(doc: str) -> str:
    """Make every relative href in a page start at the site root."""
    return re.sub(r'(href=")(?![a-z][a-z0-9+.-]*:|#|/)', r"\1/", doc, flags=re.IGNORECASE)


def title_of(source: str, page: str) -> str:
    m = re.search(r"^# (.+)$", source, re.MULTILINE)
    if not m:
        raise ValueError(f"{page}: no top-level '# ' heading to title the page")
    return m.group(1).strip()


def make_renderer():  # pragma: no cover - needs markdown-it-py, which only the build installs
    try:
        from markdown_it import MarkdownIt
    except ImportError:
        raise SystemExit(
            "FAIL markdown-it-py is not importable. Install the pinned copy:\n"
            "  python3 -m pip install --require-hashes --no-deps --target /tmp/site-deps "
            "-r scripts/requirements-site.txt\n"
            "  PYTHONPATH=/tmp/site-deps python3 scripts/build_site.py"
        ) from None
    md = MarkdownIt("commonmark", {"html": False, "typographer": False}).enable(["table", "strikethrough"])

    def heading_open(renderer, tokens, idx, options, env):
        inline = tokens[idx + 1]
        slug = slugify("".join(t.content for t in (inline.children or []) if t.type in ("text", "code_inline")))
        seen = env.setdefault("slugs", {})
        n = seen.get(slug, 0)
        seen[slug] = n + 1
        tokens[idx].attrSet("id", slug if n == 0 else f"{slug}-{n}")
        return renderer.renderToken(tokens, idx, options, env)

    def link_open(renderer, tokens, idx, options, env):
        href = tokens[idx].attrGet("href") or ""
        tokens[idx].attrSet("href", rewrite_href(href, env["page"]))
        if re.match(r"^https?:", href):
            tokens[idx].attrSet("rel", "noopener")
        return renderer.renderToken(tokens, idx, options, env)

    md.add_render_rule("heading_open", heading_open)
    md.add_render_rule("link_open", link_open)
    return md


def render_nav(pages: list[tuple[str, str]], current: str) -> str:
    items = []
    section = None
    for page, title in pages:
        group = page.split("/")[0] if "/" in page else ""
        if group != section:
            if section is not None:
                items.append("</ul>")
            label = {"": "Start", "guide": "User guide", "reference": "Reference"}.get(group, group.title())
            items.append(f'<p class="nav-group">{html.escape(label)}</p><ul>')
            section = group
        cls = ' aria-current="page"' if page == current else ""
        items.append(f'<li><a href="{relative(current, out_path(page))}"{cls}>{html.escape(title)}</a></li>')
    items.append("</ul>")
    return "\n".join(items)


def render_page(page: str, title: str, body: str, nav: str, prev_next: tuple, css: str) -> str:
    prev, nxt = prev_next
    pager = []
    if prev:
        pager.append(f'<a class="prev" href="{relative(page, out_path(prev[0]))}">← {html.escape(prev[1])}</a>')
    if nxt:
        pager.append(f'<a class="next" href="{relative(page, out_path(nxt[0]))}">{html.escape(nxt[1])} →</a>')
    home = relative(page, "index.html")
    full_title = SITE_NAME if page == "index.md" else f"{title} · {SITE_NAME}"
    return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{html.escape(full_title)}</title>
<meta name="description" content="User guide for HomeLab, a segmented home network and its observability stack managed as code.">
<link rel="stylesheet" href="{css}">
</head>
<body>
<a class="skip" href="#content">Skip to content</a>
<header class="top">
<a class="brand" href="{home}">{SITE_NAME}</a>
<nav class="links" aria-label="Elsewhere">
<a href="{REPO_URL}" rel="noopener">Repository</a>
<a href="https://g3rt.com" rel="noopener">Write-ups</a>
</nav>
</header>
<div class="layout">
<nav class="side" aria-label="Pages">
{nav}
</nav>
<main id="content">
{body}
<nav class="pager" aria-label="Next and previous">{"".join(pager)}</nav>
<p class="edit"><a href="{REPO_URL}/blob/main/site/pages/{page}" rel="noopener">Edit this page on GitHub</a></p>
</main>
</div>
</body>
</html>
"""


NOT_FOUND = """# Page not found

That page is not here. The [home page](index.md) lists everything this site has,
and the [repository](https://github.com/Gerrrt/HomeLab) holds the full record.
"""


def build(out: Path) -> int:  # pragma: no cover - needs markdown-it-py; exercised by the workflow
    md = make_renderer()
    order = read_nav(NAV.read_text(encoding="utf-8"))
    on_disk = sorted(str(p.relative_to(PAGES)) for p in PAGES.rglob("*.md"))
    unlisted = sorted(set(on_disk) - set(order))
    missing = sorted(set(order) - set(on_disk))
    if unlisted or missing:
        for p in unlisted:
            print(f"FAIL site/pages/{p} is not in site/nav.txt", file=sys.stderr)
        for p in missing:
            print(f"FAIL site/nav.txt lists {p}, which does not exist", file=sys.stderr)
        return 1
    if order[0] != "index.md":
        print("FAIL site/nav.txt must list index.md first", file=sys.stderr)
        return 1

    sources = {p: (PAGES / p).read_text(encoding="utf-8") for p in order}
    titled = [(p, title_of(sources[p], p)) for p in order]

    with tempfile.TemporaryDirectory() as tmp:
        stage = Path(tmp) / "site"
        stage.mkdir()
        shutil.copytree(ASSETS, stage / "assets")
        for i, (page, title) in enumerate(titled):
            env = {"page": page}
            body = md.render(sources[page], env)
            nav = render_nav(titled, page)
            prev_next = (titled[i - 1] if i > 0 else None, titled[i + 1] if i + 1 < len(titled) else None)
            doc = render_page(page, title, body, nav, prev_next, relative(page, "assets/style.css"))
            target = stage / out_path(page)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(doc, encoding="utf-8")
        body = md.render(NOT_FOUND, {"page": "404.md"})
        # GitHub Pages serves 404.html at whatever depth was asked for, so its
        # links are rooted at the site's top rather than relative to it.
        missing_page = render_page(
            "404.md", "Page not found", body, render_nav(titled, "404.md"), (None, None), "assets/style.css"
        )
        (stage / "404.html").write_text(root_links(missing_page), encoding="utf-8")

        findings = check_dir(stage, name_pattern(inventory_names()))
        if findings:
            for f in findings:
                print(f"FAIL {f}", file=sys.stderr)
            print(f"FAIL {len(findings)} finding(s): nothing written to {out}", file=sys.stderr)
            return 1
        if out.exists():
            shutil.rmtree(out)
        shutil.copytree(stage, out)
    print(f"PASS built {len(titled)} pages into {out}, and nothing in them names the house")
    return 0


# --------------------------------------------------------------------------
# Self-test
# --------------------------------------------------------------------------

NETWORK_FIXTURE = """\
| Hostname | IP | Role |
| --- | --- | --- |
| morpheus | `10.0.99.1` | Firewall |
| **trinity** | `10.0.99.40` | Tier |
| camera-01…09 | `10.0.20.31` | Cameras |
| prometheus | `10.0.99.20` | Stack |

Prose that is not a table names nobody.
"""

HARDWARE_FIXTURE = """\
| Host | Hardware |
| --- | --- |
| `Saruman` (iLO as `shiva`) | DL360 |
"""

TOFU_FIXTURE = """\
  range = {
    grendel = { vm_id = 103, template = 911 }
    ragnarok = {
      vm_id    = 160
      username = "kali"
    }
  }
  settings = {
    cores = 2
  }
  tofu-proof = { template = 901 }
"""


def self_test() -> int:
    passed = failed = 0

    def expect(label: str, ok: bool) -> None:
        nonlocal passed, failed
        if ok:
            passed += 1
            print(f"PASS {label}")
        else:
            failed += 1
            print(f"FAIL {label}")

    names = names_from_tables(NETWORK_FIXTURE, "Hostname") | names_from_tables(HARDWARE_FIXTURE, "Host")
    cameras = {f"camera-0{n}" for n in range(1, 10)}
    expect("table names read", names == {"morpheus", "trinity", "prometheus", "Saruman"} | cameras)
    expect("a header-only table yields nothing", names_from_tables("| Hostname |\n| --- |\n", "Hostname") == set())
    pat = name_pattern(names | set(EXTRA_NAMES))

    def trips(text: str) -> bool:
        return bool(scan_text(text, pat))

    must_trip = {
        "private address": "reach it on 10.0.99.20",
        "public address": "the uplink is 203.0.113.7",
        "subnet": "the 192.168.1.0/24 range",
        "ULA": "fd12:3456::1 answers",
        "link-local": "fe80::1",
        "truncated MAC": "OUI 02:26:26:xx:xx:xx",
        "whole MAC": "aa-bb-cc-dd-ee-ff",
        "host": "log in to morpheus",
        "host, other case": "MORPHEUS rebooted",
        "host in code": "<code>trinity</code>",
        "range member": "camera-01 sees the door",
        "range member, not the first": "camera-05 sees the door",
        "range member, the last": "camera-09 sees the door",
        "hardware host": "Saruman runs the lab",
        "segment": "the Winterfell segment",
        "BMC": "iLO answers as shiva",
        "zone": "grafana.matrix.elysium",
        "product host, its own spelling": "ssh prometheus",
        "private key": "-----BEGIN OPENSSH " + "PRIVATE KEY-----",
        "age key": "AGE-SECRET-KEY-1QQQQQQQQQQQQQQQQQQQQQQQQQQQ",
        "GitHub token": "ghp_abcdefghijklmnopqrstuvwx",
        "AWS key": "AKIA" + "ABCDEFGHIJKLMNOP",
        "assigned password": "password=hunter2hunter2",
        "assigned token": 'token: "' + 'abcdef123456"',
    }
    for label, text in must_trip.items():
        expect(f"trips: {label}", trips(text))

    must_pass = {
        "the product": "Prometheus scrapes the exporters",
        "a version-free sentence": "Grafana draws the dashboards",
        "a word containing a host": "neomorpheus is not a host",
        "hyphenated word": "pre-trinity-era",
        "a version string": "Python 3.12 or newer",
        "a date": "on 2026-12-20",
        "time": "at 08:30 UTC",
        "a prose password mention": "the password lives in the vault",
        "a URL": "https://g3rt.com",
    }
    for label, text in must_pass.items():
        expect(f"passes: {label}", not trips(text))

    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        expect("empty dir refused", check_dir(root, pat) != [])
        (root / "a.html").write_text("<p>all clear</p>\n", encoding="utf-8")
        expect("clean dir passes", check_dir(root, pat) == [])
        (root / "img.png").write_bytes(b"\x89PNG")
        expect("binary refused", any("not a text file" in f for f in check_dir(root, pat)))
        (root / "img.png").unlink()
        (root / "b.html").write_text("<p>x</p>\n<p>10.0.0.1</p>\n", encoding="utf-8")
        found = check_dir(root, pat)
        expect("finding names file and line", found == ["b.html: line 2: IPv4 address: 10.0.0.1"])
        expect("missing dir refused", check_dir(root / "nope", pat) != [])
        expect("tofu guests read", names_from_tofu(TOFU_FIXTURE) == {"grendel", "ragnarok"})
        (root / "docs").mkdir()
        (root / "tofu").mkdir()

        def refusal() -> str:
            try:
                inventory_names(root)
            except SystemExit as e:
                return str(e)
            return ""

        whole = {
            "docs/network.md": NETWORK_FIXTURE,
            "docs/hardware.md": HARDWARE_FIXTURE,
            "tofu/guests.tf": TOFU_FIXTURE,
        }
        for rel, text in whole.items():
            (root / rel).write_text(text, encoding="utf-8")
        expect("a whole inventory is accepted", refusal() == "")
        expect(
            "inventory reads every source and adds the extras",
            {"morpheus", "Saruman", "grendel", "Winterfell"} <= inventory_names(root),
        )
        for rel, text in whole.items():
            (root / rel).unlink()
            expect(f"{rel} missing fails closed", f"{rel} is missing" in refusal())
            (root / rel).write_text("nothing here\n", encoding="utf-8")
            expect(f"{rel} yielding no names fails closed", f"no host names read from {rel}" in refusal())
            (root / rel).write_text(text, encoding="utf-8")
        second = "\n| Hostname | IP | MAC (OUI) |\n| --- | --- | --- |\n| ifrit | x | y |\n"
        (root / "docs/network.md").write_text(NETWORK_FIXTURE + second, encoding="utf-8")
        expect("a second host table is read", "ifrit" in inventory_names(root))
        (root / "docs/network.md").write_text(NETWORK_FIXTURE + second.replace("Hostname", "Name"), encoding="utf-8")
        expect("one renamed host table fails closed", "at line 10 does not start with `Hostname`" in refusal())
        mac_first = second.replace("| Hostname | IP | MAC (OUI) |", "| MAC (OUI) | Hostname | IP |")
        (root / "docs/network.md").write_text(NETWORK_FIXTURE + mac_first, encoding="utf-8")
        expect("a host table with its MAC column first fails closed", "at line 10 does not start" in refusal())

    expect("nav reads", read_nav("index.md\n# comment\n\nguide/a.md  # trailing\n") == ["index.md", "guide/a.md"])
    for bad in ("/abs.md", "../up.md", "page.html", "a.md\na.md"):
        try:
            read_nav(bad)
            expect(f"nav refuses {bad!r}", False)
        except ValueError:
            expect(f"nav refuses {bad!r}", True)

    expect("slug", slugify("What this site leaves out!") == "what-this-site-leaves-out")
    expect("slug keeps hyphens", slugify("Day-one checks") == "day-one-checks")
    expect("md link rewritten", rewrite_href("making-a-change.md#ci", "guide/x.md") == "making-a-change.html#ci")
    expect("up link rewritten", rewrite_href("../index.md", "guide/x.md") == "../index.html")
    expect("external left alone", rewrite_href("https://a.example/b.md", "index.md") == "https://a.example/b.md")
    expect("anchor left alone", rewrite_href("#top", "index.md") == "#top")
    expect("mailto left alone", rewrite_href("mailto:x", "index.md") == "mailto:x")
    expect("relative from nested", relative("guide/a.md", "assets/style.css") == "../assets/style.css")
    expect("relative from root", relative("index.md", "guide/a.html") == "guide/a.html")
    expect(
        "root links",
        root_links('<a href="guide/a.html"><a href="https://x"><a href="#t">')
        == '<a href="/guide/a.html"><a href="https://x"><a href="#t">',
    )
    expect("title read", title_of("intro\n# The title\n## sub\n", "p.md") == "The title")
    try:
        title_of("## only a sub\n", "p.md")
        expect("untitled page refused", False)
    except ValueError:
        expect("untitled page refused", True)

    nav = render_nav([("index.md", "Home"), ("guide/a.md", "A & B"), ("reference/r.md", "R")], "guide/a.md")
    expect("nav marks current", 'href="a.html" aria-current="page"' in nav)
    expect("nav escapes", "A &amp; B" in nav)
    expect("nav groups", nav.count("<ul>") == 3 and "User guide" in nav and "Reference" in nav)
    page = render_page("guide/a.md", "A", "<h1>A</h1>", nav, (("index.md", "Home"), None), "../assets/style.css")
    expect("page links home relatively", 'href="../index.html">← Home' in page)
    expect("page title", "<title>A · HomeLab</title>" in page)
    expect("page passes its own check", scan_text(page, pat) == [])

    print(f"{passed} passed, {failed} failed")
    return 1 if failed else 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", type=Path, default=ROOT / "_site", help="where to build (default: _site/)")
    parser.add_argument("--check", type=Path, metavar="DIR", help="check a built directory and do nothing else")
    parser.add_argument("--self-test", action="store_true", help="run the embedded fixtures")
    args = parser.parse_args(argv)
    if args.self_test:
        return self_test()
    if args.check:
        findings = check_dir(args.check, name_pattern(inventory_names()))
        for f in findings:
            print(f"FAIL {f}", file=sys.stderr)
        if not findings:
            print(f"PASS nothing under {args.check} names a host, an address or a credential")
        return 1 if findings else 0
    return build(args.out)  # pragma: no cover


if __name__ == "__main__":
    sys.exit(main())
