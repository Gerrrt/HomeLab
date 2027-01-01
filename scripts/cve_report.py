#!/usr/bin/env python3
"""Turn scripts/scan-images.sh's reports into a job summary and issues (#852).

WHAT THIS IS FOR. scan-images.sh leaves one trivy JSON per pinned image. This
reads them and does two things with them:

  * the summary: one row per pinned image, clean ones included, so a run
    shows it scanned everything, not only that it found something;
  * the issue: one open issue, labelled `security`, with a row for every image
    REPOSITORY that has fixable HIGH or CRITICAL findings (ADR-0242).

ONE ISSUE, ONE ROW PER REPOSITORY. Until 2027-01 each repository had its own
issue, and 50 were open at once, nearly all waiting on the same few upstream
rebuilds. The identity inside the issue is still the repository,
`vaultwarden/server`, and not the tag: the fix is nearly always a bump, and a
bump changes the tag, so keyed on the tag every Dependabot merge would announce
the same findings again. postgres:18.6 (sensitive) and postgres:17.11 (wiki)
are therefore one row.

WHAT EACH RUN DOES TO THE ISSUE
  fixable, no issue open        create it
  fixable, issue open           rewrite the body to this run's picture; comment
                                only when a repository gains a finding the last
                                body did not record, or leaves the list, because
                                an edit notifies nobody
  nothing fixable, issue open   comment, close
  any of its tags failed scan   keep what the last scan recorded for that
                                repository, and say so: unknown is not clean
  not in an incomplete index    the same: scan-images.sh writes images.complete
                                only once every image has its row, and a run
                                that stopped short has not shown an image
                                unpinned
  a per-repository issue open   close it with a pointer to the one issue. This
                                is the move to ADR-0242, and does nothing once
                                they are gone

WHAT "NEW" IS MEASURED AGAINST. Not the rendered tables: they are cut to fit
GitHub's limit on a body. The body carries every finding ID of the last scan, by
repository, in a hidden marker, zlib-compressed and base64-encoded, and the next
scan compares against that. Past RECORD_LIMIT the longest lists are cut to a
fingerprint, which still shows that a repository's findings changed but not
which are new, and the comment says so. A body whose marker cannot be read (edited by hand)
announces everything again, which is the loud way to be wrong. The first run
reads the per-repository issues' own markers, so the move announces nothing.

WHAT IS NOT REPORTED (#985). Unfixed findings, which scan-images.sh already
leaves out, and one shape of version: a Go main module stamped from a dirty
checkout, `v0.0.0-<timestamp>-<commit>+dirty`. Trivy orders that below every
release, so velociraptor-server:0.77.3 was flagged for CVE-2023-0242, fixed in
0.6.7-5 in 2023, and every later release would be too: the issue could never
close itself. `+dirty` only ever appears on the module `go build` was run in.
Dependencies come from the module cache and are never dirty, so the rule cannot
hide a vulnerable library. It is a property of the version string, not a list
of IDs, so it cannot grow. It trusts the version's shape, not the build's
provenance, so it is never silent: the summary, the issue body and the
comment for an image that left the list all count what it dropped.

WHAT VEX ANSWERS (ADR-0186). A finding that a statement in vex/ marks not
affected, for this image's digest and this package, is not fixable work: it
is listed under "Not affected (VEX)" and does not count. An image whose every
finding is covered is clean, and leaves the issue. The covered findings are
never dropped: the issue and the comment name them, and the job summary quotes
each statement's justification and reason. scripts/check_vex.py is what keeps a
statement narrow and makes it expire; this file only reports what trivy
matched.

LABELS. `security`, and nothing else. The issue spans every stack, so a stack
label would say nothing; each row names its image's stacks instead. Labels put
on the issue by hand are left alone.

Usage: scripts/cve_report.py --dir DIR                 the summary, to stdout
       scripts/cve_report.py --dir DIR --sync-issues   create/edit/close via gh
       scripts/cve_report.py --dir DIR --sync-issues --dry-run
       scripts/cve_report.py --self-test

Environment:
  GH_TOKEN              for --sync-issues; needs issues: write
  GITHUB_REPOSITORY     owner/name, default Gerrrt/HomeLab
  GITHUB_SERVER_URL, GITHUB_RUN_ID   link the issue to the run that wrote it
"""

from __future__ import annotations

import argparse
import base64
import dataclasses
import hashlib
import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import time
import zlib

RED = "\033[0;31m"
YELLOW = "\033[0;33m"
GREEN = "\033[0;32m"
OFF = "\033[0m"

SEVERITIES = ("CRITICAL", "HIGH")
TRACKER_MARKER = "<!-- cve-scan-all -->"
SEEN_MARKER = re.compile(r"<!-- cve-scan-seen: ([A-Za-z0-9+/=]*) -->")
# The per-repository issues from before ADR-0242.
MARKER = re.compile(r"<!-- cve-scan: (\S+) -->")
IDS_MARKER = re.compile(r"<!-- cve-scan-ids: ([A-Za-z0-9+/=]*) -->")
FINDING_ID = re.compile(r"\b(?:CVE-\d{4}-\d{4,}|GHSA(?:-[0-9a-z]{4}){3})\b")
# A Go main module's VCS stamp from a dirty checkout: not comparable against a
# release version. See WHAT IS NOT REPORTED above.
UNCOMPARABLE = re.compile(r"^v0\.0\.0-\d{14}-[0-9a-f]{12}\+dirty$")

# An issue body is capped at 65,536 characters; leave room for the frame.
BODY_LIMIT = 60_000
# The record's share of that. Past it, the longest lists become fingerprints.
RECORD_LIMIT = 30_000
SUMMARY_ROWS_PER_IMAGE = 50
# A finding in at least this many repositories is one upstream fix to wait for.
SHARED_BY = 3
SHARED_ROWS = 15
COMMENT_IDS = 10
PACE_SECONDS = 2
TRACKER = "#TRACKER"


@dataclasses.dataclass(frozen=True)
class Finding:
    id: str
    severity: str
    package: str
    installed: str
    fixed: str
    title: str
    url: str


@dataclasses.dataclass(frozen=True)
class Waived:
    """A finding a VEX statement in vex/ marks not affected (ADR-0186)."""

    finding: Finding
    justification: str
    reason: str


@dataclasses.dataclass
class Image:
    ref: str
    stacks: list[str]
    findings: list[Finding] | None  # None: the scan failed
    error: str = ""
    uncompared: int = 0  # findings dropped against an UNCOMPARABLE version
    waived: list[Waived] = dataclasses.field(default_factory=list)

    @property
    def repo(self) -> str:
        return repo_of(self.ref)

    @property
    def name(self) -> str:
        """repo:tag, without the digest."""
        return self.ref.split("@", 1)[0]

    @property
    def digest(self) -> str:
        return self.ref.split("@", 1)[1] if "@" in self.ref else ""

    def count(self, severity: str) -> int:
        return sum(f.severity == severity for f in self.findings or [])


