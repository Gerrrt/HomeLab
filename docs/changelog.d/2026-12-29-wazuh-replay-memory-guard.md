- **The Wazuh 5.0 replay skips on a host without the memory for it.** At 05:38
  UTC on 2026-12-30 `prometheus`, which has 7.1 GiB, ran out of memory and the
  kernel killed a `java` holding 3 GB. That fits the replay's throwaway
  indexer, though which run it was is not confirmed.
  - `check_wazuh5_replay.sh` now needs 5632 MiB available: the indexer's 3584
    and 2048 for the rest. `check_detection_config.sh --self-test` boots two at
    once and asks for both together, 9216 MiB. Short of that each prints SKIP
    with the numbers.
  - `check_detection_config.sh` dropped the replay's SKIP lines, so a skipped
    replay read as a pass even in CI. It now counts them, and CI fails on one.
