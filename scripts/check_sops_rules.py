#!/usr/bin/env python3
"""Assert every creation_rule in .sops.yaml matches the file it was written for.

Why this exists
---------------
ADR-0020 gave `stacks/lab` its own creation_rule and its own age recipient,
above the catch-all, because that catch-all matches ALL of secrets/ — so a
recipient added to it can decrypt the estate's SNMP communities and Grafana
admin password. A lab host holding the estate's credentials inverts the trust
direction ADR-0007 exists to protect.

The rule shipped as:

    path_regex: secrets/lab\\..*\\.sops\\.ya?ml$

which cannot match `secrets/lab.sops.yaml`. After `secrets/lab\\.` consumes the
only dot before `sops`, `\\.sops\\.` has no second dot left to match; it would
have matched `secrets/lab.something.sops.yaml` and nothing else. So the rule
matched NOTHING, sops fell through to the catch-all, and `make secrets-init
STACK=lab` on the guest encrypted the lab's secrets to the ESTATE's key —
doing precisely what the rule was added to prevent, and reporting success.

Nothing caught it. sops does not warn about a rule that matches no file: it
just uses the next one. The separation existed in the file, was reviewed, was
merged, and was not real. It surfaced days later on the lab guest as sops'
"no identity matched any of the recipients", which names the symptom and not
the cause.

What this asserts
-----------------
1. Every stack's secrets file resolves to some rule — otherwise sops refuses to
   encrypt it at all, which is loud but worth naming here rather than at deploy
   time on a machine you had to walk to.

2. **Every rule matches at least one real path.** This is the one that would
   have caught the bug. A creation_rule matching nothing is either a typo or
   dead, and both are indistinguishable from working until the day the
   fall-through matters.

3. Which rule each path resolves to is printed, so the separation ADR-0020
   decided is visible in CI output rather than inferred from two regexes.

4. **A file's recipients are its rule's** (#835). .sops.yaml is policy and the
   `sops:` block in each committed file is fact; they differ for as long as
   somebody added a key and forgot `sops updatekeys`, which is the window
   ADR-0024 calls a recovery path that does not exist.

5. **A stack whose key guards data has two recipients** (#835, ADR-0024).
   `secrets/sensitive.sops.yaml` was born with one on 2026-09-28, after #294
   had closed, and its volume backups were encrypted to the same one key for
   days while the tier held the household's vault. Nothing noticed: no alert
   counts a file's recipients.
   Which stacks need two is a list, below, with the reason for each.

The paths are derived, not listed: the stacks come from scripts/stacks.sh, the
one definition of what a stack is, a secrets file that belongs to no stack
(tofu, gjallarhorn) is known by its committed secrets/<name>.example.yaml, and the firewall backup path is the shape
scripts/backup-firewall.sh actually writes. A hand-kept list here would be the
fourth copy of something and would rot the same way.

Usage: scripts/check_sops_rules.py
"""

from __future__ import annotations

import pathlib
import re
import subprocess
import sys
from collections.abc import Callable

# PyYAML from the one pinned bootstrap, scripts/_deps.py (#848).
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from _deps import require_yaml

yaml = require_yaml()

REPO = pathlib.Path(__file__).resolve().parent.parent
POLICY = REPO / ".sops.yaml"

# The secrets files whose key, if lost, loses DATA rather than a credential
# that can be made again (#835). Each is read from the committed file's own
# `sops:` block, not from .sops.yaml, for key-recipients.sh's reason.
#
# soc is NOT here, deliberately. Its key opens only passwords and tokens that a
# rebuild regenerates, and none of its backups are encrypted to it: losing
# odin's key costs an evening, not a vault. The lab WAS in that position until
# #485 put golem's PBS encryption key in its file (#671).
SECOND_RECIPIENT_REQUIRED = {
    "secrets/observability.sops.yaml": "the estate's own secrets keep ADR-0024's second, offline recipient, "
    "though its volume backups are no longer encrypted to this key (ADR-0206)",
    "secrets/sensitive.sops.yaml": "trinity's key also encrypts the tier's volume backups, Vaultwarden's "
    "among them (backup-volumes.sh STACK=sensitive)",
    "secrets/tofu.sops.yaml": "the state passphrase: without it the encrypted OpenTofu state is unreadable (ADR-0076)",
    "secrets/lab.sops.yaml": "PBS_ENCRYPTION_KEY, the only key that reads Saruman's backups on golem, so the "
    "lab key cannot be the only way in (#671)",
}


