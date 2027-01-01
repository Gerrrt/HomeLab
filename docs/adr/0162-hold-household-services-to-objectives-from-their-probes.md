# ADR-0162: Hold household services to objectives measured from their probes

**Status:** Accepted · 2026-12

> [!NOTE]
> [ADR-0239](0239-decline-the-monthly-household-service-report.md) declines
> the monthly family service report that the Consequences below list as not
> built. The text here is left as written, per ADR-0001 and ADR-0115.

## Context

Every household service on `trinity` has a blackbox probe labelled
`tier: household`, and `SiteDown` pages when one has failed for ten minutes.
That answers "is it down?". It does not answer "is it good enough?".

- **A flaky service is invisible.** A service that fails one probe in fifteen
  never holds a failure for ten minutes, so it never pages.
- **Nothing states a target.** No document says how much failure is
  acceptable, how long a restore of a service may take, or how much data it
  may lose.

The outside gap analysis recorded in the changelog on 2026-11-30 asked for
household SLOs with RTO and RPO, burn-rate alerting, and login journeys that
prove a service works past its health endpoint.

## Decision

**`slo/slos.yaml` gives each household service an availability objective
over 28 days, an RTO and an RPO, and names the backup jobs that hold its
data. The SLI is the service's existing probe. `slo.rules.yaml` records
error ratios and the budget left. One warning alert fires when the budget
burns too fast, and nothing pages.**

- **The SLI is the probe that already exists**: the share of a service's
  `probe_success` samples that succeeded. No new exporter is added.
- **28 days, not 30.** Prometheus keeps 30 days
  (`PROMETHEUS_RETENTION`), and a window at the edge of retention reads data
  it may no longer hold. `check_slos.py` fails a window longer than the
  retention.
- **The objectives are starting values.** They are 99.5% for what the
  household would miss within the hour (passwords, home automation, photos,
  documents, the budget) and 99% for the rest. They are a household
  decision, and changing one is an edit to the file.
- **RTO and RPO are checked where they can be.** Every backup job named must
  exist in `SENSITIVE_JOBS`. An RPO shorter than that job's period fails,
  because the file must not promise fresher data than the backups keep. The
  RTO is the restore runbook's figure: half an hour for the set on a rebuilt
  host.
- **The objectives reach Prometheus the way the controls catalogue's
  evidence does**
  ([ADR-0154](0154-keep-a-controls-catalogue-joined-to-existing-evidence.md)).
  `make up` writes `homelab_slo_objective_ratio{name}` into the textfile
  collector, and generic rules join it to the probes. Adding a service
  changes no rule count.
- **One alert, at warning.** `SloErrorBudgetBurning` uses the slow pair of
  the multi-window, multi-burn-rate scheme. It fires when the budget is
  spent at six times its rate over 6 h and 30 m, or at its rate over 3 d
  and 6 h. The fast pair is left out, because `SiteDown` already pages on
  the outages it would catch.
- **Every household probe must have an SLO.** `check_slos.py` fails a
  `tier: household` probe with none, so a new service cannot arrive without
  a target.

## Alternatives considered

- **Sloth or Pyrra to generate the rules.** Declined. Both generate one rule
  set per SLO, so every new service changes the rule counts `check_docs.py`
  holds the prose to, and Pyrra adds a service. Five generic recording rules
  and one alert cover every service the file lists.
- **The fast-burn page.** Declined for the reason above: it would page
  beside `SiteDown` for the same outage.
- **A 30-day window.** Declined: retention is 30 days.

## Consequences

- **Login journeys are not part of this decision.** They need a browser on
  `prometheus`. Another session working on this repository has taken on a
  generic Playwright probe container there. Each journey will be a script in
  it, logging in to Immich, Paperless and Home Assistant and reporting
  pass/fail and latency. A journey becomes a second SLI only once that
  exists.
- **The monthly family service report is not built.** `docs/slos.md` and the
  recorded budget are what it would read.
- **A household service with no probe has no SLO.** Jellyfin, on the media
  tier, is one. Adding its probe makes `check_slos.py` ask for its target.
