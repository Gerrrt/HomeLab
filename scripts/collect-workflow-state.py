#!/usr/bin/env python3
"""Record whether GitHub is still running this repository's scheduled workflows.

WHY THIS EXISTS

The workflows in WORKFLOWS below run only on a schedule. Each one's
failure is its notification: GitHub emails a failed run. A schedule that has
stopped firing sends nothing at all, and that silence looks exactly like a
quiet week. GitHub stops a public repository's schedules silently after 60
days without activity (digests.yml says so in its header), and a schedule can
also be turned off by hand and forgotten.

So this measures whether each schedule still FIRES, not whether it passes. The
newest completed scheduled run counts, whatever its conclusion. digests.yml
fails on purpose whenever it finds drift, and on 2026-11-29 it had failed four
Mondays running; a "last success" clock would page on it forever and say
nothing GitHub's own failure emails had not.

The controls catalogue (ADR-0154) asks a different question: has the
workflow's check PASSED lately? A cve-scan that fails every Monday still fires,
but it proves nothing. So the newest SUCCESSFUL scheduled run is recorded
beside it, as homelab_workflow_last_success_timestamp_seconds, and
controls.rules.yaml reads that one. It is 0 for a workflow with no successful
scheduled run, never its creation time. The staleness alerts keep reading the
newest completed run, for the reason above.

The weekly audit has a second clock: CLAUDE_CODE_OAUTH_TOKEN comes from
`claude setup-token`, which issues a token valid for one year. Nothing warned
before it lapsed, and the audit would just start failing on the Monday after.

This collector turns both into series that Prometheus can alert on, the way
run-scheduled.sh does for the timers on this host. ScheduledWorkflowStale,
ScheduledWorkflowDisabled and AuditTokenExpiringSoon in backup.rules.yaml
read them.

WHAT IT ASKS

For each workflow in WORKFLOWS, three anonymous calls to GitHub's public REST
API:
  /actions/workflows/<file>                                  its state
  /actions/workflows/<file>/runs?event=schedule&status=completed&per_page=1
                                                             its newest finished scheduled run
  /actions/workflows/<file>/runs?event=schedule&status=success&per_page=1
                                                             its newest successful scheduled run
The repository is public, so no token is needed, and the job makes three calls
per workflow, once a day, against an anonymous limit of 60 an hour. GITHUB_TOKEN is used if
set, as check-ruleset.sh uses it, and is sent as a header, never in an
argument.

A workflow that has never had a scheduled run is counted from the day the
workflow was created, not from 0. A newly added workflow is not stale before
its first scheduled run is due, but one whose schedule never fires still ages
out.

WHERE THE OUTPUT GOES

<textfile dir>/github-workflows.prom, written to a temp file in the same
directory and renamed, for the reason run-scheduled.sh gives. The file is not
named workflow-state.prom: run-scheduled.sh writes <job>.prom for the timer's
job, workflow-state, and a collector sharing that name is the #360 failure.
On any API error the script exits 1 and leaves the previous file in place,
so the wrapper records a failure and ScheduledJobStale ages it out.

THE TOKEN DATE

CLAUDE_OAUTH_TOKEN_ISSUED is the day the secret was last set. It is not a
secret. `gh secret list` shows it in its "updated" column. When you rotate the
token (`claude setup-token`, then `gh secret set CLAUDE_CODE_OAUTH_TOKEN`),
change the date here in the same PR. docs/runbooks/schedule-maintenance.md has
the steps.

Usage:
  scripts/collect-workflow-state.py              collect and write the .prom
  scripts/collect-workflow-state.py --stdout     collect and print, write nothing
  scripts/collect-workflow-state.py --self-test  run the fixtures

Environment:
  TEXTFILE_DIR   where the .prom goes (default /var/lib/node_exporter/textfile_collector)
  GITHUB_TOKEN   optional; lifts the anonymous rate limit
"""

from __future__ import annotations

import datetime as dt
import json
import os
import re
import sys
import tempfile
import urllib.error
import urllib.request
from pathlib import Path

REPO = "Gerrrt/HomeLab"
API = "https://api.github.com"
OUTPUT = "github-workflows.prom"

DAY = 86400
# Nine days for a weekly schedule, a little over the period. A slip of a few
# hours does not fire it, but a second missed week does. GitHub delays
# scheduled runs under load, sometimes by an hour or more.
WEEKLY = 9 * DAY
# Ninety-four days for the quarterly report: the longest quarter is 92 days,
# and two more let GitHub's delay pass without firing.
QUARTERLY = 94 * DAY

