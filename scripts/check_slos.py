#!/usr/bin/env python3
"""Hold the household SLOs to the probes and backups they rest on (ADR-0162).

slo/slos.yaml gives each household service an availability objective over a
window, and the restore time and data loss a recovery may cost. The SLI is
the service's blackbox probe; slo.rules.yaml turns it into error ratios, the
budget left, and one alert when the budget burns too fast.

This fails when the file and the repository disagree:

  - every SLO names a `tier: household` probe in targets/blackbox.yaml, and
    every such probe has an SLO: a new household service cannot arrive
    without someone saying how available it must be;
  - every objective is between 0.9 and 0.9999, and the window is 28 days:
    slo.rules.yaml hard-codes that range, and it must fit inside the
    retention Prometheus is actually run with (.env.example's
    PROMETHEUS_RETENTION, or compose's fallback when that is unset), or the
    SLI would read a window it does not hold;
  - the backup jobs named are the ones that hold the service's data: the job
    for the host its probe names (HOST_JOB), plus any it needs besides
    (EXTRA_JOBS). Each is a backup-* row of JOBS or SENSITIVE_JOBS, and the
    RPO is no shorter than the job's period, so the file cannot promise
    fresher data than the backups keep.

It also writes what is made from the file:

  - docs/slos.md, the readable table, generated (--write; the default run
    fails when the committed copy differs);
  - homelab_slo_objective_ratio{name}, into the textfile collector on
    `make up`, which the rules join to each probe.

Usage:
  scripts/check_slos.py               check slo/slos.yaml and docs/slos.md
  scripts/check_slos.py --write       rewrite docs/slos.md
  scripts/check_slos.py --print-prom  print the textfile
  scripts/check_slos.py --write-prom  write homelab-slos.prom into $TEXTFILE_DIR,
                                      or nothing when it is absent or not writable
  scripts/check_slos.py --self-test   run the fixtures
"""

from __future__ import annotations

import os
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from check_controls import parse_jobs  # the job names; job_periods() re-reads the tables for periods

REPO = pathlib.Path(__file__).resolve().parent.parent
SLOS = REPO / "slo" / "slos.yaml"
DOC = REPO / "docs" / "slos.md"
TARGETS = REPO / "stacks" / "observability" / "prometheus" / "targets" / "blackbox.yaml"
TIMERS = REPO / "scripts" / "install-timers.sh"
COMPOSE = REPO / "stacks" / "observability" / "compose.yaml"
ENV_EXAMPLE = REPO / "stacks" / "observability" / ".env.example"
RULES_WINDOW_DAYS = 28  # the 28d range slo.rules.yaml hard-codes
PROM_NAME = "homelab-slos.prom"
KEYS = {"objective", "rto", "rpo", "backup"}
# The job that archives a host's household data, by the probe's `host` label.
# trinity's runs there, over its volumes; smaug's is a pull from prometheus
# (ADR-0045). A household service on another host needs a row here.
HOST_JOB = {"trinity": "backup-sensitive", "smaug": "backup-nas"}
# What the host's job does not hold: Immich's library is a bind mount, which
# no volume set can contain (ADR-0064).
EXTRA_JOBS = {"immich": {"backup-library"}}


def household(targets: list) -> dict[str, str]:
    """{name: host} of the blackbox probes labelled tier: household."""
    labels = [g.get("labels") or {} for g in targets or []]
    return {lb["name"]: lb.get("host", "") for lb in labels if lb.get("tier") == "household" and lb.get("name")}


def retention_days(compose_text: str, env_text: str = "") -> int:
    """Prometheus's retention in days: the env file's value when it sets one,
    else compose's fallback. 0 when neither can be read, or the value is not
    in whole days (then nothing is assumed)."""
    env = re.search(r"^PROMETHEUS_RETENTION=(\S*)\s*$", env_text, re.MULTILINE)
    if env and env.group(1):
        m = re.fullmatch(r"(\d+)d", env.group(1))
        return int(m.group(1)) if m else 0
    m = re.search(r"retention\.time=\$\{PROMETHEUS_RETENTION:-(\d+)d\}", compose_text)
    return int(m.group(1)) if m else 0


