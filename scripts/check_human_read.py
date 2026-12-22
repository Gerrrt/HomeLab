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
    ".gitleaks*.toml",
    "scripts/check_human_read.py",
    "scripts/check-ruleset.sh",
    "scripts/converge.sh",
    "scripts/lint.sh",
    "scripts/validate.sh",
    "scripts/self-tests.sh",
    # The floors the coverage and mutation gates hold to: lowering one is
    # loosening a gate.
    "scripts/coverage-floors.json",
    "scripts/mutation-floors.json",
    # Runs as root in every cloud session.
    "scripts/cloud-setup.sh",
    # Secrets and who can read them.
    "secrets/**",
    ".sops.yaml",
    # Infrastructure that converges onto hosts as root.
    "ansible/**",
    "tofu/**",
)
# Left off on purpose: the Makefile and systemd/. Both reach hosts, but
# through converge.sh and the install scripts, and ADR-0175 lets ordinary
# scripts merge on green; the owner decided this on 2026-12-22.


def is_risky(path: str) -> bool:
    for pat in RISKY:
        if pat.endswith("/**"):
            if path.startswith(pat[:-2]):
                return True
        elif fnmatch.fnmatchcase(path, pat):
            return True
    return False


def verdict(
    paths: list[str], labels: list[str], labeled_at: str = "", pushed_at: str = ""
) -> tuple[bool, list[str], str]:
    """(passes, the risky paths, why it fails).

    A label counts only if its last `labeled` event is later than the push of
    the head commit, so it never covers commits pushed after it. Both times
    are GitHub's ISO-8601 UTC strings, which compare as text.
    """
    risky = sorted({p for p in paths if is_risky(p)})
    if not risky:
        return True, risky, ""
    if LABEL not in labels:
        return False, risky, f"`{LABEL}` is missing"
    if not labeled_at or not pushed_at or labeled_at <= pushed_at:
        return False, risky, f"`{LABEL}` was added before the latest push ({labeled_at or '?'} vs {pushed_at or '?'})"
    return True, risky, ""


def _gh(path: str) -> object:
    out = subprocess.run(["gh", "api", path], check=True, capture_output=True, text=True).stdout
    return json.loads(out)


def pr_paths(repo: str, pr: int, expected: int) -> list[str]:
    """Every path the PR changes, renames' old paths too. Fails if incomplete."""
    paths: list[str] = []
    seen = 0
    for page in range(1, 31):  # GitHub lists at most 3,000 files
        batch = _gh(f"repos/{repo}/pulls/{pr}/files?per_page=100&page={page}")
        if not isinstance(batch, list) or not batch:
            break
        for f in batch:
            seen += 1
            paths.append(f["filename"])
            if f.get("previous_filename"):
                paths.append(f["previous_filename"])
        if len(batch) < 100:
            break
    if seen != expected:
        raise SystemExit(
            f"human read: the API listed {seen} of the PR's {expected} changed files; refusing to judge a partial diff"
        )
    return paths


def last_labeled(repo: str, pr: int) -> tuple[str, str]:
    """(who, when) for the label's latest `labeled` event, oldest-first pages."""
    found = ("", "")
    for page in range(1, 11):
        batch = _gh(f"repos/{repo}/issues/{pr}/events?per_page=100&page={page}")
        if not isinstance(batch, list) or not batch:
            break
        for e in batch:
            if e.get("event") == "labeled" and (e.get("label") or {}).get("name") == LABEL:
                found = ((e.get("actor") or {}).get("login", "?"), e.get("created_at", ""))
        if len(batch) < 100:
            break
    return found


def push_time(suites: list[dict], branch: str) -> str:
    """The push time of the head commit to this PR's branch.

    A check suite's creation time is GitHub's, where a commit's own dates are
    whatever the pusher wrote. The earliest suite for the commit is not enough:
    a commit pushed to another branch first, then fast-forwarded onto the PR
    branch after the label, would carry the side branch's older time and pass.
    So the earliest suite on the PR's own branch is the push. With none on it,
    the latest suite of all stands in. Either is never earlier than the
    earliest suite overall, so this can only refuse a label the old reading
    accepted, never accept one it refused.
    """
    timed = [s for s in suites if s.get("created_at")]
    own = [s["created_at"] for s in timed if s.get("head_branch") == branch]
    if own:
        return min(own)
    return max((s["created_at"] for s in timed), default="")


def pushed_at(repo: str, sha: str, branch: str) -> str:
    """When the head commit reached GitHub on this PR's branch."""
    suites = _gh(f"repos/{repo}/commits/{sha}/check-suites?per_page=100")
    return push_time((suites or {}).get("check_suites", []), branch)


def summary(lines: list[str]) -> None:
    target = os.environ.get("GITHUB_STEP_SUMMARY")
    if target:
        with open(target, "a", encoding="utf-8") as fh:
            fh.write("\n".join(lines) + "\n")


