#!/usr/bin/env python3
"""Hold the controls catalogue to the repository, and publish it (ADR-0154).

controls/controls.yaml names each control the estate claims and the evidence
that proves it: a scheduled job, a scheduled workflow or a required CI check.
A catalogue nobody checks is one more document that drifts, so this fails
when the two disagree, in both directions:

  - every piece of evidence a control names must exist: a job in JOBS or
    SENSITIVE_JOBS of scripts/install-timers.sh, a workflow in WORKFLOWS of
    scripts/collect-workflow-state.py, a required status check in
    .github/rulesets/main.json;
  - every job and every scheduled workflow must back a control, or be listed
    under `not_a_control` with the reason. A new timer cannot arrive without
    someone saying what it proves.
  - ids run in order within each family (BKP-07 before BKP-08), and an id
    that is no longer used is listed under `retired` with the reason, so a
    gap in the numbers says what it is. A retired id is never reused.
  - `not_yet_a_control` names a proof that exists but backs no control yet
    (one a person runs by hand, with no evidence the catalogue can watch),
    with the reason. It is for what is not a job or a scheduled workflow;
    those go under `not_a_control`.

It also writes the three things made from the catalogue:

  - docs/controls.md, the readable table. Generated, so it cannot drift; the
    default run fails when the committed copy differs from what --write
    would write.
  - TRUST.md's controls table, between its BEGIN and END markers, held the
    same way: the default run fails on drift there too.
  - homelab_control_evidence_info, one series per (control, evidence), into
    the textfile collector's directory. `make up` writes it on the monitoring
    host, and stacks/observability/prometheus/rules/controls.rules.yaml
    joins it to the evidence. Required CI checks are left out: a merge is
    their proof, and it has no timestamp.

Usage:
  scripts/check_controls.py               check the catalogue, docs/controls.md and TRUST.md
  scripts/check_controls.py --write       rewrite docs/controls.md and TRUST.md's table
  scripts/check_controls.py --print-prom  print the textfile
  scripts/check_controls.py --write-prom  write homelab-controls.prom into
                                          $TEXTFILE_DIR (default
                                          /var/lib/node_exporter/textfile_collector),
                                          or nothing, silently, when that
                                          directory is absent or not writable
  scripts/check_controls.py --self-test   run the fixtures
"""

from __future__ import annotations

import json
import os
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

REPO = pathlib.Path(__file__).resolve().parent.parent
CATALOGUE = REPO / "controls" / "controls.yaml"
DOC = REPO / "docs" / "controls.md"
TRUST = REPO / "TRUST.md"
TRUST_BEGIN = "<!-- BEGIN controls table: written by scripts/check_controls.py --write; edit controls/controls.yaml -->"
TRUST_END = "<!-- END controls table -->"
REPO_URL = "https://github.com/Gerrrt/HomeLab"
TIMERS = REPO / "scripts" / "install-timers.sh"
WORKFLOW_STATE = REPO / "scripts" / "collect-workflow-state.py"
RULESET = REPO / ".github" / "rulesets" / "main.json"
WORKFLOWS = REPO / ".github" / "workflows"
PROM_NAME = "homelab-controls.prom"

ID_RE = re.compile(r"^[A-Z]{2,4}-\d{2}$")
CIS_RE = re.compile(r"^\d{1,2}\.\d{1,2}$")
CSF_RE = re.compile(r"^(GV|ID|PR|DE|RS|RC)\.[A-Z]{2}-\d{2}$")
KINDS = ("job", "workflow", "ci", "metric")
# A proof a person makes, written per key or per thing proved, whose job
# timestamp would outlive what it proved (KEY-01 and gen-certs.sh's rotation).
METRIC_RE = re.compile(r"^homelab_[a-z0-9_]+_last_proof_timestamp_seconds$")
# A label value goes into the textfile between double quotes.
LABEL_RE = re.compile(r'^[^"\\\n]+$')


# --------------------------------------------------------------------------
# What the repository holds
# --------------------------------------------------------------------------


