#!/usr/bin/env python3
"""Load the lab's own Wazuh 5.0 detections into an indexer, and prove them by replay.

On 4.x the lab's rules were a file the manager mounted. On 5.0 (ADR-0219) a
rule is a Sigma document in the indexer, created through its Content Manager
API in a draft space and promoted to test, where logtest runs it, then to
custom, where a detector turns matches into findings. Nothing on the host
reads a file. This script is the bridge: stacks/soc/wazuh/ruleset/ is the
source, and the indexer is made to hold exactly that, but for decoders the
files no longer name (load, below).

    ruleset/integration.json   the integration every rule belongs to; its
                               title is each rule's logsource.product
    ruleset/decoders/*.json    custom-space decoders; the first is the root
    ruleset/rules/*.json       one Sigma rule per file, named for its sigma_id
    ruleset/tests/*.json       replay cases (scripts/wazuh_rule_cases.py's format)

Commands:

  check    Static, no indexer: the files parse, every rule names the
           integration, the regexes are ones the 5.0 rule engine runs as
           written, every rule has a case that must fire it, the honey
           rules watch the account ansible makes (ADR-0188), the reuse
           rule names every weakness tag's account (#2324), the relay
           rule's addresses are the inventory's (#2433).
  load     Make the draft space match the files: create and update
           decoders and rules, and delete rules the files no longer name (a
           decoder removed from decoders/ is not deleted, and stays in the
           draft space until it is removed by hand), point the draft
           policy's root decoder at ours, promote draft to
           test, replay every case, and only if all pass promote test to
           custom and point the detector at the custom rules.
  replay   The replay alone, against what the test space holds now.

How a case is replayed. Each is made into what an agent sends, a Windows
event's XML or a Linux audit event's records (scripts/wazuh_rule_cases.py's
message), and normalized twice, as the
manager does with every event: by the standard space, and by the test space,
whose root decoder keeps only the directory events the standard decoder
strips. Each normalized event that comes out is run through detection with
this integration's rules. A case passes when the set of our rules that fire
is exactly its "expect" (a sigma_id, a list of them, or null for none), and
every rule in "expect_standard" ({"integration": title, "rule": id}) fires
from the standard integration of that title. The indexer's logtest and its
detectors were measured to match regexes the same way (a search, anchors
honoured, no inline flags; stacks/scratch/README.md), so a case that passes
here is a finding there.

Transport. Every call runs curl inside the indexer container as the admin
certificate the stack mounts, so no password is read, typed or printed:

  docker exec -i CONTAINER curl ... --cert admin.pem --key admin-key.pem

Usage:
  scripts/wazuh5_ruleset.py check
  scripts/wazuh5_ruleset.py load   [--container NAME] [--ruleset DIR]
  scripts/wazuh5_ruleset.py replay [--container NAME] [--ruleset DIR]
  scripts/wazuh5_ruleset.py --self-test
"""

from __future__ import annotations

import argparse
import json
import pathlib
import re
import subprocess
import sys
import tempfile
from collections.abc import Callable
from unittest import mock

REPO = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO / "scripts"))
from wazuh_rule_cases import message, missing

RULESET = REPO / "stacks/soc/wazuh/ruleset"
# The case files kept on both sides. Named, so that deleting or renaming one
# copy fails instead of ending the comparison.
GROUP_VARS = REPO / "ansible/inventory/group_vars/all.yaml"
# The rule on a lab service account signing in from where it does not run.
REUSE_RULE = "homelab-100133"
# The rule on an NTLM sign-in to a lab machine from an address not the account's,
# and the inventory its addresses are copied from.
RELAY_RULE = "homelab-100134"
INVENTORY = REPO / "ansible/inventory/hosts.yaml"
CONTAINER = "scratch-wazuh-indexer"
CERTS = "/usr/share/wazuh-indexer/config/certs"
CM = "/_plugins/_content_manager"
SAP = "/_plugins/_security_analytics"
LEVELS = {"informational", "low", "medium", "high", "critical"}
STATUSES = {"stable", "experimental", "test", "deprecated", "unsupported"}
CATEGORIES = {
    "access-management",
    "applications",
    "cloud-services",
    "network-activity",
    "other",
    "security",
    "system-activity",
    "unclassified",
}
# A detector holds at most this many rules unless the cluster setting is raised.
DETECTOR_MAX = 50

Api = Callable[[str, str, object], tuple[int, object]]


class Failed(Exception):
    pass


# ---------------------------------------------------------------- the files


