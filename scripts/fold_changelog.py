#!/usr/bin/env python3
"""Fold docs/changelog.d/ entry files into docs/changelog.md (ADR-0169).

Usage:
  scripts/fold_changelog.py              fold every entry file, then delete it
  scripts/fold_changelog.py --check      fail on an entry file that would not fold
  scripts/fold_changelog.py --dry-run    print the folded changelog.md, change nothing
  scripts/fold_changelog.py --self-test  run the fixtures below

WHY ENTRY FILES

docs/changelog.md was the file every pull request edited: 267 commits touched
it in the 14 days to 2026-12-02, and 10 of 38 merged pull requests in that
window needed a "merge main" commit, most of them for this file. An entry is
now its own file, docs/changelog.d/YYYY-MM-DD-<slug>.md, so two pull requests
never edit the same lines. A weekly workflow (.github/workflows/
changelog-fold.yml) runs this script and opens one pull request that a person
merges; nothing writes to main on its own.

WHAT A FOLD DOES, AND DOES NOT

The text of each entry moves verbatim, under the `## YYYY-MM-DD` heading its
file name gives, with one change: relative links are rewritten from the entry
file's directory to docs/, so `../adr/x.md` becomes `adr/x.md`. A link to
another entry file becomes a link to that entry's date heading, `#YYYY-MM-DD`,
because the fold deletes the file it named. Within a date,
the entry added to git last goes first (newest first, as the file reads), and
folded entries go above ones already under that heading. A date with no
heading gets one in its place. Nothing already in changelog.md is changed, so
the file stays a record.

--check is what CI runs. An entry file must:
  - be named YYYY-MM-DD-<slug>.md, a real date no later than tomorrow (UTC),
    the slug in lower case letters, digits and hyphens;
  - hold at least one top-level bullet ("- "), start with one, and contain no
    heading line (the fold supplies the date heading).
README.md in the directory is not an entry.
"""

from __future__ import annotations

import datetime as dt
import os
import posixpath
import re
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
CHANGELOG = REPO / "docs" / "changelog.md"
ENTRY_DIR = REPO / "docs" / "changelog.d"

NAME_RE = re.compile(r"^(\d{4}-\d{2}-\d{2})-[a-z0-9]+(?:-[a-z0-9]+)*\.md$")
HEADING_RE = re.compile(r"^## (\d{4}-\d{2}-\d{2})\s*$")
# An inline link or image destination, bare or <angled>, with an optional title.
LINK_RE = re.compile(r"(\]\(\s*)(<[^>\n]*>|[^)\s]+)((?:\s+(?:\"[^\"\n]*\"|'[^'\n]*'|\([^)\n]*\)))?\s*\))")
# A reference definition: `[label]: destination`, at most three spaces in.
REF_RE = re.compile(r"^( {0,3}\[[^\]\n]+\]:[ \t]*)(<[^>\n]*>|\S+)()", re.MULTILINE)
FENCE_RE = re.compile(r"^ {0,3}(`{3,}|~{3,})")
CODE_SPAN_RE = re.compile(r"(`+)(?:(?!\1).)+?\1", re.DOTALL)


def entry_files(entry_dir: Path) -> list[Path]:
    if not entry_dir.is_dir():
        return []
    return sorted(p for p in entry_dir.iterdir() if p.is_file() and p.name != "README.md")


def problems_for(path: Path, today: dt.date) -> list[str]:
    out: list[str] = []
    m = NAME_RE.match(path.name)
    if not m:
        return [f"{path.name}: name is not YYYY-MM-DD-<slug>.md (slug: a-z, 0-9, hyphens)"]
    try:
        date = dt.date.fromisoformat(m.group(1))
    except ValueError:
        return [f"{path.name}: {m.group(1)} is not a real date"]
    if date > today + dt.timedelta(days=1):
        out.append(f"{path.name}: dated {date}, after tomorrow")
    text = path.read_text(encoding="utf-8")
    lines = [ln for ln in text.splitlines() if ln.strip()]
    if not lines:
        return out + [f"{path.name}: empty"]
    if not lines[0].startswith("- "):
        out.append(f'{path.name}: must start with a top-level bullet ("- ")')
    # A `#` line inside a fenced block is code (a shell comment, say), not a
    # heading. Fences are tracked the way rebase_links tracks them.
    fence: str | None = None
    for ln in lines:
        m = FENCE_RE.match(ln)
        if fence is not None:
            if (
                m
                and m.group(1)[0] == fence[0]
                and len(m.group(1)) >= len(fence)
                and not ln.strip()[len(m.group(1)) :].strip()
            ):
                fence = None
            continue
        if m:
            fence = m.group(1)
            continue
        if ln.lstrip().startswith("#") and re.match(r"^\s*#{1,6} ", ln):
            out.append(f"{path.name}: has a heading ({ln.strip()!r}); the fold adds the date heading")
            break
    return out


