# Runbook: Finish the Wazuh 5.0 move on `odin`

**Target:** `odin` (VMID 160, `10.0.30.60`), a guest on `Saruman`
**Time:** about twenty minutes, and one more command on or after 2027-01-02
**You will need:** a shell on `odin` as its first user, a terminal on the Mac
with this repository checked out, the lab's Grafana in a browser on Hicks, and
later a root shell on `Saruman` (`ssh saruman`)
**Before this:** the phase 6 pull request is merged, `odin` has run 5.0 since
the cutover (2026-12-26), and every agent reports on 5.0 (phase 5,
2026-12-27).

This is the last phase of
[ADR-0219](../adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md).
The cutover ([ADR-0233](../adr/0233-cut-odin-over-to-wazuh-5.md),
[the record of it](records/cut-odin-over-to-wazuh-5.md)) left 4.14's volumes
and data disk directories on `odin` untouched, so it could be rolled back.
This removes them, once two collectors stop pointing at one of them.

**What cannot be undone.** §3 and §4 delete 4.14's indexer, and with it every
alert 4.14 recorded before the cutover. Nothing in 5.0 can read that store.
Until §6, the `pre-wazuh5` snapshot on `Saruman` still holds it; after §6
only `golem`'s backups from before the cutover do, until they are pruned.

## 1. odin: take `main`

```zsh
cd ~/code/Gerrrt/HomeLab
```

```zsh
git switch main && git pull --ff-only
```

Nothing running changes: the pull request touched no service.

## 2. Mac: reinstall the two Wazuh collectors

Their units used to run only while `/srv/soc-data/manager-queue`, a 4.14
directory, existed. They now key on `/srv/soc-data/wazuh5-manager-queue`. They
must be reinstalled before §4 deletes the old directory, or both stop without
a word. From the repository on the Mac:

```zsh
./scripts/install-agent-collectors.sh --only wazuh-manager-state barnabas@10.0.30.60
```

```zsh
./scripts/install-agent-collectors.sh --only wazuh-posture-state barnabas@10.0.30.60
```

Each asks for `odin`'s sudo password. Then check both, which changes nothing:

```zsh
./scripts/install-agent-collectors.sh --check --only wazuh-manager-state barnabas@10.0.30.60
```

```zsh
./scripts/install-agent-collectors.sh --check --only wazuh-posture-state barnabas@10.0.30.60
```

Every line must read `PASS`.

## 3. odin: remove 4.14's volumes

List what is there first:

```zsh
docker volume ls --format '{{.Name}}' | grep '^soc_' | sort
```

The 5.0 ones start `soc_wazuh5-`, and `soc_velociraptor-datastore` and
`soc_alloy-data` are in use; none of those is removed. Remove 4.14's in one
command:

```zsh
docker volume rm soc_indexer-data soc_manager-api-configuration soc_manager-etc soc_manager-logs soc_manager-queue soc_manager-var-multigroups soc_manager-integrations soc_manager-active-response soc_manager-agentless soc_manager-wodles soc_filebeat-etc soc_filebeat-var soc_dashboard-config soc_dashboard-custom soc_manager-tmp
```

`no such volume` for one of the names is fine: it means that volume was never
created. `volume is in use` is not: stop, and say which.

## 4. odin: remove 4.14's directories on the data disk

```zsh
sudo du -sh /srv/soc-data/indexer /srv/soc-data/manager-queue /srv/soc-data/manager-tmp /srv/soc-data/rollback-4.14
```

```zsh
sudo rm -rf /srv/soc-data/indexer /srv/soc-data/manager-queue /srv/soc-data/manager-tmp /srv/soc-data/rollback-4.14
```

`rollback-4.14` held 4.14's certificates and its CA key, kept for §11 of the
cutover; with 4.14's volumes gone there is nothing left for them to start.

```zsh
df -h /srv/soc-data
```

The free space grows by about what `du` showed.

## 5. Check the SOC is unchanged

In the lab's Grafana, Explore, Prometheus datasource, after ten minutes (the
collectors run every five):

```promql
homelab_wazuh_agent_active{job="odin-metrics"}
```

The same seven agents as before §1.

```promql
sum by (cluster) (increase(elasticsearch_indices_indexing_index_total{job="wazuh-indexer"}[1h]))
```

Non-zero. This is `WazuhIngestionStalled`'s own expression: the alert fires
when it reads zero for an hour. Its promtool tests prove the zero case; this
proves the alert reads a live series on 5.0, so it is not quiet for want of
one. Stopping the manager for the two hours the alert needs would be a gap in
detection to prove what the tests already do, so this runbook does not.

## 6. Saruman, on or after 2027-01-02: remove the snapshot

A week after the cutover merged, with nothing rolled back, as root on
`Saruman`:

```zsh
qm listsnapshot 160
```

```zsh
qm delsnapshot 160 pre-wazuh5
```

`qm listsnapshot 160` afterwards shows only `current`.

> **Done 2026-12-31**, two days early, on the owner's word. `large_data` went
> from 78.7% to 72.9% full. `golem`'s backups of `odin` from before the
> cutover still hold 4.14's alerts, until they are pruned.

Nothing follows from this step. The CVE findings in the 5.0 images were
triaged on 2026-12-28
([#2492](https://github.com/Gerrrt/HomeLab/pull/2492)). What is still open is
tracked in [#1009](https://github.com/Gerrrt/HomeLab/issues/1009) (dashboard)
and [#1010](https://github.com/Gerrrt/HomeLab/issues/1010) (indexer).
