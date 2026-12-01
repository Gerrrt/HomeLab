# ADR-0158: Read every documented release line against its end of life, weekly

**Status:** Accepted · 2026-12

## Context

`docs/network.md` records each host's OS or firmware release line, and
`scripts/check_versions.py` proves on the monitoring host that the line is
what the host runs. Nothing asks whether that line is still supported.
Proxmox VE 8 and Proxmox Backup Server 3 both left support on 2026-08-31.
`Saruman` and `golem` were already on 9 and 4, but nothing in this repository
would have said so for a host still on the old line. CIS Controls v8
safeguard 2.2 asks that authorized software be currently supported.

The outside gap analysis recorded in the changelog on 2026-11-30 listed an
end-of-life check under asset inventory. A separate session working on this
repository the same night named the gaps it had found: the iLO frozen at
2.82, and no check on RouterOS or the UPS card's firmware.

endoflife.date publishes lifecycles as JSON for most of what the estate
runs: Ubuntu, Debian, Fedora, Alpine, NixOS, Proxmox VE and Backup Server,
TrueNAS, Windows Server, and Apple's and Google's device OSes. It does not
track pfSense.

## Decision

**A weekly workflow, `eol-watch.yml`, runs `scripts/eol_watch.py`. The
script reads the OS column of every host table in `network.md`, maps each
value it can to an endoflife.date product and cycle, and reads the
lifecycle. One issue (`security`, `infra`) lists every line past its end of
life or within 180 days of it. The issue is rewritten each week and closed
when nothing is due.**

- **The source is the document, not the hosts.** `check_versions.py`
  already holds the document to the hosts, so reading the document from CI
  covers both, and needs no route into the house.
- **Four outcomes.**
  - *Past* and *soon* go in the issue.
  - *Unknown* is a mapping that names a cycle endoflife.date does not have.
    It goes in the run's summary only, because it is the script's defect,
    not the estate's.
  - *Not tracked* is listed so that the gap stays visible: pfSense's
    FreeBSD, the iLO, eero and the TV OSes, the rolling distributions, and
    Windows 11 rows that record no feature release.
- **RouterOS is not tracked yet.** The table records `RouterOS 7`, and
  endoflife.date's cycles are minor releases (`7.25`). Checking it needs
  the running minor, which the table deliberately does not hold.
- **The shape is `wiki-watch.yml`'s.** It runs off-host, uses no secret but
  the run's own token, and the issue is the notification. Failing to read
  endoflife.date fails the run. `collect-workflow-state.py` watches the
  schedule, and the controls catalogue
  ([ADR-0154](0154-keep-a-controls-catalogue-joined-to-existing-evidence.md))
  lists it as `INV-03`.

## Alternatives considered

- **A timer on `prometheus`, reading the running versions.** Declined. It
  needs endoflife.date reachable from the monitoring host, and adds a second
  copy of what `check_versions.py` already proves.
- **Recording support dates by hand in `hardware.md`.** Declined for
  everything endoflife.date covers, because a date copied by hand is a date
  that goes stale. It remains the only option for firmware, which is not
  decided here.
- **An issue for each line.** Declined. One issue, rewritten weekly, is the
  convention `wiki-watch.yml` and `cve-scan.yml` set. A dozen issues would be
  a dozen notifications for one finding.

## Consequences

- The first run may find a mapping with no cycle. The product names were
  read from endoflife.date on 2026-11-30, but the cycle names for Android
  and Apple's OSes were not confirmed. An *unknown* in the summary is that,
  and is fixed in `MAPPING`.
- Firmware with no public lifecycle stays unchecked: the iLO, the UPS card,
  the switch's RouterOS minor and the eeros. That is the next piece of the
  inventory, and is not started.
- A sixth scheduled workflow means the 60-day inactivity rule applies to
  one more schedule. `ScheduledWorkflowStale` covers it.
