# systemd

[![systemd](https://img.shields.io/badge/systemd-timers-30363d?style=plastic)](https://www.freedesktop.org/software/systemd/man/latest/systemd.timer.html)
[![installed by](https://img.shields.io/badge/installed%20by-make%20install--timers-30363d?style=plastic)](../scripts/install-timers.sh)
[![checked by](https://img.shields.io/badge/checked%20by-make%20check--timers-30363d?style=plastic)](../scripts/install-timers.sh)

The schedule. Every unit here is a `.service` and `.timer` pair, and they are
what stop backups, proofs and deployment being things someone has to remember
([#77](https://github.com/Gerrrt/HomeLab/issues/77)). Two rules make that hold:

- **A job that stops running pages.** On the monitoring host and `trinity`,
  each scheduled job runs through `run-scheduled.sh` and reports its outcome as
  `homelab_job_*` metrics. The alert rules fire on a job going *stale* as well
  as on one that failed, so a dead timer is as loud as a broken script. Agent
  hosts work differently; see [below](#on-agent-hosts).
- **The table, the units and the alerts agree.** The schedule is a table in
  [`scripts/install-timers.sh`](../scripts/install-timers.sh), with each
  job's staleness threshold beside it. `make check-timers` fails when a unit
  exists without a row, a row without a unit, or a threshold is less than
  twice its timer's period, so one late run never pages.

Times are the host's local time. The full procedure, and what to do when a
job goes stale, is
[`docs/runbooks/schedule-maintenance.md`](../docs/runbooks/schedule-maintenance.md).

## The five directories

| Directory | Host | Installed by | Runs through |
| --- | --- | --- | --- |
| `systemd/` | `prometheus`, the monitoring host | `make install-timers` | `scripts/run-scheduled.sh`, from the deployment checkout |
| [`sensitive/`](sensitive) | `trinity` | `make install-timers ARGS="--profile sensitive"` | the same, with `@DEPLOY_ROOT@` and `@RUN_USER@` filled in at install |
| [`agent/`](agent) | each agent host, by what it can run | `make install-agent-collectors AGENT=user@host` | a collector copied to `/usr/local/bin`; an agent host has no checkout |
| [`host/`](host) | `prometheus`, and `trinity` for one unit | `make install-host-units` (`PROFILE=sensitive` on `trinity`) | nothing: not a schedule. On `prometheus`, Docker waits for `10.0.99.20` ([ADR-0105](../docs/adr/0105-hold-docker-until-the-monitoring-hosts-address-exists.md)). On both, `DOCKER-USER` drops conntrack-INVALID packets after every Docker start ([ADR-0153](../docs/adr/0153-drop-conntrack-invalid-packets-in-docker-user.md)) |
| [`range/`](range) | `gandalf` | by hand, [`build-the-playground.md`](../docs/runbooks/build-the-playground.md) §7 | `scripts/ragnarok-stop.sh`, copied to `/usr/local/sbin`. Stops the attack VM `ragnarok` at its deadline, checked every minute ([ADR-0125](../docs/adr/0125-keep-gandalf-on-and-stop-ragnarok-on-a-timer.md)); it reports nothing until [#1651](https://github.com/Gerrrt/HomeLab/issues/1651) |

The estate's units name the deployment checkout's absolute path, because the
live stack runs from that checkout and nowhere else, and `install-timers.sh
--install` refuses to run from any other directory. A worktree is for
editing units, not installing them.

## On the monitoring host

| Unit | When | Does |
| --- | --- | --- |
| `homelab-converge` | hourly, at :25 | Fetches `main`, checks its signature and CI, deploys it. Installs report-only; see [`converge-the-host.md`](../docs/runbooks/converge-the-host.md) |
| `homelab-backup-firewall` | daily 04:30 | Exports and encrypts `morpheus`'s pfSense config |
| `homelab-backup-switch` | daily 09:45 | Exports and encrypts `neo`'s RouterOS config |
| `homelab-backup-wiki` | daily 04:45 | Pulls a dump of the wiki's database off `oracle` |
| `homelab-verify-backups` | daily 05:30 | Proves every stored backup set still decrypts |
| `homelab-backup-nas` | Saturday 03:30 | Pulls the media tier's state off `smaug`'s newest snapshot |
| `homelab-backup-volumes` | Sunday 03:30 | Quiesces the observability stack and archives its volumes |
| `homelab-prune-images` | Monday 04:00 | Removes Docker images no container uses |
| `homelab-dashboards-drift` | daily 07:30 | Looks for Grafana edits not yet exported to the repo |
| `homelab-loki-coverage` | daily 07:45 | Checks every Loki rule can see the hosts it is about |
| `homelab-patch-state` | daily 08:00 | This host's apt patch state |
| `homelab-firewall-claims` | daily 08:15 | `docs/firewall-claims.yaml` against the live ruleset |
| `homelab-network-inventory` | daily 08:20 | `docs/network.md`'s hosts against the firewall's ARP table and DHCP pools |
| `homelab-smart-state` | daily 08:30 | SMART health for this host's disks |
| `homelab-smart-state-remote` | daily 08:45 | SMART health from `morpheus`, over SSH |
| `homelab-pkg-state` | daily 09:00 | `morpheus`'s package state, over SSH |
| `homelab-recipient-state` | daily 09:15 | Which age recipients can open the secrets, and when each was proved |
| `homelab-ca-key-state` | daily 09:30 | The CA key's fingerprint, and when its offline copy was last proved |
| `homelab-gateway-state` | every 15 min | The firewall's view of its uplinks, its DDNS record and its GUI certificate's expiry |
| `homelab-silence-state` | every 15 min, at :05 | Alertmanager's silences, as metrics |
| `homelab-port-state` | every 15 min, at :10 | Whether each container holds the ports and networks it was created with |
| `homelab-snmp-verify` | Wednesday 06:30 | Every SNMP device answers to its current credential |
| `homelab-check-versions` | Wednesday 06:45 | The documented OS versions against what the hosts report |

`secrets-verify-backup` and `certs-verify-backup` have no timer on purpose:
each needs a person to mount removable media. They get a deadline and an alert
instead.

## On `trinity`

| Unit | When | Does |
| --- | --- | --- |
| `homelab-converge-sensitive` | hourly, at :25 | Converges the sensitive tier onto `main`, report-only until switched on |
| `homelab-backup-sensitive` | daily 04:30 | Quiesces the tier and archives its volumes |
| `homelab-backup-library` | daily 05:15 | Archives Immich's library and copies it to `oracle` |
| `homelab-verify-backups-sensitive` | daily 06:30 | Proves every volume and library set still decrypts, and `oracle`'s copies still hash to their MANIFESTs |
| `homelab-smart-state-sensitive` | daily 08:30 | Reads SMART from `trinity`'s NVMe, as root (the photo disk's enclosure passes none) |

## On agent hosts

An agent host has no checkout, so these units emit no `homelab_job_*` metrics.
Each collector's own output is watched instead: an alert fires when a host that
*was* reporting stops. `install-agent-collectors.sh` installs only the
collectors a host can run, and reports the rest as skipped.

Three agent units share a name with the monitoring host's: `homelab-patch-state`,
`homelab-smart-state` and `homelab-prune-images`. Both installers write the same
path under `/etc/systemd/system`, so `install-agent-collectors.sh` refuses a
host that already holds the estate's unit of a name it would install. Agent
collectors do not go on the monitoring host.

The one exception is `homelab-zeek-archive-prune` on `fenrir` (#850). The
installer ships `run-scheduled.sh` with it as `/usr/local/bin/homelab-run-scheduled`,
and its outcome goes to the lab's Prometheus, which has `ScheduledJob*` rules
for it in `stacks/lab/prometheus/rules/lab.rules.yaml`.

| Unit | When | Where it runs | Reports |
| --- | --- | --- | --- |
| `homelab-patch-state` | daily 08:00 | every Linux agent host | apt patch state |
| `homelab-smart-state` | daily 08:30 | hosts with disks to read | SMART health |
| `homelab-prune-images` | Monday 04:00 | hosts that run Docker | Removes unused images |
| `homelab-drift-check` | daily 06:30 | `oracle` | The wiki's drift check |
| `homelab-container-state` | every 15 min | `oracle` | When each wiki container was created, which is the stack's last deploy |
| `homelab-pve-version` | daily 08:15 | `Saruman` | The Proxmox VE version |
| `homelab-cert-expiry` | daily 08:30 | `Saruman` | When its own `:8006` certificate and the iLO's expire ([#857](https://github.com/Gerrrt/HomeLab/issues/857)) |
| `homelab-lab-cert-expiry` | daily 08:30 | `alexander` | When the lab's leaf expires, as Grafana and the ingest proxy serve it |
| `homelab-pve-firewall-state` | every 5 min | `Saruman` | Whether the Proxmox firewall is on |
| `homelab-guest-state` | every 10 min | `Saruman` | Which guests are running |
| `homelab-guest-disk-state` | every 10 min | `Saruman` | How full the guests' filesystems are |
| `homelab-wazuh-manager-state` | every 5 min | `odin` | The Wazuh manager's agents, queues and dropped events ([#1038](https://github.com/Gerrrt/HomeLab/issues/1038)) |
| `homelab-guest-service-state` | every 5 min | `Saruman` | Whether the named lab services are healthy ([#858](https://github.com/Gerrrt/HomeLab/issues/858)), and whether a lab alert has gone unattended (ADR-0151) |
| `homelab-range-state` | every 5 min | `gandalf` | The range host's own controls: ingress barrier, forwarding and the `ragnarok` stop timer's deadline ([ADR-0126](../docs/adr/0126-monitor-gandalf-now-that-it-stays-on.md)) |
| `homelab-thin-pool-state` | every 10 min | `Saruman` | How full the LVM-thin pools are |
| `homelab-iso-store-state` | daily 04:30 | `Saruman` | The ISO store against the repository's checksums |
| `homelab-zeek-mirror` | 2 min after boot, then every minute | `Saruman` | Builds the `tc` mirror of the lab bridge to `fenrir`, and re-applies it every minute |
| `homelab-zeek-mirror-state` | every 5 min | `Saruman` | Whether that mirror carries packets |
| `homelab-zeek-archive-prune` | daily 03:17 | `fenrir` | Deletes Zeek archive files past their retention; `homelab_job_*` to the lab |
| `homelab-appliance-state` | 5 min after boot, then hourly | `fenrir` | Whether the guest is still the appliance its runbook leaves: one 0-or-1 per check, to the lab ([#1577](https://github.com/Gerrrt/HomeLab/issues/1577)) |
| `homelab-pbs-task-state` | hourly at :17 | `golem` | What PBS last did: each verify, prune and garbage-collection job's outcome, and the snapshots by verify state ([#485](https://github.com/Gerrrt/HomeLab/issues/485)) |

## Adding a timer

1. Write the script, and give it a `make` target.
2. Add a `.service` and `.timer` pair here, in the directory for its host.
   An estate service's `ExecStart` goes through `run-scheduled.sh`.
3. Add its row, with a staleness threshold, to `install-timers.sh` (or a
   collector row to `install-agent-collectors.sh`).
4. Run `make check-timers`, then install it on the host.
