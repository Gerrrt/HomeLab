# Runbook: Cut `odin` over to Wazuh 5.0

**Target:** `odin` (VMID 160, `10.0.30.60`), a guest on `Saruman`
**Time:** about an hour. The SOC takes no events for about fifteen minutes of
it, from §4 until the agents reconnect in §8
**You will need:** a root shell on `Saruman` (`ssh saruman`), a shell on `odin`
as its first user, the lab's Grafana in a browser on Hicks, and the cutover
pull request's branch
**Before this:** `Saruman` has its RAM (2026-12-24), and the cutover pull
request's checks are green apart from the two that wait on §3.

This carries out phase 4 of
[ADR-0219](../../adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md),
as [ADR-0233](../../adr/0233-cut-odin-over-to-wazuh-5.md) decides it: the 4.14
stack on `odin` is replaced by the 5.0 one `diabolos` has run since phase 1,
with an 8 GiB heap on a 24 GiB guest. It is a hand-run procedure because
nothing converges `stacks/soc`.

Three things make it safe to stop half-way:

- **Every 5.0 volume is new.** They are named `wazuh5-*`, and the two on the
  data disk are new directories. 4.14's volumes and directories are not
  touched, and stay until phase 6.
- **The 4.14 certificates are moved aside, not deleted** (§4).
- **Nothing reaches `main` until §10.** Until then, rolling back is switching
  `odin`'s checkout back to `main` (§11).

The agents need nothing done to them. They keep their 4.14 version until
phase 5 and their enrolment password, which the 5.0 manager reads from the
same SOPS key, so each one asks the new manager for a key by itself and
reconnects on 1514. That was measured with a 4.14.11 agent against the pinned
5.0 manager on 2026-12-24 (ADR-0233).

Every command below is one line. Run them one at a time and read each
result before the next.

---

## 1. Saruman: snapshot `odin`, then give it 24 GiB

On `Saruman`, as root:

```zsh
ssh saruman
```

```zsh
qm snapshot 160 pre-wazuh5 --description "before the Wazuh 5.0 cutover, ADR-0233"
```

```zsh
qm listsnapshot 160
```

`pre-wazuh5` is in the list. It is the whole-guest way back if §11 is not
enough, and it costs space on `large_data` for as long as it is kept: §12
removes it.

```zsh
free -g
```

`available` must be at least 10. The guest grows by 8 GiB.

```zsh
qm set 160 --memory 24576
```

```zsh
qm shutdown 160 --timeout 300 && qm start 160
```

A shutdown and a start, not a reboot from inside the guest: the guest only
sees the new memory size after a cold start.

```zsh
qm config 160 | grep -E '^(memory|balloon):'
```

`memory: 24576` and `balloon: 0`.

## 2. odin: check the room

On `odin`, as the first user. Give the stack three minutes to come back from
the restart first.

```zsh
free -g
```

`total` reads 23 (24 GiB less what the kernel keeps).

```zsh
df -h /srv/soc-data
```

`Avail` must be at least 30G. 5.0 downloads its own copy of the vulnerability
content (about 8.5 GB) while 4.14's stays on the disk for the rollback, and its
indexer starts from nothing. If it is less, stop here and say so: the fix is a
bigger data disk, not deleting 4.14's data before the cutover has held.

```zsh
sudo du -sh /srv/soc-data/*
```

Note the sizes. `indexer`, `manager-queue` and `manager-tmp` are 4.14's and
stay as they are.

## 3. odin: stop 4.14, switch to the branch, write the new secrets

```zsh
cd ~/code/Gerrrt/HomeLab
```

```zsh
git switch main && git pull --ff-only
```

```zsh
make down STACK=soc
```

From here the SOC takes no events. Velociraptor stops too, and comes back in
§6 with its datastore as it was.

```zsh
git fetch origin claude/odin-wazuh5-cutover-1798140146
```

```zsh
git switch claude/odin-wazuh5-cutover-1798140146
```

Five new passwords. Run this five times and keep each output in the editor
below. Each must then get **one** of `. , _ + : @ % ^ = ~ -` added, because
gen-secret writes letters and digits only and 5.0 wants a symbol too. Never
`!`, `$` or a quote.

```zsh
make gen-secret
```

```zsh
make secrets-edit STACK=soc
```

In the editor:

1. **Add** five keys, one password each:
   `WAZUH_INDEXER_ADMIN_PASSWORD`, `WAZUH_INDEXER_KIBANASERVER_PASSWORD`,
   `WAZUH_INDEXER_MANAGER_PASSWORD`, `WAZUH_MANAGER_API_PASSWORD` and
   `WAZUH_MANAGER_WUI_PASSWORD`.
