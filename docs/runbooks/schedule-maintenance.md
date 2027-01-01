# Runbook: Put the maintenance jobs on a timer

**Target:** the monitoring host, `prometheus` (10.0.99.20), VLAN 99
**Time:** ten minutes to install, plus one watched backup run
**You will need:** shell access with `sudo`, the stack already deployed, and the
age key in place at `~/.config/sops/age/keys.txt`

Five commands in this repository used to be things someone had to remember.
Nothing ran any of them, and `backups/` did not exist on the host at all — so
`make backup` had never once been run. This is how that stopped being true.

## Read this part first

Everything installed here runs **on the machine it is checking**, with the key
that is on that machine, against the disk that is in it.

`verify-backups` proves an archive still decrypts, and that its copy on
`oracle` still hashes to the same bytes. It does not prove either disk will
spin up next month, and it cannot prove anything at all about a fire or a
theft. A green dashboard here is a narrower claim than it looks.

`make secrets-verify-backup` checks that an offline copy of an age key still
opens the secrets. It is optional and has no deadline
([ADR-0120](../adr/0120-drop-the-age-key-proof-deadline.md)): run it when you
want to know, and nothing alerts if you never do. A run records its timestamp
against the recipient it checked, and the `recipient-state` timer keeps that
per-recipient list (`key-recipients.prom`) current every day.