@dataclasses.dataclass
class Action:
    kind: str  # create | edit | close
    number: int | None = None
    title: str = ""
    body: str = ""
    comment: str = ""  # TRACKER in it becomes the one issue's #number


def repo_of(ref: str) -> str:
    """`ghcr.io/a/b:1@sha256:..` -> `ghcr.io/a/b`. The tag is after the last
    colon only if that colon is after the last slash: `host:5000/x` has none."""
    name = ref.split("@", 1)[0]
    head, _, last = name.rpartition("/")
    if ":" in last:
        last = last.split(":", 1)[0]
    return f"{head}/{last}" if head else last


def reportable(doc: dict) -> list[dict]:
    """Fixable HIGH and CRITICAL vulnerabilities, UNCOMPARABLE ones included."""
    return [
        v
        for result in doc.get("Results") or []
        for v in result.get("Vulnerabilities") or []
        if v.get("Severity", "") in SEVERITIES and v.get("FixedVersion", "")
    ]


def uncompared(doc: dict) -> int:
    return len(
        {
            (v.get("VulnerabilityID"), v.get("PkgName"), v.get("InstalledVersion"))
            for v in reportable(doc)
            if UNCOMPARABLE.match(v.get("InstalledVersion", ""))
        }
    )


def parse_trivy(doc: dict) -> list[Finding]:
    seen: dict[tuple[str, str, str], Finding] = {}
    for v in reportable(doc):
        if UNCOMPARABLE.match(v.get("InstalledVersion", "")):
            continue
        f = Finding(
            id=v.get("VulnerabilityID", "?"),
            severity=v["Severity"],
            package=v.get("PkgName", "?"),
            installed=v.get("InstalledVersion", ""),
            fixed=v["FixedVersion"],
            title=" ".join((v.get("Title") or "").split()),
            url=v.get("PrimaryURL", ""),
        )
        seen.setdefault((f.id, f.package, f.installed), f)
    return sorted(seen.values(), key=lambda f: (SEVERITIES.index(f.severity), f.package, f.id))


def vex_reasons(doc: dict) -> dict[tuple[str, str], str]:
    """(vulnerability, sha256:digest) -> impact statement, from the document
    check_vex.py --emit wrote, so an issue can quote why."""
    out: dict[tuple[str, str], str] = {}
    for st in doc.get("statements") or []:
        name = (st.get("vulnerability") or {}).get("name", "")
        reason = " ".join(str(st.get("impact_statement") or "").split())
        for p in st.get("products") or []:
            m = re.search(r"@sha256%3A([0-9a-f]{64})", p.get("@id", ""))
            if name and m:
                out[(name, f"sha256:{m.group(1)}")] = reason
    return out


def parse_waived(doc: dict, digest: str, reasons: dict[tuple[str, str], str]) -> list[Waived]:
    """The fixable HIGH and CRITICAL findings trivy matched to a not_affected
    VEX statement, from --show-suppressed's ExperimentalModifiedFindings."""
    seen: dict[tuple[str, str, str], Waived] = {}
    for result in doc.get("Results") or []:
        for m in result.get("ExperimentalModifiedFindings") or []:
            v = m.get("Finding") or {}
            if m.get("Type", "vulnerability") != "vulnerability" or m.get("Status") != "not_affected":
                continue
            if v.get("Severity", "") not in SEVERITIES or not v.get("FixedVersion", ""):
                continue
            f = Finding(
                id=v.get("VulnerabilityID", "?"),
                severity=v["Severity"],
                package=v.get("PkgName", "?"),
                installed=v.get("InstalledVersion", ""),
                fixed=v["FixedVersion"],
                title=" ".join((v.get("Title") or "").split()),
                url=v.get("PrimaryURL", ""),
            )
            w = Waived(f, str(m.get("Statement") or ""), reasons.get((f.id, digest), ""))
            seen.setdefault((f.id, f.package, f.installed), w)
    return sorted(seen.values(), key=lambda w: (SEVERITIES.index(w.finding.severity), w.finding.package, w.finding.id))


def load(directory: pathlib.Path) -> list[Image]:
    index = directory / "images.tsv"
    if not index.is_file():
        sys.exit(f"{RED}error:{OFF} no {index}; run scripts/scan-images.sh first")
    vex = directory / "vex.openvex.json"
    reasons = vex_reasons(json.loads(vex.read_text(encoding="utf-8"))) if vex.is_file() else {}
    images = []
    for line in index.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        n, ref, stacks = line.split("\t")
        report, err = directory / f"{n}.json", directory / f"{n}.err"
        image = Image(ref=ref, stacks=stacks.split(","), findings=None)
        if report.is_file():
            doc = json.loads(report.read_text(encoding="utf-8"))
            image.findings, image.uncompared = parse_trivy(doc), uncompared(doc)
            image.waived = parse_waived(doc, image.digest, reasons)
        else:
            lines = err.read_text(encoding="utf-8").strip().splitlines() if err.is_file() else []
            image.error = lines[-1] if lines else "no report written"
        images.append(image)
    return images


def index_complete(directory: pathlib.Path) -> bool:
    """Whether scan-images.sh finished its index: images.complete holds the row
    count, written after the last image. A run that stopped short (a full disk,
    a killed job) leaves an images.tsv that only looks like the whole list."""
    marker = directory / "images.complete"
    if not marker.is_file():
        return False
    rows = [line for line in (directory / "images.tsv").read_text(encoding="utf-8").splitlines() if line.strip()]
    return marker.read_text(encoding="utf-8").strip() == str(len(rows))


def by_repository(images: list[Image]) -> dict[str, list[Image]]:
    out: dict[str, list[Image]] = {}
    for i in sorted(images, key=lambda i: (i.repo, i.name)):
        out.setdefault(i.repo, []).append(i)
    return out


def status(image: Image) -> str:
    if image.findings is None:
        return "scan error"
    return "fixable" if image.findings else "clean"


def cell(text: str) -> str:
    return text.replace("|", "\\|").replace("\n", " ")


def findings_table(findings: list[Finding], limit: int | None = None) -> list[str]:
    rows = ["| Severity | ID | Package | Installed | Fixed in |", "|---|---|---|---|---|"]
    shown = findings if limit is None else findings[:limit]
    for f in shown:
        ident = f"[{f.id}]({f.url})" if f.url else f.id
        rows.append(f"| {f.severity} | {ident} | {cell(f.package)} | {cell(f.installed)} | {cell(f.fixed)} |")
    if limit is not None and len(findings) > limit:
        rows.append(f"\n…and {len(findings) - limit} more.")
    return rows


