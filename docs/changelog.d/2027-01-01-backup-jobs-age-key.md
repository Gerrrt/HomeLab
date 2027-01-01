- **The nightly backup jobs no longer raise a critical
  `HostCredentialTouched`.** They read the age key with `age` and
  `age-keygen` to check the archives, and the alert paged on any program but
  sops. On 2026-12-31 it took over the office wall while
  `homelab-verify-backups` ran. The rule now leaves out those two programs when
  no login is behind them
  ([ADR-0241](../adr/0241-let-the-backup-jobs-read-the-age-key-without-paging.md)).
  - Against the seven days of audit lines in Loki, this drops all 2,664 reads
    by the jobs and keeps the three from a login.
  - `age` from a login, any other program, and every SSH key or sudoers
    change still page.