# Every workflow in .github/workflows that has a `schedule:` trigger must be
# listed here. The self-test reads the directory and fails if one is missing,
# so a new scheduled workflow cannot go unwatched. An entry whose file does
# not exist yet (GitHub answers 404) is skipped with a warning.
WORKFLOWS: dict[str, int] = {
    "changelog-fold.yml": WEEKLY,
    "cve-scan.yml": WEEKLY,
    "digests.yml": WEEKLY,
    "eol-watch.yml": WEEKLY,
    "mutation.yml": WEEKLY,
    "scorecard.yml": WEEKLY,
    "state-report.yml": QUARTERLY,
    "weekly-audit.yml": WEEKLY,
    "wiki-watch.yml": WEEKLY,
}

# The day CLAUDE_CODE_OAUTH_TOKEN was last set (see THE TOKEN DATE above).
# 2026-11-26 is the day the weekly audit was added (#1773).
CLAUDE_OAUTH_TOKEN_ISSUED = "2026-11-26"
TOKEN_LIFETIME_DAYS = 365

REPO_ROOT = Path(__file__).resolve().parent.parent


class ApiError(Exception):
    pass


class NotFound(ApiError):
    pass


def fetch(path: str) -> dict:
    req = urllib.request.Request(
        API + path,
        headers={
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
            "User-Agent": "homelab-collect-workflow-state",
        },
    )
    token = os.environ.get("GITHUB_TOKEN")
    if token:
        req.add_header("Authorization", f"Bearer {token}")
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            return json.load(resp)
    except urllib.error.HTTPError as exc:
        if exc.code == 404:
            raise NotFound(path) from exc
        raise ApiError(f"{path}: HTTP {exc.code}") from exc
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as exc:
        raise ApiError(f"{path}: {exc}") from exc


def parse_time(stamp: str) -> int:
    """GitHub's ISO 8601 UTC stamp ('2026-11-23T06:41:02Z') as Unix seconds."""
    return int(dt.datetime.fromisoformat(stamp).timestamp())


def token_expiry(issued: str, days: int = TOKEN_LIFETIME_DAYS) -> int:
    day = dt.date.fromisoformat(issued)
    start = dt.datetime(day.year, day.month, day.day, tzinfo=dt.UTC)
    return int((start + dt.timedelta(days=days)).timestamp())


def workflow_state(name: str, get=fetch) -> tuple[int, int, int, int] | None:
    """(active 0/1, last scheduled run Unix time, has_run 0/1, last success Unix time or 0) for one workflow.

    None if GitHub has no such workflow.
    """
    try:
        wf = get(f"/repos/{REPO}/actions/workflows/{name}")
    except NotFound:
        return None
    active = 1 if wf.get("state") == "active" else 0
    runs = (
        get(f"/repos/{REPO}/actions/workflows/{name}/runs?event=schedule&status=completed&per_page=1").get(
            "workflow_runs"
        )
        or []
    )
    if not runs:
        # No finished scheduled run yet: the creation time starts the
        # staleness clock, so a new workflow has its window to run once.
        # has_run says which it was, and with no run there is no success.
        return active, parse_time(wf["created_at"]), 0, 0
    # A failed run is still a run, but it proves nothing: the controls
    # catalogue (ADR-0154) reads only the newest successful one.
    ok = (
        get(f"/repos/{REPO}/actions/workflows/{name}/runs?event=schedule&status=success&per_page=1").get(
            "workflow_runs"
        )
        or []
    )
    return active, parse_time(runs[0]["updated_at"]), 1, parse_time(ok[0]["updated_at"]) if ok else 0


