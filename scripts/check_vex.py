#!/usr/bin/env python3
"""Hold the VEX statements in vex/ to a shape that cannot become an ignore list.

WHAT VEX IS FOR HERE. The weekly CVE scan (scripts/scan-images.sh,
scripts/cve_report.py) reports every fixable HIGH or CRITICAL finding in a
pinned image. Some of those are true of the package and false of the
service: a CVE in an init script the container never runs, in a busybox
applet nothing calls. Until now the only answer was to wait for upstream to
rebuild, while the issue stayed open and said the image was vulnerable. An
OpenVEX statement in vex/ says, in a form trivy reads, "this image, at this
digest, is not affected by this CVE in this package, because ...", and the
scan then reports the finding as not affected instead of fixable
(ADR-0186).

WHY THIS IS NOT THE IGNORE FILE scan-images.sh REFUSES. The repository has
already learned that an ignore list "was an acknowledgement, not a fix" and
grows (the .gitleaksignore argument in scripts/check_docs.py). A statement
here differs in four ways, and this checker is what holds each one:

  * it names one image DIGEST, not a repository or a tag. A Dependabot bump
    moves the digest, the statement stops matching, and the finding comes
    back unless someone writes the statement again for the new bytes;
  * it names the PACKAGE (a purl subcomponent), so it cannot hide the same
    CVE arriving in another package of the same image;
  * it says WHY, as an OpenVEX justification and an impact statement a
    person wrote, and the issue body quotes it, so it is reviewed where the
    finding would have been;
  * it EXPIRES. A statement older than MAX_AGE_DAYS is not given to trivy,
    so the finding returns and the reasoning has to be made again.

Only `not_affected` is accepted. `affected`, `fixed` and
`under_investigation` change nothing the scan reports, so a file of them
would be noise; a fix is a bump, not a statement.

WHAT FAILS AND WHAT WARNS. A malformed document fails: it is wrong the day
it is written, and CI is where to say so. A statement whose digest is no
longer pinned, or that has expired, only warns. Both become true with the
passage of time or a bot's bump, and failing CI for them would turn an
unrelated pull request red. Neither suppresses anything: --emit leaves them
out of what the scan reads, so the cost of not deleting one is a warning,
never a hidden finding.

Usage:
  scripts/check_vex.py                 check vex/
  scripts/check_vex.py --emit FILE     check, then write the statements still
                                       in force as one OpenVEX document for
                                       trivy (nothing is written when none
                                       are); scan-images.sh does this
  scripts/check_vex.py --self-test     run the fixtures below
"""

from __future__ import annotations

import argparse
import dataclasses
import datetime as dt
import json
import pathlib
import re
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
VEX_DIR = ROOT / "vex"
STACKS = ROOT / "stacks"

