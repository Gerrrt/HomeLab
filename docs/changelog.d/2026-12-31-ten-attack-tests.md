- **All ten attack tests were caught on Wazuh 5.0.** The
  [2026-12-31 run](../exercises/2026-12-31-atomics.md) is the first since
  `odin` moved to 5.0, and the first of the three tests on `titan` and
  `bahamut`. Every expected rule fired, in 0.8 to 9.6 seconds, and the watch
  room can play the run back.
  - `scripts/assert_atomics.py` had called two of the ten missed. A finding from
    a stock Sysmon rule names its integration as `windows`, not
    `windows-sysmon`, so the script now matches a stock rule by its id.
