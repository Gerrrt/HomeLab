#!/usr/bin/env python3
"""Hold the credential inventory to the repository (ADR-0172).

controls/credentials.yaml lists every credential the estate holds: where it is
kept, what it grants and how it is meant to change. An inventory nobody checks
drifts the day a key is added, so this fails when it and the repository
disagree:

  - every key of every stack is named by exactly one row of `credentials` or
    `not_credentials`, and every key a row names exists. A stack's keys are
    those of secrets/<stack>.example.yaml together with the top-level key
    names of the committed secrets/<stack>.sops.yaml, which SOPS leaves in
    plaintext: a key can be in the encrypted file while its template shows it
    only as a comment (the login probe's accounts, ADR-0163);
  - every `secrets.<NAME>` a workflow under .github/workflows reads, apart
    from GITHUB_TOKEN, is named by exactly one row whose `in` is
    `{actions: Gerrrt/HomeLab, ...}`, and every such row's keys are read by a
    workflow;
  - every row has an id (unique), `in`, `grants` and a known `policy`; a
    `never` row says `why`; a row held outside SOPS and Actions names a
    `source`; every `source` is a file that exists;
  - `reviewed` is a date and not in the future.

It warns, and still passes, when `reviewed` is older than `review_every_days`:
an overdue review is a job for the owner, not a reason to block a merge.

WHAT IT DOES NOT CHECK

Any value. It reads only the plaintext key names of a *.sops.yaml, and cannot tell whether a credential
is really held only where its row says. That is what the review is for
(docs/runbooks/review-the-credentials.md). Actions secrets of another
repository are taken on the row's word: CI cannot list them.

Usage:
  scripts/check_credentials.py              check controls/credentials.yaml
  scripts/check_credentials.py --self-test  run the fixtures below
"""

from __future__ import annotations

import datetime
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

REPO = pathlib.Path(__file__).resolve().parent.parent
INVENTORY = "controls/credentials.yaml"
THIS_REPO = "Gerrrt/HomeLab"
POLICIES = ("rotate-on-exposure", "expires", "bootstrap-only", "never")
# A top-level key, as scripts/secrets-env.sh accepts one: any shell
# identifier. `sops` is the encrypted file's own metadata block, not a key.
TEMPLATE_KEY = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*):")
NOT_A_KEY = {"sops"}
EXPRESSION = re.compile(r"\$\{\{(.*?)\}\}", re.DOTALL)
# Both ways an expression can read a secret: secrets.NAME and secrets['NAME']
# (or "NAME"). Actions secret names are case-insensitive, so they are compared
# upper-cased.
WORKFLOW_SECRET = re.compile(
    r"\bsecrets\s*(?:\.\s*([A-Za-z_][A-Za-z0-9_]*)|\[\s*(['\"])([A-Za-z_][A-Za-z0-9_]*)\2\s*\])"
)
IGNORED_SECRETS = {"GITHUB_TOKEN"}


def template_keys(text: str) -> list[str]:
    """Top-level keys of an example template. Commented-out keys do not count."""
    return [m.group(1) for line in text.splitlines() if (m := TEMPLATE_KEY.match(line)) and m.group(1) not in NOT_A_KEY]


def stack_keys(template: str, encrypted: str | None) -> list[str]:
    """A stack's keys: its template's, then any only the encrypted file has."""
    keys = template_keys(template)
    for key in template_keys(encrypted or ""):
        if key not in keys:
            keys.append(key)
    return keys


def workflow_secrets(texts: list[str]) -> set[str]:
    found: set[str] = set()
    for text in texts:
        for expr in EXPRESSION.findall(text):  # only inside ${{ }}, not prose
            for dotted, _, indexed in WORKFLOW_SECRET.findall(expr):
                found.add((dotted or indexed).upper())
    return found - IGNORED_SECRETS


def _as_date(value: object) -> datetime.date | None:
    if isinstance(value, datetime.date):
        return value
    if isinstance(value, str):
        try:
            return datetime.date.fromisoformat(value)
        except ValueError:
            return None
    return None


