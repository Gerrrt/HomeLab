# SOC stack

[![host: odin](https://img.shields.io/badge/host-odin-30363d?style=plastic)](../../docs/network.md#imaginationlan--vlan-30--lab)
[![VLAN 30: ImaginationLAN](https://img.shields.io/badge/VLAN%2030-ImaginationLAN-2ea043?style=plastic)](../../docs/network.md#imaginationlan--vlan-30--lab)
![status: live](https://img.shields.io/badge/status-live-2ea043?style=plastic)
[![Wazuh](https://img.shields.io/badge/Wazuh-3595F7?style=plastic)](https://wazuh.com)
[![Velociraptor](https://img.shields.io/badge/Velociraptor-4b7b4b?style=plastic)](https://docs.velociraptor.app)
[![Alloy](https://img.shields.io/badge/Alloy-F46800?style=plastic&logo=grafana&logoColor=white)](https://grafana.com/oss/alloy-opentelemetry-collector/)
[![Docker Compose](https://img.shields.io/badge/Docker%20Compose-2496ED?style=plastic&logo=docker&logoColor=white)](https://docs.docker.com/compose/)

Wazuh and Velociraptor — the security half of [ADR-0007]'s defended estate —
on `odin` (`10.0.30.60`, ImaginationLAN / VLAN 30), a **second guest on
`Saruman`** beside `alexander`. **Built 2026-09-27** from
[`build-the-soc-guest.md`], once the domain it watches existed ([#414]); this
directory is the stack it deploys, authored ahead of the host the way
`stacks/lab` was.
[ADR-0030] is the decision: why a second guest and not `alexander`, why one
stack and not two, why the directory is not called `wazuh`.

```bash
make up STACK=soc        # from the repository root, on odin
```

| Service | Image | Port | Purpose |
| --- | --- | --- | --- |
| `wazuh.indexer` | `wazuh/wazuh-indexer` | *internal* (9200) | Wazuh 5.0's indexer — the store for the estate's security events, and since 5.0 where the lab's detections run, as Sigma rules. 8 GiB heap, and the number is a bound ([ADR-0030], [ADR-0233]) |
| `wazuh.manager` | `wazuh/wazuh-manager` | 1514, 1515, 1517 | The engine the lab's Windows agents, and `garuda`'s ([ADR-0092]), report to and enrol with; it decodes their events and indexes them. Enrolment needs a password, the one the agents held at 4.14 ([ADR-0233]); since phase 5 of [ADR-0219] they are 5.0 agents on 1517, holding the manager's CA (`docs/runbooks/move-the-soc-agents-to-wazuh-5.md`) |
| `wazuh.dashboard` | `wazuh/wazuh-dashboard` | *internal* (5601), on 443 through `caddy` | Agent enrolment, group management, findings, the vulnerability view, the MITRE mapping — not a viewer, which is why Grafana does not replace it |
| `velociraptor` | `ghcr.io/velocidex/velociraptor-server` | 8000, 8003; the GUI on 8889 through `caddy` | Ask the endpoint what actually happened. Frontend for the clients, GUI for a browser on Hicks, metrics for the lab's Prometheus |
| `alloy` | `grafana/alloy` | 12345 (localhost) | This guest's collector, pushing to the lab's stores on `alexander` — and the indexer-health exporter |
| `docker-socket-proxy` | `tecnativa/docker-socket-proxy` | *internal* | Holds the Docker socket so Alloy does not: GET-only, the estate's allowlist ([#836](https://github.com/Gerrrt/HomeLab/issues/836)) |
| `velociraptor-ca` | `caddy` | *none* (one-shot, no network) | Copies Velociraptor's CA certificate, and not its key, out of `server.config.yaml` to `velociraptor/etc/gui-ca.pem` on each `up`, so `caddy` verifies the GUI instead of skipping verification ([ADR-0183](../../docs/adr/0183-verify-the-velociraptor-gui-against-its-own-ca.md)) |
| `caddy` | `caddy` | 8448, 443, 8889 | The two agent MSIs `ansible/roles/soc_agents` installs on the lab's Windows guests, and the two `.deb`s `garuda` and `ixion` install, staged by `scripts/stage-agent-msis.sh` and served to the six domain addresses, `ixion`, the second forest's `zodiark` and `garuda` only ([#1068](https://github.com/Gerrrt/HomeLab/issues/1068), [ADR-0092]); and the front door to the Wazuh dashboard (443) and the Velociraptor GUI (8889), answering Hicks's `10.0.50.0/24` only ([#1139](https://github.com/Gerrrt/HomeLab/issues/1139)) |
| `wazuh.certs` | `wazuh/wazuh-indexer` | *none* (no network) | Behind the `certs` profile: run once, before the first start, to mint the CA and the indexer/manager/dashboard leaves with the vendored 5.0 cert tool |

Eight services and a one-off cert mint, and what is absent is as deliberate as what is here:

- **No Prometheus, Loki or Grafana.** They are on `alexander`, four hundred
  metres of copper away on the same segment, and this guest's Alloy pushes to
  them: `LOKI_URL` and `PROMETHEUS_REMOTE_WRITE_URL` in `compose.yaml` point at
  `10.0.30.40`. `odin` was the first genuine off-host client the lab's
  stores had. [#834] puts them behind the lab's Caddy ingest proxy, which
  holds those two ports and wants a token per client. `odin`'s token is
  `INGEST_TOKEN` in this stack's secrets. The rollout in
  [`stacks/lab`'s README](../lab/README.md#the-ingest-proxy-and-the-order-it-goes-in)
  has run: the lab's stores are on loopback, the proxy is the only way in,
  and since 2026-11-12 ([#1430](https://github.com/Gerrrt/HomeLab/issues/1430))
  it answers only over TLS, on `9443` and `13100`.
  Nothing here remote-writes to `10.0.99.20` ([ADR-0007]).
- **No Grafana OpenSearch datasource on the lab's Grafana**, refused in
  [ADR-0030]: it is a plugin fetched unpinned at every start, and the Wazuh
  dashboard is not a viewer that Grafana panels could replace.
- **No copy of Wazuh's alerts into Loki.** Two stores, and nothing queries
  across them. The indexer holds the estate's security events with typed
  fields; the lab's Loki holds this guest's own journal, `auth.log` and
  container logs, the way it holds `alexander`'s. Tailing `alerts.json` into
  Loki would put every alert in two stores with two retentions.
- **No Alertmanager, here or on `alexander`.** Nothing in the lab pages
  ([ADR-0020]). The seventeen Wazuh rules in `soc.rules.yaml` that read this stack's health
  are visible by name in the lab's Prometheus and Grafana and nowhere else;
  one held six hours raises the estate's single `LabAlertsUnattended` bit
  ([ADR-0151](../../docs/adr/0151-let-whether-a-lab-alert-has-gone-unattended-cross.md)).
- **No syslog listener, no API port.** Upstream's single-node file publishes
  `514/udp` and `55000`; nothing off this host consumes either
  ([ADR-0012]), so neither is published.

## The one thing that crosses

[`alloy/opensearch.alloy`](alloy/opensearch.alloy) is the file this stack adds
to the three it mounts unchanged from `stacks/observability/alloy/`
(`config.alloy`, `logs.alloy` and `docker.alloy`, with the ingest CA). It runs
Alloy's first-party `prometheus.exporter.elasticsearch` against the indexer —
verified against the indexer's own root CA, signed in as `admin` — and pushes
cluster status, heap, shard count and indexing rate to the lab's Prometheus,
plus one per-index series: documents indexed into `wazuh-alerts-*`, which
4.14's filebeat wrote and 5.0 does not.
That is what says *the SIEM stopped ingesting*, which is the #62/#63 failure
this repository keeps paying for and the one thing worth alerting on across
the boundary. The rules live where the series arrive:
[`stacks/lab/prometheus/rules/soc.rules.yaml`](../lab/prometheus/rules/soc.rules.yaml),
eighteen of them, each with a firing and a quiet promtool case.

**The manager's own numbers** come from a collector on odin, not from Alloy:
[`scripts/collect-wazuh-manager-state.sh`](../../scripts/collect-wazuh-manager-state.sh)
runs every five minutes and `docker exec`s into `soc-wazuh-manager` for its
analysisd and remoted state files and `agent_control -l -j` on 4.14, and for
the engine's and remoted's metrics and the agent database's API on 5.0, which
it tells apart by the engine's socket. It writes a textfile odin's Alloy
already pushes. The rules beside the indexer's say:

- a running domain guest's agent is not connected (counted against the guests
  whose `windows_exporter` answers, so guests switched off between sessions are
  quiet);
- an analysisd queue is over 90%;
- events were dropped;
- a state file stopped being readable: both say they will be deprecated in a
  future Wazuh ([#1038](https://github.com/Gerrrt/HomeLab/issues/1038)).

Install it from the Mac, since VLAN 99 cannot reach VLAN 30 on port 22:
`make install-agent-collectors AGENT=<you>@10.0.30.60 ARGS='--only wazuh-manager-state'`, with your own account on odin.

**The posture** comes from a second collector beside it,
[`scripts/collect-wazuh-posture-state.sh`](../../scripts/collect-wazuh-posture-state.sh).
Every hour it reads each agent's SCA score from the manager's own databases
and its open vulnerabilities by severity from the indexer. The indexer query
runs inside `soc-wazuh-manager`, with the credential compose.yaml already
gives the manager, so it is never on odin's side. On Wazuh 5.0
([ADR-0219](../../docs/adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md))
both come from the indexer, whose state indices keep one document per check
and per CVE: the score is rebuilt from the passed and failed checks, and the
query runs inside `soc-wazuh-indexer` as the admin certificate mounted there,
because the 5.0 manager keeps its credential in a keystore. Only counts leave
the SOC.
The rules say when a score falls five points under its week's best, when an
agent's High or Critical count passes anything in the week before, and when a
source stops being readable or the file stops being written. Install it the
same way, with `ARGS='--only wazuh-posture-state'`.

The file lives here and **not** in `stacks/observability/alloy/`, because the
estate's Alloy mounts that whole directory and would load it on VLAN 99
pointing at an OpenSearch that does not exist — a healthy exporter collecting
nothing, one layer along.

## What nothing alerts on

Nothing alerts on the services below. The lab's Prometheus has no
blackbox job and no container-state rule, and odin's guest-service check
(`scripts/collect-guest-service-state.sh`, [ADR-0088]'s table) covers
`soc-wazuh-manager` and `soc-velociraptor` only.

- **`caddy`**, and the `velociraptor-ca` it waits on. A down `caddy`, or one
  that never started because `velociraptor-ca` failed, takes the Wazuh
  dashboard, the Velociraptor GUI and the agent packages with it. It is found
  by a browser on Hicks, or by an agent install that cannot fetch its MSI.
  Whether `caddy` belongs in ADR-0088's table is the owner's call.
- **`docker-socket-proxy`**. If it stays down, Alloy's Docker discovery fails
  and odin's container logs stop reaching the lab's Loki while Alloy stays
  healthy. `LokiIngestionStalled` sums every line the lab's Loki receives, so
  odin's journal keeps it quiet. Its healthcheck and restart policy bring back
  a proxy that exits; one that stays down is found by someone missing odin's
  container logs.

## Layout

```text
compose.yaml                     eight services and the cert mint, one network, health-gated ordering
Caddyfile                        the caddy service: the agent packages, to the six Windows addresses, ixion, zodiark and garuda only (#1068); the dashboard on 443 and the Velociraptor GUI on 8889, to Hicks only (#1139)
.env.example                     non-sensitive tunables — edit this, not .env
linux-agents.yaml                garuda's Wazuh agent .deb pin (ADR-0092), read by scripts/stage-agent-msis.sh
alloy/opensearch.alloy           the indexer-health exporter (see above)
wazuh/
  certs.yml                      input to the cert tool — service names, dots included, and odin's address on the manager
  certs/                         its leaves; gitignored, private keys, root:101 0640
  ca/                            its CA and the CA's key; gitignored, never mounted, kept (every 5.0 agent will pin it)
  certs-tool/                    the vendored Wazuh 5.0 wazuh-certs-tool.sh, pinned in VENDORED (ADR-0094)
  credentials/*.env              TEMPLATES — one per component, ${KEY} placeholders from SOPS; rendered to
                                 .rendered/ by scripts/render-config.sh and handed over as Docker secrets
  credentials/authd.pass         TEMPLATE — the enrolment password the agents already hold (ADR-0233)
  manager/shared/default/agent.conf  the `default` group's shared agent config: the Sysmon channel (#1035)
  manager/shared/linux-members/agent.conf  the `linux-members` group's: auditd's log on `ixion` (ADR-0251)
  ruleset/                       the lab's own detections as Wazuh 5.0 Sigma rules, a root decoder and the
                                 replay cases CI runs on a throwaway 5.0 indexer (ADR-0219); loaded with
                                 scripts/wazuh5_ruleset.py, never mounted
velociraptor/
  init.vql                       the image's first-start VQL with two changes, marked inside
  entrypoint.sh                  hands the image its first admin password from a Docker secret, which
                                 scripts/render-config.sh writes to .rendered/; run by scratch too
  etc/                           the generated server config; gitignored — it holds a CA key. No
                                 stripped example is tracked: ADR-0030's server.config.yaml.example
                                 was never made
```

Secrets are `secrets/soc.sops.yaml`, encrypted to this stack's own rule in
`.sops.yaml` — `odin`'s key opens this file and nothing else of the estate's or
the lab's ([`secrets/soc.example.yaml`](../../secrets/soc.example.yaml) says
why, and lists the eight keys: Wazuh 5.0's five passwords, the enrolment
password, Velociraptor's first admin and `odin`'s token for the lab's ingest
proxy). No certificate here comes from the lab CA:
each tool keeps its own ([ADR-0030]), and the two browser-facing leaves from
the lab CA are a named follow-up rather than a prerequisite.

## Things worth knowing before editing

- **`wazuh5-indexer-data`, `wazuh5-manager-queue` and `velociraptor-datastore`
  are on `odin`'s second disk, not in Docker's volume directory** ([#439]).
  All three are named volumes bound to directories under `${SOC_DATA_DIR}`
  (`/srv/soc-data` by default): `wazuh5-indexer`, `wazuh5-manager-queue` and
  `velociraptor`. The `wazuh5-` names date from the cutover ([ADR-0233]),
  which kept 4.14's volumes and directories beside them as the rollback; phase
  6 of [ADR-0219] removed those from `odin` on 2026-12-29. With that disk unmounted, `make up` fails on
  *no such file or directory* instead of filling the OS disk; the runbook's §2
  sets that up and says why.
- **Velociraptor has a removal procedure, and it destroys the CA.** An
  abandoned server is a command channel into every host that enrolled, so
  [`build-the-soc-guest.md`](../../docs/runbooks/build-the-soc-guest.md) §13
  uninstalls the clients first, then removes the server, then shreds
  `velociraptor/etc/server.config.yaml`, so no later server can take over a
  client that was missed.
- **Wazuh 5.0 brings its own index settings.** One shard, no replica, and
  events, findings and metrics in data streams that roll over by size, under
  5.0's own ISM policies: nothing to apply after the first start. The lab's
  `WazuhIndexerClusterYellow` rule is what says one stopped applying: on a
  single node with no replicas, green is the only correct colour. Two
  settings are ours, in `compose.yaml`: the disk watermark off and ISM's
  history index off.
- **The detections are loaded, not mounted.** On 5.0 they are Sigma rules in
  the indexer: `scripts/wazuh5_ruleset.py load --container soc-wazuh-indexer`
  puts `stacks/soc/wazuh/ruleset/` in and promotes nothing unless every
  replay case passes. Run it again after a change to the ruleset.
- **The shard figure is a bound, not a measurement.** 8 GiB of heap buys
  about 200 shards at OpenSearch's 25-per-GiB ([ADR-0233]). An empty 5.0 holds
  102, and scratch's held 131 after six days; data streams do not add one a
  day. Re-derive after a fortnight from `_cat/shards`, `_nodes/stats/jvm` and
  `_plugins/_ism/explain/.ds-*`. If the count climbs past 180, the question is
  which family grew, not a ninth GiB.
- **The memory limits are vendor minimums, not measurements** — the one place
  this file departs from `stacks/lab`'s refusal to guess. Wazuh states 4 GiB
  for the indexer and 2 GiB for the manager; the indexer gets 10 GiB here,
  an 8 GiB heap and its off-heap, because the guest has 24, sized for the
  vulnerability feed's import bursts (`build-the-soc-guest.md` §0), and four
  other services. Alloy's 1 GiB is
  the exception: 299 MiB was its peak, and 287 its median, over the 9.7 days
  `odin` had run on 2026-10-07. Re-derive it from
  `process_resident_memory_bytes{job="odin-alloy"}` in the lab's Prometheus.
- **The Wazuh manager is not read-only.** Its daemons write
  `/etc/wazuh-manager` and `/var/wazuh-manager` throughout (on 4.14, `docker
  diff` listed 320 paths), so a tmpfs for each would be a second copy of the
  image's layout.
- **`vm.max_map_count` is a guest-OS prerequisite**, not a compose setting —
  it is not namespaced, so the container cannot set it. The runbook writes
  `/etc/sysctl.d/99-wazuh-indexer.conf`; without it the indexer refuses to
  start, loudly. This stack cannot be moved to another host by copying the
  directory, which [ADR-0030] names as a real if small departure from every
  other stack here.
- **The Wazuh images start as root and drop to 101.** They read their
  certificates (`root:101` `0640`) and their credentials secrets as root, then
  run the services as uid and gid 101. `caddy` and `alloy` join group 101 to
  read the certificates they need.
- **The Wazuh service names carry a dot.** `wazuh.indexer`, not
  `wazuh-indexer`: each component verifies the next by the name on its
  certificate, so the SAN and the name dialled must match. `wazuh/certs.yml`
  says so.
- **`init.vql` is a copy of an upstream file**, mounted over the image's, and
  the image's can move on a bump. The file's header has the `diff` command;
  run it after each Dependabot PR. Its two changes are the fixed ports and the
  monitoring listener bound to every interface so `alexander` can scrape 8003.
- **`8003` is a residual.** Velociraptor's metrics listener is unauthenticated
  and published, because the lab's Prometheus is genuinely off-host — the
  same class of exposure as the estate's published Prometheus and Loki, on the
  segment where it matters most. [ADR-0030] says so in as many words.
- **The Velociraptor CA cannot be reissued without redeploying every client.**
  `velociraptor/etc/server.config.yaml` holds it. Deleting that file makes the
  next start mint a new one and orphans every enrolled endpoint; back the
  directory up with the guest. `odin` has revert ([ADR-0027]) and, since
  2026-10-03, a nightly backup to `golem`'s PBS
  ([ADR-0053](../../docs/adr/0053-run-pbs-on-saruman-with-its-datastore-on-smaug-over-nfs.md),
  [`build-the-backup-guest.md`](../../docs/runbooks/build-the-backup-guest.md)).
- **Agents go out from the lab pipeline, not by GPO** (since #448).
  `ansible/roles/soc_agents` installs both MSIs, served by `caddy` on 8448,
  on all six by product code, and takes the Wazuh enrolment password from
  `phoenix.env` rather than leaving it readable in SYSVOL. The first build
  pushed them by GPO: Velociraptor's repacked MSI by software installation
  assigned to the computer OU, Wazuh's by startup script.
  [`build-the-soc-guest.md`](../../docs/runbooks/build-the-soc-guest.md) keeps
  that procedure as history, and those GPOs still stand on the hand-built
  domain.
- **The vendored cert tool is the one thing Dependabot cannot bump.** The
  `wazuh.certs` service mints offline with `wazuh/certs-tool/wazuh-certs-tool.sh`,
  pinned by its sha256 in `VENDORED`, and never downloads it
  ([ADR-0094](../../docs/adr/0094-vendor-the-wazuh-cert-tool-and-mint-the-soc-ca-offline.md)).
  A bump of the `wazuh/*` images to 5.1 runs `scripts/vendor-wazuh-certs-tool.sh`
  with 5.1's URL, for soc and for scratch, in the same PR.
- **Nothing converges this stack.** The `homelab-*` timers are the estate's;
  a merged change reaches `odin` when someone goes and applies it.

## Validate before deploying

```bash
make validate
```

Every checker in `scripts/validate.sh` iterates `scripts/stacks.sh`, so this
stack is covered by everything the estate's is: `docker compose config`, the
image-pin and digest checks, `alloy fmt --test` on `opensearch.alloy`,
`check_compose_health.py --probe` (which execs each healthcheck binary inside
the pinned image — `/bin/sh` for the three Wazuh images, whose checks are
`CMD-SHELL`, so a `curl` or `wazuh-control` dropped from one would not be
caught statically; busybox `wget` in Velociraptor's), and
`check_sops_rules.py` on the `soc` rule. The eighteen rules in
`soc.rules.yaml` and their tests run under the lab stack's promtool step, because that is
where they live.

What `make validate` still does **not** prove about this stack, in the order
it matters:

- **That it runs.** Every check is static. The stack runs on `odin`, built by
  [`build-the-soc-guest.md`], and its §10 is the check that it works.
- **That the passwords are the ones the components stored.** Each is read on
  the first start and not again, so a value changed in SOPS afterwards renders
  cleanly and does nothing; change it in the product.
- **That the detections are loaded.** `scripts/wazuh5_ruleset.py load` is run
  by hand after the first start, and says so if a replay case fails.
- **That the exporter speaks to this OpenSearch.** The component it wraps
  promises "reasonable attempts" at OpenSearch compatibility, not a guarantee;
  `elasticsearch_clusterinfo_up == 1` in the lab's Explore is the proof.

[ADR-0007]: ../../docs/adr/0007-defensive-estate-and-offensive-range.md
[ADR-0012]: ../../docs/adr/0012-publish-only-ports-with-an-off-host-consumer.md
[ADR-0020]: ../../docs/adr/0020-run-the-lab-stack-in-a-guest-with-its-own-prometheus.md
[ADR-0027]: ../../docs/adr/0027-defer-proxmox-backup-server-until-there-is-somewhere-to-send-it.md
[ADR-0030]: ../../docs/adr/0030-give-the-security-tooling-its-own-guest-and-its-own-stack.md
[ADR-0088]: ../../docs/adr/0088-let-a-named-lab-services-health-cross-read-through-the-guest-agent.md
[ADR-0233]: ../../docs/adr/0233-cut-odin-over-to-wazuh-5.md
[ADR-0219]: ../../docs/adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md
[#414]: https://github.com/Gerrrt/HomeLab/issues/414
[#834]: https://github.com/Gerrrt/HomeLab/issues/834
[`build-the-soc-guest.md`]: ../../docs/runbooks/build-the-soc-guest.md
[#439]: https://github.com/Gerrrt/HomeLab/issues/439

[ADR-0092]: ../../docs/adr/0092-enrol-garuda-in-odins-soc-with-debian-packages-staged-on-odin.md
