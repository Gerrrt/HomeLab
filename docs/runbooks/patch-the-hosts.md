# Runbook: Put a host on its patch ring

Each Debian-family host in the estate, other than those *left out, on
purpose* below, takes its security updates unattended, on a schedule set by
its **ring**
([ADR-0160](../adr/0160-patch-the-estates-linux-hosts-on-three-rings.md)). `scripts/configure-patching.sh`
writes that schedule. This page says which host is on which ring, how to put
one there, and what stays manual.

## Read this part first

- **This page sets how a host keeps up. The alerts say when it has not.**
  On a host with a ring, `SecurityUpdatesMissed` fires when a run left a
  security update uninstalled, and `PatchRingRunOverdue` when no run has
  finished in the ring's period plus a day. On a host with no ring,
  `SecurityUpdatesPending` fires after a week of pending security updates.
  `RebootRequired` fires after three days of a needed reboot.
- **Security updates only.** The origins are `-security` (Ubuntu and Debian),
  plus Ubuntu Pro's ESM pockets where a host has Pro attached. The packaged
  origin lists are cleared first (`#clear`), because apt appends to them and
  Debian's default allows point releases too. Everything else waits for a
  person.
- **Docker is never upgraded unattended.** An engine upgrade restarts every
  container on the host. `docker-ce`, `docker-ce-cli`, `containerd.io` and
  `docker-compose-plugin` are on unattended-upgrades' blacklist, not held, so
  `sudo apt upgrade` in the monthly window still takes them.
- **Each run refreshes the package lists first** (`apt-get update`). The
  packaged refresh runs at a random time, and a ring run on old lists finds
  nothing and waits for its next slot. A failed or slow refresh (ten minutes)
  does not stop the run: it goes ahead on the old lists, and the journal of
  `apt-daily-upgrade.service` says so.
- **`needrestart` restarts services without asking, but never `dockerd` or
  `containerd`.**
- **Each run records what it left behind.** After a run finishes,
  `/usr/local/sbin/homelab-ring-record` writes `/var/lib/homelab/patch-ring.state`:
  the ring, its period, the time, and each security update still upgradable.
  The patch-state collector turns it into the two ring alerts above. A weekly
  ring always has some security updates pending, published since its last
  run, so "pending for a week" cannot be the test there (alexander,
  2026-12-12).

## The rings

| Ring | Hosts | Updates | Reboots itself |
| --- | --- | --- | --- |
| 0, canaries | `odin`, `phoenix` | daily 03:30 | yes, at 04:00 if one is needed |
| 1 | `prometheus`, `oracle`, `fenrir`, `eden`, `golem`, `alexander`, `fimbulwinter` | Thursday 03:30 | yes, at 04:15 if one is needed |
| 2, family-critical | `trinity` | Sunday 04:00 | **no**: `RebootRequired` says when, and a person picks the window |

Each time is the host's own zone. `trinity` keeps the house's
(`America/Los_Angeles`,
[ADR-0167](../adr/0167-keep-trinity-on-house-time.md)), so ring 2 runs at
04:00 house time on Sunday, while the household sleeps: 12:00 UTC in winter.
`golem` is on house time too, so its ring 1 run is Thursday 03:30 Pacific,
11:30 UTC in winter, with its reboot at 04:15 Pacific. That lands after the
backup window it receives, and it is left that way on purpose.
On a UTC host, ring 0 and ring 1's 03:30 is the evening before in the house.

These are staggered windows, not a gate: the canaries usually meet an update
first, but nothing holds ring 1 until they have run it for a set time. An
update published on a Wednesday night reaches both on Thursday morning. The table
lives in `HOST_RING` in the script, and a host that is not in it is refused
until it is added (or `--ring` is passed).

**Left out, on purpose:**

- **`Saruman` (Proxmox VE).** The script refuses a Proxmox host. A bad
  hypervisor update takes every guest down with it, so it is updated by hand
  after a backup, in [`schedule-maintenance.md`](schedule-maintenance.md)'s
  window.
- **`morpheus` (pfSense), `neo` (RouterOS), `smaug` (TrueNAS), the iLO and the
  UPS card.** Each one has its own vendor update path, and none of them runs
  apt.
- **`heimdall`.** [`build-heimdall.md`](build-heimdall.md) §2 sets its own
  daily schedule and 04:30 reboot, and `DisplayUpdatesStalled` watches it.
- **`gandalf`** (Proxmox VE, the range hypervisor). The script refuses a
  Proxmox host, as it does `Saruman`; it is updated by hand before an
  exercise.
- **`ragnarok`** (Kali Linux Rolling, a KVM guest on `gandalf`). Upgraded by
  hand before an exercise.
