#!/usr/bin/env python3
"""Write the ATT&CK Navigator layer of what this estate detects, from the rules themselves.

WHAT IT IS FOR (ADR-0190). "What does the SOC see?" had no answer short of
reading every rule file. The detections already say which techniques they
are for, or can: the Wazuh rules carry mitre ids, and a Loki rule can carry
an `attack` annotation. This collects them into one layer for the MITRE ATT&CK
Navigator, docs/attack/layer.json, and a table, docs/attack/coverage.md, both
written from the files and never by hand, like gen_docs.py's tables.

WHAT A SCORE MEANS. Each technique gets the highest of:

  1  configured: a rule names it, and nothing proves the rule fires;
  2  proved in CI: a rule naming it fires on a replayed or fixture event
     (a Wazuh rule with a case in stacks/soc/wazuh/ruleset/tests/*.json, a
     Loki rule with a firing case in stacks/*/loki/tests/*.test.yaml), or an
     Atomic Red Team test in atomics/catalogue.yaml is for it and every rule
     the test expects is replayed;
  3  seen on the lab: a recorded exercise in docs/exercises/ lists it. A
     recovery drill's techniques are the damage it recovers from, not
     something it detected, so its row is left out.

A score is a claim about evidence, not about how good the detection is. A
level-3 generic rule proved in CI scores the same as a specific one, and the
comment on each technique says which rules and what they are.

THE TECHNIQUE LIST. docs/attack/enterprise-techniques.tsv is every current
(not revoked, not deprecated) Enterprise technique of one ATT&CK release, made
by --refresh from MITRE's STIX bundle at that version, with the bundle's
sha256 in its header and a second over the rows themselves, so a row added or
changed by hand fails. An ID a rule names that is not in it fails: a typo, or a
technique MITRE revoked, would otherwise score a cell that does not exist.

Usage: attack_layer.py                       rewrite layer.json and coverage.md
       attack_layer.py --check               fail if either is stale, or an ID is unknown
       attack_layer.py --refresh VERSION     rewrite the technique list from MITRE (network)
       attack_layer.py --self-test           the fixtures below
"""

from __future__ import annotations

import argparse
import datetime as dt
import difflib
import hashlib
import json
import pathlib
import re
import sys
import tempfile
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from _deps import require_yaml
from atomic_plan import replayed_rules

REPO = pathlib.Path(__file__).resolve().parent.parent
OUT = REPO / "docs" / "attack"
TECHNIQUES = OUT / "enterprise-techniques.tsv"
STIX = "https://raw.githubusercontent.com/mitre-attack/attack-stix-data/master/enterprise-attack/enterprise-attack-{v}.json"
NAVIGATOR = "5.3.2"
ID = re.compile(r"^T[0-9]{4}(\.[0-9]{3})?$")
ANY_ID = re.compile(r"\bT[0-9]{4}(?:\.[0-9]{3})?\b")
SCORES = {1: "configured", 2: "proved in CI", 3: "seen on the lab"}
COLOURS = ["#ffffff", "#fde68a", "#86efac", "#15803d"]


class LayerError(Exception):
    pass


# --- the technique list ------------------------------------------------------


def rows_sha256(rows: list[str]) -> str:
    return hashlib.sha256("\n".join(rows).encode()).hexdigest()


def read_techniques(path: pathlib.Path) -> tuple[str, dict[str, tuple[str, list[str]]]]:
    """(ATT&CK version, {id: (name, tactics)}) from the TSV, if its rows are as --refresh wrote them."""
    version, recorded, rows = "", "", []
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.startswith("# attack:"):
            version = line.split(":", 1)[1].strip()
        elif line.startswith("# rows-sha256:"):
            recorded = line.split(":", 1)[1].strip()
        elif line and not line.startswith("#"):
            rows.append(line)
    if not version or not rows:
        raise LayerError(f"{path}: no '# attack:' version or no techniques")
    if rows_sha256(rows) != recorded:
        raise LayerError(f"{path}: edited by hand, its rows are not the '# rows-sha256:' ones. Run --refresh {version}")
    out = {}
    for row in rows:
        tid, name, tactics = row.split("\t")
        out[tid] = (name, tactics.split(",") if tactics else [])
    return version, out


