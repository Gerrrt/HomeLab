#!/usr/bin/env python3
"""Turn atomics/catalogue.yaml into the steps ansible/atomics.yml runs, and check it.

WHAT THIS IS FOR (ADR-0189). The catalogue names Atomic Red Team tests by
GUID, and the rules the SOC must raise for each. The tests themselves are
upstream's YAML, vendored unmodified into atomics/vendor/. This script is the
one place that reads both: it finds each test, refuses any it cannot run
safely and the same way every time, fills in its input arguments, and hands
the playbook plain command lines. The playbook interprets nothing.

WHAT IT REFUSES, and why each:

  * a vendored file whose sha256 is not the one VENDORED records: someone
    edited upstream's file by hand, and the diff is no longer upstream's;
  * a test that is not for Windows, or whose executor is not command_prompt:
    the lab's endpoints are Windows, and the replay cases are the events a
    test run from cmd.exe produces;
  * a test with dependencies: a prerequisite is a download or an install, and
    a run that fetches whatever upstream links that day is not repeatable.
    The one exception (ADR-0195) is an entry that says `prereqs: check`: then
    each dependency's prereq_command, and only that, is handed to the
    playbook as a check to run on the host before the test. Its
    get_prereq_command is never run, and a test whose check fails is
    recorded as not run. The check must be command_prompt too, and the flag
    on a test with no dependencies is refused, so it cannot go stale;
  * a #{input} with no value, which would run as a literal "#{...}".

THE CHECK (--check, in CI through check_detection_config.sh). The above, for
every entry, and that each rule an entry expects has a replay case in
stacks/soc/wazuh/ruleset/tests/atomics.json tagged with the entry's GUID, so
CI proves the rule still fires on the event the test produces. A case tagged
with a GUID the catalogue does not name fails too: it would test nothing that
is run.

SECRET INPUTS. An entry's `inputs` overrides an argument's default. The
value "@random" stands for a fresh random string, made here at plan time and
never written to the repository; a step that has one is marked secret, and
the playbook hides it from its output. T1136.001's password is one: upstream's
default is public, and the account it makes lives for a minute on a domain
endpoint.

Usage: atomic_plan.py plan [--host H]   the steps, as JSON, on stdout
       atomic_plan.py --check           the catalogue, the files and the cases
       atomic_plan.py --self-test       the fixtures below
"""

from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import re
import secrets
import sys
import tempfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from _deps import require_yaml

REPO = pathlib.Path(__file__).resolve().parent.parent
CATALOGUE = REPO / "atomics" / "catalogue.yaml"
VENDOR = REPO / "atomics" / "vendor"
CASES = REPO / "stacks" / "soc" / "wazuh" / "ruleset" / "tests" / "atomics.json"
EXECUTORS = {"command_prompt"}
INPUT = re.compile(r"#\{([A-Za-z0-9_]+)\}")
# One of ours by its sigma_id, or a stock rule as <integration>/<rule id>: how
# a Wazuh 5.0 finding names the rule that raised it (ADR-0219).
RULE = re.compile(r"^(homelab-[a-z0-9-]+|[a-z0-9-]+/[0-9a-f-]{36})$")


class PlanError(Exception):
    pass


def recorded_hashes(vendor: pathlib.Path) -> dict[str, str]:
    """VENDORED's sha256 block, as {file: hex}."""
    out: dict[str, str] = {}
    inside = False
    for line in (vendor / "VENDORED").read_text(encoding="utf-8").splitlines():
        if line.startswith("sha256:"):
            inside = True
        elif inside and line.startswith("  ") and ":" in line:
            name, digest = line.strip().split(":", 1)
            out[name.strip()] = digest.strip()
        elif inside:
            inside = False
    return out


def find_test(yaml, vendor: pathlib.Path, entry: dict) -> dict:
    technique, guid = entry.get("technique", ""), entry.get("guid", "")
    path = vendor / f"{technique}.yaml"
    if not path.is_file():
        raise PlanError(
            f"{technique}: no vendored {path.name}. Add it to the catalogue, then run scripts/vendor-atomics.sh"
        )
    doc = yaml.safe_load(path.read_text(encoding="utf-8"))
    for test in doc.get("atomic_tests", []):
        if test.get("auto_generated_guid") == guid:
            return test
    raise PlanError(f"{technique}: no test {guid} in {path.name}")