def parse_jobs(timers_text: str) -> set[str]:
    """Job names from the JOBS and SENSITIVE_JOBS arrays."""
    jobs: set[str] = set()
    for block in re.finditer(r"^(?:SENSITIVE_)?JOBS=\((.*?)^\)", timers_text, re.DOTALL | re.MULTILINE):
        for row in re.finditer(r'^\s*"([^"]+)"', block.group(1), re.MULTILINE):
            jobs.add(row.group(1).split()[0])
    return jobs


def parse_timerless(timers_text: str) -> set[str]:
    """Jobs whose unit column is `-`: a person runs them, against a deadline."""
    out: set[str] = set()
    for block in re.finditer(r"^(?:SENSITIVE_)?JOBS=\((.*?)^\)", timers_text, re.DOTALL | re.MULTILINE):
        for row in re.finditer(r'^\s*"([^"]+)"', block.group(1), re.MULTILINE):
            cols = row.group(1).split()
            if len(cols) > 1 and cols[1] == "-":
                out.add(cols[0])
    return out


def parse_workflows(state_text: str) -> set[str]:
    """Keys of WORKFLOWS in collect-workflow-state.py."""
    m = re.search(r"^WORKFLOWS[^=]*=\s*\{(.*?)^\}", state_text, re.DOTALL | re.MULTILINE)
    return set(re.findall(r'"([^"]+\.ya?ml)"\s*:', m.group(1))) if m else set()


def parse_required(ruleset_text: str) -> set[str]:
    """Required status-check contexts in the ruleset."""
    found: set[str] = set()

    def walk(node: object) -> None:
        if isinstance(node, dict):
            if node.get("type") == "required_status_checks":
                for check in node.get("parameters", {}).get("required_status_checks", []):
                    found.add(check["context"])
            for value in node.values():
                walk(value)
        elif isinstance(node, list):
            for value in node:
                walk(value)

    walk(json.loads(ruleset_text))
    return found


def load(path: pathlib.Path) -> dict:
    from _deps import require_yaml

    return require_yaml().safe_load(path.read_text()) or {}


# --------------------------------------------------------------------------
# The check
# --------------------------------------------------------------------------


def evidence_of(item: object) -> tuple[str, str] | None:
    """(kind, name) for one evidence entry, or None when malformed.

    job, workflow and ci entries are one key. A metric entry is the metric's
    name and its max_age in seconds, which no other source declares.
    """
    if not isinstance(item, dict):
        return None
    if "metric" in item:
        age = item.get("max_age")
        if set(item) != {"metric", "max_age"} or not isinstance(age, int) or isinstance(age, bool) or age <= 0:
            return None
        name = item["metric"]
        return ("metric", name) if isinstance(name, str) and METRIC_RE.match(name) else None
    if len(item) != 1:
        return None
    kind, name = next(iter(item.items()))
    if kind not in KINDS or not isinstance(name, str) or not LABEL_RE.match(name):
        return None
    return kind, name