2. **Delete** the five 4.14 keys: `INDEXER_PASSWORD`, `INDEXER_ADMIN_HASH`,
   `DASHBOARD_PASSWORD`, `DASHBOARD_PASSWORD_HASH` and `API_PASSWORD`.
3. **Leave** `WAZUH_REGISTRATION_PASSWORD` exactly as it is. It is what lets
   the agents back in without touching them.
   `VELOCIRAPTOR_INITIAL_ADMIN_PASSWORD` and `INGEST_TOKEN` stay too.

Save and quit. [`secrets/soc.example.yaml`](../../../secrets/soc.example.yaml)
says what each key is for. Then put the `WAZUH_INDEXER_ADMIN_PASSWORD` value
in Vaultwarden: it is the dashboard's `admin` login from now on.

If git has no identity on `odin` yet, set one for this repository first,
with the GitHub noreply address the repository's commits use:

```zsh
git config user.name "Garrett Allen"
```

```zsh
git config user.email "98648590+Gerrrt@users.noreply.github.com"
```

```zsh
git add secrets/soc.sops.yaml && git commit -m "chore(secrets): Wazuh 5.0 passwords for odin (ADR-0233)"
```

`odin` holds no GitHub key, so the push goes from the Mac, which fetches the
commit from `odin` first. The file is encrypted, so it is safe to move. On
the Mac:

```zsh
cd ~/code/Gerrrt/HomeLab && git fetch origin claude/odin-wazuh5-cutover-1798140146 && git switch claude/odin-wazuh5-cutover-1798140146 && git pull --ff-only
```

```zsh
GIT_SSH_COMMAND="ssh -i ~/.ssh/id_ed25519_github" git pull --ff-only ssh://barnabas@10.0.30.60/home/barnabas/code/Gerrrt/HomeLab claude/odin-wazuh5-cutover-1798140146
```

```zsh
git push origin claude/odin-wazuh5-cutover-1798140146
```

That push turns the pull request's two waiting checks green
(`check_compose_vars` and `check_credentials`). The rest of this does not wait
for them.

## 4. odin: move the 4.14 certificates aside, make the 5.0 directories

```zsh
sudo mkdir -p /srv/soc-data/rollback-4.14/certs
```

```zsh
sudo find stacks/soc/wazuh/certs -mindepth 1 -maxdepth 1 ! -name .gitkeep -exec mv -t /srv/soc-data/rollback-4.14/certs {} +
```

The files move and the directory stays: it holds a tracked `.gitkeep`, and
`make render` refuses when a directory `compose.yaml` mounts is missing.

```zsh
sudo ls -l /srv/soc-data/rollback-4.14/certs
```

The 4.14 leaves and `root-ca.pem` are there. The mint in §5 refuses to run
while a CA key sits where the containers can read it, and 4.14's
`certs/` held one, so this step is required, not tidiness.

```zsh
sudo install -d -o 101 -g 101 -m 0750 /srv/soc-data/wazuh5-indexer /srv/soc-data/wazuh5-manager-queue
```

```zsh
sudo ls -ln /srv/soc-data
```

`wazuh5-indexer` and `wazuh5-manager-queue` are `101 101` and `drwxr-x---`.
The 5.0 images run as uid and gid 101.

## 5. odin: render, then mint the 5.0 certificates

```zsh
make render STACK=soc
```

It writes `.env` and the three credentials files and `authd.pass` into
`stacks/soc/wazuh/credentials/.rendered/`. It refuses, and writes nothing, if
a key is missing or a password breaks 5.0's rule, and says which. Fix that in
§3's editor and run it again.

```zsh
docker compose -f stacks/soc/compose.yaml --profile certs run --rm wazuh.certs
```

```zsh
ls -ln stacks/soc/wazuh/certs/ stacks/soc/wazuh/ca/
```

`certs/` holds eleven `.pem` files, each `0 101` and `-rw-r-----`, among them
`wazuh.manager-remoted.pem` and `wazuh.manager-apid.pem`. `ca/` holds
`root-ca.pem` and `root-ca.key`. Keep `ca/`: every 5.0 agent will pin this CA
in phase 5, and `golem`'s nightly backup of the guest is its only other copy.

## 6. odin: start 5.0

```zsh
make up STACK=soc
```

The first pull is about 3 GB. Then watch it come up:

```zsh
make ps STACK=soc
```

Run it every minute or so. The indexer initialises its security index (about
a minute), the manager waits for it and starts the engine (about two more),
and the dashboard waits for both. Five minutes to all healthy is normal.

If the indexer or manager fails at once with *no such file or directory*, §4's
two directories are missing. If the indexer stays unhealthy:

```zsh
docker logs --tail 50 soc-wazuh-indexer
```

When all are healthy:

```zsh
make check-container-health STACK=soc
```

## 7. odin: load the detections

```zsh
python3 scripts/wazuh5_ruleset.py load --container soc-wazuh-indexer
```

