#!/usr/bin/env python3
"""A risky pull request needs the owner's `human-read` label (ADR-0175).

Claude works through the owner's GitHub token, so GitHub cannot tell its
actions from the owner's: an approval, a review or a label all show the same actor.
What can still be told apart is a rule Claude keeps. CLAUDE.md bars every
Claude session from adding, removing or asking a tool to add the `human-read`
label, so the label is the one mark on a pull request that only the owner
puts there, after reading the diff.

This checker fails a pull request that changes a RISKY path and does not carry
the label. Everything else passes untouched. The workflow job that runs it
(close-keywords.yml, "Human read") removes the label on every push, so a label
always refers to the commits the owner read, never to ones pushed after.

The job fetches this file from the BASE commit, not the pull request's head,
so a pull request cannot loosen the check it is being judged by. That is also
why changing this file is itself risky.

WHAT IT CANNOT DO

Stop a session that ignores CLAUDE.md. The label is a convention the session
keeps, not a permission GitHub enforces; the audit trail is the label's
`labeled` event, which this prints. ADR-0175 says why that is still worth
having and what would make it stronger.

Usage:
  scripts/check_human_read.py --pr N [--repo OWNER/NAME]   needs GH_TOKEN
  scripts/check_human_read.py --paths FILE...               classify paths only
  scripts/check_human_read.py --self-test
"""

from __future__ import annotations

import fnmatch
import json
import os
import subprocess
import sys

LABEL = "human-read"

# The gates themselves, the secrets, and what reaches a host with privilege.
# A pattern ending in /** matches everything under that directory.
RISKY = (
    # What decides whether a change may merge, and how Claude behaves.
    ".github/**",
    ".claude/**",
    "CLAUDE.md",
    "actions.lock",
    ".gitleaks*.toml",
    "scripts/check_human_read.py",
    "scripts/check-ruleset.sh",
    "scripts/converge.sh",
    "scripts/lint.sh",
    "scripts/validate.sh",
    "scripts/self-tests.sh",
    # Secrets and who can read them.
    "secrets/**",
    ".sops.yaml",
    # Infrastructure that converges onto hosts as root.
    "ansible/**",
    "tofu/**",
)


def is_risky(path: str) -> bool:
    for pat in RISKY:
        if pat.endswith("/**"):
            if path.startswith(pat[:-2]):
                return True
        elif fnmatch.fnmatchcase(path, pat):
            return True
    return False


def verdict(paths: list[str], labels: list[str]) -> tuple[bool, list[str]]:
    """(passes, the risky paths)."""
    risky = sorted({p for p in paths if is_risky(p)})
    return (not risky or LABEL in labels), risky


def _gh(path: str) -> object:
    out = subprocess.run(["gh", "api", path], check=True, capture_output=True, text=True).stdout
    return json.loads(out)


def pr_paths(repo: str, pr: int) -> list[str]:
    paths: list[str] = []
    for page in range(1, 31):  # GitHub lists at most 3,000 files
        batch = _gh(f"repos/{repo}/pulls/{pr}/files?per_page=100&page={page}")
        if not isinstance(batch, list) or not batch:
            break
        for f in batch:
            paths.append(f["filename"])
            if f.get("previous_filename"):
                paths.append(f["previous_filename"])
        if len(batch) < 100:
            break
    return paths


def last_labeled(repo: str, pr: int) -> str:
    """Who added the label last, and when, from the issue's events."""
    found = ""
    for page in range(1, 11):
        batch = _gh(f"repos/{repo}/issues/{pr}/events?per_page=100&page={page}")
        if not isinstance(batch, list) or not batch:
            break
        for e in batch:
            if e.get("event") == "labeled" and (e.get("label") or {}).get("name") == LABEL:
                found = f"{(e.get('actor') or {}).get('login', '?')} at {e.get('created_at', '?')}"
        if len(batch) < 100:
            break
    return found


def summary(lines: list[str]) -> None:
    target = os.environ.get("GITHUB_STEP_SUMMARY")
    if target:
        with open(target, "a", encoding="utf-8") as fh:
            fh.write("\n".join(lines) + "\n")