def check(
    doc: object,
    templates: dict[str, list[str]],
    used_secrets: set[str],
    exists,
    today: datetime.date,
) -> tuple[list[str], list[str], int]:
    """Return (problems, warnings, credential count)."""
    if not isinstance(doc, dict):
        return [f"{INVENTORY} is not a mapping"], [], 0
    problems: list[str] = []
    warnings: list[str] = []

    reviewed = _as_date(doc.get("reviewed"))
    every = doc.get("review_every_days")
    if reviewed is None:
        problems.append("`reviewed` must be a date, YYYY-MM-DD")
    elif reviewed > today:
        problems.append(f"`reviewed` {reviewed} is in the future")
    if not isinstance(every, int) or isinstance(every, bool) or every < 1:
        problems.append("`review_every_days` must be a whole number of days")
    elif reviewed is not None and (today - reviewed).days > every:
        warnings.append(
            f"the credential review is {(today - reviewed).days} days old, over {every}: "
            "run docs/runbooks/review-the-credentials.md"
        )

    # (stack, key) -> where it was named, to catch a key named twice.
    named: dict[tuple[str, str], str] = {}
    actions_named: dict[str, str] = {}

    def name_places(places: object, owner: str) -> None:
        if not isinstance(places, list) or not places:
            problems.append(f"{owner}: `in` must be a non-empty list")
            return
        for place in places:
            if not isinstance(place, dict):
                problems.append(f"{owner}: each `in` entry must be a mapping")
                continue
            kinds = [k for k in ("sops", "actions", "held") if k in place]
            if len(kinds) != 1:
                problems.append(f"{owner}: each `in` entry needs exactly one of sops, actions, held")
                continue
            kind = kinds[0]
            if kind == "held":
                if not isinstance(place["held"], str) or not place["held"].strip():
                    problems.append(f"{owner}: `held` must say where")
                continue
            keys = place.get("keys")
            if not isinstance(keys, list) or not keys or not all(isinstance(k, str) for k in keys):
                problems.append(f"{owner}: `{kind}` needs a non-empty list of `keys`")
                continue
            if kind == "sops":
                stack = place["sops"]
                if stack not in templates:
                    problems.append(f"{owner}: no stack {stack} under secrets/")
                    continue
                for key in keys:
                    if key not in templates[stack]:
                        problems.append(f"{owner}: {key} is not a key of stack {stack} under secrets/")
                    elif (stack, key) in named:
                        problems.append(f"{owner}: {stack}/{key} is already named by {named[(stack, key)]}")
                    else:
                        named[(stack, key)] = owner
            else:
                repo = place["actions"]
                if repo != THIS_REPO:
                    continue  # another repository's secrets: not visible from here
                for key in keys:
                    if key not in used_secrets:
                        problems.append(f"{owner}: no workflow in this repository reads secrets.{key}")
                    elif key in actions_named:
                        problems.append(f"{owner}: secrets.{key} is already named by {actions_named[key]}")
                    else:
                        actions_named[key] = owner

    rows = doc.get("credentials")
    if not isinstance(rows, list) or not rows:
        problems.append("`credentials` must be a non-empty list")
        rows = []
    ids: set[str] = set()
    for i, row in enumerate(rows):
        if not isinstance(row, dict):
            problems.append(f"credentials[{i}] is not a mapping")
            continue
        rid = row.get("id")
        owner = f"credential {rid}" if isinstance(rid, str) and rid else f"credentials[{i}]"
        if not isinstance(rid, str) or not re.fullmatch(r"[a-z0-9][a-z0-9-]*", rid):
            problems.append(f"{owner}: `id` must be lower case letters, digits and hyphens")
        elif rid in ids:
            problems.append(f"{owner}: the id is used twice")
        else:
            ids.add(rid)
        if not isinstance(row.get("grants"), str) or not row["grants"].strip():
            problems.append(f"{owner}: `grants` must say what it opens")
        policy = row.get("policy")
        if policy not in POLICIES:
            problems.append(f"{owner}: `policy` must be one of {', '.join(POLICIES)}")
        if policy == "never" and not (isinstance(row.get("why"), str) and row["why"].strip()):
            problems.append(f"{owner}: a `never` policy needs `why`")
        places = row.get("in")
        name_places(places, owner)
        held = isinstance(places, list) and any(isinstance(p, dict) and "held" in p for p in places)
        source = row.get("source")
        if source is not None:
            if not isinstance(source, str) or not exists(source):
                problems.append(f"{owner}: source {source!r} does not exist")
        elif held:
            problems.append(f"{owner}: a credential held outside SOPS and Actions needs a `source`")

    others = doc.get("not_credentials", [])
    if not isinstance(others, list):
        problems.append("`not_credentials` must be a list")
        others = []
    for i, row in enumerate(others):
        owner = f"not_credentials[{i}]"
        if not isinstance(row, dict):
            problems.append(f"{owner} is not a mapping")
            continue
        if not (isinstance(row.get("why"), str) and row["why"].strip()):
            problems.append(f"{owner}: needs `why`")
        place = row.get("in")
        if not isinstance(place, dict) or "sops" not in place:
            problems.append(f"{owner}: `in` must be one {{sops: <stack>, keys: [...]}} entry")
            continue
        name_places([place], owner)

    for stack, keys in sorted(templates.items()):
        for key in keys:
            if (stack, key) not in named:
                problems.append(
                    f"stack {stack}'s {key} is in no row: add it to "
                    f"`credentials`, or to `not_credentials` with the reason"
                )
    for key in sorted(used_secrets - set(actions_named)):
        problems.append(f"a workflow reads secrets.{key}, and no row with actions: {THIS_REPO} names it")

    return problems, warnings, len(ids)


