- **Dated history left `security.md`, which went from 2,125 lines to 799.** It
  now says what is true and what is accepted, and its counts of alert rules and
  root services are written by `make docs`. The check for whether GitHub has
  collected the purged commits moved to `purge-git-history.md`. The readings below
  were in none of the other records, so they are kept here:
  - **The session transcripts found 2026-09-21** were three files
    under `~/.claude/projects`, one of them from an unrelated project and older
    than that date. All were redacted in place and set to mode 600.
  - **Alloy's and the stack's swap:** peak `container_memory_swap` over the
    fourteen days that sized the limits was 70 MiB for Prometheus, 17 for Alloy,
    12 for Loki and under 5 for the rest. Each default service now has
    `memory.swap.max = 0`.
  - **Loki's growth:** about 0.012 MB/s of logs. `loki-data` was 461 MB on
    2026-08-31 and 549 MB on 2026-09-04, against 53 GiB free. Even an
    `ingestion_rate_mb` of 0.5 would fill 59 GiB in a day and a half.
    Prometheus's ceiling is `--storage.tsdb.retention.size=12GB`.
  - **The UPS before its battery**, until 2026-08-28: `upsAlarmsPresent = 0` with
    no pack fitted, and the one honest signal was `upsTestResultsSummary = 4`
    (aborted). It went to `1` (donePass) once a pack was in. UPS metrics older
    than that date are the card's inventions, not measurements.
  - **The WAN's IPv6 gateway** read status 1 and 14 ms on 2026-09-30, on the
    first collection after its monitor address was changed.
  - **The tunnel check on `phoenix`**, 2026-11-26: an `ssh -L` from a workstation
    was refused as administratively prohibited.
  - **Wazuh on Debian:** `cis_debian12` and `cis_debian13` have known false fails
    (wazuh/wazuh#37766). No agent runs Debian yet, and the first will need a
    suppression list.
  - **The wall's commute** is
    `stacks/sensitive/home-assistant/packages/wall_commute.yaml`.
  - **The history purge** was the rewrite `021d2b6` of 2026-08-19. The pull
    requests that still hold the old commits are 1-8, 13-21 and 23-32. The lab
    guests' MACs left `tofu/guests.tf` on 2026-11-11 (#1420), and history still
    holds them.