def check_pr(repo: str, pr: int) -> int:
    info = _gh(f"repos/{repo}/pulls/{pr}")
    labels = [lab["name"] for lab in info.get("labels", [])]
    paths = pr_paths(repo, pr, int(info["changed_files"]))
    who, when = last_labeled(repo, pr) if LABEL in labels else ("", "")
    pushed = pushed_at(repo, info["head"]["sha"], info["head"]["ref"]) if LABEL in labels else ""
    ok, risky, why = verdict(paths, labels, when, pushed)
    if not risky:
        print("human read: no risky path changed, no label needed")
        summary(["### Human read: not needed", "", "No path in the risky list changed."])
        return 0
    listing = [f"- `{p}`" for p in risky]
    if ok:
        print(
            f"human read: `{LABEL}` added by {who} at {when}, after the push at {pushed}, over {len(risky)} risky path(s)"
        )
        summary(["### Human read: labelled", "", f"`{LABEL}` added by {who} at {when}, over:", "", *listing])
        return 0
    print(f"human read: {len(risky)} risky path(s) changed and {why}:", file=sys.stderr)
    for p in risky:
        print(f"  {p}", file=sys.stderr)
    summary(
        [
            "### Human read: waiting for the owner",
            "",
            f"{why}. These paths need the owner to read the diff and add `{LABEL}`. A push removes it again.",
            "",
            *listing,
        ]
    )
    return 1


def self_test() -> int:
    T1, T2 = "2026-12-04T18:00:00Z", "2026-12-04T18:05:00Z"
    side = {"created_at": "2026-12-04T17:00:00Z", "head_branch": "elsewhere"}
    own = {"created_at": T2, "head_branch": "pr-branch"}
    cases = [
        ("push time: the PR branch's suite, not an earlier side branch's", push_time([side, own], "pr-branch"), T2),
        (
            "push time: with no suite on the PR branch, the latest of all",
            push_time([side, {**own, "head_branch": "x"}], "pr-branch"),
            T2,
        ),
        ("push time: nothing to read is empty, which fails the label", push_time([], "pr-branch"), ""),
        (
            "a label after a side-branch push but before the PR push fails",
            verdict([".claude/x"], [LABEL], T1, push_time([side, own], "pr-branch"))[0],
            False,
        ),
        ("a workflow is risky", is_risky(".github/workflows/ci.yml"), True),
        ("the ruleset file is risky", is_risky(".github/rulesets/main.json"), True),
        ("Claude's settings are risky", is_risky(".claude/settings.json"), True),
        ("CLAUDE.md is risky", is_risky("CLAUDE.md"), True),
        ("a SOPS file is risky", is_risky("secrets/observability.sops.yaml"), True),
        ("the SOPS rules are risky", is_risky(".sops.yaml"), True),
        ("a gitleaks config is risky", is_risky(".gitleaks-audit.toml"), True),
        ("this checker is risky", is_risky("scripts/check_human_read.py"), True),
        ("the coverage floors are risky", is_risky("scripts/coverage-floors.json"), True),
        ("the mutation floors are risky", is_risky("scripts/mutation-floors.json"), True),
        ("the cloud setup script is risky", is_risky("scripts/cloud-setup.sh"), True),
        ("the Makefile is not risky, on purpose", is_risky("Makefile"), False),
        ("an ansible role is risky", is_risky("ansible/roles/x/tasks/main.yml"), True),
        ("a doc is not risky", is_risky("docs/runbooks/restore-the-stack.md"), False),
        ("a compose file is not risky", is_risky("stacks/observability/compose.yaml"), False),
        ("another checker is not risky", is_risky("scripts/check_docs.py"), False),
        ("a name that only starts like a directory is not risky", is_risky(".githubx/a"), False),
        ("a nested CLAUDE.md is not the root one", is_risky("docs/CLAUDE.md"), False),
        ("no risky path passes without the label", verdict(["docs/a.md"], [])[0], True),
        ("a label added after the push passes", verdict(["CLAUDE.md"], [LABEL], T2, T1)[0], True),
        # Negative fixtures: each must fail.
        ("a risky path without the label fails", verdict(["docs/a.md", "CLAUDE.md"], ["docs"])[0], False),
        ("a renamed-away risky path still counts", verdict(["tofu/old.tf", "docs/new.md"], [])[0], False),
        ("a label with a similar name does not count", verdict([".sops.yaml"], ["human-read-later"])[0], False),
        ("a label added before the latest push fails", verdict(["CLAUDE.md"], [LABEL], T1, T2)[0], False),
        ("a label with no labeled event fails", verdict(["CLAUDE.md"], [LABEL], "", T1)[0], False),
        ("a label with no known push time fails", verdict(["CLAUDE.md"], [LABEL], T2, "")[0], False),
    ]
    # A partial file listing must stop the check, not pass it.
    global _gh
    real = _gh
    _gh = lambda path: [{"filename": "docs/a.md"}] if "page=1" in path else []
    try:
        pr_paths("o/r", 1, 2)
        partial = "passed"
    except SystemExit:
        partial = "refused"
    try:
        whole = pr_paths("o/r", 1, 1) == ["docs/a.md"]
    finally:
        _gh = real
    cases.append(("a complete file listing is read", whole, True))
    cases.append(("a partial file listing is refused", partial, "refused"))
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
