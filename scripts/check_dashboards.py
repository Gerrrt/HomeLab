#!/usr/bin/env python3
"""Validate provisioned Grafana dashboards.

Grafana silently accepts a dashboard that references a datasource UID which
does not exist — the panels simply render empty, which looks like "no data"
rather than "misconfigured". This checks the things Grafana will not:

  * the JSON parses;
  * every datasource UID resolves to one declared in provisioning;
  * every dashboard UID is unique across the folder;
  * panels fit the 24-column grid and do not overlap;
  * every panel that queries data has at least one target;
  * every query target names a datasource that resolves, so the query language
    is known rather than guessed.

Panels nested inside a collapsed row are walked too. Collapsing a row in the UI
moves its panels from the top level into the row's own `panels` array, so a
checker that reads only the top level stops seeing them — see #78.

Additionally, panel expressions are emitted to stdout as a rules file so a
real parser can be pointed at them: --emit-promql writes Prometheus
recording-rule form for promtool, and --emit-logql writes Loki alerting-rule
form for scripts/check_loki_rules.sh. A query language nobody parses is one
where a typo renders an empty panel instead of raising an error, and "no data"
is indistinguishable from "this is broken" — which is the whole argument for
the PromQL check and applies unchanged to LogQL.
"""

from __future__ import annotations

import argparse
import json
import pathlib
import re
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent

# Rebound by main() from --stack. They stay module-level because
# declared_datasources() and the emit paths read them, and threading a stack
# through six call sites to avoid two `global` statements would be the worse
# trade.
DASHBOARDS = REPO / "stacks/observability/grafana/dashboards"
DATASOURCES = REPO / "stacks/observability/grafana/provisioning/datasources/datasources.yaml"

# UIDs Grafana provides itself.
BUILTIN_UIDS = {"-- Grafana --", "-- Mixed --", "-- Dashboard --", "grafana"}

# Panel types that legitimately carry no targets.
#
# row and text render no data at all. alertlist is different and worth naming:
# it does read from a datasource, but not through a query — it pulls alerts from
# the Alertmanager datasource named in its own options, so a targets array would
# be meaningless. Requiring one here would have forced a fake target onto every
# alert panel, which is exactly the kind of thing that teaches people to work
# around this script rather than trust it.
TARGETLESS_PANEL_TYPES = {"row", "text", "alertlist"}

# The directory, not one file: the agent loads every *.alloy in it as one
# configuration, and the syslog PRI mapping — one of the two mechanisms that
# write `level` — lives in syslog.alloy rather than config.alloy since #88.
ALLOY_DIR = REPO / "stacks/observability/alloy"

# Entries in datasources.yaml start at `- name:` in the list under the
# top-level `datasources:` key; the keys that belong to one sit at the indent
# two columns to the right of the dash. `deleteDatasources:` holds `- name:`
# items too, and so does a `derivedFields` list nested inside an entry: neither
# is a declaration.
TOP_KEY = re.compile(r"^([A-Za-z]\w*):")
ENTRY_START = re.compile(r"^(\s*)- name:")
ENTRY_KEY = re.compile(r"^(\s*)([A-Za-z]\w*):\s*(.*)$")


def declared_datasources() -> dict[str, str]:
    """Map provisioned uid -> type, without requiring PyYAML.

    Only entries of the top-level `datasources:` list are read, at that list's
    own indent, and only keys at the entry's own indent. Anything deeper belongs
    to a nested block — `jsonData:`, or the `derivedFields` list whose entries
    carry a `name` and a `datasourceUid` — and `deleteDatasources:` names
    datasources to remove. Reading those would put values in this map that are
    not datasource declarations at all.
    """
    declared: dict[str, str] = {}
    if not DATASOURCES.exists():
        return declared

    entry: dict[str, str] = {}
    key_indent = -1
    in_list = False
    list_indent: int | None = None

    def flush() -> None:
        if "uid" in entry:
            declared[entry["uid"]] = entry.get("type", "")

    for line in DATASOURCES.read_text(encoding="utf-8").splitlines():
        top = TOP_KEY.match(line)
        if top:
            flush()
            entry, key_indent, list_indent = {}, -1, None
            in_list = top.group(1) == "datasources"
            continue
        if not in_list:
            continue
        start = ENTRY_START.match(line)
        if start and list_indent in (None, len(start.group(1))):
            flush()
            entry = {}
            list_indent = len(start.group(1))
            # `- name:` — the dash and its space put the key two columns right.
            key_indent = list_indent + 2
            continue
        key = ENTRY_KEY.match(line)
        if key and len(key.group(1)) == key_indent:
            entry[key.group(2)] = key.group(3).strip()
    flush()
    return declared


