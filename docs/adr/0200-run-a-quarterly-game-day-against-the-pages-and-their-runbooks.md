# ADR-0200: Run a quarterly game day against the pages and their runbooks

**Status:** Accepted · 2026-12

## Context

The 2026-11-30 audit plan has a Q4 item, *Game days*: break something on
purpose and see whether the estate notices and the operator recovers
([#2169](https://github.com/Gerrrt/HomeLab/issues/2169)).

Much of that is already proven, by machines:

- **The rules fire.** Every Prometheus and Loki rule has a unit test in CI,
  and the Wazuh rules a replay case (ADR-0155, ADR-0189).
- **The lab's detections work.** The purple-team exercises in
  `docs/exercises/` run real attacks on the lab domain and score what the SOC
  raised (ADR-0189, ADR-0192).
- **Restores work.** The monthly drill restores the newest backup set into
  scratch volumes (ADR-0176).

What nothing proves is the human half. A rule that fires in CI says nothing
about whether the page reaches a phone today, whether its `runbook_url`
still names a heading that exists, or whether the runbook gets a tired
person from the page to a fix. One of those gaps is visible from the files
alone: `ContainerGone`, which pages when a container disappears from any of
the estate's Docker hosts, carries no `runbook_url` at all.
`forward-dns-to-adguard.md` already contains one game day, as its step 4
("Stop AdGuard on purpose, and time the page"), with no record of when it
last ran.

## Decision

**A catalogue of game days, `gamedays/catalogue.yaml`, names the faults,
the pages each must produce and a budget in minutes; one is run by hand
each quarter, timed from the phone, and recorded as an exercise.**

- **Four scenarios to start**, each undone in a minute and none on the lab
  domain: AdGuard stops (GD-01), a household container disappears (GD-02),
  the blackbox prober stops (GD-03), and something touches the decoy (GD-04).
- **Two budgets per scenario.** Minutes from the inject until each expected
  alert is on the phone, and minutes from the page until the alert resolves.
  The times are a person's, from the phone and a clock, because the question
  is when a human was told.
- **The catalogue is held to the rules in CI.** `scripts/gameday.py` fails a
  scenario whose alert is in no rules file, whose budget does not exceed the
  rule's `for:` (a page cannot beat it), or whose alert's `runbook_url` names
  a file or heading that does not exist. It runs through `make docs`, which
  writes the scenario table into `docs/runbooks/run-a-game-day.md`, so
  `make docs-check` in CI is the gate and no workflow changes.
- **An alert with no `runbook_url` is shown, not failed.** The table prints
  "none: a gap". Failing it would block the catalogue on the very finding
  the first game day exists to record.
- **Records are exercises.** Each run is a file in `docs/exercises/`, with
  the table `gameday.py report` prints from the timed record. A miss, or a
  runbook that did not get the responder there, opens an issue.
- **No silence.** A silence or maintenance window over the page turns the
  game day into a restart.

## Alternatives

- **Inject faults automatically on a schedule** (a chaos tool). A page at a
  random hour in a house is an outage someone else lives with, and an
  automated injector on the household host is one more thing with the power
  to stop services. The value here is the human response, which needs the
  human there.
- **Read the page times from Alertmanager.** Alertmanager keeps no history
  of what it sent, and its notification log is not an API. Prometheus's
  `ALERTS` series says when a rule fired, which CI already covers, not when
  the phone buzzed.
- **Fold it into the purple-team exercises.** Those run on the lab domain
  against the SOC; these run on the monitoring and household hosts against
  the paging path. Different hosts, different risk, the same record format.

## Consequences

- The first run is the owner's, on the lab, after the Phoenix drill. Until
  then the catalogue is a plan whose numbers are checked, not a proof.
- GD-01 takes the house's outside DNS away for about ten minutes, by design:
  since ADR-0055 there is no fallback. Its impact says so, and the runbook
  says to pick the time by it.
- Adding a rule's `runbook_url` that points nowhere now fails `make docs`
  if a game day expects that alert, which is a narrow new check; widening it
  to every rule is a separate decision.
