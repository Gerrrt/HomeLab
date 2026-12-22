# BloodHound stack

[![host: eden](https://img.shields.io/badge/host-eden-30363d?style=plastic)](../../docs/network.md#imaginationlan--vlan-30--lab)
[![VLAN 30: ImaginationLAN](https://img.shields.io/badge/VLAN%2030-ImaginationLAN-2ea043?style=plastic)](../../docs/network.md#imaginationlan--vlan-30--lab)
![status: live](https://img.shields.io/badge/status-live-2ea043?style=plastic)
[![BloodHound CE](https://img.shields.io/badge/BloodHound%20CE-c0392b?style=plastic)](https://github.com/SpecterOps/BloodHound)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-4169E1?style=plastic&logo=postgresql&logoColor=white)](https://www.postgresql.org)
[![Docker Compose](https://img.shields.io/badge/Docker%20Compose-2496ED?style=plastic&logo=docker&logoColor=white)](https://docs.docker.com/compose/)

Attack-path analysis for the lab domain, `ad.matrix.elysium`: which path to
Domain Admin exists, so that Wazuh, Zeek and Sysmon can be asked whether they
saw it ([#451](https://github.com/Gerrrt/HomeLab/issues/451)). It runs on
`eden` (`10.0.30.41`, ImaginationLAN / VLAN 30), a guest on `Saruman`, **built
2026-10-07**, that is off between sessions.
[ADR-0081] is the decision: why `Saruman` and not `gandalf`, Winterfell or the
domain, why it is off by default, and why nothing here is backed up.
[`build-the-bloodhound-guest.md`] is the build.

```bash
make secrets-init STACK=bloodhound     # on eden, once: its own age key and rule
make secrets-edit STACK=bloodhound     # the four values in secrets/bloodhound.example.yaml
make up STACK=bloodhound
```

| Service | Image | Port | Purpose |
| --- | --- | --- | --- |
| `bloodhound` | `specterops/bloodhound` | *internal* (https) | The API, the ingest workers and the UI. TLS on a leaf from the estate's CA. Serves the SharpHound and AzureHound release it was built with |
| `caddy` | `caddy` | 8443 (https) | The UI's fence: answers Hicks's `10.0.50.0/24` only and refuses the rest of VLAN 30, the weak domain included, with BloodHound's own leaf ([#1428](https://github.com/Gerrrt/HomeLab/issues/1428); [ADR-0213] records it, and why the range uploads go to its own guest rather than straight here as ADR-0081 first said) |
| `app-db` | `postgres` | *internal* | Users, saved queries, upload jobs, audit log, **and the graph**: BloodHound's Postgres graph driver, not upstream's default Neo4j ([ADR-0081]) |
| `alloy` | `grafana/alloy` | 12345 (localhost) | This guest's collector. Pushes to `alexander`, and scrapes BloodHound's metrics as `job="bloodhound"` |
| `docker-socket-proxy` | `tecnativa/docker-socket-proxy` | *internal* | Holds the Docker socket so Alloy does not: GET-only, the estate's allowlist ([#836](https://github.com/Gerrrt/HomeLab/issues/836)) |

## A session

The guest is tagged `on-demand`
([ADR-0079](../../docs/adr/0079-tag-on-demand-guests-and-leave-them-out-of-the-stopped-guest-alert.md)),
so a session starts and ends on `Saruman`:

```bash
qm start 141       # the containers come back on their own
```

```bash
qm shutdown 141    # when done; nothing pages
```

Between the two:

1. Download SharpHound from the UI's *Download Collectors*. That way its
   version is the one this server's schema expects.
2. Collect from a domain-joined host.
3. Upload the zip under *Administration → File Ingest*.

A collection replaces nothing. A fresh exercise starts from *Administration →
Database Management → Clear data*.

## Snapshots and the path diff

`scripts/bloodhound_paths.py` asks the same questions after every
collection, from `paths.json`, and keeps the answers as sorted lines, by name
([ADR-0191](../../docs/adr/0191-diff-bloodhound-snapshots-against-the-weakness-tags.md)).
Run it on the Hicks workstation that uses the UI, with an API token made under
*My Profile → API Key Management*:

```bash
export BH_TOKEN_ID=... BH_TOKEN_KEY=...      # this shell only; never in a file
python3 scripts/bloodhound_paths.py snapshot --url https://10.0.30.41:8443 \
  -o ~/bloodhound-snapshots/$(date -u +%Y%m%dT%H%MZ)-all-off.json
python3 scripts/bloodhound_paths.py assert ~/bloodhound-snapshots/<that file>
python3 scripts/bloodhound_paths.py diff <older snapshot> <newer snapshot>
```

- **`assert`** takes the tags that were on, `--present kerberoast,dcsync`;
  every other tag is taken as off, and the honey account as present. Each
  tag on must have added its lines, each off must not have, and Domain Users
  must have no path to Domain Admins. The table it prints goes in the
  exercise record.
- **`diff`** shows what changed between two collections, query by query. A
  snapshot with every tag off, then one with a tag on, shows what that tag
  adds to the graph and nothing else.
- **The snapshots stay on the workstation.** Like the graph, they are a map of
  the lab's weaknesses: not in this repository, not on VLAN 99.

`paths.json` names the accounts the weakness roles make, and the script's
self-test, in CI, fails if it and `group_vars/all.yaml` disagree.

## The second instance: `fimbulwinter`

The same stack runs on `fimbulwinter` (`10.0.30.31`, VMID 131 on `gandalf`),
the range's BloodHound CE, **built 2026-12-15** ([ADR-0213]). It differs from
`eden` in four ways:

- **Always on**, not `on-demand`: `ragnarok`'s `bh-autoingest` uploads every
  collector zip to it whenever a box is worked.
- **Deployed as an instance**: `make up STACK=bloodhound INSTANCE=fimbulwinter`.
  [`instances/fimbulwinter.env`](instances/fimbulwinter.env) overrides
  `.env.example`: the address BloodHound puts in its links, Alloy's host name,
  and Caddy's allow-list, which admits `ragnarok` at `10.0.30.32` as well as
  Hicks.
- **Its own secrets**, `secrets/fimbulwinter.sops.yaml`, with its own key.
- **Its own ingest token** for the lab, `INGEST_TOKEN_FIMBULWINTER`.

[`build-fimbulwinter.md`](../../docs/runbooks/build-fimbulwinter.md) is the
build. *A session* above is `eden`'s; what follows holds for both.

## What nothing alerts on

`app-db`. It has a `pg_isready` healthcheck, but the lab's Prometheus has no
container-state rule and Alloy scrapes only BloodHound's own metrics, so a
dead or unhealthy `app-db` is read only through BloodHound failing with it:
`InstanceDown` for `job="bloodhound"` if the app stops answering its scrape,
or the UI erroring mid-session. Whether a lost database takes the scrape down
with it depends on how BloodHound behaves, which nothing here has tested. A
session is someone at the UI, so the cost is a session that finds it, not a
silent loss.

`caddy`, the UI's fence. Its healthcheck is read by nothing: the lab has no
blackbox prober, and `up{job="bloodhound"}` is scraped from the app's own
metrics port, past Caddy. A dead or mis-filtering proxy is found by whoever
next opens the UI, and on `fimbulwinter` by `bh-autoingest`'s uploads failing.

## What it keeps, and what it does not

- **The graph is a map of the lab's weaknesses.** It stays on the lab segment,
  and nothing of it crosses to VLAN 99 (ADR-0007). Alloy ships this guest's
  telemetry and container logs to `alexander`, not the graph.
- **Nothing is backed up** (ADR-0081). A lost graph is one collection run
  away. Saved queries are the one thing that is not, and
  [`build-the-bloodhound-guest.md`] § 8 says what to do if they ever matter.
- **Cypher mutations stay off**, as upstream ships them, so that a query typed
  in the UI cannot rewrite the graph it is reading.

[ADR-0081]: ../../docs/adr/0081-run-bloodhound-ce-on-a-saruman-guest.md
[ADR-0213]: ../../docs/adr/0213-give-the-range-its-own-bloodhound-guest-and-ship-zips-to-it.md
[`build-the-bloodhound-guest.md`]: ../../docs/runbooks/build-the-bloodhound-guest.md
