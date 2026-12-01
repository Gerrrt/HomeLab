# ADR-0156: Time a repository-only rebuild of the lab domain each quarter

**Status:** Accepted · 2026-12

## Context

The claim this repository makes most often is that it *is* the lab:
OpenTofu, Packer and Ansible here rebuild what runs there. The rebuild was
proven once, for #448, when the six lab-domain guests were destroyed and
made again from the templates and `ansible/lab-domain.yml`
([`build-the-lab-domain.md`, *Rebuild from the pipeline*](../runbooks/build-the-lab-domain.md#rebuild-from-the-pipeline)).
That proved it on a date. Every role, template and provider change since
then is unproven against it. Nothing records how long a rebuild takes, so
there is no recovery time to hold the next one to.

The outside gap analysis recorded in the changelog on 2026-11-30 called
this the "Phoenix drill": rebuild a slice of the lab from the repository
alone, quarterly, and time it against a declared RTO.

## Decision

**Once a quarter, and after any change the rebuild depends on, rebuild the
six lab-domain guests by following the rebuild page as it stands on
`main`. Time each phase with `scripts/phoenix-drill.sh`, and record the run
in `docs/runbooks/run-the-phoenix-drill.md`. The first run's total, rounded
up to the hour, becomes the RTO, and every later run is met or missed
against it.**

- **Scope: the lab domain only.** It is the one tier whose rebuild is already
  written end to end, and the one whose loss costs the house nothing. The
  household tiers have restore runbooks, which are a different proof.
- **A run counts only if the repository was the procedure.** A step done by
  hand is a finding and an issue, and the run is *missed* until a later run
  needs none.
- **The stopwatch changes nothing in the lab.** It records when each phase
  ended, on `phoenix`, and prints the record. Measured, not remembered.
- **The RTO is measured, not chosen.** A number picked before any timed run
  would be a guess. The first run sets it, and the runbook's **Time:** line
  states it from then on.

## Alternatives considered

- **A nightly rebuild under nested virtualisation, in CI or on a spare
  host.** Declined. The six are Windows guests with evaluation licences and
  bought activations; the rebuild page says why a clone loses the latter.
  The hardware and the licence clock cost more than a quarterly run.
- **Molecule or ansible-test per role.** Declined for this purpose. They
  test a role in a container, and these roles target Windows. The drill
  tests all of them, for real, together.
- **A scheduled job and a metric now, in the controls catalogue
  ([ADR-0154](0154-keep-a-controls-catalogue-joined-to-existing-evidence.md)).**
  Deferred to the first run. A `JOBS` deadline row with no run behind it
  would fire `ScheduledJobNeverRan` from the day it deployed. Once a run
  exists, a deadline row like `offsite-copy`'s and a catalogue control can
  follow it.
- **A wider first scope** (the SOC, the sensor, `golem`). Declined for the
  first drills. One tier proven is worth more than four attempted.

## Consequences

- The rebuild page becomes something that is run, not only read. A drift
  between it and `tofu/` or `ansible/` shows up within a quarter.
- Each drill costs about half a day and the lab domain is down while it
  runs. Exercises are not scheduled across it.
- Until the first run there is no RTO. The runbook says so, rather than
  stating a number nothing has measured.