def techniques_from_stix(bundle: dict) -> dict[str, tuple[str, list[str]]]:
    out = {}
    for o in bundle.get("objects", []):
        if o.get("type") != "attack-pattern" or o.get("revoked") or o.get("x_mitre_deprecated"):
            continue
        ref = [r for r in o.get("external_references", []) if r.get("source_name") == "mitre-attack"]
        if not ref or not ID.match(ref[0].get("external_id", "")):
            continue
        tactics = [
            p["phase_name"] for p in o.get("kill_chain_phases", []) if p.get("kill_chain_name") == "mitre-attack"
        ]
        out[ref[0]["external_id"]] = (o["name"].replace("\t", " "), tactics)
    return out


def write_techniques(path: pathlib.Path, version: str, url: str, raw: bytes) -> int:
    techs = techniques_from_stix(json.loads(raw))
    if not techs:
        raise LayerError(f"{url}: no techniques in the bundle")
    rows = [f"{t}\t{n}\t{','.join(tac)}" for t, (n, tac) in sorted(techs.items())]
    lines = [
        "# Every current Enterprise ATT&CK technique, written by scripts/attack_layer.py --refresh.",
        "# Do not edit: refresh to a newer release instead (ADR-0190).",
        f"# attack: {version}",
        f"# source: {url}",
        f"# sha256: {hashlib.sha256(raw).hexdigest()}",
        f"# rows-sha256: {rows_sha256(rows)}",
        f"# fetched: {dt.datetime.now(dt.UTC).date().isoformat()}",
    ]
    path.write_text("\n".join(lines + rows) + "\n", encoding="utf-8")
    return len(techs)


# --- the evidence ------------------------------------------------------------


def wazuh(root: pathlib.Path) -> list[dict]:
    """One entry per (technique, rule) in the Wazuh 5.0 ruleset, proved when a case expects the rule.

    A rule's mitre block lists techniques and subtechniques; each technique is
    counted only where none of its subtechniques is, so a rule for T1558.003
    scores that cell and not T1558 too. A case's "expect" is a sigma_id, a list
    of them or null (scripts/wazuh5_ruleset.py).
    """
    ruleset = root / "stacks/soc/wazuh/ruleset"
    expected: set[str] = set()
    for case_file in sorted((ruleset / "tests").glob("*.json")):
        for c in json.loads(case_file.read_text(encoding="utf-8")).get("cases", []):
            e = c.get("expect")
            expected.update(e if isinstance(e, list) else [e] if e else [])
    out = []
    for path in sorted((ruleset / "rules").glob("*.json")):
        r = json.loads(path.read_text(encoding="utf-8"))
        if not r.get("enabled", True):
            continue
        sid = r.get("sigma_id") or path.stem
        title = " ".join(re.sub(r"\{\{[^}]*\}\}", "...", (r.get("metadata") or {}).get("title", "")).split())
        mitre = r.get("mitre") or {}
        subs = [str(t) for t in (mitre.get("subtechnique") or {}).get("id") or []]
        ids = subs + [
            str(t)
            for t in (mitre.get("technique") or {}).get("id") or []
            if not any(s.startswith(f"{t}.") for s in subs)
        ]
        for t in ids:
            out.append(
                {
                    "technique": str(t).strip(),
                    "source": f"Wazuh {sid}",
                    "what": title,
                    "score": 2 if sid in expected else 1,
                }
            )
    return out


def loki(root: pathlib.Path, yaml) -> list[dict]:
    """One entry per (technique, alert) for Loki rules with an `attack` annotation."""
    firing = set()
    for tests in sorted(root.glob("stacks/*/loki/tests/*.test.yaml")):
        for case in (yaml.safe_load(tests.read_text(encoding="utf-8")) or {}).get("tests", []) or []:
            if case.get("expect"):
                firing.add(case.get("alert"))
    out = []
    for path in sorted(root.glob("stacks/*/loki/rules/*.rules.yaml")):
        for group in (yaml.safe_load(path.read_text(encoding="utf-8")) or {}).get("groups", []) or []:
            for rule in group.get("rules", []) or []:
                ids = str((rule.get("annotations") or {}).get("attack") or "")
                for tid in [s.strip() for s in ids.split(",") if s.strip()]:
                    out.append(
                        {
                            "technique": tid,
                            "source": f"Loki {rule.get('alert')}",
                            "what": " ".join(str((rule.get("annotations") or {}).get("summary", "")).split()),
                            "score": 2 if rule.get("alert") in firing else 1,
                        }
                    )
    return out