def _rebase_target(target: str, from_dir: str) -> str:
    angled = target.startswith("<") and target.endswith(">")
    inner = target[1:-1] if angled else target
    if re.match(r"^[a-z][a-z0-9+.-]*:", inner, re.IGNORECASE) or inner.startswith(("#", "/")):
        return target
    path, sep, anchor = inner.partition("#")
    new = posixpath.normpath(posixpath.join(from_dir, path)) if path else path
    # Another entry: the fold deletes its file, so point at the date it folds under.
    entry = NAME_RE.match(posixpath.basename(new)) if posixpath.dirname(new) == from_dir else None
    new = f"#{entry.group(1)}" if entry else f"{new}{sep}{anchor}"
    return f"<{new}>" if angled else new


def _rebase_prose(text: str, from_dir: str) -> str:
    """Rebase links in text that holds no fenced block, leaving code spans alone."""

    def fix(m: re.Match[str]) -> str:
        return f"{m.group(1)}{_rebase_target(m.group(2), from_dir)}{m.group(3)}"

    out, last = [], 0
    for span in CODE_SPAN_RE.finditer(text):
        out.append(REF_RE.sub(fix, LINK_RE.sub(fix, text[last : span.start()])))
        out.append(span.group(0))
        last = span.end()
    out.append(REF_RE.sub(fix, LINK_RE.sub(fix, text[last:])))
    return "".join(out)


def rebase_links(text: str, from_dir: str) -> str:
    """Rewrite relative link targets from `from_dir` (relative to docs/) to docs/.

    Inline links and images (with or without a title), and reference
    definitions, are rebased, and one to another entry file becomes `#<date>`.
    Fenced blocks and code spans are left as written.
    """
    out: list[str] = []
    prose: list[str] = []
    fence: str | None = None
    for line in text.splitlines(keepends=True):
        m = FENCE_RE.match(line)
        if fence is None:
            if m:
                out.append(_rebase_prose("".join(prose), from_dir))
                prose = []
                fence = m.group(1)
                out.append(line)
            else:
                prose.append(line)
        else:
            out.append(line)
            if (
                m
                and m.group(1)[0] == fence[0]
                and len(m.group(1)) >= len(fence)
                and not line.strip()[len(m.group(1)) :].strip()
            ):
                fence = None
    out.append(_rebase_prose("".join(prose), from_dir))
    return "".join(out)


def added_at(path: Path) -> int:
    """When git first saw the file (seconds), or 0 if it cannot say."""
    try:
        out = subprocess.run(
            ["git", "log", "--diff-filter=A", "--format=%ct", "-1", "--", str(path)],
            cwd=path.parent,
            capture_output=True,
            text=True,
            check=False,
        ).stdout.strip()
        return int(out) if out else 0
    except (OSError, ValueError):
        return 0


