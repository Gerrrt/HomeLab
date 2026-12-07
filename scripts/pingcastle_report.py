#!/usr/bin/env python3
"""Read PingCastle's health check of the lab domain, diff two, and assert the weakness tags.

WHAT IT IS FOR (ADR-0193). PingCastle rates an Active Directory domain
against a few hundred rules and scores it. The lab domain's weaknesses are
tags, each off until asked for (ADR-0083). This holds a report to them: with
a tag on, the rules ansible/pingcastle.json says it raises must be there;
with every tag off, every rule left must be accepted in that file with a
reason. So the report's findings are either deliberate or written down, and a
new one fails until someone decides which.

THREE COMMANDS.

  summary  The domain, PingCastle's version, the date, the four scores and
           each rule raised with its points, as a Markdown table.
  diff     Rules added and removed between two reports, and each score's
           change. Run before and after a tag goes on, it says what that tag
           costs in PingCastle's terms, including rules nobody mapped.
  assert   One report against the tag states it was taken in. Exits 1 on a
           tag whose rule is missing, or a rule no tag and no acceptance
           explains. A rule both a tag raises and the baseline accepts is
           reported as unprovable for that tag, not as a pass.

WHAT IT READS. The XML report, ad_hc_<domain>.xml, that ansible/pingcastle.yml
fetches to phoenix. Rule IDs, points and scores only: the rationale text names
accounts and stays out of every output. The reports stay on phoenix and do not
come into this repository.

Usage: pingcastle_report.py summary REPORT.xml
       pingcastle_report.py diff OLD.xml NEW.xml
       pingcastle_report.py assert REPORT.xml [--present a,b] [--absent c]
       pingcastle_report.py --check
       pingcastle_report.py --self-test
"""

from __future__ import annotations

import argparse
import json
import pathlib
import re
import sys
import tempfile
import xml.etree.ElementTree as ET

REPO = pathlib.Path(__file__).resolve().parent.parent
EXPECT = REPO / "ansible" / "pingcastle.json"
ROLES = REPO / "ansible" / "roles"
SCORES = ("GlobalScore", "StaleObjectsScore", "PrivilegiedGroupScore", "TrustScore", "AnomalyScore")
RULE_ID = re.compile(r"^[A-Z]{1,2}-[A-Za-z0-9$-]+$")


def parse(path: pathlib.Path) -> dict:
    root = ET.parse(path).getroot()
    if root.tag != "HealthcheckData":
        raise ValueError(f"{path}: not a PingCastle health check (root is {root.tag})")

    def text(name: str) -> str:
        el = root.find(name)
        return (el.text or "").strip() if el is not None else ""

    rules = {}
    for r in root.iterfind("RiskRules/HealthcheckRiskRule"):
        rid = (r.findtext("RiskId") or "").strip()
        rules[rid] = {
            "points": int(r.findtext("Points") or 0),
            "category": (r.findtext("Category") or "").strip(),
        }
    return {
        "domain": text("DomainFQDN"),
        "engine": text("EngineVersion"),
        "generated": text("GenerationDate"),
        "scores": {s: int(text(s) or 0) for s in SCORES},
        "rules": rules,
    }


def summary(rep: dict) -> str:
    s = rep["scores"]
    lines = [
        f"PingCastle {rep['engine']} on {rep['domain']}, {rep['generated'][:16]}.",
        (
            f"Score {s['GlobalScore']} (stale {s['StaleObjectsScore']}, privileged {s['PrivilegiedGroupScore']}, "
            f"trusts {s['TrustScore']}, anomalies {s['AnomalyScore']})."
        ),
        "",
        "| Rule | Category | Points |",
        "| --- | --- | --- |",
    ]
    for rid, r in sorted(rep["rules"].items(), key=lambda kv: (-kv[1]["points"], kv[0])):
        lines.append(f"| {rid} | {r['category']} | {r['points']} |")
    return "\n".join(lines)