# The stacks whose secrets file the estate catch-all rule is meant to
# encrypt. Every other stack either has a rule of its own or has no secrets
# file at all: media and wiki by decision (.sops.yaml, secrets/README.md),
# which leaves their path on the catch-all, "harmless ONLY while that file does
# not exist". A secrets file for any of them on the catch-all is a host's
# secrets encrypted to the estate key: ADR-0020's and ADR-0030's recipient
# separation, eroding with nothing to say so (#1437).
CATCH_ALL_STACKS = {
    "observability": "the estate itself: prometheus holds the estate key",
}


def check_separation(
    rules: list[dict], matched_by: dict[str, str], exists: Callable[[str], bool] | None = None
) -> list[str]:
    """Each stack lands on its own rule or a listed catch-all one, and no host
    key opens two rules' files.

    A rule's FIRST recipient is its host key. The second recipient (ADR-0024)
    is meant to be on several rules and is not compared.
    """
    exists = exists or (lambda path: (REPO / path).exists())
    problems: list[str] = []
    catch_all = matched_by.get("secrets/observability.sops.yaml")
    for path, raw in matched_by.items():
        if not path.startswith("secrets/"):
            continue
        stack = path[len("secrets/") : -len(".sops.yaml")]
        on_catch_all = raw == catch_all
        if on_catch_all and stack not in CATCH_ALL_STACKS and exists(path):
            problems.append(
                f"{path} falls through to the catch-all rule {raw!r}, so it would be "
                f"encrypted to the estate key. Give {stack} a creation_rule of its own "
                f"with its host's key, or add it to CATCH_ALL_STACKS with the reason"
            )
        if not on_catch_all and stack in CATCH_ALL_STACKS:
            problems.append(
                f"{stack} is in CATCH_ALL_STACKS but {path} matches its own rule {raw!r}: drop it from the list"
            )
    hosts: dict[str, list[str]] = {}
    for rule in rules:
        keys = [k.strip() for k in str(rule.get("age") or "").split(",") if k.strip()]
        if keys and not keys[0].startswith("REPLACE_WITH_"):
            hosts.setdefault(keys[0], []).append(str(rule.get("path_regex")))
    for rule in rules:
        keys = [k.strip() for k in str(rule.get("age") or "").split(",") if k.strip()]
        for key in keys[1:]:
            if key in hosts:
                hosts[key].append(str(rule.get("path_regex")) + " (as its second)")
    for key, where in hosts.items():
        if len(where) > 1:
            problems.append(
                f"host key {key[:16]}… opens {len(where)} rules' files: {', '.join(where)}. "
                f"One host key per rule, or one host can read another's secrets"
            )
    return problems


def instances() -> list[str]:
    """Second hosts' copies of a stack, each with its own secrets file (ADR-0213).

    An instance is declared by stacks/<stack>/instances/<instance>.env, the
    same file render-config.sh reads, so this is not a second list of them."""
    return sorted(p.stem for p in (REPO / "stacks").glob("*/instances/*.env"))


def templates(names: list[str]) -> list[str]:
    """The secrets files the example templates stand for, by file name.

    A host that runs no stack still has a secrets file and a rule: gjallarhorn's
    is one (ADR-0214). Its template is committed before the encrypted file
    exists, so the rule is checked before anything is encrypted under it."""
    suffix = ".example.yaml"
    return sorted(n[: -len(suffix)] for n in names if n.endswith(suffix) and n != suffix)