def waived_table(waived: list[Waived]) -> list[str]:
    rows = ["| Severity | ID | Package | Installed | Justification | Reason |", "|---|---|---|---|---|---|"]
    for w in waived:
        f = w.finding
        ident = f"[{f.id}]({f.url})" if f.url else f.id
        rows.append(
            f"| {f.severity} | {ident} | {cell(f.package)} | {cell(f.installed)} | "
            f"{cell(w.justification)} | {cell(w.reason)} |"
        )
    return rows


def summary(images: list[Image]) -> str:
    ordered = sorted(images, key=lambda i: (i.repo, i.name))
    fixable = [i for i in ordered if status(i) == "fixable"]
    errors = [i for i in ordered if status(i) == "scan error"]
    out = [
        "## Fixable HIGH and CRITICAL CVEs in pinned images",
        "",
        (
            f"{len(images)} image(s) scanned: {len(fixable)} with fixable findings, "
            f"{len(errors)} scan error(s), {len(images) - len(fixable) - len(errors)} clean."
        ),
        "",
        "| Image | Stacks | Critical | High | Status |",
        "|---|---|---:|---:|---|",
    ]
    for i in ordered:
        st = status(i)
        crit = "–" if i.findings is None else str(i.count("CRITICAL"))
        high = "–" if i.findings is None else str(i.count("HIGH"))
        mark = {"fixable": "⚠️ fixable", "scan error": "❌ scan error", "clean": "✅ clean"}[st]
        out.append(f"| `{i.name}` | {', '.join(i.stacks)} | {crit} | {high} | {mark} |")
    dropped = [i for i in ordered if i.uncompared]
    if dropped:
        out += ["", "Not compared, because the installed version is a Go main module's `+dirty` VCS stamp (#985):", ""]
        out += [f"- `{i.name}`: {i.uncompared} finding(s)" for i in dropped]
    covered = [i for i in ordered if i.waived]
    if covered:
        out += ["", "Not affected, by a VEX statement in `vex/` (ADR-0186), so not counted above:", ""]
        for i in covered:
            out += [
                "",
                "<details>",
                f"<summary><code>{i.name}</code>: {', '.join(w.finding.id for w in i.waived)}</summary>",
                "",
                *waived_table(i.waived),
                "",
                "</details>",
            ]
    for i in errors:
        out += ["", f"### ❌ `{i.name}`", "", "```", i.error, "```"]
    for i in fixable:
        out += [
            "",
            "<details>",
            (f"<summary><code>{i.name}</code>: {i.count('CRITICAL')} critical, {i.count('HIGH')} high</summary>"),
            "",
        ]
        out += findings_table(i.findings or [], SUMMARY_ROWS_PER_IMAGE)
        out += ["", "</details>"]
    return "\n".join(out) + "\n"


def run_url() -> str:
    server = os.environ.get("GITHUB_SERVER_URL", "https://github.com")
    run = os.environ.get("GITHUB_RUN_ID")
    return f"{server}/{repo_name()}/actions/runs/{run}" if run else ""


def repo_name() -> str:
    return os.environ.get("GITHUB_REPOSITORY", "Gerrrt/HomeLab")


def unscanned(images: list[Image], carried: dict[str, set[str]]) -> set[str]:
    """The repositories this run cannot give a full count for."""
    return set(carried) | {i.repo for i in images if i.findings is None}


def issue_title(images: list[Image], carried: dict[str, set[str]]) -> str:
    listed = [i for i in images if i.findings and i.repo not in carried]
    crit = sum(i.count("CRITICAL") for i in listed)
    high = sum(i.count("HIGH") for i in listed)
    repos = {i.repo for i in listed} | set(carried)
    counts = f"{crit} critical, {high} high"
    if missing := unscanned(images, carried):
        counts = f"at least {counts}; {len(missing)} not fully scanned"
    return f"Fixable CVEs in {len(repos)} pinned image(s) ({counts})"


def fingerprint(ids: set[str]) -> str:
    """Stands in the record for a list of IDs too long to keep: it still tells
    a changed list from an unchanged one. No finding ID starts with `=`."""
    return f"={len(ids)}:{hashlib.sha256(chr(10).join(sorted(ids)).encode('utf-8')).hexdigest()[:16]}"


def fingerprinted(ids: set[str]) -> str:
    """The fingerprint a recorded list was cut to, or "" if it has its IDs."""
    return next((i for i in ids if i.startswith("=")), "")


def encode_seen(seen: dict[str, set[str]]) -> str:
    kept = dict(seen)
    longest = sorted((r for r in kept if not fingerprinted(kept[r])), key=lambda r: (-len(kept[r]), r))
    while True:
        raw = json.dumps({r: sorted(ids) for r, ids in sorted(kept.items())}, separators=(",", ":")).encode("utf-8")
        marker = f"<!-- cve-scan-seen: {base64.b64encode(zlib.compress(raw, 9)).decode('ascii')} -->"
        if len(marker) <= RECORD_LIMIT or not longest:
            return marker
        repo = longest.pop(0)
        kept[repo] = {fingerprint(kept[repo])}


def previous_seen(body: str) -> dict[str, set[str]] | None:
    """Each repository's finding IDs as the last scan recorded them, or None if
    the body has no marker that reads."""
    m = SEEN_MARKER.search(body)
    if not m:
        return None
    try:
        doc = json.loads(zlib.decompress(base64.b64decode(m.group(1), validate=True)))
        return {repo: set(ids) for repo, ids in doc.items()}
    except (ValueError, zlib.error, AttributeError, TypeError):
        return None


def legacy_ids(body: str) -> set[str]:
    """The finding IDs a per-repository issue recorded (before ADR-0242)."""
    m = IDS_MARKER.search(body)
    if m:
        try:
            raw = zlib.decompress(base64.b64decode(m.group(1), validate=True)).decode("utf-8")
            return set(filter(None, raw.split("\n")))
        except (ValueError, zlib.error, UnicodeDecodeError):
            pass
    return set(FINDING_ID.findall(body))


def uncompared_note(images: list[Image]) -> str:
    """Said wherever the scan's verdict reaches a person, so a dropped finding
    is never silent: the rule trusts a version shape, not provenance."""
    n = sum(i.uncompared for i in images)
    return (
        f" {n} finding(s) against a Go main module's `+dirty` VCS version were not compared;"
        " see WHAT IS NOT REPORTED in `scripts/cve_report.py`."
        if n
        else ""
    )


def waived_note(images: list[Image]) -> str:
    """Said wherever the scan's verdict reaches a person, like uncompared_note:
    a finding a VEX statement answers is listed, never silent."""
    ids = sorted({w.finding.id for i in images for w in i.waived})
    if not ids:
        return ""
    return f" Not affected by a VEX statement in `vex/` (ADR-0186): {shorten(ids, 20)}."


def shorten(ids: list[str], limit: int | None) -> str:
    if limit is None:
        return ", ".join(ids)
    return ", ".join(ids[:limit]) + (f" and {len(ids) - limit} more" if len(ids) > limit else "")