# --- self-test -----------------------------------------------------------------

TODAY = datetime.date(2026, 12, 4)
TEMPLATES = {"obs": ["ADMIN_USER", "ADMIN_PASSWORD"], "lab": ["TOKEN"]}
SECRETS = {"AUDIT_TOKEN"}


def _doc(**over) -> dict:
    doc = {
        "reviewed": "2026-12-01",
        "review_every_days": 92,
        "credentials": [
            {
                "id": "admin",
                "in": [{"sops": "obs", "keys": ["ADMIN_PASSWORD"]}],
                "grants": "x",
                "policy": "bootstrap-only",
            },
            {"id": "token", "in": [{"sops": "lab", "keys": ["TOKEN"]}], "grants": "x", "policy": "rotate-on-exposure"},
            {
                "id": "audit",
                "in": [{"actions": THIS_REPO, "keys": ["AUDIT_TOKEN"]}],
                "grants": "x",
                "policy": "expires",
            },
            {
                "id": "age",
                "in": [{"held": "a host file"}],
                "grants": "x",
                "policy": "never",
                "why": "y",
                "source": "docs/a.md",
            },
        ],
        "not_credentials": [{"in": {"sops": "obs", "keys": ["ADMIN_USER"]}, "why": "a user name"}],
    }
    doc.update(over)
    return doc


def _with_row(i: int, **over) -> dict:
    doc = _doc()
    doc["credentials"][i] = {**doc["credentials"][i], **over}
    return doc