CONTEXT = "https://openvex.dev/ns/v0.2.0"
MAX_AGE_DAYS = 180
# OpenVEX v0.2.0's justifications for not_affected, and only those.
JUSTIFICATIONS = frozenset(
    {
        "component_not_present",
        "vulnerable_code_not_present",
        "vulnerable_code_not_in_execute_path",
        "vulnerable_code_cannot_be_controlled_by_adversary",
        "inline_mitigations_already_exist",
    }
)
MIN_IMPACT = 40  # characters: a reason, not "n/a"
VULN_ID = re.compile(r"^(?:CVE-\d{4}-\d{4,}|GHSA(?:-[0-9a-z]{4}){3}|GO-\d{4}-\d{4,})$")
# pkg:oci/<name>@sha256%3A<hex>, optionally ?repository_url=...: the form
# trivy matches against a scanned image (name = the repository's last part).
OCI_PURL = re.compile(r"^pkg:oci/([a-z0-9][a-z0-9._-]*)@sha256%3A([0-9a-f]{64})(?:\?[^#\s]*)?$")
PKG_PURL = re.compile(r"^pkg:[a-z0-9.+-]+/\S+$")
IMAGE_LINE = re.compile(r"""^\s*image:\s*["']?([^"'\s#]+)""")
RFC3339 = re.compile(r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$")
FILE_NAME = re.compile(r"^[a-z0-9][a-z0-9._-]*\.openvex\.json$")


@dataclasses.dataclass
class Result:
    errors: list[str] = dataclasses.field(default_factory=list)
    warnings: list[str] = dataclasses.field(default_factory=list)
    live: list[dict] = dataclasses.field(default_factory=list)  # statements to give trivy


def pinned_digests(stacks: pathlib.Path) -> set[tuple[str, str]]:
    """(last repository component, sha256 hex) for every pinned image: line."""
    out = set()
    for compose in sorted(stacks.glob("*/compose.yaml")):
        for line in compose.read_text(encoding="utf-8").splitlines():
            m = IMAGE_LINE.match(line)
            if not m or "@sha256:" not in m.group(1):
                continue
            name, digest = m.group(1).split("@sha256:", 1)
            last = name.rsplit("/", 1)[-1].split(":", 1)[0]
            out.add((last, digest))
    return out


def parse_time(value: object) -> dt.datetime | None:
    if not isinstance(value, str) or not RFC3339.match(value):
        return None
    try:
        return dt.datetime.fromisoformat(value)
    except ValueError:
        return None


def check_statement(
    where: str, st: object, doc_time: dt.datetime | None, pins: set[tuple[str, str]], now: dt.datetime, res: Result
) -> None:
    if not isinstance(st, dict):
        res.errors.append(f"{where}: a statement must be an object")
        return
    bad = len(res.errors)
    vuln = st.get("vulnerability")
    name = vuln.get("name") if isinstance(vuln, dict) else None
    if not isinstance(name, str) or not VULN_ID.match(name):
        res.errors.append(f"{where}: vulnerability.name must be a CVE, GHSA or GO ID, got {name!r}")
        name = "?"
    where = f"{where} ({name})"
    if st.get("status") != "not_affected":
        res.errors.append(f"{where}: status must be not_affected, got {st.get('status')!r}; nothing else belongs here")
    if st.get("justification") not in JUSTIFICATIONS:
        res.errors.append(
            f"{where}: justification must be one of {', '.join(sorted(JUSTIFICATIONS))}, got {st.get('justification')!r}"
        )
    impact = st.get("impact_statement")
    if not isinstance(impact, str) or len(" ".join(impact.split())) < MIN_IMPACT:
        res.errors.append(f"{where}: impact_statement must say why, in at least {MIN_IMPACT} characters")
    when = doc_time
    if "timestamp" in st:
        when = parse_time(st["timestamp"])
        if when is None:
            res.errors.append(f"{where}: timestamp must be RFC 3339, got {st['timestamp']!r}")
    if when is not None and when > now + dt.timedelta(minutes=5):
        res.errors.append(f"{where}: timestamp {when.isoformat()} is in the future")
    products = st.get("products")
    if not isinstance(products, list) or not products:
        res.errors.append(f"{where}: products must list at least one image")
        products = []
    targets = []
    for p in products:
        pid = p.get("@id") if isinstance(p, dict) else None
        m = OCI_PURL.match(pid) if isinstance(pid, str) else None
        if not m:
            res.errors.append(f"{where}: product {pid!r} must be pkg:oci/<name>@sha256%3A<digest>, one digest")
            continue
        subs = p.get("subcomponents")
        sub_ids = [s.get("@id") for s in subs if isinstance(s, dict)] if isinstance(subs, list) else []
        if not sub_ids or not all(isinstance(s, str) and PKG_PURL.match(s) for s in sub_ids):
            res.errors.append(f"{where}: product {pid} must name the package as a purl subcomponent")
            continue
        targets.append((pid, m.group(1), m.group(2)))
    if len(res.errors) > bad or when is None:
        return
    age = (now - when).days
    expired = age > MAX_AGE_DAYS
    if expired:
        res.warnings.append(
            f"{where}: {age} days old, past {MAX_AGE_DAYS}; not applied. Re-examine it and re-date it, or delete it"
        )
    live_products = []
    for (pid, last, digest), p in zip(targets, products, strict=True):
        if (last, digest) not in pins:
            res.warnings.append(f"{where}: {pid} is no longer pinned in any compose.yaml; not applied. Delete it")
        elif not expired:
            live_products.append(p)
    if live_products:
        res.live.append(dict(st, products=live_products, timestamp=when.isoformat().replace("+00:00", "Z")))


def check(vex_dir: pathlib.Path, pins: set[tuple[str, str]], now: dt.datetime) -> Result:
    res = Result()
    if not vex_dir.is_dir():
        res.errors.append(f"{vex_dir} is missing")
        return res
    for path in sorted(vex_dir.iterdir()):
        if path.name == "README.md":
            continue
        rel = path.relative_to(vex_dir.parent) if vex_dir.parent in path.parents else path
        if not path.is_file() or not FILE_NAME.match(path.name):
            res.errors.append(f"{rel}: only <name>.openvex.json documents and README.md belong in vex/")
            continue
        try:
            doc = json.loads(path.read_text(encoding="utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError) as e:
            res.errors.append(f"{rel}: not JSON: {e}")
            continue
        if not isinstance(doc, dict):
            res.errors.append(f"{rel}: must be a JSON object")
            continue
        if doc.get("@context") != CONTEXT:
            res.errors.append(f"{rel}: @context must be {CONTEXT}")
        for key in ("@id", "author"):
            if not isinstance(doc.get(key), str) or not doc[key].strip():
                res.errors.append(f"{rel}: {key} is required")
        if not isinstance(doc.get("version"), int) or isinstance(doc.get("version"), bool) or doc["version"] < 1:
            res.errors.append(f"{rel}: version must be a whole number from 1")
        doc_time = parse_time(doc.get("timestamp"))
        if doc_time is None:
            res.errors.append(f"{rel}: timestamp must be RFC 3339, got {doc.get('timestamp')!r}")
        statements = doc.get("statements")
        if not isinstance(statements, list) or not statements:
            res.errors.append(f"{rel}: statements must list at least one statement")
            continue
        for n, st in enumerate(statements, 1):
            check_statement(f"{rel} statement {n}", st, doc_time, pins, now, res)
    return res


def emit_doc(live: list[dict], now: dt.datetime) -> dict:
    return {
        "@context": CONTEXT,
        "@id": "https://github.com/Gerrrt/HomeLab/tree/main/vex",
        "author": "scripts/check_vex.py, from the statements in vex/",
        "timestamp": now.replace(microsecond=0).isoformat().replace("+00:00", "Z"),
        "version": 1,
        "statements": live,
    }


def run(vex_dir: pathlib.Path, stacks: pathlib.Path, emit: pathlib.Path | None, now: dt.datetime) -> int:
    res = check(vex_dir, pinned_digests(stacks), now)
    for w in res.warnings:
        print(f"warning: {w}", file=sys.stderr)
    for e in res.errors:
        print(f"error: {e}", file=sys.stderr)
    if res.errors:
        print(f"check_vex: {len(res.errors)} error(s) in vex/ (ADR-0186)", file=sys.stderr)
        return 1
    if emit is not None:
        if emit.exists():
            emit.unlink()
        if res.live:
            emit.write_text(json.dumps(emit_doc(res.live, now), indent=2) + "\n", encoding="utf-8")
    print(f"check_vex: {len(res.live)} statement(s) in force, {len(res.warnings)} warning(s)")
    return 0


def self_test() -> int:
    failures: list[str] = []

    def ok(name: str, cond: bool) -> None:
        print(f"  {'PASS' if cond else 'FAIL'} {name}")
        if not cond:
            failures.append(name)

    now = dt.datetime(2026, 12, 6, tzinfo=dt.UTC)
    d1 = "a" * 64
    pins = {("adguardhome", d1)}

    def stmt(**over: object) -> dict:
        base: dict = {
            "vulnerability": {"name": "CVE-2026-140044"},
            "products": [
                {"@id": f"pkg:oci/adguardhome@sha256%3A{d1}", "subcomponents": [{"@id": "pkg:apk/alpine/busybox"}]}
            ],
            "status": "not_affected",
            "justification": "vulnerable_code_not_present",
            "impact_statement": "The flaw is in busybox-extras-openrc's httpd init script, which this image lacks.",
        }
        base.update(over)
        return base

    def doc(*statements: dict, **over: object) -> dict:
        base: dict = {
            "@context": CONTEXT,
            "@id": "https://github.com/Gerrrt/HomeLab/tree/main/vex/adguardhome",
            "author": "Gerrrt",
            "timestamp": "2026-12-01T00:00:00Z",
            "version": 1,
            "statements": list(statements),
        }
        base.update(over)
        return base

    def run_on(files: dict[str, object]) -> Result:
        with tempfile.TemporaryDirectory() as tmp:
            d = pathlib.Path(tmp) / "vex"
            d.mkdir()
            for name, body in files.items():
                (d / name).write_text(body if isinstance(body, str) else json.dumps(body), encoding="utf-8")
            return check(d, pins, now)

    r = run_on({"README.md": "# x", "adguardhome.openvex.json": doc(stmt())})
    ok("a well-formed statement on a pinned digest is in force", not r.errors and not r.warnings and len(r.live) == 1)
    ok("an empty vex/ is fine", run_on({"README.md": "# x"}).live == [])

    for name, st, needle in [
        ("affected is refused", stmt(status="affected"), "status must be not_affected"),
        ("under_investigation is refused", stmt(status="under_investigation"), "status must be not_affected"),
        ("a made-up justification is refused", stmt(justification="trust_me"), "justification must be"),
        ("a missing justification is refused", stmt(justification=None), "justification must be"),
        ("an empty impact statement is refused", stmt(impact_statement="n/a"), "impact_statement"),
        ("a malformed ID is refused", stmt(vulnerability={"name": "CVE-26-1"}), "vulnerability.name"),
        (
            "a tag, not a digest, is refused",
            stmt(products=[{"@id": "pkg:oci/adguardhome:latest", "subcomponents": [{"@id": "pkg:apk/alpine/x"}]}]),
            "must be pkg:oci",
        ),
        (
            "a whole image, no package, is refused",
            stmt(products=[{"@id": f"pkg:oci/adguardhome@sha256%3A{d1}"}]),
            "purl subcomponent",
        ),
        ("no products is refused", stmt(products=[]), "products must list"),
        ("a future timestamp is refused", stmt(timestamp="2027-06-01T00:00:00Z"), "in the future"),
        ("a non-RFC 3339 timestamp is refused", stmt(timestamp="yesterday"), "RFC 3339"),
    ]:
        r = run_on({"a.openvex.json": doc(st)})
        ok(name, any(needle in e for e in r.errors) and not r.live)

    r = run_on({"a.openvex.json": doc(stmt(), **{"@context": "https://openvex.dev/ns/v0.1.0"})})
    ok("another OpenVEX context is refused", any("@context" in e for e in r.errors))
    r = run_on({"a.openvex.json": doc()})
    ok("a document with no statements is refused", any("at least one statement" in e for e in r.errors))
    r = run_on({"a.openvex.json": doc(stmt(), version=True)})
    ok("a boolean version is refused", any("version" in e for e in r.errors))
    r = run_on({"a.openvex.json": "{not json"})
    ok("bad JSON is refused", any("not JSON" in e for e in r.errors))
    r = run_on({"ignore.txt": "CVE-2026-1"})
    ok("any other file in vex/ is refused", any("only <name>.openvex.json" in e for e in r.errors))

    r = run_on({"a.openvex.json": doc(stmt(), timestamp="2026-05-01T00:00:00Z")})
    ok("an expired statement only warns", not r.errors and any("past 180" in w for w in r.warnings))
    ok("and is not applied", r.live == [])
    r = run_on({"a.openvex.json": doc(stmt(timestamp="2026-11-30T00:00:00Z"), timestamp="2026-01-01T00:00:00Z")})
    ok("a statement's own timestamp overrides the document's", not r.warnings and len(r.live) == 1)

    gone = f"pkg:oci/adguardhome@sha256%3A{'b' * 64}"
    two = [
        {"@id": gone, "subcomponents": [{"@id": "pkg:apk/alpine/busybox"}]},
        {"@id": f"pkg:oci/adguardhome@sha256%3A{d1}", "subcomponents": [{"@id": "pkg:apk/alpine/busybox"}]},
    ]
    r = run_on({"a.openvex.json": doc(stmt(products=two))})
    ok("a digest no longer pinned only warns", not r.errors and any("no longer pinned" in w for w in r.warnings))
    ok("and only the pinned product is applied", len(r.live) == 1 and r.live[0]["products"] == two[1:])
    r = run_on({"a.openvex.json": doc(stmt(products=two[:1]))})
    ok("a statement with no pinned product is not applied at all", r.live == [])

    with tempfile.TemporaryDirectory() as tmp:
        base = pathlib.Path(tmp)
        (base / "stacks" / "lab").mkdir(parents=True)
        (base / "stacks" / "lab" / "compose.yaml").write_text(
            "services:\n"
            f'  a:\n    image: "adguard/adguardhome:v1@sha256:{d1}"\n'
            "  b:\n    image: registry:5000/team/tool:2@sha256:" + "c" * 64 + "\n"
            "  c:\n    image: caddy:2  # unpinned is not a pin\n",
            encoding="utf-8",
        )
        got = pinned_digests(base / "stacks")
        ok("pins read by last repository component", got == {("adguardhome", d1), ("tool", "c" * 64)})
        (base / "vex").mkdir()
        (base / "vex" / "a.openvex.json").write_text(json.dumps(doc(stmt())), encoding="utf-8")
        out = base / "live.json"
        out.write_text("stale", encoding="utf-8")
        rc = run(base / "vex", base / "stacks", out, now)
        emitted = json.loads(out.read_text(encoding="utf-8")) if out.exists() else {}
        ok("--emit writes the statements in force", rc == 0 and len(emitted.get("statements", [])) == 1)
        ok("an emitted statement carries its own timestamp", emitted["statements"][0]["timestamp"].endswith("Z"))
        (base / "vex" / "a.openvex.json").unlink()
        rc = run(base / "vex", base / "stacks", out, now)
        ok("--emit with nothing in force removes the old file", rc == 0 and not out.exists())
        (base / "vex" / "b.openvex.json").write_text(json.dumps(doc(stmt(status="fixed"))), encoding="utf-8")
        ok("an error fails the run", run(base / "vex", base / "stacks", out, now) == 1 and not out.exists())

    print(f"{len(failures)} failure(s)")
    return 1 if failures else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    ap.add_argument("--emit", type=pathlib.Path, help="write the statements in force here for trivy")
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    return run(VEX_DIR, STACKS, args.emit, dt.datetime.now(dt.UTC))


if __name__ == "__main__":
    sys.exit(main())