def render(states: dict[str, tuple[int, int, int, int]], ages: dict[str, int], expiry: int) -> str:
    lines = [
        "# HELP homelab_workflow_active 1 when GitHub reports the workflow's state as active.",
        "# TYPE homelab_workflow_active gauge",
    ]
    lines += [f'homelab_workflow_active{{workflow="{n}"}} {a}' for n, (a, _, _, _) in sorted(states.items())]
    lines += [
        (
            "# HELP homelab_workflow_last_run_timestamp_seconds Unix time the newest finished"
            " scheduled run, whatever its conclusion, or of the workflow's creation if it has none."
        ),
        "# TYPE homelab_workflow_last_run_timestamp_seconds gauge",
    ]
    lines += [
        f'homelab_workflow_last_run_timestamp_seconds{{workflow="{n}"}} {t}'
        for n, (_, t, _, _) in sorted(states.items())
    ]
    lines += [
        (
            "# HELP homelab_workflow_has_run 1 when the workflow has a finished scheduled run, 0 when"
            " last_run is only its creation time."
        ),
        "# TYPE homelab_workflow_has_run gauge",
    ]
    lines += [f'homelab_workflow_has_run{{workflow="{n}"}} {r}' for n, (_, _, r, _) in sorted(states.items())]
    lines += [
        (
            "# HELP homelab_workflow_last_success_timestamp_seconds Unix time of the newest successful"
            " scheduled run, or 0 if it has none. The controls catalogue reads this one."
        ),
        "# TYPE homelab_workflow_last_success_timestamp_seconds gauge",
    ]
    lines += [
        f'homelab_workflow_last_success_timestamp_seconds{{workflow="{n}"}} {s}'
        for n, (_, _, _, s) in sorted(states.items())
    ]
    lines += [
        "# HELP homelab_workflow_max_age_seconds How old the newest finished scheduled run may be.",
        "# TYPE homelab_workflow_max_age_seconds gauge",
    ]
    lines += [f'homelab_workflow_max_age_seconds{{workflow="{n}"}} {ages[n]}' for n in sorted(states)]
    lines += [
        (
            "# HELP homelab_audit_token_expiry_timestamp_seconds Unix time the weekly audit's"
            " Claude OAuth token stops working."
        ),
        "# TYPE homelab_audit_token_expiry_timestamp_seconds gauge",
        f'homelab_audit_token_expiry_timestamp_seconds{{secret="CLAUDE_CODE_OAUTH_TOKEN"}} {expiry}',
    ]
    return "\n".join(lines) + "\n"


def collect(get=fetch) -> str:
    states: dict[str, tuple[int, int, int, int]] = {}
    for name in WORKFLOWS:
        got = workflow_state(name, get)
        if got is None:
            print(f"warning: {name} is declared but GitHub has no such workflow; skipped", file=sys.stderr)
            continue
        states[name] = got
    return render(states, WORKFLOWS, token_expiry(CLAUDE_OAUTH_TOKEN_ISSUED))