def lines(text: str | None, values: dict[str, str], where: str) -> list[str]:
    if not text:
        return []
    missing = sorted({m for m in INPUT.findall(text) if m not in values})
    if missing:
        raise PlanError(f"{where}: no value for {', '.join(missing)}")
    filled = INPUT.sub(lambda m: values[m.group(1)], text)
    return [ln.rstrip() for ln in filled.splitlines() if ln.strip()]


def make_password() -> str:
    """A random password `net user /add` takes without a prompt: 14 characters
    (over 14 it stops to ask Y/N, and with no console the add aborts), upper,
    lower, digit and symbol for the complexity policy, and nothing cmd.exe
    would read as an option or an operator."""
    return "Aa9!" + secrets.token_hex(5)


def prerequisite_checks(test: dict, entry: dict, values: dict[str, str], where: str) -> list[str]:
    """The command lines that check a test's prerequisites on the host, or [].

    A test with dependencies is refused unless its entry says `prereqs: check`
    (ADR-0195); then only each prereq_command is used, never the
    get_prereq_command that would fetch or install."""
    deps = test.get("dependencies") or []
    mode = entry.get("prereqs")
    if mode not in (None, "check"):
        raise PlanError(f"{where}: prereqs must be check, or left out")
    if not deps:
        if mode:
            raise PlanError(f"{where}: says prereqs: check, and the test has no prerequisites")
        return []
    if mode != "check":
        raise PlanError(
            f"{where}: has prerequisites, which this lab does not fetch (prereqs: check runs only their checks)"
        )
    shell = test.get("dependency_executor_name") or "command_prompt"
    if shell not in EXECUTORS:
        raise PlanError(f"{where}: prerequisite checks run in {shell!r}; only {', '.join(sorted(EXECUTORS))} is run")
    checks: list[str] = []
    for n, dep in enumerate(deps, 1):
        got = lines(dep.get("prereq_command"), values, f"{where} prerequisite {n}")
        if not got:
            raise PlanError(f"{where}: prerequisite {n} has no check")
        checks += got
    return checks


def step(yaml, vendor: pathlib.Path, entry: dict, make_secret=make_password) -> dict:
    """One catalogue entry as the playbook's step: refuses what it cannot run."""
    where = f"{entry.get('technique')} {entry.get('guid')}"
    for key in ("technique", "guid", "host", "expect"):
        if not entry.get(key):
            raise PlanError(f"{where}: no {key}")
    if not all(isinstance(r, str) and RULE.match(r) for r in entry["expect"]):
        raise PlanError(f"{where}: expect must be a list of rule ids, as strings")
    test = find_test(yaml, vendor, entry)
    if "windows" not in (test.get("supported_platforms") or []):
        raise PlanError(f"{where}: not a Windows test")
    executor = test.get("executor") or {}
    if executor.get("name") not in EXECUTORS:
        raise PlanError(f"{where}: executor {executor.get('name')!r}; only {', '.join(sorted(EXECUTORS))} is run")
    values = {k: str(v.get("default", "")) for k, v in (test.get("input_arguments") or {}).items()}
    secret = False
    for k, v in (entry.get("inputs") or {}).items():
        if k not in values:
            raise PlanError(f"{where}: inputs names {k}, which the test does not take")
        if v == "@random":
            values[k], secret = make_secret(), True
        else:
            values[k] = str(v)
    checks = prerequisite_checks(test, entry, values, where)
    return {
        "technique": entry["technique"],
        "guid": entry["guid"],
        "name": test.get("name", ""),
        "host": entry["host"],
        "expect": list(entry["expect"]),
        "commands": lines(executor.get("command"), values, where),
        "cleanup": lines(executor.get("cleanup_command"), values, f"{where} cleanup"),
        "checks": checks,
        "secret": secret,
    }


def replayed_rules(cases: pathlib.Path) -> dict[str, set[str]]:
    """{test GUID: the rules its replay cases expect}, a stock rule as <integration>/<rule id>.

    scripts/attack_layer.py reads this too, so both mean the same by "replayed"."""
    tested: dict[str, set[str]] = {}
    for c in json.loads(cases.read_text(encoding="utf-8")).get("cases", []):
        if c.get("atomic"):
            mine = c.get("expect") or []
            rules = tested.setdefault(c["atomic"], set())
            rules.update([mine] if isinstance(mine, str) else mine)
            rules.update(f"{w['integration']}/{w['rule']}" for w in c.get("expect_standard", []))
    return tested


