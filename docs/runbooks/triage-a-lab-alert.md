# Triage a lab alert

What to do when a rule in the lab's own Prometheus fires and no other runbook
covers it. The lab's rules are in `stacks/lab/prometheus/rules/`. The estate's
go to [`triage-a-warning.md`](triage-a-warning.md) and
[`triage-a-critical-alert.md`](triage-a-critical-alert.md).

Every warning and critical rule there carries a `first_step`, one line, and a
`runbook_url`: a section of this page, or the runbook that already holds the
fix. `scripts/check_docs.py` fails a rule that is missing either, or whose
link names a file or heading that does not exist.

**No lab alert pages by name**
([ADR-0020](../adr/0020-run-the-lab-stack-in-a-guest-with-its-own-prometheus.md)).
The phone hears only the estate's `LabAlertsUnattended`, once a lab alert has
fired for six hours, and it does not say which
([ADR-0151](../adr/0151-let-whether-a-lab-alert-has-gone-unattended-cross.md)).

"On `<guest>`" means in an SSH session on that guest, and "the lab's Grafana"
is the one on `alexander`, which only Hicks can open.

## Before anything else

1. **Find what is firing.** Open the lab's Grafana, or on `alexander`:

   ```bash
   curl -s 127.0.0.1:9090/api/v1/alerts
   ```