def diff(old: dict, new: dict) -> str:
    a, b = set(old["rules"]), set(new["rules"])
    lines = []
    for rid in sorted(b - a):
        lines.append(f"+ {rid} ({new['rules'][rid]['points']})")
    for rid in sorted(a - b):
        lines.append(f"- {rid} ({old['rules'][rid]['points']})")
    for rid in sorted(a & b):
        if old["rules"][rid]["points"] != new["rules"][rid]["points"]:
            lines.append(f"~ {rid} {old['rules'][rid]['points']} -> {new['rules'][rid]['points']}")
    for s in SCORES:
        if old["scores"][s] != new["scores"][s]:
            lines.append(f"{s}: {old['scores'][s]} -> {new['scores'][s]}")
    return "\n".join(lines) if lines else "no change"


def tag_states(expect: dict, present: list[str], absent: list[str]) -> dict[str, bool]:
    known = set(expect["tags"]) | set(expect.get("not_rated", {}))
    for t in present + absent:
        if t not in known:
            raise ValueError(f"unknown tag {t!r}; one of: {', '.join(sorted(known))}")
    if set(present) & set(absent):
        raise ValueError(f"both present and absent: {', '.join(sorted(set(present) & set(absent)))}")
    on = {t: spec.get("default", "absent") == "present" for t, spec in expect["tags"].items()}
    on.update({t: False for t in expect.get("not_rated", {}) if t not in on})
    on.update({t: True for t in present})
    on.update({t: False for t in absent})
    return on


def judge(expect: dict, rep: dict, on: dict[str, bool]) -> list[tuple[str, str, str]]:
    """(verdict, subject, why) rows: pass, FAIL, or unprovable."""
    rows = []
    accepted = expect.get("accepted", {})
    raised_by: dict[str, list[str]] = {}
    for tag, spec in expect["tags"].items():
        for rid in spec["raises"]:
            raised_by.setdefault(rid, []).append(tag)
    for tag, spec in sorted(expect["tags"].items()):
        for rid in spec["raises"]:
            there = rid in rep["rules"]
            if on[tag]:
                if not there:
                    rows.append(("FAIL", f"{tag} on", f"{rid} is not in the report"))
                elif rid in accepted:
                    rows.append(("unprovable", f"{tag} on", f"{rid} is also accepted with every tag off"))
                else:
                    rows.append(("pass", f"{tag} on", f"{rid} raised"))
            elif there and rid not in accepted and not any(on[t] for t in raised_by[rid] if t != tag):
                rows.append(("FAIL", f"{tag} off", f"{rid} is raised with the tag off"))
            elif not there:
                rows.append(("pass", f"{tag} off", f"{rid} absent"))
    for rid in sorted(rep["rules"]):
        if rid in accepted:
            rows.append(("pass", rid, f"accepted: {accepted[rid]}"))
        elif not any(on[t] for t in raised_by.get(rid, [])):
            rows.append(("FAIL", rid, "raised, and no tag that is on and no acceptance explains it"))
    for rid in sorted(set(accepted) - set(rep["rules"])):
        rows.append(("FAIL", rid, "accepted in pingcastle.json but no longer raised: remove the acceptance"))
    return rows