def atomics(root: pathlib.Path, yaml) -> list[dict]:
    """One entry per catalogue test (ADR-0189) whose every expected rule is replayed.

    The technique is the test's own, so this scores one whose rule carries no
    ATT&CK id here: a stock Wazuh rule is not in the ruleset wazuh() reads. A
    test with a rule not replayed adds nothing; atomic_plan.py --check fails it.
    """
    catalogue = root / "atomics/catalogue.yaml"
    if not catalogue.is_file():
        return []
    replayed = replayed_rules(root / "stacks/soc/wazuh/ruleset/tests/atomics.json")
    out = []
    for a in (yaml.safe_load(catalogue.read_text(encoding="utf-8")) or {}).get("atomics") or []:
        rules = a.get("expect") or []
        if rules and set(rules) <= replayed.get(a["guid"], set()):
            out.append(
                {
                    "technique": a["technique"],
                    "source": f"atomic {a['guid'][:8]}",
                    "what": f"raises {', '.join(rules)} on {a['host']}",
                    "score": 2,
                }
            )
    return out


def exercises(root: pathlib.Path) -> list[dict]:
    """Techniques in the exercises index, recovery drills left out.

    The Techniques cell is split on `;`, and a part marked "(not detected)" is
    left out: a technique the exercise ran but nothing caught is not evidence of
    detection, so it must not score.
    """
    index = root / "docs/exercises/README.md"
    if not index.is_file():
        return []
    out = []
    for line in index.read_text(encoding="utf-8").splitlines():
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cells) != 4 or not re.match(r"^\d{4}-\d{2}-\d{2}$", cells[0]) or "recovery" in cells[2].lower():
            continue
        for part in cells[2].split(";"):
            if "not detected" in part.lower():
                continue
            for tid in ANY_ID.findall(part):
                out.append({"technique": tid, "source": f"exercise {cells[0]}", "what": cells[3], "score": 3})
    return out


def collect(root: pathlib.Path, yaml, known: dict[str, tuple[str, list[str]]]) -> dict[str, list[dict]]:
    by_tech: dict[str, list[dict]] = {}
    unknown = []
    for e in wazuh(root) + loki(root, yaml) + atomics(root, yaml) + exercises(root):
        if not ID.match(e["technique"]) or e["technique"] not in known:
            unknown.append(f"{e['source']} names {e['technique']!r}, not a current technique in {TECHNIQUES.name}")
            continue
        by_tech.setdefault(e["technique"], []).append(e)
    if unknown:
        raise LayerError("\n".join(unknown))
    return by_tech


# --- the outputs -------------------------------------------------------------


def layer(version: str, known: dict, by_tech: dict[str, list[dict]]) -> str:
    techniques = []
    for tid, evidence in sorted(by_tech.items()):
        score = max(e["score"] for e in evidence)
        techniques.append(
            {
                "techniqueID": tid,
                "score": score,
                "comment": "; ".join(f"{e['source']} ({SCORES[e['score']]}): {e['what']}" for e in evidence),
                "enabled": True,
                "showSubtechniques": False,
            }
        )
    doc = {
        "name": "Elysian detection coverage",
        "versions": {"attack": version.split(".")[0], "navigator": NAVIGATOR, "layer": "4.5"},
        "domain": "enterprise-attack",
        "description": (
            "Written by scripts/attack_layer.py from the rules in Gerrrt/HomeLab (ADR-0190). "
            "1 = a rule names it; 2 = the rule is proved in CI on a replayed or fixture event; "
            "3 = seen on the lab in a recorded exercise."
        ),
        "sorting": 3,
        "layout": {"layout": "side", "showID": True, "showName": True, "expandedSubtechniques": "annotated"},
        "hideDisabled": False,
        "techniques": techniques,
        "gradient": {"colors": COLOURS, "minValue": 0, "maxValue": 3},
        "legendItems": [{"label": f"{k}: {v}", "color": COLOURS[k]} for k, v in SCORES.items()],
        "showTacticRowBackground": False,
        "selectTechniquesAcrossTactics": True,
        "selectSubtechniquesWithParent": False,
        "selectVisibleTechniques": False,
    }
    return json.dumps(doc, indent=2) + "\n"