def walk_datasource_uids(node, found: set[str]) -> None:
    if isinstance(node, dict):
        if set(node) <= {"type", "uid"} and "uid" in node:
            found.add(node["uid"])
        for value in node.values():
            walk_datasource_uids(value, found)
    elif isinstance(node, list):
        for value in node:
            walk_datasource_uids(value, found)


def panel_groups(panels, prefix: str = ""):
    """Yield each list of sibling panels, with the row path that locates it.

    Siblings are yielded as a group rather than one flat stream because overlap
    is only meaningful between panels that share a coordinate space. A collapsed
    row's children keep the gridPos they had when the row was expanded, so
    comparing them against the top-level panels would report overlaps that
    nobody can see and that expanding the row would resolve.
    """
    panels = panels or []
    yield prefix, panels
    for panel in panels:
        nested = panel.get("panels")
        if nested:
            title = panel.get("title") or "<untitled row>"
            yield from panel_groups(nested, f"{prefix}{title} → ")


def datasource_uid(node) -> str | None:
    """The uid a panel or target names, if it names one by uid at all."""
    datasource = (node or {}).get("datasource")
    if isinstance(datasource, dict):
        return datasource.get("uid")
    return None


def overlaps(a: dict, b: dict) -> bool:
    return not (
        a["x"] + a["w"] <= b["x"] or b["x"] + b["w"] <= a["x"] or a["y"] + a["h"] <= b["y"] or b["y"] + b["h"] <= a["y"]
    )


# ---------------------------------------------------------------------------
# Level vocabulary
# ---------------------------------------------------------------------------
# Whatever writes the `level` label in alloy/*.alloy, and whatever the Logs
# dashboard offers in its Level picker, have to be the same set of words.
#
# They were not, and nothing noticed. The picker offered `critical`, which no
# path produced, so the "Critical (24h)" panel could only ever read "No data";
# and three paths emitted `alert`, `informational` and `notice`, which the
# picker did not list, so selecting "All" quietly returned about a seventh of
# the logs (#83). Both halves are the same defect and neither is visible in a
# diff — the dashboard and the agent config are different files in different
# languages, and each was internally consistent.
#
# This is a text check on purpose. Reading it out of Loki would only be true of
# whatever happened to have been logged in the query window, which is how
# `critical` looked like a missing value rather than an impossible one.
LEVEL_TEMPLATE_OUTPUT = re.compile(r"\}\}\s*([a-z]+)\s*\{\{")
RULE_START = re.compile(r"^\s*rule\s*\{\s*$")
RULE_FIELD = re.compile(r'^\s*(\w+)\s*=\s*"(.*)"\s*$')
# `source_labels = ["__journal_priority_keyword"]` — a list rather than a bare
# string, and the one field worth reading out of one, so that a rule reported
# below can be named rather than described as "an unknown source".
RULE_LIST_FIELD = re.compile(r"^\s*(\w+)\s*=\s*\[(.*)\]\s*$")
# `$1`, `${1}`, `$name` — a replacement that interpolates the regex match
# rather than naming a fixed value.
CAPTURE_GROUP = re.compile(r"\$\{?\w")


