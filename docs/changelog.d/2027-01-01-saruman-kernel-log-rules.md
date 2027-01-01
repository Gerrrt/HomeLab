- **Three kernel-log rules could not see `Saruman`, and now can**
  ([#2355](https://github.com/Gerrrt/HomeLab/issues/2355), finding F0996).
  `KernelOomKill`, `FilesystemRemountedReadOnly` and `DiskIoErrors` read
  `log_type=~"syslog|varlog"`. `Saruman` has no `/var/log/syslog`, so an OOM
  kill, a read-only remount or a disk error there would have raised nothing.
  - **Where its lines are**, read in Loki: the kernel's are
    `log_type="journal", transport="kernel"`, 294 in 24 hours. smartd's are in
    the journal too, but under `unit="smartmontools.service"` with the syslog
    transport, so the kernel transport alone would have missed them.
  - **The issue expected no `varlog` stream from `Saruman`, and there is one.**
    It held 25 lines in 24 hours, all from package and Proxmox logs. That is
    why `make check-loki-coverage` passed these rules: it asks whether a rule
    reaches any stream from a host, not the one with the lines. The check is
    unchanged.
  - **The rules now join both copies with `or`**, so a host that ships syslog
    and a journal is still one alert. They do not read the whole journal,
    because `logger` could then raise a critical.
  - **What it means for the past:** no line on `Saruman` in the last 30 days
    would have fired any of the three. None has been seen firing for it.