It loads `stacks/soc/wazuh/ruleset/` into the indexer, replays every test
case, and promotes the lab's rules only if every case passes. The last line
says how many passed; a failure names the case and promotes nothing. A failure
here is a reason to stop and say so, not to retry until it passes.

## 8. Check it works

**The agents.** Give them ten minutes from §6, then in the lab's Grafana,
Explore, Prometheus datasource:

```promql
homelab_wazuh_agents{job="odin-metrics"}
```

```promql
homelab_wazuh_agent_active{job="odin-metrics"}
```

The first is a count per status; `active` must reach the number of agents
that were connected before §3, which are the domain guests that are switched
on plus `garuda`. The second names them, so an agent that did not come back is
named too. The collector runs every five minutes, so allow for that. An agent
still missing after twenty minutes: look at its own log
(`C:\Program Files (x86)\ossec-agent\ossec.log` on Windows,
`/var/ossec/logs/ossec.log` on `garuda`) for the enrolment, and say what it
shows.

**The indexer, and the exporter that reads it** (it now logs in with
`WAZUH_INDEXER_ADMIN_PASSWORD`):

```promql
elasticsearch_clusterinfo_up{job="wazuh-indexer"}
```

```promql
elasticsearch_cluster_health_status{job="wazuh-indexer",color="green"}
```

```promql
elasticsearch_cluster_health_active_shards{job="wazuh-indexer"}
```

The first two are `1`. The shard count is about 102 at first and must stay
under 180, where `WazuhIndexerShardBudgetNearlySpent` fires.

**Events arriving**, after half an hour:

```promql
increase(homelab_wazuh_engine_events_processed_total{job="odin-metrics"}[30m])
```

Non-zero, and climbing with the agents.

**The dashboard**, from a browser on Hicks: `https://10.0.30.60/`, user
`admin`, password `WAZUH_INDEXER_ADMIN_PASSWORD`. The browser warns about the
new self-signed certificate; that is expected. *Agents* lists them, and
*Discover* shows their events.

**Velociraptor**, from Hicks: `https://10.0.30.60:8889/` logs in as before,
and its clients show as connected.

## 9. Let it run a day

Leave it overnight before §10. What to look at in the morning: no
`WazuhIngestionStalled`, `WazuhEventsDropped`, `WazuhAgentsNotConnected` or
`WazuhIndexerHeapPressure` in Alertmanager, the shard count still near where §8
left it, and `free -g` on `odin` showing `available` above 4.

## 10. Merge

Read the pull request's diff, add `human-read`, and merge it. Then on `odin`:

```zsh
git switch main && git pull --ff-only
```

```zsh
make up STACK=soc
```

`make up` here changes nothing that is running; it confirms `main` and the
branch were the same. Then tell the thread: phase 5 (the agents to 5.0 on
1517) and phase 6 (removing 4.14's volumes, directories and the snapshot)
follow from here.

## 11. Rolling back

**Before §10**, from `odin`, as the first user:

```zsh
cd ~/code/Gerrrt/HomeLab
```

```zsh
make down STACK=soc
```

```zsh
sudo mkdir -p /srv/soc-data/rollback-4.14/certs-5.0
```

```zsh
sudo find stacks/soc/wazuh/certs -mindepth 1 -maxdepth 1 ! -name .gitkeep -exec mv -t /srv/soc-data/rollback-4.14/certs-5.0 {} +
```

```zsh
sudo cp -a /srv/soc-data/rollback-4.14/certs/. stacks/soc/wazuh/certs/
```

```zsh
git switch main
```

```zsh
make render STACK=soc
```

```zsh
make up STACK=soc
```

`main`'s `secrets/soc.sops.yaml` still holds the 4.14 keys, and 4.14's volumes
and directories were never touched, so this is 4.14 as it was at §3. The
agents ask for keys again, as they did at §6; check them as in §8. `ca/` and
the `wazuh5-*` directories can stay for the next attempt.

**After §10**, revert the merged pull request on GitHub, which restores the
4.14 files and the old SOPS keys, then the same commands, with
`git pull --ff-only` after `git switch main`.

**If neither works**, roll the whole guest back on `Saruman`, as root:

```zsh
qm shutdown 160 --timeout 300 && qm rollback 160 pre-wazuh5 && qm start 160
```

That also puts the guest back to 16 GiB, and loses anything Velociraptor
collected since §1.

## 12. Afterwards

A week after §10, with nothing rolled back, remove the snapshot on `Saruman`:

```zsh
qm delsnapshot 160 pre-wazuh5
```

4.14's volumes, `/srv/soc-data/indexer`, `manager-queue`, `manager-tmp` and
`rollback-4.14` stay until phase 6, which removes them with the 4.14 rule
files and the units that still check for `manager-queue`.
