- **Kernel audit rules on `prometheus`, `trinity` and `oracle`, alerting from
  Loki** ([ADR-0208](../adr/0208-audit-the-key-hosts-into-loki.md)).
  `scripts/install-host-audit.sh` installs auditd and rules for SSH keys and
  sshd's configuration, the age key, sudoers, accounts, units, cron and the
  audit configuration, and opens journald's audit socket so the records reach
  Loki. `HostCredentialTouched` pages and `HostPersistenceChanged` warns. Each
  host is installed by hand. Refs Gerrrt/Lemmiwinks#429.
