# ADR-0241: Let the backup jobs read the age key without paging

**Status:** Accepted · 2027-01 · amends
[ADR-0208](0208-audit-the-key-hosts-into-loki.md)

## Context

[ADR-0208](0208-audit-the-key-hosts-into-loki.md) pages on a read of the age
key by any program but sops. It did not count the backup jobs. Each one runs
`age-keygen -y` to learn its own public key, and the nightly checks decrypt
archives with `age`. So `HostCredentialTouched`, a critical, fired on routine
work, and took over the office wall on 2026-12-31 while
`homelab-verify-backups` ran.

In the seven days to 2027-01-01, Loki held these reads:

| Host | Program | Login | Reads |
| --- | --- | --- | --- |
| `prometheus` | `age`, `age-keygen` | none | 830 |
| `trinity` | `age`, `age-keygen` | none | 1,834 |
| both | anything, from a login | user 1000 | 3 |

A critical that fires on most nights hides the three reads it is for.

The audit record does not name the systemd unit, and neither does the journal
entry around it. What it does hold is the login number, `auid`. The kernel
sets it at login, `sudo` and `su` keep it, and a user without root cannot
change it. A system timer's job has none (`4294967295`).

## Decision

**`HostCredentialTouched` leaves out a read of the age key only when all of
these hold:** the key is `homelab_agekey`; the program is `/usr/bin/age` or
`/usr/bin/age-keygen`; there is no login and no terminal; the user is 1000,
the one the jobs run as; and the process is not confined by AppArmor, which a
container under Docker's default profile is.

Everything else still pages: another program with no login, `age` from any
login, and every write to an SSH key, sshd's configuration or sudoers. The
audit rules on the hosts do not change, so every read stays in Loki.

## Alternatives considered

- **Leave `age` out in the audit rules, as sops is.** Rejected. It would drop
  a read by a login too, which is the case the alert is for, and the record
  with it.
- **Silence the alert during the backup hours.** Rejected. It would hide every
  program for those hours, and a late or hand-started job would still page.
- **Match the unit's name.** Not possible: the record does not carry it.

## Consequences

- The nightly backup checks no longer page or take over the wall.
- A foothold inside a scheduled job, or one that can start a process with no
  login (root, or an unconfined container), can read the key with `age` and
  not raise this alert. The read is still in Loki.
- A scheduled job that reads the key with another program, or as another
  user, pages until this rule is changed.
