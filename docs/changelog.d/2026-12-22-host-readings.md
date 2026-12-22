- **Host readings taken on 2026-12-22 replace sixteen hedges and stale
  promises** in the current-state documents and comments. No limit, threshold
  or setting changed. What the readings showed:
  - The DL360 has two power supplies, bays 1 and 2, both HPE `720478-B21`
    500 W, condition OK, redundant (`shiva`'s iLO over SNMP). PDU outlet 2 is
    its second supply, and the PDU is full.
  - `prometheus` has an Intel Core i5-3210M at 2.50 GHz.
  - On `Saruman` the thin pool `large_data` is 876.21 GiB (56.6% data, 2.0%
    metadata used), inside the volume group `large_data` of 894.22 GiB.
  - `dot-alpine` and template 907 still run Alpine Linux 3.24, built
    2026-10-09. They stay there until 907 is rebuilt from the current pin.
  - `alexander` has been switched off the containerd image store: `docker
    info` reads `overlay2`. When it was switched is not recorded.
  - `smaug`'s node exporter serves the container-state and cert-expiry
    metrics, so the cron jobs of
    [`build-the-nas.md`](../runbooks/build-the-nas.md) §6.9 and §6.10 run.
    Both sections now have their Done blocks.
  - Suricata over 24 hours: `igc0.10` 3 alerts and `igc0.20` 282, all
    `Generic Protocol Command Decode`. `2210044`'s share on Degens was not
    read, so that comparison is still open.
  - `fenrir`'s Zeek archive now begins on 2026-12-07. The capture-loss logs
    for 2026-10-04 to 2026-10-11 are gone, so ADR-0069's before-and-after
    comparison can no longer be made.
  - The `on-demand` tag on `Saruman` covers `eden`, `carbuncle`, `siren`,
    `devbox-linux`, `devbox-win` and the eight `dot-*` guests. Only `eden`
    runs the apt patch-state collector, so `PatchStateStopped`'s list stays
    `eden`.
  - The observability Prometheus's blocks were 4.0 GB, against 2.9 GB thirty
    days before. That is about 1 GB a month, which reaches the 12 GiB ceiling
    in roughly eight months.
  - Peak memory against the limit: Loki's RSS was 276 MiB over 14 days against
    1536M. `garuda`'s Alloy was 397 MiB against 1024m. Glance, now with nine
    pages, sat at 38 MiB at rest and peaked at 167 MiB against 256m.
  - The UPS's scheduled self-test ran on 2026-11-18, 2026-12-02 and
    2026-12-16, every fortnight.
  - The deployed Alloy's `loki_write_dropped_entries_total` reasons include
    `encoding_failed`, which the rule's comment did not list.
  - Ten Glance icons were used neither by a tracked file nor by `trinity`'s
    rendered config, and are deleted: `alertmanager`, `bitwarden`, `chatgpt`,
    `claude-ai`, `github`, `glance`, `loki`, `prometheus`, `reddit` and
    `youtube`.
