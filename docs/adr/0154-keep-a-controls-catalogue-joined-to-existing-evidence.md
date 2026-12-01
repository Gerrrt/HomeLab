# ADR-0154: Keep a controls catalogue joined to the evidence that already reports

**Status:** Accepted · 2026-12

## Context

`docs/security.md`, `SECURITY.md` and the runbooks claim many controls: the
backups are verified, the firewall matches its claims, each host runs signed
`main`, the dashboards are the repository's. Each claim has something behind
it: a timer, a scheduled workflow or a required check. But nothing ties a
claim to the thing that proves it, so "is this still true?" means reading
code. An outside gap analysis of the audit system, recorded in the changelog
on 2026-11-30, named that missing link as the most valuable thing this estate
lacks.

The parts already exist:

- `scripts/install-timers.sh` holds every scheduled job with its max age, and
  writes the ages as `homelab_job_max_age_seconds`. `scripts/run-scheduled.sh`
  writes `homelab_job_last_success_timestamp_seconds`.
- `scripts/collect-workflow-state.py` does the same for the scheduled
  workflows.
- `ScheduledJobStale`, `ScheduledJobNeverRan` and `ScheduledWorkflowStale`
  already alert on each one by name.

What is missing is the mapping, and a check that keeps it true.

## Decision

**Keep `controls/controls.yaml`: one row per claimed control, naming its
evidence, which must be a job, a scheduled workflow or a required status
check that already exists. Check it in CI in both directions, and publish it
as Prometheus series by joining it to the evidence's own metrics.**

- **The catalogue.** Each row has an id, a one-line claim, its evidence, and
  a CIS Controls v8 safeguard and NIST CSF 2.0 subcategory where the mapping
  is certain. An uncertain mapping is left empty, not guessed.
- **The check, `scripts/check_controls.py`**, run by CI and
  `scripts/validate.sh`:
  - every job, workflow or check a control names must exist in
    `install-timers.sh`, `collect-workflow-state.py` or
    `.github/rulesets/main.json`, and every proof metric must be written by
    a script under `scripts/`;
  - every job and every scheduled workflow must back a control, or sit under
    `not_a_control` with its reason. A new timer cannot land without someone
    saying what it proves.
- **The readable table, `docs/controls.md`**, is generated from the catalogue
  with `--write`. CI fails when the committed copy differs.
- **A fourth kind of evidence, a proof metric.** Some proofs are a person's
  and are per thing proved. The CA key's is per key: `gen-certs.sh` writes a
  new key's proof at 0, while `verify-ca-key-backup`'s job time would outlive
  the key it proved. Such a control names the
  `homelab_*_last_proof_timestamp_seconds` metric and declares its window,
  because the metric has no max age of its own. `KEY-01` is one.
- **The series.** `make up` on the observability stack writes one
  `homelab_control_evidence_info{control, kind, homelab_job|workflow|metric}`
  per piece of evidence into the textfile collector, and a declared window
  for each proof metric. `controls.rules.yaml` joins them to the evidence and
  records, per piece of evidence, its last proof, its window and whether it
  is inside it, and per control:
  - `homelab_control_last_proven_timestamp_seconds`, its oldest proof;
  - `homelab_control_proven`, 1 while every piece is inside its own window.

  Each piece is held to its own window. Comparing the oldest proof with the
  smallest window would fail a control whose evidence is all fresh when the
  two belong to different pieces. Evidence that has never reported counts as
  unproven and as proven at 0. A workflow counts only once it has a finished
  scheduled run (`homelab_workflow_has_run`): before that, its last-run time
  is its creation time, which starts a grace period and proves nothing.
- **Required checks** are evidence with no series. A merge proves them,
  because `main` takes nothing that failed one, and a merge has no
  timestamp to record.

## Alternatives considered

- **A writer per control, `elysian_control_last_proven_timestamp`, set by each
  prover.** Declined. Every prover already writes a timestamp under the
  repository's `homelab_` names. A second writer per job would be a second
  place for the same fact.
- **A `ControlUnproven` alert.** Declined. Each piece of evidence already has
  a staleness alert that names the job to fix. One per control would fire
  beside it for the same cause, against the estate's budget of a few
  actionable alerts a week.
- **One recording rule per control, carrying the mapping in its labels.**
  Declined. It needs no textfile, but every new control would change the
  recording-rule counts that `check_docs.py` holds the prose to, and the
  rules page would grow with the catalogue. The info series keeps it at five
  rules.
- **OSCAL.** Declined for now. It is verbose for one operator, and it can be
  exported from the YAML later if a reader wants it.
- **Agent-host collectors as evidence** (PBS task state, the Proxmox firewall,
  Wazuh posture). Left out of this version. They report to the lab's
  Prometheus or carry no `homelab_job_*` series, so the join here cannot see
  them. A later kind can read `node_textfile_mtime_seconds` where the series
  reach this Prometheus.

## Consequences

- Every scheduled job is now accounted for, with three named as not
  controls: `prune-images` is housekeeping; `recipient-state` and
  `ca-key-state` only carry a person's proof forward.
- The catalogue claims only what the evidence shows. A workflow's evidence is
  its newest completed scheduled run, whatever its conclusion, as
  `collect-workflow-state.py` reads it. "Proven" for a workflow therefore
  means "ran", not "passed".
- `homelab_control_proven` is what a wall panel or a public trust page reads.
  Neither exists yet.
- Adding a control means a row in the catalogue and `--write`. Adding a timer
  means a row there too, or a reason under `not_a_control`.