def backup_jobs(jobs: set[str]) -> set[str]:
    """The jobs that hold household data: the backup-* rows."""
    return {j for j in jobs if j.startswith("backup")}


def job_periods(timers_text: str) -> dict[str, int]:
    """{job: period in seconds}, as half its max age: the backup rows' rule."""
    out = {}
    for block in re.finditer(r"^(?:SENSITIVE_)?JOBS=\((.*?)^\)", timers_text, re.DOTALL | re.MULTILINE):
        for row in re.finditer(r'^\s*"([^"]+)"', block.group(1), re.MULTILINE):
            cols = row.group(1).split()
            if len(cols) >= 3 and cols[2].isdigit():
                out[cols[0]] = int(cols[2]) // 2
    return out


def problems(doc: dict, probes: dict[str, str], jobs: set[str], periods: dict[str, int], retention: int) -> list[str]:
    out: list[str] = []
    window = doc.get("window_days")
    if window != RULES_WINDOW_DAYS or isinstance(window, bool):
        out.append(f"window_days must be {RULES_WINDOW_DAYS}: slo.rules.yaml hard-codes that window")
    if not retention:
        out.append("cannot read Prometheus's retention from .env.example or compose.yaml")
    elif retention < RULES_WINDOW_DAYS:
        out.append(f"the {RULES_WINDOW_DAYS}-day window is longer than Prometheus's retention of {retention} days")
    slos = doc.get("slos") or {}
    if not isinstance(slos, dict) or not slos:
        return [*out, "no slos"]
    for name, s in slos.items():
        if not isinstance(s, dict) or set(s) != KEYS:
            out.append(f"{name}: needs exactly {', '.join(sorted(KEYS))}")
            continue
        obj = s["objective"]
        if not isinstance(obj, float) or not 0.9 <= obj <= 0.9999:
            out.append(f"{name}: objective {obj!r} must be between 0.9 and 0.9999")
        for key in ("rto", "rpo"):
            if not isinstance(s[key], int) or isinstance(s[key], bool) or s[key] <= 0:
                out.append(f"{name}: {key} must be a positive whole number")
        backups = s["backup"]
        if not isinstance(backups, list) or not backups:
            out.append(f"{name}: backup must list the jobs that hold its data")
            continue
        for job in backups:
            if job not in backup_jobs(jobs):
                out.append(f"{name}: {job!r} is not a backup job in JOBS or SENSITIVE_JOBS")
            elif isinstance(s["rpo"], int) and s["rpo"] * 3600 < periods.get(job, 0):
                out.append(f"{name}: rpo {s['rpo']}h is shorter than {job}'s period of {periods[job] // 3600}h")
        if name not in probes:
            out.append(f"{name}: no `tier: household` probe in targets/blackbox.yaml has this name")
        elif probes[name] not in HOST_JOB:
            out.append(f"{name}: its probe's host {probes[name]!r} has no backup job in HOST_JOB")
        else:
            held_by = {HOST_JOB[probes[name]]} | EXTRA_JOBS.get(name, set())
            if set(backups) != held_by:
                out.append(f"{name}: its data on {probes[name]} is held by {', '.join(sorted(held_by))}, not {backups}")
    for name in sorted(set(probes) - set(slos)):
        out.append(f"probe {name} is tier: household and has no SLO")
    return out


def budget_hours(objective: float, window_days: int) -> float:
    return (1 - objective) * window_days * 24


def render_md(doc: dict) -> str:
    w = doc["window_days"]
    lines = [
        "# Household service levels",
        "",
        "<!-- Generated by scripts/check_slos.py --write from slo/slos.yaml. Do not edit. -->",
        "",
        "How available each household service should be, and what a recovery may",
        "cost ([ADR-0162](adr/0162-hold-household-services-to-objectives-from-their-probes.md)).",
        f"Availability is the share of the service's blackbox probes that succeeded over {w} days.",
        "The error budget is the failed time that share allows. `SloErrorBudgetBurning`",
        "warns when it is being spent fast enough to run out before the window ends.",
        "",
        "| Service | Objective | Error budget | RTO | RPO | Backed up by |",
        "| --- | --- | --- | --- | --- | --- |",
    ]
    for name, s in sorted(doc["slos"].items()):
        lines.append(
            f"| {name} | {s['objective'] * 100:g}% | {budget_hours(s['objective'], w):.1f} h in {w} days"
            f" | {s['rto']} min | {s['rpo']} h | {', '.join(f'`{j}`' for j in s['backup'])} |"
        )
    lines += ["", f"{len(doc['slos'])} services.", ""]
    return "\n".join(lines)


