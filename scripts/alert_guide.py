#!/usr/bin/env python3
"""Write the alert guide the wall and Glance read, from the alert rules.

Usage:
  scripts/alert_guide.py              print the guide (gen_docs.py writes it)
  scripts/alert_guide.py --self-test  run the fixtures below

WHY THIS EXISTS

The wall and Glance read Prometheus's ALERTS series, which carries an alert's
labels and not its annotations. So they could say that SiteDown fired, and not
what to do about it: the runbook link was in the notification only.
Alertmanager has the annotations (ADR-0202), but only of what is firing now,
and not each scrape address's host name.

The rules are in this repository, so the answer is a file. This one writes
`stacks/sensitive/wall/alert-guide.json`, which trinity's Caddy serves with
the wall page, and which Glance fetches from the same place. For each
warning and critical rule it holds:

  first_step     the rule's `first_step` annotation: one line, with
                 {{ $labels.x }} left in for the page to fill from the alert
  runbook        the rule's `runbook_url`
  runbook_title  the runbook's title, and the section's, as a person reads them
  source         prometheus or loki: a Loki-ruler alert is never in ALERTS
  says           the alert in plain words, from alert-words.yaml, with {label}
                 left in for the page to fill
  clears         why it ends by itself, for the few that do; absent otherwise

and three lookups for the same pages:

  hosts     each scrape address that the target files name, so a page can
            print `smaug` where an alert carries only `10.0.40.30:9100`
  jobs      what each scheduled job does, from its unit's Description=
  controls  each control's claim and what proves it, from controls.yaml, for
            the controls Prometheus can prove (ADR-0244)

gen_docs.py writes it with `make docs`, and `--check` fails CI when a rule
changed and the file did not. check_docs.py requires `first_step` and
`runbook_url` on every warning and critical rule, and this script requires a
line in alert-words.yaml, so a rule cannot reach a screen without them.
"""

from __future__ import annotations

import json
import pathlib
import re
import sys
import tempfile

import yaml

REPO = pathlib.Path(__file__).resolve().parent.parent
RUNBOOK_BASE = "https://github.com/Gerrrt/HomeLab/blob/main/docs/runbooks/"
RULES = (("prometheus", "stacks/observability/prometheus/rules"), ("loki", "stacks/observability/loki/rules"))
TARGETS = "stacks/observability/prometheus/targets"
WORDS = "stacks/observability/alert-words.yaml"
CONTROLS = "controls/controls.yaml"
OUTPUT = "stacks/sensitive/wall/alert-guide.json"
NAME_LABELS = ("instance", "device", "host")


class GuideError(Exception):
    pass


def anchor(text: str) -> str:
    """GitHub's anchor for a heading: check_docs.py's github_anchor, kept identical."""
    text = text.strip().lower()
    text = re.sub(r"[^\w\- ]", "", text)
    return text.replace(" ", "-")


