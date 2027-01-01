# Triage a warning

What to do when a warning fires that has no runbook of its own. A critical
alert goes to [`triage-a-critical-alert.md`](triage-a-critical-alert.md) or
[`respond-to-a-security-alert.md`](respond-to-a-security-alert.md) instead,
and one from the lab's own Prometheus to
[`triage-a-lab-alert.md`](triage-a-lab-alert.md).

Every warning and critical rule carries two annotations besides its summary
and description:

- `first_step`, one line: the first thing to do. The wall, Glance and the
  notification show it.
- `runbook_url`: where to go after that. For a warning with no runbook of its
  own, that is a section of this page, one per family of alerts.

The plain sentence the wall shows for it is a line in
`stacks/observability/alert-words.yaml`, and `make docs` fails on a rule that
has none.

`scripts/check_docs.py` fails a warning or critical rule that is missing
either, or whose `runbook_url` names a file or heading that does not exist.

Prometheus is in Grafana's **Explore** at `https://grafana.matrix.elysium:3000`
from an admin workstation, and Loki is the other data source there. "On
`<host>`" means in an SSH session on that host. A warning wants a person this
week, not tonight: read the alert's description first, as it says what was
measured.

## Before anything else

1. **Is it one alert or several on one host?** Several on one host usually
   share a cause. The wall and Glance group them by host for this reason.
   Work the one at the bottom first: power, then the network, then the host,
   then what runs on it.