def render_prom(doc: dict) -> str:
    lines = [
        (
            "# HELP homelab_slo_objective_ratio The share of a household service's probes that"
            " must succeed over the SLO window (slo/slos.yaml)."
        ),
        "# TYPE homelab_slo_objective_ratio gauge",
    ]
    lines += [
        f'homelab_slo_objective_ratio{{name="{name}"}} {s["objective"]}' for name, s in sorted(doc["slos"].items())
    ]
    return "\n".join(lines) + "\n"


def write_prom(text: str) -> None:
    directory = pathlib.Path(os.environ.get("TEXTFILE_DIR", "/var/lib/node_exporter/textfile_collector"))
    if not (directory.is_dir() and os.access(directory, os.W_OK)):
        return
    tmp = directory / f"{PROM_NAME}.{os.getpid()}"
    tmp.write_text(text)
    tmp.chmod(0o644)
    tmp.replace(directory / PROM_NAME)


def main(argv: list[str]) -> int:
    from _deps import require_yaml

    yaml = require_yaml()
    doc = yaml.safe_load(SLOS.read_text()) or {}
    timers = TIMERS.read_text()
    found = problems(
        doc,
        household(yaml.safe_load(TARGETS.read_text())),
        parse_jobs(timers),
        job_periods(timers),
        retention_days(COMPOSE.read_text(), ENV_EXAMPLE.read_text() if ENV_EXAMPLE.exists() else ""),
    )
    if found:
        for p in found:
            print(f"slos: {p}", file=sys.stderr)
        return 1
    md = render_md(doc)
    if "--write" in argv:
        DOC.write_text(md)
        print(f"wrote {DOC.relative_to(REPO)}")
        return 0
    if "--print-prom" in argv:
        sys.stdout.write(render_prom(doc))
        return 0
    if "--write-prom" in argv:
        write_prom(render_prom(doc))
        return 0
    if not DOC.exists() or DOC.read_text() != md:
        print("slos: docs/slos.md differs from slo/slos.yaml; run scripts/check_slos.py --write", file=sys.stderr)
        return 1
    print(f"slos OK — {len(doc['slos'])} household services, every household probe has an SLO")
    return 0