def headings(path: pathlib.Path) -> tuple[str, dict[str, str]]:
    """The page's title, and each heading's text by its anchor. Fenced code is skipped."""
    title, found, fence = "", {}, None
    for line in path.read_text(encoding="utf-8").splitlines():
        m = re.match(r"^(```|~~~)", line)
        if m:
            fence = None if fence == m.group(1) else (fence or m.group(1))
            continue
        if fence:
            continue
        h = re.match(r"^(#{1,6})\s+(.+?)\s*$", line)
        if not h:
            continue
        words = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", h.group(2)).replace("`", "")
        if len(h.group(1)) == 1 and not title:
            title = words
        found.setdefault(anchor(h.group(2)), words)
    return title, found


def runbook_title(root: pathlib.Path, url: str, cache: dict) -> str:
    if not url.startswith(RUNBOOK_BASE):
        raise GuideError(f"runbook_url {url} is not under {RUNBOOK_BASE}")
    file, _, section = url[len(RUNBOOK_BASE) :].partition("#")
    path = root / "docs/runbooks" / file
    if not path.is_file():
        raise GuideError(f"runbook_url names docs/runbooks/{file}, which does not exist")
    if path not in cache:
        cache[path] = headings(path)
    title, found = cache[path]
    title = re.sub(r"^Runbook:\s*", "", title or file)
    if not section:
        return title
    if section not in found:
        raise GuideError(f"docs/runbooks/{file} has no heading for #{section}")
    return f"{title} › {found[section]}"


def words(root: pathlib.Path) -> tuple[dict[str, str], dict[str, str]]:
    path = root / WORDS
    doc = (yaml.safe_load(path.read_text(encoding="utf-8")) if path.is_file() else None) or {}
    return doc.get("says") or {}, doc.get("clears") or {}


def alerts(root: pathlib.Path) -> dict[str, dict]:
    out: dict[str, dict] = {}
    says, clears = words(root)
    cache: dict = {}
    for source, rel in RULES:
        for path in sorted((root / rel).glob("*.yaml")):
            doc = yaml.safe_load(path.read_text(encoding="utf-8")) or {}
            for group in doc.get("groups") or []:
                for rule in group.get("rules") or []:
                    name = rule.get("alert")
                    severity = (rule.get("labels") or {}).get("severity")
                    if not name or severity not in ("warning", "critical"):
                        continue
                    notes = rule.get("annotations") or {}
                    step, url = notes.get("first_step"), notes.get("runbook_url")
                    if not step or not url:
                        raise GuideError(f"{path.relative_to(root)}: {name} needs first_step and runbook_url")
                    entry = {
                        "severity": severity,
                        "source": source,
                        "first_step": " ".join(str(step).split()),
                        "runbook": url,
                        "runbook_title": runbook_title(root, url, cache),
                        "says": plain(name, says, json.dumps(notes)),
                    }
                    if name in clears:
                        if severity == "critical":
                            raise GuideError(f"{WORDS}: {name} is critical, so it cannot be one that clears itself")
                        entry["clears"] = clears[name]
                    if name in out and out[name] != entry:
                        raise GuideError(f"{name} is defined twice, differently; one guide entry cannot hold both")
                    out[name] = entry
    stale = sorted((says.keys() | clears.keys()) - out.keys())
    if out and stale:
        raise GuideError(f"{WORDS} has lines for no warning or critical rule: {', '.join(stale)}")
    return dict(sorted(out.items()))


def plain(name: str, says: dict[str, str], notes: str) -> str:
    """The alert's line in alert-words.yaml, its {labels} checked against the rule's own."""
    line = says.get(name)
    if not line:
        raise GuideError(f"{name} has no line under `says` in {WORDS}")
    for label in re.findall(r"\{(\w+)\}", line):
        if not re.search(rf"\$labels\.{label}\b", notes):
            raise GuideError(f"{WORDS}: {name} uses {{{label}}}, which its rule's annotations never do")
    return line


def jobs(root: pathlib.Path) -> dict[str, str]:
    """What each scheduled job does, by its name: its unit's Description=."""
    out: dict[str, str] = {}
    for path in sorted((root / "systemd").rglob("homelab-*.service")):
        m = re.search(r"^Description=(?:HomeLab: )?(.+)$", path.read_text(encoding="utf-8"), re.MULTILINE)
        if m:
            out.setdefault(path.stem.removeprefix("homelab-"), m.group(1).strip())
    return dict(sorted(out.items()))


def controls(root: pathlib.Path) -> dict[str, dict]:
    """Each control with evidence Prometheus can read. One proven only by a
    required check has no series (ADR-0180), so the wall never asks about it."""
    path = root / CONTROLS
    doc = (yaml.safe_load(path.read_text(encoding="utf-8")) if path.is_file() else None) or {}
    out = {}
    for c in doc.get("controls") or []:
        by = [str(e[k]) for e in c.get("evidence") or [] for k in ("job", "workflow", "metric") if k in e]
        if by:
            out[c["id"]] = {"claim": " ".join(str(c["claim"]).split()), "by": by}
    return out


def hosts(root: pathlib.Path) -> dict[str, str]:
    """Each scrape address the target files name, to the name they give it."""
    out: dict[str, str] = {}
    for path in sorted((root / TARGETS).glob("*.yaml")):
        for group in yaml.safe_load(path.read_text(encoding="utf-8")) or []:
            labels = group.get("labels") or {}
            name = next((labels[k] for k in NAME_LABELS if labels.get(k)), None)
            if not name:
                continue
            for target in group.get("targets") or []:
                if "://" in target:
                    continue
                out[target] = name
                out.setdefault(target.rsplit(":", 1)[0], name)
    return dict(sorted(out.items()))


def render(root: pathlib.Path) -> str:
    found = alerts(root)
    if not found:
        # An empty guide would publish without a word, and every screen would
        # lose its Do lines: a moved rules folder is the likely cause.
        raise GuideError("no warning or critical rule found; were the rule folders moved?")
    guide = {
        "_": "Written by scripts/alert_guide.py through `make docs`, from the alert rules. Do not edit.",
        "alerts": found,
        "hosts": hosts(root),
        "jobs": jobs(root),
        "controls": controls(root),
    }
    return json.dumps(guide, indent=1, ensure_ascii=False) + "\n"


def self_test() -> int:
    cases = []
    words_ok = 'says: {DiskFull: "the disk on {instance} is full"}\nclears: {DiskFull: It empties itself.}\n'

    def tree(
        d: pathlib.Path, rule: str, runbook: str = "# Fix it\n\n## The disk\n", said: str = words_ok
    ) -> pathlib.Path:
        (d / "docs/runbooks").mkdir(parents=True)
        (d / "docs/runbooks/fix.md").write_text(runbook)
        for _, rel in RULES:
            (d / rel).mkdir(parents=True)
        (d / WORDS).write_text(said)
        (d / "controls").mkdir()
        (d / CONTROLS).write_text(
            "controls:\n- {id: A-01, claim: It runs., evidence: [{job: a}, {ci: Lint}]}\n"
            "- {id: A-02, claim: It merges., evidence: [{ci: Lint}]}\n"
        )
        (d / "systemd/sensitive").mkdir(parents=True)
        (d / "systemd/sensitive/homelab-a.service").write_text("[Unit]\nDescription=HomeLab: do a\n")
        (d / RULES[0][1] / "a.yaml").write_text(rule)
        (d / TARGETS).mkdir(parents=True)
        (d / TARGETS / "node.yaml").write_text(
            '- targets: ["10.0.40.30:9100"]\n  labels: {instance: smaug}\n'
            '- targets: ["https://x.example/"]\n  labels: {host: trinity}\n'
        )
        return d

    good = (
        "groups:\n- name: g\n  rules:\n"
        "  - alert: DiskFull\n    expr: up\n    labels: {severity: warning}\n"
        "    annotations:\n"
        f'      runbook_url: "{RUNBOOK_BASE}fix.md#the-disk"\n'
        '      first_step: "On {{ $labels.instance }}:   df -h"\n'
        "  - alert: Quiet\n    expr: up\n    labels: {severity: info}\n    annotations: {}\n"
    )

    def raises(fn) -> bool:
        try:
            fn()
        except GuideError:
            return True
        return False

    with tempfile.TemporaryDirectory() as d:
        root = tree(pathlib.Path(d), good)
        got = json.loads(render(root))
        a = got["alerts"].get("DiskFull", {})
        cases += [
            ("a warning gets an entry", bool(a)),
            ("an info rule gets none", "Quiet" not in got["alerts"]),
            (
                "the step keeps its template and loses extra spaces",
                a.get("first_step") == "On {{ $labels.instance }}: df -h",
            ),
            ("the runbook's title names the page and the section", a.get("runbook_title") == "Fix it › The disk"),
            ("the source is recorded", a.get("source") == "prometheus"),
            (
                "an address maps to its name, with and without the port",
                got["hosts"].get("10.0.40.30:9100") == "smaug" and got["hosts"].get("10.0.40.30") == "smaug",
            ),
            ("the plain words are carried", a.get("says") == "the disk on {instance} is full"),
            ("so is why it clears by itself", a.get("clears") == "It empties itself."),
            ("a job is described by its unit", got["jobs"] == {"a": "do a"}),
            (
                "only a control Prometheus can prove is listed, with what proves it",
                got["controls"] == {"A-01": {"claim": "It runs.", "by": ["a"]}},
            ),
            ("a URL target is not an address", not any("://" in k for k in got["hosts"])),
        ]
    with tempfile.TemporaryDirectory() as d:
        root = tree(pathlib.Path(d), good.replace("#the-disk", "#no-such-heading"))
        cases.append(("an anchor with no heading is refused", raises(lambda: render(root))))
    with tempfile.TemporaryDirectory() as d:
        root = tree(pathlib.Path(d), good.replace('      first_step: "On {{ $labels.instance }}:   df -h"\n', ""))
        cases.append(("a warning with no first_step is refused", raises(lambda: render(root))))
    for label, rule, said in (
        ("a warning with no plain words is refused", good, "says: {}\n"),
        ("plain words for no rule are refused", good, 'says: {DiskFull: "full", Gone: "gone"}\n'),
        ("a label the rule does not use is refused", good, 'says: {DiskFull: "{disk} is full"}\n'),
        ("a critical alert cannot clear itself", good.replace("severity: warning", "severity: critical"), words_ok),
    ):
        with tempfile.TemporaryDirectory() as d:
            root = tree(pathlib.Path(d), rule, said=said)
            cases.append((label, raises(lambda root=root: render(root))))
    with tempfile.TemporaryDirectory() as d:
        root = tree(pathlib.Path(d), good, runbook="# Fix it\n\n```\n## The disk\n```\n")
        cases.append(("a heading inside a fence is not a heading", raises(lambda: render(root))))
    with tempfile.TemporaryDirectory() as d:
        cases.append(("a tree with no rules is refused, not written empty", raises(lambda: render(pathlib.Path(d)))))
    cases.append(("the real rules render", "SiteDown" in json.loads(render(REPO))["alerts"]))

    failed = [label for label, ok in cases if not ok]
    for label, ok in cases:
        print(f"  {'PASS' if ok else 'FAIL'} {label}")
    print(f"{len(cases) - len(failed)}/{len(cases)} fixtures passed")
    return 1 if failed else 0


def main(argv: list[str]) -> int:
    if "--self-test" in argv:
        return self_test()
    try:
        sys.stdout.write(render(REPO))
    except GuideError as err:
        print(f"alert_guide: {err}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