def problems(
    cat: dict, jobs: set[str], workflows: set[str], required: set[str], metrics: set[str] | None = None
) -> list[str]:
    out: list[str] = []
    controls = cat.get("controls") or []
    exempt = cat.get("not_a_control") or {}
    retired = cat.get("retired") or {}
    not_yet = cat.get("not_yet_a_control") or {}
    if not isinstance(controls, list) or not controls:
        return ["no controls"]
    for key, val in (("not_a_control", exempt), ("retired", retired), ("not_yet_a_control", not_yet)):
        if not isinstance(val, dict):
            return [f"{key} must map a name to its reason"]

    seen: set[str] = set()
    last: dict[str, str] = {}
    used: dict[str, set[str]] = {k: set() for k in KINDS}
    for i, c in enumerate(controls):
        cid = c.get("id") if isinstance(c, dict) else None
        where = cid or f"controls[{i}]"
        if not isinstance(c, dict):
            out.append(f"{where}: not a mapping")
            continue
        unknown = set(c) - {"id", "claim", "evidence", "cis", "csf"}
        if unknown:
            out.append(f"{where}: unknown keys {sorted(unknown)}")
        if not isinstance(cid, str) or not ID_RE.match(cid):
            out.append(f"{where}: id must look like ABC-01")
        elif cid in seen:
            out.append(f"{where}: duplicate id")
        else:
            family, num = cid.split("-")
            if num < last.get(family, ""):
                out.append(f"{where}: out of order, after {family}-{last[family]}")
            last[family] = max(num, last.get(family, ""))
            seen.add(cid)
        claim = c.get("claim")
        if not isinstance(claim, str) or not claim.strip() or "|" in claim:
            out.append(f"{where}: claim must be one line of text without '|'")
        for key, rx in (("cis", CIS_RE), ("csf", CSF_RE)):
            vals = c.get(key)
            if not isinstance(vals, list):
                out.append(f"{where}: {key} must be a list (empty if no mapping is certain)")
                continue
            for v in vals:
                if not isinstance(v, str) or not rx.match(v):
                    out.append(f"{where}: {key} {v!r} is not a valid identifier")
        ev = c.get("evidence")
        if not isinstance(ev, list) or not ev:
            out.append(f"{where}: no evidence")
            continue
        for item in ev:
            parsed = evidence_of(item)
            if parsed is None:
                out.append(
                    f"{where}: evidence {item!r} must be one of {{job|workflow|ci: name}}"
                    " or {metric: homelab_..._last_proof_timestamp_seconds, max_age: seconds}"
                )
                continue
            kind, name = parsed
            used[kind].add(name)
            if kind == "job" and name not in jobs:
                out.append(f"{where}: job {name!r} is not in JOBS or SENSITIVE_JOBS (install-timers.sh)")
            elif kind == "workflow" and name not in workflows:
                out.append(f"{where}: workflow {name!r} is not in WORKFLOWS (collect-workflow-state.py)")
            elif kind == "ci" and name not in required:
                out.append(f"{where}: {name!r} is not a required status check in .github/rulesets/main.json")
            elif kind == "metric" and metrics is not None and name not in metrics:
                out.append(f"{where}: metric {name!r} is written by no script under scripts/")

    for name, reason in exempt.items():
        if not isinstance(reason, str) or not reason.strip():
            out.append(f"not_a_control: {name} has no reason")
        if name not in jobs | workflows:
            out.append(f"not_a_control: {name} is neither a job nor a scheduled workflow")
        if name in used["job"] | used["workflow"]:
            out.append(f"not_a_control: {name} backs a control, so it cannot be exempt")
    for rid, reason in retired.items():
        if not isinstance(rid, str) or not ID_RE.match(rid):
            out.append(f"retired: {rid!r} is not an id like ABC-01")
        elif rid in seen:
            out.append(f"retired: {rid} is still a control's id")
        if not isinstance(reason, str) or not reason.strip():
            out.append(f"retired: {rid} has no reason")
    for name, reason in not_yet.items():
        if not isinstance(reason, str) or not reason.strip():
            out.append(f"not_yet_a_control: {name} has no reason")
        if name in jobs | workflows:
            out.append(f"not_yet_a_control: {name} is a job or a scheduled workflow; list it under not_a_control")
    for name in sorted(jobs - used["job"] - set(exempt)):
        out.append(f"job {name} backs no control and is not under not_a_control")
    for name in sorted(workflows - used["workflow"] - set(exempt)):
        out.append(f"workflow {name} backs no control and is not under not_a_control")
    return out


# --------------------------------------------------------------------------
# What is made from it
# --------------------------------------------------------------------------

PROVEN_BY = {
    "job": "timer `{}`",
    "person": "person's run `{}`",
    "workflow": "workflow `{}`",
    "ci": "required check *{}*",
    "metric": "proof `{}`",
}