def alloy_level_values() -> tuple[set[str], list[str]]:
    """Every value the agent config can write to `level`, and anything unbounded.

    Two mechanisms produce it and both are read. `log_processor`'s template
    picks a word per branch, so the branch outputs are the alphabet. Relabel
    rules targeting `level` write their `replacement`. A relabel rule that
    targets `level` with NO replacement copies its source label through
    untouched — the shape #83 was — so it is returned as a problem rather than
    contributing values, because there is no way to know what it can emit.
    """
    values: set[str] = set()
    problems: list[str] = []
    files = sorted(ALLOY_DIR.glob("*.alloy"))
    if not files:
        return values, [f"no *.alloy under {ALLOY_DIR.name}/ — cannot check the level vocabulary"]

    text = "\n".join(p.read_text(encoding="utf-8") for p in files)

    # log_processor's template: `{{ if eq .level_lower "emerg" }}critical{{ ...`
    # The outputs are what sits between a closing `}}` and the next `{{`, which
    # includes the trailing `{{ else }}info{{ end }}` default.
    for template in re.findall(r"template\s*=\s*`([^`]*)`", text):
        if ".level_lower" not in template:
            continue
        values.update(LEVEL_TEMPLATE_OUTPUT.findall(template))

    # Relabel rules. Flat `rule { ... }` blocks of `key = "value"` lines, so a
    # line scan is enough and pulling in an HCL parser is not.
    lines = text.splitlines()
    for i, line in enumerate(lines):
        if not RULE_START.match(line):
            continue
        fields: dict[str, str] = {}
        for body in lines[i + 1 :]:
            if body.strip() == "}":
                break
            field = RULE_FIELD.match(body)
            if field:
                fields[field.group(1)] = field.group(2)
                continue
            field = RULE_LIST_FIELD.match(body)
            if field:
                fields[field.group(1)] = ", ".join(item.strip().strip('"') for item in field.group(2).split(","))
        if fields.get("target_label") != "level":
            continue
        source = fields.get("source_labels", "an unknown source")
        replacement = fields.get("replacement")
        if replacement is None:
            problems.append(
                f"alloy/*.alloy: a relabel rule sets level from {source} with no "
                f"replacement, so it emits whatever that source holds — map it "
                f"onto the canonical values instead of copying it (#83)"
            )
        elif CAPTURE_GROUP.search(replacement):
            # `replacement = "$1"` is a copy wearing a replacement's clothes,
            # and the `host` rules in this same file use exactly that idiom, so
            # it is a live spelling rather than a hypothetical one. Treating it
            # as bounded would be worse than not checking: the literal `$1`
            # would join the emitted set and get reported as a value the picker
            # forgot to list, which sends the reader looking in the wrong file.
            problems.append(
                f"alloy/*.alloy: a relabel rule sets level from {source} with "
                f"replacement '{replacement}', which substitutes a capture "
                f"group and so still passes that source through — map it onto "
                f"the canonical values instead of copying it (#83)"
            )
        else:
            values.add(replacement)

    return values, problems


def check_level_vocabulary(dashboards: dict[str, dict]) -> list[str]:
    emitted, problems = alloy_level_values()

    for name, dash in dashboards.items():
        for variable in dash.get("templating", {}).get("list", []):
            if variable.get("name") != "level" or variable.get("type") != "custom":
                continue
            offered = {v.strip() for v in variable.get("query", "").split(",") if v.strip()}
            if not emitted:
                # Files that parse to nothing (a template moved out of
                # backticks, `.level_lower` renamed) must not pass silently.
                problems.append(
                    f"{name}: could not read any level value out of alloy/*.alloy, "
                    f"so the Level picker cannot be checked against the agent"
                )
                continue
            for value in sorted(offered - emitted):
                problems.append(
                    f"{name}: the Level picker offers '{value}', which no path in "
                    f"alloy/*.alloy can produce — the panels filtering on it can "
                    f"only ever read 'No data'"
                )
            for value in sorted(emitted - offered):
                problems.append(
                    f"{name}: alloy/*.alloy emits level='{value}', which the Level "
                    f"picker does not list — selecting 'All' silently excludes it"
                )

    return problems