def shared_table(images: list[Image]) -> list[str]:
    """The findings several repositories carry: one upstream fix each."""
    found: dict[str, list[tuple[str, Finding]]] = {}
    for i in images:
        for f in i.findings or []:
            found.setdefault(f.id, []).append((i.repo, f))
    shared = [(len({repo for repo, _ in hits}), ident, hits) for ident, hits in found.items()]
    shared = sorted((row for row in shared if row[0] >= SHARED_BY), key=lambda row: (-row[0], row[1]))
    if not shared:
        return []
    out = [
        "",
        "### Shared by several images",
        "",
        "| ID | Packages | Images |",
        "|---|---|---:|",
    ]
    for n, ident, hits in shared[:SHARED_ROWS]:
        url = hits[0][1].url
        packages = sorted({f.package for _, f in hits})
        out.append(f"| {f'[{ident}]({url})' if url else ident} | {cell(shorten(packages, 4))} | {n} |")
    if len(shared) > SHARED_ROWS:
        out.append(f"\n…and {len(shared) - SHARED_ROWS} more.")
    return out


def issue_body(images: list[Image], seen: dict[str, set[str]], carried: dict[str, set[str]], url: str) -> str:
    """`carried` is the repositories this run has no verdict on, with what the
    last scan recorded for them."""
    fixable = [i for i in sorted(images, key=lambda i: (i.repo, i.name)) if i.findings and i.repo not in carried]
    head = [
        TRACKER_MARKER,
        encode_seen(seen),
        (
            "The weekly CVE scan found fixable HIGH or CRITICAL vulnerabilities in these pinned images. "
            "This body is rewritten by every scan. An image leaves it when a scan finds the pinned digest "
            "clean, and the issue closes itself when none is left (ADR-0242)."
        ),
        "",
        (
            "The fix is normally the Dependabot bump for the image. Where upstream has not released one, "
            "the fixed versions say what to wait for. Every finding is in the run's job summary."
        ),
    ]
    rows = [f"| `{i.name}` | {', '.join(i.stacks)} | {i.count('CRITICAL')} | {i.count('HIGH')} |" for i in fixable]
    missing = sorted(unscanned(images, carried))
    covered = [i for i in sorted(images, key=lambda i: i.name) if i.waived]
    shared = shared_table(fixable)
    note = uncompared_note(images).strip()
    foot = ["", note] if note else []
    foot += ["", "---", "Written by `.github/workflows/cve-scan.yml`" + (f" in [this run]({url})." if url else ".")]

    def last_record(repo: str, ids: int | None) -> str:
        kept = carried.get(repo, set())
        if cut := fingerprinted(kept):
            return f"{cut[1:].split(':')[0]} finding ID(s), too many for the record to name"
        return f"{len(kept)} finding ID(s): {shorten(sorted(kept), ids)}" if kept else "no earlier record"

    def capped(lines: list[str], limit: int | None) -> list[str]:
        more = len(lines) - limit if limit is not None else 0
        return [*lines[:limit], "", f"…and {more} more."] if more > 0 else lines

    def render(table: int | None, ids: int | None, images_shown: int | None) -> str:
        out = [*head, "", "| Image | Stacks | Critical | High |", "|---|---|---:|---:|", *capped(rows, images_shown)]
        if missing:
            out += ["", "Not fully scanned this time, so not in the counts. What the last scan recorded:", ""]
            out += capped([f"- `{repo}`: {last_record(repo, ids)}" for repo in missing], images_shown)
        out += shared
        if table != 0:
            out += ["", "### By image"]
            for i in fixable:
                out += ["", "<details>", f"<summary><code>{i.name}</code></summary>", "", f"Digest: `{i.digest}`.", ""]
                out += [*findings_table(i.findings or [], table), "", "</details>"]
        if covered:
            out += [
                "",
                "### Not affected (VEX)",
                "",
                "The reasons are in `vex/` and in the job summary (ADR-0186).",
                "",
            ]
            lines = [f"- `{i.name}`: {shorten(sorted({w.finding.id for w in i.waived}), ids)}" for i in covered]
            out += capped(lines, images_shown)
        return "\n".join(out + foot)

    # Too long for an issue: drop rows from the bottom of every image's table,
    # then the tables, then finding IDs, and at last images. A body over the
    # limit would make `gh issue create/edit` fail. encode_seen() bounds the
    # record itself, so the last step fits for a thousand repositories.
    steps: list[tuple[int | None, int | None, int | None]] = [(n, None, None) for n in (None, 100, 50, 25, 12, 6, 3, 0)]
    steps += [(0, 20, None), (0, 3, None), (0, 3, 100), (0, 3, 25)]
    body = ""
    for step in steps:
        body = render(*step)
        if len(body) <= BODY_LIMIT:
            break
    return body


def plan(images: list[Image], existing: list[dict], complete: bool = True) -> tuple[list[Action], list[str]]:
    """What to do to the issues, and the warnings to print. Pure, so the
    self-test can hold it to the table in the module docstring.

    `complete` is index_complete(): without it, a repository that is not in the
    index keeps its last record rather than leaving as no longer pinned."""
    tracker = next((i for i in existing if TRACKER_MARKER in (i.get("body") or "")), None)
    legacy: dict[int, tuple[str, str]] = {}
    for issue in existing:
        m = MARKER.search(issue.get("body") or "")
        if m and issue is not tracker:
            legacy[issue["number"]] = (m.group(1), issue["body"])

    warnings: list[str] = []
    before: dict[str, set[str]] = {}
    for repo, body in legacy.values():
        before.setdefault(repo, set()).update(legacy_ids(body))
    if tracker:
        recorded = previous_seen(tracker["body"])
        if recorded is None:
            warnings.append(f"#{tracker['number']}: its record of the last scan cannot be read; announcing everything")
        before.update(recorded or {})

    repos = by_repository(images)
    current: dict[str, set[str]] = {}
    carried: dict[str, set[str]] = {}
    for repo, imgs in repos.items():
        ids = {f.id for i in imgs for f in i.findings or []}
        if any(i.findings is None for i in imgs):
            warnings.append(f"{repo}: a tag failed to scan; its last record is kept")
            if before.get(repo):
                carried[repo] = before[repo]
                continue
        if ids:
            current[repo] = ids
    for repo in sorted(before.keys() - repos.keys()):
        if not complete:
            warnings.append(f"{repo}: not in the scan's index, which is incomplete; its last record is kept")
            carried[repo] = before[repo]
    seen = {**current, **carried}

    lines = []
    for repo, ids in sorted(current.items()):
        was = before.get(repo, set())
        if cut := fingerprinted(was):
            if cut != fingerprint(ids):
                lines.append(
                    f"- Changed in `{repo}`: {len(ids)} finding ID(s), {cut[1:].split(':')[0]} last time. "
                    "The list was too long to record, so which are new is not known."
                )
        elif new := sorted(ids - was):
            lines.append(f"- New in `{repo}`: {shorten(new, COMMENT_IDS)}.")
    for repo in sorted(before.keys() - seen.keys()):
        imgs = repos.get(repo)
        if imgs is None:
            lines.append(f"- `{repo}` is no longer pinned in any stack's compose.yaml.")
        elif all(i.findings is not None for i in imgs):
            clean = ", ".join(f"`{i.name}`" for i in imgs)
            lines.append(f"- Clean: {clean}.{waived_note(imgs)}{uncompared_note(imgs)}")
    url = run_url()
    tail = f"\n\n[Scan]({url})" if url else ""
    comment = "\n".join(lines) + tail if lines else ""

    actions: list[Action] = []
    if seen:
        title, body = issue_title(images, carried), issue_body(images, seen, carried, url)
        if tracker:
            actions.append(Action("edit", tracker["number"], title, body, comment))
        else:
            actions.append(Action("create", None, title, body))
    elif tracker and not any(i.findings is None for i in images):
        actions.append(
            Action("close", tracker["number"], comment="No pinned image has a fixable finding.\n\n" + comment)
        )
    for number, (repo, _) in sorted(legacy.items()):
        if repo in seen:
            text = f"Now a row in {TRACKER}, which tracks every pinned image in one issue (ADR-0242)."
        elif repo not in repos:
            text = f"`{repo}` is no longer pinned in any stack's compose.yaml.{tail}"
        elif any(i.findings is None for i in repos[repo]):
            continue
        else:
            imgs = repos[repo]
            text = f"Clean: no fixable HIGH or CRITICAL findings.{waived_note(imgs)}{uncompared_note(imgs)}{tail}"
        actions.append(Action("close", number, comment=text))
    return actions, warnings


