- **Sysmon 15.31 comes back after a reboot on all six lab guests.** `titan`,
  `siren`, `ramuh`, `leviathan` and `bahamut` were rebooted on 2026-12-25, the
  domain controllers last and one at a time. This finishes what
  [`2026-12-24-sysmon-15-31-rollout.md`](2026-12-24-sysmon-15-31-rollout.md)
  listed as not tried; `carbuncle` rebooted during the trial.
  - **On each guest** the service started by itself 22 to 43 seconds after boot,
    its driver was loaded, it had not crashed, and its alerts reached `odin`.
  - **Events lost at boot** (#2426) were logged on `siren` only, about as many as
    on 15.22. That matches `carbuncle`, the other Windows 11 guest. The four
    Windows Server guests have no such loss anywhere in their Sysmon logs, which
    go back to 2026-12-09, on either version.
  - **The domain controllers** came back with every directory service running,
    and replicated in both directions without failures.
  - **`verify.yml`** passes on `titan` and `leviathan`. `siren`, `ramuh` and
    `bahamut` fail only LAPS and managed service account checks (#2412).
  - **Not covered:** a long run after the reboot. These five were watched for
    minutes to two hours, against twelve hours for `carbuncle`.
  - **The last copy of 15.22** is still on `phoenix`. Nothing waits on it now;
    it stays until the owner decides to delete it.