def stacks() -> list[str]:
    listed = subprocess.run(
        [str(REPO / "scripts/stacks.sh")],
        capture_output=True,
        text=True,
        check=True,
    )
    return listed.stdout.split()


def rule_keys(rule: dict) -> set[str]:
    return {k.strip() for k in str(rule.get("age") or "").split(",") if k.strip()}


def file_recipients(path: pathlib.Path) -> set[str]:
    """The age recipients a committed sops file is encrypted to right now."""
    doc = yaml.safe_load(path.read_text(encoding="utf-8")) or {}
    return {
        str(entry.get("recipient", "")).strip()
        for entry in ((doc.get("sops") or {}).get("age") or [])
        if entry.get("recipient")
    }


def check_recipients(
    files: dict[str, set[str]],
    rule_for: dict[str, set[str]],
    rule_of: dict[str, str] | None = None,
) -> list[str]:
    """Checks 4 and 5: each file matches its rule, and the data-guarding ones
    have two recipients. Pure, so --self-test can hand it fixtures.

    `rule_of` maps each file to its rule's path_regex, so the repair advice can
    name every file that shares the rule. `make secrets-add-recipient` re-keys
    ONE file (secrets/<STACK>.sops.yaml). On a rule of its own that is the whole
    job; on the catch-all it leaves the rule's other files out of sync, and this
    check would fail on them next. Without `rule_of` every rule is treated as
    unshared, which is what the fixtures before it assumed."""
    rule_of = rule_of or {}
    problems: list[str] = []
    for path, have in sorted(files.items()):
        siblings = sorted(
            p for p in files if p != path and rule_of.get(p) is not None and rule_of.get(p) == rule_of.get(path)
        )
        sharing = [path, *siblings]
        rekey = " ".join(f"`sops updatekeys {p}`" for p in sharing)
        want = rule_for.get(path)
        if want is not None and not any(k.startswith("REPLACE_WITH_") for k in want) and have != want:
            missing = ", ".join(sorted(want - have)) or "none"
            extra = ", ".join(sorted(have - want)) or "none"
            # Not `make secrets-add-recipient`: that ADDS a key to the rule. Here
            # the rule and the file already disagree, so the repair is to decide
            # which is right and make the other agree — and a key passed to it
            # that the rule already lists would be written into it twice.
            problems.append(
                f"{path} is encrypted to recipients its rule does not list, or "
                f"not to ones it does (rule only: {missing}; file only: "
                f"{extra}). Decide which side is right and fix .sops.yaml if it "
                f"is the rule that is wrong, then, on a host that holds one of "
                f"the file's current keys, run {rekey}"
            )
        reason = SECOND_RECIPIENT_REQUIRED.get(path)
        if reason and len(have) < 2:
            if siblings:
                how = (
                    f"Add the technical second's public key to that rule in "
                    f".sops.yaml, then re-key every file the rule matches, on a "
                    f"host that holds a current key: {rekey}. Not `make "
                    f"secrets-add-recipient` — it re-keys only one of them"
                )
            else:
                how = (
                    f"Add the technical second: `make secrets-add-recipient "
                    f"STACK={pathlib.Path(path).name.split('.')[0]} "
                    f"PUBKEY=age1...` on the host that holds the current key"
                )
            problems.append(
                f"{path} opens with {len(have)} key — {reason}, so losing that key loses data (ADR-0024). {how}"
            )
    return problems