def fold(changelog_text: str, entries: list[tuple[str, int, str, str]]) -> str:
    """entries: (date, added_at, name, text with links already rebased)."""
    lines = changelog_text.splitlines(keepends=True)
    first = next((i for i, ln in enumerate(lines) if HEADING_RE.match(ln)), len(lines))
    intro, rest = lines[:first], lines[first:]

    sections: list[tuple[str, list[str]]] = []
    for ln in rest:
        m = HEADING_RE.match(ln)
        if m:
            sections.append((m.group(1), [ln]))
        else:
            sections[-1][1].append(ln)

    by_date: dict[str, list[tuple[int, str, str]]] = {}
    for date, when, name, text in entries:
        by_date.setdefault(date, []).append((when, name, text))

    for date, group in by_date.items():
        # Newest first: last added to git, then by name, descending.
        group.sort(key=lambda g: (g[0], g[1]), reverse=True)
        block = "\n".join(t.strip("\n") + "\n" for _, _, t in group)
        idx = next((i for i, (d, _) in enumerate(sections) if d == date), None)
        if idx is None:
            new = (date, [f"## {date}\n", "\n", block, "\n"])
            pos = next((i for i, (d, _) in enumerate(sections) if d < date), len(sections))
            sections.insert(pos, new)
        else:
            body = sections[idx][1]
            # After the heading and the blank line under it.
            at = 1
            while at < len(body) and not body[at].strip():
                at += 1
            body[at:at] = [block, "\n"]

    out = "".join(intro)
    out += "".join("".join(body) for _, body in sections)
    if not out.endswith("\n"):
        out += "\n"
    return out


def load_entries(entry_dir: Path) -> list[tuple[str, int, str, str]]:
    out = []
    for p in entry_files(entry_dir):
        m = NAME_RE.match(p.name)
        assert m
        text = rebase_links(p.read_text(encoding="utf-8"), entry_dir.name)
        out.append((m.group(1), added_at(p), p.name, text))
    return out


def check(entry_dir: Path, today: dt.date) -> list[str]:
    probs: list[str] = []
    for p in entry_files(entry_dir):
        probs += problems_for(p, today)
    return probs


def run(argv: list[str]) -> int:
    today = dt.datetime.now(dt.UTC).date()
    if "--self-test" in argv:
        return self_test()
    if argv not in ([], ["--check"], ["--dry-run"]):
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        return 2
    probs = check(ENTRY_DIR, today)
    if probs:
        for pr in probs:
            print(f"  FAIL {pr}", file=sys.stderr)
        return 1
    if argv == ["--check"]:
        print(f"changelog entries OK: {len(entry_files(ENTRY_DIR))} waiting to fold")
        return 0
    entries = load_entries(ENTRY_DIR)
    if not entries:
        print("nothing to fold")
        return 0
    folded = fold(CHANGELOG.read_text(encoding="utf-8"), entries)
    if argv == ["--dry-run"]:
        sys.stdout.write(folded)
        return 0
    CHANGELOG.write_text(folded, encoding="utf-8")
    folded_files = entry_files(ENTRY_DIR)
    for p in folded_files:
        p.unlink()
    # Drop them from the index too: a tracked file that is gone from the tree
    # breaks every caller that lists files with `git ls-files` (check_docs.py
    # among them) until the deletion is staged.
    subprocess.run(
        ["git", "rm", "-q", "--cached", "--ignore-unmatch", "--", *map(str, folded_files)],
        cwd=REPO,
        check=False,
    )
    print(f"folded {len(entries)} entr{'y' if len(entries) == 1 else 'ies'} into docs/changelog.md")
    return 0