def render_md(cat: dict, timerless: frozenset[str] | set[str] = frozenset()) -> str:
    lines = [
        "# Controls",
        "",
        "<!-- Generated by scripts/check_controls.py --write from controls/controls.yaml. Do not edit. -->",
        "",
        "Each control this estate claims, and what proves it is still true",
        "([ADR-0154](adr/0154-keep-a-controls-catalogue-joined-to-existing-evidence.md)).",
        "A timer, a person's run against a deadline, or a workflow proves its",
        "control each time it succeeds, and Prometheus records when it last did as",
        "`homelab_control_last_proven_timestamp_seconds`. A required check proves",
        "its control on every merge, because `main` takes nothing that failed it.",
        "A proof metric is a person's proof, timed per thing proved.",
        "",
        "| Control | Claim | Proven by | CIS v8 | CSF 2.0 |",
        "| --- | --- | --- | --- | --- |",
    ]
    for c in cat["controls"]:
        proven = ", ".join(
            PROVEN_BY["person" if k == "job" and n in timerless else k].format(n)
            for k, n in map(evidence_of, c["evidence"])
        )
        lines.append(
            f"| {c['id']} | {c['claim'].strip()} | {proven} | "
            f"{', '.join(c['cis']) or '—'} | {', '.join(c['csf']) or '—'} |"
        )
    lines += ["", "## Not controls", "", "Jobs and scheduled workflows that back no control, and why.", ""]
    for name, reason in sorted((cat.get("not_a_control") or {}).items()):
        lines.append(f"- `{name}`: {reason.strip()}")
    if cat.get("not_yet_a_control"):
        lines += ["", "## Not controls yet", "", "Proofs that exist but back no control yet, and why.", ""]
        for name, reason in sorted(cat["not_yet_a_control"].items()):
            lines.append(f"- `{name}`: {reason.strip()}")
    if cat.get("retired"):
        lines += ["", "## Retired ids", "", "Ids no longer used, and why. An id is never reused.", ""]
        for rid, reason in sorted(cat["retired"].items()):
            lines.append(f"- {rid}: {reason.strip()}")
    lines += [
        "",
        f"{len(cat['controls'])} controls.",
        "",
    ]
    return "\n".join(lines)


def visibility(kind: str) -> int:
    """0 proven in public on every merge, 1 in public on a schedule, 2 inside the house."""
    return {"ci": 0, "workflow": 1}.get(kind, 2)


def check_workflows(docs: dict[str, dict]) -> dict[str, str]:
    """{check name: workflow file} from parsed workflows, {file: yaml}.

    A required check is named by its job's `name:` (or the job id), and the
    ruleset does not say which workflow runs it. TRUST.md links the file.
    """
    out: dict[str, str] = {}
    for file, doc in sorted(docs.items()):
        for job_id, job in ((doc or {}).get("jobs") or {}).items():
            out.setdefault(str((job or {}).get("name") or job_id), file)
    return out


def render_trust(cat: dict, ci_files: dict[str, str] | None = None) -> str:
    """The TRUST.md table: each control, and where anyone can see it proven.

    A control is as public as its least public evidence: one timer inside the
    house makes the whole control's freshness private. A CI-proven control
    links every workflow that runs one of its checks.
    """
    ci_files = ci_files or {}
    labels = {
        0: "Public, every merge: {ci}",
        1: "Public, weekly: {wf}",
        2: "Inside the house: its freshness in Prometheus",
    }
    rows = []
    for c in cat["controls"]:
        ev = [evidence_of(item) for item in c["evidence"]]
        level = max(visibility(k) for k, _ in ev)
        wfs = ", ".join(
            f"[![{n}]({REPO_URL}/actions/workflows/{n}/badge.svg)]({REPO_URL}/actions/workflows/{n})"
            for k, n in ev
            if k == "workflow"
        )
        files = sorted({ci_files[n] for k, n in ev if k == "ci" and n in ci_files})
        ci = ", ".join(f"[{f}]({REPO_URL}/actions/workflows/{f})" for f in files)
        rows.append((level, c["id"], c["claim"].strip(), labels[level].format(ci=ci, wf=wfs)))
    out = [TRUST_BEGIN, "", "| Control | Claim | Where it is proven |", "| --- | --- | --- |"]
    out += [f"| {cid} | {claim} | {where} |" for _, cid, claim, where in sorted(rows)]
    counts = [sum(1 for r in rows if r[0] == lv) for lv in (0, 1, 2)]
    out += [
        "",
        (
            f"{len(rows)} controls: {counts[0]} proven on every merge, {counts[1]} by a public weekly workflow,"
            f" {counts[2]} inside the house."
        ),
        "",
        TRUST_END,
    ]
    return "\n".join(out)


