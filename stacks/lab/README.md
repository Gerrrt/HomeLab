# Lab observability stack

[![host: alexander](https://img.shields.io/badge/host-alexander-30363d?style=plastic)](../../docs/network.md#imaginationlan--vlan-30--lab)
[![VLAN 30: ImaginationLAN](https://img.shields.io/badge/VLAN%2030-ImaginationLAN-2ea043?style=plastic)](../../docs/network.md#imaginationlan--vlan-30--lab)
![status: live](https://img.shields.io/badge/status-live-2ea043?style=plastic)
[![Prometheus](https://img.shields.io/badge/Prometheus-E6522C?style=plastic&logo=prometheus&logoColor=white)](https://prometheus.io)
[![Loki](https://img.shields.io/badge/Loki-F5A800?style=plastic&logo=grafana&logoColor=white)](https://grafana.com/oss/loki/)
[![Grafana](https://img.shields.io/badge/Grafana-F46800?style=plastic&logo=grafana&logoColor=white)](https://grafana.com/oss/grafana/)
[![Alloy](https://img.shields.io/badge/Alloy-F46800?style=plastic&logo=grafana&logoColor=white)](https://grafana.com/oss/alloy-opentelemetry-collector/)
[![Caddy](https://img.shields.io/badge/Caddy-1F88C0?style=plastic&logo=caddy&logoColor=white)](https://caddyserver.com)
[![Docker Compose](https://img.shields.io/badge/Docker%20Compose-2496ED?style=plastic&logo=docker&logoColor=white)](https://docs.docker.com/compose/)

Runs on `alexander` (10.0.30.40), VLAN 30 — a **guest on `Saruman`**, not the
hypervisor. A compose stack is Docker, and Docker rewrites the iptables of a
box whose own firewall ADR-0014 relies on, which is why `Saruman` carries the
native `.deb` agent instead ([#88]) and why this runs one level down.
[ADR-0020](../../docs/adr/0020-run-the-lab-stack-in-a-guest-with-its-own-prometheus.md).

```bash
make up STACK=lab        # from the repository root
```

| Service | Image | Port | Purpose |
| --- | --- | --- | --- |
| `prometheus` | `prom/prometheus` | 9090 (localhost) | Metrics store, remote-write receiver, rule evaluation |
| `loki` | `grafana/loki` | 3100 (localhost) | Log store, and the recording rules over Zeek's logs ([ADR-0252](../../docs/adr/0252-let-the-labs-loki-record-what-zeek-saw-for-prometheus-to-alert-on.md)) |
| `caddy` | `caddy` | 9443, 13100 (https) on 10.0.30.40; 3000 (https) | The ingest proxy: odin, phoenix, fenrir, golem, eden, garuda and fimbulwinter push through it with a token each; apart from the health paths, everything else on the segment gets a 401 ([#834]). On 3000 it is also Grafana's fence: Hicks's `10.0.50.0/24` only ([#1428](https://github.com/Gerrrt/HomeLab/issues/1428)) |
| `ingest-relay` | `grafana/alloy` | *internal* | Binds each agent token to its guest: caddy sends a token's pushes to its own two ports here, which force `host` and `instance` before Prometheus or Loki store anything ([ADR-0149](../../docs/adr/0149-bind-each-ingest-token-to-its-host-through-a-relay.md)) |
| `grafana` | `grafana/grafana` | *internal* (https) | Dashboards, the one service a human opens, through caddy's 3000 |
| `alloy` | `grafana/alloy` | 12345 (localhost) | Metric and log collection |
| `docker-socket-proxy` | `tecnativa/docker-socket-proxy` | *internal* | Holds the Docker socket so Alloy does not: GET-only, the estate's allowlist ([#836](https://github.com/Gerrrt/HomeLab/issues/836)) |

Seven services, where the estate has twelve. What is absent is as deliberate as
what is here:

- **No Alertmanager.** Nothing in the lab pages. ADR-0020 decided it, and it is
  explicitly not an answer to [#257] — that asks whether the lab's *liveness*
  may cross to the estate even though its telemetry may not.
- **No snmp-exporter.** `shiva`, the only SNMP device on this segment, is
  polled by the estate over the exception ADR-0013 records. Two stacks polling
  one device is two answers to "when did it last respond".
- **No blackbox-exporter, no renderer.** Nothing to probe from here yet, and
  the one dashboard is not screenshotted into `docs/images/`.

## Why this exists at all

ADR-0007: **lab telemetry stays in the lab.** Nothing in this stack
remote-writes to `10.0.99.20`; both of Alloy's sinks are services in this
compose file. The one exception on this segment predates it and belongs to the
hypervisor, not to any guest — `Saruman`'s own agent, over a single unlogged
pass ([#88]).

## Layout

```text
compose.yaml               seven services, three networks, health-gated ordering
Caddyfile                  the ingest proxy's token table and path allowlist
ingest-relay/relay.alloy   the relay's token table; the mechanism is the
                           estate's ingest-relay/bind.alloy, mounted unchanged
.env.example               non-sensitive tunables — edit this, not .env
prometheus/
  prometheus.yaml          seven scrape jobs — this stack's five, the domain's
                           windows_exporter and odin's Velociraptor; no
                           alerting block, no file_sd
  rules/lab.rules.yaml     36 rules — four for this stack watching itself,
                           one for its agents dropping log lines (#1552),
                           one for a guest's Alloy stopping (not
                           on-demand eden's),
                           one for the ingest relay dropping a series
                           (ADR-0149),
                           two for the guests' disks, one for an OOM kill
                           on any guest, four for the domain
                           ADR-0029 sized, eight for golem's backups
                           (ADR-0053), three for fenrir's Zeek archive
                           prune (#850), five for the guests' patch
                           state, two for whether fenrir is still an
                           appliance (#1577) and four for the lab's own
                           leaf
  rules/soc.rules.yaml     20 rules — the SOC's indexer on odin, whose health is
                           pushed here by stacks/soc's Alloy (ADR-0030); the
                           manager's agents, queues and drops, from odin's
                           wazuh-manager-state collector, and on Wazuh 5.0
                           the days left on its agent certificate
                           (ADR-0219); each agent's SCA
                           score and High and Critical vulnerability count,
                           from its wazuh-posture-state collector; Zeek's
                           conn stream, from fenrir's Alloy (#1038); and
                           directory replication by a host that is not a DC,
                           with the ruler that records it (ADR-0252)
  tests/lab.test.yaml      promtool unit tests; every rule in lab.rules.yaml,
                           firing + quiet
  tests/soc.test.yaml      the same for soc.rules.yaml
loki/
  loki-config.yaml         single-binary, filesystem, 15-day retention; its
                           ruler only records, into this stack's Prometheus
  rules/zeek.rules.yaml    what Zeek's logs are counted for, and a heartbeat; no
                           alerts, with no Alertmanager to send one to (ADR-0252)
  tests/zeek.test.yaml     scripts/test_loki_rules.py cases, firing + quiet
grafana/
  provisioning/            two datasources + dashboard provider
  dashboards/              lab-overview.json, and the README on what it draws
```

No `alloy/` directory, deliberately. `compose.yaml` mounts `config.alloy`,
`logs.alloy` and `docker.alloy` out of `../observability/alloy/` — ADR-0007 asks for the agent
config "reused unchanged", and a copy is reused-until-someone-edits-one.
`scripts/deploy-agent.sh` exists because `oracle` drifted four separate ways
from a hand-copied agent setup; its header states the rule as *"the fix is to
not copy."* `syslog.alloy` is not mounted: it opens a UDP listener for the
firewall's logs, which is the monitoring host's job and would be the wrong
thing entirely on this segment.

## The ingest proxy, and the order it goes in

Since [#834], `caddy` is the only way in to Prometheus and Loki, which are on
loopback. It holds `10.0.30.40:9443` for Prometheus and `:13100` for Loki, over
TLS since [#1430] (below); until 2026-11-12 it held the plain `9090` and
`3100`. odin, phoenix, fenrir, golem, eden, garuda and fimbulwinter push with a token each, and
everything else on the segment gets a 401, except the two health paths
(`/-/healthy` and `/-/ready` on 9443, `/ready` on 13100), which answer without a
token. The 401s include `/-/quit`, Loki's
delete API, and any query without the reader token.

**Clients first, then the proxy.** Prometheus and Loki ignore an
`Authorization` header they do not need, so a client that starts sending its
token early loses nothing. A proxy that goes up before its clients refuses
their pushes until each one catches up.

1. **On `alexander`**, generate eight tokens with `openssl rand -hex 32` and add
   them with `make secrets-edit STACK=lab`. The keys are `INGEST_TOKEN_ODIN`,
   `_PHOENIX`, `_FENRIR`, `_GOLEM`, `_EDEN`, `_GARUDA`, `_FIMBULWINTER` and
   `_READER`, and
   [`secrets/lab.example.yaml`](../../secrets/lab.example.yaml) says where each
   one goes. Do not `make up` yet.
2. **On `odin`**, set `INGEST_TOKEN` to `INGEST_TOKEN_ODIN` with `make
   secrets-edit STACK=soc`, then `make up STACK=soc`.
3. **On `fenrir`**, which has no secrets file yet, follow
   [`build-the-sensor-guest.md`](../../docs/runbooks/build-the-sensor-guest.md)
   §4: install `sops` and `age`, then run `make secrets-init STACK=sensor` and
   `make secrets-edit STACK=sensor`, then `make up STACK=sensor`. Commit
   `.sops.yaml` and the new file through a pull request.
4. **From the Mac**, export `INGEST_TOKEN` (phoenix's) and
   `INGEST_TOKEN_READER`, then re-run `deploy-agent.sh` for phoenix
   ([`build-the-jumpbox.md`](../../docs/runbooks/build-the-jumpbox.md) §6).
   The other four clients take theirs in their own builds: `golem` in
   [`build-the-backup-guest.md`](../../docs/runbooks/build-the-backup-guest.md),
   `eden` in [`build-the-bloodhound-guest.md`](../../docs/runbooks/build-the-bloodhound-guest.md)
   §5, `garuda` in [`build-the-analyst-workstation.md`](../../docs/runbooks/build-the-analyst-workstation.md)
   and `fimbulwinter` in [`build-fimbulwinter.md`](../../docs/runbooks/build-fimbulwinter.md).
5. **On `alexander`**, `make up STACK=lab`. The proxy is now in front.

**Then prove it.** From any VLAN 30 address with a checkout, or on `alexander`
against its own address, each of these must print `401`. They name the TLS
ports, which are the only ones open since 2026-11-12 (#1430):

```bash
curl -s -o /dev/null -w '%{http_code}\n' --cacert stacks/observability/alloy/ingest-ca.pem -X POST https://10.0.30.40:9443/-/quit
```

```bash
curl -s -o /dev/null -w '%{http_code}\n' --cacert stacks/observability/alloy/ingest-ca.pem -X POST https://10.0.30.40:13100/loki/api/v1/delete
```

```bash
curl -s -o /dev/null -w '%{http_code}\n' --cacert stacks/observability/alloy/ingest-ca.pem -X POST https://10.0.30.40:9443/api/v1/write
```

The seven clients must still deliver. In the lab's Grafana, `up` and the
newest log line for `odin`, `phoenix`, `fenrir`, `golem`, `eden`, `garuda` and
`fimbulwinter` should be minutes old. `eden` is off between sessions, so its newest data is
from its last session.
`docker logs lab-ingest-proxy` lists any refused request, with the client its
token mapped to. A client still on its old config shows there as `-`.

Nothing pages if this later stops being true. The lab has no blackbox exporter
and no Alertmanager (ADR-0020), so the three `curl`s are the check, re-run after
any change to the Caddyfile. [#858], closed 2026-10-07, made a crashed lab
service page through the estate; it does not cover this.

## The move to TLS (#1430)

**Done 2026-11-12.** Since [#1430], the proxy serves its two allowlists over
TLS under the estate CA, on `9443` (Prometheus) and `13100` (Loki), with
Grafana's leaf, `grafana-lab.matrix.elysium`, which already names
`10.0.30.40`. Every agent's configuration points at the TLS ports and mounts
the committed estate CA, `stacks/observability/alloy/ingest-ca.pem`. All six
agents had moved by 2026-11-12, and the plain `9090` and `3100` were closed
that day. The steps are kept as the record of how it was done.

**The proxy first, then the agents, then close.** The reverse of #834's order,
because here the clients' new configuration is what needs a server to answer
it.

1. **On `alexander`**, `git pull`, then `make up STACK=lab`. Both pairs of
   ports are now up. Prove the new pair:

   ```bash
   curl -s -o /dev/null -w '%{http_code}\n' --cacert stacks/observability/alloy/ingest-ca.pem https://10.0.30.40:9443/-/ready
   curl -s -o /dev/null -w '%{http_code}\n' --cacert stacks/observability/alloy/ingest-ca.pem -X POST https://10.0.30.40:13100/loki/api/v1/delete
   curl -s -o /dev/null -w '%{http_code}\n' http://10.0.30.40:9443/-/ready
   ```

   `200`, `401` and `400`: TLS answers under the CA, the allowlist holds, and
   plain http to a TLS port is refused rather than redirected.
2. **Each guest, at its own pace.** On `odin`, `fenrir`, `eden` and `garuda`,
   `git pull`, then `make up STACK=soc`, `sensor`, `bloodhound` or `analyst`.
   For `phoenix` and `golem`, re-run `deploy-agent.sh` from the Mac with
   `--monitoring-host 10.0.30.40`. Its arrival check now runs over `https` on
   `9443` and `13100`. Served pushes are not logged by the proxy, so the
   proof is on each guest: the Alloy's `LOKI_URL` reads `https://…:13100`, its
   log has no `x509` or `connection refused`, and the lab's Grafana shows the
   host's newest data minutes old.
3. **Close the plain ports,** in a second change once all six have moved:
   delete the `:9090` and `:3100` sites from the `Caddyfile` and their two
   `ports:` lines, then `make up STACK=lab`. An agent that was missed then
   fails loudly, with a refused connection. Merged 2026-11-12. Before its
   `make up`, prove nothing on the segment still uses the plain ports. On
   `alexander`:

   ```bash
   ss -tn state established '( sport = :9090 or sport = :3100 )'
   ```

   Only `127.0.0.1` peers may be listed: the stores' own loopback. A
   `10.0.30.x` peer is an agent still on plain http; move it first. Then, on
   `alexander`, `git pull` and `make up STACK=lab`, and prove it closed:

   ```bash
   curl -s -o /dev/null -w '%{http_code}\n' --max-time 5 http://10.0.30.40:9090/-/ready
   curl -s -o /dev/null -w '%{http_code}\n' --max-time 5 http://10.0.30.40:3100/ready
   ```

   Both print `000`: nothing answers on the plain ports.

[#1430]: https://github.com/Gerrrt/HomeLab/issues/1430

## Things worth knowing before editing

- **CI validates this stack.** It did not when the directory first landed —
  every checker was pinned to `stacks/observability` — and [#263] fixed that:
  `scripts/stacks.sh` is now the one definition of what a stack is, and
  `validate.sh`, `ci.yml`, `pin-digests.sh` and the Python checkers all read it.
  What that does *not* cover is stated below.
- **Nothing converges this stack, either.** [#99] replaced deploying over SSH
  with `scripts/converge.sh` on an hourly timer, and that script converges
  only `observability`, `sensitive` and `media`, on their own hosts; it
  refuses any other `--stack`, and no lab host runs it. This
  stack is deployed by hand, on this guest, and a commit that changes it
  reaches the lab when someone goes and applies it. Worth knowing before
  assuming a merged change is running.
- **`prometheus.yaml` is a single-file bind mount, so an editor that writes a
  new inode is a silent no-op.** `compose.yaml` mounts
  `./prometheus/prometheus.yaml` as a file, not a directory, so the container
  pins the inode it started with. Editing with `sed -i`, or any editor that
  replaces the file, leaves the container reading the *old* inode — and a
  `make reload` (SIGHUP) re-reads that stale inode too, so the change looks
  applied on the host and never reaches Prometheus. Edit in place (preserving
  the inode) or, after any inode-replacing edit, `docker restart lab-prometheus`
  so it re-opens the path. This cost real confusion turning on the `windows`
  job (#414 §8).
- **The retention figures are a bound, not a measurement.** 15 days and 4 GiB,
  against ADR-0007's "sized against spindles, not RAM". `compose.yaml` carries
  the queries to re-derive them from real ingest, and
  `PrometheusSizeRetentionActive` is what says the ceiling started binding.
- **Grafana needs its own leaf, from the same CA as the estate's.** The
  `grafana` DNS SAN is load-bearing: the `grafana` scrape job connects to the
  compose service name and verifies against it.

  ```bash
  make certs ARGS="--host grafana-lab.matrix.elysium --ip 10.0.30.40 --dns grafana"
  ```

- **Secrets are one key, and it is created on this guest.** See
  [`secrets/lab.example.yaml`](../../secrets/lab.example.yaml) — running
  `make secrets-init STACK=lab` on the monitoring host would give one age key
  both stacks, and `bootstrap.sh` now refuses rather than doing it quietly.
- **Prometheus and Loki are on loopback, and `caddy` is the only way in.**
  ADR-0012 publishes a port only when something off-host uses it. [#265] was
  expected to make the first such client and did not:
  [ADR-0029](../../docs/adr/0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md)
  has this Prometheus **scrape** the Windows domain instead, so the connection
  travels outward and nothing new listens on the segment that exists to hold
  attackers. The first clients with no scrape alternative were `odin`,
  [`stacks/soc`](../soc)'s guest
  ([ADR-0030](../../docs/adr/0030-give-the-security-tooling-its-own-guest-and-its-own-stack.md)),
  whose Alloy pushes here, and `phoenix`, the deployment host
  ([ADR-0043](../../docs/adr/0043-keep-the-ca-on-prometheus-and-build-phoenix-as-the-deployment-host.md)).
  [`build-the-jumpbox.md`](../../docs/runbooks/build-the-jumpbox.md) §5
  published the two plain ports for them in 2026-09
  ([#436](https://github.com/Gerrrt/HomeLab/issues/436)); [#834] put `caddy`
  and a token per client in front, and since 2026-11-12 the stores are on
  `127.0.0.1` and the seven push clients reach them only through `caddy` on
  `9443` and `13100`, over TLS
  ([*The ingest proxy*](#the-ingest-proxy-and-the-order-it-goes-in)).
- **Image tags are pinned here but bumped separately.** `.github/dependabot.yml`
  now watches this directory as well as the estate's, so the two do not drift.
  Versions are deliberately absent from the table above — Dependabot only edits
  `compose.yaml`, so a version written anywhere else goes stale the moment it
  lands (#73).

## How the memory limits were derived

By the sibling stack's rule (#114): bound anonymous memory, not page cache,
with a multiple chosen per service. `alexander` had no per-container cAdvisor
series at the time, because Docker's containerd image store is one cAdvisor's
Docker factory cannot read. So these came from each service's own
`process_resident_memory_bytes`, which on 2026-11-25 matched the cgroup's
`anon` plus `file_mapped` (`prometheus` 313 against 183 + 130 MiB, `loki` 193
against 108 + 85, `alloy` 279 against 99 + 168).

Read over 2026-11-10 to 11-25, the whole of this Prometheus's retention. MiB:

| Service | Median RSS | Peak RSS | Limit | Limit / peak |
| --- | --- | --- | --- | --- |
| `prometheus` | 306 | 372 | 1024 | 2.8x |
| `loki` | 191 | 254 | 768 | 3.0x |
| `grafana` | about 775 | about 850 | 1536 | 1.8x |
| `alloy` | 288 | 300 | 768 | 2.6x |

- **`grafana` is not one process.** It runs bundled plugin binaries beside
  `grafana-server`, and the metric sees only the server: 349 of the 775 MiB the
  container held on 2026-11-25. The server's own peak was 71 MiB above that, so
  the container's is taken as about 850.
- **`prometheus` rose from 332 to 372** as the head grew, so it has room to
  keep doing that. **`loki` never spiked:** 354,000 old lines rejected after a
  restart on 2026-11-24 left it at 222.
- **`caddy`, `docker-socket-proxy` and `ingest-relay`** have limits set by the
  changes that added them, not by this window.
- `alexander` has since moved to `overlay2` (read 2026-12-22; when is not
  recorded). Whether it now has a fortnight of `container_memory_rss` to
  re-derive from has not been checked.

## Validate before deploying

```bash
make validate
```

Covers this stack and the estate's together, and names which is which on every
line. `make check-rules STACK=lab` narrows it to this stack's Prometheus rules
and their unit tests.

What `make validate` still does **not** prove about this stack, in the order it
matters:

- **That it runs.** It has — `alexander` was built and this stack brought up
  on 2026-09-05 ([#262]) — but nothing in `make validate` knows that. Every
  check is static: configs parse, images resolve, healthcheck binaries exist
  inside their pinned images. None of it says the seven services come up and
  talk to each other; that is
  [`build-the-lab-guest.md`](../../docs/runbooks/build-the-lab-guest.md) §7,
  by hand.
- **That its Grafana serves.** `check_dashboard_roundtrip.sh` boots the pinned
  Grafana against the estate's dashboards only. Lab Overview's queries are
  parsed by promtool and Loki's ruler, but nothing boots this Grafana with it.
- **That the retention figures are right.** They are a bound, not a
  measurement — see above.

[#99]: https://github.com/Gerrrt/HomeLab/issues/99
[#262]: https://github.com/Gerrrt/HomeLab/issues/262
[#88]: https://github.com/Gerrrt/HomeLab/issues/88
[#257]: https://github.com/Gerrrt/HomeLab/issues/257
[#263]: https://github.com/Gerrrt/HomeLab/issues/263
[#265]: https://github.com/Gerrrt/HomeLab/issues/265
[#834]: https://github.com/Gerrrt/HomeLab/issues/834
[#858]: https://github.com/Gerrrt/HomeLab/issues/858
