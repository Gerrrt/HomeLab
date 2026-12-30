- **The Wazuh 5.0 replay prints the indexer's log when it cannot run.** On
  2026-12-29 `main`'s CI failed with "the engine never loaded the test space"
  on a ruleset and image that had passed three times that day. The throwaway
  indexer was removed with its log, so the cause is not known.
  `check_wazuh5_replay.sh` now prints whether the container was OOM-killed, the
  Content Manager's lines, warnings and errors, and the engine's own log, and
  `check_detection_config.sh` no longer cuts that to 20 lines. There is no
  retry: a second failure should be read, not hidden.