2. **Is it the thing, or the thing watching it?** A warning whose name ends in
   `Stale`, `Stopped`, `Unchecked`, `Unread`, `Absent` or `Missing` usually
   says a collector has stopped. Not always: `HypervisorGuestStopped` is a
   guest that stopped, `DeployServicesStopped` a stack's services and
   `OffsiteCopyStale` a copy that did not happen. The alert's `runbook_url`
   settles it: when it lands on the section below, the rules that read that
   collector are blind until it runs again, so fix the collector first:
   [A collector stopped writing](#a-collector-stopped-writing).
3. **Was it on purpose?** If you changed it, either put it back or change the
   rule and the documents that state it in one pull request.

## A collector stopped writing

Most of the estate's state is written by small collectors into
`/var/lib/node_exporter/textfile_collector/` on each host, which node_exporter
serves. node_exporter keeps serving a file's last contents, so a dead
collector reads as stale, not as missing. The alerts in this family say which
file and which host.

1. On the host the alert names, see whether the collector's timer is still
   scheduled:

   ```bash
   systemctl list-timers 'homelab-*'
   ```

2. Read the last run of the collector the alert names. For example, for
   `ThinPoolStateStale`:

   ```bash
   systemctl status homelab-thin-pool-state.timer
   journalctl -u homelab-thin-pool-state -n 50
   ```

   A collector that cannot read its source writes nothing, on purpose, so the
   journal is where the reason is.
3. Check the file's age:

   ```bash
   ls -l /var/lib/node_exporter/textfile_collector/
   ```

4. On `smaug`, the collectors are cron jobs in TrueNAS's web UI: **System →
   Advanced Settings → Cron Jobs**. Check that the job still exists, then use
   **Run Now** and read its output.
5. For `DdnsRecordUnchecked`, `ManagementCertificateUnchecked` and the
   `pfsense-ui` certificate, the collector is `make gateway-state`, run on
   `prometheus` from the deployment checkout. Run it by hand and read its last
   line.
6. For `UpsCardReadingMissing` and `UpsOutletGroupsUnread`, walk the table the
   alert names from a repository checkout with `scripts/snmp-walk.sh --device
   mjolnir <OID>`, as the alert's description gives it.

The alert clears at the collector's next successful run.

## Host resources

`HostDiskWillFillIn24h`, `HostMemoryPressure`, `HostHighLoad`, `HostCpuHot`,
`NasOomKill`, `KernelOomKill`, `UnitOomKilled` and `SystemdUnitFailed`.

1. **A disk filling.** On the host, find what is growing:

   ```bash
   df -h
   sudo du -xh <mountpoint> 2>/dev/null | sort -h | tail -20
   ```

   On a Docker host, check images first, since superseded images are what
   usually fill a disk here:

   ```bash
   docker system df
   docker image prune
   ```

   `docker image prune` removes only dangling images. Read what it lists
   before you answer `y`.
2. **Memory.** On the host, see what holds it:

   ```bash
   ps -eo rss,comm --sort=-rss | head
   ```

   For an OOM kill, the kernel log names the process:
   `dmesg -T | grep -iE 'out of memory|oom-kill'`. For a systemd unit,
   `systemctl status <unit>` and the unit's `MemoryMax=`.
3. **Load or heat.** `top -o %CPU`, then `vmstat 5` for I/O wait. For
   `HostCpuHot`, check the fan and the vents before anything else.
4. **A unit that keeps failing.** `journalctl -u <unit> -b` on the host. If
   the unit comes from this repository, fix it through a pull request; if it
   comes from a package, fix it on the host.

## Clocks

`HostClockSkew` and `HostClockUnsynchronised`.

1. On the host:

   ```bash
   timedatectl timesync-status
   journalctl -b -u systemd-timesyncd -n 50
   ```

2. `timedatectl timesync-status` names the server it is asking. If that
   server does not answer, check the firewall pass for NTP from the host's
   segment ([`docs/network.md`](../network.md)).
3. Then restart the client: `sudo systemctl restart systemd-timesyncd`.

## Containers

`ContainerRestartLoop`, `ContainerOomKilled`, `ContainerHighMemory`,
`ContainerNearMemoryLimit`, `ContainerGone`, `ContainerNotRunning` and
`ContainerUnhealthy`.

1. On the host the alert names, see how the container exited.
   `ContainerOomKilled` gives an id in place of a name;
   `docker ps -a | grep <id>` has the name. No match means it was recreated
   since:

   ```bash
   docker ps -a --filter name=<container>
   docker logs --tail 100 <container>
   ```

2. For memory alerts, compare its use with its limit: `docker stats
   --no-stream`. The limit is `mem_limit` under the service in
   `stacks/<stack>/compose.yaml`. Raise it through a pull request only once you
   know it is not a leak.
3. To start a container that stopped, bring its stack up from the deployment
   checkout: `make up STACK=<stack>`. On `smaug`, run `docker compose up -d`
   from the stack's directory on the pool
   ([`build-the-nas.md`](build-the-nas.md)).
4. For `ContainerUnhealthy`, the container is up and its own healthcheck is
   failing. See what the check said:

   ```bash
   docker ps --filter name=<container>
   docker inspect -f '{{json .State.Health}}' <container>
   ```

   If the status says `(Paused)`, run `docker unpause <container>`. Otherwise
   read its log as in step 1, fix what it names, and restart the container
   with `docker restart <container>` if it is hung. For `wiki-db`, do not take
   the wiki's web probe as proof that it is fine: `/healthz` answers 200
   without the database. The alert clears after the collector's next run, up
   to 15 minutes later.
5. If the container was removed on purpose, `ContainerGone` stops by itself
   seven days after it was last seen. Silence it until then, with the issue
   that removed it ([Silences](#silences)).

## Home Assistant's library patches

`HomeAssistantPatchNotApplied`. Home Assistant runs two patches of ours, each
written for one exact version of a library. The image now carries another
version, or none, so the patch named in the alert is off. A Dependabot bump of
Home Assistant is the usual cause.

| Library | Without the patch or the upstream fix | Upstream fix | Retire under |
| --- | --- | --- | --- |
| `firebase_messaging` | Ring motion and doorbell events stop until the integration restarts ([ADR-0110](../adr/0110-patch-firebase-messagings-header-parsing-locally-until-upstream-ships-a-fix.md)) | firebase-messaging#43 or #46 | [#1383](https://github.com/Gerrrt/HomeLab/issues/1383) |
| `pyatv` | A HomePod cannot be added or reconnected by address ([ADR-0113](../adr/0113-patch-pyatvs-unicast-scan-locally-until-upstream-ships-a-fix.md)) | Any fix for postlund/pyatv#2929 (#2930, which the patch carries, was closed unmerged) | [#1393](https://github.com/Gerrrt/HomeLab/issues/1393) |

1. On `trinity`, read what the patches said at the last start:

   ```bash
   docker logs sensitive-home-assistant 2>&1 | grep -F '[custom_components.' | tail
   ```

2. Read the library's release notes for the version found. Does it carry the
   fix in the table?
   - **Yes:** retire the patch through a pull request, under the issue in the
     table. The component and its package go with its last patch.
   - **No:** compare the function the patch replaces or wraps with the new
     version's. Port any change, then replace the version in that patch's
     `PATCHED_VERSIONS`, in
     `stacks/sensitive/home-assistant/custom_components/`. Do not add a
     version without reading the function: the exact match is what stops an
     old body being put into a new library.
   - **Not installed:** Home Assistant dropped or renamed the library. Find
     what replaced it before deleting the patch.
3. If Ring or the HomePods are needed before that is done, put the previous
   Home Assistant image back through a pull request. Read its release notes
   first: a newer release may have migrated its database.
4. Once the change is deployed, run step 1 again. The last start should have no
   new warning. The alert stays for up to seven days after the last one,
   because a patch that applies logs nothing at the default level. Silence it
   until then, with the issue in the table ([Silences](#silences)).

## Guests on Saruman

`HypervisorGuestStopped`, `GuestCreationStuck`, `GuestConfigUnreadable`,
`ThinPoolNearlyFull`, `GuestAgentSilent`, `GuestServiceUnhealthy`,
`GuestServiceUnchecked`, `DevBridgeLinkDown` and `LabAlertsUnattended`.

1. On `Saruman`, list the guests: `qm list`.
2. **A guest stopped.** If nobody stopped it on purpose: `qm start <vmid>`.
   If it was on purpose, nothing more is needed; the estate cannot tell the
   difference.
3. **A guest locked.** Read the task's log in the Proxmox web UI (the
   **Tasks** panel at the bottom, or **Saruman → Task History**), then either `qm unlock <vmid>` and finish the job, or destroy the
   half-made guest.
4. **The guest agent.** As root on `Saruman`: `make qga-resync VMID=<vmid>`.
   If it still does not answer, inside the guest:
   `sudo systemctl restart qemu-guest-agent`.
5. **A service in a guest.** `qm guest exec <vmid> -- docker ps -a` on
   `Saruman`, then the container's log from the lab.
6. **A thin pool filling.** `lvs -o+data_percent` on `Saruman` shows which
   volume is growing. Delete snapshots the lab no longer needs before you
   extend the pool.
7. **`LabAlertsUnattended`.** The lab pages nobody (ADR-0151), so this only
   says one has fired for six hours. Open the lab's Grafana from Hicks to see
   which, or on the lab's monitoring guest:
   `curl -s 127.0.0.1:9090/api/v1/alerts`. Then go to
   [`triage-a-lab-alert.md`](triage-a-lab-alert.md).
8. **`DevBridgeLinkDown`.** `devbox-linux` and `devbox-win` are running with no
   network, because `Saruman`'s `eno3` has no link. On `Saruman`,
   `ethtool -p eno3 300` blinks that port's light for five minutes: the orange
   cable from `neo`'s `ether8` belongs in it. Then
   `ethtool eno3 | grep Link` should say `Link detected: yes`. If it does not,
   try another cable, then another port on `neo` with the same VLAN.

## Network and the internet

`EndpointNameNotResolving`, `GatewayLatencyHigh`, `InternetLatencyHigh`,
`EeroUnreachable`, `AdGuardNotFiltering`, `InternetDownloadSlow`,
`InternetUploadSlow`, `WanReceiveErrors`, `SpeedtestStale`,
`SpeedtestTrackerDown`, `SwitchInterfaceDown`, `SwitchPortVlanChanged` and
`GatewayMonitorUnreliable`.

1. **Inside the house or outside it?** If `GatewayLatencyHigh` fires, the
   cause is in the house: `neo`, a segment or `morpheus`. If only
   `InternetLatencyHigh` or a speed alert fires, look outside.
2. **Slow internet.** Open the **Internet** dashboard in Grafana. If WAN
   traffic was near its ceiling while the tests ran, something in the house
   is using the link. If it was quiet, check WAN errors, then the modem's
   status page at `192.168.100.1` for upstream channels that have not locked
   ([`docs/network.md`](../network.md#wan)), then the ISP.
3. **WAN errors.** Name the cause before acting. The WAN path is `neo`'s
   `sfp-sfpplus2` and `morpheus`'s `igc0` since 2026-12-18. On `morpheus`:
   `ssh admin@10.0.99.1 sysctl dev.igc.0.mac_stats | grep -E 'crc|symbol|length'`.
   On `neo`: `/interface ethernet print stats where name=sfp-sfpplus2`, and
   read `rx-fcs-error`. The alert's description says how to read the counters.
4. **The speed tests.** Open `https://speedtest.matrix.elysium:8443` and
   read the last result's status, then on `prometheus`:
   `docker logs speedtest-tracker 2>&1 | tail -50`.
5. **An eero.** Check its power and the eero app. If every eero fires at
   once, the cause is the firewall pass to the `eeros` alias, not the units.
6. **A switch port.** Check the cable and the device on that port. For a
   changed VLAN, either record it in the port map on the wiki's
   `infrastructure/switching` page, the map's authority
   ([`swap-the-switch.md`](records/swap-the-switch.md) §1.1), or put the port back.
7. **DNS.** For a name that does not resolve, check its host override in
   Unbound on `morpheus` ([`add-a-host-override.md`](add-a-host-override.md)).
   For AdGuard not filtering, open **Filters → DNS blocklists** in AdGuard
   and look for a list that has stopped updating.
8. **A gateway monitor.** In pfSense, **System → Routing → Gateways**, point
   the gateway's Monitor IP at something that answers.

## The firewall

`PfStateTableNearLimit`, `PfMemoryDropsIncreasing` and `PfRuleShadowed`.

1. In pfSense, **Diagnostics → Command Prompt**:

   ```sh
   pfctl -s info
   pfctl -s memory
   ```

   `pfctl -s info` shows the state table and the drop counters, and
   `pfctl -s memory` the limits they are counted against.
2. **States.** **Diagnostics → States** lists them. Sort by source to find
   what holds most of them.
3. **A shadowed rule.** From a repository checkout, `make pf-hygiene` lists
   every one and says whether the rule above it does the opposite. Move it
   above, narrow the rule above, or delete it under **Firewall → Rules** on
   `morpheus`, and record the change in Lemmiwinks.

## The monitoring pipeline

`PrometheusRuleEvaluationFailures`, `PrometheusSizeRetentionActive`,
`PrometheusTsdbFailures`, `LokiIngestionStalled`, `LokiRuleEvaluationFailures`,
`RemoteWriteJobStale`, `AlloyDown`, `AlloyRemoteWriteFailing`,
`AlloyComponentUnhealthy`, `ScrapeTargetDisappeared`, `LogEntriesDropped`,
`JournalSourceStopped`, `IngestRelayDroppingSeries` and `SnmpScrapeSlow`.

1. On `prometheus`, read the log of the part the alert names:

   ```bash
   docker logs prometheus 2>&1 | tail -50
   docker logs loki 2>&1 | grep -i ruler | tail -20
   ```

2. **An agent.** On the host the alert names:

   ```bash
   docker ps -a --filter name=alloy
   docker logs alloy 2>&1 | tail -50
   ```

   If it exited, `docker inspect alloy` shows `FinishedAt` and `OOMKilled`,
   and `docker start alloy` starts it.
3. **A target gone.** Check that `stacks/observability/prometheus/targets/`
   still lists it and that Prometheus can read the file: **Status → Service
   Discovery** in Prometheus.
4. **Retention by size.** Free disk on `prometheus` or raise
   `PROMETHEUS_RETENTION_SIZE` through a pull request.
5. **`IngestRelayDroppingSeries`.** Compare the agent's config on that host
   with its deployed copy. Treat a difference that nobody made as a security
   question ([`respond-to-a-security-alert.md`](respond-to-a-security-alert.md)).

## The UPS and the rack

`UpsChargeLow`, `UpsOverloaded`, `UpsAlarmPresent`,
`UpsBatteryTemperatureHigh`, `UpsTemperatureProbeMissing`,
`UpsTemperatureProbeCommsLost`, `RackAmbientTemperatureAlarm`,
`RackAmbientTemperatureHigh`, `UpsInputSensitivityChanged`,
`UpsOutletGroupDelayChanged` and `IloDrivePredictiveFailure`.

1. Open the **UPS & Power** dashboard in Grafana for load, runtime and the
   rack's temperature.
2. Log in to `mjolnir`'s web interface from `desktop-02`. **Logs → Events → Log**
   names any alarm and who changed a setting.
3. **Temperature.** Check the room and the rack's airflow first, then
   `shiva`'s inlet temperature in its iLO.
4. **A setting changed.** Put it back on the card, or change the rule and
   `docs/hardware.md` in one pull request if it was deliberate.
5. **Do not run a self-test by hand** to clear a UPS warning. A test moves the
   load to the battery ([`fit-the-ups-battery.md`](records/fit-the-ups-battery.md)).
6. **A drive behind `shiva`'s controller.** The alert's description says
   which OIDs give the bay and the model. Order that drive.

## Security warnings

`SshBruteForce`, `SudoFailure`, `NewUserOrGroupCreated`,
`IoTAttemptedLateralMovement`, `GuestAttemptedLateralMovement`,
`LabAttemptedLateralMovement`, `MediaAttemptedLateralMovement` and
`UnknownDeviceOnTrustedSegment`.

These say segmentation held, or something is worth a look, not that anything
got through. Work them in Grafana's **Explore** with the Loki data source,
from an admin workstation.

1. Read the log lines behind the alert. For an SSH or sudo alert:
   `{host="<host>"} |~ "(?i)(failed|sudo)"`. For a lateral-movement alert:
   `{host="morpheus", app="filterlog"} |= "<interface>"`.
2. Find the source address in the lines, and match it to a device in the Kea
   lease log: `{host="morpheus", app="kea-dhcp4"} |= "<address>"`. Then
   identify the device against `docs/network.md`.
3. Decide which it is: a device you know misbehaving, a tool scoped wrongly,
   or a compromise. If it could be a compromise, go to
   [`respond-to-a-security-alert.md`](respond-to-a-security-alert.md),
   *Before anything else*.

## Silences

`SilenceExpiresSoon` and `SilenceWithoutIssue`. The convention is in
`docs/observability.md`, *Silences*: a silence's comment begins with the
number of the open issue that owns its expiry.

1. On `prometheus`, list the silences:

   ```bash
   docker exec alertmanager amtool silence query --alertmanager.url=http://localhost:9093
   ```

2. If the work is done, delete it:
   `docker exec alertmanager amtool silence expire --alertmanager.url=http://localhost:9093 <id>`.
3. If it still needs to stand, extend it from its issue, with a comment that
   starts with the issue's number, `#NNN`.

## SLOs

`SloErrorBudgetBurning`. The objectives are in `slo/slos.yaml` and
`docs/slos.md`.

1. Nothing may be down now; `SiteDown` says when something is. This is a
   service failing its probe now and then.
2. In Grafana, **Explore**, run
   `avg_over_time(probe_success{name="<service>"}[1d])` and look at when it
   failed.
3. Read the service's container log on its host around those times.
   `homelab_slo_error_budget_remaining_ratio` says how much of the 28-day
   budget is left.

## The wiki drift check

`DriftCheckStopped` and `DriftCheckFailing`. The check runs as the wiki
maintainer's user, `atropos`, every day at 06:30 UTC.

1. On the host the alert names: `systemctl status homelab-drift-check.timer`.
2. Read its last run in Loki: `{unit="homelab-drift-check.service"}`.
3. Exit 2 is usually a missing or expired `~/.ingest-reader-token` for
   `atropos`. Exit 3 means the collector refused to run the checker: the
   newest change to the wiki's `.claude/tools/` is not signed by GitHub's
   web-flow key ([ADR-0210](../adr/0210-run-the-wiki-drift-check-only-from-signed-commits.md)).
   The log names the commit. If it was a push straight to `main`, make the
   same change again through a pull request merged on GitHub. If every commit
   is refused, check that `atropos` has GitHub's key imported, as
   [`stacks/wiki/README.md`](../../stacks/wiki/README.md) sets it up. Exit 4
   is the wiki fetch, or the read of its newest commit, failing: the report
   carries git's own error. A higher exit is the checker or its worktree, such
   as the `gh` login in that user's Lemmiwinks checkout. A one-off clears
   itself at the next run.