def check(yaml, catalogue: pathlib.Path, vendor: pathlib.Path, cases: pathlib.Path) -> list[str]:
    errors: list[str] = []
    recorded = recorded_hashes(vendor) if (vendor / "VENDORED").is_file() else {}
    if not recorded:
        errors.append(f"{vendor}/VENDORED records no sha256")
    for name, digest in recorded.items():
        path = vendor / name
        if not path.is_file():
            errors.append(f"VENDORED names {name}, which is not there")
        elif hashlib.sha256(path.read_bytes()).hexdigest() != digest:
            errors.append(f"{name} is not the file VENDORED records: re-vendor, do not edit it")
    entries = (yaml.safe_load(catalogue.read_text(encoding="utf-8")) or {}).get("atomics") or []
    if not entries:
        errors.append("the catalogue names no atomics")
    tested = replayed_rules(cases)
    seen = set()
    for entry in entries:
        guid = entry.get("guid")
        if guid in seen:
            errors.append(f"{guid} is in the catalogue twice")
        seen.add(guid)
        if f"{entry.get('technique')}.yaml" not in recorded:
            errors.append(f"{entry.get('technique')}: not in VENDORED. Run scripts/vendor-atomics.sh")
        try:
            s = step(yaml, vendor, entry, make_secret=lambda: "x")
        except PlanError as e:
            errors.append(str(e))
            continue
        for rule in s["expect"]:
            if rule not in tested.get(guid, set()):
                errors.append(f"{s['technique']}: expects {rule}, and no case in {cases.name} replays it")
    for guid in sorted(set(tested) - seen):
        errors.append(f"{cases.name} has cases for {guid}, which the catalogue does not run")
    return errors