def match_rules(patterns: list[tuple[str, re.Pattern[str]]], paths: list[str]) -> tuple[list[str], dict[str, str]]:
    """Each path's first matching rule, as sops picks it, and the problems: a
    path no rule matches, and a rule no path reaches."""
    problems: list[str] = []
    matched_by: dict[str, str] = {}
    used: set[str] = set()
    for path in paths:
        hit = next((raw for raw, pat in patterns if pat.search(path)), None)
        if hit is None:
            problems.append(f"{path} matches no creation_rule in {POLICY.name} — sops will refuse to encrypt it")
            continue
        matched_by[path] = hit
        used.add(hit)

    # The assertion that would have caught the lab rule.
    for raw, _pat in patterns:
        if raw not in used:
            problems.append(
                f"creation_rule {raw!r} matches none of the files this "
                f"repository encrypts — sops does not warn about a dead rule, "
                f"it silently uses the next one, so the recipient separation "
                f"this rule was added for is not in effect (ADR-0020)"
            )
    return problems, matched_by


def self_test() -> int:
    one, two, three = "age1one", "age1two", "age1three"
    cases = [
        (
            "one recipient on a data-guarding file fails",
            {"secrets/sensitive.sops.yaml": {one}},
            {"secrets/sensitive.sops.yaml": {one}},
            1,
        ),
        (
            "two recipients, matching the rule, passes",
            {"secrets/sensitive.sops.yaml": {one, two}},
            {"secrets/sensitive.sops.yaml": {one, two}},
            0,
        ),
        (
            "one recipient on a regenerable-credentials file passes",
            {"secrets/soc.sops.yaml": {one}},
            {"secrets/soc.sops.yaml": {one}},
            0,
        ),
        (
            "a rule edited without updatekeys fails, even with two in the file",
            {"secrets/sensitive.sops.yaml": {one, two}},
            {"secrets/sensitive.sops.yaml": {one, two, three}},
            1,
        ),
        (
            "a file re-keyed to a recipient the rule lacks fails",
            {"secrets/soc.sops.yaml": {one, two}},
            {"secrets/soc.sops.yaml": {one}},
            1,
        ),
        (
            "a rule still holding its placeholder is not compared",
            {"secrets/sensor.sops.yaml": {one}},
            {"secrets/sensor.sops.yaml": {"REPLACE_WITH_SENSOR_AGE_PUBLIC_KEY"}},
            0,
        ),
    ]
    failed = 0
    for name, files, rules, want in cases:
        got = len(check_recipients(files, rules))
        ok = got == want
        failed += not ok
        print(f"  {'PASS' if ok else 'FAIL'} {name}" + ("" if ok else f" (got {got} problem(s), expected {want})"))

    # The advice, not just the verdict (#866 review): a file on a shared rule
    # must be told to re-key every file the rule matches, and never pointed at
    # secrets-add-recipient, which re-keys one; a file on its own rule may be.
    catch_all = "(secrets/.*|backups/firewall/.*)"
    shared = check_recipients(
        {"secrets/observability.sops.yaml": {one}, "secrets/wiki.sops.yaml": {one}},
        {"secrets/observability.sops.yaml": {one}, "secrets/wiki.sops.yaml": {one}},
        {"secrets/observability.sops.yaml": catch_all, "secrets/wiki.sops.yaml": catch_all},
    )
    alone = check_recipients(
        {"secrets/sensitive.sops.yaml": {one}},
        {"secrets/sensitive.sops.yaml": {one}},
        {"secrets/sensitive.sops.yaml": "secrets/sensitive"},
    )
    drift = check_recipients(
        {"secrets/sensitive.sops.yaml": {one, two}},
        {"secrets/sensitive.sops.yaml": {one, two, three}},
    )
    advice = [
        (
            "a shared rule's file is told to re-key its sibling too",
            len(shared) == 1 and "sops updatekeys secrets/wiki.sops.yaml" in shared[0],
        ),
        (
            "a shared rule's file is not pointed at secrets-add-recipient",
            len(shared) == 1
            and "Not `make secrets-add-recipient`" in shared[0]
            and "`make secrets-add-recipient STACK" not in shared[0],
        ),
        (
            "a file on its own rule may use secrets-add-recipient",
            len(alone) == 1 and "make secrets-add-recipient STACK=sensitive" in alone[0],
        ),
        (
            "rule/file drift is repaired by updatekeys, not secrets-add-recipient",
            len(drift) == 1
            and "sops updatekeys secrets/sensitive.sops.yaml" in drift[0]
            and "secrets-add-recipient" not in drift[0],
        ),
    ]
    for name, ok in advice:
        failed += not ok
        print(f"  {'PASS' if ok else 'FAIL'} {name}")

    # Recipient separation (#1437).
    ca = "(secrets/.*|backups/firewall/.*)"
    base = [
        {"path_regex": "secrets/lab", "age": "age1lab, age1second"},
        {"path_regex": ca, "age": "age1estate, age1second"},
    ]
    sep = [
        (
            "a listed stack on the catch-all, and a stack on its own rule, pass",
            check_separation(
                base, {"secrets/observability.sops.yaml": ca, "secrets/lab.sops.yaml": "secrets/lab"}, lambda p: True
            ),
            0,
        ),
        (
            "a stack on the catch-all with no secrets file (media, wiki) passes",
            check_separation(
                base, {"secrets/observability.sops.yaml": ca, "secrets/media.sops.yaml": ca}, lambda p: "media" not in p
            ),
            0,
        ),
        (
            "a stack whose secrets file falls through to the catch-all fails",
            check_separation(
                base, {"secrets/observability.sops.yaml": ca, "secrets/newhost.sops.yaml": ca}, lambda p: True
            ),
            1,
        ),
        (
            "a listed stack that now has its own rule fails, so the list cannot go stale",
            check_separation(
                [{"path_regex": "secrets/observability", "age": "age1estate"}] + base,
                {"secrets/observability.sops.yaml": "secrets/observability", "secrets/wiki.sops.yaml": ca},
                lambda p: "wiki" not in p,
            ),
            1,
        ),
        (
            "the shared second recipient on every rule passes",
            check_separation(base, {"secrets/observability.sops.yaml": ca}, lambda p: True),
            0,
        ),
        (
            # ADR-0206: the backups are encrypted to keys no host holds. The
            # estate key on that rule, first or second, is one host key on two
            # rules, and this check is what refuses it.
            "the estate key on the backup rule fails",
            check_separation(
                base + [{"path_regex": "(backups/firewall/.*)", "age": "age1operator, age1estate"}],
                {"secrets/observability.sops.yaml": ca},
                lambda p: True,
            ),
            1,
        ),
        (
            "the operator's key and the second on the backup rule pass",
            check_separation(
                base + [{"path_regex": "(backups/firewall/.*)", "age": "age1operator, age1second"}],
                {"secrets/observability.sops.yaml": ca},
                lambda p: True,
            ),
            0,
        ),
        (
            "one host key on two rules fails",
            check_separation(
                base + [{"path_regex": "secrets/soc", "age": "age1lab"}],
                {"secrets/observability.sops.yaml": ca},
                lambda p: True,
            ),
            1,
        ),
    ]
    for name, got, want in sep:
        ok = len(got) == want
        failed += not ok
        print(f"  {'PASS' if ok else 'FAIL'} {name}" + ("" if ok else f" (got {got})"))

    # The dead-rule assertion, the one the script exists for: the lab rule as
    # first written could never match, and sops used the next rule silently.
    def rules_for(*raw: str) -> list[tuple[str, re.Pattern[str]]]:
        return [(r, re.compile(r)) for r in raw]

    paths = ["secrets/lab.sops.yaml", "secrets/observability.sops.yaml"]
    dead = [
        ("a rule for each path passes", rules_for(r"secrets/lab\.sops\.yaml$", r"secrets/.*\.sops\.yaml$"), paths, 0),
        (
            "the original lab regex, which matches nothing, fails",
            rules_for(r"secrets/lab\..*\.sops\.ya?ml$", r"secrets/.*\.sops\.yaml$"),
            paths,
            1,
        ),
        ("a path no rule matches fails", rules_for(r"secrets/lab\.sops\.yaml$"), paths, 1),
    ]
    for name, patterns, where, want in dead:
        got, _ = match_rules(patterns, where)
        ok = len(got) == want
        failed += not ok
        print(f"  {'PASS' if ok else 'FAIL'} {name}" + ("" if ok else f" (got {got})"))

    # A secrets file with no stack behind it (gjallarhorn): its template is what
    # makes its rule live, and what shows the file landing on the catch-all.
    c2 = [f"secrets/{n}.sops.yaml" for n in templates(["c2.example.yaml", "c2.sops.yaml", "README.md"])]
    c2_rule, rest = r"secrets/c2(\..+)?\.sops\.ya?ml$", r"secrets/.*\.sops\.ya?ml$"
    estate = "secrets/observability.sops.yaml"
    _, fell = match_rules(rules_for(rest), [estate, *c2])
    standalone = [
        ("a template names its secrets file, and nothing else does", c2 == ["secrets/c2.sops.yaml"]),
        ("a rule whose only file has a template and no stack is live", not match_rules(rules_for(c2_rule), c2)[0]),
        (
            "a template's file with no rule of its own is caught on the catch-all",
            len(check_separation([{"path_regex": rest, "age": "age1estate"}], fell, lambda p: True)) == 1,
        ),
    ]
    for name, ok in standalone:
        failed += not ok
        print(f"  {'PASS' if ok else 'FAIL'} {name}")
    return 1 if failed else 0