- **The lab domain's Windows guests.** Never patched in place
  ([ADR-0137](../adr/0137-leave-the-lab-domain-unpatched-and-refresh-it-by-rebuild.md)).
- **`devbox-linux`** (Ubuntu, a dev VM on `Saruman`'s Hicks leg). On demand,
  and rebuilt from the template at will
  ([ADR-0216](../adr/0216-put-the-offensive-dev-vms-on-hicks-not-the-range.md)).
  The template's stock unattended-upgrades runs there daily and last installed
  updates on 2026-12-31. A ring's own reboot would end whatever session is open.
- **`gjallarhorn`** (Ubuntu, a range guest on `gandalf`). The same stock daily
  run, which last installed updates on 2026-12-30. A ring's own reboot would
  drop live Sliver sessions, so a person reboots it between exercises.
- **`garuda`** (Kali Linux Rolling, the analyst workstation on `Saruman`). A
  rolling release, like `ragnarok`, and the script's `-security` origins do
  not fit one. Its unattended-upgrades runs daily and installs nothing, because
  its origins are Debian's. It is upgraded by hand each month
  ([`build-the-analyst-workstation.md`](build-the-analyst-workstation.md#15-keep-it-patched)
  §15).
- **The `dot-*` dotfiles test VMs on `Saruman`.** On demand, and each one exists
  to test the dotfiles on a fresh install, so it is rebuilt rather than kept
  up. `dot-debian` is the one that runs apt. Its unattended-upgrades runs daily
  and had nothing pending, but a reboot was due.

The last four were read on 2027-01-01 (UTC), and the owner decided then that
they stay off the rings
([#2353](https://github.com/Gerrrt/HomeLab/issues/2353)). Neither ring alert
covers a host in this list. On `gjallarhorn` and `devbox-linux` no patch-state
collector is installed, and none is known on `dot-debian`, so nothing reports
pending updates or a due reboot there. Check by hand:

```zsh
apt list --upgradable; ls /var/run/reboot-required
```

## Put a host on its ring

On the host, from its checkout (or a copy of the script):

```bash
sudo scripts/configure-patching.sh --install
```

It installs `unattended-upgrades` and `needrestart` if they are missing, and
writes five files:

- `/etc/apt/apt.conf.d/52homelab-unattended`
- `/etc/systemd/system/apt-daily-upgrade.timer.d/homelab-ring.conf`
- `/etc/systemd/system/apt-daily-upgrade.service.d/homelab-ring.conf`
- `/etc/needrestart/conf.d/50-homelab.conf`
- `/usr/local/sbin/homelab-ring-record` (executable)

It then reloads systemd and shows the timer's next run. To see the files
without writing them, run `--print`. To compare a host against its ring, run:

```bash
scripts/configure-patching.sh --check
```

Its output is one `OK`, `MISSING` or `DIFFERS` line per file. A host installed
before 2026-12-04 has no `apt-daily-upgrade.service.d` file and reads
`MISSING` for it until `--install` is run again there. A host installed before 2026-12-13 reads
`MISSING` for `/usr/local/sbin/homelab-ring-record` and `DIFFERS` for the
service file in the same way. Until `--install` is run again there, it has no
ring record, so `SecurityUpdatesPending` keeps watching it.

On an agent host the collector is a copy at
`/usr/local/bin/homelab-collect-patch-state`, so the ring metrics appear only
once `scripts/install-agent-collectors.sh` has been run again there too.

**On `prometheus`,** check `dkms status` after the first kernel update. If the
MacBook's Wi-Fi uses an out-of-tree driver, a kernel upgrade can leave it
unbuilt. The host is wired, so this costs Wi-Fi only.

## Missed updates

`SecurityUpdatesMissed` names a host whose last ring run finished with
security updates still pending. On that host:

```zsh
grep missed /var/lib/homelab/patch-ring.state
```

For each package it names:

```zsh
apt-cache policy PACKAGE
```

```zsh
apt-mark showhold
```

```zsh
sudo tail -50 /var/log/unattended-upgrades/unattended-upgrades.log
```

A hold shows in `apt-mark showhold`. A phased update shows a
`phased` percentage in `apt-cache policy`. An install error shows in the log.
To take the updates by hand:

```zsh
sudo apt-get update && sudo apt-get upgrade -y
```

The alert clears at the next daily patch-state collection (08:00), once those
packages are no longer pending.

`PatchRingRunOverdue` names a host whose ring has not finished a run in its
period plus a day. On that host:

```zsh
systemctl list-timers apt-daily-upgrade.timer
```

```zsh
journalctl -u apt-daily-upgrade.service --since -10d --no-pager | tail -50
```

```zsh
scripts/configure-patching.sh --check
```

The last one runs from the host's HomeLab checkout. If it prints `MISSING`
or `DIFFERS`, run `sudo scripts/configure-patching.sh --install` there.

## The monthly window

These are done by hand, on each Docker host, after the week's backups:

```bash
sudo apt update && sudo apt upgrade
```

This also takes the Docker packages the blacklist keeps out of unattended
runs. On `trinity`, run it after the nightly backup and before morning.

## Prove it

The next scheduled run writes to
`/var/log/unattended-upgrades/unattended-upgrades.log`. One day after a ring's
run, `homelab_apt_security_missed` for that host should read 0, and
`homelab_apt_ring_last_run_timestamp_seconds` should be that run's time.
Check this in Prometheus or with:

```bash
apt-config dump | grep -A6 Origins-Pattern
systemctl list-timers apt-daily-upgrade.timer
```

## As run

| Date | Host | Ring | Result |
| --- | --- | --- | --- |
| 2026-12-02 | `trinity` | 2 | `--check`: three OK. `apt-daily-upgrade.timer` next Sunday 04:00 house time, since the host's clock moved to `America/Los_Angeles` the same night. No reboot of its own |
| 2026-12-02 | `prometheus` | 1 | `--check`: three OK. First run Thursday 2026-12-03 03:30 UTC, with a reboot at 04:15 UTC if one is needed |
| 2026-12-02 | `alexander` | 1 | `--check`: three OK. First run Thursday 2026-12-03 03:30 UTC, with a reboot at 04:15 UTC if one is needed |
| 2026-12-02 | `fenrir` | 1 | `--check`: three OK. First run Thursday 2026-12-03 03:30 UTC, with a reboot at 04:15 UTC if one is needed |
| 2026-12-02 | `phoenix` | 0 | `--install` wrote all three files, then exited on a false `apt-config` error that #1993 removed. `--check`: three OK. The timer reloaded at 03:33 UTC, past its 03:30 slot, and ran at once: nine library packages, no reboot needed. Next run daily 03:30 UTC |
| 2026-12-02 | `oracle` | 1 | `--check`: three OK. First run Thursday 2026-12-03 03:30 UTC, with a reboot at 04:15 UTC if one is needed |
| 2026-12-02 | `odin` | 0 | `--check`: three OK. The timer last ran 2026-12-02 03:32 UTC. Next run daily 03:30 UTC, with a reboot at 04:00 UTC if one is needed |
| 2026-12-02 | `eden` | 1 | `--check`: three OK. The timer's next run was not read |
| 2026-12-02 | `golem` | 1 | `--check`: three OK. The timer's next run was not read |
| 2026-12-03 | `prometheus` | 1 | First ring 1 run at 03:30 UTC: no packages to upgrade. No reboot. Next run Thursday 2026-12-10 03:30 UTC |
| 2026-12-03 | `oracle` | 1 | First ring 1 run at 03:30 UTC: 28 packages (imagemagick, git, expat, sqlite, rsyslog and others), all installed by 03:36. No kernel among them |
| 2026-12-03 | `fenrir` | 1 | First ring 1 run at 03:30 UTC: 33 packages (openssl, util-linux, login, git and others), all installed by 03:33. No kernel among them |
| 2026-12-03 | `eden` | 1 | First ring 1 run at 03:30 UTC: 12 packages, all installed by 03:32. No reboot. Next run Thursday 2026-12-10 03:30 UTC |
| 2026-12-03 | `alexander` | 1 | First ring 1 run at 03:30 UTC: git and jq, installed by 03:31 |
| 2026-12-03 | `golem` | 1 | Had not run at 06:06 UTC: its clock is `America/Los_Angeles`, so the timer reads Thursday 03:30 PST, 11:30 UTC. Kept on house time on purpose |
| 2026-12-03 | `golem` | 1 | First ring 1 run at 03:30 PST (11:30 UTC): no packages to upgrade. No reboot (up since 2026-11-30) |
| 2026-12-04 | `prometheus` | 1 | The 2026-12-03 run missed 25 security updates. Its lists were from 2026-12-02 03:19 UTC and refreshed at 05:39 UTC, after the 03:30 run. `robo` ran `apt-get full-upgrade` at 14:07 UTC the same day, and no security update was left on 2026-12-04 at 03:03 UTC |
| 2027-01-01 | `fimbulwinter` | 1 | `--install`, then `--check`: five OK. No run started and no reboot was due. First ring run Thursday 2027-01-07 03:30 UTC, with a reboot at 04:15 UTC if one is needed. Its stock daily run last installed updates on 2026-12-31 |