def write_atomically(directory: Path, text: str) -> Path:
    target = directory / OUTPUT
    # Same directory, so the rename is atomic, and a name that does not end in
    # .prom, so the collector never parses the half-written temp.
    fd, tmp = tempfile.mkstemp(dir=directory, prefix=f".{OUTPUT}.", suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(text)
        os.chmod(tmp, 0o644)
        os.replace(tmp, target)
    except BaseException:
        Path(tmp).unlink(missing_ok=True)
        raise
    return target


SCHEDULE = re.compile(r"^\s*schedule\s*:", re.MULTILINE)


def scheduled_workflows(root: Path = REPO_ROOT) -> set[str]:
    wf_dir = root / ".github" / "workflows"
    return {p.name for p in sorted(wf_dir.glob("*.y*ml")) if SCHEDULE.search(p.read_text(encoding="utf-8"))}


def self_test() -> int:
    failed = 0

    def check(label: str, got, expected) -> None:
        nonlocal failed
        if got == expected:
            print(f"\033[0;32m  PASS\033[0m {label}")
        else:
            print(f"\033[0;31m  FAIL\033[0m {label}\n       got      {got!r}\n       expected {expected!r}")
            failed = 1

    def fake(answers: dict[str, object]):
        def get(path: str) -> dict:
            for key, value in answers.items():
                if key in path:
                    if isinstance(value, Exception):
                        raise value
                    return value  # type: ignore[return-value]
            raise NotFound(path)

        return get

    created = {"state": "active", "created_at": "2026-11-01T00:00:00Z"}
    green = {"workflow_runs": [{"updated_at": "2026-11-23T06:41:02Z"}]}
    older = {"workflow_runs": [{"updated_at": "2026-11-16T06:40:00Z"}]}
    none: dict = {"workflow_runs": []}

    got = workflow_state("a.yml", fake({"runs?": green, "workflows/a.yml": created}))
    check(
        "an active workflow whose newest run passed",
        got,
        (1, parse_time("2026-11-23T06:41:02Z"), 1, parse_time("2026-11-23T06:41:02Z")),
    )

    got = workflow_state(
        "a.yml", fake({"status=success": older, "status=completed": green, "workflows/a.yml": created})
    )
    check(
        "a failed newest run is a run, but the success is the older one",
        got,
        (1, parse_time("2026-11-23T06:41:02Z"), 1, parse_time("2026-11-16T06:40:00Z")),
    )

    got = workflow_state("a.yml", fake({"status=success": none, "status=completed": green, "workflows/a.yml": created}))
    check("a workflow that has only ever failed has no success", got[3] if got else None, 0)

    disabled = dict(created, state="disabled_inactivity")
    got = workflow_state("a.yml", fake({"runs?": green, "workflows/a.yml": disabled}))
    check("disabled_inactivity is not active", got[0] if got else None, 0)

    manual = dict(created, state="disabled_manually")
    got = workflow_state("a.yml", fake({"runs?": green, "workflows/a.yml": manual}))
    check("disabled_manually is not active", got[0] if got else None, 0)

    got = workflow_state("a.yml", fake({"runs?": none, "workflows/a.yml": created}))
    check(
        "no scheduled run yet counts from creation, says it has not run, and has no success",
        got,
        (1, parse_time("2026-11-01T00:00:00Z"), 0, 0),
    )

    got = workflow_state("gone.yml", fake({}))
    check("a workflow GitHub does not have is skipped", got, None)

    try:
        workflow_state("a.yml", fake({"workflows/a.yml": ApiError("HTTP 403")}))
        check("an API error is raised, not swallowed", "no error", "ApiError")
    except NotFound:
        check("an API error is raised, not swallowed", "NotFound", "ApiError")
    except ApiError:
        check("an API error is raised, not swallowed", "ApiError", "ApiError")

    check(
        "the token expires a year after it was set",
        token_expiry("2026-11-26"),
        int(dt.datetime(2027, 11, 26, tzinfo=dt.UTC).timestamp()),
    )
    try:
        token_expiry("2026-13-01")
        check("a malformed token date is refused", "accepted", "ValueError")
    except ValueError:
        check("a malformed token date is refused", "ValueError", "ValueError")
    check("the declared token date parses", isinstance(token_expiry(CLAUDE_OAUTH_TOKEN_ISSUED), int), True)

    text = render({"b.yml": (0, 20, 0, 0), "a.yml": (1, 10, 1, 8)}, {"a.yml": 5, "b.yml": 6}, 99)
    check(
        "last success per workflow, 0 when none",
        [ln for ln in text.splitlines() if ln.startswith("homelab_workflow_last_success")],
        [
            'homelab_workflow_last_success_timestamp_seconds{workflow="a.yml"} 8',
            'homelab_workflow_last_success_timestamp_seconds{workflow="b.yml"} 0',
        ],
    )
    check(
        "has_run per workflow",
        [ln for ln in text.splitlines() if ln.startswith("homelab_workflow_has_run")],
        ['homelab_workflow_has_run{workflow="a.yml"} 1', 'homelab_workflow_has_run{workflow="b.yml"} 0'],
    )
    check(
        "one active sample per workflow, sorted",
        [ln for ln in text.splitlines() if ln.startswith("homelab_workflow_active")],
        ['homelab_workflow_active{workflow="a.yml"} 1', 'homelab_workflow_active{workflow="b.yml"} 0'],
    )
    check("the label is workflow, never job (run-scheduled.sh says why)", "job=" in text, False)
    check(
        "the expiry sample is present",
        'homelab_audit_token_expiry_timestamp_seconds{secret="CLAUDE_CODE_OAUTH_TOKEN"} 99' in text,
        True,
    )

    with tempfile.TemporaryDirectory() as d:
        path = write_atomically(Path(d), "x 1\n")
        mode = "0o644" if os.name == "nt" else oct(path.stat().st_mode & 0o777)
        check("the file lands under its own name, 0644", (path.name, mode), (OUTPUT, "0o644"))
        check("no temp file is left behind", sorted(p.name for p in Path(d).iterdir()), [OUTPUT])

    undeclared = sorted(scheduled_workflows() - set(WORKFLOWS))
    check("every scheduled workflow in .github/workflows is declared in WORKFLOWS", undeclared, [])

    return failed


def main(argv: list[str]) -> int:
    if "--self-test" in argv:
        return self_test()
    if any(a in ("-h", "--help") for a in argv):
        print(__doc__)
        return 0
    try:
        text = collect()
    except ApiError as exc:
        print(f"error: {exc}; the previous {OUTPUT} is left as it was", file=sys.stderr)
        return 1
    if "--stdout" in argv:
        sys.stdout.write(text)
        return 0
    directory = Path(os.environ.get("TEXTFILE_DIR", "/var/lib/node_exporter/textfile_collector"))
    if not directory.is_dir():
        print(f"error: no textfile directory at {directory}", file=sys.stderr)
        return 1
    target = write_atomically(directory, text)
    print(f"-- wrote {target}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