def main() -> int:
    if not POLICY.exists():
        print(f"no {POLICY.name}", file=sys.stderr)
        return 1

    policy = yaml.safe_load(POLICY.read_text(encoding="utf-8")) or {}
    rules = policy.get("creation_rules") or []
    if not rules:
        print(f"{POLICY.name} declares no creation_rules", file=sys.stderr)
        return 1

    patterns: list[tuple[str, re.Pattern[str]]] = []
    problems: list[str] = []
    for rule in rules:
        raw = rule.get("path_regex")
        if not raw:
            problems.append("a creation_rule has no path_regex")
            continue
        try:
            patterns.append((raw, re.compile(raw)))
        except re.error as exc:
            problems.append(f"path_regex {raw!r} does not compile — {exc}")

    # The paths sops is actually asked to encrypt. Stack secrets files, plus one
    # firewall export and one switch export: the stamp is arbitrary, so any
    # well-formed name stands in for the whole class.
    examples = templates([p.name for p in (REPO / "secrets").iterdir()])
    names = dict.fromkeys((*stacks(), *instances(), *examples))
    paths = [f"secrets/{name}.sops.yaml" for name in names]
    paths.append("backups/firewall/config-20260101T000000Z.sops.yaml")
    paths.append("backups/switch/config-20260101T000000Z.sops.yaml")

    found, matched_by = match_rules(patterns, paths)
    problems.extend(found)
    problems.extend(check_separation(rules, matched_by))

    # Checks 4 and 5, over every committed secrets file, tofu's included.
    files: dict[str, set[str]] = {}
    rule_for: dict[str, set[str]] = {}
    rule_of: dict[str, str] = {}
    for path in sorted((REPO / "secrets").glob("*.sops.yaml")):
        rel = path.relative_to(REPO).as_posix()
        files[rel] = file_recipients(path)
        hit = next((raw for raw, pat in patterns if pat.search(rel)), None)
        rule = next((r for r in rules if r.get("path_regex") == hit), None)
        if rule is not None:
            rule_for[rel] = rule_keys(rule)
            rule_of[rel] = hit
    problems.extend(check_recipients(files, rule_for, rule_of))

    if problems:
        for problem in problems:
            print(f"  {problem}", file=sys.stderr)
        return 1

    print(f"{POLICY.name} OK — {len(patterns)} creation_rule(s), each matching:")
    for path, raw in matched_by.items():
        print(f"  {path} -> {raw}")
    return 0


if __name__ == "__main__":
    if "--self-test" in sys.argv[1:]:
        raise SystemExit(self_test())
    raise SystemExit(main())