def table(version: str, known: dict, by_tech: dict[str, list[dict]]) -> str:
    counts = {s: sum(1 for ev in by_tech.values() if max(e["score"] for e in ev) == s) for s in SCORES}
    rows = [
        "# ATT&CK coverage",
        "",
        "<!-- Written by scripts/attack_layer.py from the rules. Do not edit: change a rule's",
        "     mitre ids or `attack` annotation, or atomics/catalogue.yaml, then run the",
        "     script (ADR-0190). -->",
        "",
        f"Against Enterprise ATT&CK {version}. What a score means, and how to open",
        "[`layer.json`](layer.json) in the Navigator, is in [README.md](README.md).",
        "",
        f"{len(by_tech)} techniques: " + ", ".join(f"{counts[s]} {SCORES[s]}" for s in SCORES) + ".",
        "",
        "| Technique | Name | Tactics | Score | Evidence |",
        "| --- | --- | --- | --- | --- |",
    ]
    for tid, evidence in sorted(by_tech.items()):
        name, tactics = known[tid]
        score = max(e["score"] for e in evidence)
        ev = "<br>".join(f"{e['source']}, {SCORES[e['score']]}" for e in evidence)
        rows.append(f"| {tid} | {name} | {', '.join(tactics)} | {score} | {ev} |")
    return "\n".join(rows) + "\n"


def outputs(root: pathlib.Path, yaml, techniques: pathlib.Path) -> dict[pathlib.Path, str]:
    version, known = read_techniques(techniques)
    by_tech = collect(root, yaml, known)
    out = root / "docs" / "attack"
    return {out / "layer.json": layer(version, known, by_tech), out / "coverage.md": table(version, known, by_tech)}


def run(root: pathlib.Path, yaml, techniques: pathlib.Path, write: bool) -> int:
    try:
        want = outputs(root, yaml, techniques)
    except LayerError as e:
        print(f"FAIL {e}", file=sys.stderr)
        return 1
    stale = 0
    for path, text in want.items():
        have = path.read_text(encoding="utf-8") if path.is_file() else ""
        if have == text:
            continue
        if write:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding="utf-8")
            print(f"wrote {path.relative_to(root)}")
        else:
            stale += 1
            rel = str(path.relative_to(root))
            sys.stdout.writelines(difflib.unified_diff(have.splitlines(True), text.splitlines(True), rel, rel, n=1))
    if stale:
        print(f"\n{stale} file(s) in docs/attack/ are stale: run scripts/attack_layer.py", file=sys.stderr)
        return 1
    if not write:
        print("attack layer: docs/attack/ matches the rules")
    return 0


# --- self-test ---------------------------------------------------------------