def self_test() -> int:
    failures = 0

    def case(name: str, ok: bool) -> None:
        nonlocal failures
        print(f"  {'PASS' if ok else 'FAIL'} {name}")
        failures += 0 if ok else 1

    today = dt.date(2026, 12, 3)
    base = "# Changelog\n\nIntro.\n\n## 2026-12-02\n\n- **Old.** Text.\n\n## 2026-11-30\n\n- **Older.**\n"

    with tempfile.TemporaryDirectory() as tmp:
        d = Path(tmp) / "changelog.d"
        d.mkdir()

        def write(name: str, text: str) -> Path:
            p = d / name
            p.write_text(text, encoding="utf-8")
            return p

        # --check: each bad input fails, for its own reason.
        bad = {
            "2026-12-03_bad-name.md": "- x\n",
            "2026-12-03-Upper.md": "- x\n",
            "2026-02-30-no-such-day.md": "- x\n",
            "2026-12-09-future.md": "- x\n",
            "2026-12-03-empty.md": "\n\n",
            "2026-12-03-prose.md": "Not a bullet.\n",
            "2026-12-03-heading.md": "- x\n\n## 2026-12-03\n",
        }
        for name, text in bad.items():
            p = write(name, text)
            case(f"--check refuses {name}", bool(problems_for(p, today)))
            p.unlink()
        good = write("2026-12-04-tomorrow-is-allowed.md", "- **A.** Fine.\n  Second line.\n")
        case("--check accepts a well-formed entry dated tomorrow", not problems_for(good, today))
        good.unlink()
        fenced = write("2026-12-03-fenced.md", "- **A.** Ran:\n\n  ```bash\n  # a shell comment\n  make docs\n  ```\n")
        case("--check accepts a # comment inside a fenced block", not problems_for(fenced, today))
        fenced.unlink()
        after = write("2026-12-03-after-fence.md", "- **A.** Ran:\n\n  ```\n  x\n  ```\n\n## 2026-12-03\n")
        case("--check still refuses a heading after a closed fence", bool(problems_for(after, today)))
        after.unlink()
        write("README.md", "# not an entry\n")
        case("README.md is not an entry", entry_files(d) == [])

    case(
        "links are rebased from changelog.d/ to docs/",
        rebase_links("[a](../adr/0001-x.md#why) [b](https://x.y/z) [c](#here) [d](other.md)", "changelog.d")
        == "[a](adr/0001-x.md#why) [b](https://x.y/z) [c](#here) [d](changelog.d/other.md)",
    )
    case(
        "a titled link, an angled one and an image are rebased",
        rebase_links('[a](../adr/x.md "Decision") [b](<../a b.md>) ![c](../images/c.png)', "changelog.d")
        == '[a](adr/x.md "Decision") [b](<a b.md>) ![c](images/c.png)',
    )
    case(
        "a reference definition is rebased",
        rebase_links("See [ADR][x].\n\n[x]: ../adr/x.md\n", "changelog.d") == "See [ADR][x].\n\n[x]: adr/x.md\n",
    )
    case(
        "code spans and fenced blocks are left as written",
        rebase_links("`[a](../x.md)` [b](../y.md)\n```\n[c](../z.md)\n```\n[d](../w.md)\n", "changelog.d")
        == "`[a](../x.md)` [b](y.md)\n```\n[c](../z.md)\n```\n[d](w.md)\n",
    )
    case(
        "a link to another entry becomes a link to its date",
        rebase_links("[a](2026-12-02-a.md) [b](2026-12-02-a.md#x) [c](<2026-12-01-b.md>)", "changelog.d")
        == "[a](#2026-12-02) [b](#2026-12-02) [c](<#2026-12-01>)",
    )
    case(
        "so does a reference definition",
        rebase_links("[x]: ./2026-12-02-a.md\n", "changelog.d") == "[x]: #2026-12-02\n",
    )
    case(
        "a dated file in another directory, and this one's README, are rebased as files",
        rebase_links("[a](../exercises/2026-12-02-a.md) [b](README.md)", "changelog.d")
        == "[a](exercises/2026-12-02-a.md) [b](changelog.d/README.md)",
    )

    got = fold(
        base,
        [
            ("2026-12-02", 20, "2026-12-02-b.md", "- **B.** Second added.\n"),
            ("2026-12-02", 10, "2026-12-02-a.md", "- **A.** First added.\n"),
            ("2026-12-03", 5, "2026-12-03-c.md", "- **C.** New day.\n"),
            ("2026-12-01", 5, "2026-12-01-d.md", "- **D.** Between.\n"),
        ],
    )
    case("the intro is untouched", got.startswith("# Changelog\n\nIntro.\n\n## 2026-12-03\n"))
    case("a new date goes above older ones", got.index("## 2026-12-03") < got.index("## 2026-12-02"))
    case(
        "a missing date is inserted in order",
        got.index("## 2026-12-02") < got.index("## 2026-12-01") < got.index("## 2026-11-30"),
    )
    case(
        "within a date, last added goes first, above existing entries",
        got.index("**B.**") < got.index("**A.**") < got.index("**Old.**"),
    )
    case("existing text is unchanged", "- **Old.** Text.\n" in got and "- **Older.**\n" in got)
    case(
        "entries are separated by a blank line", "- **B.** Second added.\n\n- **A.** First added.\n\n- **Old.**" in got
    )
    case("folding nothing changes nothing", fold(base, []) == base)

    print(f"fold_changelog: self-test {'OK' if not failures else f'FAILED ({failures})'}")
    return 1 if failures else 0


if __name__ == "__main__":
    os.chdir(REPO)
    sys.exit(run(sys.argv[1:]))
