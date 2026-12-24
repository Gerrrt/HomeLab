- **All six lab guests run Sysmon 15.31.** `titan`, `siren`, `ramuh`,
  `leviathan` and `bahamut` followed `carbuncle` on 2026-12-24, by
  `--tags sysmon`, the domain controllers last and one at a time. This finishes
  what [`2026-12-23-sysmon-15-31-trial.md`](2026-12-23-sysmon-15-31-trial.md)
  left open, Windows Server included.
  - **On each guest** the service, its driver and the Wazuh agent are running,
    the vendored config's hash is unchanged, the existing Sysmon log survived,
    and a second run changed nothing. Sysmon was off for two to four
    seconds on the four guests where the gap was read; `siren`'s was not.
  - **`odin` still receives Sysmon alerts from all six.**
  - **The domain controllers** kept every directory service running and
    replicate with no failures.
  - **`verify.yml`** passes on `titan` and `leviathan`. The other four fail only
    LAPS and managed service account checks, which wait for those roles to be
    applied (#2412).
  - **Not tried:** a reboot on 15.31 for any guest but `carbuncle`. Sysmon loses
    events at boot on both versions (#2426). The last copy of 15.22 stays on
    `phoenix` until the other five have rebooted cleanly.