def with_trust_table(text: str, table: str) -> str:
    """TRUST.md with the block between the markers replaced."""
    a, b = text.index(TRUST_BEGIN), text.index(TRUST_END) + len(TRUST_END)
    return text[:a] + table + text[b:]


def render_prom(cat: dict) -> str:
    lines = [
        (
            "# HELP homelab_control_evidence_info One series per piece of evidence a control in"
            " controls/controls.yaml names. Always 1; controls.rules.yaml joins it to the evidence."
        ),
        "# TYPE homelab_control_evidence_info gauge",
    ]
    ages = []
    for c in cat["controls"]:
        for item in c["evidence"]:
            kind, name = evidence_of(item)
            if kind == "ci":
                continue
            key = {"job": "homelab_job", "workflow": "workflow", "metric": "metric"}[kind]
            labels = f'control="{c["id"]}",kind="{kind}",{key}="{name}"'
            lines.append(f"homelab_control_evidence_info{{{labels}}} 1")
            if kind == "metric":
                ages.append(f"homelab_control_evidence_declared_max_age_seconds{{{labels}}} {item['max_age']}")
    lines += [
        (
            "# HELP homelab_control_evidence_declared_max_age_seconds The window controls/controls.yaml"
            " declares for a proof metric, which has no max age of its own."
        ),
        "# TYPE homelab_control_evidence_declared_max_age_seconds gauge",
        *ages,
    ]
    return "\n".join(lines) + "\n"


def write_prom(text: str) -> None:
    directory = pathlib.Path(os.environ.get("TEXTFILE_DIR", "/var/lib/node_exporter/textfile_collector"))
    if not (directory.is_dir() and os.access(directory, os.W_OK)):
        return
    target = directory / PROM_NAME
    tmp = directory / f"{PROM_NAME}.{os.getpid()}"
    tmp.write_text(text)
    tmp.chmod(0o644)
    tmp.replace(target)


# --------------------------------------------------------------------------


def proof_metrics() -> set[str]:
    """Every *_last_proof_timestamp_seconds name a script under scripts/ writes."""
    found: set[str] = set()
    for path in (REPO / "scripts").iterdir():
        if path.is_file() and path.suffix in ("", ".sh", ".py") and path.name != "check_controls.py":
            found |= set(
                re.findall(r"homelab_[a-z0-9_]+_last_proof_timestamp_seconds", path.read_text(errors="ignore"))
            )
    return found


def repo_facts() -> tuple[set[str], set[str], set[str], set[str]]:
    return (
        parse_jobs(TIMERS.read_text()),
        parse_workflows(WORKFLOW_STATE.read_text()),
        parse_required(RULESET.read_text()),
        proof_metrics(),
    )