def check(expect: dict, roles: pathlib.Path) -> list[str]:
    problems = []
    rel = expect.get("release") or {}
    if not re.fullmatch(r"[0-9a-f]{64}", rel.get("sha256", "")):
        problems.append("release.sha256 is not a sha256")
    if rel.get("version") and rel.get("version") not in rel.get("url", ""):
        problems.append("release.url does not name release.version")
    if not str(rel.get("url", "")).startswith("https://github.com/netwrix/pingcastle/releases/download/"):
        problems.append("release.url is not a netwrix/pingcastle release asset")
    tags = set(expect.get("tags", {})) | set(expect.get("not_rated", {}))
    have = {p.name.removeprefix("weakness_") for p in roles.glob("weakness_*") if p.is_dir()}
    if (roles / "honey_credentials").is_dir():
        have.add("honey")
    for t in sorted(have - tags):
        problems.append(f"tag {t} has a role but neither raises nor not_rated in pingcastle.json")
    for t in sorted(tags - have):
        problems.append(f"tag {t} is in pingcastle.json but ansible/roles has no role for it")
    for t in sorted(set(expect.get("tags", {})) & set(expect.get("not_rated", {}))):
        problems.append(f"tag {t} is both rated and not_rated")
    for t, spec in expect.get("tags", {}).items():
        if not spec.get("raises"):
            problems.append(f"tag {t} raises nothing: list it under not_rated with a reason")
        for rid in spec.get("raises", []):
            if not RULE_ID.match(rid):
                problems.append(f"tag {t}: {rid!r} is not a PingCastle rule ID")
    for t, why in expect.get("not_rated", {}).items():
        if not str(why).strip():
            problems.append(f"not_rated {t} has no reason")
    for rid, why in expect.get("accepted", {}).items():
        if not RULE_ID.match(rid):
            problems.append(f"accepted {rid!r} is not a PingCastle rule ID")
        if not str(why).strip():
            problems.append(f"accepted {rid} has no reason")
    return problems


# --- self-test --------------------------------------------------------------


def report_xml(rules: dict[str, int], score: int = 50, domain: str = "ad.example") -> str:
    rr = "".join(
        f"<HealthcheckRiskRule><Points>{p}</Points><Category>Anomalies</Category><Model>M</Model>"
        f"<RiskId>{rid}</RiskId><Rationale>names svc-x</Rationale></HealthcheckRiskRule>"
        for rid, p in rules.items()
    )
    return (
        '<?xml version="1.0" encoding="utf-8"?><HealthcheckData xmlns:xsd="http://www.w3.org/2001/XMLSchema">'
        f"<EngineVersion>4.1.2.0</EngineVersion><GenerationDate>2026-12-06T12:00:00.0+00:00</GenerationDate>"
        f"<DomainFQDN>{domain}</DomainFQDN><RiskRules>{rr}</RiskRules><GlobalScore>{score}</GlobalScore>"
        f"<StaleObjectsScore>10</StaleObjectsScore><PrivilegiedGroupScore>{score}</PrivilegiedGroupScore>"
        "<TrustScore>0</TrustScore><AnomalyScore>20</AnomalyScore></HealthcheckData>"
    )