def gh(*args: str, stdin: str | None = None) -> str:
    proc = subprocess.run(["gh", *args], input=stdin, text=True, capture_output=True, check=False)
    if proc.returncode != 0:
        sys.exit(f"{RED}error:{OFF} gh {' '.join(args[:2])} failed: {proc.stderr.strip()}")
    return proc.stdout


def sync(images: list[Image], dry_run: bool, complete: bool = True) -> int:
    repo = repo_name()
    # Every open `security` issue, matched on the marker here rather than by
    # GitHub search: the marker is an HTML comment, and whether search indexes
    # one is not something to depend on.
    fields = ["--state", "open", "--label", "security", "--limit", "1000", "--json", "number,title,body"]
    actions, warnings = plan(images, json.loads(gh("issue", "list", "-R", repo, *fields)), complete)
    for w in warnings:
        print(f"{YELLOW}warning:{OFF} {w}", file=sys.stderr)
    tracker = next((a.number for a in actions if a.kind == "edit"), None)
    for a in actions:
        print(f"{a.kind:6} {f'#{a.number}' if a.number else 'new':6} {a.title}".rstrip())
        if dry_run:
            continue
        # GitHub's secondary rate limit is on content creation per minute, not
        # on the token's hourly budget; the move to one issue closes dozens.
        time.sleep(PACE_SECONDS)
        comment = a.comment.replace(TRACKER, f"#{tracker}")
        if a.kind == "create":
            url = gh(
                *("issue", "create", "-R", repo, "--title", a.title, "--body-file", "-", "--label", "security"),
                stdin=a.body,
            )
            tracker = int(url.strip().rsplit("/", 1)[-1])
        elif a.kind == "edit":
            gh("issue", "edit", str(a.number), "-R", repo, "--title", a.title, "--body-file", "-", stdin=a.body)
            if comment:
                gh("issue", "comment", str(a.number), "-R", repo, "--body-file", "-", stdin=comment)
        else:
            gh("issue", "close", str(a.number), "-R", repo, "--comment", comment)
    if not actions:
        print(f"{GREEN}no issue changes{OFF}")
    return 0


