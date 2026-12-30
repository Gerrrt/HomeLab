# Observability stack

[![host: prometheus](https://img.shields.io/badge/host-prometheus-30363d?style=plastic)](../../docs/network.md#winterfell--vlan-99--management)
[![VLAN 99: Winterfell](https://img.shields.io/badge/VLAN%2099-Winterfell-f85149?style=plastic)](../../docs/network.md#winterfell--vlan-99--management)
![status: live](https://img.shields.io/badge/status-live-2ea043?style=plastic)
[![Prometheus](https://img.shields.io/badge/Prometheus-E6522C?style=plastic&logo=prometheus&logoColor=white)](https://prometheus.io)
[![Alertmanager](https://img.shields.io/badge/Alertmanager-E6522C?style=plastic&logo=prometheus&logoColor=white)](https://prometheus.io/docs/alerting/latest/alertmanager/)
[![Loki](https://img.shields.io/badge/Loki-F5A800?style=plastic&logo=grafana&logoColor=white)](https://grafana.com/oss/loki/)
[![Grafana](https://img.shields.io/badge/Grafana-F46800?style=plastic&logo=grafana&logoColor=white)](https://grafana.com/oss/grafana/)
[![Alloy](https://img.shields.io/badge/Alloy-F46800?style=plastic&logo=grafana&logoColor=white)](https://grafana.com/oss/alloy-opentelemetry-collector/)
[![snmp_exporter](https://img.shields.io/badge/snmp__exporter-E6522C?style=plastic&logo=prometheus&logoColor=white)](https://github.com/prometheus/snmp_exporter)
[![blackbox_exporter](https://img.shields.io/badge/blackbox__exporter-E6522C?style=plastic&logo=prometheus&logoColor=white)](https://github.com/prometheus/blackbox_exporter)
[![Caddy](https://img.shields.io/badge/Caddy-1F88C0?style=plastic&logo=caddy&logoColor=white)](https://caddyserver.com)
[![Docker Compose](https://img.shields.io/badge/Docker%20Compose-2496ED?style=plastic&logo=docker&logoColor=white)](https://docs.docker.com/compose/)

Runs on `prometheus` (10.0.99.20), VLAN 99.

```bash
make up        # from the repository root
```

| Service | Image | Port | Purpose |
| --- | --- | --- | --- |
| `prometheus` | `prom/prometheus` | 9090 (localhost) | Metrics store, remote-write receiver, rule evaluation |
| `alertmanager` | `prom/alertmanager` | 9093 (localhost) | Alert routing, grouping, inhibition |
| `loki` | `grafana/loki` | 3100 (localhost) | Log store |
| `caddy` | `caddy` | 9090, 3100 (`INGEST_BIND_ADDR`, https) | The ingest proxy: TLS on a lab-CA leaf (#764), a bearer token per agent to push, a reader token to query and to GET Alertmanager's alert list (ADR-0202), the admin and delete APIs to nobody (#182) |
| `ingest-relay` | `grafana/alloy` | *internal* | Binds each agent token to its host: the proxy sends a token's pushes to its own ports here, which force `host` and `instance` before Prometheus or Loki see them ([ADR-0149](../../docs/adr/0149-bind-each-ingest-token-to-its-host-through-a-relay.md)) |
| `grafana` | `grafana/grafana` | 3000 (https) | Dashboards — the main published UI |
| `snmp-exporter` | `prom/snmp-exporter` | *internal* | SNMP polling proxy |
| `blackbox-exporter` | `prom/blackbox-exporter` | *internal* | Probes from outside a service: is it reachable, and what did the resolver answer |
| `alloy` | `grafana/alloy` | 12345 (localhost) | Metric and log collection |
| `opencanary` | built from `opencanary/` | 21, 23, 80, 1433, 2222, 3306, 3389, 5900, 6379 (`INGEST_BIND_ADDR`) | The decoy: answers as an FTP, telnet, SSH, web, MSSQL, MySQL, RDP, VNC and Redis server on its own network, and nothing legitimate connects, so one event is the alert `DecoyTouched` ([ADR-0187](../../docs/adr/0187-put-an-opencanary-decoy-on-the-management-segment.md)) |
| `speedtest-tracker` | `lscr.io/linuxserver/speedtest-tracker` | 8443 (https) | Ookla speed test every 30 minutes, its history UI, and the latest result for Prometheus (#914) |
| `docker-socket-proxy` | `tecnativa/docker-socket-proxy` | *internal* | Holds the Docker socket so Alloy does not: GET-only, an allowlist of endpoints ([#193](https://github.com/Gerrrt/HomeLab/issues/193)) |

A thirteenth service, `renderer` (`grafana/grafana-image-renderer`), is in
`compose.yaml` behind the `capture` profile. `make up` neither pulls nor starts
it; `scripts/capture-screenshots.sh` runs it for one `make screenshots` capture
and removes it ([`docs/images/README.md`](../../docs/images/README.md)). It is
not one of the twelve.

A fourteenth, `probe`, is built from `probe/` and sits behind the `journeys`
profile ([ADR-0163](../../docs/adr/0163-prove-household-logins-with-a-browser-probe.md)).
Once started, it logs in to Immich, Paperless and Home Assistant every 15
minutes in a real Chromium, renders the office wall and every Glance page and
reads them back (`wall-render`, `glance-render`, which need no login), and
writes `homelab_journey_*` for each. It stays
off until [`enable-the-login-journeys.md`](../../docs/runbooks/enable-the-login-journeys.md)
has been followed, and is not one of the twelve either.

Ten more are in `compose.yaml` only to hold a pinned image, so Dependabot and
`make pin-digests` see it, and none runs in the stack: `archiver` (profile
`backup`, the throwaway container `scripts/backup-volumes.sh` tars volumes
through), `gitleaks` and `trivy` (`scan`, the secret scan and the weekly CVE
scan), and `actionlint`, `editorconfig-checker`, `zizmor`, `markdownlint-cli2`,
`shellcheck`, `packer` and `tofu` (`lint`, the linters of `scripts/lint.sh`).
`make up` neither pulls nor starts any of them.

"(localhost)" means bound to `127.0.0.1`: reachable from the monitoring host
itself and over the compose network, and from no VLAN at all. A port is
published only when something off-host uses it, and Alertmanager's port is
not (#70): the one off-host read of it, its alert list for the wall and Glance,
goes through `caddy` with the reader token (ADR-0202), and nothing off-host can
post to it or set a silence. Prometheus and Loki are used off-host, but only through
`caddy`, which holds the host's address on the same two ports, serves them
over TLS (ADR-0086) and wants a token first (ADR-0067). Grafana binds to `BIND_ADDR`, and the Alloy syslog receiver,
TLS-only on 6514/tcp since #1049, to `INGEST_BIND_ADDR`. Reasoning in
[`docs/architecture.md`](../../docs/architecture.md#ports).

## Layout

```text
compose.yaml               all twelve services, six networks, health-gated ordering
Caddyfile                  the ingest proxy's policy: which token may reach which path
.env.example               non-sensitive tunables (ports, retention, bind address)
                           edit this, not .env — .env is regenerated on `make up`
prometheus/
  prometheus.yaml          scrape config; SNMP via file_sd
  targets/snmp.yaml        SNMP targets — hot-reloaded, no restart needed
  targets/node.yaml        node_exporter scrapes, for the hosts that run no Alloy (smaug, heimdall)
  targets/blackbox*.yaml   probe targets, http, dns and latency — hot-reloaded, no restart
  rules/*.rules.yaml       214 alert rules: host, network, ups, containers, blackbox,
                           dns, backup, ids, deploy, stack, internet, slo, watchdog,
                           range and controls
  tests/*.test.yaml        promtool unit tests — assert the rules can fire
blackbox/blackbox.yaml     probe modules — reachability, and what a resolver said
alertmanager/
  alertmanager.yaml        severity + category routing, inhibition
loki/
  loki-config.yaml         single-binary, filesystem, 30-day retention
  rules/*.rules.yaml       42 LogQL rules, security, deception, display, Home Assistant, watchdog and NUT, evaluated by Loki's ruler
  tests/*.test.yaml        LogQL rule tests — a firing and a quiet case for every rule
alloy/                     the agent config — Alloy loads the directory
  config.alloy             every monitored host: the metrics pipeline
  logs.alloy               the log pipeline, split out of config.alloy (ADR-0126);
                           every monitored host except a metrics-only one
  docker.alloy             hosts with a Docker socket
  syslog.alloy             this host only: the listener morpheus sends to
  ingest-ca.pem            the lab CA the agents verify the ingest proxy against
  alloy-deb.sha256         the Alloy .deb checksums scripts/deploy-agent.sh installs
                           a native host's package against; not config
ingest-relay/
  relay.alloy              binds each agent token to its host (ADR-0149); not in
                           alloy/, which the host agent loads whole
  bind.alloy               bound_metrics and bound_logs, the mechanism both stacks'
                           relays load; relay.alloy is only the table of tokens
docker-socket-proxy/
  haproxy.cfg              the GET-only allowlist in front of the Docker socket (#193)
opencanary/                the decoy's image: Dockerfile, hash-pinned requirements, config
probe/                     the login-journey probe's image and journeys/ (ADR-0163)
snmp-exporter/
  generator.yaml           source of truth — edit this
  snmp.yaml                generated, never hand-edited; ${PLACEHOLDER} communities
grafana/
  provisioning/            datasources + dashboard provider
  dashboards/*.json        8 dashboards, 159 panels
  dashboards/README.md     conventions that hold across all of them
```

## Things worth knowing before editing

- **`snmp-exporter/snmp.yaml` is generated.** Edit `generator.yaml` and run
  `make snmp-generate`. Its community strings are `${PLACEHOLDERS}`;
  `scripts/render-config.sh` renders the real file into a gitignored
  `.rendered/` directory at deploy time.
- **Grafana UI edits are captured with `make dashboards-export`**, not by hand.
  The JSON in git stays the source of truth — a file change re-provisions over
  Grafana's copy — but `allowUiUpdates` is `true` so an edit survives long
  enough to be exported, and the daily `dashboards-drift` job is what notices
  one nobody exported. See
  [`docs/observability.md`](../../docs/observability.md#dashboards) and
  [`grafana/dashboards/README.md`](grafana/dashboards/README.md), which is where
  the constraints CI imposes on panel queries are written down.
- **Rules and routes hot-reload** with `make reload`. No restart, no TSDB head
  block dropped.
- **Adding an SNMP target needs no restart** — file_sd re-reads every 5 minutes.
  Neither does adding a *module*: run `make snmp-generate`, then `make up`,
  whose render and reload make snmp-exporter re-read the whole `snmp.yaml`.
- **Image tags are pinned, and the versions are not repeated here.** Every image
  in `compose.yaml` carries a tag *and* a `sha256:` digest; CI fails on
  `:latest` and on any image missing a digest, and Dependabot proposes bumps.
  The table above deliberately names images without versions — Dependabot only
  edits `compose.yaml`, so a version written anywhere else goes stale the moment
  it lands, which is what happened to all six of these (#73).
  `scripts/check_docs.py` now fails the build if a version pin reappears in
  prose. `docker compose images` prints what is actually running.

## How the memory limits were derived

`compose.yaml` keeps the rule (size from RSS, not working set) and each
service's multiple. The measurements behind them are here (#114). They cover
the seven services that ran at the time; each service added since has its own
limit and its own line in `compose.yaml`. `loki`'s limit has moved since, as
the list below says.

Read over 2026-08-21 to 09-04, all the per-container history there was. MiB:

| Service | Median RSS | Peak RSS | Peak working set | Limit | Limit / peak RSS |
| --- | --- | --- | --- | --- | --- |
| `prometheus` | 116 | 198 | 244 | 1024 | 5.2x |
| `loki` | 93 | 1015 | 1039 | 1536 | 1.5x |
| `grafana` | 139 | 540 | 630 | 1280 | 2.4x |
| `alloy` | 163 | 221 | 512 | 768 | 3.5x |
| `alertmanager` | 19 | 25 | 52 | 256 | 10.3x |
| `snmp-exporter` | 14 | 20 | 31 | 128 | 6.3x |
| `blackbox-exporter` | 13 | 18 | 26 | 128 | 7.2x |

- **A flat multiple was rejected.** 3x every working-set peak came to 7600 MiB
  on a host with 7816. The whole stack's combined RSS peaked at 1448 MiB over
  the window and averaged 566.
- **`loki`'s peak was a flood.** On 2026-08-29 from 06:16 to 06:30 it took about
  5,500 lines a second against a baseline of three, and `alloy` peaked in the
  same minutes. `make backup` was shipping its own archives through the log
  pipeline (#286), so it recurred with the backup timers: 128 MiB on 08-28,
  179 on 09-01, 577 on 09-04, against 107 to 128 on the nine quiet days. The
  cause went away on 2026-09-04. On 2026-12-22 the fourteen-day RSS peak read
  276 MiB, and on 2026-12-29 the thirty-day working-set peak read 521 MiB. The
  limit went to 1024 MiB that day, 2x the second. Another flood that size
  would probably get `loki` killed.
- **`probe` was measured on 2026-12-29.** Its thirty-day working-set peak was
  543 MiB, and the limit is 1536 MiB, 2.8x. It is sized from working set
  because its `/dev/shm` (1 GB) and `/tmp` (256 MB) count towards the limit and
  RSS leaves them out.
- **`prometheus` grows with head series.** They went from 21,891 to 36,986 in
  the window's last four days, and daily peak RSS from 165 to 198 MiB.
- **`grafana`'s spikes come from queries and renders:** 540, 456 and 373 MiB.
  The renderer never ran for long enough in the window to be measured.
- **`blackbox-exporter` had six days of history,** not fourteen.
- **Switching swap off cost little.** Peak swap was 70 MiB for `prometheus`, 17
  for `alloy`, 12 for `loki` and under 5 for the rest.

Other readings `compose.yaml` relies on:

- **`pids_limit: 512`.** Services ran 9 to 17 tasks, and the highest
  `go_threads` over nine days was 21. Before `init: true`, `grafana` was found
  holding 2437 defunct processes on 2026-08-31, two more every 30 seconds (#71).
- **The 12 GB TSDB ceiling.** On 2026-08-31 the store was 1021 MiB and still
  filling, at 72.9 MiB a day, up from 16.1 before cAdvisor reported
  per-container series (3,514 series, then 24,005). That projected to 2.28 GiB
  at 30 days, so the ceiling was 5.3x it. The rate has not been re-measured
  with the agents added since.
- **`speedtest-tracker`.** Anonymous memory peaked at 76.5 MiB on 2026-10-10,
  with tests at 750 to 940 Mbit/s down.
- **`alloy`'s capability drop** left 895 cAdvisor series and every
  `node_filesystem` mountpoint unchanged (#188). Under `privileged: true` its
  `CapEff` had been `000001ffffffffff`.
- **`renderer`.** On 2026-10-07 a hardened run and a control returned the same
  559,214-byte PNG and 53,256-byte PDF. A 1600x7000 render fitted its 1 GB
  `/dev/shm` at about 22 MiB RSS. Neither run has been repeated on a later pin,
  though `make screenshots` rendered every dashboard on 2026-10-10.

## Validate before deploying

```bash
make validate
```

Runs `docker compose config`, `promtool check config`, `promtool check rules`,
`promtool test rules`, `amtool check-config`, `alloy fmt --test`, the dashboard
and documentation checks, every linter in `scripts/lint.sh`, and gitleaks. CI
calls the same scripts, so the checks cannot drift (#68), but it is not all of
CI: CI also runs the hardened boots, the secret scan and the close-keyword
check, and runs lint with `--require-all`, where a local run counts a missing
tool as a skip. A skipped check has not passed.