def self_test() -> int:
    yaml = require_yaml()
    failed = 0

    def expect(cond: bool, what: str) -> None:
        nonlocal failed
        print(f"{'PASS' if cond else 'FAIL'} {what}")
        failed += not cond

    bundle = {
        "objects": [
            {
                "type": "attack-pattern",
                "name": "Brute Force",
                "external_references": [{"source_name": "mitre-attack", "external_id": "T1110"}],
                "kill_chain_phases": [{"kill_chain_name": "mitre-attack", "phase_name": "credential-access"}],
            },
            {
                "type": "attack-pattern",
                "name": "Kerberoasting",
                "external_references": [{"source_name": "mitre-attack", "external_id": "T1558.003"}],
                "kill_chain_phases": [{"kill_chain_name": "mitre-attack", "phase_name": "credential-access"}],
            },
            {
                "type": "attack-pattern",
                "name": "Old",
                "revoked": True,
                "external_references": [{"source_name": "mitre-attack", "external_id": "T1000"}],
            },
            {
                "type": "attack-pattern",
                "name": "Gone",
                "x_mitre_deprecated": True,
                "external_references": [{"source_name": "mitre-attack", "external_id": "T1001"}],
            },
            {"type": "malware", "name": "x"},
        ]
    }
    with tempfile.TemporaryDirectory() as tmp:
        root = pathlib.Path(tmp)
        tsv = root / "t.tsv"
        n = write_techniques(tsv, "20.1", "https://example/x.json", json.dumps(bundle).encode())
        version, known = read_techniques(tsv)
        expect(n == 2 and set(known) == {"T1110", "T1558.003"}, "revoked and deprecated techniques are left out")
        expect(
            version == "20.1" and "# sha256:" in tsv.read_text(), "the list records its version and the bundle's sha256"
        )
        written = tsv.read_text()
        unhashed = "".join(line for line in written.splitlines(keepends=True) if "rows-sha256" not in line)
        for what, text in (
            ("a row added by hand", written + "T9999\tMade up\timpact\n"),
            ("a row changed by hand", written.replace("credential-access", "impact")),
            ("a list with no hash of its rows", unhashed),
        ):
            tsv.write_text(text)
            try:
                read_techniques(tsv)
                expect(False, f"{what} fails")
            except LayerError as e:
                expect("edited by hand" in str(e), f"{what} fails")
        tsv.write_text(written)

        rules = root / "stacks/soc/wazuh/ruleset/rules"
        tests = root / "stacks/soc/wazuh/ruleset/tests"
        lrules = root / "stacks/o/loki/rules"
        ltests = root / "stacks/o/loki/tests"
        for d in (rules, tests, lrules, ltests, root / "docs/exercises"):
            d.mkdir(parents=True)

        def write(
            wazuh_ids=("T1558.003",), loki_attack="T1110", cases=("homelab-100120",), loki_fires=True, ex="", on=True
        ):
            mitre = {
                "technique": {"id": [t for t in wazuh_ids if "." not in t]},
                "subtechnique": {"id": [t for t in wazuh_ids if "." in t]},
            }
            rule = {"sigma_id": "homelab-100120", "enabled": on, "metadata": {"title": "a  ticket by {{user.name}}"}}
            (rules / "homelab-100120.json").write_text(json.dumps({**rule, "mitre": mitre}), encoding="utf-8")
            (tests / "c.json").write_text(json.dumps({"cases": [{"expect": c} for c in cases]}), encoding="utf-8")
            rule = {"alert": "SshBruteForce", "expr": "x", "annotations": {"summary": "brute"}}
            if loki_attack:
                rule["annotations"]["attack"] = loki_attack
            (lrules / "s.rules.yaml").write_text(
                yaml.safe_dump({"groups": [{"name": "g", "rules": [rule]}]}), encoding="utf-8"
            )
            case = {"alert": "SshBruteForce", "expect": [{"host": "a"}] if loki_fires else []}
            (ltests / "s.test.yaml").write_text(yaml.safe_dump({"tests": [case]}), encoding="utf-8")
            (root / "docs/exercises/README.md").write_text(
                "| Date | Exercise | Techniques | Result |\n| --- | --- | --- | --- |\n" + ex, encoding="utf-8"
            )

        def scores() -> dict[str, int]:
            doc = json.loads(outputs(root, yaml, tsv)[root / "docs/attack/layer.json"])
            return {t["techniqueID"]: t["score"] for t in doc["techniques"]}

        write()
        expect(scores() == {"T1110": 2, "T1558.003": 2}, "a rule with a firing case scores 2")
        write(cases=(), loki_fires=False)
        expect(scores() == {"T1110": 1, "T1558.003": 1}, "a rule nothing proves scores 1")
        write(ex="| 2026-12-07 | [x](x.md) | T1558.003 | seen |\n| 2026-12-04 | [d](d.md) | T1110 (recovery) | ok |\n")
        expect(scores() == {"T1110": 2, "T1558.003": 3}, "an exercise scores 3; a recovery drill's row does not count")
        write(cases=(), loki_fires=False, ex="| 2026-12-15 | [k](k.md) | T1558.003; T1110 (not detected) | x |\n")
        expect(scores() == {"T1110": 1, "T1558.003": 3}, "a technique marked (not detected) after a ; does not count")
        write(loki_attack=None)
        expect(scores() == {"T1558.003": 2}, "a Loki rule with no annotation adds nothing")
        write(loki_attack="T1110, T1558.003")
        expect(scores() == {"T1110": 2, "T1558.003": 2}, "an annotation can name several techniques")
        write(wazuh_ids=("T1558", "T1558.003", "T1110"))
        expect(scores() == {"T1110": 2, "T1558.003": 2}, "a technique counts only where none of its subtechniques is")
        write(cases=(["homelab-100120", "other"],), loki_fires=False)
        expect(scores() == {"T1110": 1, "T1558.003": 2}, "a case expecting a list of rules proves each")
        write(on=False, loki_fires=False)
        expect(scores() == {"T1110": 1}, "a disabled rule adds nothing")
        write(wazuh_ids=("T9999",))
        try:
            outputs(root, yaml, tsv)
            expect(False, "an unknown technique fails")
        except LayerError as e:
            expect("Wazuh homelab-100120 names 'T9999'" in str(e), "an unknown technique fails, naming the rule")
        write(wazuh_ids=("T1000",))
        try:
            outputs(root, yaml, tsv)
            expect(False, "a revoked technique fails")
        except LayerError:
            expect(True, "a revoked technique fails")

        catalogue = root / "atomics/catalogue.yaml"
        catalogue.parent.mkdir()

        def write_atomic(expected=("homelab-x",), case=None, tid="T1558.003"):
            entry = {"technique": tid, "guid": "0123456789", "host": "carbuncle", "expect": list(expected)}
            catalogue.write_text(yaml.safe_dump({"atomics": [entry]}), encoding="utf-8")
            case = {"atomic": "0123456789", "expect": "homelab-x", **(case or {})}
            (tests / "atomics.json").write_text(json.dumps({"cases": [case]}), encoding="utf-8")

        write(wazuh_ids=(), loki_attack=None)
        write_atomic()
        doc = json.loads(outputs(root, yaml, tsv)[root / "docs/attack/layer.json"])
        expect(scores() == {"T1558.003": 2}, "a replayed atomic scores 2 where no rule names the technique")
        expect(
            [t["comment"] for t in doc["techniques"]]
            == ["atomic 01234567 (proved in CI): raises homelab-x on carbuncle"],
            "an atomic's evidence names its test, its rules and its host",
        )
        stock = {"expect": None, "expect_standard": [{"integration": "windows-sysmon", "rule": "r1"}]}
        write_atomic(expected=("windows-sysmon/r1",), case=stock)
        expect(scores() == {"T1558.003": 2}, "an atomic that expects a stock rule counts when it is replayed")
        write_atomic(expected=("homelab-x", "homelab-y"))
        expect(scores() == {}, "an atomic with one expected rule not replayed adds nothing")
        write_atomic(expected=())
        expect(scores() == {}, "an atomic that expects nothing adds nothing")
        write_atomic(case={"atomic": "another"})
        expect(scores() == {}, "a case for another test does not prove an atomic")
        write_atomic()
        write(wazuh_ids=(), loki_attack=None, ex="| 2026-12-31 | [a](a.md) | T1558.003 | seen |\n")
        expect(scores() == {"T1558.003": 3}, "an exercise still lifts an atomic's technique to 3")
        write_atomic(tid="T9999")
        try:
            outputs(root, yaml, tsv)
            expect(False, "an atomic with an unknown technique fails, naming it")
        except LayerError as e:
            expect("atomic 01234567 names 'T9999'" in str(e), "an atomic with an unknown technique fails, naming it")
        catalogue.unlink()
        write(wazuh_ids=(), loki_attack=None)
        expect(scores() == {}, "no catalogue adds nothing")
        (tests / "atomics.json").unlink()

        write()
        doc = json.loads(outputs(root, yaml, tsv)[root / "docs/attack/layer.json"])
        expect(
            doc["versions"] == {"attack": "20", "navigator": NAVIGATOR, "layer": "4.5"}
            and doc["domain"] == "enterprise-attack",
            "the layer says ATT&CK 20, layer format 4.5",
        )
        expect(
            "a ticket by ..." in doc["techniques"][1]["comment"],
            "the comment carries the rule's title, whitespace folded and placeholders elided",
        )
        md = outputs(root, yaml, tsv)[root / "docs/attack/coverage.md"]
        expect(
            "| T1558.003 | Kerberoasting | credential-access | 2 |" in md,
            "the table names the technique and its tactics",
        )
        expect(run(root, yaml, tsv, write=False) == 1, "--check fails before the files are written")
        expect(run(root, yaml, tsv, write=True) == 0 and run(root, yaml, tsv, write=False) == 0, "and passes after")
        write(cases=())
        expect(run(root, yaml, tsv, write=False) == 1, "--check fails when a rule's evidence changes")
    expect(run(REPO, yaml, TECHNIQUES, write=False) == 0, "the repository's own docs/attack/ is current")
    return 1 if failed else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--refresh", metavar="VERSION")
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    if args.refresh:
        if not re.match(r"^[0-9]+\.[0-9]+$", args.refresh):
            ap.error("--refresh takes an ATT&CK release such as 20.1")
        url = STIX.format(v=args.refresh)
        with urllib.request.urlopen(url, timeout=120) as resp:
            raw = resp.read()
        n = write_techniques(TECHNIQUES, args.refresh, url, raw)
        print(f"wrote {TECHNIQUES.relative_to(REPO)}: {n} techniques from ATT&CK {args.refresh}")
        return 0
    return run(REPO, require_yaml(), TECHNIQUES, write=not args.check)


if __name__ == "__main__":
    sys.exit(main())
