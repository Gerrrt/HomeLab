# ADR-0149: Hold the job key to a forced command on the firewall, and off `trinity`

**Status:** Accepted · 2026-11 · supersedes, in
[ADR-0129](0129-close-the-firewalls-own-addresses-and-take-passwords-off-its-ssh.md)'s
decision that `sshd` is key-only, the reason root login stays allowed: the
jobs on `prometheus` still log in as `root`, but their key no longer gets a
shell there

## Context

The unattended jobs on `prometheus` reach other hosts with `robo`'s key. It
has no passphrase, because a timer cannot type one. On 2026-11-30 it was
authorised in two places beyond the jobs' own targets, with no options on
either line:

- **`root` on `morpheus`.** pfSense's `admin` and `root` are both uid 0 with
  home `/root`, so one `authorized_keys` serves both. Every collector, the
  nightly export and `make check-firewall` log in as `root`, and the switch
  export jumps through as `admin`
  ([ADR-0129](0129-close-the-firewalls-own-addresses-and-take-passwords-off-its-ssh.md)).
- **`rabbit` on `trinity`**, the operator, who is in `sudo`, `docker` and
  `lxd`. It came in with the keys `ssh-import-id gh:Gerrrt` installed, because
  the same public key is on the GitHub account.

The jobs need much less. Read off the scripts on 2026-11-30, everything sent
to `morpheus` is a read:

| Job | What it ran on `morpheus` |
| --- | --- |
| `make backup-firewall` | `cat /cf/conf/config.xml` |
| `make backup-switch` | a `-W 10.7.7.2:22` jump, as `admin` |
| `make gateway-state` | `pfSsh.php playback gatewaystatus`, `ping`/`ping6`, a DDNS comparison and a certificate handshake piped to `sh -s`, `upsc` |
| `make pkg-state` | `pkg version -vRL=`, `pkg info \| wc -l` |
| `make smart-state-remote` | `smartctl --json -x -d nvme /dev/nvme0` |
| `make check-firewall` | `pfctl -a '*' -sr` and `ifconfig`, then a `pfctl -T show` per table, piped to `sh -s` |

On `trinity` the jobs need nothing. `trinity`'s timers are its own, and they
push to `oracle` with a key of their own. Its journal for the fourteen days to
2026-11-30 holds 13 logins with `prometheus`'s key. Each began seconds after
the operator logged in to `prometheus` from Hicks, at no fixed time, and each
ended ten minutes later, when the connection-sharing timeout ran out. They
were people working through `prometheus`, not jobs.

## Decision

**On `morpheus`, the key runs one forced command.** `root`'s line for it is

```text
restrict,from="10.0.99.20",command="/root/bin/homelab-gate" ssh-ed25519 ...
```

[`scripts/firewall-gate.sh`](../../scripts/firewall-gate.sh), installed as
`/root/bin/homelab-gate`, reads `SSH_ORIGINAL_COMMAND` as a verb and its
arguments. It is never handed to a shell. There are twelve verbs, one per read
in the table above, plus `version`. Each argument is checked for shape: an
address, a UPS name, a disk node, a table name. A cell whose argument would
be free text is pinned instead: `cert-enddate` takes `127.0.0.1:PORT` only.
Anything else is refused with exit 126 and a line in the firewall's syslog,
which `morpheus` already ships to Loki. Stdin is never read, so `sh -s` is
gone. The two scripts that went over it, the DDNS comparison and the table
loop, are now in the gate. The DDNS name and the WAN address still never leave
the firewall. `restrict` turns off forwarding, the agent, X11 and the pty, and
the forced command also applies to `sftp` and `scp`. `admin` shares the line.
Its shell, the console menu, hands `-c` to `/bin/sh`, so the gate runs for it
as well.

The scripts send verbs: `make backup-firewall` asks for `config-xml`, and
`collect-gateway-state.sh --self-test` sources the gate for the DDNS verdict, so
the text tested is the text the firewall runs. `FW_USER` stays `root`, because
every read the gate makes needs it (`config.xml`, `smartctl`, `pfctl`).

**One key, not one per job.** A key per job would give each job its own
verb, but the jobs run as the same user on the same host. Whatever can read
one private key can read them all, so the split adds no boundary. The gate is
where the limit is.

**The switch jump has a user of its own.** `swjump` is a pfSense user with the
*User - Services: SSH tunneling* privilege only, so its shell is
`ssh_tunnel_shell`, and the key's line there is

```text
restrict,port-forwarding,permitopen="10.7.7.2:22",from="10.0.99.20" ssh-ed25519 ...
```

`SW_JUMP` defaults to `swjump@10.0.99.1`. A forward to anything but the
switch's SSH port is refused (`administratively prohibited`).

**On `trinity`, the key comes off and goes nowhere else.** No dedicated user
replaces it, because no job needs one. If a job ever does, it gets a user
outside `sudo`, `docker` and `lxd`, with `restrict,from="10.0.99.20"` and a
forced command for that job alone. Operators reach `trinity` from Hicks.
`ssh-import-id gh:Gerrrt` puts the key back, so
[`build-the-sensitive-tier-host.md`](../runbooks/build-the-sensitive-tier-host.md)
§3 removes every `gh:` line and keeps only Hicks's key and the operator's
laptop's.

**Both settings live where a restore brings them back.** pfSense rewrites
`/root/.ssh/authorized_keys` from `admin`'s *Authorized SSH Keys* in
`config.xml`, so the options, and the operator keys that were only in the file
until now, are in the configuration. `swjump` is too. The gate is not: it is a
file under `/root`, so [`restore-the-firewall.md`](../runbooks/restore-the-firewall.md)
§4 reinstalls it with `make firewall-gate`, from a Hicks workstation. Until
then the jobs fail closed: refused, not unrestricted.

## Consequences

- An arbitrary command over the key is refused on both hosts. On `morpheus`,
  `id`, `sh -s`, a pty, `sftp`, `scp`, a local forward and a `-W` all fail. On
  `trinity`, the key is refused for `rabbit` and for `root`.
- The operator's reads of the firewall that runbooks ran from `prometheus` now
  run from a Hicks workstation, as `admin`, with the operator's key.
  `make check-firewall` and the collectors still run from `prometheus`.
- A new read on the firewall is a new verb and a gate reinstall, made by
  hand from Hicks, because the key cannot replace its own gate. A collector
  merged ahead of its gate fails, and `ScheduledJobFailed` says so.
  `make firewall-gate ARGS=--check` on `prometheus` compares the installed
  gate with the checkout.
- Connection sharing on `prometheus` (`ControlPersist`) keeps a session that
  was already open when a key line changes. When the line changes, close the
  open masters too, or the old rights last up to ten minutes.
- The key is still the operator's GitHub key. Any host that imports
  `gh:Gerrrt` trusts it again with no options. Giving the jobs a key of their
  own, or taking this one off GitHub, would end that, and this ADR does
  neither.