def self_test() -> int:
    failures: list[str] = []
    n = 0

    def ok(cond: bool, what: str) -> None:
        nonlocal n
        n += 1
        if not cond:
            failures.append(what)

    expect = {
        "release": {
            "version": "4.1.2.0",
            "url": "https://github.com/netwrix/pingcastle/releases/download/4.1.2.0/P.zip",
            "sha256": "a" * 64,
        },
        "tags": {
            "asreproast": {"raises": ["S-NoPreAuth"]},
            "spooler": {"raises": ["A-DC-Spooler"]},
            "honey": {"raises": ["S-PwdNeverExpires"], "default": "present"},
            "dup": {"raises": ["S-PwdNeverExpires"]},
        },
        "not_rated": {"kerberoast": "why"},
        "accepted": {"A-AuditDC": "audited by the SOC instead"},
    }
    with tempfile.TemporaryDirectory() as d:
        dd = pathlib.Path(d)

        def rep(rules: dict[str, int], score: int = 50, name: str = "r.xml") -> dict:
            p = dd / name
            p.write_text(report_xml(rules, score), encoding="utf-8")
            return parse(p)

        base = rep({"A-AuditDC": 10, "S-PwdNeverExpires": 0})
        ok(base["domain"] == "ad.example" and base["engine"] == "4.1.2.0", "parse: header")
        ok(base["scores"]["GlobalScore"] == 50 and base["scores"]["TrustScore"] == 0, "parse: scores")
        ok(base["rules"]["A-AuditDC"] == {"points": 10, "category": "Anomalies"}, "parse: a rule")
        bad = dd / "bad.xml"
        bad.write_text("<Other/>", encoding="utf-8")
        try:
            parse(bad)
            ok(False, "parse: refuses a non-report")
        except ValueError:
            ok(True, "")

        # summary never carries a rationale.
        s = summary(base)
        ok("svc-x" not in s and "| A-AuditDC | Anomalies | 10 |" in s, "summary: rules, no rationale")

        # 1. tags at their defaults, the clean state: every rule explained.
        on = tag_states(expect, [], [])
        ok(
            on == {"asreproast": False, "spooler": False, "honey": True, "dup": False, "kerberoast": False},
            "states: defaults",
        )
        rows = judge(expect, base, on)
        ok(all(v == "pass" for v, _, _ in rows), f"judge: the clean state passes {rows}")

        # 2. a tag on whose rule is there passes; one whose rule is missing fails.
        withas = rep({"A-AuditDC": 10, "S-PwdNeverExpires": 0, "S-NoPreAuth": 15}, name="a.xml")
        rows = judge(expect, withas, tag_states(expect, ["asreproast"], []))
        ok(("pass", "asreproast on", "S-NoPreAuth raised") in rows, "judge: tag on, rule present")
        rows = judge(expect, base, tag_states(expect, ["asreproast"], []))
        ok(any(v == "FAIL" and s == "asreproast on" for v, s, _ in rows), "judge: tag on, rule missing")

        # 3. a tag off whose rule is there fails, twice: as the tag and as the rule.
        rows = judge(expect, withas, on)
        ok(any(v == "FAIL" and s == "asreproast off" for v, s, _ in rows), "judge: tag off, rule present")
        ok(any(v == "FAIL" and s == "S-NoPreAuth" for v, s, _ in rows), "judge: unexplained rule")

        # 4. an unmapped rule fails until accepted.
        extra = rep({"A-AuditDC": 10, "S-PwdNeverExpires": 0, "P-Delegated": 20}, name="e.xml")
        ok(any(v == "FAIL" and s == "P-Delegated" for v, s, _ in judge(expect, extra, on)), "judge: new rule fails")

        # 5. an acceptance whose rule is gone fails, so the list cannot rot.
        gone = rep({"S-PwdNeverExpires": 0}, name="g.xml")
        ok(any(v == "FAIL" and s == "A-AuditDC" for v, s, _ in judge(expect, gone, on)), "judge: stale acceptance")

        # 6. honey off: S-PwdNeverExpires must go, unless another tag that is on raises it.
        ok(
            any(v == "FAIL" and s == "honey off" for v, s, _ in judge(expect, base, tag_states(expect, [], ["honey"]))),
            "judge: honey off but its rule stays",
        )
        rows = judge(expect, base, tag_states(expect, ["dup"], ["honey"]))
        ok(not any(v == "FAIL" for v, _, _ in rows), "judge: a shared rule another tag explains")

        # 7. a rule both a tag raises and the baseline accepts cannot prove the tag.
        exp2 = json.loads(json.dumps(expect))
        exp2["accepted"]["A-DC-Spooler"] = "the DCs print"
        sp = rep({"A-AuditDC": 10, "S-PwdNeverExpires": 0, "A-DC-Spooler": 10}, name="s.xml")
        ok(
            ("unprovable", "spooler on", "A-DC-Spooler is also accepted with every tag off")
            in judge(exp2, sp, tag_states(exp2, ["spooler"], [])),
            "judge: unprovable",
        )

        # 8. tag names.
        for args, what in ((["nope"], []), (["spooler"], ["spooler"])):
            try:
                tag_states(expect, args, what)
                ok(False, f"states: refuses {args} {what}")
            except ValueError:
                ok(True, "")

        # 9. diff.
        out = diff(base, rep({"S-PwdNeverExpires": 5, "S-NoPreAuth": 15}, 65, "d.xml"))
        ok("+ S-NoPreAuth (15)" in out and "- A-AuditDC (10)" in out, "diff: added and removed")
        ok("~ S-PwdNeverExpires 0 -> 5" in out and "GlobalScore: 50 -> 65" in out, "diff: points and score")
        ok(diff(base, base) == "no change", "diff: none")

        # 10. check.
        roles = dd / "roles"
        for r in (
            "weakness_asreproast",
            "weakness_spooler",
            "weakness_dup",
            "weakness_kerberoast",
            "honey_credentials",
        ):
            (roles / r).mkdir(parents=True)
        ok(check(expect, roles) == [], f"check: clean ({check(expect, roles)})")
        (roles / "weakness_new").mkdir()
        ok(any("tag new has a role" in p for p in check(expect, roles)), "check: a role with no entry")
        e3 = json.loads(json.dumps(expect))
        e3["tags"]["spooler"]["raises"] = []
        e3["accepted"]["lower-case"] = ""
        e3["release"]["sha256"] = "x"
        probs = check(e3, roles)
        ok(any("raises nothing" in p for p in probs), "check: a tag raising nothing")
        ok(
            any("not a PingCastle rule ID" in p for p in probs) and any("no reason" in p for p in probs),
            "check: acceptances",
        )
        ok(any("sha256" in p for p in probs), "check: release digest")

    # 11. the repository's own file.
    real = check(json.loads(EXPECT.read_text(encoding="utf-8")), ROLES)
    ok(real == [], f"check: ansible/pingcastle.json ({real})")

    for f in failures:
        print(f"FAIL {f}")
    print(f"{'FAIL' if failures else 'PASS'} pingcastle_report.py --self-test ({n} checks)")
    return 1 if failures else 0


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--self-test", action="store_true")
    ap.add_argument("--check", action="store_true", help="hold ansible/pingcastle.json to ansible/roles")
    sub = ap.add_subparsers(dest="cmd")
    s = sub.add_parser("summary")
    s.add_argument("report", type=pathlib.Path)
    d = sub.add_parser("diff")
    d.add_argument("old", type=pathlib.Path)
    d.add_argument("new", type=pathlib.Path)
    a = sub.add_parser("assert")
    a.add_argument("report", type=pathlib.Path)
    a.add_argument("--present", default="", help="tags that were on, comma-separated")
    a.add_argument("--absent", default="", help="tags that were off, comma-separated (honey is on unless named here)")
    args = ap.parse_args(argv)

    if args.self_test:
        return self_test()
    expect = json.loads(EXPECT.read_text(encoding="utf-8"))
    if args.check:
        problems = check(expect, ROLES)
        for p in problems:
            print(f"pingcastle: {p}", file=sys.stderr)
        return 1 if problems else 0
    if args.cmd == "summary":
        print(summary(parse(args.report)))
        return 0
    if args.cmd == "diff":
        print(diff(parse(args.old), parse(args.new)))
        return 0
    if args.cmd == "assert":
        split = lambda v: [t for t in v.split(",") if t]
        try:
            on = tag_states(expect, split(args.present), split(args.absent))
        except ValueError as e:
            print(f"pingcastle: {e}", file=sys.stderr)
            return 2
        rep = parse(args.report)
        rows = judge(expect, rep, on)
        print(
            f"PingCastle {rep['engine']} on {rep['domain']}, {rep['generated'][:16]}, score {rep['scores']['GlobalScore']}."
        )
        print(f"Tags on: {', '.join(t for t, v in sorted(on.items()) if v) or 'none'}.\n")
        print("| Result | Subject | Why |\n| --- | --- | --- |")
        for v, subj, why in rows:
            print(f"| {v} | {subj} | {why} |")
        return 1 if any(v == "FAIL" for v, _, _ in rows) else 0
    ap.print_help()
    return 2


if __name__ == "__main__":
    sys.exit(main())