def self_test() -> int:
    failures = []
    # In CI the run's own link would be added to every comment compared below.
    os.environ.pop("GITHUB_RUN_ID", None)

    def check(name: str, cond: bool) -> None:
        print(f"{GREEN}PASS{OFF} {name}" if cond else f"{RED}FAIL{OFF} {name}")
        if not cond:
            failures.append(name)

    for ref, want in [
        ("caddy:2.11.4@sha256:ab", "caddy"),
        ("ghcr.io/immich-app/immich-server:v3.2.4@sha256:ab", "ghcr.io/immich-app/immich-server"),
        ("registry:5000/foo", "registry:5000/foo"),
        ("registry:5000/foo:1@sha256:ab", "registry:5000/foo"),
        ("lscr.io/linuxserver/speedtest-tracker:1.15.0", "lscr.io/linuxserver/speedtest-tracker"),
    ]:
        check(f"repo_of({ref})", repo_of(ref) == want)

    doc = {
        "Results": [
            {
                "Vulnerabilities": [
                    {
                        "VulnerabilityID": "CVE-2026-0001",
                        "Severity": "CRITICAL",
                        "PkgName": "openssl",
                        "InstalledVersion": "3.0.1",
                        "FixedVersion": "3.0.2",
                    },
                    {
                        "VulnerabilityID": "CVE-2026-0002",
                        "Severity": "HIGH",
                        "PkgName": "zlib",
                        "InstalledVersion": "1.2",
                        "FixedVersion": "1.3",
                    },
                    {
                        "VulnerabilityID": "CVE-2026-0003",
                        "Severity": "HIGH",
                        "PkgName": "glibc",
                        "InstalledVersion": "2.3",
                        "FixedVersion": "",
                    },
                    {
                        "VulnerabilityID": "CVE-2026-0004",
                        "Severity": "MEDIUM",
                        "PkgName": "bash",
                        "InstalledVersion": "5",
                        "FixedVersion": "5.1",
                    },
                ]
            },
            # The same finding in a second target is one finding.
            {
                "Vulnerabilities": [
                    {
                        "VulnerabilityID": "CVE-2026-0001",
                        "Severity": "CRITICAL",
                        "PkgName": "openssl",
                        "InstalledVersion": "3.0.1",
                        "FixedVersion": "3.0.2",
                    },
                ]
            },
            {"Vulnerabilities": None},
        ]
    }
    parsed = parse_trivy(doc)
    check(
        "parse: unfixed and MEDIUM dropped, duplicates merged",
        [f.id for f in parsed] == ["CVE-2026-0001", "CVE-2026-0002"],
    )
    check("parse: CRITICAL sorts first", parsed[0].severity == "CRITICAL")

    # #985: velociraptor-server's own module, as trivy reported it, beside a
    # dependency on a plain pseudo-version that must still be reported.
    go = {
        "Results": [
            {
                "Vulnerabilities": [
                    {
                        "VulnerabilityID": "CVE-2023-0242",
                        "Severity": "HIGH",
                        "PkgName": "www.velocidex.com/golang/velociraptor",
                        "InstalledVersion": "v0.0.0-20261004095043-7d287b0b988b+dirty",
                        "FixedVersion": "0.6.7-5",
                    },
                    {
                        "VulnerabilityID": "CVE-2026-0005",
                        "Severity": "HIGH",
                        "PkgName": "golang.org/x/crypto",
                        "InstalledVersion": "v0.0.0-20240101000000-abcdef123456",
                        "FixedVersion": "0.31.0",
                    },
                    {
                        "VulnerabilityID": "CVE-2026-0006",
                        "Severity": "HIGH",
                        "PkgName": "www.velocidex.com/golang/velociraptor",
                        "InstalledVersion": "v0.0.0-20261004095043-7d287b0b988b+dirty",
                        "FixedVersion": "",
                    },
                ]
            }
        ]
    }
    check("parse: a +dirty main-module version is not compared", [f.id for f in parse_trivy(go)] == ["CVE-2026-0005"])
    check("parse: a dependency's plain pseudo-version still is", parse_trivy(go)[0].package == "golang.org/x/crypto")
    check("uncompared counts the fixable +dirty finding only", uncompared(go) == 1)
    twin = dict(go["Results"][0]["Vulnerabilities"][0], InstalledVersion="v0.0.0-20250101000000-0123456789ab+dirty")
    two = {"Results": [*go["Results"], {"Vulnerabilities": [twin]}]}
    check("uncompared counts two dirty builds of one module twice", uncompared(two) == 2)
    velo = Image("ghcr.io/velocidex/velociraptor-server:0.77.3@sha256:ff", ["soc"], parse_trivy(go), "", 1)
    check("summary names what was not compared", "`ghcr.io/velocidex/velociraptor-server:0.77.3`: 1" in summary([velo]))
    check("the issue body counts what was not compared", "1 finding(s)" in issue_body([velo], {}, {}, ""))
    dropped_only = Image(velo.ref, ["soc"], [], "", 1)
    old = {"number": 985, "body": f"<!-- cve-scan: {velo.repo} -->\nCVE-2023-0242"}
    closed, _ = plan([dropped_only], [old])
    check(
        "a close that dropped findings says so",
        [a.kind for a in closed] == ["close"] and "1 finding(s)" in closed[0].comment,
    )
    check(
        "summary says nothing when nothing was dropped",
        "+dirty" not in summary([Image("caddy:2@sha256:aa", ["lab"], [])]),
    )

    vuln = parse_trivy(doc)
    both_ids = {"CVE-2026-0001", "CVE-2026-0002"}

    def tracker(seen: dict[str, set[str]], number: int = 1) -> dict:
        return {"number": number, "body": issue_body([], seen, {}, "")}

    images = [
        Image("postgres:18.6@sha256:aa", ["sensitive"], vuln),
        Image("postgres:17.11@sha256:bb", ["wiki"], []),
        Image("caddy:2.11.4@sha256:cc", ["lab", "observability"], []),
        Image("vaultwarden/server:1@sha256:dd", ["sensitive"], None, "timeout"),
        Image("python:3.6-slim@sha256:ee", ["test"], vuln),
    ]
    last = tracker(
        {
            "postgres": {"CVE-2026-0001"},
            "caddy": {"CVE-2026-0008"},
            "vaultwarden/server": {"CVE-2026-0009"},
            "gone/image": {"CVE-2026-0010"},
        }
    )
    unrelated = {"number": 14, "body": "an unrelated security issue"}
    actions, warnings = plan(images, [unrelated, last])
    check("one issue, edited, and nothing else touched", [(a.kind, a.number) for a in actions] == [("edit", 1)])
    edit = actions[0]
    check(
        "title counts repositories and findings, and says the count is short",
        edit.title == "Fixable CVEs in 3 pinned image(s) (at least 2 critical, 2 high; 1 not fully scanned)",
    )
    check("title: every image scanned, a plain count", issue_title(images[:1], {}).endswith("(1 critical, 1 high)"))
    check("postgres: the comment names only the new finding", "New in `postgres`: CVE-2026-0002." in edit.comment)
    check("python: a new image is announced", "New in `python`: CVE-2026-0001, CVE-2026-0002." in edit.comment)
    check("caddy: the comment says it is clean", "- Clean: `caddy:2.11.4`." in edit.comment)
    check("gone/image: the comment says it is not pinned", "`gone/image` is no longer pinned" in edit.comment)
    check(
        "postgres: only the fixable tag is listed", "postgres:18.6" in edit.body and "postgres:17.11" not in edit.body
    )
    check("the row names the stack", "| `postgres:18.6` | sensitive | 1 | 1 |" in edit.body)
    check(
        "vaultwarden: a scan error still names its findings",
        "- `vaultwarden/server`: 1 finding ID(s): CVE-2026-0009" in edit.body,
    )
    check("vaultwarden: and is neither clean nor new", "vaultwarden" not in edit.comment)
    check("vaultwarden: and says so", any("vaultwarden/server" in w for w in warnings))
    check(
        "the body records what the next scan compares with",
        previous_seen(edit.body) == {"postgres": both_ids, "python": both_ids, "vaultwarden/server": {"CVE-2026-0009"}},
    )
    short, short_warnings = plan(images, [last], complete=False)
    check("gone/image: an incomplete index keeps its record", "gone/image" in (previous_seen(short[0].body) or {}))
    check("gone/image: and is not called unpinned", "no longer pinned" not in short[0].comment)
    check("gone/image: and says so", any("gone/image" in w and "incomplete" in w for w in short_warnings))
    check("an incomplete index still drops a clean image", "caddy" not in (previous_seen(short[0].body) or {}))

    again, _ = plan(images, [{"number": 1, "body": edit.body}])
    check("the same picture twice: edited, no comment", again[0].kind == "edit" and again[0].comment == "")
    os.environ["GITHUB_RUN_ID"] = "55"
    linked, _ = plan(images, [last])
    still, _ = plan(images, [{"number": 1, "body": edit.body}])
    del os.environ["GITHUB_RUN_ID"]
    check(
        "in a workflow run, the comment and the body link to it",
        all("/runs/55)" in t for t in (linked[0].comment, linked[0].body)),
    )
    check("and the link alone is not a comment", still[0].comment == "")
    made, _ = plan(images, [])
    check("no issue open: created, no comment", [(a.kind, a.comment) for a in made] == [("create", "")])
    clean = [Image("caddy:2@sha256:cc", ["lab"], [])]
    closed, _ = plan(clean, [last])
    check("nothing fixable left: closed", [(a.kind, a.number) for a in closed] == [("close", 1)])
    check("nothing fixable and no issue: nothing to do", plan(clean, [unrelated]) == ([], []))
    failed = [Image("new/app:1@sha256:dd", ["lab"], None, "timeout")]
    check("a failed scan with no record does not close the issue", plan(failed, [tracker({})])[0] == [])
    half = [Image("new/app:1@sha256:dd", ["lab"], None, "timeout"), Image("new/app:2@sha256:de", ["lab"], vuln)]
    (first,), _ = plan(half, [])
    check("a failed tag with no record does not hide its sibling", previous_seen(first.body) == {"new/app": both_ids})
    check("a failed tag with no record is still named", "- `new/app`: no earlier record" in first.body)
    check("and its sibling's count is called short", "at least 1 critical" in first.title)
    actions, warnings = plan(images, [{"number": 1, "body": f"{TRACKER_MARKER}\n<!-- cve-scan-seen: !!! -->"}])
    check("an unreadable record announces everything", "New in `postgres`: CVE-2026-0001" in actions[0].comment)
    check("and is warned about", any("cannot be read" in w for w in warnings))

    # The move from one issue per repository (ADR-0242).
    packed = base64.b64encode(zlib.compress(b"CVE-2026-0001\nCVE-2026-0002", 9)).decode("ascii")
    old = [
        {"number": 10, "body": f"<!-- cve-scan: postgres -->\n<!-- cve-scan-ids: {packed} -->"},
        {"number": 11, "body": "<!-- cve-scan: caddy -->\nCVE-2026-0008"},
        {"number": 12, "body": "<!-- cve-scan: vaultwarden/server -->\n<!-- cve-scan-ids: !!! --> CVE-2026-0009"},
        {"number": 13, "body": "<!-- cve-scan: gone/image -->\nCVE-2026-0010"},
        unrelated,
    ]
    actions, _ = plan(images, old)
    check(
        "the move: one created, the old ones closed after it",
        [(a.kind, a.number) for a in actions]
        == [("create", None), ("close", 10), ("close", 11), ("close", 12), ("close", 13)],
    )
    by = {a.number: a.comment for a in actions}
    check("the move: a repository still listed points at the new issue", TRACKER in by[10] and TRACKER in by[12])
    check("the move: a clean one says clean", by[11].startswith("Clean"))
    check("the move: an unpinned one says so", "no longer pinned" in by[13])
    check(
        "the move: a failed scan keeps the old record", "vaultwarden/server" in (previous_seen(actions[0].body) or {})
    )
    actions, _ = plan([images[0]], [old[0], tracker({"caddy": {"CVE-2026-0008"}})])
    check("the move: what an old issue recorded is not new", "New in" not in actions[0].comment)

    shared = [Image(f"img{n}:1@sha256:aa", ["lab"], vuln[:1] if n else vuln) for n in range(SHARED_BY)]
    text = "\n".join(shared_table(shared))
    check("shared: a finding in enough repositories is listed", f"| CVE-2026-0001 | openssl | {SHARED_BY} |" in text)
    check("shared: a finding in one is not", "CVE-2026-0002" not in text)
    check("shared: two tags of one repository are one", shared_table([images[0]] * SHARED_BY) == [])

    many = [
        Finding(f"CVE-2026-{n:05}", "HIGH", "pkg" * 30, "1" * 40, "2" * 40, "", "https://x/" + "y" * 60)
        for n in range(2000)
    ]
    big = [Image("big:1@sha256:aa", ["lab"], many)]
    (made,), _ = plan(big, [])
    check("an oversized body is cut under the issue limit", len(made.body) <= BODY_LIMIT and "more." in made.body)
    check("the cut body still records every finding ID", previous_seen(made.body) == {"big": {f.id for f in many}})
    again, _ = plan(big, [{"number": 20, "body": made.body}])
    check("an unchanged oversized report announces nothing new", again[0].comment == "")
    wide = [Image(f"img{n:03}:1@sha256:aa", ["lab"], many[:3]) for n in range(300, 0, -1)]
    (made,), _ = plan(wide, [])
    check("a body too long even at three rows an image drops the tables", len(made.body) <= BODY_LIMIT)
    check("and keeps a row per image, in name order", made.body.index("`img001:1`") < made.body.index("`img300:1`"))

    # 50 repositories with 500 findings of their own: the record alone is over
    # GitHub's limit unless its longest lists are cut to fingerprints.
    def crowd(repos: int, each: int) -> list[Image]:
        ids = (f"CVE-2026-{hashlib.sha256(str(n).encode()).hexdigest()[:12]}" for n in range(repos * each))
        return [
            Image(
                f"img{r:04}:1@sha256:aa",
                ["lab"],
                [Finding(next(ids), "HIGH", "p", "1", "2", "", "") for _ in range(each)],
            )
            for r in range(repos)
        ]

    packed_full = crowd(50, 500)
    (made,), _ = plan(packed_full, [])
    kept = previous_seen(made.body) or {}
    check("a record too long is cut, and the whole body fits", len(made.body) <= BODY_LIMIT)
    check("the cut record still has every repository", len(kept) == 50 and any(map(fingerprinted, kept.values())))
    again, _ = plan(packed_full, [{"number": 22, "body": made.body}])
    check("an unchanged report against a cut record announces nothing", again[0].comment == "")
    cut = next(i for i in packed_full if fingerprinted(kept[i.repo]))
    cut.findings = [*(cut.findings or []), vuln[0]]
    again, _ = plan(packed_full, [{"number": 22, "body": made.body}])
    check(
        "a changed one names only its repository",
        again[0].comment.startswith(f"- Changed in `{cut.repo}`: 501 finding ID(s), 500 last time.")
        and again[0].comment.count("\n- ") == 0,
    )
    cut.findings = None
    again, _ = plan(packed_full, [{"number": 22, "body": made.body}])
    check("a failed scan keeps a cut record", (previous_seen(again[0].body) or {})[cut.repo] == kept[cut.repo])
    check("and gives its count", f"- `{cut.repo}`: 500 finding ID(s), too many" in again[0].body)
    (made,), _ = plan([dataclasses.replace(i, stacks=["stack"] * 10) for i in crowd(1000, 1)], [])
    check("a row per image that does not fit is cut too", len(made.body) <= BODY_LIMIT and "more." in made.body)

    go = [
        Finding("GO-2026-1234", "HIGH", "stdlib", "1.22.0", "1.22.5", "", ""),
        Finding("ALAS2023-2026-999", "HIGH", "curl", "8.1", "8.2", "", ""),
    ]
    (made,), _ = plan([Image("go:1@sha256:aa", ["lab"], go)], [])
    more = [*go, Finding("GO-2026-9999", "HIGH", "x", "1", "2", "", "")]
    actions, _ = plan([Image("go:1@sha256:aa", ["lab"], more)], [{"number": 21, "body": made.body}])
    check("only the new non-CVE ID is announced", actions[0].comment == "- New in `go`: GO-2026-9999.")

    # ADR-0186: trivy --show-suppressed, as it reported a statement in vex/
    # against adguardhome, with a statement it ignored for being affected.
    dig = "sha256:" + "f0" * 32
    covered = {
        "Results": [
            {
                "Vulnerabilities": None,
                "ExperimentalModifiedFindings": [
                    {
                        "Type": "vulnerability",
                        "Status": "not_affected",
                        "Statement": "vulnerable_code_not_present",
                        "Source": "/in/vex.openvex.json",
                        "Finding": {
                            "VulnerabilityID": "CVE-2026-140044",
                            "PkgName": "busybox",
                            "InstalledVersion": "1.37.0-r30",
                            "FixedVersion": "1.37.0-r31",
                            "Severity": "HIGH",
                            "PrimaryURL": "https://avd.aquasec.com/nvd/cve-2026-140044",
                        },
                    },
                    {
                        "Type": "vulnerability",
                        "Status": "not_affected",
                        "Finding": {"VulnerabilityID": "CVE-2026-0007", "Severity": "MEDIUM", "FixedVersion": "2"},
                    },
                    {"Type": "vulnerability", "Status": "fixed", "Finding": {"Severity": "HIGH", "FixedVersion": "2"}},
                ],
            }
        ]
    }
    emitted = {
        "statements": [
            {
                "vulnerability": {"name": "CVE-2026-140044"},
                "products": [{"@id": "pkg:oci/adguardhome@sha256%3A" + "f0" * 32}],
                "impact_statement": "No  httpd\ninit script in this image.",
            }
        ]
    }
    reasons = vex_reasons(emitted)
    check(
        "vex: reasons keyed by ID and digest",
        reasons == {("CVE-2026-140044", dig): "No httpd init script in this image."},
    )
    waived = parse_waived(covered, dig, reasons)
    check(
        "vex: only a fixable HIGH/CRITICAL not_affected finding is listed",
        [w.finding.id for w in waived] == ["CVE-2026-140044"],
    )
    check(
        "vex: the justification and reason are kept",
        waived[0].justification == "vulnerable_code_not_present" and waived[0].reason.startswith("No httpd"),
    )
    check("vex: another digest gets no reason", parse_waived(covered, "sha256:00", reasons)[0].reason == "")
    ag = Image(f"adguard/adguardhome:v1@{dig}", ["lab"], [], waived=waived)
    held = {"number": 1, "body": issue_body([], {ag.repo: {"CVE-2026-140044"}}, {}, "")}
    closed, _ = plan([ag], [held])
    check("vex: an image whose every finding is covered is clean", closed[0].kind == "close")
    check("vex: and the comment names what VEX covered", "CVE-2026-140044" in closed[0].comment)
    check("vex: the summary names a covered finding", "CVE-2026-140044" in summary([ag]))
    check("vex: and quotes the reason", "No httpd init script" in summary([ag]))
    both = Image(ag.ref, ["lab"], vuln, waived=waived)
    (made,), _ = plan([both], [])
    check(
        "vex: the issue names a covered finding", "Not affected (VEX)" in made.body and "CVE-2026-140044" in made.body
    )
    check(
        "vex: a covered ID is not recorded as an open finding",
        previous_seen(made.body) == {both.repo: {"CVE-2026-0001", "CVE-2026-0002"}},
    )
    answered = [Waived(f, "", "") for f in many[:30]]
    (made,), _ = plan([Image(ag.ref, ["lab"], vuln, waived=answered)], [])
    check("vex: every covered finding is named while it fits", all(w.finding.id in made.body for w in answered))
    check("vex: nothing covered, nothing said", waived_note([Image("caddy:2@sha256:aa", ["lab"], [])]) == "")

    # sync() against a stand-in for gh: the order of its calls, and the new
    # issue's number put into the comments that close the old ones.
    calls: list[tuple[tuple[str, ...], str | None]] = []

    def stand_in(*args: str, stdin: str | None = None) -> str:
        calls.append((args, stdin))
        if args[1] == "list":
            return json.dumps(listed)
        return "https://github.com/o/r/issues/77\n" if args[1] == "create" else ""

    real_gh, real_pace = globals()["gh"], globals()["PACE_SECONDS"]
    globals().update(gh=stand_in, PACE_SECONDS=0)
    try:
        listed = old
        sync(images, dry_run=True)
        check("sync: a dry run only lists", [c[0][1] for c in calls] == ["list"])
        calls.clear()
        sync(images, dry_run=False)
        check("sync: creates before it closes", [c[0][1] for c in calls] == ["list", "create", *["close"] * 4])
        check("sync: a closing comment names the new issue", "#77," in calls[2][0][-1])
        check("sync: nothing keeps the placeholder", all(TRACKER not in " ".join(c[0]) for c in calls))
        calls.clear()
        listed = [last]
        sync(images, dry_run=False)
        check("sync: an edit, then its comment", [c[0][1] for c in calls] == ["list", "edit", "comment"])
        check("sync: the comment is the run's news", "New in `python`" in (calls[2][1] or ""))
    finally:
        globals().update(gh=real_gh, PACE_SECONDS=real_pace)

    with tempfile.TemporaryDirectory() as tmp:
        d = pathlib.Path(tmp)
        (d / "images.tsv").write_text(f"001\t{ag.ref}\tlab\n002\tgone:1@sha256:bb\tlab\n", encoding="utf-8")
        (d / "001.json").write_text(json.dumps(covered), encoding="utf-8")
        (d / "002.err").write_text("pull\ntimeout\n", encoding="utf-8")
        (d / "vex.openvex.json").write_text(json.dumps(emitted), encoding="utf-8")
        loaded = load(d)
        check("index: no images.complete is incomplete", not index_complete(d))
        (d / "images.complete").write_text("1\n", encoding="utf-8")
        check("index: a count short of the rows is incomplete", not index_complete(d))
        (d / "images.complete").write_text("2\n", encoding="utf-8")
        check("index: the count of every row is complete", index_complete(d))
        check("load: a covered finding arrives with its reason", loaded[0].waived[0].reason.startswith("No httpd"))
        check(
            "load: a failed scan keeps its last error line", loaded[1].findings is None and loaded[1].error == "timeout"
        )

    text = summary(images)
    check("summary lists every image, clean ones too", all(f"`{i.name}`" in text for i in images))
    check("summary shows the scan error", "timeout" in text)

    return 1 if failures else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    ap.add_argument("--dir", type=pathlib.Path, help="scan-images.sh --out directory")
    ap.add_argument("--sync-issues", action="store_true", help="create, edit or close the issue via gh")
    ap.add_argument("--dry-run", action="store_true", help="with --sync-issues: print, change nothing")
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    if args.dir is None:
        ap.error("--dir is required")
    images = load(args.dir)
    if args.sync_issues:
        return sync(images, args.dry_run, index_complete(args.dir))
    sys.stdout.write(summary(images))
    return 0


if __name__ == "__main__":
    sys.exit(main())
