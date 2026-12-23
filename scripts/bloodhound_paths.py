#!/usr/bin/env python3
"""Snapshot what BloodHound CE says about the lab domain, diff two snapshots, and assert the weakness tags.

WHAT IT IS FOR (ADR-0191). The lab domain's weaknesses are tags, each off
until asked for (ADR-0083), and verify.yml proves each primitive is absent one
by one. Nothing proved what the *graph* says: that with the tags off no path
leads to Domain Admins, and that each tag, switched on, adds exactly the
attack surface it is meant to and no other (#451). BloodHound answers that,
one collection at a time, in a UI. This asks it the same questions every time
and keeps the answers, so two collections can be compared line by line.

THREE COMMANDS.

  snapshot  Runs each query in stacks/bloodhound/paths.json against the
            BloodHound CE API, with an API token from the environment, and
            writes the answers as sorted lines: "Kind NAME" for a node,
            "SRC -[Kind]-> DST" for an edge. Names, never object IDs, so a
            rebuilt domain diffs cleanly against the one before.
  diff      What was added and removed between two snapshots, per query.
  assert    Checks one snapshot against the tag states it was taken in: each
            tag that is on must have added its lines, each that is off must
            not have, and a query marked expect_empty must be empty. Prints a
            Markdown table for the exercise record; exits 1 on any miss.

WHERE IT RUNS. On a Hicks workstation, as the UI does: the stack's Caddy
answers 10.0.50.0/24 only (ADR-0081). The snapshot stays there. It is a map of
the lab's weaknesses, and like the graph it does not go to VLAN 99 or into
this repository.

THE TOKEN. Create one in the UI (My Profile, API Key Management) and export
BH_TOKEN_ID and BH_TOKEN_KEY for the shell that runs this. Requests are signed
as BloodHound's API documentation describes: an HMAC chain over the method and
path, the request time to the hour, and the body. The key is never sent, and
this script never writes it anywhere.

Standard library only, so it runs on the Mac with the system python3.

Usage: bloodhound_paths.py snapshot --url https://10.0.30.41:8443 [--cafile CA] -o FILE
       bloodhound_paths.py diff OLD NEW
       bloodhound_paths.py assert FILE [--present a,b] [--absent c]
       bloodhound_paths.py --check        paths.json against ansible's names
       bloodhound_paths.py --self-test
"""

from __future__ import annotations

import argparse
import base64
import datetime as dt
import hashlib
import hmac
import json
import os
import pathlib
import re
import ssl
import sys
import tempfile
import threading
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer

REPO = pathlib.Path(__file__).resolve().parent.parent
PATHS = REPO / "stacks" / "bloodhound" / "paths.json"
GROUP_VARS = REPO / "ansible" / "inventory" / "group_vars" / "all.yaml"
CYPHER = "/api/v2/graphs/cypher"


class PathsError(Exception):
    pass


# --- talking to BloodHound -----------------------------------------------------


def sign(method: str, uri: str, body: bytes, key: str, when: str) -> str:
    """BloodHound's signed-request HMAC: method+URI, then the hour, then the body."""
    d = hmac.new(key.encode(), f"{method}{uri}".encode(), hashlib.sha256)
    d = hmac.new(d.digest(), when[:13].encode(), hashlib.sha256)
    d = hmac.new(d.digest(), body, hashlib.sha256)
    return base64.b64encode(d.digest()).decode()


