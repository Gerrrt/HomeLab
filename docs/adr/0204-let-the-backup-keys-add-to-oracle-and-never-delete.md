# ADR-0204: Let the backup keys add to `oracle`, and never delete

**Status:** Accepted · 2026-12

## Context

`oracle` holds the estate's off-host copies: the firewall's and the switch's
exports, `prometheus`'s volume sets and the NAS's, and `trinity`'s sensitive
sets and Immich's library ([ADR-0015](0015-give-oracle-the-off-host-jobs.md),
[ADR-0064](0064-copy-immichs-library-to-oracle-until-the-off-estate-copy-exists.md)).
Two keys push them, both logging in as `atropos`: the jobs' key on
`prometheus` ([ADR-0152](0152-give-prometheuss-jobs-a-key-of-their-own.md)),
which also pulls the wiki's nightly `pg_dump`, and `trinity`'s backup key.

Each key was limited by `from=` and nothing else. The copies ran shell
commands there (`ls`, `mkdir`, `cat`, `mv`, `sha256sum`), retention ran
`rm -rf` there, and the wiki pull ran `docker exec`. So `command=` could not
pin either key, and `stacks/wiki/README.md` said so. The consequence was
recorded by the monthly security review of 2026-12 (a private finding, 4 of
6): whoever holds `prometheus` or `trinity` holds a key that can delete every
off-host copy, and, through `docker exec` as a member of the `docker` group,
can be root on `oracle`. A backup the attacker can delete is not a backup
against that attacker. The offsite drive
([ADR-0048](0048-carry-the-estates-backup-sets-with-the-second-recipient.md)) limits
the damage, but it is weekly and goes out of the house.

`morpheus` already has the shape that fixes this:
[ADR-0150](0150-hold-the-job-key-to-a-forced-command-on-the-firewall-and-off-trinity.md)
pinned `prometheus`'s root key there to `homelab-gate`, a forced command that
takes a verb and refuses anything else.

## Decision

**A forced command on `oracle`, `homelab-backup-gate`
(`scripts/backup-gate.sh`), is all either backup key can run.** It takes a
verb and arguments, never a shell command:

- `list`, `manifests`, `sha256` and `get` read.
- `mkdir` and `df` make an area or a set's directory.
- `put` writes stdin to a name that does not exist yet. A finished export is
  never overwritten. A set's archives may be resent while the set is open,
  because a copy that died resends them, but once its `MANIFEST` lands the set
  is sealed and nothing in it changes.
- `wiki-ready`, `wiki-counts` and `wiki-dump` run the three fixed commands the
  wiki backup needs in the `wiki-db` container, for `prometheus`'s key only.
- **Nothing deletes.**

Each key has a profile, named in its `authorized_keys` line and not by the
client, that says which areas it reaches: `prometheus` the firewall, switch,
NAS and its own volume sets; `trinity` its sensitive sets and the library.
Names are checked against the shapes the scripts write, a stamp may not be
more than a day ahead of `oracle`'s clock, and any character outside
letters, digits and `. _ / -` is refused before the request is split. Every
request is logged to `oracle`'s journal, and a refusal fires a new Loki rule,
`BackupGateRefusedRequest`.

**Retention moves to `oracle`'s own timer**, `homelab-backup-retention`,
which runs `homelab-backup-gate --retention` as root through
`run-scheduled.sh`. It ages each copy by the time `oracle` wrote it, which no
client can set: a complete one goes when it is older than its area's days and
at least its area's count of complete ones are newer. So a flood of new sets
deletes nothing young, and if the pushes stop the newest are never deleted.
A set or `.part` that died part way goes after two days. The days and counts
are the clients' own (30 exports, 7 sets, 14 days of library).

**The clients send the same verbs whether or not the key is pinned.** Each
request is `homelab-backup-gate VERB ARGS`. A pinned key's sshd runs the gate
and it drops the leading name. An unpinned key's shell runs the same command.
So the merge, the install of the gate and the pin are three steps that need
not happen in the same minute. Only the install must come first.

Operator work on `oracle` that used `prometheus`'s key moves to the Mac: the
Alloy agent's deploy, with its tokens from the password manager, and the
wiki's TLS files, piped through the Mac's sessions.

## Alternatives considered

- **`rrsync` or `rsync --append` behind a forced command.** It needs rsync on
  both ends of every client, gives no way to seal a set, and leaves the wiki
  pull without a home.
- **A second user on `oracle` for the pushes.** It separates the backups from
  the wiki checkout and the `docker` group, which is worth having, but a
  separate user with a shell can still delete what it owns. The gate is the
  part that removes the delete. A second user can come later without
  changing the clients.
- **Make the backups immutable with `chattr +i`.** It needs root to set and to
  clear, so retention would need a privileged helper anyway, and it does
  nothing about the `docker` group.
- **Keep retention on the clients, with a verb that deletes only past
  `KEEP`.** The client decides which sets are "past `KEEP`" by what it lists,
  and an attacker writes sets until the good ones are. Age by `oracle`'s own
  mtimes is the property that cannot be pushed around.

## Consequences

- A compromised `prometheus` or `trinity` can add copies on `oracle`, read
  ciphertext it already holds the key to, and run the three wiki-dump
  commands. It cannot delete or change a finished copy, reach the other
  host's area, run a shell, or run any other `docker` command.
- What it can still do: fill the disk with new sets until real pushes fail
  (`ScheduledJobFailed` fires on the next night's copy), and, if it keeps the
  real pushes failing for longer than an area's days, let retention age out
  the good copies the flood has outnumbered. The second takes a week of
  failed backup alerts.
- The backup scripts lose their far-side retention. `prune_offhost` now says
  where the work went and returns. `--list` shows what `oracle` holds, and no
  longer marks what the far side would prune.
- Two installs by hand on `oracle`, in
  [`stacks/wiki/README.md`](../../stacks/wiki/README.md#pin-the-backup-keys-to-the-gate-once):
  `scripts/install-backup-gate.sh`, the two `authorized_keys` lines, and the
  retention timer through `install-agent-collectors.sh`. `--check` proves the
  installed gate is the repository's and that each key is pinned.
- Restores read through the gate's `list` and `get`, which work from any key
  on `atropos`. The restore runbooks say so.
- The Wazuh enrolment the same finding asked for, so that the hosts on VLAN 99
  are watched from inside, is not part of this decision.