def self_test() -> int:
    """Known-good and known-bad dashboards, each of which must be judged right.

    Every defect this script exists for gets a fixture that must FAIL, next to
    a clean control that must pass, so a checker that stopped looking would
    show here rather than by passing the real folder over nothing.
    """
    import tempfile

    global DATASOURCES, ALLOY_DIR
    failed = 0

    def check(name: str, expected: object, got: object) -> None:
        nonlocal failed
        if got == expected:
            print(f"\033[0;32m  PASS\033[0m {name}")
        else:
            print(f"\033[0;31m  FAIL\033[0m {name}\n       got      {got!r}\n       expected {expected!r}")
            failed = 1

    prom = {"type": "prometheus", "uid": "prom"}
    loki = {"type": "loki", "uid": "loki"}
    declared = {"prom": "prometheus", "loki": "loki"}

    def panel(title: str, x: int = 0, y: int = 0, w: int = 12, h: int = 8, **extra) -> dict:
        base = {
            "title": title,
            "type": "timeseries",
            "gridPos": {"x": x, "y": y, "w": w, "h": h},
            "datasource": prom,
            "targets": [{"expr": "up", "datasource": prom}],
        }
        base.update(extra)
        return base

    def run(*dashboards: dict | str) -> tuple[list[str], list[str], list[str], int]:
        with tempfile.TemporaryDirectory() as tmp:
            files = []
            for i, dash in enumerate(dashboards):
                path = pathlib.Path(tmp) / f"d{i}.json"
                path.write_text(dash if isinstance(dash, str) else json.dumps(dash), encoding="utf-8")
                files.append(path)
            problems, promql, logql, _, count = dashboard_problems(files, declared)
        return problems, promql, logql, count

    def dash(uid: str, *panels: dict) -> dict:
        return {"uid": uid, "title": uid, "panels": list(panels)}

    clean = dash("a", panel("left"), panel("right", x=12))
    problems, promql, _, count = run(clean)
    check("a clean dashboard passes", [], problems)
    check("and its PromQL is collected", ["up", "up"], promql)
    check("and both panels are counted", 2, count)

    def fails(name: str, *dashboards: dict | str, needle: str) -> None:
        problems = run(*dashboards)[0]
        check(name, True, any(needle in p for p in problems))

    fails(
        "a datasource uid nothing provisions fails",
        dash("a", panel("p", datasource={"type": "prometheus", "uid": "gone"})),
        needle="'gone' is not provisioned",
    )
    fails("overlapping panels fail", dash("a", panel("one"), panel("two", x=6)), needle="overlap")
    fails("a panel past column 24 fails", dash("a", panel("wide", x=20, w=8)), needle="overflows the 24-column grid")
    fails("a panel with no gridPos fails", dash("a", {"title": "p", "type": "text"}), needle="has no gridPos")
    fails("a data panel with no targets fails", dash("a", panel("p", targets=[])), needle="has no targets")
    check(
        "an alertlist with no targets is allowed",
        [],
        run(dash("a", panel("alerts", type="alertlist", targets=[])))[0],
    )
    fails("a reused dashboard uid fails", dash("a", panel("p")), dash("a", panel("q")), needle="already used by")
    fails("invalid JSON fails", "{ not json", needle="invalid JSON")
    fails("a dashboard with no uid fails", {"title": "t", "panels": []}, needle="missing top-level 'uid'")
    fails(
        "a target with no datasource anywhere fails",
        dash("a", panel("p", datasource=None, targets=[{"expr": "up"}])),
        needle="query language cannot be determined",
    )
    _, promql, _, _ = run(dash("a", panel("p", targets=[{"expr": "rate(x[5m])"}])))
    check("a target with none of its own inherits the panel's datasource", ["rate(x[5m])"], promql)
    row = {
        "title": "collapsed",
        "type": "row",
        "gridPos": {"x": 0, "y": 8, "w": 24, "h": 1},
        # A defect only the panel walk can see. A bad datasource uid would not
        # do: walk_datasource_uids reads the whole JSON, rows or not.
        "panels": [panel("hidden", targets=[])],
    }
    fails(
        "a collapsed row's panels are walked (#78)",
        dash("a", panel("top", w=24), row),
        needle="'collapsed → hidden' has no targets",
    )
    _, _, logql, _ = run(dash("a", panel("logs", type="logs", datasource=loki, targets=[{"expr": '{job="x"}'}])))
    check("a logs panel's selector is wrapped for the ruler", ['count_over_time({job="x"} [5m])'], logql)

    check(
        "panels that only touch do not overlap",
        False,
        overlaps({"x": 0, "y": 0, "w": 12, "h": 8}, {"x": 12, "y": 0, "w": 12, "h": 8}),
    )

    with tempfile.TemporaryDirectory() as tmp:
        saved_ds, saved_alloy = DATASOURCES, ALLOY_DIR
        try:
            DATASOURCES = pathlib.Path(tmp) / "datasources.yaml"
            DATASOURCES.write_text(
                "datasources:\n"
                "  - name: Prometheus\n"
                "    type: prometheus\n"
                "    uid: prom\n"
                "  - name: Loki\n"
                "    type: loki\n"
                "    uid: loki\n"
                "    jsonData:\n"
                "      derivedFields:\n"
                "        - datasourceUid: tempo\n",
                encoding="utf-8",
            )
            check(
                "declared datasources are read, and a nested datasourceUid is not one",
                {"prom": "prometheus", "loki": "loki"},
                declared_datasources(),
            )
            DATASOURCES.write_text(
                "deleteDatasources:\n"
                "  - name: Old\n"
                "    uid: old\n"
                "datasources:\n"
                "  - name: Prometheus\n"
                "    type: prometheus\n"
                "    uid: prom\n"
                "  - name: Loki\n"
                "    uid: loki\n"
                "    jsonData:\n"
                "      derivedFields:\n"
                "        - name: host\n"
                "          datasourceUid: prom\n"
                "    type: loki\n",
                encoding="utf-8",
            )
            check(
                "a deleteDatasources item and a named derivedFields item are not entries",
                {"prom": "prometheus", "loki": "loki"},
                declared_datasources(),
            )

            ALLOY_DIR = pathlib.Path(tmp) / "alloy"
            ALLOY_DIR.mkdir()
            picker = {"templating": {"list": [{"name": "level", "type": "custom", "query": "info,warning,error"}]}}
            (ALLOY_DIR / "a.alloy").write_text(
                'template = `{{ if eq .level_lower "warn" }}warning{{ else if eq .level_lower "err" }}error'
                "{{ else }}info{{ end }}`\n",
                encoding="utf-8",
            )
            check("a picker that matches the agent passes", [], check_level_vocabulary({"logs.json": picker}))
            offers_more = {
                "templating": {"list": [{"name": "level", "type": "custom", "query": "info,warning,error,critical"}]}
            }
            check(
                "a picker value no path can produce fails (#83)",
                True,
                any("offers 'critical'" in p for p in check_level_vocabulary({"logs.json": offers_more})),
            )
            (ALLOY_DIR / "b.alloy").write_text(
                'rule {\n  source_labels = ["__journal_priority_keyword"]\n  target_label = "level"\n}\n',
                encoding="utf-8",
            )
            check(
                "a relabel that copies its source into level fails (#83)",
                True,
                any("with no replacement" in p for p in check_level_vocabulary({"logs.json": picker})),
            )
            (ALLOY_DIR / "b.alloy").write_text(
                'rule {\n  source_labels = ["x"]\n  target_label = "level"\n  replacement = "$1"\n}\n',
                encoding="utf-8",
            )
            check(
                "a $1 replacement is a copy too, and fails",
                True,
                any("capture group" in p for p in check_level_vocabulary({"logs.json": picker})),
            )
            (ALLOY_DIR / "a.alloy").write_text('template = "no backticks"\n', encoding="utf-8")
            (ALLOY_DIR / "b.alloy").write_text("", encoding="utf-8")
            check(
                "alloy files that yield no level value fail rather than pass silently",
                True,
                any("could not read any level value" in p for p in check_level_vocabulary({"logs.json": picker})),
            )
        finally:
            DATASOURCES, ALLOY_DIR = saved_ds, saved_alloy

    return failed


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--self-test", action="store_true", help="run the fixtures and exit")
    emit = parser.add_mutually_exclusive_group()
    emit.add_argument("--emit-promql", action="store_true", help="print dashboard PromQL as a rules file for promtool")
    emit.add_argument(
        "--emit-logql", action="store_true", help="print dashboard LogQL as a rules file for Loki's ruler"
    )
    parser.add_argument(
        "--stack", default="observability", help="stack under stacks/ to check (default: observability)"
    )
    args = parser.parse_args()
    if args.self_test:
        return self_test()

    global DASHBOARDS, DATASOURCES
    stack_dir = REPO / "stacks" / args.stack
    if not (stack_dir / "compose.yaml").is_file():
        print(f"no such stack: {stack_dir}", file=sys.stderr)
        return 1
    DASHBOARDS = stack_dir / "grafana/dashboards"
    DATASOURCES = stack_dir / "grafana/provisioning/datasources/datasources.yaml"

    # ALLOY_DIR is deliberately NOT stack-relative. The agent config is one
    # directory shared by every stack — stacks/lab mounts config.alloy,
    # logs.alloy and docker.alloy straight out of stacks/observability/alloy/ rather than
    # copying them (ADR-0007's "reused unchanged") — so the level vocabulary it
    # defines is a property of the repository, not of whichever stack is being
    # checked. Making it stack-relative would look tidier and would check the
    # lab's dashboards against an alloy directory that does not exist.

    declared = declared_datasources()
    files = sorted(DASHBOARDS.glob("*.json"))
    if not files:
        # Not an error. `stacks/lab` shipped none until Lab Overview — copying
        # the estate's would render rows of empty panels, and an
        # empty panel is indistinguishable from a broken collector. A stack is
        # allowed to have none.
        #
        # This does not weaken the guard against the estate's dashboards
        # disappearing: check_docs.py counts them and asserts the count against
        # the prose that states it, so observability reaching zero fails
        # there, in the check that owns that claim.
        # The emit paths stay STRICT, and that is the half that matters. Their
        # callers hand the output to promtool or to Loki's ruler as the file
        # that proves the panel queries parse, so emitting an empty file over a
        # vanished dashboard directory would pass those checks over nothing —
        # which is the #68 shape. check_loki_rules.sh therefore only asks for an
        # emit when the stack actually has dashboards, and a request that
        # arrives anyway is a bug worth failing on.
        if args.emit_promql or args.emit_logql:
            print(f"no dashboards found in {DASHBOARDS}", file=sys.stderr)
            return 1
        print(f"no dashboards in {DASHBOARDS.relative_to(REPO)} — nothing to check")
        return 0

    problems, promql, logql, parsed, panel_count = dashboard_problems(files, declared)
    problems.extend(check_level_vocabulary(parsed))

    for problem in problems:
        print(f"  {problem}", file=sys.stderr)

    if problems:
        print(f"\n{len(problems)} problem(s) in {len(files)} dashboard(s)", file=sys.stderr)
        return 1

    if args.emit_promql:
        # Emission is gated on the datasource map resolving, so a run that finds
        # no PromQL at all is a broken classifier rather than a dashboard folder
        # with no metrics in it. Saying so here keeps promtool from being handed
        # an empty rules file and reporting success over it.
        if not promql:
            print("no PromQL expressions found — refusing to emit an empty rules file", file=sys.stderr)
            return 1
        print("groups:")
        print("  - name: dashboard-expressions")
        print("    rules:")
        for i, expr in enumerate(promql):
            # Block scalar keeps multi-line expressions and quoting intact.
            print(f"      - record: dashboard:expr{i}")
            print("        expr: |")
            for line in expr.splitlines():
                print(f"          {line}")
        return 0

    if args.emit_logql:
        # Same reasoning as the PromQL guard above: an empty rules file is a
        # broken classifier, not a folder with no log panels in it.
        if not logql:
            print("no LogQL expressions found — refusing to emit an empty rules file", file=sys.stderr)
            return 1
        print("groups:")
        print("  - name: dashboard-expressions")
        print("    rules:")
        for i, expr in enumerate(logql):
            # Alerting rules rather than recording rules: Loki's ruler only
            # writes recording-rule output to a remote_write target, and there
            # is none in the throwaway config check_loki_rules.sh builds. An
            # alert expression needs no comparison operator — FirewallLogsStopped
            # is a bare absent_over_time() and evaluates fine.
            print(f"      - alert: DashboardExpr{i}")
            print("        expr: |")
            for line in expr.splitlines():
                print(f"          {line}")
        return 0

    print(f"{len(files)} dashboards OK ({panel_count} panels, {len(promql)} PromQL and {len(logql)} LogQL expressions)")
    return 0


