# Runbook: Run a game day

A game day is a fire drill for the alerts. You turn one thing off on purpose,
wait for your phone to buzz, follow the page to fix it, and write down the
times.

## Quick start: GD-03

The easiest one, and nobody in the house notices it. It takes about 20
minutes. The other scenarios work the same way, with the host and commands
from [`gamedays/catalogue.yaml`](../../gamedays/catalogue.yaml).

**Keep clear of a deploy**, which can start the container again before the page
comes. `prometheus` and `trinity` deploy themselves at two times
([`converge-the-host.md`](converge-the-host.md)):

- **Every hour, between :25 and :30.** Start between :35 and :55.
- **A few minutes after a merge**, once CI on `main` passes. Start only when
  nothing was merged in the last half hour, and merge nothing until you are
  done.

1. Log in to the monitoring host:

   ```bash
   ssh robo@10.0.99.20
   ```

   Check that no deploy is running or about to. Both lines should say
   `inactive`; if one says `activating`, wait until it does not:

   ```bash
   systemctl is-active homelab-converge.service homelab-converge-kick.service
   ```

2. Turn the prober off. This prints the time; keep it:

   ```bash
   cd ~/code/Gerrrt/HomeLab && date -u && docker compose -f stacks/observability/compose.yaml stop blackbox-exporter
   ```

3. Wait for the page, *blackbox-exporter is down*, in about six minutes. Note
   when it arrived, open the runbook it links, and do what that says.
4. If that does not get the prober back, or ten minutes pass with no page,
   turn it on yourself:

   ```bash
   cd ~/code/Gerrrt/HomeLab && docker compose -f stacks/observability/compose.yaml start blackbox-exporter && date -u
   ```

5. Wait for the *resolved* notice, up to about six minutes, and note when it
   arrived. Then [score it and record it](#5-score-it-and-record-it).

The rest of this page is the detail: the rules, the other scenarios, and how
to record a run.

## Before you start

**Target:** one scenario from `gamedays/catalogue.yaml`, on the host it
names (today `trinity`, `prometheus` or a management-segment host).

**Time:** about half an hour, most of it waiting for the page. Once a
quarter, one scenario at a time.

**You will need:** a shell on the scenario's host, the phone that receives
the estate's pages, and a clock you trust (the phone's is fine).

This is
[ADR-0200](../adr/0200-run-a-quarterly-game-day-against-the-pages-and-their-runbooks.md).
A game day breaks one thing on purpose and times what CI cannot: how long
until the page is on your phone, and how long until you, following the link
on that page, have it back. The rules:

- **One scenario, one record.** Each run is a file in
  [`docs/exercises/`](../exercises/README.md), like a restore drill.
- **No silence.** The page is the result. Silencing it, or a maintenance
  window that covers it, turns the game day into a restart.
- **Follow the page, not this file.** Step 3 says to open the runbook the
  notification links. If it links none, or the one it links does not get you
  there, that is the finding.
- **Stop at the budget.** If nothing has paged when the budget runs out, run
  the scenario's revert anyway, and then find out why.

## The scenarios

<!-- BEGIN GENERATED gamedays (make docs; edit gamedays/catalogue.yaml, not this table) -->
| Game day | Host | Breaks | Must page | Runbook on the page | Recover in |
| --- | --- | --- | --- | --- | --- |
| GD-01 | trinity | The house's DNS filter stops answering | `AdGuardNotAnswering` in 10 min | [triage-a-critical-alert.md](../../docs/runbooks/triage-a-critical-alert.md#adguardnotanswering) | 10 min |
| GD-02 | trinity | A household service's container disappears | `ContainerGone` in 20 min<br>`SiteDown` in 15 min | [triage-a-warning.md](../../docs/runbooks/triage-a-warning.md#containers)<br>[triage-a-critical-alert.md](../../docs/runbooks/triage-a-critical-alert.md#sitedown) | 25 min |
| GD-03 | prometheus | The prober dies, and every endpoint check goes blind with it | `BlackboxExporterDown` in 10 min | [triage-a-critical-alert.md](../../docs/runbooks/triage-a-critical-alert.md#blackboxexporterdown) | 10 min |
| GD-04 | oracle, or any host on the management segment | Something on the management segment touches the decoy | `DecoyTouched` in 5 min | [respond-to-a-security-alert.md](../../docs/runbooks/respond-to-a-security-alert.md#decoytouched) | 30 min |
<!-- END GENERATED gamedays -->

The catalogue has each scenario's inject, revert and impact, and a note where
the scenario is weaker than it looks. Read the impact before picking a time:
GD-01 takes the house's outside DNS away for about ten minutes.

---

## 1. Pick the scenario and the time

Pick one the household can bear now, by its `impact`. Tell anyone it
affects. Check that nothing else is firing that it would hide: a page for the
same thing already open makes the time meaningless.

Copy [`../exercises/TEMPLATE.md`](../exercises/TEMPLATE.md) to
`docs/exercises/YYYY-MM-DD-gameday-gd-NN.md` and start a record beside it,
outside the repository:

```yaml
scenario: GD-01
injected:
paged:
resolved:
```

## 2. Break it

On the scenario's host, from the repository root, run the scenario's
`inject` lines and write the UTC time into `injected` as you press enter:

```bash
date -u +%Y-%m-%dT%H:%M:%SZ
```

## 3. Wait for the page, then follow it

When the notification arrives, write its time under `paged`, one line per
expected alert:

```yaml
paged:
  AdGuardNotAnswering: 2026-12-10T14:06:30Z
```

Open the runbook the notification links and do what it says, as if you did
not know what you broke. Note where it is wrong, thin or missing: that is
the most useful part of the record. Run the scenario's `revert` when the
runbook gets you there, or when it does not and the recovery budget is
nearly gone.

## 4. Wait for the resolve

When the *resolved* notification arrives, write its time into `resolved`.
Where the scenario expects more than one alert, that is the last of them to
resolve. That closes the run.

## 5. Score it and record it

```bash
python3 scripts/gameday.py report record.yaml
```

It prints the results table, one row per expected page and one for the
recovery, each with its budget, what it took and *met* or *missed*, and exits
1 on any miss. Paste the table into the exercise file, with what the runbook
got wrong, and add the file to the index in
[`docs/exercises/README.md`](../exercises/README.md). A miss, or a runbook
that did not get you there, opens an issue, which the record links.

Then run `make docs` and commit what it changes with the record. It writes the
run into `stacks/sensitive/wall/maintenance.json`, which is how Glance knows
when the next game day is due, and `make docs-check` fails CI without it.

## Adding a scenario

A new scenario is an entry in `gamedays/catalogue.yaml` with the next free
`GD-NN`. `make docs` writes it into the table above and refuses it until its
alerts exist, each budget exceeds its rule's `for:`, and every `runbook_url`
on those alerts resolves to a file and heading here. Keep to what a person
can undo in a minute, on the monitoring and household hosts. The lab domain
has the purple-team exercises.