The estate CA's private key does have a deadline, since
[#496](https://github.com/Gerrrt/HomeLab/issues/496): `make certs-verify-backup`
is the human proof — a comparison of public keys against a copy on the same
offline medium, no timer, ninety days — `CaKeyBackupUnproven` is the nag, and
the `ca-key-state` timer writes the series it reads every day, keyed on the
key's fingerprint so a re-minted CA starts at never rather than inheriting the
old key's proof ([`back-up-the-ca-key.md`](back-up-the-ca-key.md)).

The third of that shape is not a key. `make backup-offsite DEST=…` carries
the newest firewall export, volume set and NAS set onto the offsite drive,
which holds no key ([ADR-0132](../adr/0132-carry-the-offsite-copy-on-the-spare-drive.md)) — it refuses a destination
on this host's own filesystem, on RAM, or under the trees this host clears on
boot, then re-verifies what the medium already holds,
copies, and hashes the copy — and records `offsite-copy`; `OffsiteCopyStale`
is the nag, the same ninety days, read straight off the job series because
there is one copy of record
([ADR-0048](../adr/0048-carry-the-estates-backup-sets-with-the-second-recipient.md), [ADR-0132](../adr/0132-carry-the-offsite-copy-on-the-spare-drive.md),
[`copy-the-backups-offsite.md`](copy-the-backups-offsite.md)).

Three jobs' output leaves this host. `backup-firewall` copies every export to
`oracle` and **fails if it cannot**, so its `ScheduledJobFailed` also means "the
config has stopped leaving `prometheus`" — a file that never left is a failed
run, not a partial success. `backup-volumes` does the same with every complete
set, weekly, after the stack is back up
([#535](https://github.com/Gerrrt/HomeLab/issues/535)). `backup-switch` is
`backup-firewall` for `neo`, the same script with `BACKUP_DEVICE=switch`, and
keeps `SW_KEEP` exports, default thirty. And `verify-backups`
asks `oracle` to hash what it holds every morning, so a copy that has stopped
existing is that job's failure within a day. No rule names any of the three;
the generic pair, `ScheduledJobFailed` and `ScheduledJobStale`, carries them all. The same runs bound what accumulates
here — `FW_KEEP`, default thirty, for the exports; `KEEP`, default seven, for
the sets — and nothing else: their key on `oracle` reaches only
`homelab-backup-gate`, which cannot delete
([ADR-0204](../adr/0204-let-the-backup-keys-add-to-oracle-and-never-delete.md)).
`oracle`'s copies are aged out by its own `backup-retention` timer (below), with
the numbers in `scripts/backup-gate.sh`; if that timer stops, `oracle`'s disk is
what fills. [`restore-the-firewall.md`](restore-the-firewall.md) §0 and
[`restore-the-stack.md`](restore-the-stack.md) §0 have the windows and how to
change them. Both copies ride on one key exchange between the two laptops, in
[`restore-the-firewall.md`](restore-the-firewall.md) §0, and fail on purpose
until that is done. One job's output
*arrives* from another host before it leaves: `backup-nas` reaches into
`smaug` over `99 → 40:22` — the direction
[ADR-0016](../adr/0016-open-casabonita-inward-and-keep-it-terminal-outward.md)
requires of CasaBonita, which may initiate nothing — reads Jellyfin's,
Audiobookshelf's and Navidrome's state out of the dataset's newest ZFS
snapshot, encrypts it here, and then copies
the set to `oracle` by the same helpers and under the same rules as the
volume sets
([ADR-0045](../adr/0045-pull-jellyfins-state-from-a-snapshot-over-ssh.md)).
It stops nothing on either side. Its retention is `NAS_KEEP`, beside
`FW_KEEP` and for the same reason: every unit reads the one environment
file, and `KEEP` is the volume sets'. `verify-backups` reads both
directories, here and on `oracle`, so one nightly job proves both kinds of
set. `backup-wiki` is the other pull, from `oracle` itself: it asks the
wiki's Postgres for a `pg_dump` over ssh, encrypts it here and keeps it here,
because the set leaving `oracle` is already the off-host copy
([ADR-0065](../adr/0065-pull-the-wikis-database-to-prometheus-as-a-dump.md)).
Its retention is `WIKI_KEEP`, fourteen, and `verify-backups` reads
`backups/wiki/` too once the first set exists. Deployment itself is now
one of these jobs rather than something a human remembers to do —
[#99](https://github.com/Gerrrt/HomeLab/issues/99),
[ADR-0021](../adr/0021-converge-on-a-timer-instead-of-deploying-over-ssh.md), and
[`converge-the-host.md`](converge-the-host.md) for the one setup step it needs
beyond this runbook.
The honest summary is still that this host watches its own chores, and the
*external* cron-monitor described in
[`verify-the-alert-path.md`](verify-the-alert-path.md) is the only thing watching
the host.

---

## What runs, and when

| Job | Command | When | Alerts if not seen in |
| --- | --- | --- | --- |
| `converge` | `make converge` | hourly, :25 | 3 hours |
| `backup-volumes` | `make backup` | Sundays 03:30 | 14 days |
| `backup-nas` | `make backup-nas` | Saturdays 03:30 | 14 days |
| `backup-wiki` | `make backup-wiki` | daily 04:45 | 2 days |
| `verify-backups` | `make verify-backups` | daily 05:30 | 3 days |
| `backup-firewall` | `make backup-firewall` | daily 04:30 | 3 days |
| `backup-switch` | `make backup-switch` | daily 09:45 | 3 days |
| `snmp-verify` | `make snmp-verify` | Wednesdays 06:30 | 14 days |
| `check-versions` | `make check-versions` | Wednesdays 06:45 | 14 days |
| `dashboards-drift` | `make dashboards-export ARGS=--check` | daily 07:30 | 2 days |
| `loki-coverage` | `make check-loki-coverage` | daily 07:45 | 2 days |
| `patch-state` | `make patch-state` | daily 08:00 | 2 days |
| `firewall-claims` | `make check-firewall` | daily 08:15 | 2 days |
| `network-inventory` | `make check-network-inventory` | daily 08:20 | 2 days |
| `smart-state` | `make smart-state` | daily 08:30 | 2 days |
| `smart-state-remote` | `make smart-state-remote` | daily 08:45 | 2 days |
| `pkg-state` | `make pkg-state` | daily 09:00 | 2 days |
| `recipient-state` | `make recipient-state` | daily 09:15 | 2 days |
| `ca-key-state` | `make ca-key-state` | daily 09:30 | 2 days |
| `gateway-state` | `make gateway-state` | every 15 minutes | 90 minutes |
| `pf-hygiene` | `make pf-hygiene-state` | every 15 minutes, from :07 | 90 minutes |
| `silence-state` | `make silence-state` | every 15 minutes | 90 minutes |
| `port-state` | `make port-state` | every 15 minutes, from :10 | 90 minutes |
| `prune-images` | `make prune-images` | Mondays 04:00 | 14 days |
| `workflow-state` | `make workflow-state` | daily 10:00 | 2 days |
| `restore-drill` | **you**, `make restore-drill KEY=…` from `desktop-02`, as [`restore-the-stack.md`](restore-the-stack.md#the-monthly-restore-drill) says | no timer; monthly | 70 days (`RestoreDrillMissed` at 36) |
| `verify-ca-key-backup` | **you**, `make certs-verify-backup KEY=…` | no timer | 90 days |
| `offsite-copy` | **you**, `make backup-offsite DEST=…` | no timer | 90 days |
| `neo`'s HTTPS leaf | **you**, `make certs ARGS="--host neo.matrix.elysium --ip 10.7.7.2 --force"`, then import it on the switch | no timer; once, before **2029-01-06** | **nothing alerts** |
| `mjolnir`'s card HTTPS leaf | **you**, [`generate-certificates.md`](generate-certificates.md) *The APC card's leaf*, steps 1 to 5 | no timer; once, before **2029-02-26** | `TlsCertificateExpiringSoon` at 30 days, `TlsCertificateExpiryImminent` at 7 |

Thresholds are at least twice the period, never once: a threshold equal to the
period fires on every run that slips past its jitter window, whereas twice
tolerates one missed run and not two. Several are wider: three days for the
daily `verify-backups`, `backup-firewall` and `backup-switch`, and ninety
minutes for the jobs that run every fifteen. `converge` is at three times
because it shares the `backups` lock and a run that queues behind the
weekly archive can legitimately spend its full 900-second wait and then be an
hour late. Being late for a reason is not the finding.

**The last two rows are dates, not jobs.** The first is the switch's
`www-ssl` leaf, issued
from the estate CA on 2026-10-05 and expiring at 2029-01-06 23:51 UTC (read off the switch on 2026-11-06), and
the switch cannot renew it
([ADR-0041](../adr/0041-run-the-crs326-on-routeros-and-keep-neo-and-its-switch-lan.md)).
Nothing here watches it: there is no probe of the switch UI, by decision — the
switch LAN is closed to VLAN 99 apart from SNMP from `prometheus` and Home
Assistant's `api-ssl`
([ADR-0111](../adr/0111-read-the-switch-from-home-assistant-over-api-ssl.md)),
neither of which checks the leaf's expiry, and
[`swap-the-switch.md`](records/swap-the-switch.md) Phase 3 records why none was added —
so no expiry rule ever sees this leaf, and a lapse shows up as a browser on
Hicks refusing `https://10.7.7.2/`. Reissue from the main checkout well before
the date, then upload, import and bind it as
[`swap-the-switch.md`](records/swap-the-switch.md) §1.4 does. Bind `api-ssl` to it
too, with `/ip/service/set api-ssl certificate=neo.matrix.elysium`: Home
Assistant does not verify the certificate, so it would go on reading over a
lapsed leaf and nothing would say so. Then rerun
[`connect-the-switch-to-home-assistant.md`](connect-the-switch-to-home-assistant.md)
§5, which does verify it. The CA does not change, so nothing needs
re-trusting. The same date is in
[`successor-handover.md`](successor-handover.md#what-fails-soonest-if-nobody-touches-anything).

The second, `mjolnir`'s card leaf, is watched: the `ups-ui` probe verifies it
against the CA, and the TLS expiry rules warn at 30 days and page at 7.
Renewing it reuses the card's RSA key, so skip step 1's key commands.

**`neo`'s RouterOS upgrades need a space check first.** The switch has
16 MiB of flash, about 3 MiB of it free, and a RouterOS package of nearly
12 MiB. The 7.24.7 upgrade on 2026-11-25 fitted: `/system package update
download` staged the package in RAM under `downloads/`, flash stayed at
about 3 MiB free, and the reboot installed it. The first download broke off
at 9 MiB with `ERROR: connection disconnected`; deleting the partial file
and downloading again completed it. Two reboots, one for RouterOS and one
after `/system routerboard upgrade`, took about four minutes and one and a
half. Device-mode's `routerboard: no` did not block the firmware step. If a
later package does not fit, the fallback is Netinstall, which has no macOS
build, so decide beforehand which machine will run it
([`swap-the-switch.md`](records/swap-the-switch.md) has the same caveat). Do it in a
window that avoids working hours: every VLAN crosses this switch, and silence
`component=~"internet|network"` under the upgrade's issue first.

`dashboards-drift`, `check-versions` and `loki-coverage` are the odd ones out,
and worth reading as a different kind of job. Most rows here prove that
something *happened* — an archive was written, a device answered. These three,
like `firewall-claims` and `network-inventory` below, prove that nothing
*diverged*. `dashboards-drift` runs `make dashboards-export
ARGS=--check`, which writes nothing and exits non-zero when the running Grafana
holds a dashboard edit that git does not. `check-versions` asks Prometheus what
OS each host is actually running and exits non-zero when a document disagrees —
and since [#309](https://github.com/Gerrrt/HomeLab/issues/309) it also covers
`shiva`, the iLO BMC, which is not a host and so not in the Compute table the
rest of the check is scoped to. An out-of-band management processor that can
power the hypervisor on and off is the first thing anyone checks against an
advisory, so a stale firmware version in `network.md` is worth catching.
`loki-coverage` asks the live Loki whether any alerting rule has gone blind to a
host whose logs it is about, which is a thing CI structurally cannot ask because
it has no log store ([#327](https://github.com/Gerrrt/HomeLab/issues/327)).
`patch-state` is the odd one among the odd ones: it does not prove anything
happened OR that nothing diverged — it collects a fact the estate did not
previously have, which is how far behind this host's packages are
([#152](https://github.com/Gerrrt/HomeLab/issues/152)). It needs no root, and it
covers **this host** from this table. An agent host with apt, `oracle` among
them, gets it from the installer below, and `morpheus` is FreeBSD with no apt
at all.

**Agent hosts run these collectors too, and not through this table.** A host that
runs Alloy but not this table's timers gets the collectors and their own timers
installed directly, by `make install-agent-collectors AGENT=user@host`. They
run from `/usr/local/bin` and need no checkout there, though the lab guests that
run a stack, `eden` among them, have one. It ships every row of the script's
`COLLECTORS` table, which is the list — the collectors, the two rows that
collect nothing, `zeek-mirror` and `prune-images`, and two scheduled jobs,
`zeek-archive-prune` and `backup-retention` — and checks each host's requirements **per
collector**, so a host without apt still gets SMART and the one it cannot have
is reported rather than skipped silently. `ARGS='--only smart-state'` narrows
it. `trinity` has a checkout and its own table, and still takes two units this
way, `patch-state` and `prune-images`
([`build-the-sensitive-tier-host.md`](build-the-sensitive-tier-host.md) §9).

**`zeek-mirror-state` watches one of the two rows in that table that are not
collectors.** `zeek-mirror` (#437,
[ADR-0068](../adr/0068-mirror-the-lab-bridge-to-zeek-with-tc-not-open-vswitch.md))
writes no `.prom`. Every minute it puts the `tc` mirror back on every port of
`Saruman`'s lab bridge, because a reboot, a guest restart or a sensor restart
each lose it. `zeek-mirror-state` reads the same kernel state without touching
it, every five minutes, and publishes `homelab_zeek_mirror_active`: 1 only while
the sensor runs, every port mirrors to its tap by name, and packets arrive.
`ZeekMirrorInactive` warns on 0 after ten minutes. The two are separate so that
disabling the first proves the second, which is
[`build-the-sensor-guest.md`](build-the-sensor-guest.md) §7. Both require `qm`,
so they install on the hypervisor and nowhere else.

**`prune-images` is the agent hosts' copy of the `prune-images` row above.** It
runs `docker image prune -a` on Mondays at 04:00, as the monitoring host's does.
Unlike the monitoring host's, it leaves anonymous volumes alone. Those come mostly
from `make validate` and scratch runs on the monitoring host, though a few can
gather elsewhere: `garuda` held nine unused ones on 2026-12-29. It runs
from `systemd/agent/homelab-prune-images.timer`. Nothing removed superseded
images on an agent host before it, and on 2026-10-01 `odin`'s 30 GB root was at
98%, 7.8 GB of it images no container used. It requires `/usr/bin/docker`, so
`Saruman` reports it as one it cannot run. It is on `oracle`, `trinity`,
`alexander`, `odin` and `fenrir`. A Docker host gets it only when someone runs
the installer for it: the audits of 2026-12-29 found `eden`, `fimbulwinter` and `garuda` without it.
[`build-the-bloodhound-guest.md`](build-the-bloodhound-guest.md) §6 and
[`build-fimbulwinter.md`](build-fimbulwinter.md) §7 now have the step; `garuda`'s runbook has none yet.
Like `zeek-mirror` it writes no `.prom`. It
is not wrapped in `run-scheduled.sh`, so it has no `homelab_job_*` metrics, and a failed run shows only in
`journalctl -u homelab-prune-images`. What would show it is the disk: on the
lab guests, the estate's `GuestDiskWillFillIn24h` and `GuestDiskCritical`,
which page (below).

**`zeek-archive-prune` and `backup-retention` are the agent rows with
`homelab_job_*` metrics.** Both run through `run-scheduled.sh`, installed as
`/usr/local/bin/homelab-run-scheduled`, which needs no checkout. `zeek-archive-prune`
deletes files in `fenrir`'s `/srv/sensor-data/zeek/archive` older than the
retention its unit sets, daily at 03:17, and it replaced a hand-typed
`/etc/cron.d` line that reported nothing (#850). Its row's script is
`run-scheduled.sh` itself, installed as `/usr/local/bin/homelab-run-scheduled`,
and it requires the archive directory, so it installs on `fenrir` alone.
`fenrir`'s Alloy writes to the lab's Prometheus, not this one, so the alerts on
it are the lab's own `ScheduledJobFailed`, `ScheduledJobStale` (three days) and
`ScheduledJobNeverRan`. They page nobody; they are in the lab's `/alerts`.
[`build-the-sensor-guest.md`](build-the-sensor-guest.md) §4 installs it.

**`backup-retention` ages out `oracle`'s off-host copies**
([ADR-0204](../adr/0204-let-the-backup-keys-add-to-oracle-and-never-delete.md)).
The keys that push backups to `oracle` reach only `homelab-backup-gate`, which
has no verb that deletes, so this runs `homelab-backup-gate --retention` as root
on `oracle`, daily at 08:15 UTC. A complete set or export goes when it is older
than its area's days and at least its area's count of complete ones are newer;
a `.part` or a set that died part way goes after two days. The areas and their
numbers are the `AREAS` table in `scripts/backup-gate.sh`, not the clients'
`KEEP` knobs. It requires the gate, so it installs on `oracle` alone. `oracle`'s
Alloy sends its `homelab_job_*` to this Prometheus, where `ScheduledJobFailed`
fires on a failed run. No `JOBS` row declares a max age for it, so
`BackupRetentionStale` watches it instead: no success for two days. It cannot
see a rebuilt `oracle` where the installer never ran, since then there is no
series at all; `oracle`'s disk filling is what would show that.

**`guest-disk-state` is how a lab guest's disk reaches a phone.** The lab
Prometheus has its own `HostDiskWillFillIn24h` and `HostDiskCritical` for
`alexander` and `odin`, and they page nobody (ADR-0020). So every ten minutes,
on `Saruman`, `scripts/collect-guest-disk-state.sh` asks each running VM's guest
agent for `get-fsinfo` and writes each filesystem's size and used bytes. The
estate's `GuestDiskCritical` (below 10% free) and `GuestDiskWillFillIn24h` are
both critical
([ADR-0070](../adr/0070-let-guest-disk-capacity-cross-read-through-the-hypervisor.md),
[#778](https://github.com/Gerrrt/HomeLab/issues/778)). A guest needs a running
`qemu-guest-agent` to be covered. `GuestAgentSilent` warns when one that
answered stops, and `GuestDiskStateStale` warns when the collector does. It
requires `qm`, so it installs on the hypervisor only:
`make install-agent-collectors AGENT=root@Saruman ARGS='--only guest-disk-state'`.

**`guest-service-state` is how a dead lab service reaches a phone.** Every five
minutes, on `Saruman`, `scripts/collect-guest-service-state.sh` asks Docker in
`alexander`, `fenrir` and `odin`, through each guest's agent, whether the lab
Prometheus, Zeek, the Wazuh manager and Velociraptor are `running healthy`.
The estate's `GuestServiceUnhealthy` warns after fifteen minutes
([ADR-0088](../adr/0088-let-a-named-lab-services-health-cross-read-through-the-guest-agent.md),
[#858](https://github.com/Gerrrt/HomeLab/issues/858)). `GuestServiceUnchecked`
warns when an agent stops running the check, and `GuestServiceStateStale` when
the collector stops writing. The same run asks `lab-prometheus` whether a
warning or critical lab alert has been firing for six hours, and
`LabAlertsUnattended` warns when one has
([ADR-0151](../adr/0151-let-whether-a-lab-alert-has-gone-unattended-cross.md)).
It requires `qm`, so it installs on the hypervisor
only, from the Mac, because VLAN 99 cannot reach VLAN 30 on port 22:
`make install-agent-collectors AGENT=root@10.0.30.20 ARGS='--only guest-service-state'`.

**`drift-check` is the collector that belongs to another repository.**
`Gerrrt/Lemmiwinks/.claude/tools/drift-check` reads the wiki's machine-checkable
claims — rule and service counts, probes, jobs, guests, OS releases, resolver
names, SMART, age recipients, this repository's runbook and ADR counts —
against Prometheus, Loki, the resolver, GitHub and `oracle`'s disk, and files a
"Drift check:" issue on the wiki when a page and the machine disagree. Its
claims are the wiki's sentences and its output is a wiki issue, so it lives
there; what this repository adds is the watching. `scripts/collect-drift-check.sh`
runs it on `oracle` — as `atropos`, who holds the wiki checkout and the GitHub
login, via `runuser -l` from a root unit that exists only to write the textfile
directory — reads the checker off the wiki's `origin/main`, and records
`homelab_drift_check_last_run_timestamp_seconds`, the exit code and the four
claim counts. `DriftCheckStopped` fires when the timestamp is more than a day
old ([#470](https://github.com/Gerrrt/HomeLab/issues/470)), and `DriftCheckFailing`
when the last run exited 2 or higher: a claim it could not read, or a checker
that never started. Exit 1, drift, files its own wiki issue
([#1531](https://github.com/Gerrrt/HomeLab/issues/1531)). Its requirement is
the wiki checkout's guard script, so every other host correctly reports that it
cannot run this one. It replaced a crontab entry that nothing watched.

**`pve-version` is the third collector, and it exists to make a documented claim
falsifiable.** `check_versions` compares what the documents say each host runs
against what the host reports, and `Saruman` had no comparable source:
`node_os_info` reports `Debian GNU/Linux 13`, the base Proxmox VE 9 is built on,
and `node_uname_info` reports the **kernel**, `7.0.14-12-pve`. Neither is
"Proxmox VE 9", so the claim could not be checked
([#311](https://github.com/Gerrrt/HomeLab/issues/311)). The collector writes
`pve_version_info` on the hypervisor itself, through the textfile directory the
agent already reads — it cannot be pulled, because VLAN 99 cannot open TCP/22 to
VLAN 30.

Until it is installed, `check_versions` **skips** that host with the command to
run rather than failing. The skip is self-clearing: the moment
`pve_version_info` exists the source changes and the comparison happens like any
other host. Failing instead would leave a weekly job red for a known reason
until somebody is at the Mac, which is how a check stops being read.

**`smaug` has the same hole and a different collector.** TrueNAS's
`node_os_info` is its Debian base, `Debian GNU/Linux 12`, against a documented
`TrueNAS 25.10`, and for three days that failed `check-versions` every run
([#616](https://github.com/Gerrrt/HomeLab/issues/616)).
`scripts/collect-truenas-version.sh` reads `/etc/version` and writes
`truenas_version_info` — not as an agent unit, since the host has no Alloy
and an upgrade replaces its root, but as a root cron job in TrueNAS's UI
writing into the directory its node_exporter serves, the way its SMART job
does ([`build-the-nas.md`](build-the-nas.md) §6.7). The skip is the same
self-clearing one, from the same table in `check_versions.py`.

**`guest-state` is the collector that crosses a line on purpose.** ADR-0007
keeps the lab's telemetry in the lab, so a guest that dies takes its own
monitoring with it and the estate sees a healthy DL360 —
[#257](https://github.com/Gerrrt/HomeLab/issues/257)'s "the lab is being built
to go quiet". [ADR-0028](../adr/0028-let-guest-liveness-cross-but-not-guest-telemetry.md)
decides that a guest's **run state** is hypervisor state rather than guest
telemetry: read from `qm`/`pct` on the hypervisor, carrying nothing about what
any guest is *doing*, over a push path that already exists. No firewall change.

It closes "the guest died" and deliberately not "the lab stack inside it died" —
a guest powered on with a dead Prometheus in it looks healthy, and the ADR names
the firewall pass the second half would need rather than leaving it to be
rediscovered.

`HypervisorGuestStopped` is a **warning after an hour, not a page**, because the
estate cannot tell a deliberate shutdown from a crash and should not pretend to.
Three kinds of guest are left out because off is their normal state, each
marked on the guest itself and read by the collector:

- a guest tagged `disposable`
  ([ADR-0071](../adr/0071-run-disposable-investigations-on-a-guest-that-is-destroyed.md));
- a template (`template: 1`, [#885](https://github.com/Gerrrt/HomeLab/issues/885));
- a guest tagged `on-demand`, such as `carbuncle` and `siren`, which run per
  session
  ([ADR-0079](../adr/0079-tag-on-demand-guests-and-leave-them-out-of-the-stopped-guest-alert.md)).

`GuestStateStopped` covers the collector itself going silent, since "no guests"
is a legitimate answer and therefore a dangerous silence.

**`thin-pool-state` and `pve-firewall-state` are two more readings of the
hypervisor itself**, not of any guest. The first reads `lvs` for the thin pools
the guests live on, which `node_filesystem_*` cannot see
([#538](https://github.com/Gerrrt/HomeLab/issues/538)); the second reads
`pve-firewall status` and counts the active rules in `cluster.fw` and
`host.fw`, so that a firewall switched off after a debugging session pages
rather than waiting to be found
([#576](https://github.com/Gerrrt/HomeLab/issues/576)). Each writes nothing
when its command fails, and each has a `…StateStale` rule on the file's mtime
rather than on presence, for `SmartStateStale`'s reason: the `.prom` is
re-served on every scrape, so only its age says the timer stopped.

**`hardening-state` re-runs `harden-saruman.md`'s checks every hour.** A
read-only audit of `Saruman` on 2026-11-13 found eleven things, and
[`harden-saruman.md`](harden-saruman.md) closed them by 2026-11-30. Each of
its sections ends with a check a person ran once. On 2026-12-01 a re-check
found §6's failing again: the 2026-11-29 upgrade's `autoremove` had left an `rc`
kernel package, and nothing had said so. This collector runs each check on a
timer and writes `homelab_hardening_check{check="…"}`, 1 when the fact is as
the runbook leaves it and 0 when it is not or cannot be read:

| check | source | passes when |
| --- | --- | --- |
| `sshd` | §1 | `sshd -T` reads `permitrootlogin without-password`, and no to passwords, keyboard-interactive and X11 |
| `root_tfa` | §2 | `/etc/pve/priv/tfa.cfg` exists and `root@pam` has an enabled TOTP factor |
| `api_tokens` | §3 | the API tokens are exactly `phoenix@pve!builder` |
| `apt_sources` | §4 | `sources.list.d` holds exactly §4's four files, and every URI in them, continuation lines included, is one §4's table names |
| `rpcbind` | §5 | both `rpcbind` units are masked and nothing listens on `111` |
| `rc_kernels` | §6 | no kernel package is left in `rc` |
| `boot_kernels` | §6 | every kernel in `/boot` is one `proxmox-boot-tool kernel list` selects |
| `guest_stop_cap` | [ADR-0107](../adr/0107-subscribe-trinity-to-the-ups-and-bound-saruman-s-guest-stop.md) | VMs 150–153 carry `down=90` |
| `upsmon_exit` | ADR-0107 | `upsmon.conf` has one active `SHUTDOWNEXIT`, and it is `no` |
| `nut_order` | ADR-0107 | `nut-monitor` is ordered `Before=pve-guests.service` |
| `snapshots` | housekeeping | no guest holds a snapshot older than seven days, except one named `clean` |

`clean` is exempt because it is the deliberate baseline that
[`test-the-dotfiles-layers.md`](test-the-dotfiles-layers.md) §3 and
[`build-the-playground.md`](build-the-playground.md) take, and is meant to
be old. No token, package, URI or snapshot name leaves the host: the label
names the check, and the script's header maps each to its section. The
allowlists are the runbook's outcomes written into the script, so a changed
runbook is a changed script in the same PR.

`HardeningCheckFailed` (warning) fires when a check reads 0 across two hourly
runs, which lets a kernel update finish between its install and its `refresh`.
`HardeningStateStale` fires when the series is absent from `Saruman` or the
file is three hours old. The installer's requirement for this row is
`/etc/systemd/system/nut-monitor.service.d`, the drop-in directory ADR-0107
adds on `Saruman` and no other host: `pveversion` would put it on `gandalf`
too. Install it alone with `ARGS='--only hardening-state'`.

**When `rc_kernels` fires after a kernel update**, which is what it was built
for, purge the leftovers as §6 does:

```bash
dpkg -l | awk '/^rc/ && /proxmox-kernel/ {print $2}' | xargs -r apt-get purge -y
proxmox-boot-tool refresh
```

**`iso-store-state` runs daily, not every ten minutes, and only where the ISO
store is mounted.** It hashes every file on `smaug-iso` against the list in
the script itself and reports each as `match`, `mismatch`, `missing` or
`unlisted` ([#440](https://github.com/Gerrrt/HomeLab/issues/440),
[ADR-0072](../adr/0072-put-the-iso-store-on-smaug-over-nfs-to-saruman-alone.md)).
Reading about 15 GB is why it is daily. Its requirement in the installer's
table is the directory `/mnt/smaug-iso`, not a binary, so it lands on the one
host that mounts the store. `IsoChecksumMismatch` is critical,
`IsoStoreUnexpected` and `IsoStoreNotMounted` are warnings, and
`IsoStoreStateStale` waits two days. **The list travels inside the script**,
because the collector runs from its installed copy, not from a checkout:
changing an ISO means editing the list and re-running the installer with
`ARGS='--only iso-store-state'`
([`build-the-lab-templates.md`](build-the-lab-templates.md) §2b).

**It needs root on the target, which is not the same as needing `sudo`.** The
estate has both shapes and the installer picks per host, from the login user's
uid:

| host | login | uid | `sudo` | what runs |
| --- | --- | --- | --- | --- |
| `oracle` | `atropos` | 1000 | present | `sudo sh -c` — prompts for a password |
| `Saruman` | `root` | 0 | **absent** | `sh -c` — direct, no prompt |
| `morpheus` | `root` | 0 | absent | `sh -c` |

Proxmox and pfSense are minimal installs with no `sudo` at all, so assuming it
fails on them with `command not found: sudo` while already holding the only
privilege it needed. A host that is neither root nor has `sudo` is reported with
what to do about it rather than attempted.

**`patch-state` needs apt, not `apt-check`.** It prefers
`/usr/lib/update-notifier/apt-check` where it exists — every Ubuntu host here —
because that is update-notifier's own program and already knows a security
update from an ordinary one. It does not exist on modern Debian: `Saruman` is
Proxmox VE 9, which is Debian 13, where `update-notifier-common` is gone
entirely and `apt-config-auto-update` replaces it with an apt.conf snippet
rather than the tool. So the collector falls back to counting the `Inst` lines
of `apt-get -s upgrade`, matching the security pocket **inside the parenthesised
origin only** — a package named `security-misc` would otherwise count itself.

**On Kali the security count is always 0, and that means "cannot tell".**
Kali Rolling has no security pocket, so the fallback finds none. `garuda` is
outside these rules in any case: it reports only to the lab's Prometheus on
`alexander`. That Prometheus has its own `SecurityUpdatesPending` and
`RebootRequired` since [#1544](https://github.com/Gerrrt/HomeLab/pull/1544), and they do read `garuda`, but the first never
fires on a count that is always 0, and the lab has no Alertmanager (ADR-0020),
so a pending reboot shows only on the lab's `/alerts` page. Kali's packages also do not
match the Debian origins `unattended-upgrades` allows, so nothing applies them
on their own. [`build-the-analyst-workstation.md`](build-the-analyst-workstation.md)
§15 makes the upgrade a monthly manual step.

`homelab_apt_check_method{host,method}` publishes which path produced the
numbers, because the fallback is the weaker one: `apt-check` knows about phased
updates and this does not, so on a host mid-rollout the two can disagree by a
package or two. `make validate` runs the parser against eight fixtures, which is
the only way it gets tested — a fully-patched host cannot be made to produce a
pending security update on demand.

**`Saruman` takes `smart-state` for its SSDs only.** Its drives sit behind an
HPE Smart Array. The SAS spindles are watched through the iLO by
`cpqDaPhyDrvSmartStatus` ([#151](https://github.com/Gerrrt/HomeLab/issues/151)),
with `IloDrivePredictiveFailure` armed. The iLO reports no wear for the two
SM863a SSDs, so `collect-smart-state.sh` reads those itself. It detects the
`hpsa` driver and reads through the logical drive with `smartctl -d cciss,N`,
since `-d auto` sees only a logical volume. It keeps the SSDs and leaves the
spindles to the iLO ([#529](https://github.com/Gerrrt/HomeLab/issues/529)).
Before this, the instruction here was `--only patch-state`. Collectors for
`Saruman` also have to be installed from the Mac: VLAN 99 cannot reach VLAN 30, which is the
segmentation working as intended. That step needs `sudo` **on the target** and is deliberately
not part of `scripts/deploy-agent.sh`, which goes out of its way to need no
privilege there. It is run once per host; `ARGS=--check` re-verifies an existing
install and changes nothing.

**`smaug` takes neither, and collects SMART anyway.** It runs no Alloy and
has an immutable root, so `install-agent-collectors.sh` cannot land there;
[ADR-0047](../adr/0047-collect-smaug-smart-through-a-root-cron-and-the-textfile-collector.md)
runs the same `collect-smart-state.sh` from a copy on the pool as a root
cron job in TrueNAS's UI, and the scraped node_exporter serves the file
([`build-the-nas.md`](build-the-nas.md) §6.4). That job has no `homelab_job_*`
series and no unit for `ScheduledJobFailed` to see; `SmartStateStale` on the
file's mtime is its two-day cover. Patch state is deliberately not collected
there — TrueNAS is an appliance with no `apt` to ask — and the ADR records
the no.

Those runs have no `homelab_job_*` metrics: they are not wrapped in
`run-scheduled.sh`, as only `zeek-archive-prune` and `backup-retention` are on
an agent host. `PatchStateStopped`
covers them from the data side instead: it fires for a host that *was* reporting
and has stopped, which is what separates a host with nothing to report from a
host whose collector died. Two things made that rule necessary rather than
tidy — `oracle` had a kernel update unbooted for two days that nothing in the
estate could see, and the monitoring host's own collector had never delivered a
sample, because it wrote to `patch-state.prom` and `run-scheduled.sh` writes its
outcome metrics to the same filename ([#360](https://github.com/Gerrrt/HomeLab/issues/360)).
The collector's file is now `apt-patch-state.prom`, and the wrapper refuses to
overwrite a `.prom` it did not write.

`firewall-claims` is one of the jobs here that watch something this repository
does not change, with `network-inventory`, `pkg-state` and `workflow-state`.
Most rows watch this estate's own configuration; the firewall's ruleset lives in `Gerrrt/Lemmiwinks` and in the pfSense web UI, so
the drift it hunts opens on days when nothing here was deployed. That is exactly
how it went unnoticed three times on 2026-09-06 — ADR-0013's default-deny claim
four days stale ([#344](https://github.com/Gerrrt/HomeLab/issues/344)), its
correction wrong about the switch LAN's outbound half
([#229](https://github.com/Gerrrt/HomeLab/issues/229)), and ADR-0025 wrong about
both of Hicks' paths, all three found by a person reading a file
([#363](https://github.com/Gerrrt/HomeLab/issues/363)). It asks the firewall, per
interface and address family, which other segments the catch-all `pass ... to
any` still reaches, and diffs that against `docs/firewall-claims.yaml`. Its
interval is the whole detection latency, which is why it is daily. It needs SSH
to the firewall and nothing else — no age key, no docker, no lock — and it never
writes a rule body anywhere, which is what lets it run unattended without
breaching `security.md`'s "rule bodies are not published".

**SMART is two jobs, not one, because its halves need opposite privileges.**
That is the whole reason [#351](https://github.com/Gerrrt/HomeLab/issues/351) was
a separate issue rather than a config change, and it took two failures to get
right.

| job | user | needs | reads |
| --- | --- | --- | --- |
| `smart-state` | **root** | raw device access for `smartctl` | this host's disks, and the baseline table |
| `smart-state-remote` | `robo` | the jobs key ([ADR-0152](../adr/0152-give-prometheuss-jobs-a-key-of-their-own.md)) | `morpheus` |

`smart-state` is the only job in this table that runs as root: `smartctl` issues
ATA and NVMe pass-through ioctls and no group membership substitutes. A root unit
was chosen over a `sudoers` rule because the narrow-looking option is not
narrower — a `NOPASSWD` entry for `smartctl` is also one for `smartctl --set` and
`smartctl -t`, which write to the drive. The unit gives back everything it does
not need instead: `ProtectSystem=strict`, one `ReadWritePaths`, `PrivateNetwork`,
and every kernel-surface toggle.

`smart-state-remote` needs the opposite thing — a *credential*, not a privilege.
The key at `/home/robo/.ssh/id_ed25519_jobs` is `robo`'s jobs key, the one
`backup-firewall`, `backup-volumes` and `verify-backups` use since
[ADR-0152](../adr/0152-give-prometheuss-jobs-a-key-of-their-own.md) took the
default key off those logins, and root does not have it.

**One unit tried to be both users and failed twice**, each time in the gap
between "works by hand as `robo`" and "works as the unit". As root it could not
read the key (`Permission denied (publickey)`); dropping to `robo` with `runuser`
then hit `NoNewPrivileges` (`cannot set user id: Operation not permitted`), and
removing that flag would have traded a real hardening directive for a workaround,
with `runuser -u` not resetting `HOME` waiting behind it. Splitting removes the
class: nothing changes identity, and a failure now means the job failed rather
than the plumbing. The local unit also gets `PrivateNetwork=true` and
`ProtectHome=read-only`, which the combined unit could never have had.

The first of those failures was harder to read than it should have been: the
collector sent `ssh` and `smartctl` stderr to `/dev/null`, so the journal said
only `no output for /dev/nvme0` and a credential problem looked like an
unresponsive disk. It captures stderr now and puts the reason on the warning
line — which is what made the second failure diagnosable in one read.

Together they cover what SNMP does not. `Saruman`'s array is already watched by
`cpqDaPhyDrvSmartStatus` through the `ilo` module
([#151](https://github.com/Gerrrt/HomeLab/issues/151)), so it is deliberately
absent. `morpheus` needed no agent in the end: #351 assumed a "fourth path" for a
FreeBSD host with no node_exporter, and pfSense already ships `smartctl` while
this host already has a key that reaches it — so it is read over SSH and written
into this host's textfile directory under `host="morpheus"`. Those series carry
`instance="prometheus"`, which is the price of the host having no agent and is
stated in the collector rather than left to surprise someone grouping by
instance. `smaug` is the third shape: the same script, run by TrueNAS's cron
on the host itself and served by the exporter Prometheus already scrapes, so
its series carry `instance="smaug"` — the right host, because the scrape is
the host's own (ADR-0047).

**A host without `smartmontools` is visible rather than silent.** `make
smart-state` prints a `SKIP` line naming `sudo apt install smartmontools`, and
the gap shows as a missing `homelab_smart_devices` series for the host rather than
as healthy disks — which is how `oracle` looked until `make
install-agent-collectors` put `smartctl` and the timer there
([#351](https://github.com/Gerrrt/HomeLab/issues/351)). The same `SKIP` appears
when a human runs `make smart-state` on this host without `sudo`, which is not a
fault — the timer runs as root. The four rules read the drive's own verdict rather
than a threshold chosen here — `morpheus` idles at 62 °C against an operational
limit of 100 °C, so any fixed temperature number would be wrong for some drive in
this estate. Temperature is collected and deliberately not alerted on for that
reason.

**A known reallocated count is recorded, not silenced.** `SmartDriveBadSectors`
holds each drive to the count in `scripts/render-smart-baselines.sh` — one row
per drive already looked at, with the day it was read and the issue that read
it — and to zero for a drive with no row. `smart-state` renders the table into
`smart-baselines.prom` on every run, so recording a count is: read it, add the
row, and on this host

```bash
sudo make smart-state
```

The rule is quiet on the next evaluation and nothing expires. `oracle`'s 32 and
`smaug`'s 4 are the rows so far
([#572](https://github.com/Gerrrt/HomeLab/issues/572)); the silence #351 held
`oracle`'s under is gone, and a new one would be the wrong tool — it matches
labels, not values, so it would hide 90 sectors as readily as 32. A rising count
is `SmartDriveBadSectorsGrowing`'s finding and is never answered with a row.

`pkg-state` is `patch-state` for the one host that cannot run it.
[#378](https://github.com/Gerrrt/HomeLab/issues/378): `morpheus` is FreeBSD, with
neither `apt-check` nor `apt-get`, and it is where the gap mattered most —
`security.md` names "a vulnerability in pfSense itself" as an accepted,
undefended threat, which is a reasonable position held deliberately and a much
weaker one when nobody knows how far behind the firewall is.

**One command answers both questions #378 could not choose between.** pfSense
ships the system itself as `pkg` meta-packages — `pfSense`, `pfSense-base`,
`pfSense-kernel-pfSense` — so `pkg version -vRL=` reports how many packages are
behind the repository *and* whether a system upgrade is among them. Parsing
`pfSense-upgrade -c`'s prose was the alternative and is worse: it is a shell
wrapper whose human-readable output has no format contract, so reading "up to
date" out of it would silently report "no update" the day that sentence is
reworded. Verified 2026-09-07 — the collector said no system update, and
`pfSense-upgrade -c` independently said the same.

Only the system half is alerted on. `homelab_pkg_upgrades_pending` is collected
and deliberately has no rule: pfSense add-ons drift routinely — `pfSense-repoc`
republishes every few weeks — so a rule on that count would fire permanently and
stop being read. `SystemUpdateAvailable` waits **7 days**, for the reason
`RebootRequired` waits three: applying it restarts the firewall and takes the
estate off the network, so it is a window somebody picks.

**There is no security count, and that is a difference rather than an omission.**
FreeBSD's `pkg` has no security pocket, so there is no counterpart to
`homelab_apt_security_upgrades_pending`. Emitting a zero would read as "no
security updates pending" when it means "this host cannot tell you".

Like `smart-state-remote`, it runs from the monitoring host as `robo` over SSH
and writes under `host="morpheus"`, so those series carry
`instance="prometheus"`. `make validate` drives its parser with eight fixtures,
including the branch that has never been observed live — a system upgrade
pending — and the false positive that would make the alert untrustworthy, since
`pfSense-repoc` starts with `pfSense-` and is not the system.

`loki-coverage` is daily rather than weekly, and the reason is the opposite of
the obvious one. Its `--window` is not a sensitivity dial: both sides of its
comparison use it, so a host that goes quiet drops out of the denominator too
and the check goes vacuous rather than wrong. What the window sets is
*detection lag* — `reach` counts lines over the window, so a selector that went
blind an hour ago still looks reached until the last pre-breakage line falls out
of range. A 7-day window would hide a new gap for a week. 24 hours is as short
as the estate allows: `Saruman` is the quietest host at roughly 15 lines an
hour and is comfortably present at that window. The window is `WINDOW` in the
Makefile, and the unit deliberately sets none of its own, so there is one
number in one place.

`dashboards-drift` exists because of a trade made in
[#100](https://github.com/Gerrrt/HomeLab/issues/100). `allowUiUpdates` was
`false`, which meant a UI edit could never be saved at all — and so the
committed JSON and the running dashboard could not disagree. That also meant
`make dashboards-export` had nothing to export, which is why the flag is now
`true`. The property that was free before is bought here instead: a failed
`dashboards-drift` means somebody edited a dashboard in the browser and did not
run `make dashboards-export`. Fix it by running that, reviewing `git diff` and
committing — not by silencing the job.

Both halves of the [What runs, and when](#what-runs-and-when) table live in one place. The cadence is in the `.timer`
files, the threshold is in the `JOBS` table in
[`install-timers.sh`](../../scripts/install-timers.sh), and `make check-timers`
derives each timer's real period from `systemd-analyze calendar` and refuses to
pass if the threshold is less than twice it. Change one without the other and
`make validate` fails rather than the alerting quietly going wrong.

There is a third copy, and it is the one that actually bit:
**what systemd has enabled**. Adding a row here and a `.timer` file does not
install anything — that needs `sudo ./scripts/install-timers.sh --install` on
the monitoring host — and until it is run the job does not exist. Nothing could
see that state, because `ScheduledJobNeverRan` joins against
`homelab_job_max_age_seconds`, which `--install` is what writes: a declared but
uninstalled job has *neither* series and there is nothing to fire on.
`check-versions` sat in that state from
[#292](https://github.com/Gerrrt/HomeLab/issues/292) until 2026-09-06 and simply
never ran.

So `make check-timers` now also asks `systemctl is-enabled` for every declared
timer, and fails naming the ones that are not
([#339](https://github.com/Gerrrt/HomeLab/issues/339)). It is read-only and
means something only on the deployment checkout, so everywhere else — CI, a
worktree — it skips, the same way the `systemd-analyze verify` check does. **On
the monitoring host, a merged row that nobody installed is now a failed
`make validate` rather than silence.**

It also compares every installed `.service` and `.timer` with the committed
one (on `trinity`, with the sensitive units rendered as `--install` renders
them). `--install` copies the units, so a merged change to an `OnCalendar=` or
an `ExecStart=` reaches the host only when it is run again; until then the
check names each unit that differs. `scripts/install-agent-collectors.sh
--check` does the same for an agent host's collector scripts and units
([#1422](https://github.com/Gerrrt/HomeLab/issues/1422)).

`make check-digests` is deliberately **not** here. It needs no host and no
secret, so it runs weekly in GitHub Actions
([`digests.yml`](../../.github/workflows/digests.yml)) instead — genuinely
off-host, which nothing else in this list is. `make scan-images` is not here
either, for the same reason: the weekly CVE scan of those digests runs in
[`cve-scan.yml`](../../.github/workflows/cve-scan.yml), and its findings
arrive in one issue labelled `security`
([#852](https://github.com/Gerrrt/HomeLab/issues/852),
[ADR-0242](../adr/0242-keep-one-issue-for-every-pinned-images-cves.md)). The household
wiki's engine is watched the same way:
[`wiki-watch.yml`](../../.github/workflows/wiki-watch.yml) reads
`requarks/wiki`'s own advisories and releases every Monday against the
pinned version. It keeps one issue, labelled `security` and `wiki`, open while
an advisory affects the pin, and starts a 30-day clock for one that nobody
fixes. On a 3.x pin an advisory with a later 3.x fix is a bump, and ADR-0089's
triggers for leaving 2.x are spent
([ADR-0108](../adr/0108-move-the-wiki-to-wikijs-3-by-export-and-import.md)).
Run it locally with `python3 scripts/wiki_watch.py`.

Most images in the scan's issue are there because there is nothing to bump to.
The pinned digest is already upstream's newest, and the fix waits on a rebuild
only upstream can make. An image leaves the issue on the first clean scan, and
the issue closes itself when none is left. It is never closed by hand.
There is no ignore list, as for the secret scan in
[`security.md`](../security.md).

- **`ghcr.io/requarks/wiki`,
  [#984](https://github.com/Gerrrt/HomeLab/issues/984).** The findings were in
  the npm packages that Wiki.js 2.x bundles, and no 2.x image carried their
  fixes. Why they were not a reason to leave 2.x is
  [ADR-0089](../adr/0089-keep-the-wiki-on-wikijs-2-until-a-named-trigger-fires.md)'s
  second note. The pin is 3.x since
  [ADR-0108](../adr/0108-move-the-wiki-to-wikijs-3-by-export-and-import.md),
  a different image: the next scan rewrites #984 with what 3.x's packages
  carry, or closes it.
- **`ghcr.io/velocidex/velociraptor-server`,
  [#985](https://github.com/Gerrrt/HomeLab/issues/985).** The findings are in
  the Go modules and Go toolchain the server binary was built with, and in the
  image's Alpine musl and zlib. The pinned tag is Velocidex's newest release,
  its `latest` is the same image, and upstream has not rebuilt the tag, so
  there is no bump to take. The fix is the Dependabot bump that follows
  Velocidex's next release. What a finding could be reached through is what
  the compose files publish: on `soc`, 8000, the client frontend, to the
  enrolled endpoints, and 8003, unauthenticated metrics, to the lab's
  Prometheus, with the GUI reachable only through the stack's `caddy`. On
  `scratch`, 8000 and the GUI on 8889.

The scan skips one file, `/usr/local/bin/gosu`, and only in the repositories
[`scripts/gosu-skip.txt`](../../scripts/gosu-skip.txt) lists: `postgres`
([#995](https://github.com/Gerrrt/HomeLab/issues/995)) and
`ghcr.io/immich-app/postgres`
([#980](https://github.com/Gerrrt/HomeLab/issues/980)). On 2026-10-10 every
finding in the official `17.11` and `18.6` was Go's `stdlib` 1.24.6 in that
binary, and 59 of Immich's rows, all four of its stdlib criticals among them,
were the same. No bump will clear them, because gosu's maintainers don't
release for scanner-only CVEs. gosu is the entrypoint's root-to-`postgres`
step, and it runs only when the container starts as uid 0.

That file states the rule, and two checks hold both halves of it:

- **Every service runs a listed image as `999:999`.**
  `check_compose_health.py` fails one that doesn't, because then gosu runs
  and the skip would hide something reachable.
- **The image calls gosu only as root.** `check_gosu_skip.sh` boots each
  pinned image of a listed repository as `999:999`, with a stand-in gosu that
  leaves a marker. It does so twice: a first start on an empty volume, and a
  restart against the cluster that start made, which is every later start
  of a deployed service. Both must come up with no marker. A
  root-started control must leave one. It runs in CI, so a bump that changes
  the entrypoint fails there.

Adding a repository means adding a line to that file with the reason above
it. Both checks then apply to it, with nothing else to change.

---

### The workflows GitHub runs, and the audit's token

Nine workflows run on GitHub's schedule rather than on a timer here:
`cve-scan`, `digests`, `weekly-audit`, `wiki-watch`, `eol-watch`,
`scorecard`, `mutation` and `changelog-fold` weekly, and `state-report` quarterly. A failed
run is its own notification, because GitHub emails it. A schedule that has
stopped firing sends nothing, and GitHub stops a public repository's schedules
after 60 days with no activity. `workflow-state` asks the public API every day
for each workflow's state and its newest finished scheduled run, whatever the
conclusion. `digests` fails on purpose when it finds drift, so "last success"
would be the wrong clock. The job writes `github-workflows.prom`. A new
scheduled workflow must be added to `WORKFLOWS` in
`scripts/collect-workflow-state.py`, and its self-test fails until it is.

The same job carries the expiry of `CLAUDE_CODE_OAUTH_TOKEN`, which the weekly
audit uses. `claude setup-token` issues it for one year, and
`AuditTokenExpiringSoon` fires 30 days before it lapses. To rotate it:

1. On a machine signed in to Claude, run `claude setup-token`.
2. `gh secret set CLAUDE_CODE_OAUTH_TOKEN` and paste the token. Do not put it
   in a file or a commit.
3. In a PR, change `CLAUDE_OAUTH_TOKEN_ISSUED` in
   `scripts/collect-workflow-state.py` to today's date. The alert clears the
   day after converge brings that commit here.
4. `gh workflow run weekly-audit.yml` proves the new token.

Two fine-grained tokens are held by the private repository Gerrrt/audit-sync,
not this one, for its `audit-private-sync.yml`
([ADR-0166](../adr/0166-open-pending-private-findings-from-lemmiwinks.md),
[ADR-0168](../adr/0168-hold-the-ledger-token-in-a-repository-nothing-else-writes.md)):

- `HOMELAB_LEDGER_TOKEN` covers Gerrrt/HomeLab only, with Contents and Pull
  requests read and write. It proposes private ledger numbers here.
- `LEMMIWINKS_ISSUES_TOKEN` covers Gerrrt/Lemmiwinks only, with Issues read
  and write. It opens the `audit <id>` issues there.

Rotate each when GitHub says it is about to expire: issue a new token with the
same scope, run `gh secret set <NAME> -R Gerrrt/audit-sync`, then
`gh workflow run audit-private-sync.yml -R Gerrrt/audit-sync` and check the run
is green. Neither belongs in any repository that a deploy key or a sync can
write to (ADR-0168).

## Install

```bash
make check-timers
```

Then, from the deployment checkout — not a worktree, because the units carry
absolute paths and the installer refuses anywhere else:

```bash
make install-timers
```

That copies the units to `/etc/systemd/system`, creates
`/var/lib/node_exporter/textfile_collector`, writes the threshold declarations
into it, enables every timer, and primes each job by running it once.

`backup-volumes` is deliberately **not** primed: it stops the monitoring stack,
and that is not something to do as a side effect of an install. Run it when you
can watch — see below.

```bash
systemctl list-timers 'homelab-*'
```

### On `trinity`: the sensitive profile

`trinity` has jobs of its own, in their own table and their own directory
(`SENSITIVE_JOBS`, `systemd/sensitive/`), because it is a second host with a
checkout ([#404](https://github.com/Gerrrt/HomeLab/issues/404) step 9).
Its times are its own zone, the house's (`America/Los_Angeles`), not UTC like
the monitoring host's table above
([ADR-0167](../adr/0167-keep-trinity-on-house-time.md)):

| Job | Command | When | Alerts if not seen in |
| --- | --- | --- | --- |
| `backup-sensitive` | `make backup` with `STACK=sensitive` | daily 04:30 | 2 days |
| `backup-library` | `make backup-library` | daily 05:15 | 2 days |
| `converge-sensitive` | `make converge` with `STACK=sensitive` | hourly at :25 | 3 hours |
| `verify-backups-sensitive` | `make verify-backups` with `STACK=sensitive` | daily 06:30 | 2 days |
| `smart-state-sensitive` | `make smart-state-sensitive`, as **root** | daily 08:30 | 2 days |

It runs daily, not weekly like the estate's backup, because it holds the
password vault. Each run also copies the set to `oracle`, the same way the
estate's backup does. Its units name no user and no path, because the build
runbook writes the operator as `<you>`. The installer fills them in from
whoever ran `sudo`, and refuses to install from anywhere but that user's
`~/code/Gerrrt/HomeLab`.

`backup-library` is Immich's library, which no volume set can hold because it
is a bind mount ([ADR-0064](../adr/0064-copy-immichs-library-to-oracle-until-the-off-estate-copy-exists.md)).
It stops nothing, so its timer is `Persistent=true` and catches up a missed
night at boot. It shares the `backups` lock with `backup-sensitive`, so an
overrunning volume backup is waited for rather than raced.

`verify-backups-sensitive` is the monitoring host's `verify-backups` for this
host's sets ([#856](https://github.com/Gerrrt/HomeLab/issues/856)). It
decrypts and reads every retained volume and library set here, then has
`oracle` hash every archive it holds and compares each hash with the set's
MANIFEST. That is where `oracle`'s copies are verified, without a key on
`oracle`. It stops nothing, and it shares the `backups` lock so a prune never
deletes a set it is reading.

`smart-state-sensitive` is the monitoring host's local `smart-state` for
`trinity`'s own disks. In practice that is the boot NVMe: the USB photo disk
at `/srv/immich` sits in an enclosure that passes no SMART through
([`hardware.md`](../hardware.md)).
It runs as root for the same reason, and writes `smart-state-trinity.prom`,
which `SmartStateStale` and the drive rules read like any other host's. It is
not `make smart-state`, because that target also renders the baseline table
that `SmartDriveBadSectors` joins `on(host, slot)`, and a second copy from
`trinity` would put two series on every key. `make smart-state-sensitive` runs
the collector alone, and has no `SKIP`: a `trinity` without `smartmontools`
fails the job and pages `ScheduledJobFailed`.

`converge-sensitive` is the monitoring host's `converge` for the tier
([#533](https://github.com/Gerrrt/HomeLab/issues/533)). It shares the
`backups` lock too, so it never runs `make up` under a quiesced tier. **Before
the install below**, import GitHub's signing key and set report-only mode —
[`converge-the-host.md`](converge-the-host.md#on-trinity) §On trinity steps
1–3 — because the installer primes the job and applying is the default.

Then, from that checkout on `trinity`:

```bash
make install-timers PROFILE=sensitive
```

That writes a `homelab-jobs.prom` on `trinity` that declares only these
five. Every one has a timer: `household-copy` and `household-proof` were
the two human rows until
[ADR-0122](../adr/0122-drop-the-household-copy.md) dropped the household
copy, and the stale-job rules skip both names so a `homelab-jobs.prom`
written before that stays quiet until this rewrites it. The alert rules join
on the job name alone, so a name may appear in only one table, and `--check`
enforces that. The installer primes `backup-library`,
`converge-sensitive`, `verify-backups-sensitive` and `smart-state-sensitive`, which stop nothing, and not `backup-sensitive`, which stops the tier. `make check-timers` checks both
profiles, and `make validate` on `trinity` fails until all of
these timers are installed and match the repository. Converge does not install
units, so a merge that changes one, a comment included, fails it until
`make install-timers PROFILE=sensitive` is run again.

## Prove it end to end

The cheapest real job first:

```bash
sudo systemctl start homelab-backup-firewall.service
```

```bash
journalctl -u homelab-backup-firewall.service -n 50 --no-pager
```

And that the export reached `oracle` — the second half of the listing:

```bash
make backup-firewall ARGS=--list
```

Then check the file it wrote. Every file must be `0644` and the directory
`0755` — Alloy reads them as root with every capability dropped, so it obeys the
mode like anyone else, and a `0600` file is simply invisible to it:

```bash
ls -l /var/lib/node_exporter/textfile_collector/
```

**The check that matters most.** Confirm the label survived the scrape:

```bash
curl -sG 'http://localhost:9090/api/v1/query' --data-urlencode 'query=homelab_job_last_success_timestamp_seconds' | python3 -m json.tool
```

`homelab_job` must be present, and **`exported_job` must not appear anywhere in
that output**. If it does, a `job` label got back into a `.prom` file: Alloy's
relabel rules set `job` on every target from that exporter and the scrape does
not honour conflicting labels, so the file's own value gets renamed and every
alert in `backup.rules.yaml` silently matches nothing.

Then the plumbing around it:

```bash
curl -sG 'http://localhost:9090/api/v1/query' --data-urlencode 'query=node_textfile_scrape_error'
```

```bash
curl -sG 'http://localhost:9090/api/v1/query' --data-urlencode 'query=homelab_job_max_age_seconds'
```

And the log path, in Grafana → Explore → Loki:

```logql
{unit="homelab-backup-firewall.service"}
```

## Make an alert fire without waiting a week

Write an old timestamp in, using the same temp-then-rename dance the wrapper
uses. A scrape that lands inside a non-atomic rewrite reads a truncated file,
which loses that job's metrics and raises `node_textfile_scrape_error`:

```bash
printf 'homelab_job_last_success_timestamp_seconds{homelab_job="backup-firewall"} %s\n' "$(date -d '30 days ago' +%s)" > /var/lib/node_exporter/textfile_collector/backup-firewall.prom.tmp
```

```bash
mv /var/lib/node_exporter/textfile_collector/backup-firewall.prom.tmp /var/lib/node_exporter/textfile_collector/backup-firewall.prom
```

Within a minute the expression is true. Evaluate it directly in **Prometheus →
Graph** rather than waiting out the `for: 30m`:

```promql
(time() - homelab_job_last_success_timestamp_seconds) > on(homelab_job) group_left() homelab_job_max_age_seconds
```

Then put the real value back:

```bash
sudo systemctl start homelab-backup-firewall.service
```

## The expensive one

Do this once, deliberately, while you are watching:

```bash
sudo systemctl start homelab-backup-volumes.service
```

```bash
grep downtime backups/volumes/*/MANIFEST | tail -1
```

> [!CAUTION]
> This stops Prometheus, Alertmanager, Loki, Grafana and Alloy for the length of
> the archive — which stops the `Watchdog` heartbeat along with them. The
> external cron-monitor in [`verify-the-alert-path.md`](verify-the-alert-path.md)
> has a grace period, and **the backup must finish inside it** or you get paged
> at 03:31 every Sunday for a backup that worked.
>
> The normal run is about ninety seconds against a fifteen-minute grace, which is
> comfortable — but check the `downtime` field above against your own monitor's
> grace rather than trusting that sentence. This is the reason
> `homelab-backup-volumes.timer` sets
> `RandomizedDelaySec=0` (as `trinity`'s backup and verify timers do): a randomised start would make the expected gap
> unstateable.

Two more things that look alarming and are not. `InstanceDown` does **not** fire
during a clean stop — it needs actual zero-valued samples for five minutes, and a
stopped scrape produces no samples at all. And Alertmanager's five-minute
`resolve_timeout` means anything that was firing when the stack went down expires
and re-notifies on the way back up, so a duplicate notification after a backup is
expected rather than a second fault.

---

## If something goes wrong

| Symptom | Cause | Fix |
| --- | --- | --- |
| `ScheduledJobNeverRan` right after install | The job has a threshold declared and has never reported a result | Expected for `verify-ca-key-backup` until you first verify the CA key, and for `offsite-copy` until the first visit makes the copy. For anything else, `systemctl start homelab-<job>.service` and read the journal |
| `ScheduledJobStaleCritical` | A job has gone one and a half of its allowance in the `JOBS` table without a success, and never under a day — for a job whose allowance is twice the period, such as a weekly backup, that is three periods — and the `ScheduledJobStale` warning for it has been repeating on the in-house channel unanswered | The same first look as the warning: `systemctl list-timers 'homelab-*'`, then `journalctl -u homelab-<job>.service`. The rows below name the usual cause per job. The page holds the warning back while it is up, so a job that recovers clears both at once |
| `ScheduledJobFailed` or `BackupRetentionStale` for `backup-retention`, or `oracle`'s disk filling | `homelab-backup-gate --retention` failed on `oracle`, or has stopped running | On `oracle`: `systemctl list-timers homelab-backup-retention.timer`, then `journalctl -u homelab-backup-retention.service`. The backup runs cannot delete there, so nothing else frees that disk ([ADR-0204](../adr/0204-let-the-backup-keys-add-to-oracle-and-never-delete.md)) |
| `OffsiteCopyStale` | Ninety days since the newest sets were last copied to the offsite drive, the spare `HOUSEHOLD` drive ([ADR-0132](../adr/0132-carry-the-offsite-copy-on-the-spare-drive.md)), and proved there | Bring it back, mount it and run `make backup-offsite DEST=…` — [`copy-the-backups-offsite.md`](copy-the-backups-offsite.md). `--list`, `--verify-only` and `--prune` do not clear it, on purpose |
| `CaKeyBackupUnproven` | No offline copy of `certificates/ca-key.pem` has been proved in ninety days — or ever, or not since the CA was re-minted, which the fingerprint label tells apart | Mount the medium and `make certs-verify-backup KEY=…` ([`back-up-the-ca-key.md`](back-up-the-ca-key.md)). After a re-mint, copy the new key there first; the old copy is refused |
| `ScheduledWorkflowDisabled` | GitHub stopped a workflow's schedule after 60 days with no repository activity, or someone turned it off | `gh workflow enable <file>`. Nothing ran in the gap, so run it once by hand too: `gh workflow run <file>` |
| `ScheduledWorkflowStale` | The workflow is enabled but no scheduled run has finished within its allowance: nine days for a weekly one, ninety-four for `state-report` | Open its page under Actions. A run stuck *queued* is a GitHub Actions incident; no runs at all means the `cron:` line has changed or gone. A failing run does not cause this alert |
| `AuditTokenExpiringSoon` | `CLAUDE_CODE_OAUTH_TOKEN` is within 30 days of its one-year expiry, or past it | Rotate it as [The workflows GitHub runs, and the audit's token](#the-workflows-github-runs-and-the-audits-token) says. The alert clears only once the date in `collect-workflow-state.py` changes |
| `ScheduledJobMetricsAbsent` | Nothing from the textfile directory has reached Prometheus in six hours | This is the whole directory, not one file — check Alloy is up and the directory still exists. A single malformed file shows as `node_textfile_scrape_error 1` and costs only that file |
| One job's series missing, `node_textfile_scrape_error` is 1 | That job's `.prom` failed to parse — a truncated write, or something wrote it without the temp-then-rename | The other files are unaffected. Re-run the job; if it recurs, something is writing the file directly instead of through `run-scheduled.sh` |
| Every `homelab_job_*` series missing, no scrape error | The `textfile` block in `config.alloy` is not reading the right path | It must carry the `ALLOY_ROOTFS` prefix (`/rootfs` in the container). `rootfs_path` does **not** apply to that argument, and a wrong path reports an empty directory rather than an error |
| A metric exists but no alert can fire | `exported_job` in the query output | A `job` label got into a `.prom` file. Fix the label name in `run-scheduled.sh` |
| `homelab_job_last_exit_code` is 75 | The job never started — another job held its lock for the full wait | Expected if a `--verify-only` run collided with a long backup. Persistent means a job is hanging: check `systemctl list-units 'homelab-*'` |
| `backup-firewall` exits 1 with *off-host copy FAILED* | `oracle` is down, its host key is not in `robo`'s `known_hosts`, or this host's key is not authorised there | The export was written locally and is intact. Repair the path to `oracle` — [`restore-the-firewall.md`](restore-the-firewall.md) §0 — and the next run copies every file that never left |
| `backup-volumes` exits 1 with *off-host copy FAILED* | The same three causes, or `oracle` ran out of room | The set was written and verified here and the stack is up. Repair the path, then `make backup ARGS=--copy-only` — it copies every set `oracle` lacks without stopping the stack, and the next weekly run would do the same |
| `verify-backups` exits 1 naming a set on `oracle` as *missing* or *differs* | The copy of that set never landed, was removed, or its bytes no longer hash to the manifest | Every local set still decrypts, or the message would say so first. *Missing*: `make backup ARGS=--copy-only`. *Differs*: nothing removes it for you — look at it, `rm -rf` that one directory on `oracle`, then the same command. [`restore-the-stack.md`](restore-the-stack.md) §0 |
| `backup-nas` exits 1 | The message says which: *cannot reach* means SSH is off on `smaug`, the `99 → 40:22` pass is out of position, or the key or host key is missing; *newest snapshot … is N hours old* means the periodic task on `smaug` has stopped; *tar could not read* means a media service wrote a file `frodo` cannot read | Nothing is stopped on either side and the last complete set is intact. [`build-the-nas.md`](build-the-nas.md) §6.2 is the setup this checks against, and names the fallback for the third case. A snapshot named in the *future* means `NAS_SNAPSHOT_TZ` is not `smaug`'s zone |
| `backup-wiki` exits 1 | The message says which: *cannot reach* is `oracle` or the ssh path, the same three causes as `backup-firewall`'s; *not accepting connections* means `wiki-db` is not up on `oracle`; *pg_dump on oracle failed* carries Postgres's own message | Nothing is stopped on either side and the last complete set is intact. [`stacks/wiki/README.md`](../../stacks/wiki/README.md) is the stack; `docker ps --filter name=wiki-` on `oracle` is the first look |
| `dashboards-drift` exits 1 | Grafana holds a dashboard edit that is not committed | Not a fault. Run `make dashboards-export`, read `git diff`, commit it. If the diff is empty but the job still fails, Grafana is down or `make render` has never run here |
| `loki-coverage` exits 1 | A Loki alerting rule cannot see a host that is producing exactly the lines it hunts | Not an outage — nothing is broken, but an alert cannot fire for that host, which is how [#261](https://github.com/Gerrrt/HomeLab/issues/261) went unnoticed. The FAIL line names the rule, the host and the log type the lines are arriving under; the fix is usually an `or` branch on the rule for that host's stream. A `WARN` does not fail the job. It is either the latent form, where nothing matches today and the rule cannot reach the host or reaches it only through a file that is not its system log, or `all outside the labels the rule selects there`: check that the rule leaves those lines out on purpose |
| `firewall-claims` exits 1 | A segmentation claim in `docs/firewall-claims.yaml` no longer matches the running ruleset | Not an outage, and the firewall is not the thing that is wrong — a document is. The FAIL line names the interface, the segment and the direction: *now reaches X* means a block was removed or a VLAN was added, *no longer reaches X* means a block landed and the prose still describes the world before it. Re-derive with `scripts/check_firewall_claims.py --derive`, then move the prose that cites it — `docs/network.md` and `docs/security.md`. Never edit an ADR in place: [ADR-0001](../adr/0001-record-architecture-decisions.md) makes them immutable, so a stale one gets a marked amendment or a superseding ADR |
| `pf-hygiene` fails | The firewall's ruleset could not be read: ssh to the gate failed, the gate refused `pf-counters` (install the current gate with `make firewall-gate`), or a rule is one the parser cannot read, which stops the run rather than passing | Not an outage. `make pf-hygiene` gives the same read with its reason. A shadowed rule does not fail the job: it is `PfRuleShadowed` ([ADR-0181](../adr/0181-find-shadowed-and-unused-firewall-rules.md)) |
| `network-inventory` exits 1 | A device the firewall sees is not where `docs/network.md` says: *undocumented* is an address outside every DHCP pool that no row holds, and *different* is a documented address answered by another vendor's hardware | Not an outage. Read the line in the journal (`journalctl -u homelab-network-inventory`): it names the segment, the address and the OUI. A device that belongs gets its row in `network.md`, with the OUI only ([`security.md`](../security.md#what-this-repository-deliberately-does-not-publish)). One that does not belong is the finding. Exit 2 means the gate refused `arp-table`: install the current gate with `make firewall-gate` ([ADR-0157](../adr/0157-diff-the-firewalls-neighbours-against-network-md.md)) |
| `smart-state` exits 1 | A local disk failed SMART, or smartctl could not read one | `SmartDriveUnhealthy` is the firmware's own verdict and means replace the drive, not investigate a counter. `SmartDriveSpareLow` compares against the threshold the drive publishes for itself. A `SKIP` line is not a failure — it means smartctl is absent, or a human ran a root job by hand |
| `smart-state-remote` exits 1 | `morpheus` could not be read over SSH | The warning line carries ssh's own message — `Permission denied (publickey)` means the key or the user is wrong, `No route to host` means the firewall is unreachable. This job runs as `robo` and uses the same key as `backup-firewall`, so if that job is also failing the cause is shared |
| `pkg-state` exits 1 | `morpheus` could not be read, or its catalogue fetch failed | The message carries ssh's or pkg's own words. A catalogue fetch needs the firewall to reach its update servers, so a WAN outage looks exactly like this and is not a fault in the collector — check `GatewayDown` before investigating. It runs as `robo` with the same key as `backup-firewall`, so if that is failing too the cause is shared |
| `silence-state` exits 1 | Alertmanager could not be read on loopback, or answered something that is not a silence list | The previous `alertmanager-silences.prom` is left in place, so the last known silences stay served and a silence deleted during the outage looks alive until the next successful run — by design, because an empty file would read as "no silences". `docker ps` for the container, then `make silence-state` by hand |
| `prune-images` exits non-zero | `docker image prune` or `docker volume prune` failed, or the `backups` lock was held for the whole 900s wait | The journal line says which. A lock timeout means a backup or converge ran long, and the next week's run catches up. Anything else, run `make prune-images` by hand and read Docker's error. Until it runs, unused images accumulate at a few gigabytes a week, and `HostDiskWillFillIn24h` and `HostDiskCritical` are the backstop |
| `check-versions` exits 1 | A document names an OS version the host is not running | Not an outage — nothing is broken. Read the FAIL lines: each names the document, the cell and what the host reports. Correct the document; the box is the source of truth. A `SKIP` for `morpheus` instead means `sysDescr` is not reaching Prometheus, which is a collection fault rather than a clean bill of health |
| `docker info` fails only under systemd | The unit is missing `SupplementaryGroups=docker` | A login shell picks the group up from `/etc/group` and a unit does not, which is why this never reproduces by hand |
| Timers exist but never fire | `WantedBy=timers.target` missing, or the timers were never enabled | `systemctl list-timers 'homelab-*'` shows nothing; re-run `make install-timers` |
| `ScheduledJobMetricsAbsent` fires and nothing else in `backup.rules.yaml` ever has | This step was never run at all | `systemctl list-unit-files 'homelab*'` reports *0 unit files* and `/var/lib/node_exporter/textfile_collector` does not exist. The other rules here join against a series `--install` writes, so none of them can fire — that alert is the only one that can, and it is doing its job ([#215](https://github.com/Gerrrt/HomeLab/issues/215)). Run `make install-timers` |
| `converge` fails every hour with a signature error | GitHub's signing key was never imported into `robo`'s keyring, so nothing on this host can verify | The one-time import in [`converge-the-host.md`](converge-the-host.md) §Set it up. Every other job here is unaffected |
| `refusing to install from …` | You are in a worktree or a second clone | The units hardcode the deployment path. Install from `/home/robo/code/Gerrrt/HomeLab` |
| `make check-timers` fails with *installed but not as committed* | A unit changed in the repository after the last `--install` | Re-run `sudo ./scripts/install-timers.sh --install` (or `make install-timers PROFILE=sensitive` on `trinity`) |
| `make check-timers` fails with *installed here but in no row of the … table* | A job's row lost its unit, or left the table, after its timer was installed. `--install` and `--uninstall` act only on the rows the table has, so the old timer stays enabled and runs. `homelab-restore-drill.timer` can be one: it was installed before [ADR-0206](../adr/0206-encrypt-the-backups-to-keys-no-host-holds.md) took its timer away | If the row went on purpose, run the commands the check prints under the line: `sudo systemctl disable --now` the timer, `sudo rm -f` its `.timer` and `.service`, then `sudo systemctl daemon-reload`. Neither `--install` nor `--uninstall` removes it for you. On `trinity` the check expects the agent's `homelab-patch-state` and `homelab-prune-images` (`SENSITIVE_AGENT_UNITS` in the script) and does not list them; if a checkout from before 2026-12-29 does, leave them installed |
| `make validate` fails on the schedule | A cadence and its threshold disagree | `make check-timers` names the job and both numbers. Fix the `JOBS` table or the `.timer`, not the alert |
| `make validate` fails with *no `homelab-*` units are installed* | The stack is running on this host but the schedule was never installed | Exactly the condition above, caught before an alert has to. Only a host running the stack is asked; a laptop with the repository checked out skips it |

## Removing it

```bash
sudo ./scripts/install-timers.sh --uninstall
```

The `.prom` files are left in place on purpose. Deleting them would make every
job look like it had *never run* rather than like it had *stopped being
scheduled*, and those are different findings.
