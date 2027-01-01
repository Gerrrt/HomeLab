# ADR-0208: Audit the hosts that hold keys, into Loki

**Status:** Accepted · 2026-12

> [!NOTE]
> [ADR-0241](0241-let-the-backup-jobs-read-the-age-key-without-paging.md)
> lets the scheduled backup jobs read the age key with `age` and `age-keygen`
> without paging. The text here is left as written, per ADR-0001 and ADR-0115.

## Context

Three hosts hold what a foothold in the estate would go for next.
`prometheus` holds the age key that opens the stack secrets and the jobs'
key that reaches `oracle` and the firewall. `trinity` holds the sensitive
tier's key and its backup key. `oracle` holds the `authorized_keys` that pin
both backup keys to the gate
([ADR-0204](0204-let-the-backup-keys-add-to-oracle-and-never-delete.md)).

The estate already sees logins (`SshLoginOutsideExpectedSet`), sudo failures,
new accounts, and packets the host firewall refuses
([ADR-0203](0203-fence-prometheus-with-an-nftables-table-of-its-own.md)).
It did not see what a login did once it was in. A key added to an
`authorized_keys`, a read of the age key, a sudoers line or a new unit left no
line in Loki. The monthly security review of 2026-12 recorded that gap (a
private finding).

Two ways to watch were weighed: Wazuh agents reporting to the lab's manager,
and the kernel's own audit subsystem shipped through the journal.

## Decision

Kernel audit rules on `prometheus`, `trinity` and `oracle`, written by
`scripts/install-host-audit.sh`, each tagged with a key:

| Key | Watches | Alert |
| --- | --- | --- |
| `homelab_ssh` | every `authorized_keys` and `authorized_keys2` of root and of each home, a move of their `.ssh`, and `sshd_config` with its `.d` | `HostCredentialTouched`, critical |
| `homelab_agekey` | a read of `~/.config/sops/age` by any program but sops | `HostCredentialTouched`, critical |
| `homelab_sudoers` | `/etc/sudoers` and `/etc/sudoers.d` | `HostCredentialTouched`, critical |
| `homelab_accounts` | `passwd`, `shadow`, `group`, `gshadow` | `HostPersistenceChanged`, warning |
| `homelab_persist` | `/etc/systemd/system`, cron, `/etc/ld.so.preload` | `HostPersistenceChanged`, warning |
| `homelab_audit` | `/etc/audit` and journald's configuration | `HostPersistenceChanged`, warning |

The installer generates the rules on the host, because which homes exist and
where sops lives differ per host. It installs auditd, loads the rules with
`augenrules`, and enables `systemd-journald-audit.socket`, so the kernel's
records reach the journal with `_TRANSPORT=audit`. Alloy's journal source
already ships the journal and labels its transport, so Alloy does not change.
`--check` reads a canary file and waits for that read to arrive in the
journal, which proves the path on the host. The rules and their
behaviour were tried against a kernel before they were written down: each key
fires, sops's reads do not, and a moved `.ssh` is caught.

The keys an operator also touches in ordinary work warn. The three that only a
foothold or a deliberate change by the owner touches page.

## Alternatives considered

- **Wazuh agents on the three hosts.** The manager, `odin`, sits on the lab
  segment, which is the segment the estate assumes is hostile, and a Wazuh
  manager can run commands on its agents. Enrolling the hosts that hold the
  estate's keys would give the lab a path to them. Rejected for these hosts;
  the lab keeps its own Wazuh.
- **auditd's log alone, read on the host.** Nothing would read it until
  after the fact, and whoever holds root there can edit it. The journal ships
  each record to `prometheus` within seconds.
- **A wider watch on each `.ssh`.** It would catch every file in it, and so
  every `known_hosts` update and connection-sharing socket. The two key files
  and a move of the directory cover what the alert is for.

## Consequences

- A login that adds a key, reads the age key or edits sudoers pages within a
  minute. Installing units, adding a user or re-running the installer warns.
- Root on one of these hosts can unload the rules or stop the socket. The
  rules are for a foothold short of root, which is how the review's path
  begins. There is no dead-man alert for a host whose audit lines stop.
- A user or key directory added later is not watched until the installer runs
  again. `--check` says so.
- The journal now carries every audit record, including PAM's and systemd's,
  so Loki stores more from these three hosts.
- Install steps: [`respond-to-a-security-alert.md`](../runbooks/respond-to-a-security-alert.md#install-the-audit-rules).