def dashboard_problems(
    files: list[pathlib.Path], declared: dict[str, str]
) -> tuple[list[str], list[str], list[str], dict[str, dict], int]:
    """Every per-dashboard check, over the files given.

    Returns the problems, the PromQL and LogQL expressions to emit, the parsed
    dashboards (for check_level_vocabulary) and the panel count. Split out of
    main() so --self-test can hand it fixture files and a fixture datasource
    map instead of the real folder.
    """
    known = set(declared) | BUILTIN_UIDS
    problems: list[str] = []
    seen_dashboard_uids: dict[str, str] = {}
    promql: list[str] = []
    logql: list[str] = []
    parsed: dict[str, dict] = {}
    panel_count = 0

    for path in files:
        name = path.name
        try:
            dash = json.loads(path.read_text(encoding="utf-8"))
        except json.JSONDecodeError as exc:
            problems.append(f"{name}: invalid JSON — {exc}")
            continue

        parsed[name] = dash

        uid = dash.get("uid")
        if not uid:
            problems.append(f"{name}: missing top-level 'uid'")
        elif uid in seen_dashboard_uids:
            problems.append(f"{name}: uid '{uid}' already used by {seen_dashboard_uids[uid]}")
        else:
            seen_dashboard_uids[uid] = name

        if not dash.get("title"):
            problems.append(f"{name}: missing 'title'")

        found: set[str] = set()
        walk_datasource_uids(dash, found)
        for unknown in sorted(found - known):
            problems.append(
                f"{name}: datasource uid '{unknown}' is not provisioned — panels using it will render empty"
            )

        for prefix, panels in panel_groups(dash.get("panels")):
            panel_count += len(panels)
            for i, panel in enumerate(panels):
                title = f"{prefix}{panel.get('title') or f'<untitled #{i}>'}"
                grid = panel.get("gridPos")
                if not grid:
                    problems.append(f"{name}: panel '{title}' has no gridPos")
                    continue
                if not {"x", "y", "w", "h"} <= set(grid):
                    problems.append(f"{name}: panel '{title}' has an incomplete gridPos ({', '.join(sorted(grid))})")
                    continue
                if grid["x"] + grid["w"] > 24:
                    problems.append(
                        f"{name}: panel '{title}' overflows the 24-column grid (x={grid['x']} w={grid['w']})"
                    )
                if panel.get("type") not in TARGETLESS_PANEL_TYPES and not panel.get("targets"):
                    problems.append(f"{name}: panel '{title}' has no targets")

                for other in panels[i + 1 :]:
                    og = other.get("gridPos")
                    if og and {"x", "y", "w", "h"} <= set(og) and overlaps(grid, og):
                        problems.append(f"{name}: panels '{title}' and '{prefix}{other.get('title')}' overlap")

                # Which query language an expression is written in is decided by
                # the datasource it runs against, and a target that names none
                # of its own inherits the panel's. Deciding by elimination —
                # "not loki, therefore PromQL" — sent any target without a uid
                # to promtool as PromQL and failed it with a parse error that
                # named neither the panel nor the real problem (#78).
                for target in panel.get("targets", []):
                    expr = target.get("expr")
                    if not expr:
                        continue
                    ds_uid = datasource_uid(target) or datasource_uid(panel)
                    if ds_uid is None:
                        problems.append(
                            f"{name}: panel '{title}' has a target with an expression "
                            f"but no datasource on the target or the panel — "
                            f"the query language cannot be determined"
                        )
                    elif declared.get(ds_uid) == "prometheus":
                        promql.append(expr)
                    elif declared.get(ds_uid) == "loki":
                        # A logs panel's query is a bare stream selector, and
                        # the ruler only accepts expressions that return
                        # samples. Wrapping it is not a weaker check: the
                        # selector and its pipeline are what a typo lands in,
                        # and they are parsed either way. Panel type decides
                        # rather than a guess at the expression's shape,
                        # because Grafana already enforces the split — a Logs
                        # panel renders streams, everything else needs a
                        # number.
                        if panel.get("type") == "logs":
                            expr = f"count_over_time({expr} [5m])"
                        logql.append(expr)

    return problems, promql, logql, parsed, panel_count


if __name__ == "__main__":
    sys.exit(main())