def main(argv: list[str]) -> int:
    cat = load(CATALOGUE)
    found = problems(cat, *repo_facts())
    if found:
        for p in found:
            print(f"controls: {p}", file=sys.stderr)
        return 1
    md = render_md(cat, parse_timerless(TIMERS.read_text()))
    trust_text = TRUST.read_text() if TRUST.exists() else ""
    if TRUST_BEGIN not in trust_text or TRUST_END not in trust_text:
        print(f"controls: {TRUST.name} has no controls-table markers", file=sys.stderr)
        return 1
    ci_files = check_workflows({f.name: load(f) for f in sorted(WORKFLOWS.glob("*.yml"))})
    unrun = sorted(
        {n for c in cat["controls"] for k, n in map(evidence_of, c["evidence"]) if k == "ci"} - set(ci_files)
    )
    if unrun:
        print(f"controls: no workflow in .github/workflows runs required check(s) {', '.join(unrun)}", file=sys.stderr)
        return 1
    trust = with_trust_table(trust_text, render_trust(cat, ci_files))
    if "--write" in argv:
        DOC.write_text(md)
        TRUST.write_text(trust)
        print(f"wrote {DOC.relative_to(REPO)} and {TRUST.name}")
        return 0
    if "--print-prom" in argv:
        sys.stdout.write(render_prom(cat))
        return 0
    if "--write-prom" in argv:
        write_prom(render_prom(cat))
        return 0
    for path, want in ((DOC, md), (TRUST, trust)):
        if not path.exists() or path.read_text() != want:
            print(
                f"controls: {path.relative_to(REPO)} differs from controls/controls.yaml;"
                " run scripts/check_controls.py --write",
                file=sys.stderr,
            )
            return 1
    print(f"controls OK — {len(cat['controls'])} controls, every job and scheduled workflow accounted for")
    return 0