def self_test() -> int:
    yaml = require_yaml()
    failed = 0

    def expect(cond: bool, what: str) -> None:
        nonlocal failed
        print(f"{'PASS' if cond else 'FAIL'} {what}")
        failed += not cond

    test = {
        "name": "t",
        "auto_generated_guid": "g1",
        "supported_platforms": ["windows"],
        "input_arguments": {"user": {"default": "u1"}, "pw": {"default": "p1"}},
        "executor": {
            "name": "command_prompt",
            "command": "net user /add #{user} #{pw}\n\nwhoami\n",
            "cleanup_command": "net user /del #{user}\n",
        },
    }
    with tempfile.TemporaryDirectory() as tmp:
        root = pathlib.Path(tmp)
        vendor = root / "vendor"
        vendor.mkdir()

        def write(tests: list[dict], cases: list[dict], entries: list[dict], vendored: str | None = None) -> None:
            body = yaml.safe_dump({"attack_technique": "T9999", "atomic_tests": tests})
            (vendor / "T9999.yaml").write_text(body, encoding="utf-8")
            digest = hashlib.sha256(body.encode()).hexdigest()
            (vendor / "VENDORED").write_text(
                vendored or f"commit: x\nsha256:\n  T9999.yaml: {digest}\n", encoding="utf-8"
            )
            (root / "c.json").write_text(json.dumps({"cases": cases}), encoding="utf-8")
            (root / "cat.yaml").write_text(yaml.safe_dump({"atomics": entries}), encoding="utf-8")

        entry = {"technique": "T9999", "guid": "g1", "host": "carbuncle", "expect": ["homelab-x"]}
        case = {"atomic": "g1", "expect": "homelab-x"}
        run = lambda: check(yaml, root / "cat.yaml", vendor, root / "c.json")

        write([test], [case], [entry])
        expect(run() == [], "a good catalogue passes")
        s = step(yaml, vendor, entry)
        expect(s["commands"] == ["net user /add u1 p1", "whoami"], "inputs filled from defaults, blank lines dropped")
        expect(s["cleanup"] == ["net user /del u1"] and not s["secret"], "cleanup filled, not secret")
        pw = make_password()
        expect(
            len(pw) <= 14 and pw != make_password() and all(c.isalnum() or c == "!" for c in pw),
            "the random password is 14 characters or fewer, fresh each time, and cmd-safe",
        )
        s = step(yaml, vendor, dict(entry, inputs={"pw": "@random"}), make_secret=lambda: "R")
        expect(
            s["commands"][0] == "net user /add u1 R" and s["secret"],
            "@random replaces the input and marks the step secret",
        )

        write([test], [], [entry])
        expect(any("no case" in e for e in run()), "an expected rule with no replay case fails")
        write([test], [case, {"atomic": "g9", "expect": "homelab-y"}], [entry])
        expect(any("g9" in e for e in run()), "a case for a test nobody runs fails")
        write([test], [case], [entry], vendored="commit: x\nsha256:\n  T9999.yaml: 00\n")
        expect(any("not the file VENDORED" in e for e in run()), "a hand-edited vendored file fails")
        dep = {"description": "d", "prereq_command": "WHERE #{user}.exe >NUL 2>&1\n", "get_prereq_command": "fetch"}
        write([dict(test, dependencies=[dep])], [case], [entry])
        expect(any("prerequisites, which" in e for e in run()), "a test with prerequisites is refused")
        checked = dict(entry, prereqs="check")
        write([dict(test, dependencies=[dep])], [case], [checked])
        expect(run() == [], "prereqs: check admits a test with a cmd prerequisite")
        s = step(yaml, vendor, checked)
        expect(
            s["checks"] == ["WHERE u1.exe >NUL 2>&1"] and "fetch" not in json.dumps(s),
            "only the check is planned, inputs filled, and the fetch never is",
        )
        write([dict(test, dependencies=[dep], dependency_executor_name="powershell")], [case], [checked])
        expect(any("checks run in 'powershell'" in e for e in run()), "a PowerShell prerequisite check is refused")
        write([dict(test, dependencies=[dict(dep, prereq_command="")])], [case], [checked])
        expect(any("has no check" in e for e in run()), "a prerequisite with no check is refused")
        write([test], [case], [checked])
        expect(any("has no prerequisites" in e for e in run()), "prereqs: check on a test without any fails")
        write([dict(test, dependencies=[dep])], [case], [dict(entry, prereqs="fetch")])
        expect(any("prereqs must be check" in e for e in run()), "any other prereqs value fails")
        write([dict(test, executor=dict(test["executor"], name="powershell"))], [case], [entry])
        expect(any("executor" in e for e in run()), "a non-cmd executor is refused")
        write([dict(test, supported_platforms=["linux"])], [case], [entry])
        expect(any("not a Windows test" in e for e in run()), "a non-Windows test is refused")
        write([dict(test, input_arguments={})], [case], [entry])
        expect(any("no value for pw, user" in e for e in run()), "an input with no value is refused")
        write([test], [case], [dict(entry, guid="g2")])
        expect(any("no test g2" in e for e in run()), "a GUID not in the vendored file fails")
        write([test], [case], [dict(entry, expect=[92036])])
        expect(any("rule ids, as strings" in e for e in run()), "a rule id that is not a string fails")
        write([test], [case], [dict(entry, expect=["92036"])])
        expect(any("rule ids, as strings" in e for e in run()), "a 4.14 rule number is refused")
        stock = "windows-sysmon/e7dab51d-f393-5402-b943-bd293ac8cf7a"
        std = {
            "atomic": "g1",
            "expect": None,
            "expect_standard": [{"integration": "windows-sysmon", "rule": stock[15:]}],
        }
        write([test], [std], [dict(entry, expect=[stock])])
        expect(run() == [], "a stock rule is replayed by a case's expect_standard")
        write([test], [dict(case, expect=["homelab-x", "homelab-z"])], [dict(entry, expect=["homelab-x", "homelab-z"])])
        expect(run() == [], "a case that expects several rules replays each")
        write([test], [case], [entry, entry])
        expect(any("twice" in e for e in run()), "a test listed twice fails")
    expect(check(yaml, CATALOGUE, VENDOR, CASES) == [], "the repository's own catalogue passes")
    return 1 if failed else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("command", nargs="?", choices=["plan"])
    ap.add_argument("--host", help="only the steps for this inventory host")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    yaml = require_yaml()
    if args.check:
        errors = check(yaml, CATALOGUE, VENDOR, CASES)
        for e in errors:
            print(f"FAIL {e}")
        if not errors:
            print("atomics: catalogue, vendored files and replay cases agree")
        return 1 if errors else 0
    if args.command != "plan":
        ap.error("say plan, --check or --self-test")
    errors = check(yaml, CATALOGUE, VENDOR, CASES)
    if errors:
        for e in errors:
            print(f"FAIL {e}", file=sys.stderr)
        return 1
    entries = yaml.safe_load(CATALOGUE.read_text(encoding="utf-8"))["atomics"]
    steps = [step(yaml, VENDOR, e) for e in entries if not args.host or e["host"] == args.host]
    json.dump(steps, sys.stdout, indent=1)
    print()
    return 0


if __name__ == "__main__":
    sys.exit(main())
