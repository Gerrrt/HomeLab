- **A control is proven only by a check that passed**, from the owner's
  decisions on the 2026-12-21 audit. `collect-workflow-state.py` now also
  records each scheduled workflow's newest successful run, as
  `homelab_workflow_last_success_timestamp_seconds`, and
  `controls.rules.yaml` reads that one. Before this, a `cve-scan` that failed
  every Monday kept VUL-03 proven. The staleness alerts still read the newest
  finished run. A promtool case, CTL-09, holds a failed run to unproven.
  Also:
  - The catalogue's ids run in order within each family, and
    `check_controls.py` fails one out of order. VUL-02 is listed as retired,
    with the reason, so the gap says what it is.
  - CHG-01 claims the monitoring host and `trinity` only. `smaug`'s
    `converge-media` job is not in the tables the catalogue reads. DET-02
    claims what CI proves, the decoy's configuration and its alert rule, and
    no longer that the decoy is listening.
  - The segment proof is listed as not a control yet (ADR-0192): a manual run
    writes no evidence the catalogue can watch.
  - The Phoenix drill gets its deadline row, `phoenix-drill`, a hundred days
    (ADR-0156), and a control, REC-01. `make phoenix-drill-record` on the
    monitoring host records it once the drill's As-run row is on `main`, and
    a skipped quarter raises `ScheduledJobStale`.
  - The tech-radar review now includes the household data map's quarterly
    hand review ([`review-the-tech-radar.md`](../runbooks/review-the-tech-radar.md)).
  - The NixOS template's description no longer names the release. Four small
    findings are noted as accepted where they live: the duplicated Kali and
    Windows Packer sources, the CD ripper's unchecked patch path, and the SOC
    Alloy's unreachable hostname fallback.
