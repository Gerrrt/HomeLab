- **The segmentation proof now sweeps two more ports per canary, so its runs
  from Skids, Degens, CasaBonita and ImaginationLAN raise their
  `*AttemptedLateralMovement` alert.** A segment in `segment-proof.json`
  names its `lateral_alert`, and a run from it tries every other segment's
  canary on TCP 7 and 9 as well: eighteen blocked attempts against each
  rule's ten. The sweep is not judged, and `assert` names the alert each run
  should have raised. `--check` reads each alert's threshold from
  `security.rules.yaml` and refuses a declaration that would not clear it
  with a canary to spare, and a rule test replays a swept Skids run
  ([ADR-0196](../adr/0196-sweep-two-ports-per-canary-so-the-segment-proof-trips-its-alert.md)).
  Refs [#2157](https://github.com/Gerrrt/HomeLab/issues/2157), which closes
  with the re-run's record.
- **Corrects the 2026-12-07 entry on the first segmentation proof.** It said
  all four rules leave out the firewall's own addresses. Lab, Guest and Media
  do; the IoT rule does not, so the Skids run's attempts at the firewall's
  other addresses on ssh, http and https would have counted, and they did
  not. They appear to leave no line: the *Block SSH*, *Block HTTP* and *Block
  HTTPS to pfSense* rows seem not to log. That is inferred from the run, not
  read from Loki.