def self_test() -> int:
    def outcome(doc, templates=TEMPLATES, used=SECRETS) -> tuple[int, int]:
        problems, warnings, _ = check(doc, templates, used, lambda p: p == "docs/a.md", TODAY)
        return len(problems), len(warnings)

    no_why = _with_row(3)
    del no_why["credentials"][3]["why"]
    no_source = _with_row(3)
    del no_source["credentials"][3]["source"]
    twice = _doc()
    twice["credentials"].append(
        {"id": "dup", "in": [{"sops": "lab", "keys": ["TOKEN"]}], "grants": "x", "policy": "expires"}
    )

    cases = [
        ("a complete inventory passes", outcome(_doc()), (0, 0)),
        ("a review older than its period warns", outcome(_doc(reviewed="2026-08-01")), (0, 1)),
        (
            "another repository's secrets are taken on trust",
            outcome(_with_row(2, **{"in": [{"actions": "o/other", "keys": ["X"]}]}), used=set()),
            (0, 0),
        ),
        ("a commented-out key in a template is not a key", (template_keys("A: 1\n# B: 2\n  C: 3\n"), 0), (["A"], 0)),
        (
            "a key only the encrypted file has is a key",
            (stack_keys("A: 1\n# B: 2\n", "A: ENC[x]\nB: ENC[y]\nsops:\n  mac: z\n"), 0),
            (["A", "B"], 0),
        ),
        (
            "a lower-case or underscore key is a key; sops: is not",
            (template_keys("api_token: x\n_PRIVATE: y\nsops:\n  mac: z\n"), 0),
            (["api_token", "_PRIVATE"], 0),
        ),
        (
            "an indexed secret is read, and names compare upper-cased",
            (
                sorted(
                    workflow_secrets(
                        ["${{ secrets['NEW_TOKEN'] }} ${{ secrets[\"b\"] }} ${{ secrets.audit_pr_token }}"]
                    )
                ),
                0,
            ),
            (["AUDIT_PR_TOKEN", "B", "NEW_TOKEN"], 0),
        ),
        (
            "GITHUB_TOKEN is not inventoried",
            (sorted(workflow_secrets(["${{ secrets.GITHUB_TOKEN }} ${{ secrets.X }}"])), 0),
            (["X"], 0),
        ),
        # Negative fixtures: each must fail.
        ("a template key in no row fails", outcome(_doc(), templates={**TEMPLATES, "lab": ["TOKEN", "NEW"]}), (1, 0)),
        ("a workflow secret in no row fails", outcome(_doc(), used={"AUDIT_TOKEN", "NEW"}), (1, 0)),
        (
            "a row naming a key no template has fails",
            outcome(_with_row(1, **{"in": [{"sops": "lab", "keys": ["TOKEN", "GONE"]}]})),
            (1, 0),
        ),
        (
            "a row naming a stack with no template fails",
            outcome(_with_row(1, **{"in": [{"sops": "nope", "keys": ["TOKEN"]}]})),
            (2, 0),
        ),
        ("a key named twice fails", outcome(twice), (1, 0)),
        ("an actions row no workflow reads fails", outcome(_doc(), used=set()), (1, 0)),
        ("an unknown policy fails", outcome(_with_row(0, policy="sometimes")), (1, 0)),
        ("a never policy without why fails", outcome(no_why), (1, 0)),
        ("a held credential without a source fails", outcome(no_source), (1, 0)),
        ("a source that does not exist fails", outcome(_with_row(3, source="docs/gone.md")), (1, 0)),
        ("a row with no grants fails", outcome(_with_row(0, grants="")), (1, 0)),
        ("a duplicate id fails", outcome(_with_row(1, id="admin")), (1, 0)),
        ("an entry with two kinds fails", outcome(_with_row(3, **{"in": [{"held": "x", "sops": "obs"}]})), (1, 0)),
        ("secrets. in a comment is not a secret", (sorted(workflow_secrets(["# .purge-secrets.txt\n"])), 0), ([], 0)),
        ("a review in the future fails", outcome(_doc(reviewed="2027-01-01")), (1, 0)),
        ("a review that is not a date fails", outcome(_doc(reviewed="soon")), (1, 0)),
        (
            "a not_credentials row without why fails",
            outcome(_doc(not_credentials=[{"in": {"sops": "obs", "keys": ["ADMIN_USER"]}}])),
            (1, 0),
        ),
    ]
    failed = 0
    for name, got, want in cases:
        if got == want:
            print(f"  PASS {name}")
        else:
            failed += 1
            print(f"  FAIL {name} (got {got}, expected {want})")
    print(f"{len(cases) - failed}/{len(cases)} fixtures passed")
    return 1 if failed else 0


def main() -> int:
    if "--self-test" in sys.argv[1:]:
        return self_test()
    from _deps import require_yaml

    yaml = require_yaml()
    path = REPO / INVENTORY
    if not path.exists():
        print(f"check_credentials: {INVENTORY} is missing", file=sys.stderr)
        return 1
    doc = yaml.safe_load(path.read_text(encoding="utf-8"))
    templates = {}
    for p in sorted((REPO / "secrets").glob("*.example.yaml")):
        stack = p.name.removesuffix(".example.yaml")
        encrypted = REPO / "secrets" / f"{stack}.sops.yaml"
        templates[stack] = stack_keys(
            p.read_text(encoding="utf-8"),
            encrypted.read_text(encoding="utf-8") if encrypted.exists() else None,
        )
    used = workflow_secrets(
        [p.read_text(encoding="utf-8") for p in sorted((REPO / ".github" / "workflows").glob("*.y*ml"))]
    )
    problems, warnings, count = check(doc, templates, used, lambda p: (REPO / p).is_file(), datetime.date.today())
    for w in warnings:
        print(f"warning: {w}", file=sys.stderr)
    for p in problems:
        print(f"check_credentials: {p}", file=sys.stderr)
    if problems:
        return 1
    keys = sum(len(v) for v in templates.values())
    print(
        f"credential inventory OK — {count} credentials; all {keys} secrets keys "
        f"and {len(used)} workflow secrets accounted for"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