2. **Is it one alert or several?** Several guests silent at once points at
   `alexander`, its ingest proxy or the lab's leaf, not at the guests. Start
   with [the lab stack](#the-lab-stack).
3. **Is the guest on?** A guest that is off stops reporting, and nothing is
   wrong with its agent. The estate reads each guest's run state from
   `Saruman`; the lab cannot.
4. **Read the description.** It says what was measured and usually names the
   file, unit or container to look at.

## The lab stack

`InstanceDown`, `PrometheusConfigReloadFailed`,
`PrometheusSizeRetentionActive`, `LokiIngestionStalled`, `LogEntriesDropped`,
`AlloyDown` and `IngestRelayDroppingSeries`.

1. **A target down.** The alert's `job` says what was being scraped. Check that
   its guest is on, then that the service or container runs there. For
   `windows_exporter` on the domain's guests, see
   [`build-the-lab-domain.md`](build-the-lab-domain.md#7-windows_exporter-and-the-licence-clock).
2. **A rejected config.** Prometheus is still serving the last config it
   parsed, so the change you deployed is not the one running. Its log names the
   line:

   ```bash
   docker logs lab-prometheus 2>&1 | tail -50
   ```

   Fix it through a pull request.
3. **Retention by size.** Work the retention out again against the disk before
   you raise the ceiling. The queries are in the comments of
   `stacks/lab/compose.yaml`.
4. **No log lines, or lines dropped.** On `alexander`:

   ```bash
   docker logs lab-alloy 2>&1 | tail -50
   docker logs lab-loki 2>&1 | tail -50
   ```

   For `LogEntriesDropped`, ask the lab's Prometheus which limit Loki applies:

   ```promql
   sum by (reason) (loki_discarded_samples_total)
   ```

5. **An agent that stopped.** On the guest the alert names:

   ```bash
   docker ps -a --filter name=alloy
   ```

   If it exited, `docker inspect` shows `FinishedAt` and `OOMKilled`; then
   start it. If it is running, it cannot reach `alexander`. `golem`
   and `phoenix` run Alloy as a package, with no Docker, so there it is
   `systemctl status alloy`.
6. **`IngestRelayDroppingSeries`.** A guest's token was used to push a job that
   is not its own. If you gave that agent a new job, allow it in
   `stacks/lab/ingest-relay/relay.alloy`. If nobody did, treat it as a security
   question:
   [`respond-to-a-security-alert.md`](respond-to-a-security-alert.md).

## Guest disks and memory

`HostDiskWillFillIn24h`, `HostDiskCritical` and `HostOomKill`.

1. **A disk filling.** On a Docker guest, look at images first, since
   superseded images are what filled `odin`:

   ```bash
   df -h
   docker system df
   ```

   The commands for finding and clearing the rest are in
   [`triage-a-warning.md`](triage-a-warning.md#host-resources). On `odin`, a
   full data volume also stops the indexer:
   [the Wazuh indexer](#the-wazuh-indexer).
2. **An OOM kill.** The counter does not say what was killed. On the guest:

   ```bash
   sudo journalctl -k | grep -iE 'out of memory|oom-kill'
   ```

   A `docker-` cgroup is a container at its `mem_limit`, and
   `docker ps --no-trunc` matches the ID to a name. Anything else is the guest
   itself out of memory.

## Patches and reboots

`SecurityUpdatesPending`, `RebootRequired` and `PatchStateStopped`.
`SecurityUpdatesMissed` and `PatchRingRunOverdue` are in
[`patch-the-hosts.md`](patch-the-hosts.md#missed-updates).

1. **Updates pending for a week.** They are held, phased or waiting for a
   reboot. On the guest:

   ```bash
   apt list --upgradable
   systemctl status unattended-upgrades.service
   ```

2. **A reboot needed.** `/var/run/reboot-required.pkgs` names the packages that
   asked. Rebooting `odin` stops the SIEM for a few minutes, and the agents
   queue meanwhile; check it afterwards with
   [`build-the-soc-guest.md`](build-the-soc-guest.md#10-verify--including-the-things-that-fail-quietly).
   For when `golem` may reboot, see
   [`build-the-backup-guest.md`](build-the-backup-guest.md#13-keep-it-running).
3. **Patch state gone quiet.** The other four alerts are blind for that guest
   until the collector runs again:

   ```bash
   systemctl status homelab-patch-state.timer
   ls -l /var/lib/node_exporter/textfile_collector/apt-patch-state.prom
   ```

   The file must be world-readable. If every guest went quiet together, the
   ingest proxy on `alexander` is the likelier cause.

## The lab leaf's reader

`TlsCertificateUnchecked` and `CertExpiryStateStale`. When the certificate
itself is running out, go to
[`generate-certificates.md`](generate-certificates.md#the-labs-leaf).

1. On `alexander`, run the reader and read its journal:

   ```bash
   sudo systemctl start homelab-lab-cert-expiry
   journalctl -u homelab-lab-cert-expiry -n 50
   ```

2. `TlsCertificateUnchecked` names the endpoint that did not complete a
   handshake. `lab-grafana` has `InstanceDown` as well. Nothing scrapes the
   proxy behind `lab-ingest`, so for that one check
   `docker ps --filter name=lab-ingest-proxy`.
3. For `CertExpiryStateStale`, check `homelab-lab-cert-expiry.timer`, and that
   `/etc/homelab/lab-guest` still exists, because the unit is conditioned on
   it. Installing both is
   [`build-the-lab-guest.md`](build-the-lab-guest.md#watch-the-leafs-expiry).

## The domain's clocks

`DomainControllerClockDrifting` and `DomainControllerTimeSourceIsLocalClock`.
Kerberos tolerates five minutes. Past that, every symptom in the domain looks
like a wrong password and none of them mentions time.

1. On the domain controller the alert names:

   ```powershell
   w32tm /query /status
   w32tm /stripchart /computer:10.0.30.1 /samples:5 /dataonly
   ```

2. If the source is `Local CMOS Clock`, the controller has given up on
   `morpheus` and the drift alert cannot fire. Check that `morpheus` still
   serves NTP on the ImaginationLAN interface.
3. Once it answers, `w32tm /resync /rediscover`. The full configuration is in
   [`build-the-lab-domain.md`](build-the-lab-domain.md#3-promote-bahamut-and-set-the-clock-before-anything-joins).

## Backups on golem

`PbsJobFailed`, `PbsVerifyOverdue`, `PbsSnapshotVerifyFailed`, `PbsBackupStale`,
`PbsSnapshotUnencrypted` and `PbsTaskStateStale`. Read
[`build-the-backup-guest.md` §11](build-the-backup-guest.md#11-if-something-goes-wrong)
before you run anything against the datastore.

1. **A job failed or is overdue.** Read its task log in `golem`'s web UI, under
   **Administration → Tasks**, or on `golem`:

   ```bash
   proxmox-backup-manager task list --all
   ```

   A failed verify names the snapshot. For one that is overdue, check the
   schedule under the datastore's **Verify Jobs**.
2. **A snapshot failed verification.** A restore from it may fail. Find it
   under the datastore's **Content**. If chunks are missing after a garbage
   collection, §11's last row is the fix.
3. **No recent backup.** On `Saruman`, look at the `golem-nightly` job's last
   run under **Datacenter → Backup** or in `/var/log/vzdump/`, then run
   `pvesm status` for `golem`. If `golem`'s datastore is not mounted, check the
   pass to `smaug` on port 2049.
4. **An unencrypted snapshot.** Check that the `golem` storage in `Saruman`'s
   `/etc/pve/storage.cfg` still has its `encryption-key` line, and which job
   wrote the snapshot. Delete it only once a good encrypted backup exists.
5. **The collector stopped.** Until it runs, the other backup alerts read an
   old answer. On `golem`:

   ```bash
   systemctl status homelab-pbs-task-state.timer
   journalctl -u homelab-pbs-task-state -n 50
   ```

## The sensor

`ScheduledJobFailed`, `ScheduledJobStale`, `ScheduledJobNeverRan`,
`ApplianceCheckFailed`, `ApplianceStateStopped` and `ZeekConnLogStopped`, all
for `fenrir`, and `LokiRulerSilent`, for the rules on `alexander` that read
Zeek's logs. `DirectoryReplicationFromNonDC` has
[its own section](#directory-replication-from-a-non-dc).

1. **The archive prune.** While it is not running, `/srv/sensor-data` fills. On
   `fenrir`:

   ```bash
   systemctl list-timers homelab-zeek-archive-prune.timer
   journalctl -u homelab-zeek-archive-prune -n 100
   ```

   Exit 75 means another job held its lock, so it never started. If it has
   never run, install it as
   [`build-the-sensor-guest.md`](build-the-sensor-guest.md#4-docker-the-repository-and-the-stack)
   does.
2. **An appliance check.** The alert names the check. Read what it found:

   ```bash
   journalctl -u homelab-appliance-state -n 20
   ```

   Put the guest back as §3 and §4 of that runbook leave it. If the change was
   meant, change the runbook and `scripts/collect-appliance-state.sh` in one
   pull request. If nobody made the change, or the timer was stopped and nobody
   stopped it, go to
   [`respond-to-a-security-alert.md`](respond-to-a-security-alert.md).
3. **Zeek logs no connections.** The estate's `ZeekMirrorInactive` says whether
   packets reach `fenrir`. If they do:

   ```bash
   docker logs sensor-zeek 2>&1 | tail -50
   tail -2 /srv/sensor-data/zeek/conn.log
   ```

4. **`LokiRulerSilent`.** Loki on `alexander` is not evaluating its recording
   rules, or cannot write the results to `lab-prometheus`, so
   `DirectoryReplicationFromNonDC` cannot fire
   ([ADR-0252](../adr/0252-let-the-labs-loki-record-what-zeek-saw-for-prometheus-to-alert-on.md)).
   On `alexander`:

   ```bash
   docker ps -a --filter name=lab-loki
   docker logs lab-loki 2>&1 | grep -iE 'ruler|remote' | tail -20
   ```

   If it is running, a rule file that does not parse
   is named in the log, and a refused write names the Prometheus URL.
   `make up STACK=lab` recreates both.

## Directory replication from a non-DC

`DirectoryReplicationFromNonDC`. A machine that is not `bahamut` or `leviathan`
asked one of them for the directory's contents, password hashes included. This
is DCSync. Wazuh's `homelab-100106` may be quiet: it exempts the DCs' own
accounts, and this alert exists for a request made with one of their tickets.

1. **Find the source.** The alert names both addresses, and
   [`network.md`](../network.md) names the machine.
2. **Was it an exercise?** If you were running one from that machine at that
   time, record it in its `docs/exercises/` page. The alert clears by itself
   twelve hours after the last call, and the phone's notice at six hours is the
   same alert.
3. **Is it a new domain controller of `ad.matrix.elysium`?** Then add its
   address to `stacks/lab/loki/rules/zeek.rules.yaml` and its name to
   `homelab-100106`, in one pull request. Never add `zodiark` (`10.0.30.58`)
   for this: it is the only controller of its own forest and has nobody to
   replicate with, so treat a call from it as an attack
   ([ADR-0249](../adr/0249-build-the-second-forest-as-one-dc-with-the-trust-as-a-switch.md)).
4. **Otherwise, read what it did.** In the lab's Grafana, Explore, Loki, over
   the hour before the first call, with the alert's source address:

   ```logql
   {job="zeek", log_type=~"dce_rpc|kerberos|ntlm|conn"} | json | id_orig_h="<source>"
   ```

   `kerberos` and `ntlm` name the account it used.
5. **Treat the domain as compromised.** Whoever made the call may hold
   `krbtgt`'s key, which outlives every other password change. Shut the source
   machine down from `Saruman`, keep its disk, and roll the domain back to a
   snapshot from before the first call, or
   [rebuild it](build-the-lab-domain.md#rebuild-from-the-pipeline). Resetting the one
   account is not enough.

## The Wazuh indexer

`WazuhIndexerUnreachable`, `WazuhIndexerClusterRed`,
`WazuhIndexerClusterYellow`, `WazuhIndexerHeapPressure`,
`WazuhIndexerShardBudgetNearlySpent`, `WazuhIngestionStalled` and
`WazuhAlertsNotIndexed`.

1. **Disk first.** `stacks/soc/compose.yaml` turns the disk watermark off, so a
   full volume shows up as a red cluster or as no writes, not as a read-only
   index. On `odin`:

   ```bash
   df -h
   docker ps -a --filter name=soc-wazuh
   docker logs soc-wazuh-indexer 2>&1 | tail -50
   ```

   While the indexer is unreachable, events queue on the manager.
2. **Yellow.** An index was created with a replica, and there is one node. Find
   it with `_cat/indices?v&h=index,pri,rep` and set its
   `index.number_of_replicas` to 0.
3. **Heap or shards.** Count the shards with `_cat/shards` before you raise the
   heap: the bound in
   [ADR-0030](../adr/0030-give-the-security-tooling-its-own-guest-and-its-own-stack.md) is
   heap for each shard. Then check that Wazuh's own retention policies are
   attached and deleting, with `_plugins/_ism/explain/.ds-*`.
4. **Nothing indexed.** If the disk has room, look for an index read-only block
   or a tripped circuit breaker before you look at any one writer.
5. **Alerts written, none indexed.** The description says which of two cases it
   is. Either the manager's events are not reaching the indexer, or the
   per-index series are missing and nobody knows. For the second, start with
   `stacks/soc/alloy/opensearch.alloy`.

## The Wazuh manager

`WazuhAgentsNotConnected`, `WazuhAnalysisdQueueFilling`, `WazuhEventsDropped`,
`WazuhManagerStateUnreadable`, `WazuhManagerStateStale` and
`WazuhRemotedCertificateExpiring`.

1. On `odin`, from the HomeLab checkout, see what the collector reads:

   ```bash
   scripts/collect-wazuh-manager-state.sh --print
   ```

2. **An agent not connected.** That guest is invisible to the SOC. On a domain
   guest, `Get-Service WazuhSvc`; on `garuda`, `systemctl status wazuh-agent`.
3. **A queue filling, or events dropped.** Dropped events never reached a rule.
   Usually one agent is sending a storm, or the indexer is slow:
   [the Wazuh indexer](#the-wazuh-indexer).
4. **State unreadable.** After a Wazuh upgrade, check that the source it reads
   still exists and has the same shape.
5. **State stale.** `journalctl -u homelab-wazuh-manager-state -n 50` says why.
   *is not running* in it means the manager is down.
6. **The agents' certificate.** When it lapses, no agent can connect. Mint a new
   leaf with the vendored tool and restart the manager:
   [`build-the-soc-guest.md`](build-the-soc-guest.md#6-the-wazuh-certificates).
   Keep the CA: every agent pins it.

## Wazuh posture

`WazuhScaScoreRegressed`, `WazuhSevereVulnerabilitiesRose`,
`WazuhPostureStateUnreadable` and `WazuhPostureStateStale`.

1. **A score fell.** In the Wazuh dashboard, **Configuration Assessment** for
   that agent lists the checks that now fail. Suspect a change made to the
   guest since its last good scan.
2. **Vulnerabilities rose.** **Vulnerability Detection** for that agent, sorted
   by detection time, shows which arrived. The usual cause is a new CVE feed
   and a guest that needs patching.
3. **The posture is unreadable or stale.** On `odin`, from the HomeLab checkout:

   ```bash
   scripts/collect-wazuh-posture-state.sh --print
   journalctl -u homelab-wazuh-posture-state -n 50
   ```
