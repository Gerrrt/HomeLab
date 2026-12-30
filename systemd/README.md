# systemd

[![systemd](https://img.shields.io/badge/systemd-timers-30363d?style=plastic)](https://www.freedesktop.org/software/systemd/man/latest/systemd.timer.html)
[![installed by](https://img.shields.io/badge/installed%20by-make%20install--timers-30363d?style=plastic)](../scripts/install-timers.sh)
[![checked by](https://img.shields.io/badge/checked%20by-make%20check--timers-30363d?style=plastic)](../scripts/install-timers.sh)

The schedule. Every unit in `systemd/`, `sensitive/` and `agent/` is a
`.service` and `.timer` pair (`host/` and `kick/`, below, are not schedules),
and they are what stop backups, proofs and deployment being things someone has to remember
([#77](https://github.com/Gerrrt/HomeLab/issues/77)). Two rules make that hold:

- **A job that stops running pages.** On the monitoring host and `trinity`,
  each job in that host's table runs through `run-scheduled.sh` and reports its outcome as
  `homelab_job_*` metrics. The alert rules fire on a job going *stale* as well
  as on one that failed, so a dead timer is as loud as a broken script. Agent
  hosts, and the two agent units on `trinity`, work differently; see
  [below](#on-agent-hosts).
- **The table, the units and the alerts agree.** The schedule is a table in
  [`scripts/install-timers.sh`](../scripts/install-timers.sh), with each
  job's staleness threshold beside it. `make check-timers` fails when a unit
  exists without a row, a row without a unit, or a threshold is less than
  twice its timer's period, so one late run never pages. That table and
  check cover `systemd/` and `sensitive/`; agent units are rows in
  `install-agent-collectors.sh` instead, which `make check-timers` does not read.

Times are the host's local time. That is UTC on the monitoring host and
the Packer-built guests, except `ragnarok`, which has been on
`America/Los_Angeles` since 2026-12-13 and runs none of these units. It is
Pacific on `Saruman`, whose agent units below run in its zone. `trinity`
keeps the house's zone, `America/Los_Angeles`, so that its quiet window and its night-time jobs follow the household through
daylight saving ([ADR-0167](../docs/adr/0167-keep-trinity-on-house-time.md)). The full procedure, and what to do when a
job goes stale, is
[`docs/runbooks/schedule-maintenance.md`](../docs/runbooks/schedule-maintenance.md).

## The five directories

| Directory | Host | Installed by | Runs through |
| --- | --- | --- | --- |
| `systemd/` | `prometheus`, the monitoring host | `make install-timers` | `scripts/run-scheduled.sh`, from the deployment checkout |
| [`sensitive/`](sensitive) | `trinity` | `make install-timers PROFILE=sensitive` | the same, with `@DEPLOY_ROOT@` and `@RUN_USER@` filled in at install |
| [`agent/`](agent) | each agent host, by what it can run | `make install-agent-collectors AGENT=user@host` | a collector copied to `/usr/local/bin`; it needs no checkout on the host |
| [`host/`](host) | `prometheus`, `trinity` for two of them, and `oracle` for one | `make install-host-units` (`PROFILE=sensitive` on `trinity`, `PROFILE=wiki` on `oracle`) | nothing: not a schedule. On `prometheus`, Docker waits for `10.0.99.20` ([ADR-0105](../docs/adr/0105-hold-docker-until-the-monitoring-hosts-address-exists.md)). There and on `trinity`, `DOCKER-USER` drops conntrack-INVALID packets after every Docker start ([ADR-0153](../docs/adr/0153-drop-conntrack-invalid-packets-in-docker-user.md)), and on all three `docker-.scope.d/10-homelab-no-swap.conf` denies swap to every container, which compose's `memswap_limit` does only until the next `daemon-reload`. On `prometheus` alone, `homelab-host-firewall` loads an nftables table of its own, `inet homelab_host`, from `homelab-host-firewall.nft`: the installer puts it in place without starting it, and it runs in log mode until `MODE=enforce`. It has run there in log mode since 2026-12-29 ([ADR-0203](../docs/adr/0203-fence-prometheus-with-an-nftables-table-of-its-own.md), [`restore-the-stack.md`](../docs/runbooks/restore-the-stack.md#fence-the-host)) |
| [`kick/`](kick) | `prometheus`, and `trinity` | `scripts/install-deploy-kick.sh --install` (`--profile sensitive` on `trinity`) | nothing: not a schedule. A listener holds the deploy-ping subscription and touches a file; a path unit then starts the host's own converge unit two minutes later ([ADR-0159](../docs/adr/0159-kick-converge-from-a-ci-green-ping.md)) |

The estate's units name the deployment checkout's absolute path, because the
live stack runs from that checkout and nowhere else, and `install-timers.sh
--install` refuses to run from any other directory. A worktree is for
editing units, not installing them.

## On the monitoring host

<!-- BEGIN GENERATED timers:monitoring (make docs; edit the units, not this table) -->
| Unit | When | Does |
| --- | --- | --- |
| `homelab-backup-firewall` | daily 04:30 | Export and encrypt the pfSense configuration |
| `homelab-backup-nas` | Saturday 03:30 | Pull the media tier's state off smaug from its newest snapshot |
| `homelab-backup-switch` | daily 09:45 | Export and encrypt neo's RouterOS configuration |
| `homelab-backup-volumes` | Sunday 03:30 | Quiesce the observability stack and archive its volumes |
| `homelab-backup-wiki` | daily 04:45 | Pull a dump of the wiki's database off oracle |
| `homelab-ca-key-state` | daily 09:30 | Record the CA key's fingerprint and last proof |
| `homelab-check-versions` | Wednesday 06:45 | Check documented OS versions against the running hosts |
| `homelab-converge` | hourly, at :25 | Converge this host onto the main branch |
| `homelab-dashboards-drift` | daily 07:30 | Check for unexported Grafana dashboard edits |
| `homelab-firewall-claims` | daily 08:15 | Check firewall claims against the running ruleset |
| `homelab-gateway-state` | every 15 min | Collect gateway state from the firewall |
| `homelab-loki-coverage` | daily 07:45 | Check Loki rules can see every host they are about |
| `homelab-network-inventory` | daily 08:20 | Check network.md's hosts against the firewall's ARP table |
| `homelab-patch-state` | daily 08:00 | Collect this host's package patch state |
| `homelab-pf-hygiene` | every 15 min, at :07 | Count each firewall rule's packets and find shadowed rules |
| `homelab-pkg-state` | daily 09:00 | Collect package state from morpheus over SSH |
| `homelab-port-state` | every 15 min, at :10 | Collect whether containers hold their published ports |
| `homelab-prune-images` | Monday 04:00 | Remove Docker images and anonymous volumes no container uses |
| `homelab-recipient-state` | daily 09:15 | Record which age recipients can open the secrets |
| `homelab-silence-state` | every 15 min, at :05 | Collect Alertmanager's silences as metrics |
| `homelab-smart-state-remote` | daily 08:45 | Collect SMART health from morpheus over SSH |
| `homelab-smart-state` | daily 08:30 | Collect SMART health for this host's disks |
| `homelab-snmp-verify` | Wednesday 06:30 | Verify every SNMP device answers to its community |
| `homelab-verify-backups` | daily 05:30 | Re-verify every stored backup set against what was written |
| `homelab-workflow-state` | daily 10:00 | Check GitHub is still running the scheduled workflows |
<!-- END GENERATED timers:monitoring -->

`homelab-converge` fetches `main`, checks its signature and CI, and deploys it.
It applies what it fetches unless `/etc/default/homelab-timers` holds
`HOMELAB_CONVERGE_APPLY=0`, which makes it report-only. The installer does not
set that, so to start in report-only mode, add the line before installing.
`prometheus` and `trinity` both apply. See
[`converge-the-host.md`](../docs/runbooks/converge-the-host.md).

`secrets-verify-backup` and `certs-verify-backup` have no timer on purpose:
each needs a person to mount removable media. They get a deadline and an alert
instead.

## On `trinity`

These times are Pacific, the house's: 04:30 here is 12:30 UTC in winter and
11:30 in summer.

<!-- BEGIN GENERATED timers:sensitive (make docs; edit the units, not this table) -->
| Unit | When | Does |
| --- | --- | --- |
| `homelab-backup-library` | daily 05:15 | Archive Immich's library and copy it to oracle |
| `homelab-backup-sensitive` | daily 04:30 | Quiesce the sensitive tier and archive its volumes |
| `homelab-converge-sensitive` | hourly, at :25 | Converge trinity's sensitive tier onto the main branch |
| `homelab-smart-state-sensitive` | daily 08:30 | Collect SMART health for trinity's disks |
| `homelab-verify-backups-sensitive` | daily 06:30 | Verify trinity's backup sets still decrypt, and oracle's copies still match |
<!-- END GENERATED timers:sensitive -->

`homelab-converge-sensitive` applies or only reports by the same setting, read
on `trinity`. `homelab-smart-state-sensitive` reads `trinity`'s NVMe as
root, because the photo disk's enclosure passes no SMART data.

`trinity` also runs two units from [`agent/`](agent), `homelab-patch-state` and
`homelab-prune-images`, put there by `install-agent-collectors.sh`. They are
not in the table above, and the next section is how they behave.

## On agent hosts

These units need no checkout on the host, so they emit no `homelab_job_*`
metrics. Some agent hosts have none; the lab guests that run a stack, `eden`
among them, have one for that stack. Do not count on their `Documentation=`
lines resolving: each is a `file://` path into a checkout under `/home/robo`,
`/home/atreus` or `/home/garnet`, which the host may not have. Read the part after
`HomeLab/` as a path in this repository (audit 2026-12-21, F1232).
Each collector's own output is watched instead: an alert fires when a host that
*was* reporting stops, mostly a `*StateStale` rule on the age of its `.prom`.
`homelab-zeek-mirror` and `homelab-prune-images` write no `.prom` and are not
collectors: `zeek-mirror-state` reports on the first, and nothing watches the
second. `install-agent-collectors.sh` installs only the collectors a host can
run. Each one it cannot run is a FAIL and the run exits 1, so a run without
`--only` ends red on every host; the runbooks install each collector by name
with `--only`.

Three agent units share a name with the monitoring host's: `homelab-patch-state`,
`homelab-smart-state` and `homelab-prune-images`. Both installers write the same
path under `/etc/systemd/system`, so `install-agent-collectors.sh` refuses a
host that already holds the estate's unit of a name it would install. Agent
collectors do not go on the monitoring host.

The two exceptions are `homelab-zeek-archive-prune` on `fenrir` (#850) and
`homelab-backup-retention` on `oracle` (ADR-0204). The installer ships
`run-scheduled.sh` with each as `/usr/local/bin/homelab-run-scheduled`.
`fenrir`'s outcome goes to the lab's Prometheus, which has `ScheduledJob*`
rules for it in `stacks/lab/prometheus/rules/lab.rules.yaml`, and `oracle`'s
to the estate's, where `ScheduledJobFailed` reads its exit code and
`BackupRetentionStale` its last success.

| Unit | When | Where it runs | Reports |
| --- | --- | --- | --- |
| `homelab-patch-state` | daily 08:00 | every Linux agent host | apt patch state |
| `homelab-smart-state` | daily 08:30 | hosts with disks to read | SMART health |
| `homelab-prune-images` | Monday 04:00 | Docker hosts it has been installed on | Removes unused images |
| `homelab-drift-check` | daily 06:30 | `oracle` | The wiki's drift check |
| `homelab-backup-retention` | daily 08:15 | `oracle` | Ages out the off-host copies the backup keys cannot delete ([ADR-0204](../docs/adr/0204-let-the-backup-keys-add-to-oracle-and-never-delete.md)); `homelab_job_*` to the estate |
| `homelab-container-state` | every 15 min | `oracle` | When each wiki container was created, which is the stack's last deploy |
| `homelab-pve-version` | daily 08:15 | `Saruman`, `gandalf` | The Proxmox VE version |
| `homelab-cert-expiry` | daily 08:30 | `Saruman` | When its own `:8006` certificate and the iLO's expire ([#857](https://github.com/Gerrrt/HomeLab/issues/857)) |
| `homelab-lab-cert-expiry` | daily 08:30 | `alexander` | When the lab's leaf expires, as Grafana and the ingest proxy serve it |
| `homelab-pve-firewall-state` | every 5 min | `Saruman`, `gandalf` | Whether the Proxmox firewall is on |
| `homelab-guest-state` | every 10 min | `Saruman`, `gandalf` | Which guests are running |
| `homelab-guest-disk-state` | every 10 min | `Saruman` | How full the guests' filesystems are |
| `homelab-wazuh-manager-state` | every 5 min | `odin` | The Wazuh manager's agents, queues and dropped events ([#1038](https://github.com/Gerrrt/HomeLab/issues/1038)) |
| `homelab-guest-service-state` | every 5 min | `Saruman` | Whether the named lab services are healthy ([#858](https://github.com/Gerrrt/HomeLab/issues/858)), and whether a lab alert has gone unattended (ADR-0151) |
| `homelab-range-state` | every 5 min | `gandalf` | The range host's own controls: ingress barrier and forwarding ([ADR-0126](../docs/adr/0126-monitor-gandalf-now-that-it-stays-on.md)) |
| `homelab-thin-pool-state` | every 10 min | `Saruman`, `gandalf` | How full the LVM-thin pools are; `gandalf` has none and reports 0 pools |
| `homelab-iso-store-state` | daily 04:30 | `Saruman` | The ISO store against the repository's checksums |
| `homelab-zeek-mirror` | 2 min after boot, then every minute | `Saruman` | Builds the `tc` mirror of the lab bridge to `fenrir`, and re-applies it every minute |
| `homelab-zeek-mirror-state` | every 5 min | `Saruman` | Whether that mirror carries packets |
| `homelab-zeek-archive-prune` | daily 03:17 | `fenrir` | Deletes Zeek archive files past their retention; `homelab_job_*` to the lab |
| `homelab-appliance-state` | 5 min after boot, then hourly | `fenrir` | Whether the guest is still the appliance its runbook leaves: one 0-or-1 per check, to the lab ([#1577](https://github.com/Gerrrt/HomeLab/issues/1577)) |
| `homelab-hardening-state` | 5 min after boot, then hourly | `Saruman` | Whether the hypervisor is still as `harden-saruman.md` and ADR-0107 leave it: one 0-or-1 per check, to the estate |
| `homelab-wazuh-posture-state` | hourly | `odin` | Each Wazuh agent's SCA score and open vulnerabilities by severity, to the lab; counts only, the findings stay in the SOC |
| `homelab-pbs-task-state` | hourly at :17 | `golem` | What PBS last did: each verify, prune and garbage-collection job's outcome, and the snapshots by verify state ([#485](https://github.com/Gerrrt/HomeLab/issues/485)) |
| `homelab-pi-throttle` | every 5 min | `heimdall` | The Raspberry Pi's under-voltage and throttle flags, from `vcgencmd get_throttled`, into Debian's textfile directory |
| `homelab-wifi-signal` | every 5 min | `heimdall` | The Wi-Fi signal level and link quality, from `/proc/net/wireless`, into Debian's textfile directory |

## Adding a timer

1. Write the script, and give it a `make` target.
2. Add a `.service` and `.timer` pair here, in the directory for its host.
   An estate service's `ExecStart` goes through `run-scheduled.sh`.
3. Add its row, with a staleness threshold, to `install-timers.sh` (or a
   collector row to `install-agent-collectors.sh`).
4. Run `make docs`. The monitoring host's and `trinity`'s tables above are
   written from each timer's `OnCalendar=` and its service's `Description=`,
   so that line is what the README says the job does; `make docs-check` fails
   until they agree. The agent table is written by hand: `make docs-check`
   fails only when a unit is missing from it, so add its row yourself.
5. Run `make check-timers`, then install it on the host.
