# ADR-0152: Give `prometheus`'s jobs a key of their own

**Status:** Accepted · 2026-11 · follows
[ADR-0150](0150-hold-the-job-key-to-a-forced-command-on-the-firewall-and-off-trinity.md),
which named this as the step it did not take

## Context

`prometheus`'s unattended jobs logged in with `robo`'s default key,
`~/.ssh/id_ed25519`. It has no passphrase, because a timer cannot type one.
It is also one of the keys on the operator's GitHub account, which is how
`robo` pushes from `prometheus`.

ADR-0150 held that key to a forced command on `morpheus` and took it off
`trinity`. Neither restriction travels with the key. `ssh-import-id gh:Gerrrt`
installs every key on the account, with no options, and that is how it first
reached `trinity`. Any host built that way later would trust it the same way.
It was also on the switch's admin user `gerrrt`, as well as on the export's
`backup` user.

Loki's record of the 30 days to 2026-11-30, plus the key lists on `smaug` and
the switch, which ship no auth log, show where the jobs log in. There are five
places, and nowhere else:

| User | Host | Job |
| --- | --- | --- |
| `root` (and `admin`, the same line) | `morpheus` | every collector there, the firewall export, `make check-firewall` |
| `swjump` | `morpheus` | the switch export's jump |
| `backup` | the switch | the switch export |
| `atropos` | `oracle` | every off-host copy, and the wiki's `pg_dump` pull |
| `frodo` | `smaug` | the NAS pull |

Converge does not use the key. It fetches `main` over `https://` by design
(`scripts/converge.sh`).

## Decision

**The jobs hold `~/.ssh/id_ed25519_jobs`.** No account has it, and it is
authorised on those five logins only, with the options each already had:
ADR-0150's gate and tunnel lines on `morpheus`, `from="10.0.99.20"` and no
forwarding on `atropos`, and `from="10.0.99.20"` on `frodo`, which the old key
there lacked.

**A tracked SSH config drop-in chooses it.** `make jobs-key`
([`scripts/install-jobs-key.sh`](../../scripts/install-jobs-key.sh)) writes
`~/.ssh/config.d/20-jobs-key.conf` for `robo`. It has one `Match user ... host
...` block per login, each with `IdentityFile` and `IdentitiesOnly yes`.
`robo`'s config includes `config.d/` first, so those logins offer the jobs'
key and only that key. The scripts are unchanged: they still run plain `ssh`.
Everything else `robo` does keeps the default key, a GitHub push included.
`make jobs-key ARGS=--check` proves three things: that the drop-in is as
committed, that each login offers the key alone, and that each login
succeeds.

**The default key comes off all five.** It stays on `prometheus` for GitHub,
and it is authorised nowhere in the estate for a job. It stays on the switch's
`gerrrt`, which is the operator's account. With `swjump` taking only the jobs'
key, there is no longer a path from `prometheus` to that login.

## Consequences

- Importing `gh:Gerrrt` on a host no longer grants it anything a job holds.
  It still grants the operator's keys, which is what that import is for, and
  why the build runbooks remove the `gh:` lines.
- Rebuilding `prometheus` makes a new jobs key, and it has to be authorised on
  all five logins before the first timer runs.
  [`restore-the-firewall.md`](../runbooks/restore-the-firewall.md) §0 says
  so, and `--check` lists what is missing.
- An interactive `ssh` from `prometheus` as one of these five users now offers
  the jobs' key. On `morpheus` that is the gate, as it already was. On the
  others it is the job's own account, which the operator had no other reason
  to use from there.
- Whether the default key stays on GitHub is still the operator's decision.
  None of the estate's hosts depends on it now.