def self_test() -> int:
    targets = [
        {"targets": ["https://a/"], "labels": {"name": "photos", "tier": "household", "host": "trinity"}},
        {"targets": ["https://b/"], "labels": {"name": "notes", "tier": "household", "host": "trinity"}},
        {"targets": ["https://c/"], "labels": {"name": "grafana"}},
    ]
    timers = """
SENSITIVE_JOBS=(
  "backup-sensitive  homelab-backup-sensitive    172800  backup"
  "backup-library    homelab-backup-library      172800  backup-library"
)
JOBS=(
  "converge          homelab-converge            3600    converge"
  "backup-nas        homelab-backup-nas          172800  backup-nas"
)
"""
    probes, jobs, periods = household(targets), parse_jobs(timers), job_periods(timers)
    row = {"objective": 0.995, "rto": 30, "rpo": 24, "backup": ["backup-sensitive"]}

    def doc(**over) -> dict:
        base = {"window_days": 28, "slos": {"photos": dict(row), "notes": dict(row)}}
        base.update(over)
        return base

    def bad(d: dict, fragment: str) -> bool:
        return any(fragment in p for p in problems(d, probes, jobs, periods, 30))

    def held(name: str, host: str, *backup: str) -> list[str]:
        """The problems of a file with one service, its probe on `host`."""
        one = doc(slos={name: {**row, "backup": list(backup)}})
        return problems(one, {name: host}, jobs, periods, 30)

    good = doc()
    cases = [
        ("household probes only, with their hosts", probes, {"photos": "trinity", "notes": "trinity"}),
        ("the job of the probe's own host passes", held("tv", "smaug", "backup-nas"), []),
        (
            "another host's backup job fails",
            held("tv", "smaug", "backup-sensitive"),
            ["tv: its data on smaug is held by backup-nas, not ['backup-sensitive']"],
        ),
        (
            "an extra job that does not hold it fails",
            len(held("notes", "trinity", "backup-sensitive", "backup-nas")),
            1,
        ),
        ("Immich with both its jobs passes", held("immich", "trinity", "backup-library", "backup-sensitive"), []),
        ("Immich without its library's job fails", len(held("immich", "trinity", "backup-sensitive")), 1),
        (
            "a host with no backup job fails",
            held("notes", "golem", "backup-sensitive"),
            ["notes: its probe's host 'golem' has no backup job in HOST_JOB"],
        ),
        ("a job's period is half its max age", periods["backup-library"], 86400),
        (
            "retention read from compose",
            retention_days("--storage.tsdb.retention.time=${PROMETHEUS_RETENTION:-30d}"),
            30,
        ),
        (
            "the env file's retention wins over compose's fallback",
            retention_days("retention.time=${PROMETHEUS_RETENTION:-30d}", "PROMETHEUS_RETENTION=14d\n"),
            14,
        ),
        (
            "an empty env value falls back to compose",
            retention_days("retention.time=${PROMETHEUS_RETENTION:-30d}", "PROMETHEUS_RETENTION=\n"),
            30,
        ),
        ("a retention not in days is not guessed", retention_days("", "PROMETHEUS_RETENTION=4w\n"), 0),
        (
            "a retention shorter than the window fails",
            any("longer than" in p for p in problems(doc(), probes, jobs, periods, 14)),
            True,
        ),
        (
            "an unreadable retention fails",
            any("retention" in p for p in problems(doc(), probes, jobs, periods, 0)),
            True,
        ),
        ("a good file passes", problems(good, probes, jobs, periods, 30), []),
        ("a household probe with no SLO fails", bad(doc(slos={"photos": dict(row)}), "notes is tier: household"), True),
        (
            "an SLO with no probe fails",
            bad(doc(slos={**good["slos"], "ghost": dict(row)}), "no `tier: household` probe"),
            True,
        ),
        (
            "an objective of 1 fails",
            bad(doc(slos={**good["slos"], "notes": {**row, "objective": 1.0}}), "between"),
            True,
        ),
        (
            "an objective given as a percentage fails",
            bad(doc(slos={**good["slos"], "notes": {**row, "objective": 99.5}}), "between"),
            True,
        ),
        ("a window the rules do not implement fails", bad(doc(window_days=7), "must be 28"), True),
        ("any window other than 28 days fails", bad(doc(window_days=31), "must be 28"), True),
        (
            "a non-backup job fails",
            bad(doc(slos={**good["slos"], "notes": {**row, "backup": ["converge"]}}), "not a backup job"),
            True,
        ),
        (
            "an unknown backup job fails",
            bad(doc(slos={**good["slos"], "notes": {**row, "backup": ["nope"]}}), "not a backup job"),
            True,
        ),
        (
            "an RPO shorter than the backup's period fails",
            bad(doc(slos={**good["slos"], "notes": {**row, "rpo": 1}}), "shorter than"),
            True,
        ),
        ("no backup fails", bad(doc(slos={**good["slos"], "notes": {**row, "backup": []}}), "must list"), True),
        ("a missing key fails", bad(doc(slos={**good["slos"], "notes": {"objective": 0.99}}), "exactly"), True),
        ("budget: 99.5% over 28 days is 3.4 hours", round(budget_hours(0.995, 28), 1), 3.4),
        ("prom: one objective per service", render_prom(good).count("homelab_slo_objective_ratio{"), 2),
        ("prom: the value is the ratio", 'homelab_slo_objective_ratio{name="notes"} 0.995' in render_prom(good), True),
        ("md: one row per service", render_md(good).count("\n| notes |") + render_md(good).count("\n| photos |"), 2),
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