def read_json(p: pathlib.Path) -> object:
    try:
        return json.loads(p.read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        raise Failed(f"{p}: {e}") from e


def read_cases(tests: pathlib.Path) -> dict:
    return {p.name: read_json(p) for p in sorted(tests.glob("*.json"))}


def read_ruleset(root: pathlib.Path) -> dict:
    return {
        "integration": read_json(root / "integration.json"),
        "decoders": [read_json(p) for p in sorted((root / "decoders").glob("*.json"))],
        "rules": {p.stem: read_json(p) for p in sorted((root / "rules").glob("*.json"))},
        "tests": read_cases(root / "tests"),
    }


def expected(case: dict) -> set[str]:
    e = case.get("expect")
    if e is None:
        return set()
    return {e} if isinstance(e, str) else set(e)


def regexes(detection: dict) -> list[str]:
    out = []
    for block in detection.values():
        if not isinstance(block, dict):
            continue
        for key, val in block.items():
            if "|re" in key:
                out += val if isinstance(val, list) else [val]
    return out


# Characters the 5.0 rule engine reads as operators where Python reads a
# literal (Lucene's regex syntax: "@" is any string, "#" the empty language,
# "~" a complement, "&" an intersection, "<1-9>" a number range).
LUCENE_OPERATORS = set('@#~&<>"')


def engine_problem(rx: str) -> str | None:
    """Why the 5.0 rule engine would not run rx as Python does, or None.

    Every reason here was measured on 5.0.0 (stacks/scratch/README.md): an
    inline flag never matches; "/" never matches, however it is spelled;
    "@" matched "svc-veeam2" against "^svc-veeam(@.*)?$"; a backslash escape
    outside a character class matched what Python would not. Inside a class
    each of these is a literal to both, except "/".
    """
    if "(?" in rx:
        return "uses an inline flag or group option, which the 5.0 rule engine does not run (spell case with classes like [aA])"
    if "/" in rx:
        return 'has a "/", which the 5.0 rule engine never matches: use [^a-zA-Z0-9] or . for a switch'
    in_class = False
    i = 0
    while i < len(rx):
        ch = rx[i]
        if in_class:
            if ch == "\\":
                i += 1
            elif ch == "]":
                in_class = False
        elif ch == "[":
            in_class = True
            if rx[i + 1 : i + 2] == "]" or rx[i + 1 : i + 3] == "^]":
                i += 1 if rx[i + 1] == "]" else 2
        elif ch == "\\":
            return "has a backslash escape outside a character class, which the 5.0 rule engine reads differently: write [\\\\] or [.]"
        elif ch in LUCENE_OPERATORS:
            return f"has {ch!r} outside a character class, an operator to the 5.0 rule engine: write [{ch}]"
        i += 1
    return None


def compiles(rx: str) -> bool:
    try:
        re.compile(rx)
    except re.error:
        return False
    return True


def honey_account(path: pathlib.Path) -> str | None:
    try:
        m = re.search(r"^lab_honey_account:\s*(\S+)\s*$", path.read_text(encoding="utf-8"), re.MULTILINE)
    except OSError:
        return None
    return m.group(1) if m else None


def weakness_accounts(path: pathlib.Path) -> list[str]:
    """Every account a weakness tag makes or uses, each once, in file order."""
    try:
        text = path.read_text(encoding="utf-8")
    except OSError:
        return []
    return list(dict.fromkeys(re.findall(r"^lab_weakness_\w*account:\s*(\S+)\s*$", text, re.MULTILINE)))


def domain_hosts(path: pathlib.Path) -> dict[str, str]:
    """Each lab Windows machine's address, by name, in either forest.

    Not the Linux member's (`lab_role: linux`): it logs no 4624, and nothing on
    it signs in to Windows over NTLM, so NTLM from it is a finding (ADR-0245).

    Read by pattern, not with a YAML parser: odin runs this with a bare Python.
    So an entry written any other way is an error, not a machine left out.
    """
    try:
        text = re.sub(r"#.*", "", path.read_text(encoding="utf-8"))
    except OSError as e:
        raise Failed(f"{path}: {e}") from e
    found = re.findall(r"^\s*([\w-]+):\s*\{ansible_host:\s*([\d.]+),\s*lab_role:\s*(\w+)\}\s*$", text, re.MULTILINE)
    if not found or len(found) != max(text.count("ansible_host"), text.count("lab_role")):
        raise Failed(f"{path}: a machine is not written as `name: {{ansible_host: ADDRESS, lab_role: ROLE}}`")
    return {name: address for name, address, role in found if role != "linux"}


def gmsa(path: pathlib.Path) -> tuple[str, str]:
    """The group managed service account, and the one machine that runs as it."""
    try:
        text = path.read_text(encoding="utf-8")
    except OSError as e:
        raise Failed(f"{path}: {e}") from e
    got = [re.search(rf"^lab_gmsa_{k}:\s*([\w-]+)\s*$", text, re.MULTILINE) for k in ("account", "host")]
    if not (got[0] and got[1]):
        raise Failed(f"{path}: no lab_gmsa_account or lab_gmsa_host")
    # The host is a computer name there, in capitals, and an inventory name here.
    return got[0].group(1), got[1].group(1).lower()


def any_case(names: list[str]) -> str:
    """A regex for any of the names in any case, as the 5.0 engine reads it."""
    return "(" + "|".join("".join(f"[{c.upper()}{c}]" if c.isalpha() else c for c in n.lower()) for n in names) + ")"


def relay_blocks(hosts: dict[str, str], managed: tuple[str, str], other_rules: list[str]) -> dict[str, dict[str, str]]:
    """The relay rule's |re fields that are copies of ansible's (#2433).

    other_rules are the accounts that 100121 and 100133 alert on. The rule must
    hold exactly these: comparing is surer than trying the regexes on examples,
    which says nothing of an address nobody thought to try.
    """
    account, runs_on = managed
    if runs_on not in hosts:
        raise Failed(f"lab_gmsa_host {runs_on!r} is not in the inventory")

    def source(addresses: list[str]) -> str:
        return ";IpAddress=([^;]*[:])?(" + "|".join(a.replace(".", "[.]") for a in addresses) + ");"

    blocks = {
        "selection": {"host.name|re": f"^{any_case(list(hosts))}([.].*)?$"},
        "filter_user": {
            "user.target.name|re": "^[^$]*$",
            "event.reason|re": source(list(hosts.values())),
        },
        "filter_other_rules": {"user.target.name|re": f"^{any_case(other_rules)}([@].*)?$"},
    }
    for host, address in hosts.items():
        names = [host, account] if host == runs_on else [host]
        blocks[f"filter_{host}"] = {
            "user.target.name|re": f"^{any_case(names)}[$]$",
            "event.reason|re": source([address]),
        }
    return blocks


def relay_problems(rule: dict, want: dict[str, dict[str, str]]) -> list[str]:
    det = rule.get("detection", {})
    problems = [
        f"detection.{block} {field} is not what ansible's inventory gives: {value}"
        for block, fields in want.items()
        for field, value in fields.items()
        if det.get(block, {}).get(field) != value
    ]
    filters = [b for b in det if b.startswith("filter_")]
    # Each machine has a filter; one for a machine that is gone is also drift.
    fixed = {"filter_loopback", "filter_no_address", "filter_anonymous"}
    problems += [f"detection.{b} is for no machine in the inventory" for b in filters if b not in {*want, *fixed}]
    if det.get("condition") != f"selection and not ({' or '.join(filters)})":
        problems.append("the condition must be the selection and not any of the filters, in their order")
    return problems


def check(rs: dict, honey: str | None, weak: list[str], relay_want: dict[str, dict[str, str]]) -> list[str]:
    problems: list[str] = []
    integ = rs["integration"]
    title = integ.get("metadata", {}).get("title", "")
    if not re.fullmatch(r"[A-Za-z0-9._-]+", title):
        problems.append(f"integration.json: title {title!r} is not a name the engine accepts")
    if integ.get("category") not in CATEGORIES:
        problems.append(f"integration.json: category {integ.get('category')!r} is not one of {sorted(CATEGORIES)}")
    if not rs["decoders"]:
        problems.append("decoders/: no decoder, so the custom space has no root")
    for d in rs["decoders"]:
        if not re.fullmatch(r"decoder/[a-z0-9_-]+/\d+", d.get("name", "")):
            problems.append(f"decoders/: {d.get('name')!r} is not a decoder/<name>/<version> name")
    if rs["decoders"] and rs["decoders"][0].get("parents"):
        problems.append("decoders/: the first decoder is the custom space's root and must have no parents")

    titles: dict[str, str] = {}
    for stem, r in rs["rules"].items():
        where = f"rules/{stem}.json"
        if r.get("sigma_id") != stem:
            problems.append(f"{where}: sigma_id {r.get('sigma_id')!r} is not the file's name")
        if r.get("logsource", {}).get("product") != title:
            problems.append(f"{where}: logsource.product is not the integration's title {title!r}")
        if r.get("level") not in LEVELS:
            problems.append(f"{where}: level {r.get('level')!r} is not one of {sorted(LEVELS)}")
        if r.get("status") not in STATUSES:
            problems.append(f"{where}: status {r.get('status')!r} is not one of {sorted(STATUSES)}")
        t = r.get("metadata", {}).get("title", "")
        if not t:
            problems.append(f"{where}: no metadata.title")
        elif t in titles:
            problems.append(f"{where}: title also used by rules/{titles[t]}.json; replay maps titles back to rules")
        titles[t] = stem
        det = r.get("detection", {})
        if not isinstance(det.get("condition"), str):
            problems.append(f"{where}: detection has no condition")
        for rx in regexes(det):
            bad = engine_problem(rx)
            if bad:
                problems.append(f"{where}: {rx!r} {bad}")
            else:
                try:
                    re.compile(rx)
                except re.error as e:
                    problems.append(f"{where}: {rx!r} is not a regex ({e})")
        if not r.get("mitre", {}).get("technique", {}).get("id"):
            problems.append(f"{where}: no mitre.technique")
    if len(rs["rules"]) > DETECTOR_MAX:
        problems.append(f"rules/: {len(rs['rules'])} rules, more than one detector holds ({DETECTOR_MAX})")

    fired: set[str] = set()
    for name, f in rs["tests"].items():
        for c in f.get("cases", []):
            for e in expected(c):
                if e not in rs["rules"]:
                    problems.append(f"tests/{name}: {c.get('name')!r} expects {e!r}, which is not in rules/")
                fired.add(e)
            problems += [f"tests/{name}: a case has no {key!r}" for key in missing(c)]
    for stem in rs["rules"]:
        if stem not in fired:
            problems.append(f"rules/{stem}.json: no case in tests/ expects it to fire")

    # ADR-0188: the honey rules must watch the account roles/honey_credentials makes.
    honey_rules = [s for s, r in rs["rules"].items() if "honey account" in r.get("metadata", {}).get("title", "")]
    if honey is None:
        problems.append(f"{GROUP_VARS.relative_to(REPO)}: no lab_honey_account")
    elif not honey_rules:
        problems.append("rules/: no rule about the honey account")
    for s in honey_rules if honey else []:
        rxs = [rx for rx in regexes(rs["rules"][s].get("detection", {})) if compiles(rx)]
        if not any(
            re.search(rx, honey) and re.search(rx, honey.upper()) and not re.search(rx, honey + "2") for rx in rxs
        ):
            problems.append(f"rules/{s}.json: its regex is not the honey account {honey!r} in any case, and only it")

    # #2324: a weakness tag's account that the reuse rule does not name is one
    # whose cracked password can be used unseen.
    if not weak:
        problems.append(f"{GROUP_VARS.relative_to(REPO)}: no lab_weakness_*_account")
    reuse = rs["rules"].get(REUSE_RULE)
    if reuse is None:
        problems.append(f"rules/: no {REUSE_RULE}.json, the rule on a weakness account's use")
    else:
        val = reuse.get("detection", {}).get("selection", {}).get("user.target.name|re", [])
        # A list matches when any of its patterns does.
        rxs = [rx for rx in (val if isinstance(val, list) else [val]) if compiles(rx)]

        def named(account: str) -> bool:
            return any(re.search(rx, account) for rx in rxs)

        for a in weak:
            if not (named(a) and named(a.upper())) or named(a + "2"):
                problems.append(f"rules/{REUSE_RULE}.json: its regex does not name {a!r} in any case, and only it")

    # #2433: the relay rule is only as good as its copy of the inventory.
    relay = rs["rules"].get(RELAY_RULE)
    if relay is None:
        problems.append(f"rules/: no {RELAY_RULE}.json, the rule on an NTLM sign-in from an unexpected address")
    else:
        problems += [f"rules/{RELAY_RULE}.json: {p}" for p in relay_problems(relay, relay_want)]
    return problems


# ---------------------------------------------------------------- the indexer


def docker_api(container: str) -> Api:
    def call(method: str, path: str, body: object = None) -> tuple[int, object]:
        cmd = [
            "docker",
            "exec",
            "-i",
            container,
            "curl",
            "-sS",
            "--cacert",
            f"{CERTS}/root-ca.pem",
            "--cert",
            f"{CERTS}/admin.pem",
            "--key",
            f"{CERTS}/admin-key.pem",
            "--resolve",
            "wazuh.indexer:9200:127.0.0.1",
            "-X",
            method,
            "-H",
            "Content-Type: application/json",
            "-w",
            "\n%{http_code}",
        ]
        data = None
        if body is not None:
            cmd += ["--data-binary", "@-"]
            data = json.dumps(body)
        cmd.append(f"https://wazuh.indexer:9200{path}")
        p = subprocess.run(cmd, input=data, capture_output=True, text=True, check=False)
        if p.returncode != 0:
            raise Failed(f"{method} {path}: curl in {container} failed: {p.stderr.strip()}")
        text, _, code = p.stdout.rpartition("\n")
        try:
            return int(code), json.loads(text) if text.strip() else None
        except ValueError:
            return int(code) if code.isdigit() else 0, text

    return call


def ok(api: Api, method: str, path: str, body: object = None) -> object:
    code, out = api(method, path, body)
    if not 200 <= code < 300:
        raise Failed(f"{method} {path}: {code} {json.dumps(out)[:600]}")
    return out


def search(api: Api, index: str, space: str, field: str, value: str) -> list[dict]:
    q = {"size": 500, "query": {"bool": {"filter": [{"term": {"space.name": space}}, {"term": {field: value}}]}}}
    out = ok(api, "POST", f"/{index}/_search", q)
    return [h["_source"]["document"] for h in out["hits"]["hits"]]


def same(want: dict, have: dict) -> bool:
    """True when every field the file sets is already what the indexer holds."""
    return all(have.get(k) == v for k, v in want.items() if k != "metadata") and all(
        have.get("metadata", {}).get(k) == v for k, v in want.get("metadata", {}).items()
    )


def sync_draft(api: Api, rs: dict, log: Callable[[str], None]) -> None:
    integ = rs["integration"]
    title = integ["metadata"]["title"]
    have = search(api, "wazuh-threatintel-integrations*", "draft", "document.metadata.title", title)
    if have:
        iid = have[0]["id"]
        if not same(integ, have[0]):
            ok(
                api,
                "PUT",
                f"{CM}/integrations/{iid}",
                {
                    "resource": {
                        **integ,
                        "rules": have[0].get("rules", []),
                        "decoders": have[0].get("decoders", []),
                        "kvdbs": have[0].get("kvdbs", []),
                    }
                },
            )
            log(f"updated integration {title}")
    else:
        iid = ok(api, "POST", f"{CM}/integrations", {"resource": integ})["message"]
        log(f"created integration {title}")

    root = None
    for d in rs["decoders"]:
        found = search(api, "wazuh-threatintel-decoders*", "draft", "document.name", d["name"])
        if found:
            did = found[0]["id"]
            if not same(d, found[0]):
                ok(api, "PUT", f"{CM}/decoders/{did}", {"resource": d})
                log(f"updated {d['name']}")
        else:
            did = ok(api, "POST", f"{CM}/decoders", {"integration": iid, "resource": d})["message"]
            log(f"created {d['name']}")
        root = root or did

    current = {
        r.get("sigma_id"): r
        for r in search(api, "wazuh-threatintel-rules*", "draft", "document.logsource.product", title)
    }
    for stem, r in rs["rules"].items():
        if stem in current:
            if not same(r, current[stem]):
                ok(api, "PUT", f"{CM}/rules/{current[stem]['id']}", {"resource": r})
                log(f"updated rule {stem}")
        else:
            ok(api, "POST", f"{CM}/rules", {"integration": iid, "resource": r})
            log(f"created rule {stem}")
    for stem, r in current.items():
        if stem not in rs["rules"]:
            ok(api, "DELETE", f"{CM}/rules/{r['id']}")
            log(f"deleted rule {stem}, which rules/ no longer has")

    policy = search(api, "wazuh-threatintel-policies*", "draft", "space.name", "draft")
    if not policy or policy[0].get("root_decoder") != root:
        ok(
            api,
            "PUT",
            f"{CM}/policy/draft",
            {
                "resource": {
                    "metadata": {
                        "title": "HomeLab",
                        "author": "HomeLab",
                        "description": "The lab's own detections (ADR-0219)",
                        "documentation": "stacks/scratch/README.md",
                        "references": [],
                    },
                    "root_decoder": root,
                    "enabled": True,
                    "index_unclassified_events": False,
                    "index_discarded_events": False,
                }
            },
        )
        log("pointed the draft policy's root decoder at ours")


NEXT_SPACE = {"draft": "test", "test": "custom"}


def owned(api: Api, rs: dict, space: str) -> set[str]:
    """The ids of this ruleset's integration, decoders and rules in a space."""
    title = rs["integration"]["metadata"]["title"]
    ids = {d["id"] for d in search(api, "wazuh-threatintel-integrations*", space, "document.metadata.title", title)}
    for d in rs["decoders"]:
        ids |= {x["id"] for x in search(api, "wazuh-threatintel-decoders*", space, "document.name", d["name"])}
    ids |= {r["id"] for r in search(api, "wazuh-threatintel-rules*", space, "document.logsource.product", title)}
    return ids


def promote(api: Api, rs: dict, space: str, log: Callable[[str], None]) -> None:
    """Promote this ruleset's changes, and the policy's, from space to the next.

    A promotion offers every change in the space. Anything else someone has
    left in draft or test (an experiment, another integration) stays where it is.

    The policy goes last, in a promotion of its own. Within one promotion the
    5.0.0 indexer writes the policy first, with the source space's hash on it,
    and the decoders after it. A cluster-state update in between makes the
    indexer load the space as it stands: with no decoders the engine drops the
    space's environment and answers 200, and the hash is recorded as loaded.
    When the promotion ends the hash is the same one, so the space is never
    sent again and logtest says it does not exist until the indexer restarts.
    With everything else already there, the new hash only ever names a whole
    space.
    """
    mine = owned(api, rs, space) | owned(api, rs, NEXT_SPACE[space])
    offered = ok(api, "GET", f"{CM}/promote?space={space}")["changes"]
    changes = {k: [c for c in v if k == "policy" or c.get("id") in mine] for k, v in offered.items()}
    left = sum(len(v) for v in offered.values()) - sum(len(v) for v in changes.values())
    if left:
        log(f"{space}: left {left} other change{'s' * (left != 1)} where {'they are' if left != 1 else 'it is'}")
    if not any(changes.values()):
        log(f"{space}: nothing to promote")
        return
    for step in (
        {k: [] if k == "policy" else v for k, v in changes.items()},
        {k: v if k == "policy" else [] for k, v in changes.items()},
    ):
        if any(step.values()):
            ok(api, "POST", f"{CM}/promote", {"space": space, "changes": step})
    n = sum(len(v) for v in changes.values())
    log(f"promoted {n} change{'s' * (n != 1)} from {space}")


def integration_ids(api: Api, space: str) -> dict[str, str]:
    q = {"size": 1000, "_source": ["document.id", "document.metadata.title"], "query": {"term": {"space.name": space}}}
    hits = ok(api, "POST", "/wazuh-threatintel-integrations*/_search", q)["hits"]["hits"]
    return {h["_source"]["document"]["metadata"]["title"]: h["_source"]["document"]["id"] for h in hits}


def engine_ready(api: Api, spaces: tuple[str, ...], tries: int = 150, pause: Callable[[], None] | None = None) -> None:
    """Wait until the engine answers logtest in every space.

    The indexer hands a space to the engine asynchronously: on a first start
    the standard space arrives some seconds after the threat-intel indices
    exist, and every promote reloads the space it lands in. Until then logtest
    answers 400 "The '<space>' environment does not exist", which is a state,
    not a verdict on a case.
    """
    import time

    pause = pause or (lambda: time.sleep(2))
    for space in spaces:
        for _ in range(tries):
            code, out = api(
                "POST",
                f"{CM}/logtest/normalization",
                {"space": space, "queue": 1, "location": "ready", "event": "ready", "trace_level": "NONE"},
            )
            if not (code == 400 and "environment does not exist" in json.dumps(out)):
                break
            pause()
        else:
            raise Failed(f"the engine never loaded the {space} space")


def replay(api: Api, rs: dict, log: Callable[[str], None]) -> int:
    title = rs["integration"]["metadata"]["title"]
    engine_ready(api, ("standard", "test"))
    test = integration_ids(api, "test")
    if title not in test:
        raise Failed(f"the test space has no integration {title!r}: run load first")
    standard = integration_ids(api, "standard")
    by_title = {r["metadata"]["title"]: s for s, r in rs["rules"].items()}
    failed = 0
    record = 0
    for fname, f in rs["tests"].items():
        for c in f["cases"]:
            record += 1
            location, event = message(c, record)
            docs = []
            for space in ("standard", "test"):
                n = ok(
                    api,
                    "POST",
                    f"{CM}/logtest/normalization",
                    {"space": space, "queue": 1, "location": location, "event": event, "trace_level": "NONE"},
                )
                out = n["message"]["output"]
                w = out.get("wazuh", {})
                if w.get("space", {}).get("event_discarded") or not w.get("integration", {}).get("name"):
                    continue
                docs.append(out)
            ours: set[str] = set()
            stock: set[tuple[str, str]] = set()
            for doc in docs:
                d = ok(
                    api, "POST", f"{CM}/logtest/detection", {"space": "test", "integration": test[title], "input": doc}
                )
                ours |= {by_title.get(m["rule"]["title"], m["rule"]["title"]) for m in d["message"].get("matches", [])}
            for want in c.get("expect_standard", []):
                iid = standard.get(want["integration"])
                if iid is None:
                    continue
                for doc in docs[:1]:
                    d = ok(
                        api, "POST", f"{CM}/logtest/detection", {"space": "standard", "integration": iid, "input": doc}
                    )
                    stock |= {(want["integration"], m["rule"]["id"]) for m in d["message"].get("matches", [])}
            want_ours = expected(c)
            want_stock = {(w["integration"], w["rule"]) for w in c.get("expect_standard", [])}
            good = ours == want_ours and want_stock <= stock
            got = ", ".join(sorted(ours)) or "none of ours"
            if want_stock:
                got += (
                    "; stock "
                    + ("raised" if want_stock <= stock else "did NOT raise")
                    + " "
                    + ", ".join(r for _, r in sorted(want_stock))
                )
            log(f"{'ok  ' if good else 'FAIL'} {fname}: {c['name']} ({got})")
            failed += not good
    return failed


def point_detector(api: Api, rs: dict, log: Callable[[str], None]) -> None:
    title = rs["integration"]["metadata"]["title"]
    ids = [r["id"] for r in search(api, "wazuh-threatintel-rules*", "custom", "document.logsource.product", title)]
    body = {
        "type": "detector",
        "name": title,
        "detector_type": title,
        "enabled": True,
        "schedule": {"period": {"interval": 1, "unit": "MINUTES"}},
        "inputs": [
            {
                "detector_input": {
                    "description": "The lab's own detections (stacks/soc/wazuh/ruleset)",
                    "indices": [f"wazuh-events-v5-{rs['integration']['category']}"],
                    "custom_rules": [{"id": i} for i in sorted(ids)],
                    "pre_packaged_rules": [],
                }
            }
        ],
        "triggers": [],
    }
    # A detector keeps its name at the top of its document; filter here
    # rather than trust how a query on it is analysed.
    found = ok(api, "POST", f"{SAP}/detectors/_search", {"size": 1000, "query": {"match_all": {}}})
    hits = [h for h in found.get("hits", {}).get("hits", []) if h["_source"].get("name") == title]
    if len(hits) > 1:
        raise Failed(
            f"{len(hits)} detectors are named {title!r}; delete all but one ({', '.join(h['_id'] for h in hits)})"
        )
    if hits:
        have = hits[0]["_source"]["inputs"][0]["detector_input"]
        # The indices too: they come from the integration's category, so a
        # changed category with the same rules would otherwise leave the
        # detector reading the old index.
        if (
            sorted(r["id"] for r in have.get("custom_rules", [])) == sorted(ids)
            and have.get("indices") == body["inputs"][0]["detector_input"]["indices"]
            and hits[0]["_source"].get("enabled")
        ):
            log(f"detector {title}: already runs the {len(ids)} custom rules")
            return
        ok(api, "PUT", f"{SAP}/detectors/{hits[0]['_id']}", body)
        log(f"detector {title}: updated to {len(ids)} rules")
    else:
        ok(api, "POST", f"{SAP}/detectors", body)
        log(f"detector {title}: created with {len(ids)} rules")


def load(api: Api, rs: dict, log: Callable[[str], None]) -> int:
    sync_draft(api, rs, log)
    promote(api, rs, "draft", log)
    failed = replay(api, rs, log)
    if failed:
        log(f"FAIL {failed} case{'s' * (failed != 1)} failed: the test space keeps them, custom is unchanged")
        return 1
    promote(api, rs, "test", log)
    point_detector(api, rs, log)
    return 0


# ---------------------------------------------------------------- self-test


class FakeIndexer:
    """Just enough of the Content Manager and logtest for load() to run against.

    Like the real one, each space holds its own copy of every document, and a
    promotion copies (or deletes) the documents that differ from the next space.

    It also loads its engine as the 5.0.0 indexer does (EngineContentLoader).
    A promotion writes the policy first, with the source space's hash on it,
    and any cluster-state update meanwhile starts a pass: a space whose hash is
    new is sent as it stands, one without decoders drops its environment, and
    either way the hash counts as loaded. Here a pass follows every write.
    """

    KINDS = ("policy", "integrations", "decoders", "rules")

    def __init__(self, match: Callable[[dict, dict], bool]) -> None:
        self.store: dict[str, dict[str, dict[str, dict]]] = {
            sp: {k: {} for k in self.KINDS} for sp in ("standard", "draft", "test", "custom")
        }
        self.detectors: dict[str, dict] = {}
        self.calls: list[str] = []
        self.match = match
        self.n = 0
        self.hashes = {sp: self._hash(sp) for sp in ("test", "custom")}
        self.loaded = dict(self.hashes)
        self.environments = {"standard"}

    def _hash(self, sp: str) -> str:
        """The space's hash, which reaches its documents through its policy."""
        return json.dumps(self.store[sp], sort_keys=True) if self.store[sp]["policy"] else ""

    def _load(self, sp: str) -> None:
        (self.environments.add if self.store[sp]["decoders"] else self.environments.discard)(sp)

    def _pass(self) -> None:
        for sp, want in self.hashes.items():
            if self.loaded[sp] != want:
                self.loaded[sp] = want
                self._load(sp)

    def _id(self) -> str:
        self.n += 1
        return f"id{self.n}"

    def _diff(self, sp: str) -> dict[str, list[str]]:
        here, there = self.store[sp], self.store[NEXT_SPACE[sp]]
        return {
            k: [
                {"operation": "add" if i not in there[k] else "remove" if i not in here[k] else "update", "id": i}
                for i in sorted(set(here[k]) | set(there[k]))
                if here[k].get(i) != there[k].get(i)
            ]
            for k in self.KINDS
        }

    def __call__(self, method: str, path: str, body: object = None) -> tuple[int, object]:
        self.calls.append(f"{method} {path}")
        b = body if isinstance(body, dict) else {}
        kind = path.split("?")[0].split("/")[3] if path.startswith(CM) and len(path.split("/")) > 3 else ""
        draft = self.store["draft"]
        if path.endswith("/_search") and path.startswith("/wazuh-threatintel-"):
            idx = path.split("/")[1].removeprefix("wazuh-threatintel-").rstrip("*")
            idx = "policy" if idx == "policies" else idx
            flt = b.get("query", {}).get("bool", {}).get("filter", [])
            sp = flt[0]["term"]["space.name"] if flt else b["query"]["term"]["space.name"]
            field, val = next(iter(flt[1]["term"].items())) if flt else (None, None)
            hits = []
            for d in self.store[sp][idx].values():
                cur: object = {"document": d, "space": {"name": sp}}
                for part in (field or "").split("."):
                    cur = cur.get(part) if isinstance(cur, dict) else None
                if field is None or cur == val:
                    hits.append({"_source": {"document": d, "space": {"name": sp}}})
            return 200, {"hits": {"hits": hits}}
        if method == "POST" and kind in ("integrations", "decoders", "rules"):
            i = self._id()
            draft[kind][i] = {**b["resource"], "id": i}
            return 201, {"message": i}
        if method == "PUT" and kind in ("integrations", "decoders", "rules"):
            i = path.rsplit("/", 1)[1]
            draft[kind][i] = {**b["resource"], "id": i}
            return 200, {"message": i}
        if method == "DELETE" and kind == "rules":
            draft["rules"].pop(path.rsplit("/", 1)[1])
            return 200, {"message": "deleted"}
        if method == "PUT" and kind == "policy":
            draft["policy"]["p"] = {**b["resource"], "id": "p"}
            return 200, {"message": "p"}
        if kind == "promote" and method == "GET":
            return 200, {"changes": self._diff(path.rsplit("=", 1)[1])}
        if kind == "promote":
            if set(b["changes"]) != set(self.KINDS):
                return 400, {"message": "All resource type lists are required in changes"}
            to = NEXT_SPACE[b["space"]]
            here, there = self.store[b["space"]], self.store[to]
            if here["decoders"]:
                self.environments.add(to)
            for k in self.KINDS:
                entries = b["changes"][k]
                if k == "policy" and entries:
                    self.hashes[to] = self._hash(b["space"])
                for i in (e["id"] for e in entries):
                    if i in here[k]:
                        there[k][i] = dict(here[k][i])
                    else:
                        there[k].pop(i, None)
                self._pass()
            self.hashes[to] = self._hash(to)
            self._pass()
            return 200, {"message": "Promotion completed successfully."}
        if path == f"{CM}/logtest/normalization":
            if b["space"] not in self.environments:
                return 400, {"message": f"The '{b['space']}' environment does not exist.", "status": 400}
            doc = {"wazuh": {"integration": {"name": "x"}}, "event": {"original": b["event"]}, "space": b["space"]}
            if b["space"] == "test" and "4662" not in b["event"]:
                doc["wazuh"]["space"] = {"event_discarded": True}
            return 200, {"message": {"output": doc}}
        if path == f"{CM}/logtest/detection":
            rules = [
                r for r in self.store["test"]["rules"].values() if b["space"] == "test" and self.match(r, b["input"])
            ]
            if b["space"] == "standard":
                rules = (
                    [{"id": "stock-1", "metadata": {"title": "stock"}}]
                    if "4720" in b["input"]["event"]["original"]
                    else []
                )
            return 200, {
                "message": {"matches": [{"rule": {"id": r["id"], "title": r["metadata"]["title"]}} for r in rules]}
            }
        if path == f"{SAP}/detectors/_search":
            return 200, {"hits": {"hits": [{"_id": k, "_source": v} for k, v in self.detectors.items()]}}
        if path.startswith(f"{SAP}/detectors"):
            k = path.rsplit("/", 1)[1] if method == "PUT" else self._id()
            self.detectors[k] = b
            return 200, {"_id": k}
        return 404, {"error": path}


def self_test() -> int:
    results: list[tuple[bool, str]] = []

    def t(cond: bool, name: str) -> None:
        results.append((bool(cond), name))

    honey = honey_account(GROUP_VARS)
    weak = weakness_accounts(GROUP_VARS)
    hosts, managed = domain_hosts(INVENTORY), gmsa(GROUP_VARS)
    others = [str(honey), *weak]
    relay_want = relay_blocks(hosts, managed, others)
    real = read_ruleset(RULESET)
    t(check(real, honey, weak, relay_want) == [], "the real ruleset passes check")
    t(honey_account(REPO / "no-such-file") is None, "a missing group_vars reads as no honey account")

    def broken(edit: Callable[[dict], None]) -> list[str]:
        rs = json.loads(json.dumps(real))
        edit(rs)
        return check(rs, honey, weak, relay_want)

    def has(problems: list[str], text: str) -> bool:
        return any(text in p for p in problems)

    first = next(iter(real["rules"]))
    t(
        has(broken(lambda rs: rs["rules"][first].update(sigma_id="other")), "is not the file's name"),
        "a sigma_id that is not the file name fails",
    )
    t(
        has(broken(lambda rs: rs["rules"][first]["logsource"].update(product="windows")), "logsource.product"),
        "a rule of another integration fails",
    )
    t(has(broken(lambda rs: rs["rules"][first].update(level="severe")), "level 'severe'"), "an unknown level fails")
    t(has(broken(lambda rs: rs["rules"][first].update(status="draft")), "status 'draft'"), "an unknown status fails")
    t(
        has(broken(lambda rs: rs["rules"][first]["metadata"].update(title="")), "no metadata.title"),
        "a rule with no title fails",
    )
    t(
        has(broken(lambda rs: rs["rules"][first]["detection"].pop("condition")), "no condition"),
        "a detection with no condition fails",
    )
    t(
        has(broken(lambda rs: rs["rules"][first].pop("mitre")), "no mitre.technique"),
        "a rule with no ATT&CK technique fails",
    )
    second = list(real["rules"])[1]
    t(
        has(
            broken(lambda rs: rs["rules"][second]["metadata"].update(title=rs["rules"][first]["metadata"]["title"])),
            "title also used",
        ),
        "two rules with one title fail",
    )
    honey_rule = "homelab-100120"
    t(
        has(
            broken(
                lambda rs: rs["rules"][honey_rule]["detection"]["selection"].update(
                    {"service.name|re": "(?i)^svc-veeam$"}
                )
            ),
            "inline flag",
        ),
        "an inline (?i) fails: the engine does not run it",
    )
    t(
        engine_problem("^svc-veeam(@.*)?$") and engine_problem("^svc-veeam([@].*)?$") is None,
        "an @ is refused outside a class and allowed inside one",
    )
    t(
        engine_problem("^/domain$")
        and engine_problem("^[/]domain$")
        and engine_problem("^[^a-zA-Z0-9]domain$") is None,
        "a slash is refused even in a class",
    )
    t(
        engine_problem("Temp\\\\Setup")
        and engine_problem("Temp[\\\\]Setup") is None
        and engine_problem("a[.]b") is None,
        "a backslash escape is refused outside a class and allowed inside one",
    )
    t(
        engine_problem("[]#]x") is None and engine_problem("[^]#]x") is None and engine_problem("[a]#") is not None,
        "a ] first in a class is a literal, and the class ends at the next one",
    )
    t(
        all(engine_problem(f"a{c}b") for c in '#~&<>"') and engine_problem("(?i)x") and engine_problem("a(?:b)"),
        "every Lucene operator and every (? group is refused",
    )
    t(
        has(
            broken(
                lambda rs: rs["rules"][honey_rule]["detection"]["selection"].update({"service.name|re": "^svc-veeam($"})
            ),
            "is not a regex",
        ),
        "a regex that does not compile fails",
    )
    t(
        has(
            broken(
                lambda rs: rs["rules"][honey_rule]["detection"]["selection"].update(
                    {"service.name|re": "^[sS][vV][cC]-[oO][tT][hH][eE][rR]$"}
                )
            ),
            "not the honey account",
        ),
        "a honey rule watching another account fails",
    )
    t(
        has(
            broken(
                lambda rs: rs["rules"][honey_rule]["detection"]["selection"].update({"service.name|re": "svc-veeam"})
            ),
            "not the honey account",
        ),
        "a honey rule that misses the account in capitals, or matches a longer name, fails",
    )
    t(has(check(real, None, weak, relay_want), "no lab_honey_account"), "no honey account in group_vars fails")
    t(
        has(
            broken(lambda rs: [r["metadata"].update(title="x" + s) for s, r in rs["rules"].items()]),
            "no rule about the honey account",
        ),
        "a ruleset with no honey rule fails",
    )
    t("svc-sql" in weak and "svc-ops" in weak and len(weak) == len(set(weak)), "each weakness account is read once")
    t(weakness_accounts(REPO / "no-such-file") == [], "a missing group_vars reads as no weakness accounts")
    t(has(check(real, honey, [], relay_want), "no lab_weakness_*_account"), "no weakness accounts in group_vars fails")
    t(
        has(check(real, honey, [*weak, "svc-new"], relay_want), "does not name 'svc-new'"),
        "a weakness account the reuse rule does not name fails",
    )

    def reuse_regex(rx: str | list[str]) -> list[str]:
        return broken(lambda rs: rs["rules"][REUSE_RULE]["detection"]["selection"].update({"user.target.name|re": rx}))

    t(has(reuse_regex("[sS][vV][cC]-.*"), "does not name"), "a reuse rule that matches a longer name fails")
    t(
        has(reuse_regex("^(" + "|".join(weak) + ")$"), "does not name"),
        "a reuse rule that misses the accounts in capitals fails",
    )
    each = [f"^({a}|{a.upper()})$" for a in weak]
    t(reuse_regex(each) == [], "a reuse rule that lists one regex per account passes")
    t(
        has(reuse_regex([rx for rx in each if "svc-ops" not in rx]), "does not name 'svc-ops'"),
        "a reuse rule whose list misses an account fails",
    )
    t(has(broken(lambda rs: rs["rules"].pop(REUSE_RULE)), "no homelab-100133.json"), "a missing reuse rule fails")

    t(
        len(hosts) == 7
        and hosts.get("bahamut") == "10.0.30.50"
        and hosts.get("siren") == "10.0.30.55"
        and hosts.get("zodiark") == "10.0.30.58",
        "the inventory's machines are read with their address",
    )
    t(managed == ("gmsa-task", "ramuh"), "the gMSA is read with the machine that runs as it")

    def refuses(call: Callable[[], object], text: str) -> bool:
        try:
            call()
        except Failed as e:
            return text in str(e)
        return False

    with tempfile.TemporaryDirectory() as tmp:
        inv = pathlib.Path(tmp) / "hosts.yaml"
        line = "titan: {ansible_host: 10.0.30.52, lab_role: member}\n"
        inv.write_text(line + "# golbez: {ansible_host: 10.0.30.57}\n", encoding="utf-8")
        t(domain_hosts(inv) == {"titan": "10.0.30.52"}, "a commented-out machine is not one")
        inv.write_text(line + "ixion: {ansible_host: 10.0.30.57, lab_role: linux}\n", encoding="utf-8")
        t(domain_hosts(inv) == {"titan": "10.0.30.52"}, "the Linux member is not a source NTLM may come from")
        for extra, name in (
            ("golbez:\n  ansible_host: 10.0.30.57\n  lab_role: member\n", "a machine written over several lines"),
            ("golbez: {lab_role: member}\n", "a machine with no address"),
            ("golbez: {ansible_host: 10.0.30.57}\n", "a machine with no role"),
        ):
            inv.write_text(line + extra, encoding="utf-8")
            t(refuses(lambda: domain_hosts(inv), "is not written as"), f"{name} is refused, not skipped")
        inv.write_text("all:\n", encoding="utf-8")
        t(refuses(lambda: domain_hosts(inv), "is not written as"), "an inventory with no machine is refused")
        t(refuses(lambda: gmsa(inv), "no lab_gmsa_account"), "group_vars with no gMSA is refused")
    gone = REPO / "no-such-file"
    t(refuses(lambda: domain_hosts(gone), "no-such-file"), "a missing inventory is refused")
    t(refuses(lambda: gmsa(gone), "no-such-file"), "a missing group_vars is refused")
    t(
        refuses(lambda: relay_blocks(hosts, ("gmsa-task", "golbez"), others), "not in the inventory"),
        "a gMSA on a machine the inventory lacks is refused",
    )
    t(has(broken(lambda rs: rs["rules"].pop(RELAY_RULE)), "no homelab-100134.json"), "a missing relay rule fails")

    def drift(block: str, **now: object) -> bool:
        """Whether a change on ansible's side fails the rule's block."""
        args = {"hosts": hosts, "managed": managed, "other_rules": others, **now}
        return has(check(real, honey, weak, relay_blocks(**args)), f"detection.{block} ")

    readdressed = {**hosts, "siren": "10.0.30.56"}
    t(
        drift("filter_user", hosts=readdressed) and drift("filter_siren", hosts=readdressed),
        "a machine readdressed in the inventory fails until the relay rule follows",
    )
    added = {**hosts, "golbez": "10.0.31.9"}
    t(
        drift("selection", hosts=added) and drift("filter_user", hosts=added) and drift("filter_golbez", hosts=added),
        "a new machine, on another subnet too, fails until the relay rule has it",
    )
    t(
        drift("filter_siren", hosts={h: v for h, v in hosts.items() if h != "siren"}),
        "a filter left for a machine that is gone fails",
    )
    t(drift("filter_ramuh", managed=("gmsa-new", "ramuh")), "a renamed gMSA fails")
    t(
        drift("filter_ramuh", managed=("gmsa-task", "titan")) and drift("filter_titan", managed=("gmsa-task", "titan")),
        "a gMSA moved to another machine fails",
    )
    t(drift("filter_other_rules", other_rules=others[:-1]), "an account the other rules dropped fails")

    def relay_edit(edit: Callable[[dict], object]) -> list[str]:
        return broken(lambda rs: edit(rs["rules"][RELAY_RULE]["detection"]))

    t(
        has(
            relay_edit(lambda d: d["filter_user"].update({"event.reason|re": ";IpAddress=10[.]"})),
            "detection.filter_user event.reason|re",
        ),
        "a wider source in the relay rule fails",
    )
    t(
        has(relay_edit(lambda d: d.update(condition=d["condition"].replace(" or filter_titan", ""))), "the condition"),
        "a filter the condition leaves out fails",
    )
    t(
        has(broken(lambda rs: rs["integration"]["metadata"].update(title="home lab")), "is not a name"),
        "an integration title with a space fails",
    )
    t(
        has(broken(lambda rs: rs["integration"].update(category="windows")), "category 'windows'"),
        "an unknown category fails",
    )
    t(has(broken(lambda rs: rs.update(decoders=[])), "no decoder"), "no decoder fails")
    t(
        has(broken(lambda rs: rs["decoders"][0].update(parents=["decoder/windows-event/0"])), "must have no parents"),
        "a root decoder with a parent fails: the standard space's decoders are not in custom",
    )
    t(
        has(broken(lambda rs: rs["decoders"][0].update(name="homelab-ad")), "is not a decoder/"),
        "a decoder name without its type fails",
    )
    t(
        has(
            broken(lambda rs: next(iter(rs["tests"].values()))["cases"][0].update(expect="homelab-nothing")),
            "which is not in rules/",
        ),
        "a case expecting a rule that does not exist fails",
    )
    t(
        has(broken(lambda rs: next(iter(rs["tests"].values()))["cases"][0].pop("data")), "has no 'data'"),
        "a case with no data fails",
    )
    t(
        has(
            broken(lambda rs: next(iter(rs["tests"].values()))["cases"].append({"name": "x", "audit": {}})),
            "has no 'audit.key'",
        ),
        "an audit case with no key fails",
    )
    t(
        has(
            broken(
                lambda rs: [
                    c.update(expect=None) for f in rs["tests"].values() for c in f["cases"] if first in expected(c)
                ]
            ),
            "no case in tests/ expects it",
        ),
        "a rule no case fires fails",
    )
    t(
        has(
            broken(lambda rs: rs["rules"].update({f"r{i}": {} for i in range(DETECTOR_MAX)})), "more than one detector"
        ),
        "more rules than a detector holds fails",
    )
    t(
        expected({"expect": ["a", "b"]}) == {"a", "b"}
        and expected({"expect": None}) == set()
        and expected({"expect": "a"}) == {"a"},
        "expect takes a name, a list or null",
    )
    t(
        regexes({"condition": "x", "s": {"a|re": "x", "b|re": ["y", "z"], "c": "w"}}) == ["x", "y", "z"],
        "regexes are read from every |re field",
    )
    t(
        same({"a": 1, "metadata": {"t": 2}}, {"a": 1, "b": 9, "metadata": {"t": 2, "u": 3}}),
        "fields the indexer adds are not a change",
    )
    t(not same({"a": 1, "metadata": {"t": 2}}, {"a": 1, "metadata": {"t": 3}}), "a changed metadata field is a change")
    try:
        read_ruleset(REPO / "no-such-ruleset")
        t(False, "a missing ruleset fails to read")
    except Failed:
        t(True, "a missing ruleset fails to read")

    # load(): a fake indexer whose detection fires a rule when the event's XML
    # holds the case's event id, and whose 4662 alone survives the test space.
    tiny = {
        "integration": {"category": "system-activity", "metadata": {"title": "homelab"}},
        "decoders": [{"name": "decoder/homelab-ad/0"}],
        "rules": {
            "r-4662": {
                "sigma_id": "r-4662",
                "metadata": {"title": "R 4662"},
                "logsource": {"product": "homelab"},
                "code": "4662",
            },
            "r-4769": {
                "sigma_id": "r-4769",
                "metadata": {"title": "R 4769"},
                "logsource": {"product": "homelab"},
                "code": "4769",
            },
        },
        "tests": {
            "t.json": {
                "cases": [
                    {"name": "a", "event": 4662, "data": {}, "expect": "r-4662"},
                    {"name": "b", "event": 4769, "data": {}, "expect": ["r-4769"]},
                    {
                        "name": "c",
                        "event": 4720,
                        "data": {},
                        "expect": None,
                        "expect_standard": [{"integration": "windows-security", "rule": "stock-1"}],
                    },
                ]
            }
        },
    }
    early = FakeIndexer(lambda r, d: False)
    sync_draft(early, tiny, lambda line: None)
    promote(early, tiny, "draft", lambda line: None)
    t("test" in early.environments, "a load in the middle of a promotion does not cost the engine the space")
    promote(early, tiny, "test", lambda line: None)
    t("custom" in early.environments, "nor does one in the middle of the promotion to custom")

    fake = FakeIndexer(lambda r, doc: f"<EventID>{r.get('code')}</EventID>" in doc["event"]["original"])
    fake.store["standard"]["integrations"]["std"] = {"id": "std", "metadata": {"title": "windows-security"}}
    lines: list[str] = []
    rc = load(fake, tiny, lines.append)
    t(rc == 0, "load passes when every case does")
    t(
        any(line.startswith("ok   t.json: c") and "stock raised" in line for line in lines),
        "a stock rule the case names is checked in the standard space",
    )
    t(sum("created rule" in line for line in lines) == 2, "load creates each rule")
    t(
        any("detector homelab: created with 2 rules" in line for line in lines),
        "load points a new detector at the custom rules",
    )
    t(
        fake.store["test"]["policy"]["p"]["root_decoder"] in fake.store["test"]["decoders"],
        "the test policy's root is our decoder",
    )
    fake.store["draft"]["rules"]["stranger"] = {
        "id": "stranger",
        "metadata": {"title": "S"},
        "logsource": {"product": "probe"},
    }
    lines.clear()
    rc = load(fake, tiny, lines.append)
    t(
        "stranger" not in fake.store["test"]["rules"]
        and any("draft: left 1 other change where it is" in line for line in lines),
        "a rule that is not this ruleset's stays in draft",
    )
    t(
        rc == 0
        and not any(w in line for line in lines for w in ("created", "updated", "deleted"))
        and any("nothing to promote" in line for line in lines),
        "a second load changes nothing",
    )
    t(any("already runs the 2 custom rules" in line for line in lines), "an up-to-date detector is left alone")
    smaller = json.loads(json.dumps(tiny))
    del smaller["rules"]["r-4769"]
    smaller["tests"]["t.json"]["cases"][1]["expect"] = None
    smaller["rules"]["r-4662"]["metadata"]["description"] = "changed"
    lines.clear()
    rc = load(fake, smaller, lines.append)
    t(rc == 0 and any("deleted rule r-4769" in line for line in lines), "a rule gone from rules/ is deleted")
    t(any("updated rule r-4662" in line for line in lines), "a changed rule is updated")
    t(any("updated to 1 rules" in line for line in lines), "the detector follows the rule set")
    wrong = json.loads(json.dumps(smaller))
    wrong["tests"]["t.json"]["cases"][0]["expect"] = None
    wrong["rules"]["r-4662"]["metadata"]["description"] = "changed again"
    lines.clear()
    before = json.dumps(fake.store["custom"], sort_keys=True)
    rc = load(fake, wrong, lines.append)
    t(
        rc == 1 and any(line.startswith("FAIL t.json: a") for line in lines),
        "a case whose rule fires unexpected fails the load",
    )
    t(
        json.dumps(fake.store["custom"], sort_keys=True) == before and fake._diff("test")["rules"],
        "a failed replay promotes nothing to custom, and the test space keeps the change",
    )
    twin = next(iter(fake.detectors.values()))
    fake.detectors["twin"] = twin
    try:
        point_detector(fake, tiny, lines.append)
        t(False, "two detectors of one name stop the load")
    except Failed as e:
        t("2 detectors are named 'homelab'" in str(e), "two detectors of one name stop the load")
    del fake.detectors["twin"]
    moved = json.loads(json.dumps(smaller))
    moved["integration"]["category"] = "elsewhere"
    lines.clear()
    point_detector(fake, moved, lines.append)
    t(
        any("updated to 1 rules" in line for line in lines)
        and next(iter(fake.detectors.values()))["inputs"][0]["detector_input"]["indices"]
        == ["wazuh-events-v5-elsewhere"],
        "a changed integration category moves the detector to its index",
    )
    missing = json.loads(json.dumps(tiny))
    missing["tests"]["t.json"]["cases"][2]["expect_standard"][0]["rule"] = "stock-2"
    lines.clear()
    replay(fake, missing, lines.append)
    t(
        any(line.startswith("FAIL t.json: c") and "did NOT raise stock-2" in line for line in lines),
        "a stock rule that does not fire fails the case",
    )
    try:
        replay(FakeIndexer(lambda r, d: False), tiny, lines.append)
        t(False, "replay before load fails")
    except Failed:
        t(True, "replay before load fails")
    try:
        ok(lambda m, p, b=None: (400, {"error": "x"}), "GET", "/x")
        t(False, "an API error raises")
    except Failed as e:
        t("400" in str(e), "an API error raises, with its status")

    gone = {"message": "The 'test' environment does not exist.", "status": 400}
    answers = [(400, gone), (400, gone), (200, {"message": {"output": {}}})]
    waits = []
    engine_ready(lambda *a: answers.pop(0) if answers else (200, {}), ("test",), pause=lambda: waits.append(1))
    t(len(waits) == 2, "the replay waits while the engine has not loaded a space")
    try:
        engine_ready(lambda *a: (400, gone), ("test",), tries=3, pause=lambda: None)
        t(False, "a space the engine never loads fails")
    except Failed as e:
        t("test space" in str(e), "a space the engine never loads fails")
    try:
        engine_ready(lambda *a: (400, {"message": "bad input"}), ("test",), tries=3, pause=lambda: None)
        t(True, "any other answer counts as ready, and the case itself reports it")
    except Failed:
        t(False, "any other answer counts as ready, and the case itself reports it")

    for good, name in results:
        print(f"{'PASS' if good else 'FAIL'} {name}")
    return 0 if all(good for good, _ in results) else 1


def main() -> int:
    if "--self-test" in sys.argv[1:]:
        # engine_ready's five minutes would otherwise be waited out for real.
        with mock.patch("time.sleep"):
            return self_test()
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("command", choices=["check", "load", "replay"])
    ap.add_argument("--container", default=CONTAINER, help=f"the indexer's container (default {CONTAINER})")
    ap.add_argument("--ruleset", type=pathlib.Path, default=RULESET)
    a = ap.parse_args()
    try:
        rs = read_ruleset(a.ruleset)
        honey, weak = honey_account(GROUP_VARS), weakness_accounts(GROUP_VARS)
        others = [honey, *weak] if honey else weak
        problems = check(rs, honey, weak, relay_blocks(domain_hosts(INVENTORY), gmsa(GROUP_VARS), others))
        for p in problems:
            print(f"FAIL {p}")
        if problems or a.command == "check":
            if not problems:
                print(
                    f"PASS {len(rs['rules'])} rules, {sum(len(f['cases']) for f in rs['tests'].values())} replay cases"
                )
            return 1 if problems else 0
        api = docker_api(a.container)
        if a.command == "load":
            return load(api, rs, print)
        return 1 if replay(api, rs, print) else 0
    except Failed as e:
        print(f"FAIL {e}")
        return 1


if __name__ == "__main__":
    sys.exit(main())