def self_test() -> int:
    timers = """
JOBS=(
  "converge          homelab-converge             10800  converge"
  "prune-images      homelab-prune-images       1209600  prune-images"
)
SENSITIVE_JOBS=(
  "backup-sensitive  homelab-backup-sensitive    172800  backup"
)
"""
    state = 'WORKFLOWS: dict[str, int] = {\n    "cve-scan.yml": WEEKLY,\n}\n'
    ruleset = json.dumps(
        {"rules": [{"type": "required_status_checks", "parameters": {"required_status_checks": [{"context": "Lint"}]}}]}
    )
    jobs, wfs, req = parse_jobs(timers), parse_workflows(state), parse_required(ruleset)

    def cat(**over) -> dict:
        base = {
            "controls": [
                {
                    "id": "BKP-01",
                    "claim": "Backed up.",
                    "cis": ["11.2"],
                    "csf": ["PR.DS-11"],
                    "evidence": [{"job": "converge"}, {"job": "backup-sensitive"}],
                },
                {
                    "id": "VUL-01",
                    "claim": "Scanned.",
                    "cis": [],
                    "csf": [],
                    "evidence": [{"workflow": "cve-scan.yml"}, {"ci": "Lint"}],
                },
            ],
            "not_a_control": {"prune-images": "Housekeeping."},
        }
        base.update(over)
        return base

    def bad(c: dict, fragment: str) -> bool:
        return any(fragment in p for p in problems(c, jobs, wfs, req))

    good = cat()
    two_ci = cat(
        controls=[
            {"id": "CHG-02", "claim": "Gated.", "cis": [], "csf": [], "evidence": [{"ci": "Lint"}, {"ci": "Other"}]}
        ]
    )
    mctl = {
        "id": "KEY-09", "claim": "Proved.", "cis": [], "csf": [],
        "evidence": [{"metric": "homelab_x_last_proof_timestamp_seconds", "max_age": 600}],
    }  # fmt: skip
    mprom = render_prom(cat(controls=[cat()["controls"][1], mctl]))

    def bad_m(c: dict, metrics: set[str], fragment: str) -> bool:
        return any(fragment in p for p in problems(c, jobs, wfs, req, metrics))

    one = cat()["controls"][0]
    prom = render_prom(good)
    cases = [
        ("parses both job arrays", jobs, {"converge", "prune-images", "backup-sensitive"}),
        ("parses WORKFLOWS", wfs, {"cve-scan.yml"}),
        ("parses required checks", req, {"Lint"}),
        ("a good catalogue passes", problems(good, jobs, wfs, req), []),
        ("unknown job fails", bad(cat(controls=[{**one, "evidence": [{"job": "nope"}]}]), "job 'nope'"), True),
        (
            "unknown workflow fails",
            bad(cat(controls=[{**one, "evidence": [{"workflow": "x.yml"}]}]), "workflow 'x.yml'"),
            True,
        ),
        (
            "a check that is not required fails",
            bad(cat(controls=[{**one, "evidence": [{"ci": "Optional"}]}]), "not a required"),
            True,
        ),
        ("an unbacked job fails", bad(cat(not_a_control={}), "job prune-images backs no control"), True),
        ("an unbacked workflow fails", bad(cat(controls=[one]), "workflow cve-scan.yml backs no control"), True),
        (
            "an exemption that backs a control fails",
            bad(cat(not_a_control={"prune-images": "x", "converge": "y"}), "converge backs a control"),
            True,
        ),
        (
            "an exemption for nothing fails",
            bad(cat(not_a_control={"prune-images": "x", "ghost": "y"}), "ghost is neither"),
            True,
        ),
        ("an exemption without a reason fails", bad(cat(not_a_control={"prune-images": ""}), "no reason"), True),
        ("a duplicate id fails", bad(cat(controls=[one, one, cat()["controls"][1]]), "duplicate id"), True),
        (
            "ids out of order within a family fail",
            bad(cat(controls=[{**one, "id": "BKP-02"}, one, cat()["controls"][1]]), "out of order, after BKP-02"),
            True,
        ),
        (
            "families may interleave, in order within each",
            problems(
                cat(controls=[one, cat()["controls"][1], {**one, "id": "BKP-02", "evidence": [{"job": "converge"}]}]),
                jobs,
                wfs,
                req,
            ),
            [],
        ),
        ("a retired id with its reason passes", problems(cat(retired={"VUL-02": "Folded in."}), jobs, wfs, req), []),
        ("a retired id still in use fails", bad(cat(retired={"VUL-01": "x"}), "still a control's id"), True),
        ("a retired id without a reason fails", bad(cat(retired={"VUL-02": " "}), "VUL-02 has no reason"), True),
        ("a malformed retired id fails", bad(cat(retired={"vul2": "x"}), "is not an id"), True),
        ("retired must be a mapping", bad(cat(retired=["VUL-02"]), "retired must map"), True),
        (
            "not yet a control, with its reason, passes",
            problems(cat(not_yet_a_control={"segment-proof": "By hand."}), jobs, wfs, req),
            [],
        ),
        ("not yet a control without a reason fails", bad(cat(not_yet_a_control={"x": ""}), "x has no reason"), True),
        (
            "a job is never 'not yet a control'",
            bad(cat(not_yet_a_control={"prune-images": "y"}), "list it under not_a_control"),
            True,
        ),
        (
            "md: lists retired ids and what is not a control yet",
            [
                "- VUL-02: Folded in." in render_md(cat(retired={"VUL-02": "Folded in."})),
                "- `segment-proof`: By hand." in render_md(cat(not_yet_a_control={"segment-proof": "By hand."})),
                "## Retired ids" in render_md(good) or "## Not controls yet" in render_md(good),
            ],
            [True, True, False],
        ),
        ("a malformed id fails", bad(cat(controls=[{**one, "id": "bkp1"}, cat()["controls"][1]]), "id must"), True),
        ("a bad CSF id fails", bad(cat(controls=[{**one, "csf": ["PR.DS11"]}, cat()["controls"][1]]), "csf"), True),
        ("a bad CIS id fails", bad(cat(controls=[{**one, "cis": ["11"]}, cat()["controls"][1]]), "cis"), True),
        (
            "a missing mapping list fails",
            bad(cat(controls=[{k: v for k, v in one.items() if k != "cis"}, cat()["controls"][1]]), "must be a list"),
            True,
        ),
        ("no evidence fails", bad(cat(controls=[{**one, "evidence": []}, cat()["controls"][1]]), "no evidence"), True),
        (
            "two keys in one evidence fail",
            bad(cat(controls=[{**one, "evidence": [{"job": "converge", "ci": "Lint"}]}]), "must be one of"),
            True,
        ),
        ("a quote in a name fails", bad(cat(controls=[{**one, "evidence": [{"job": 'a"b'}]}]), "must be one of"), True),
        ("a '|' in a claim fails", bad(cat(controls=[{**one, "claim": "a | b"}, cat()["controls"][1]]), "claim"), True),
        (
            "an unknown key fails",
            bad(cat(controls=[{**one, "owner": "me"}, cat()["controls"][1]]), "unknown keys"),
            True,
        ),
        (
            "prom: a job series",
            'homelab_control_evidence_info{control="BKP-01",kind="job",homelab_job="converge"} 1' in prom,
            True,
        ),
        (
            "prom: a workflow series",
            'homelab_control_evidence_info{control="VUL-01",kind="workflow",workflow="cve-scan.yml"} 1' in prom,
            True,
        ),
        ("prom: no series for a CI check", 'kind="ci"' in prom, False),
        ("md: one row per control", render_md(good).count("\n| BKP-01 |") + render_md(good).count("\n| VUL-01 |"), 2),
        ("md: lists the exemption", "- `prune-images`: Housekeeping." in render_md(good), True),
        (
            "timerless: a `-` unit is a person's job, a named unit is not",
            sorted(parse_timerless(timers + 'JOBS=(\n  "drill  -  6048000  restore-drill"\n)\n')),
            ["drill"],
        ),
        (
            "md: a person's job is not called a timer",
            "person's run `converge`" in render_md(good, {"converge"})
            and "timer `converge`" not in render_md(good, {"converge"}),
            True,
        ),
        (
            "trust: a control with a timer is inside the house, though its other evidence is public",
            "| BKP-01 | Backed up. | Inside the house" in render_trust(good),
            True,
        ),
        (
            "trust: a workflow-backed control shows the workflow's live badge",
            "actions/workflows/cve-scan.yml/badge.svg" in render_trust(good),
            True,
        ),
        (
            "trust: a check is linked to the workflow that runs it",
            check_workflows({"ci.yml": {"jobs": {"lint": {"name": "Lint"}}}, "ck.yml": {"jobs": {"ck": {}}}}),
            {"Lint": "ci.yml", "ck": "ck.yml"},
        ),
        (
            "trust: checks from two workflows link both",
            all(
                f"actions/workflows/{f})" in render_trust(two_ci, {"Lint": "ci.yml", "Other": "other.yml"})
                for f in ("ci.yml", "other.yml")
            ),
            True,
        ),
        (
            "trust: the table replaces only what is between the markers",
            with_trust_table(f"intro\n{TRUST_BEGIN}\nold\n{TRUST_END}\noutro", "NEW"),
            "intro\nNEW\noutro",
        ),
        (
            "metric: a proof metric with its window passes",
            problems(
                cat(controls=[one, cat()["controls"][1], mctl]),
                jobs,
                wfs,
                req,
                {"homelab_x_last_proof_timestamp_seconds"},
            ),
            [],
        ),
        (
            "metric: one no script writes fails",
            bad_m(cat(controls=[one, mctl]), set(), "written by no script"),
            True,
        ),
        (
            "metric: no max_age fails",
            bad(
                cat(controls=[one, {**mctl, "evidence": [{"metric": "homelab_x_last_proof_timestamp_seconds"}]}]),
                "must be one of",
            ),
            True,
        ),
        (
            "metric: a name that is not a proof fails",
            bad(
                cat(controls=[one, {**mctl, "evidence": [{"metric": "homelab_x_seconds", "max_age": 5}]}]),
                "must be one of",
            ),
            True,
        ),
        (
            "metric: info and declared window in the textfile",
            [
                'homelab_control_evidence_info{control="KEY-09",kind="metric",metric="homelab_x_last_proof_timestamp_seconds"} 1'
                in mprom,
                'homelab_control_evidence_declared_max_age_seconds{control="KEY-09",kind="metric",'
                'metric="homelab_x_last_proof_timestamp_seconds"} 600' in mprom,
            ],
            [True, True],
        ),
    ]
    failed = 0
    for name, got, want in cases:
        if got == want:
            print(f"  PASS {name}")
        else:
            failed += 1
            print(f"  FAIL {name} (got {got!r}, want {want!r})")
    return 1 if failed else 0


if __name__ == "__main__":
    if "--self-test" in sys.argv[1:]:
        sys.exit(self_test())
    sys.exit(main(sys.argv[1:]))