def cypher(url: str, query: str, token_id: str, key: str, context: ssl.SSLContext | None) -> dict:
    body = json.dumps({"query": query, "include_properties": False}).encode()
    when = dt.datetime.now().astimezone().isoformat("T")
    req = urllib.request.Request(
        url.rstrip("/") + CYPHER,
        data=body,
        method="POST",
        headers={
            "Authorization": f"bhesignature {token_id}",
            "RequestDate": when,
            "Signature": sign("POST", CYPHER, body, key, when),
            "Content-Type": "application/json",
            "Prefer": "wait=60",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=90, context=context) as resp:
            return json.loads(resp.read() or b"{}")
    except urllib.error.HTTPError as e:
        text = e.read()
        # BloodHound answers a query with no results with a 404 and its own
        # JSON error body. A 404 without one is a wrong URL, not an empty graph.
        if e.code == 404 and b'"errors"' in text:
            return {"data": {"nodes": {}, "edges": []}}
        raise PathsError(f"{e.code} from BloodHound for {query!r}: {text[:300]!r}") from None


def lines(response: dict) -> list[str]:
    """A cypher response as sorted lines: nodes no edge mentions, then every edge."""
    data = response.get("data") or {}
    nodes = data.get("nodes") or {}
    name = {k: (v.get("label") or v.get("objectId") or k) for k, v in nodes.items()}
    out, linked = set(), set()
    for e in data.get("edges") or []:
        src, dst = e.get("source"), e.get("target")
        linked |= {src, dst}
        out.add(f"{name.get(src, src)} -[{e.get('kind') or e.get('label')}]-> {name.get(dst, dst)}")
    for k, v in nodes.items():
        if k not in linked:
            out.add(f"{v.get('kind') or 'Base'} {name[k]}")
    return sorted(out)


# --- what the lab should look like ---------------------------------------------


def load(paths: pathlib.Path) -> dict:
    doc = json.loads(paths.read_text(encoding="utf-8"))
    for name, w in doc.get("weaknesses", {}).items():
        if w.get("query") not in doc.get("queries", {}):
            raise PathsError(f"{paths.name}: {name} reads query {w.get('query')!r}, which is not defined")
    return doc


def states(doc: dict, present: list[str], absent: list[str]) -> dict[str, bool]:
    known = set(doc["weaknesses"])
    for n in present + absent:
        if n not in known:
            raise PathsError(f"no weakness {n!r} in paths.json; known: {', '.join(sorted(known))}")
    on = {n: w.get("default", "absent") == "present" for n, w in doc["weaknesses"].items()}
    on.update(dict.fromkeys(present, True))
    on.update(dict.fromkeys(absent, False))
    return on


def assess(doc: dict, snap: dict, on: dict[str, bool], domain: str) -> tuple[list[str], int]:
    answers = snap.get("queries", {})
    rows = ["| Check | State | Expected | Verdict |", "| --- | --- | --- | --- |"]
    missed = 0
    for name, w in sorted(doc["weaknesses"].items()):
        got = set(answers.get(w["query"], []))
        want = [a.replace("{domain}", domain) for a in w["adds"]]
        if on[name]:
            bad = [a for a in want if a not in got]
            verdict = "ok" if not bad else f"**missing** {'; '.join(bad)}"
        else:
            bad = [a for a in want if a in got]
            verdict = "ok" if not bad else f"**still there** {'; '.join(bad)}"
        missed += bool(bad)
        rows.append(f"| `{name}` in {w['query']} | {'on' if on[name] else 'off'} | {'; '.join(want)} | {verdict} |")
    for q, spec in sorted(doc["queries"].items()):
        if spec.get("expect_empty"):
            got = answers.get(q, [])
            missed += bool(got)
            verdict = "ok" if not got else f"**{len(got)} line(s)**, first: {got[0]}"
            rows.append(f"| {q} | any | nothing | {verdict} |")
    for q in sorted(doc["queries"]):
        if q not in answers:
            missed += 1
            rows.append(f"| {q} | any | an answer | **not in the snapshot** |")
    return rows, missed


def diff(old: dict, new: dict) -> list[str]:
    out = []
    a, b = old.get("queries", {}), new.get("queries", {})
    for q in sorted(set(a) | set(b)):
        added = sorted(set(b.get(q, [])) - set(a.get(q, [])))
        removed = sorted(set(a.get(q, [])) - set(b.get(q, [])))
        if added or removed:
            out.append(f"## {q}")
            out += [f"+ {x}" for x in added] + [f"- {x}" for x in removed]
    return out


def check(doc: dict, group_vars: pathlib.Path, roles: pathlib.Path) -> list[str]:
    """paths.json names the accounts and computers ansible makes, for tags that exist."""
    text = group_vars.read_text(encoding="utf-8")
    values = dict(re.findall(r"^(lab_\w+):\s*\"?([^\"\n]+?)\"?\s*$", text, re.MULTILINE))
    errors = []
    for name, w in doc["weaknesses"].items():
        role = "honey_credentials" if name == "honey" else f"weakness_{name}"
        if not (roles / role).is_dir():
            errors.append(f"{name}: no ansible role {role}")
        key = "lab_honey_account" if name == "honey" else None
        key = key or next(
            (k for k in (f"lab_weakness_{name}_account", f"lab_weakness_{name}_computer") if k in values), None
        )
        if not key:
            errors.append(f"{name}: no lab_weakness_{name}_account or _computer in {group_vars.name}")
            continue
        who = values[key].upper()
        if not any(re.search(rf"(^|\s){re.escape(who)}[@.]", a) for a in w["adds"]):
            errors.append(f"{name}: {key} is {values[key]}, and paths.json expects {w['adds']}")
    for name in doc.get("not_in_the_graph", {}):
        if not (roles / f"weakness_{name}").is_dir():
            errors.append(f"not_in_the_graph names {name}, which has no role")
    return errors


# --- commands --------------------------------------------------------------------


def snapshot(doc: dict, url: str, cafile: str | None, out: pathlib.Path) -> int:
    token_id, key = os.environ.get("BH_TOKEN_ID", ""), os.environ.get("BH_TOKEN_KEY", "")
    if not token_id or not key:
        raise PathsError("export BH_TOKEN_ID and BH_TOKEN_KEY, from an API token made in BloodHound's UI")
    context = ssl.create_default_context(cafile=cafile) if url.startswith("https") else None
    snap = {"taken": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"), "server": url, "queries": {}}  # noqa: UP017 -- runs on the Mac's system python3, 3.9
    for name, spec in sorted(doc["queries"].items()):
        snap["queries"][name] = lines(cypher(url, spec["cypher"], token_id, key, context))
        print(f"{name}: {len(snap['queries'][name])} line(s)")
    out.write_text(json.dumps(snap, indent=1) + "\n", encoding="utf-8")
    print(f"wrote {out}")
    return 0


def self_test() -> int:
    failed = 0

    def expect(cond: bool, what: str) -> None:
        nonlocal failed
        print(f"{'PASS' if cond else 'FAIL'} {what}")
        failed += not cond

    when = "2026-12-06T18:30:00.000000-08:00"
    sig = sign("POST", CYPHER, b"{}", "k", when)
    expect(sig == sign("POST", CYPHER, b"{}", "k", "2026-12-06T18:59:59-08:00"), "the signature uses the hour only")
    expect(sig != sign("POST", CYPHER, b"{ }", "k", when), "the signature covers the body")
    expect(sig != sign("GET", CYPHER, b"{}", "k", when), "and the method")

    resp = {
        "data": {
            "nodes": {
                "1": {"label": "SVC-SYNC@AD.X", "kind": "User"},
                "2": {"label": "AD.X", "kind": "Domain"},
                "3": {"label": "RAMUH.AD.X", "kind": "Computer"},
            },
            "edges": [{"source": "1", "target": "2", "kind": "DCSync"}],
        }
    }
    expect(lines(resp) == ["Computer RAMUH.AD.X", "SVC-SYNC@AD.X -[DCSync]-> AD.X"], "nodes and edges become lines")
    expect(lines({}) == [], "an empty answer is no lines")

    doc = load(PATHS)
    base = {
        "queries": {
            "kerberoastable": ["User SVC-VEEAM@AD.X"],
            "asreproastable": [],
            "unconstrained-delegation": ["Computer BAHAMUT.AD.X"],
            "dcsync": ["DOMAIN CONTROLLERS@AD.X -[DCSync]-> AD.X"],
            "delegation-to-computers": [],
            "laps-readers": ["DOMAIN ADMINS@AD.X -[MemberOf]-> LAPS READERS@AD.X"],
            "gmsa-readers": ["RAMUH.AD.X -[ReadGMSAPassword]-> GMSA-TASK$@AD.X"],
            "object-control-from-svc-sql": [],
            "local-admin-from-svc-sql": [],
            "domain-users-to-domain-admins": [],
        }
    }
    rows, missed = assess(doc, base, states(doc, [], []), "AD.X")
    expect(missed == 0, "the baseline passes with every tag off and the honey account on")
    on = json.loads(json.dumps(base))
    on["queries"]["dcsync"].append("SVC-SYNC@AD.X -[DCSync]-> AD.X")
    on["queries"]["kerberoastable"].append("User SVC-SQL@AD.X")
    expect(assess(doc, on, states(doc, ["dcsync", "kerberoast"], []), "AD.X")[1] == 0, "two tags on, both seen")
    rows, missed = assess(doc, on, states(doc, [], []), "AD.X")
    expect(missed == 2 and any("still there" in r for r in rows), "a tag said off whose lines are there fails")
    rows, missed = assess(doc, base, states(doc, ["rbcd"], []), "AD.X")
    expect(missed == 1 and any("**missing** SVC-RBCD" in r for r in rows), "a tag said on whose line is missing fails")
    expect(
        assess(doc, base, states(doc, [], ["honey"]), "AD.X")[1] == 1, "the honey account said absent but found fails"
    )
    leak = json.loads(json.dumps(base))
    leak["queries"]["domain-users-to-domain-admins"] = ["DOMAIN USERS@AD.X -[GenericAll]-> DOMAIN ADMINS@AD.X"]
    expect(assess(doc, leak, states(doc, [], []), "AD.X")[1] == 1, "a path from Domain Users to Domain Admins fails")
    part = {"queries": {"kerberoastable": ["User SVC-VEEAM@AD.X"]}}
    expect(assess(doc, part, states(doc, [], []), "AD.X")[1] == 9, "a query missing from the snapshot fails")
    try:
        states(doc, ["kerberos"], [])
        expect(False, "an unknown tag is refused")
    except PathsError:
        expect(True, "an unknown tag is refused")

    d = diff(base, on)
    expect(
        d == ["## dcsync", "+ SVC-SYNC@AD.X -[DCSync]-> AD.X", "## kerberoastable", "+ User SVC-SQL@AD.X"],
        "diff lists additions",
    )
    expect(diff(on, base)[1].startswith("- "), "and removals")
    expect(diff(base, base) == [], "no change is no output")

    expect(check(doc, GROUP_VARS, REPO / "ansible" / "roles") == [], "paths.json names what ansible makes")
    with tempfile.TemporaryDirectory() as tmp:
        gv = pathlib.Path(tmp) / "all.yaml"
        gv.write_text(GROUP_VARS.read_text(encoding="utf-8").replace("svc-sync", "svc-repl"), encoding="utf-8")
        expect(
            any("svc-repl" in e for e in check(doc, gv, REPO / "ansible" / "roles")), "a renamed account fails --check"
        )

    # A stand-in BloodHound, to prove the request is signed and the answers kept.
    seen: list[dict] = []

    class Handler(BaseHTTPRequestHandler):
        def do_POST(self) -> None:
            body = self.rfile.read(int(self.headers["Content-Length"]))
            ok = self.headers["Signature"] == sign("POST", self.path, body, "key", self.headers["RequestDate"])
            seen.append({"ok": ok, "auth": self.headers["Authorization"], "q": json.loads(body)["query"]})
            if "hasspn" in json.loads(body)["query"]:
                payload, code = (
                    {"data": {"nodes": {"1": {"label": "SVC-VEEAM@AD.X", "kind": "User"}}, "edges": []}},
                    200,
                )
            else:
                payload, code = {"errors": [{"message": "resource not found"}]}, 404
            out = json.dumps(payload).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(out)))
            self.end_headers()
            self.wfile.write(out)

        def log_message(self, *args: object) -> None:
            pass

    server = HTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    with tempfile.TemporaryDirectory() as tmp:
        out = pathlib.Path(tmp) / "s.json"
        old = {k: os.environ.get(k) for k in ("BH_TOKEN_ID", "BH_TOKEN_KEY")}
        os.environ.update(BH_TOKEN_ID="tid", BH_TOKEN_KEY="key")
        try:
            snapshot(doc, f"http://127.0.0.1:{server.server_port}", None, out)
        finally:
            for k, v in old.items():
                if v is None:
                    os.environ.pop(k, None)
                else:
                    os.environ[k] = v
        snap = json.loads(out.read_text())
        expect(
            all(s["ok"] and s["auth"] == "bhesignature tid" for s in seen), "every request carries a valid signature"
        )
        expect(len(seen) == len(doc["queries"]), "every query is asked")
        expect(snap["queries"]["kerberoastable"] == ["User SVC-VEEAM@AD.X"], "an answer is kept")
        expect(snap["queries"]["dcsync"] == [], "BloodHound's 404 for no results is an empty answer")
        expect("key" not in out.read_text(), "the snapshot holds no token")
    server.shutdown()
    return 1 if failed else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--self-test", action="store_true")
    sub = ap.add_subparsers(dest="cmd")
    s = sub.add_parser("snapshot")
    s.add_argument("--url", required=True)
    s.add_argument("--cafile", help="the estate CA, if the system store does not trust it")
    s.add_argument("-o", "--out", required=True, type=pathlib.Path)
    d = sub.add_parser("diff")
    d.add_argument("old", type=pathlib.Path)
    d.add_argument("new", type=pathlib.Path)
    a = sub.add_parser("assert")
    a.add_argument("snapshot", type=pathlib.Path)
    a.add_argument("--present", default="", help="tags that were on, comma-separated")
    a.add_argument("--absent", default="", help="default-on tags that were off")
    a.add_argument("--domain", default="ad.matrix.elysium")
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    try:
        doc = load(PATHS)
        if args.check:
            errors = check(doc, GROUP_VARS, REPO / "ansible" / "roles")
            for e in errors:
                print(f"FAIL {e}")
            if not errors:
                print(f"bloodhound paths: {len(doc['weaknesses'])} tags, names agree with ansible")
            return 1 if errors else 0
        if args.cmd == "snapshot":
            return snapshot(doc, args.url, args.cafile, args.out)
        if args.cmd == "diff":
            out = diff(*(json.loads(p.read_text(encoding="utf-8")) for p in (args.old, args.new)))
            print("\n".join(out) if out else "no change")
            return 0
        if args.cmd == "assert":
            split = lambda v: [x.strip() for x in v.split(",") if x.strip()]
            on = states(doc, split(args.present), split(args.absent))
            snap = json.loads(args.snapshot.read_text(encoding="utf-8"))
            rows, missed = assess(doc, snap, on, args.domain.upper())
            print(f"Snapshot taken {snap.get('taken', '?')}.\n")
            print("\n".join(rows))
            return 1 if missed else 0
    except PathsError as e:
        print(f"error: {e}", file=sys.stderr)
        return 1
    ap.error("say snapshot, diff, assert, --check or --self-test")
    return 2


if __name__ == "__main__":
    sys.exit(main())
