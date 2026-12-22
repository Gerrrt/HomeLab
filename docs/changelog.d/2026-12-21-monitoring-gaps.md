- **Monitoring gaps from the 2026-12-21 audit are closed or written down.**
  - **New warning alerts:** `PiThrottleStateStale`, `WifiSignalStateStale`
    and `PveVersionStateStale`, for agent collectors that
    [`systemd/README.md`](../../systemd/README.md) said were watched and were
    not. Also `BackupRetentionStale`, `PfHygieneStateStale`,
    `MediaContainerGone` (a media container removed rather than stopped) and,
    in the lab, `LabWindowsLicenceClockStale`. `collect-range-state.sh` now
    dies on an unreadable `sshd -T` or sysctl, so `RangeStateStale` sees it.
  - **Tests that prove something:** firing cases for `RebootRequired` and
    `UpsSelfTestScheduleOff`'s unknown arm; quiet cases inside `for:`; the
    WAN's transmit half; `DeployBehind`'s `== 1`; an `InternetUploadSlow` quiet
    case that only the threshold keeps quiet.
  - **New checks in CI:** `check_alert_channels.py` fails a mute rule that names
    a missing alert or matches on a label one side lacks.
    `snmp-targets.sh --check` compares `snmp.yaml`'s modules with
    `generator.yaml` offline. `test_loki_rules.py` enforces `isolated_by`, and
    `check_rule_tests.py` refuses an `ALLOWED` entry for an unknown stack.
  - **Gaps stated, not alerted:** the login journeys (deferred by
    [ADR-0163](../adr/0163-prove-household-logins-with-a-browser-probe.md)), the lab's socket proxies, soc's
    Caddy, BloodHound's database and the media servers' own health, each in its
    stack README; the iLO's fan, memory and thermal conditions in
    `network.rules.yaml`'s not-alerted note.
  - Dashboards' alert tables gain the labels that kept distinct alerts apart,
    and the security table lists `LabAttemptedLateralMovement` and
    `RangeSubnetLeaked`.