def check_pr(repo: str, pr: int) -> int:
    labels = [lab["name"] for lab in _gh(f"repos/{repo}/issues/{pr}/labels?per_page=100")]
    ok, risky = verdict(pr_paths(repo, pr), labels)
    if not risky:
        print("human read: no risky path changed, no label needed")
        summary(["### Human read: not needed", "", "No path in the risky list changed."])
        return 0
    listing = [f"- `{p}`" for p in risky]
    if ok:
        who = last_labeled(repo, pr) or "unknown"
        print(f"human read: `{LABEL}` present (added by {who}) on {len(risky)} risky path(s)")
        summary(["### Human read: labelled", "", f"`{LABEL}` added by {who}, over:", "", *listing])
        return 0
    print(f"human read: {len(risky)} risky path(s) changed and `{LABEL}` is missing:", file=sys.stderr)
    for p in risky:
        print(f"  {p}", file=sys.stderr)
    summary(
        [
            "### Human read: waiting for the owner",
            "",
            f"These paths need the owner to read the diff and add `{LABEL}`. A push removes it again.",
            "",
            *listing,
        ]
    )
    return 1


def self_test() -> int:
    cases = [
        ("a workflow is risky", is_risky(".github/workflows/ci.yml"), True),
        ("the ruleset file is risky", is_risky(".github/rulesets/main.json"), True),
        ("Claude's settings are risky", is_risky(".claude/settings.json"), True),
        ("CLAUDE.md is risky", is_risky("CLAUDE.md"), True),
        ("a SOPS file is risky", is_risky("secrets/observability.sops.yaml"), True),
        ("the SOPS rules are risky", is_risky(".sops.yaml"), True),
        ("a gitleaks config is risky", is_risky(".gitleaks-audit.toml"), True),
        ("this checker is risky", is_risky("scripts/check_human_read.py"), True),
        ("an ansible role is risky", is_risky("ansible/roles/x/tasks/main.yml"), True),
        ("a doc is not risky", is_risky("docs/runbooks/restore-the-stack.md"), False),
        ("a compose file is not risky", is_risky("stacks/observability/compose.yaml"), False),
        ("another checker is not risky", is_risky("scripts/check_docs.py"), False),
        ("a name that only starts like a directory is not risky", is_risky(".githubx/a"), False),
        ("a nested CLAUDE.md is not the root one", is_risky("docs/CLAUDE.md"), False),
        ("no risky path passes without the label", verdict(["docs/a.md"], [])[0], True),
        ("a risky path with the label passes", verdict(["CLAUDE.md"], [LABEL])[0], True),
        # Negative fixtures: each must fail.
        ("a risky path without the label fails", verdict(["docs/a.md", "CLAUDE.md"], ["docs"])[0], False),
        ("a renamed-away risky path still counts", verdict(["tofu/old.tf", "docs/new.md"], [])[0], False),
        ("a label with a similar name does not count", verdict([".sops.yaml"], ["human-read-later"])[0], False),
    ]
    failed = 0
    for name, got, want in cases:
        if got == want:
            print(f"  PASS {name}")
        else:
            failed += 1
            print(f"  FAIL {name} (got {got!r}, expected {want!r})")
    print(f"{len(cases) - failed}/{len(cases)} fixtures passed")
    return 1 if failed else 0


def main(argv: list[str]) -> int:
    if "--self-test" in argv:
        return self_test()
    if argv[:1] == ["--paths"]:
        for p in argv[1:]:
            print(f"{'risky' if is_risky(p) else 'ok   '} {p}")
        return 0
    if "--pr" not in argv:
        print(__doc__, file=sys.stderr)
        return 2
    pr = int(argv[argv.index("--pr") + 1])
    repo = argv[argv.index("--repo") + 1] if "--repo" in argv else os.environ.get("GITHUB_REPOSITORY", "Gerrrt/HomeLab")
    return check_pr(repo, pr)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
