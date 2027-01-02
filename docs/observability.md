# Observability

What is collected, where it goes, and how to change it.

**This document describes the estate's stack, on `prometheus` (10.0.99.20).**
There is a second one. [`stacks/lab`](../stacks/lab) is the lab's own
Prometheus, Loki, Grafana and Alloy, and it is deliberately not part of any of
what follows: no series it holds reaches this Prometheus, no log line reaches
this Loki, and none of the alert rules or dashboards below can see it. That is
ADR-0007's decision — lab telemetry stays in the lab, so that deliberately
hostile data never lands in the store the estate is actually run from — and
[ADR-0020](adr/0020-run-the-lab-stack-in-a-guest-with-its-own-prometheus.md)
settles its shape. It runs on `alexander`, the guest
[#262](https://github.com/Gerrrt/HomeLab/issues/262) built on 2026-09-05. Its
first client from off that guest is `phoenix`, the deployment host
([ADR-0043](adr/0043-keep-the-ca-on-prometheus-and-build-phoenix-as-the-deployment-host.md),
built 2026-09-20): its native Alloy pushes over the two ports the lab stack
published for it ([#436](https://github.com/Gerrrt/HomeLab/issues/436)), and
it too reaches nothing here.

There is a third, and it reports to the second. [`stacks/soc`](../stacks/soc)
is Wazuh and Velociraptor on `odin`, another guest on `Saruman`
([ADR-0030](adr/0030-give-the-security-tooling-its-own-guest-and-its-own-stack.md)),
built 2026-09-27. Its Alloy pushes that guest's telemetry and the Wazuh
indexer's health to the lab's stores on `alexander`; nothing of it reaches
here either.

The two paths that do cross belong to the hypervisors and not to any guest:
`Saruman`'s own agent remote-writes here over a single unlogged pass
([#88](https://github.com/Gerrrt/HomeLab/issues/88)), and since 2026-11-23
`gandalf`'s does too, metrics only, over a pass to `9090` alone
([ADR-0126](adr/0126-monitor-gandalf-now-that-it-stays-on.md)). A DL360 with an ageing
mirrored pair is estate hardware, and its health belongs with the rest of the
estate's.

The consequence worth carrying into everything below: **nothing here can tell a
quiet lab from a dead one.** `RemoteWriteJobStale` keys on jobs that arrive on
this Prometheus, so by construction it can never cover a stack that never
arrives. That gap is [#257](https://github.com/Gerrrt/HomeLab/issues/257), and
it is not closed by anything in this document.

## What is collected

| Source | Via | Interval | Examples |
| --- | --- | --- | --- |
| Linux hosts | Alloy → `node_exporter` | 60s | CPU, memory, filesystem, network, load, clock offset |
| `smaug`, the NAS, and `heimdall`, the wall display | Prometheus → `node_exporter` | 60s | The same, minus network on `smaug` — the two hosts that are SCRAPED and not pushed to, and the two that ship no logs ([ADR-0016](adr/0016-open-casabonita-inward-and-keep-it-terminal-outward.md), [#255](https://github.com/Gerrrt/HomeLab/issues/255), [`build-heimdall.md`](runbooks/build-heimdall.md)) |
| Docker containers | Alloy → cAdvisor | 60s | Per-container CPU, memory, network, restarts |
| Container logs | Alloy → Docker socket | stream | stdout/stderr per container |
| systemd journal | Alloy | stream | unit, boot ID, transport, priority. Delivery is watched by `JournalSourceStopped` |
| `/var/log/auth.log` | Alloy | 60s poll | sshd, sudo, PAM |
| syslog, `/var/log/*.log` | Alloy | 60s poll | Everything else. The `*.log` source skips `auth.log` and the facility files rsyslog also writes to `syslog` (`kern`, `user`, `mail`, `cron`, `daemon`), so a line is not stored once per copy ([#909](https://github.com/Gerrrt/HomeLab/issues/909)) |
| pfSense | snmp-exporter | 60s | pf state table, counters, interface stats |
| pfSense logs | syslog-ng → Alloy on 6514, TLS with a client certificate ([#1049](https://github.com/Gerrrt/HomeLab/issues/1049)) | stream | `filterlog` decisions, `suricata` alerts, `kea-dhcp4` leases |
| CRS326 switch | snmp-exporter, SNMPv3 | 60s | Interface status, 64-bit octet counters, each port's PVID, RouterOS release |
| APC UPS | snmp-exporter | 60s | Charge, runtime, load, voltage, alarms |
| ProLiant iLO | snmp-exporter | 60s | Temperature, PSU, drive and battery health |
| The stack itself | Prometheus | 15s | Every component scrapes itself |
| Each Alloy agent | Alloy → itself | 60s | Remote-write throughput and lag, component health, lines forwarded |

Retention is 30 days for both metrics (`PROMETHEUS_RETENTION` in `.env`) and
logs (`retention_period` in `loki/loki-config.yaml`). Change both together or
dashboards will show metrics with no matching logs at the far end of the range.

Metrics carry a second bound: `PROMETHEUS_RETENTION_SIZE` caps the store at
12 GiB, and whichever limit is reached first wins. It is sized from the write
rate rather than the store's current size — 72.9 MiB/day gives 2.28 GiB over
30 days, 2.73 GiB with `Saruman` reporting — so it is roughly 4.4x the
planned estate and should never bind. In normal operation the 30 days above is
the limit that applies; if the size cap ever binds, that 30 days stops being
true and `PrometheusSizeRetentionActive` is what says so. Loki has no
equivalent size bound.

### Each push is bound to the host whose token sent it

An agent off this host pushes through the ingest proxy on `10.0.99.20`, which
wants that host's own token
([ADR-0067](adr/0067-authenticate-the-ingest-ports-with-a-token-per-client.md)).
Since 2026-11-30 the proxy does not hand the push to Prometheus or Loki. It
hands it to `ingest-relay`, a second Alloy that listens on two ports per
token, and the token decides the port
([ADR-0149](adr/0149-bind-each-ingest-token-to-its-host-through-a-relay.md)).
Before anything is stored the relay makes the labels agree with the token:

| Pipeline | Forced to the token's host | Kept as sent | Refused |
| --- | --- | --- | --- |
| metrics | `instance`, and `host` | a `host` the token reports on (`shiva` for `Saruman`), or an `address:port` (Alloy's `loki_write_*` endpoint label) | a series whose `job` is not `<host>-metrics`, `<host>-alloy` or `integrations/cadvisor` |
| logs | `host`, `instance`, and `hostname` where present | every other label | nothing; a metrics-only host (`gandalf`) has no Loki port, and its token is refused on the push path |

So the `host` and `instance` a rule or panel selects on are the host that
pushed, for everything that comes through the proxy. The monitoring host's
own agent writes over the compose network, not through the proxy, and is the
only source of `host="morpheus"` and `host="neo"` (network syslog). The relay
is scraped as `ingest-relay-alloy`, so the agent rules cover it, and
`IngestRelayDroppingSeries` fires when it refuses a series. The lab's proxy on
`alexander` binds its own seven agent tokens the same way, with the same
`ingest-relay/bind.alloy`, into the lab's stores.

## Log level normalisation

Logs arrive spelling severity about twenty different ways — `ERROR`, `err`,
`eror`, `crit`, `fatal`, `panic`, `dbug`. `logs.alloy` maps all of them onto
five canonical values before they reach Loki:

```text
emerg, panic, corrupt, fatal, alert, crit, critical  →  critical
err, eror, error                                     →  error
warn, warning                                        →  warning
info, information, informational, notice             →  info
dbug, debug, dbg                                     →  debug
```

This is what makes `{level="error"}` a useful query across a FreeBSD firewall, a
Ubuntu host and a Go container at the same time.

Three mechanisms do it, because the sources carry severity in three different
places. They share the table above and must keep sharing it:

| Source | Mechanism | Reads |
| --- | --- | --- |
| `/var/log` files, container stdout | `loki.process "log_processor"` | the line body, by regex |
| pfSense and other network syslog | `loki.relabel "network_syslog"` | the syslog PRI severity |
| the systemd journal | `discovery.relabel "journal"` | journald's priority keyword |

Where the protocol carries a severity, it is mapped rather than guessed at —
regex-sniffing a line whose PRI already says `err` is strictly worse. Where it
does not, the body is all there is. Each mechanism defaults to `info` for
anything it cannot classify, which is what keeps the vocabulary *closed*: a
severity nobody anticipated lands inside the five values instead of becoming a
sixth.

`scripts/check_dashboards.py` asserts that the values `alloy/*.alloy` can emit
(`logs.alloy` and `syslog.alloy` map them)
and the values the Logs dashboard's Level picker offers are the same set, and
that no relabel rule copies a severity into `level` unmapped. That check exists
because both halves of #83 were invisible in a diff.

> **This has been silently broken twice.** First the extracting regex used `\b`
> inside a double-quoted Alloy string, where `\b` is a backspace escape rather
> than a word boundary. The regex never matched, so the template's
> `{{ else }}info{{ end }}` fallback labelled *every* line `info`. It is now a
> backtick string.
>
> Then (#83) the syslog and journal paths copied their severity to `level`
> instead of mapping it, and the Docker path set no `level` at all — so pfSense
> sat at `informational`, the journal at `notice` and `alert`, and containers
> at nothing. All of it was outside a picker whose setting said "All", which
> matched about a seventh of what was being ingested.
>
> If you edit any of the three mechanisms, verify afterwards that the vocabulary
> is still closed and still complete:
>
> ```logql
> sum by (level) (count_over_time({host=~".+"}[10m]))
> ```
>
> At most five series, every name in the table above. Only `info` means a regex
> is not matching. Then check that nothing escaped labelling entirely — these
> two must return the same number:
>
> ```logql
> sum(count_over_time({host=~".+"}[10m]))
> sum(count_over_time({host=~".+", level=~".+"}[10m]))
> ```
>
> A gap is a source reaching `loki.write` without passing through one of the
> three. Queries spanning an edit will show the old and new spellings side by
> side until retention ages the old ones out; that is not a regression.

## Dashboards

Eight dashboards are provisioned from `grafana/dashboards/` into a **HomeLab**
folder:

| Dashboard | UID | Covers |
| --- | --- | --- |
| Host Overview | `homelab-host-overview` | CPU, memory, storage, network per host |
| Docker Containers | `homelab-docker` | Per-container resources, restarts, OOM kills |
| Network & Firewall | `homelab-network` | pf state table, switch interfaces, iLO health |
| UPS & Power | `homelab-ups` | Battery, runtime, load, input voltage |
| Logs | `homelab-logs` | Volume by level and source, error and auth streams, and how often each Glance page is opened (30 days, from trinity's Caddy logs, the browser probe left out) |
| Observability Stack | `homelab-stack` | Scrape health for every target, and Prometheus, Loki, Alertmanager and Alloy watching themselves |
| Internet | `homelab-internet` | Speed tests beside WAN utilisation, WAN receive errors, round-trip time, latency under load and the firewall's uplink loss — what to read when the internet is slow ([#914](https://github.com/Gerrrt/HomeLab/issues/914)) |
| Security | `homelab-security` | Firewall blocks by interface and direction, top blocked sources, Suricata classification and priority, terminal-segment violations |

The lab's Grafana, from `stacks/lab`, has its own one: **Lab Overview**
(`lab-overview`, in a **Lab** folder), drawn only from the lab's Prometheus and
Loki. What it shows, and why the estate's were not copied there, is in
[`stacks/lab/grafana/dashboards/README.md`](../stacks/lab/grafana/dashboards/README.md).

The JSON in git is the source of truth: Grafana re-provisions over its own copy
whenever a file changes, so a UI edit never outlives the next commit that
touches its dashboard. To change one, edit it in the UI, save, and run:

```bash
make dashboards-export        # ARGS=--check to report drift and write nothing
```

That pulls every dashboard back by uid and writes it over the file, so the loop
is edit → one command → `git diff`. It replaced a hand copy out of **Dashboard
settings → JSON Model** ([#100](https://github.com/Gerrrt/HomeLab/issues/100)),
and making it work meant setting `allowUiUpdates: true`: with `false`, Grafana
refuses to *store* a UI edit at all, so the export could only ever hand back the
file it started from — a silent no-op over the edit it was meant to capture.
What that flag used to guarantee is now bought explicitly, by the daily
`dashboards-drift` job and by a CI check that the save path still works;
[`grafana/dashboards/README.md`](../stacks/observability/grafana/dashboards/README.md)
has the whole trade, and what the export drops and refuses to overwrite.

CI checks the result parses, that every datasource UID resolves, that panels fit
the grid and do not overlap, and that every panel expression is syntactically
valid — PromQL through `promtool`, LogQL through a real Loki, since nothing else
parses it. It also boots the pinned Grafana image and asserts the committed JSON
is what Grafana produces from it, so an export never arrives as a diff nobody
can read.

### Watching the collection path

`homelab-stack` exists because the stack watched four devices and two hosts
attentively and did not watch itself at all
([#81](https://github.com/Gerrrt/HomeLab/issues/81)). Two of the three faults
found while verifying #12 would have been visible on it within a minute:
remote_write failing to a stale address, and cAdvisor reporting one series where
it should report hundreds. Both were invisible for hours because the only view
of the collection path was `up{job="alloy"}`, which stayed `1` throughout.

`up` is a poor liveness signal for half of what this stack collects, and the
dashboard says so rather than papering over it. Prometheus scrapes fifteen jobs
directly; the rest arrive by remote_write — one `<host>-metrics` and one
`<host>-alloy` per agent, plus `integrations/cadvisor` wherever there is
Docker. **A directly scraped target that dies sets `up` to 0. A remote-writing
agent that dies just stops pushing, so its `up` goes stale and ages out instead
of falling** — and `InstanceDown` is `up == 0`, so it cannot see that at all.

Every one of those jobs but one is a container on the compose network or a
device behind an exporter. The exception is `node`, and it holds MACHINES — `smaug`, which
[ADR-0016](adr/0016-open-casabonita-inward-and-keep-it-terminal-outward.md) put
on a segment that may not initiate upward, so Prometheus reaches in and scrapes
it rather than being pushed to ([#256](https://github.com/Gerrrt/HomeLab/issues/256)),
and since 2026-11-17 `heimdall`, the wall display, which runs no Alloy.
`smaug` is the estate's first scraped host, and `InstanceDown` covers it: the
rule leaves out only the `speedtest-tracker` job and `role: display`.
`heimdall` carries `role: display`, so its down-detection is `DisplayDown`, at
two hours, instead. The job is deliberately **not** called
`smaug-metrics`: that name would enrol a pulled job in `RemoteWriteJobStale`,
whose notification says an Alloy agent has stopped pushing. Neither host has
an Alloy agent, by decision.
The *Sample staleness by job* panel is what covers the pushed jobs on the
dashboard, and the *Every target* table puts `Staleness` next to `Up` for the
same reason.

`RemoteWriteJobStale` in `stack.rules.yaml` is the alert for it, and it is
deliberately not written as a threshold on that staleness panel. `time() -
timestamp(up) > 300` reads correctly and cannot fire for any input: an instant
selector stops returning a sample once the lookback delta passes, so the
difference is bounded below any threshold worth alerting on. Measured over 24
hours of real data the largest value any job reached was 79 seconds. The rule
therefore asks the question the other way round — which jobs were reporting in
the last 24 hours and are not reporting now — because `count_over_time` reads a
range and sees through staleness where an instant selector cannot.

Two consequences worth knowing. It matches on the job-name convention
`config.alloy` builds (`<hostname>-metrics`, `<hostname>-alloy`,
`integrations/cadvisor`) rather than a list, so a new agent is covered the day
it is deployed — `Saruman` ([#88](https://github.com/Gerrrt/HomeLab/issues/88))
needed nothing added. And the 24-hour window is a real bound: an agent that
comes back inside a day resolves the alert truthfully, one that stays away
longer resolves it falsely once the window no longer remembers it, having
notified at least twice by then.

Alongside it, **samples returned per scrape** is the panel that catches a
collector which is still answering but has stopped exporting most of what it
used to. That is precisely the cAdvisor fault: `up` at 1, scrape succeeding,
one series where there should be hundreds.

Since #81 each Alloy agent also scrapes itself and remote-writes the result
under `<hostname>-alloy`, so `prometheus_remote_storage_*` and
`alloy_component_*` exist for every agent rather than only the one on this host.
`oracle` publishes Alloy's port on loopback (ADR-0012) and there is no address
Prometheus could be pointed at; pushing down the pipe that is already open costs
nothing and needs no new exposure. The monitoring host's agent is consequently
collected twice — `job="alloy"` by direct scrape and `job="prometheus-alloy"` by
push — which is deliberate: the first is the only one whose `up` can reach 0.

### Drawing the labels the parsing work exists to produce

`homelab-security` exists because `syslog.alloy` went to real trouble to extract
`interface`, `action` and `direction` from pfSense filterlog, and
`classification` and `priority` from Suricata; Loki rules fire on them; and
nothing charted any of it ([#82](https://github.com/Gerrrt/HomeLab/issues/82)).
"Network & Firewall" is SNMP — the pf state table and interface counters — and
says nothing about what the firewall decided. "Logs" counts lines by level. The
dimensions the parsing exists to produce had no view, so the only way to see a
scan, a misconfigured device or a segmentation failure was as an alert that had
already fired.

Two things about it are worth stating here rather than only in a panel
description.

**Addresses are parsed at query time, not indexed.** *Top blocked source
addresses* runs `| regexp` over the line body, because ADR-0003 keeps addresses
out of the labels and a label per source address is the textbook way to detonate
Loki's cardinality. The regex anchors on the adjacent `src,dst` pair rather than
counting CSV fields, because pfSense's IPv6 filterlog layout puts `src` at a
different index — v6 lines therefore do not appear in that table, which is a
stated limit rather than an oversight.

**Its panels cannot tell you the IDS is alive.** Suricata watches Skids (VLAN
20) and Degens (VLAN 10), one process each, and a quiet IDS and a stopped one
produce identical log output, so empty Suricata panels are not evidence of
anything on their own. What is: `SuricataStopped` in
`prometheus/rules/ids.rules.yaml`, which reads the firewall's process table over
SNMP and fires per declared interface
([#90](https://github.com/Gerrrt/HomeLab/issues/90)), and `SuricataLogsStopped`
in `security.rules.yaml`, which fires only once both interfaces have been silent
for nine hours — a window read from the stream rather than chosen
([#441](https://github.com/Gerrrt/HomeLab/issues/441)); the dashboard's alert
table lists both alongside the Loki rules that fire on the parsed labels.
The text panel at the top still says so, rather than letting a flat line be
read as calm.

**And it found that the firewall logged blocks only.** Building the panels
turned up something the alerts had not: across the full 30-day retention the
`action` label had exactly one value, `block`, at roughly 85,000 lines a day and
not one `pass`. `TerminalSegmentReachedInternalNetwork` matches
`{app="filterlog", action="pass"}`, so **it could not fire for any input** — the
same shape of defect as [#63](https://github.com/Gerrrt/HomeLab/issues/63),
where `ContainerHighMemory` divided by a limit no service set and showed as
loaded and healthy throughout.

[#223](https://github.com/Gerrrt/HomeLab/issues/223) armed it, and the way it
was armed is the point. Logging the *inter-VLAN* pass rules would not have
worked: every one of them is sourced from an internal segment, so no packet they
pass can have a terminal VLAN as its source. Logging the terminal VLANs' own
`→ any` egress rules would have worked and would have cost about 12.6M lines a
day — roughly 142× the existing volume, against a 30-day retention on one disk.

Instead there are four **tripwire** rules: one per terminal interface
(`igc0.10`, `igc0.20`, `igc0.40`), each a `pass` + `log` for
`<terminal net> → Internal_Segments`, and one on the lab interface (`igc0.30`),
a `pass` + `log` for `<lab net> → House_Segments` — every segment but its own,
because `Internal_Segments` includes the lab and would turn its gateway DNS into
a logged crossing (#234). Degens', Skids' and CasaBonita's rules have aliases
of their own since 2026-11-30, `Degens_Tripwire`, `Skids_Tripwire` and
`CasaBonita_Tripwire`, for the same reason in reverse: `Internal_Segments`
leaves out the other terminal segments and the WireGuard peers, and each of
those three tripwires names them and `fc00::/7`, in both families. The lab's
rule moved the same day to `Lab_Tripwire`, which nests `House_Segments` and
adds `fc00::/7`, in both families; `LabSegmentReachedInternalNetwork` gained
the matching IPv6 arm. It does not name the WireGuard peers, because the lab
reaches them through the firewall by design. Each is placed *below* the block
rules that already
stop that path and *above* the `→ any` egress rule. While segmentation holds,
the blocks match first and the tripwire logs nothing, so it adds no volume. It
can only match if those blocks are removed or reordered — the exact failure the
alert exists for — and in that case the `→ any` rule would have passed the
packet anyway, so nothing is weakened by it being there. The terminal three feed
`TerminalSegmentReachedInternalNetwork`; the lab's feeds
`LabSegmentReachedInternalNetwork`, which reads VLAN 30 as a source rather than
a destination.

**That alert reads two source subnets, not one.**
[ADR-0042](adr/0042-terminate-the-remote-path-on-the-lab-and-route-it.md) routes
the WireGuard peers on `172.31.0.0/24` rather than masquerading them, so a
peer's own address reaches `igc0.30` and appears in `filterlog`. That is the
point of routing rather than translating — a peer is nameable in a rule and in
an alert — and the cost is that a source class written as `10.0.30.0/24` no
longer covers the interface. The alert's regex carries both; the interface
carries a second set of blocks and a second tripwire, sourced from the peers
rather than from the segment. A `10.0.30.x` source is the lab, a `172.31.x`
source is a remote peer, and a `172.30.x` source is neither — that is `gandalf`'s
range bridge escaping, which is a different incident.

**That incident has its own alert, `RangeSubnetLeaked`.** ADR-0014 chose
`172.30.30.0/24` so that a forwarded packet from the range would miss the
`→ any` pass, hit default deny and be logged: "a leak reports itself". The
rule reads any `filterlog` line, block or pass, whose *source* is in that
subnet. A range address as a destination is followed by a port, not a second
address, so it does not match. `build-the-playground.md` §9 proves the rule
by causing a leak.

A tripwire that never fires is indistinguishable from a broken one, which is
this whole family of defect, so the logging path was proven rather than assumed:
logging was briefly enabled on the lowest-volume terminal egress rule, and 49 of
49 resulting `pass` lines carried the source address in exactly the position the
alert's regex reads. The destination half of the same regex already matched 2058
block lines. Both halves are therefore verified against real traffic; only the
combination is absent, which is what "the segmentation is holding" looks like.

*Passed (1h)* still reads *not logged*, because ordinary egress genuinely is
not. *Terminal→internal passes* reads *none* when the query matches nothing —
deliberately not `0`. Grafana's `noValue` fires on an empty result, not on a
measured zero, so rendering a number there would claim a measurement in exactly
the case where the stream is broken, absent or relabelled. None of these stats
render a number they did not get; *Firewall log arrival rate* next door is what
separates a quiet stream from a stopped one.

## Alerting

257 rules in total: 214 metric-based in `prometheus/rules/`, and 43 log-based in
`loki/rules/`.

### Log-based (Loki ruler)

Some conditions only exist in logs. A metric confirms sshd is running; only the
log shows it rejecting forty passwords in five minutes. `loki/rules/security.rules.yaml`
covers SSH brute force, SSH accepted from outside VLAN 50/99, repeated sudo
failures, user/group creation, kernel OOM kills, read-only remounts and disk I/O
errors.

**`SwitchLoginFromUnexpectedSource`** and **`SwitchLogsStopped`** read `neo`'s
log, which morpheus relays to the same syslog listener as its own
([ADR-0127](adr/0127-relay-neos-log-through-morpheus.md)). The first fires on a
login to the core switch from anywhere but the switch LAN, desktop-02, or Home
Assistant's read-only API user. The second fires when 30 minutes pass without a
line, and the switch logs a heartbeat every five minutes so that silence means
the path is broken.

**`SshLoginOutsideExpectedSet`**, **`FirewallRootSessionHeldOpen`** and
**`FirewallGateRefusedRequest`** watch logins between the four Winterfell
hosts. That traffic never crosses morpheus and runs past no Wazuh agent.
`SshLoginFromUnexpectedSubnet` passes it too, because it accepts any source
on VLAN 99. The first rule fires on an accepted SSH login to `morpheus`,
`prometheus`, `trinity`, `oracle` or `Saruman` whose host, user and source
together are not in an expected set. `Saruman` is read from its journal's
`ssh.service`, since it ships nothing else. The set is written once in the rule, one line per
login, and each line names the job or workstation behind it. The second
fires when a root session on the firewall stays open for twenty minutes. The
unattended jobs all finish within a minute, and robo's SSH multiplexing holds
a master for ten, so a session that long is a person's shell or a tunnel. The third fires when the forced command on the
firewall's job key, `homelab-gate`, refuses a request, including an
interactive login.

**`SystemdUnitFailed`** reads the same systemd verdict as `UnitOomKilled`
below, for any result but `oom-kill`, from PID 1's own stream. It fires when a
system unit fails at least twice in 48 hours. A single failure is not enough,
because most single failures are shutdown noise, which a log rule cannot tell
apart. `homelab-*` units are left to `ScheduledJobFailed`. It exists because
only `heimdall` exports `node_systemd_unit_state`, and `heimdall` ships no
journal, so its failed units are `DisplayUnitFailed`'s, in Prometheus. On the
hosts that ship their journal, a failing unit was seen by nothing:
`logrotate` failed nightly on `prometheus` and `oracle` from 2026-10-16 until
the 2026-11-23 re-audit found it.

**`BackupGateRefusedRequest`** (critical) is the backup keys' twin of
`FirewallGateRefusedRequest`. The keys that push backups to `oracle` run only
the forced command `homelab-backup-gate`, which takes a verb and refuses
anything else, a delete included
([ADR-0204](adr/0204-let-the-backup-keys-add-to-oracle-and-never-delete.md)).
The backup scripts send only verbs it knows, so a refusal is the key used by
something other than a job, or a gate older than the scripts.
**`HostFirewallRefused`** (warning) reads `prometheus`'s own nftables table
([ADR-0203](adr/0203-fence-prometheus-with-an-nftables-table-of-its-own.md)),
which logs to the kernel every packet it refuses, or in log mode would refuse:
a host on Winterfell or beyond trying a port it has no business with. The table
has run in log mode since 2026-12-29, so each firing is a packet that enforce
mode would drop
([`restore-the-stack.md`](runbooks/restore-the-stack.md#fence-the-host)).

**`HostCredentialTouched`** (critical) and **`HostPersistenceChanged`**
(warning) read the kernel audit rules on `prometheus`, `trinity` and `oracle`
([ADR-0208](adr/0208-audit-the-key-hosts-into-loki.md),
`scripts/install-host-audit.sh`), from the journal's audit transport. The
first fires on what a foothold uses to stay or spread: an SSH key or sshd's
configuration written, the age key read by anything but sops or a scheduled
backup job ([ADR-0241](adr/0241-let-the-backup-jobs-read-the-age-key-without-paging.md)),
or sudoers changed. The second fires on an account, a systemd unit, cron,
`/etc/ld.so.preload` or the audit and journald configuration changing. An
operator does those too, so it warns and does not page. Each host watches the
paths its last `install-host-audit.sh --install` wrote; converge does not
update them.

**`DecoyTouched`** (critical) fires on a single event from the OpenCanary
decoy on `prometheus`'s management address
([ADR-0187](adr/0187-put-an-opencanary-decoy-on-the-management-segment.md)).
Nothing in this repository connects to it, so there is no benign count to sit
under. **`FirewallAddressClaimed`** (critical) fires when `morpheus`'s kernel
logs another machine answering ARP for one of the firewall's own addresses, or
trying to rewrite a pinned entry: the loud start of a man-in-the-middle, or a
pinned host whose network card was replaced.

`loki/rules/nut.rules.yaml` watches the UPS shutdown path, which the card's
SNMP cannot see. Every `upsmon` but `smaug`'s is already in Loki: `morpheus`'s
through pfSense's syslog, `Saruman`'s and `trinity`'s through the journal.
`NutDriverNotConnected` (critical) fires when an `upsmon` has had "Driver not
connected" ten times in three minutes, held for five, which is the driver on
`morpheus` staying down and the shutdown disarmed, as it was until 2026-11-07.
`NutCommunicationsLost` (critical) fires on upsmon's own "is unavailable",
five minutes without UPS data on that host. `NutMonitorFailedToStart` catches
an `upsmon` that refused its configuration and exited. The brief *data stale*
spells are the UPS card going silent for a few seconds; since 2026-11-23 the
driver on `morpheus` retries for 14 seconds to ride them out
([`shut-down-on-the-ups.md`](runbooks/shut-down-on-the-ups.md#why-the-driver-retries-for-14-seconds)).
The spells that remain are left alone, but `NutUpsDataStaleFrequent` warns when an hour has more than 24 of them, twice
the worst hour measured to 2026-11-23. Silence is left alone too: an `upsmon`
that is not running logs nothing. That case, and `upsd` itself down, is
`NutUpsUnreadable`'s in `prometheus/rules/ups.rules.yaml`, which asks `upsc`
on the firewall every 15 minutes (`scripts/collect-nut-state.sh`) and needs no
log line.

`loki/rules/display.rules.yaml` watches the office wall's page, not its Pi.
`WallKioskSilent` (warning) fires when trinity's Caddy has logged no
`/api/q/` request from `heimdall` for 15 minutes. `wall.js` asks every 30
seconds. The rule sees only that the polling stopped, which has three causes:

- the Pi is off;
- trinity's Caddy logs stopped reaching Loki;
- the browser froze, crashed or is on an error page.

`DisplayDown` waits two hours, so a Pi that is off fires this one first. The
alert's description puts the three checks in that order.

`loki/rules/home-assistant.rules.yaml` watches our own patches to two of
Home Assistant's libraries. `HomeAssistantPatchNotApplied` (warning) fires when
`ring_push_guard` or `pyatv_scan_guard` logs that the library it found is
missing or is not the version it was written for. The patch is then off while
Home Assistant runs normally, which is what an image bump can do. The line is
written once per start, so the rule looks back seven days and outlives the fix
by up to that long
([`triage-a-warning.md`](runbooks/triage-a-warning.md#home-assistants-library-patches)).

**OOM kills have four owners** ([#903](https://github.com/Gerrrt/HomeLab/issues/903), [#1095](https://github.com/Gerrrt/HomeLab/issues/1095)):

- `KernelOomKill`: the machine-wide killer, read from the kernel's line in
  syslog or in the journal.
- `ContainerOomKilled`: a Docker container at its `mem_limit`, read from the
  kernel's `oom-kill:` line in the journal. It names the container by id, not by
  name, because that is all the kernel knows. It cannot read cAdvisor's
  `container_oom_events_total`: cAdvisor counts kills from `/dev/kmsg`, which no
  Alloy container here has, so the series exists and stays at 0.
- `UnitOomKilled`: a systemd unit. It reads systemd's own verdict,
  `<unit>: Failed with result 'oom-kill'.`, from the journal, and names the
  unit from the line, because PID 1 writes it as `init.scope`. Only a systemd
  manager's own stream counts: PID 1 or a `user@<uid>.service`, over the
  journal's native transport. So `logger` or a service's stdout cannot raise
  it, and the alert keeps `unit` to say which manager reported it.
- `NasOomKill`: any OOM kill on `smaug`, which ships no logs, so none of the
  three above can see it. It reads node_exporter's `node_vmstat_oom_kill`, the
  kernel's own count, from the scrape Prometheus already makes. It says that
  something was killed, not what: the NAS's `dmesg` knows that.

Those are the estate's. The lab's guests push to the lab's own Prometheus, where
`HostOomKill` reads the same kernel counter for every one of them. It does not
read cAdvisor's `container_oom_events_total` either: on `fenrir` that stayed at
0 through real container OOM kills (measured 2026-12-30).

`UnitOomKilled` can fire today on a unit killed by the machine-wide killer or
by `systemd-oomd`. Only a unit's own cap is latent: no unit is given
`MemoryMax=` yet. On a host other than `smaug`, a kill inside any other cgroup is still nobody's. Where
`systemd-oomd` runs, its kills also end in that systemd verdict, so this rule
sees them. Where it was checked, it does not run
(`systemctl is-enabled`/`is-active systemd-oomd`: `not-found`/`inactive`):

- `trinity`, Ubuntu 26.04.1, checked 2026-10-07;
- `Saruman` and `golem`, Debian 13, checked 2026-10-08;
- `alexander`, `odin`, `fenrir`, `phoenix` and `eden`, Ubuntu 26.04.1,
  checked 2026-10-08;
- `prometheus` and `oracle`, Ubuntu 24.04 LTS, checked 2026-10-08 by the
  operator from Winterfell, since `Saruman` cannot reach VLAN 99.

That is every host that ships its journal, so there is no `systemd-oomd` kill
to show. A journal-shipping host that later turns it on is covered by
`UnitOomKilled` without a change, because its kills end in the same verdict.

`smaug` was checked too (TrueNAS 25.10, `not-found`/`inactive`), but it is the
exception: it ships no logs and runs no Alloy (the table at the top of this
page), so no journal verdict from it can reach Loki. An OOM kill on the NAS,
of any kind, is not seen by `UnitOomKilled` or `KernelOomKill`. `NasOomKill`
covers it instead, from the kernel's own counter.

**The kernel-log rules read syslog and the journal.** `KernelOomKill`,
`FilesystemRemountedReadOnly` and `DiskIoErrors` take the kernel's lines from
`log_type=~"syslog|varlog"`, or from the journal's `transport="kernel"`.
`Saruman` needs the second: it has no `/var/log/syslog`, and its `varlog`
stream holds package logs only
([#2355](https://github.com/Gerrrt/HomeLab/issues/2355)). smartd is not the
kernel, so `DiskIoErrors` also reads its journal stream,
`unit="smartmontools.service"`. None of them reads the rest of the journal,
where `logger` could write the same sentence.

The five authentication rules read a **three-branch union** — `authlog`, then
`journal`, then `syslog` constrained to the `sshd`/`sudo` apps — joined with
`or`, rather than the single `{log_type="authlog"}` selector they all used until
[#261](https://github.com/Gerrrt/HomeLab/issues/261). Only two hosts produce that
label, and the two that do not are `saruman` (journald-only, so there is no
`/var/log/auth.log` to tail) and `morpheus` (pfSense, which arrives over syslog).
Those are the two hosts where `root` can be reached with a password, so a
password-guessing run against either produced no alert at any volume — 54
accepted logins over the week to 2026-09-05, none of them visible to any of the
five rules. Nothing was missing from the store; the rules could not see it.

`or` rather than a wider selector because it deduplicates: `oracle` and
`prometheus` ship the same sshd events twice, once via `auth.log` and once via
the journal, and summing a combined selector would double-count them and halve
every threshold on the two hosts that already worked. The dashboard's two
auth panels in `logs-explorer.json` carry the same union for the same reason.

It also covers **a device taking its first DHCP lease on a segment** — one rule
for Hicks and one for Winterfell, plus the `absent_over_time` rule that says the
lease stream itself has stopped. That is
[ADR-0019](adr/0019-read-device-joins-from-the-dhcp-server.md): device joins
come from Kea on `morpheus` rather than from the eero cloud, because the
firewall sees the join on the wire and the cloud sees it two minutes later over
the WAN. "First" is expressed as the last ten minutes `unless` the seven days
before it, which needs no state anywhere and no list of known devices in the
repository.

They use the same `severity` and `category` labels as the Prometheus rules and
are sent to the same Alertmanager, so routing and inhibition are shared.

Loki's local ruler reads `<directory>/<tenant>/`, and with `auth_enabled: false`
the tenant is literally `fake` — hence the `loki/rules:/etc/loki/rules/fake`
mount in `compose.yaml`. Getting that path wrong produces no error, just a ruler
that silently evaluates nothing.

`promtool` cannot validate these; it parses PromQL and rejects every LogQL
stream selector. `scripts/check_loki_rules.sh` boots the pinned Loki image with
the rules mounted and fails on a parse error, then asserts the ruler actually
evaluated them. Note that `loki -verify-config` is *not* sufficient on its own —
it validates the config file and never opens the rule files. A file containing
`count_over_time({{{BROKEN` passes `-verify-config` and is caught only by the
boot check.

Parsing is not matching, so `scripts/test_loki_rules.py` behaviour-tests them
([#843](https://github.com/Gerrrt/HomeLab/issues/843)). It pushes the fixture
lines in `loki/tests/*.test.yaml` into the same pinned Loki, each in its
source's real format and with the labels Alloy attaches. Then it runs each
rule's own `expr` as an instant query and compares the series returned with
the ones the case expects. A recording rule's case also states the value. Every rule must have a case that fires and one that
does not, or the run refuses to start. The exceptions are named, each with its
reason, in the runner: today only `LokiRulerWatchdog` here and the lab's
`lab:loki_ruler_heartbeat`, which are `vector(1)` and cannot be quiet. A rule that looks back further than the spacing between cases
(the absence rules, the 7-day new-device rules) must have its cases declare a
`window` or say `isolated_by:` how they stay apart, and the runner checks that
against the rule's own ranges. It does not exercise `for:`, because an instant
query is the expression, not the pending period. Its first run found
`DiskIoErrors` could never match smartd's failure lines.

### Is the collection itself complete?

A rule that parses and can see every host is still only as good as what reaches
Loki, and two rules in `stack.rules.yaml` watch that:

- `JournalSourceStopped` fires when an agent that is up and publishing metrics
  has read no journal entries for two hours. Zero is a safe assertion rather
  than a tuned threshold because the quietest host in the estate, `Saruman`,
  still reads about three entries an hour — measured, not assumed.
- `LogEntriesDropped` fires when Loki *rejects* what an agent sends, and only
  when it keeps doing so for an hour. There is no retry behind a rejection, so
  those lines are gone — but an agent restart produces a burst of rejections
  that are not loss at all, and `for: 1h` is what separates the two.

Both came out of [#194](https://github.com/Gerrrt/HomeLab/issues/194), which
reported the journal arriving at 1.5%. That turned out to be a measurement
artifact — the query named `job="/var/log/journal"` while the stream carries
`job="loki.source.journal.journal"`, so it counted one label set and missed the
other. Compared like with like, delivery was 98.8% on the day of the report and
is 100% now. What the search did find is that Loki had been discarding around
185,000 entries a week and nothing said so, which is
[#341](https://github.com/Gerrrt/HomeLab/issues/341).

That check answers whether the rules *parse*. It cannot answer whether they can
*see*, and those are different failures with the same symptom — a green run.
[#261](https://github.com/Gerrrt/HomeLab/issues/261) was the second kind: five
authentication rules that were valid, loaded, evaluated, and matched nothing on
two of the four monitored hosts, because they selected `log_type="authlog"`
while `Saruman` ships a journal and `morpheus` ships syslog.

`scripts/check_loki_coverage.py` (`make check-loki-coverage`) asks the second
question, and it has to run against the **live** Loki on the monitoring host —
CI has no log store, so this one is deliberately outside `make validate`. For
each host-scoped rule it compares the hosts the rule's own stream selectors
reach against the hosts shipping logs at all, and for a host it cannot reach it
asks whether lines matching what the rule hunts exist there anyway. A rule blind
to a host that is producing exactly those lines fails; one blind to a host with
nothing to see warns.

Reaching a host is not enough, because any stream counts as reach.
`KernelOomKill` once passed for `Saruman` on the strength of a `varlog` stream
of package logs, while the kernel's lines went to the journal
([#2355](https://github.com/Gerrrt/HomeLab/issues/2355)). So for a host a rule
does reach, the check also compares the lines that exist with the ones the
rule's selectors catch:

| On a host the rule reaches | Result |
| --- | --- |
| Lines exist, it catches none, and it reads neither `journal` nor `syslog` there | Fails: it is reading some other file |
| Lines exist, it catches none, and it reads one of those two, narrowed by labels | Warns: usually a choice, such as the kernel's transport and not `logger`, but a wrong `unit` looks the same |
| No such line, and it reads only `authlog` or `varlog` there, though it reads a system log on another host and this one ships one | Warns: a latent gap |

It cannot see a rule that catches some of a host's lines and misses others,
because that looks the same as a line shipped in both syslog and the journal.

A rule whose every selector names one host with `=`, such
as `FirewallGateRefusedRequest`'s `host="morpheus"`, is about that device, so
it is skipped and named with the rules that do not aggregate by host.

There is no table of which rule should see which host, deliberately — a table
like that drifts, and a drifting table is the same class of defect. The
expectation comes out of the data instead, which is also what makes `useradd`
never matching on FreeBSD `morpheus` a non-event rather than an exception
somebody has to write down.

It runs daily at 07:45 as `homelab-loki-coverage.timer`, over a 24-hour window
([#335](https://github.com/Gerrrt/HomeLab/issues/335)). The window is short
because it sets detection lag, not sensitivity — see
[`runbooks/schedule-maintenance.md`](runbooks/schedule-maintenance.md) for the
argument and for what to do when it exits 1.

### Metric-based (Prometheus)

214 rules across 15 files in `prometheus/rules/`:

| File | Covers |
| --- | --- |
| `host.rules.yaml` | Instance down, predictive disk fill, memory, load, clock skew and a clock with no time source at all — `HostClockUnsynchronised` reads `node_timex_sync_status`, because the offset reads zero once timesyncd has restored a clock that is wrong but stable, which is how a cleared RTC wrote fourteen minutes of samples three hours in the past and nothing noticed ([#519](https://github.com/Gerrrt/HomeLab/issues/519)) — reboots, whether a CPU has held within ten degrees of its own critical temperature for ten minutes (`HostCpuHot`, after the audit of `prometheus` of 2026-11-13 found the laptop peaking at 92 °C with nothing watching it), and, for the two laptops, whether the shelf is on mains, whether the cell that carries them through a cut is still worth relying on ([#454](https://github.com/Gerrrt/HomeLab/issues/454), and [`runbooks/records/replace-the-laptop-cell.md`](runbooks/records/replace-the-laptop-cell.md) for the swap), how hot that cell is, whether its temperature is being measured at all — on 2026-09-19 it was not, on either host — and how many minutes the host has left once the cut arrives ([#532](https://github.com/Gerrrt/HomeLab/issues/532)); whether the wiki's drift check on `oracle` is still running, and still able to read its claims ([#470](https://github.com/Gerrrt/HomeLab/issues/470), [#1531](https://github.com/Gerrrt/HomeLab/issues/1531)); and, for the NAS, whether every ZFS pool is online — `ZpoolNotOnline` reads `node_zfs_zpool_state`, added after `erebor` lost a disk on 2026-09-19 with the exporter hung ahead of it and `InstanceDown` the only page ([#558](https://github.com/Gerrrt/HomeLab/issues/558), [`runbooks/replace-the-nas-disk.md`](runbooks/replace-the-nas-disk.md)); and whether any drive's unsafe-shutdown count has grown in a day — `SmartDriveUnsafeShutdownsGrowing`, whose page says when `smaug` recorded a clean power-off the same day, because mains removed after a clean shutdown ticks the S3520 and a clean shutdown alone does not ([#746](https://github.com/Gerrrt/HomeLab/issues/746)), the measure of a cut the shutdown sequence [ADR-0049](adr/0049-shut-down-on-the-ups-from-a-nut-server-on-the-firewall.md) decides did not catch, the rule [ADR-0047](adr/0047-collect-smaug-smart-through-a-root-cron-and-the-textfile-collector.md) left to that issue when it carried `smaug`'s counter under the scrape ([#574](https://github.com/Gerrrt/HomeLab/issues/574)); and, for `Saruman`, how full its LVM-thin pools are — which `node_filesystem_*` cannot see — and whether its Proxmox firewall is still on with an inbound policy that drops, from two agent collectors ([#538](https://github.com/Gerrrt/HomeLab/issues/538), [#576](https://github.com/Gerrrt/HomeLab/issues/576)); and whether the `tc` mirror that feeds Zeek on `fenrir` is still delivering packets from every port of the lab bridge — `ZeekMirrorInactive`, Zeek's absence detection answered on the hypervisor because the lab's Loki sends no alerts ([#437](https://github.com/Gerrrt/HomeLab/issues/437), [ADR-0068](adr/0068-mirror-the-lab-bridge-to-zeek-with-tc-not-open-vswitch.md)); and whether a guest the hypervisor tags `disposable` has outlived the fortnight it was built for — `DisposableGuestOutlived`, read from each guest's own `qm config` rather than from any list of which guests should exist, which is also why `HypervisorGuestStopped` stays quiet for such a guest, with `GuestConfigUnreadable` covering the read itself failing ([#438](https://github.com/Gerrrt/HomeLab/issues/438), [ADR-0071](adr/0071-run-disposable-investigations-on-a-guest-that-is-destroyed.md)); and a guest tagged `backup` that no enabled backup job selects, as `GuestNotInBackupJob`, after the domain's six fell out of `golem-nightly` through purged tofu destroys (2026-10-10); and how many days the four management consoles' certificates have left — the pfSense GUI, the iLO, `Saruman`'s `:8006` and the TrueNAS UI, none of which the blackbox exporter can reach — `ManagementCertificateExpiringSoon` at 30 days and `ManagementCertificateExpiryImminent` at 7, read from a handshake made inside each console's own segment, with `ManagementCertificateUnchecked` for a console that would not answer and `CertExpiryStateStale` for a collector that stopped ([#857](https://github.com/Gerrrt/HomeLab/issues/857), [ADR-0084](adr/0084-read-management-certificate-expiry-from-inside-each-segment.md)); and, for the office wall display, which its `role: display` keeps out of `InstanceDown`, seven warnings that never page: upgrades from one origin pending for three days, a failed unit, the SoC above 75 °C, an under-voltage flag since the last boot read from `vcgencmd get_throttled`, a Wi-Fi link that is weak or keeps dropping, available memory set to run out within six hours, and two hours unscraped (`DisplayUpdatesStalled`, `DisplayUnitFailed`, `DisplayHot`, `DisplayPowerShort`, `DisplayWifiPoor`, `DisplayMemoryFalling`, `DisplayDown`, [ADR-0119](adr/0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md)); and whether a host has drifted from its hardening runbook — `HardeningCheckFailed`, when one of the checks `scripts/collect-hardening-state.sh` runs hourly has read 0 across two runs; and whether `Saruman`'s `eno3`, the one wire to the dev workstations on Hicks, has a link (`DevBridgeLinkDown`) |
| `network.rules.yaml` | SNMP reachability, pf not running, state table, switch links, a switch port whose VLAN changed (`SwitchPortVlanChanged`, from `dot1qPvid`, [#1387](https://github.com/Gerrrt/HomeLab/issues/1387)), iLO hardware and Smart Array cache. `shiva`'s Smart Storage Battery read failed from 2026-08-18 until it was replaced on 2026-09-02, with the array in write-through as a result, so stored metrics before that date show the failed pack — `IloBatteryCondition` names the spare part to order, and the controller rollups are deliberately read at *failed* rather than *degraded* ([#76](https://github.com/Gerrrt/HomeLab/issues/76)). Also whether the remote path's dynamic DNS name still resolves to the WAN address — `DdnsRecordStale` and `DdnsRecordUnchecked`, from the comparison `scripts/collect-gateway-state.sh` makes on the firewall every fifteen minutes ([#604](https://github.com/Gerrrt/HomeLab/issues/604), [ADR-0044](adr/0044-answer-the-endpoint-with-dynamic-dns-from-morpheus.md)); see *What the dynamic DNS series disclose* below. And whether a firewall rule written in pfSense's UI is dead: `PfRuleShadowed` when an earlier `quick` rule matches everything it would, and `PfRuleUnused` (info) when it has matched no packet for 30 days, from what `scripts/check_pf_hygiene.py` reads off `pfctl -vsr` every fifteen minutes ([ADR-0181](adr/0181-find-shadowed-and-unused-firewall-rules.md)) |
| `controls.rules.yaml` | No alert rules. A recording rule set that joins the controls catalogue (`controls/controls.yaml`, [`controls.md`](controls.md)) to the jobs and workflows that prove each control: when each control was last proven, its window, and whether it is inside it ([ADR-0154](adr/0154-keep-a-controls-catalogue-joined-to-existing-evidence.md)), and how much of its window each has used, which the office wall's promises read ([ADR-0180](adr/0180-show-the-controls-heat-map-on-the-wall.md), [ADR-0244](adr/0244-lay-the-wall-out-around-the-kingdom-map.md)). Every piece of evidence already has its own staleness alert, so these add none |
| `slo.rules.yaml` | Household service levels ([ADR-0162](adr/0162-hold-household-services-to-objectives-from-their-probes.md), [`slos.md`](slos.md)). Recording rules turn each household service's blackbox probe into error ratios over 30 m, 6 h, 3 d and 28 d, and the share of its 28-day error budget left, against the objective `slo/slos.yaml` sets. One alert, `SloErrorBudgetBurning`, at warning: the budget spent at six times its rate over 6 h and 30 m, or at its rate over 3 d and 6 h. It does not page, because `SiteDown` already pages on an outage; it catches a service that fails now and then and never for ten minutes |
| `ups.rules.yaml` | On battery, low battery, runtime, load, temperature, and whether the shutdown order has time to run: `UpsLowBatteryDurationShort` when the card's low-battery duration is under the 16 minutes [ADR-0107](adr/0107-subscribe-trinity-to-the-ups-and-bound-saruman-s-guest-stop.md) needs, `UpsRideThroughShort` when a charged pack on mains would start the halt under 15 minutes into a cut. Five rules read the AP9335T rack-ambient probe on the card: `UpsTemperatureProbeMissing`, `UpsTemperatureProbeCommsLost`, `RackAmbientTemperatureAlarm` on the card's own limits, and the fixed ones, `RackAmbientTemperatureHigh` over 30 °C and `RackAmbientTemperatureCritical` over 35 °C. The card reports whole degrees, not the tenths PowerNet-MIB describes. A pack was fitted on 2026-08-28 and passed its self-test, so these read real hardware; stored metrics older than that date are the card's fabricated values — see [`runbooks/records/fit-the-ups-battery.md`](runbooks/records/fit-the-ups-battery.md). `UpsOutletGroupOff` (critical) fires when an outlet group has cut power to what is plugged into it; only group 2's can reach anyone, because group 1 carries the firewall and core switch and group 3 the MokerLink, so for those the external heartbeat is what reports it |
| `containers.rules.yaml` | Restart loops, OOM kills, memory, throttling, a container up but failing its healthcheck (`ContainerUnhealthy`, from `scripts/collect-container-state.sh`), and a container running without the ports or networks it declares — `ContainerNetworkingMissing` (critical), from `scripts/collect-port-state.py` |
| `stack.rules.yaml` | The stack watching itself: config reloads, rule evaluation, notification delivery, log ingestion, and the two cases `up == 0` structurally cannot see — a remote-writing agent that stops pushing, and a scraped target that stops being a target at all. The second is `ScrapeTargetDisappeared`, added with the first scraped host ([#256](https://github.com/Gerrrt/HomeLab/issues/256)): an emptied or unparseable `targets/node.yaml` makes the series vanish rather than fall to 0, so `InstanceDown` stays silent and `RemoteWriteJobStale` excludes scraped jobs by design. `AlloyDown` (2026-10-07) is the one alert per host for the agent itself stopping. It keys on the `<host>-alloy` self-scrape and fires five minutes before `RemoteWriteJobStale` would, and an inhibit rule in `alertmanager.yaml` then holds back that host's per-job alerts. The target for `smaug` was written into `targets/node.yaml` disabled on 2026-09-17 and enabled on 2026-09-19, once the exporter answered from the pool. Split off `containers.rules.yaml` onto `component: stack` in [#81](https://github.com/Gerrrt/HomeLab/issues/81) so a Prometheus that cannot reload its config stops being filed as a container fault. Since [#575](https://github.com/Gerrrt/HomeLab/issues/575) also whether an Alertmanager silence is about to lapse or names no owning issue, read from the per-silence series `scripts/collect_silences.py` writes every fifteen minutes — `alertmanager_silences` is a count per state and cannot say which alert, when, or whose |
| `watchdog.rules.yaml` | One rule that always fires, so that its absence is detectable |
| `blackbox.rules.yaml` | Whether an endpoint can actually be reached, from outside the service, and how many days its certificate has left — the sensitive tier's seven-day ACME leaves excepted, which an hours pair watches for a stalled renewal instead — `TlsAcmeRenewalLate` at 48h, `TlsAcmeRenewalStalled` at 36h ([#426](https://github.com/Gerrrt/HomeLab/issues/426)) — Grafana and the wiki verified against the lab CA ([#847](https://github.com/Gerrrt/HomeLab/issues/847)), the APC card's verified against the same CA since 2026-11-24, Prometheus and Loki through the ingest proxy over https verified against the same CA ([ADR-0086](adr/0086-serve-the-ingest-ports-over-tls-under-the-estate-ca.md)), Alertmanager over plain http on the compose network (the switch UI's probes were removed on 2026-09-06, `targets/blackbox.yaml`), each of the household sites behind `trinity`'s Caddy, verified against the tier's root, paging as `SiteDown` after ten minutes so a `make up` restart does not ([#855](https://github.com/Gerrrt/HomeLab/issues/855)), Jellyfin on `smaug` over plain http, paging the same way ([ADR-0240](adr/0240-probe-jellyfin-from-prometheus-through-one-pass.md)), and — the other way round — that the ingest proxy on `10.0.99.20:9090` and `:3100` still refuses a request with no token (`IngestAuthNotEnforced`, [#182](https://github.com/Gerrrt/HomeLab/issues/182)). `EeroUnreachable` is a warning for an eero unit that has not answered ping for five minutes, from the `blackbox-eero` job, through one Winterfell pass in force since 2026-11-11 ([#1228](https://github.com/Gerrrt/HomeLab/issues/1228), [ADR-0112](adr/0112-probe-the-eeros-by-icmp-from-prometheus.md)). The iLO and pfSense UIs are written into `targets/blackbox.yaml` and left disabled: each needs a firewall pass from `10.0.99.20` that is a segmentation decision, not a monitoring one ([#91](https://github.com/Gerrrt/HomeLab/issues/91)). Their certificates' expiry is watched without that pass, from `host.rules.yaml` ([#857](https://github.com/Gerrrt/HomeLab/issues/857)) |
| `dns.rules.yaml` | Whether the house is still filtering DNS, asked directly at AdGuard Home on port 53 rather than through pfSense. Since [ADR-0055](adr/0055-forward-to-adguard-alone.md) AdGuard is the only forwarder, so `AdGuardNotAnswering` is **critical** at five minutes: the house cannot resolve outside names. `AdGuardNotFiltering` stays a warning, because a filter that fails open is a convenience lost, not an outage. `UnboundNotAnswering` asks the resolver on `morpheus` too, at `10.0.99.1:53`, and is critical at five minutes, suppressed while AdGuard's own probe is failing, since Unbound forwards to AdGuard alone and that page already names the cause. The targets in `targets/blackbox-dns.yaml` are live since 2026-09-28, against AdGuard on `trinity` ([#126](https://github.com/Gerrrt/HomeLab/issues/126), [#404](https://github.com/Gerrrt/HomeLab/issues/404)) |
| `backup.rules.yaml` | Whether the scheduled maintenance jobs are still being run at all — staleness, failure, never-ran, and the page: `ScheduledJobStaleCritical` at three of a job's own periods and never under a day, because the warning reaches only the in-house channel and a backup that stopped in week one was otherwise a notification repeating on the same network for as long as nobody acted (2026-10-14) — whether the CA key's offline copy has been proved lately ([#496](https://github.com/Gerrrt/HomeLab/issues/496)), and whether the newest backup sets have been carried onto the offsite drive within ninety days ([ADR-0048](adr/0048-carry-the-estates-backup-sets-with-the-second-recipient.md), [ADR-0132](adr/0132-carry-the-offsite-copy-on-the-spare-drive.md)). Also whether GitHub still runs the eight scheduled workflows, which no timer here runs: `ScheduledWorkflowStale` when no scheduled run has finished in nine days (94 for the quarterly State of Elysian report), `ScheduledWorkflowDisabled` when GitHub has turned a schedule off, and `AuditTokenExpiringSoon` 30 days before the weekly audit's one-year Claude token lapses, all from `scripts/collect-workflow-state.py`. And whether the monthly restore drill still proves the newest volume set comes back: `RestoreDrillFailed` names the check that failed, and `RestoreDrillMissed` fires when none has passed in 36 days ([ADR-0176](adr/0176-drill-a-restore-of-the-newest-set-every-month.md)). And whether a SOPS key has gone unchanged past its credential's `max_age_days` in `controls/credentials.yaml` — `SecretPastMaxAge`, a warning, from `scripts/check_secret_age.py` ([ADR-0173](adr/0173-hold-sops-keys-to-an-age-from-their-own-history.md)) |
| `deploy.rules.yaml` | Whether each host that pulls — `prometheus`, `trinity` ([#533](https://github.com/Gerrrt/HomeLab/issues/533)) and `smaug` ([ADR-0148](adr/0148-converge-smaug-from-a-root-owned-checkout-on-the-pool.md)) — is running what the repository says: an uncommitted edit made on the host, a revision that did not verify, and how far behind `main` it is, and a host whose record stopped arriving. Reads the record `scripts/converge.sh` writes hourly ([#99](https://github.com/Gerrrt/HomeLab/issues/99), [ADR-0021](adr/0021-converge-on-a-timer-instead-of-deploying-over-ssh.md)). Also whether convergence had to start a stack service that something stopped — `DeployServiceRevived` — and whether one has been left stopped for two hours, held or under a backup — `DeployServicesStopped` ([ADR-0087](adr/0087-start-a-stopped-stack-service-from-the-converge-timer.md)). And whether a failed `make up` has frozen a stack, so nothing deploys until a person clears it — `DeployFrozen` ([ADR-0164](adr/0164-freeze-a-stack-after-a-failed-deploy.md)). And whether code merged to `main` is waiting out its four-hour hold, which pages so the owner sees a merge before it runs — `DeployCodeHeld` ([ADR-0207](adr/0207-hold-code-merges-before-a-host-runs-them.md)) — and whether a host has that hold turned off — `DeployHoldOff` |
| `internet.rules.yaml` | Why the internet is slow ([#914](https://github.com/Gerrrt/HomeLab/issues/914)): three scheduled speed tests in a row under 400 Mbit/s down or 100 up, the WAN held above 85% of what it can carry, frames arriving corrupted on the WAN port — `WanReceiveErrors`, the fault found the day these were written, when a cable between the XB7 and `morpheus` cut downloads to ~2 Mbit/s — and `speedtest-tracker` itself going quiet or unreachable. Also records `homelab_wan_bits_per_second` from pf's own counters for the WAN, `igc0.2` since 2026-12-18. The receive capacity is the plan's 2000 Mbit/s, which the 2.5G path carries end to end; a client on a 1G port tops out near 940. `WanReceiveErrors` reads `neo`'s `sfp-sfpplus2` and `morpheus`'s `igc0`. `speedtest-tracker` is left out of `InstanceDown`, so its outage is a warning and not a page |
| `range.rules.yaml` | The range host `gandalf`'s own controls, now that it stays on ([ADR-0126](adr/0126-monitor-gandalf-now-that-it-stays-on.md), [#1651](https://github.com/Gerrrt/HomeLab/issues/1651)): the `vmbr1_host_in` ingress barrier, `vmbr0` forwarding and `sshd` forwarding being off (`build-the-playground.md` §2, §4) — read by `scripts/collect-range-state.sh`. ADR-0125's attack-VM stop timer was watched here too, until [ADR-0209](adr/0209-keep-ragnarok-on-as-a-desktop-that-reaches-hackthebox.md) kept `ragnarok` on and retired it. `PveFirewallZeroRules` is here too: the firewall collector exports the rule count but no other rule reads it |
| `ids.rules.yaml` | Whether Suricata is running on each interface it is declared for, read from the firewall's process table over SNMP — the fast, per-interface half; `SuricataLogsStopped` in `loki/rules/security.rules.yaml` is the slow, aggregate half ([#90](https://github.com/Gerrrt/HomeLab/issues/90), [#441](https://github.com/Gerrrt/HomeLab/issues/441)) |

**Every critical alert links to a runbook** ([#842](https://github.com/Gerrrt/HomeLab/issues/842)).
Its `runbook_url` annotation is a GitHub link to a file in `docs/runbooks/`,
usually to the section for that alert. A single-alert ntfy page carries it on
its own line, marked 📖 (`stacks/sensitive/ntfy/templates/homelab.yml`). Security alerts go to
[`respond-to-a-security-alert.md`](runbooks/respond-to-a-security-alert.md),
alerts with a runbook of their own go there, and the rest go to
[`triage-a-critical-alert.md`](runbooks/triage-a-critical-alert.md).
`check_docs.py` fails a critical rule with no `runbook_url`, a link to a file
that does not exist, or an anchor that is not a heading in that file. A new
critical rule therefore arrives with its runbook section, or CI says which is
missing. It reads every stack's rules, the lab's included, and holds warnings
to the same, with a `first_step` beside the link and a plain sentence for the
wall in `alert-words.yaml`. The lab's alerts go to
[`triage-a-lab-alert.md`](runbooks/triage-a-lab-alert.md) where no other
runbook covers them.

`promtool check rules` validates that these parse. It does not — and cannot —
tell you whether a rule can ever be true: `ContainerHighMemory` passed it for
months while dividing by a memory limit no service set at the time, so it showed
as loaded and healthy and could not fire for any input ([#63](https://github.com/Gerrrt/HomeLab/issues/63)).
`prometheus/tests/*.test.yaml` holds `promtool test rules` unit tests, which
feed a rule synthetic series and assert it fires — paired with a case asserting
it stays quiet, because a test that only ever expects silence would have passed
against the broken rule too. Coverage is 214 rules of 214 so far ([#843](https://github.com/Gerrrt/HomeLab/issues/843)) — all twelve
in `blackbox.rules.yaml`, all three in `dns.rules.yaml`, all five in `range.rules.yaml`, `GatewayFilesystemCritical`, `ContainerHighMemory`,
`ContainerNearMemoryLimit`, `ContainerRestartLoop`, `ContainerCpuThrottled`,
the three container-state rules from
[#838](https://github.com/Gerrrt/HomeLab/issues/838) and
`PrometheusSizeRetentionActive`, `Watchdog`, the three iLO rules from
[#76](https://github.com/Gerrrt/HomeLab/issues/76), every rule
`backup.test.yaml` and `deploy.test.yaml` select, the three Loki ruler
rules from [#837](https://github.com/Gerrrt/HomeLab/issues/837), the five self-monitoring
rules from [#840](https://github.com/Gerrrt/HomeLab/issues/840), `RemoteWriteJobStale`,
`ScrapeTargetDisappeared`,
`SuricataStopped`, the two gateway rules from
[#353](https://github.com/Gerrrt/HomeLab/issues/353), the two dynamic DNS rules from
[#604](https://github.com/Gerrrt/HomeLab/issues/604), and every rule in
`host.rules.yaml`, among them
`HostDiskWillFillIn24h` from [#189](https://github.com/Gerrrt/HomeLab/issues/189),
six more from [#320](https://github.com/Gerrrt/HomeLab/issues/320), the four
SMART rules from [#351](https://github.com/Gerrrt/HomeLab/issues/351),
`PatchStateStopped` from [#360](https://github.com/Gerrrt/HomeLab/issues/360),
`SystemUpdateAvailable` from [#378](https://github.com/Gerrrt/HomeLab/issues/378),
`DriftCheckStopped` from [#470](https://github.com/Gerrrt/HomeLab/issues/470),
`DriftCheckFailing` from [#1531](https://github.com/Gerrrt/HomeLab/issues/1531),
the two guest rules from [#257](https://github.com/Gerrrt/HomeLab/issues/257),
the three laptop-battery rules from
[#454](https://github.com/Gerrrt/HomeLab/issues/454),
`HostClockUnsynchronised` from [#519](https://github.com/Gerrrt/HomeLab/issues/519),
the cell-temperature and runtime rules from
[#532](https://github.com/Gerrrt/HomeLab/issues/532), `SmartStateStale`
from [#483](https://github.com/Gerrrt/HomeLab/issues/483), the three ZFS leaf rules from
[#744](https://github.com/Gerrrt/HomeLab/issues/744), the three thin-pool rules from
[#538](https://github.com/Gerrrt/HomeLab/issues/538), the three firewall rules from
[#576](https://github.com/Gerrrt/HomeLab/issues/576), the four guest-disk rules from
[#778](https://github.com/Gerrrt/HomeLab/issues/778), the two Zeek mirror rules from
[#437](https://github.com/Gerrrt/HomeLab/issues/437), and the two silence rules from
[#575](https://github.com/Gerrrt/HomeLab/issues/575), and the last twenty from
[#843](https://github.com/Gerrrt/HomeLab/issues/843): the nine UPS rules, seven
network rules, three stack rules and `ContainerOomKilled`, which is a Loki rule now.
That leaves 0 rules without a unit test. The first test of `SwitchInterfaceDown`
showed it had been unable to fire since it was written: it required the port's
hourly maximum to be 1 while the port read 2. `scripts/check_rule_tests.py`
now fails CI on any alert, in any stack, that no test selects. It checks per
rule, where the older per-stack guard only refused a stack with no tests at
all. Both numbers here are checked by `scripts/check_docs.py` — the sentence
they replaced claimed six and named two, and had been wrong for weeks.

`ContainerCpuThrottled` is the odd one in that list: it is live only
where a service sets a CPU quota, Paperless-ngx and Stirling-PDF on `trinity`,
and at severity info it is routed to nobody. Its tests are what make
the rule's correctness checkable anyway, which is the #63 lesson applied before
rather than after the fact ([#185](https://github.com/Gerrrt/HomeLab/issues/185)).

#### SMART on `Saruman` comes by two paths

`Saruman`'s four drives sit behind a P440ar Smart Array, and no single reading
covers all of them.

- **The two SAS spindles come through the iLO.** SNMP walks
  `cpqDaPhyDrvSmartStatus`, and `IloDrivePredictiveFailure` is armed on it
  ([#151](https://github.com/Gerrrt/HomeLab/issues/151)).
- **The two SM863a SSDs come through `hpsa`.** The iLO reports every wear
  column blank for them, and the controller reports `SSD Smart Trip Wearout:
  Not Supported`. `collect-smart-state.sh` therefore reads them directly.
  When a disk's SCSI host is `hpsa`, it probes `smartctl -d cciss,N` through
  the logical drive and keeps only the drives that report no rotation. Each
  one gets a device label such as `/dev/sda:cciss,2`. Its
  `Wear_Leveling_Count` becomes `homelab_smart_percentage_used`, so
  `SmartDriveWearHigh` and the other `SmartDrive*` rules cover them
  ([#529](https://github.com/Gerrrt/HomeLab/issues/529)).

The spindles are left out of the second path on purpose. Reading them there
too would page twice for one disk.

#### What the certificate expiry series disclose

`homelab_cert_expiry_timestamp_seconds` and `homelab_cert_checked` carry an
`endpoint` name (`pfsense-ui`, `pve-ui`, `ilo-ui`, `truenas-ui`) and the
`host` the console belongs to, and nothing else. No address, subject or
fingerprint leaves the host that made the handshake. A console's expiry date
says when a self-signed certificate was made, which is not on
[`security.md`](security.md#what-this-repository-deliberately-does-not-publish)'s
withheld list, and the consoles themselves are already named in
[`network.md`](network.md) ([#857](https://github.com/Gerrrt/HomeLab/issues/857)).

#### What the dynamic DNS series disclose

`homelab_ddns_record_checked` and `homelab_ddns_record_matches_wan` are a
boolean each, labelled with `host` alone. The dynamic DNS name, its provider,
the address a resolver returned and the WAN address are all on
[`security.md`](security.md#what-this-repository-deliberately-does-not-publish)'s
withheld list, and none of them is in a series, a label or a log line. They do
not reach the monitoring host either: the collector sends a script to
`morpheus` over ssh on stdin, and the script reads the name from `config.xml`
and the address from the interface, asks `1.1.1.1`, and prints one word —
`match`, `stale` or `unchecked`. What the series do tell a reader is that the
estate has a dynamic DNS record, which ADR-0044 already publishes.

`unchecked` is kept separate from `stale` on purpose. If the resolver does
not answer, that says nothing about the record, so `matches_wan` is left out
rather than set to 0 and only `DdnsRecordUnchecked` can fire. A record that is
deleted (NXDOMAIN, or an empty answer) is `stale`. So is a record that has one
right address and one wrong one, because a peer picks either.

Disk alerting is predictive rather than a fixed threshold — `predict_linear` over
a 6-hour window, firing when the extrapolation reaches zero within a day *and*
free space is already under 30%. A disk sitting at 86% and stable is not an
emergency; one climbing fast at 60% is.

**Disk alerts on `Saruman` come in two kinds.** Filesystems — `/`, `/boot/efi`,
`/etc/pve` — are `node_filesystem_*` from the agent, like every other host. The
guests live on LVM-thin pools, `pve/data` and `large_data/large_data`, and a
thin pool is not a filesystem, so none of the rules above can see one. They are
read by `scripts/collect-thin-pool-state.sh` from `lvs` every ten minutes:
`ThinPoolNearlyFull` at 80% data or 60% metadata, and `ThinPoolWillFillIn24h`
— critical, not a warning, because a pool that fills turns every guest on it
read-only at once — on the same six-hour extrapolation, once the pool is half
used ([#538](https://github.com/Gerrrt/HomeLab/issues/538)).

**The ISO store is checked on `Saruman`, daily.** Packer builds the lab's
templates from installers on `smaug-iso`, an NFS export that trusts an
address (ADR-0072). `scripts/collect-iso-store-state.sh` hashes every file on
it against a list kept in the script and writes `homelab_iso_state` per file
and `homelab_iso_store_mounted`. `IsoChecksumMismatch` is critical: a listed
installer whose hash changed. `IsoStoreUnexpected` warns on a file the list
does not name or a listed one that is gone, `IsoStoreNotMounted` on the share
being absent, and `IsoStoreStateStale` after two missed days
([#440](https://github.com/Gerrrt/HomeLab/issues/440)).

**Disk alerts on `Saruman`'s guests are read through the hypervisor.** The lab
guests push to the lab's Prometheus, not here (ADR-0007), so `node_filesystem_*`
never arrives for them. `scripts/collect-guest-disk-state.sh` asks each running
VM's qemu-guest-agent for `get-fsinfo` every ten minutes and writes
`homelab_guest_filesystem_size_bytes` and `_used_bytes` per guest and mountpoint.
`GuestDiskCritical` (below 10% free for 15 minutes) and `GuestDiskWillFillIn24h`
(the six-hour extrapolation, under 30% free) are both **critical**: a lab guest
is not somewhere anyone looks, and `odin`'s root reached 98% on 2026-10-01 with
nothing to say so ([#778](https://github.com/Gerrrt/HomeLab/issues/778)).
[ADR-0070](adr/0070-let-guest-disk-capacity-cross-read-through-the-hypervisor.md)
records why this crosses when ADR-0028 kept guest metrics in the lab, and why
the agent's answer is treated as hostile input. `GuestAgentSilent` warns when a
guest's agent stops answering, and `GuestDiskStateStale` when the collector
stops writing.

**A dead lab service inside a running guest is read the same way.** The lab
Prometheus sends nothing (ADR-0020), so a crashed lab Prometheus, a stopped
Zeek or a Wazuh manager with its listener down looked healthy here while the
guest ran. `scripts/collect-guest-service-state.sh` runs one fixed
`docker inspect` through each guest's agent every five minutes, for
`lab-prometheus` on `alexander`, `sensor-zeek` on `fenrir`, and
`soc-wazuh-manager` and `soc-velociraptor` on `odin`. It writes
`homelab_guest_service_healthy`, which is 1 only for `running healthy`, so each
container's own healthcheck is the real test. `GuestServiceUnhealthy` **warns**
after fifteen minutes. A blind SOC is serious, and not a 2 a.m. page.
`GuestServiceUnchecked` warns when the agent has not run the check for an hour,
and `GuestServiceStateStale` when the collector stops writing
([#858](https://github.com/Gerrrt/HomeLab/issues/858),
[ADR-0088](adr/0088-let-a-named-lab-services-health-cross-read-through-the-guest-agent.md)).

**A lab alert nobody has looked at reaches the phone the same way.** The lab's
own rules fire and page nobody, and the audit of `alexander` on 2026-11-13
found one firing for four and a half days unseen. The same collector asks
`lab-prometheus` one fixed query through `alexander`'s agent: is a warning or
critical lab alert firing now that was firing six hours ago. Only the 0 or 1
crosses, as `homelab_guest_lab_alerts_unattended`, and `LabAlertsUnattended`
**warns** on 1, so `default` carries it. Which alert it is stays in the lab:
open the lab's Grafana from Hicks
([ADR-0151](adr/0151-let-whether-a-lab-alert-has-gone-unattended-cross.md)).

### Routing

Four receivers, **four separate destinations** (see
`alertmanager/alertmanager.yaml`). Three of them were names for one webhook URL
until [#66](https://github.com/Gerrrt/HomeLab/issues/66), which meant `urgent`
and `default` differed only in how often they repeated — a UPS on battery and a
slow scrape landed in the same place. The routing tree decides which alert is
urgent; only a distinct destination makes that difference audible, because
per-topic sound and do-not-disturb settings live on the receiving end.

The table below is the alert routing, and covers three of the four. The fourth,
`heartbeat`, carries no alerts at all — it is the dead man's switch, and it is
described in [its own section](#the-dead-mans-switch) below.

| Matches | Receiver | First notification | Repeats |
| --- | --- | --- | --- |
| `critical` + `category=power` | `urgent` | immediately | 30m |
| `critical` + `category=security` | `security` | immediately | 1h |
| `warning` + `category=security` | `security` | 30s | 4h |
| `critical` (anything else) | `urgent` | 10s | 4h |
| `warning` (anything else) | `default` | 30s | 12h |
| `info` | `null` | never | — |

Security has its own destination at both severities because many rules carry
`category: security` (fifty-three on 2026-12-21) — SSH brute force, a terminal segment reaching the internal
network, IoT lateral movement, priority-1 Suricata, Suricata not running — and routed on `severity`
alone, the warning-severity half of that list arrived in the default channel on
a 12-hour repeat, indistinguishable from a disk filling up. `category=power`
was the precedent.

**First match wins and none of these rows sets `continue` (the tree's one
`continue: true` is the heartbeat's `Watchdog` route, above them), so the
order of those rows is the design.** A category route moved below the bare `severity` rows silently
stops matching, and `amtool check-config` still reports SUCCESS — that mutation
was tried. `scripts/validate.sh` and CI therefore assert the table itself with
`amtool config routes test --verify.receivers`, one assertion per row.

**Where the three real channels deliver** changed on
[#136](https://github.com/Gerrrt/HomeLab/issues/136). They now go to the
sensitive tier's own ntfy on `trinity`, deny-all, with Alertmanager publishing
by bearer token and verifying the leaf against the tier's root. `urgent` and
`security` also keep a second webhook to their ntfy.sh topic, because a phone
off the home network cannot reach the tier. Alertmanager counts each delivery
separately, so either half can fail without taking the other with it. If the
in-house ntfy is the thing that has failed, the page still goes out:
`EndpointUnreachable` (from the `http_2xx_tier_ca` probe of
`ntfy.matrix.elysium`) and `AlertmanagerNotificationsFailing` are both
critical, so both reach `urgent` and its ntfy.sh copy. That holds while
`trinity`, and the AdGuard on it, is down too: Alertmanager falls back to
public resolvers when `morpheus` cannot answer
([ADR-0130](adr/0130-give-alertmanager-its-own-dns-fallback.md)), so the
ntfy.sh copy and the heartbeat still resolve. The runbook has the
table and the cutover:
[`verify-the-alert-path.md`](runbooks/verify-the-alert-path.md#where-the-real-alerts-go).

Inhibit rules stop cascades: a down host suppresses its own disk warnings, a
dead `snmp-exporter` suppresses the "every device is unreachable" storm that
would otherwise follow, and a certificate inside seven days of expiry suppresses
its own thirty-day warning rather than resolving it — a "resolved" for a
certificate three days from expiry would be a lie.

### Silences

A silence is how monitoring gets switched off, and the record of the act
lives in the system being switched off
([ADR-0012](adr/0012-publish-only-ports-with-an-off-host-consumer.md)).
Nothing read that record until [#575](https://github.com/Gerrrt/HomeLab/issues/575): both silences
active on 2026-09-20 had been found by a person reading the list during a
triage pass, one stood over an issue closed by accident, and the other had no
issue behind it until that day — the third time that shape had been found by
hand ([#76](https://github.com/Gerrrt/HomeLab/issues/76), [#531](https://github.com/Gerrrt/HomeLab/issues/531),
[#572](https://github.com/Gerrrt/HomeLab/issues/572)). Three times is a pattern, and the answer to a
pattern is to watch the control, not to remember harder.

**The convention.** A silence's comment begins with the number of the open
issue that owns its expiry — `#531 …` — and the expiry is a date written on
that issue. The issue is where the work that ends the silence is tracked; the
comment is where a person, or a program, looking at the silence finds it.
Whatever else the comment says comes after the number, and `createdBy` is
free text. A silence is deleted when the work is done, not left to lapse
([`runbooks/records/fit-the-ups-battery.md`](runbooks/records/fit-the-ups-battery.md) §3):
one left standing over a freshly fitted part suppresses precisely the thing
you most want to hear about, and both battery runbooks record deleting late as
their one regret.

**What watches it.** The `silence-state` job runs `scripts/collect_silences.py`
every fifteen minutes on the monitoring host — the one host that can reach
Alertmanager, which binds to loopback — and writes two gauges per active or
pending silence:

| Series | Value |
| --- | --- |
| `homelab_silence_expires_timestamp_seconds{alert, issue, id}` | when it ends |
| `homelab_silence_starts_timestamp_seconds{alert, issue, id}` | when it began, or will |

`alert` is the silence's `alertname` matcher, verbatim. It is named `alert`
because Prometheus writes `alertname` on every alert it raises, so a series
label of that name would be overwritten in the notification by the rule's own.
`issue` is the number from the comment, present only when the comment begins
with one — a parser that took the first `#NNN` anywhere would have credited
both 2026-09-20 silences to closed issues cited in their prose and hidden the
finding. `id` is the UUID, the handle every runbook here deletes by. A label
with nothing to say is omitted rather than written empty, which is what
Prometheus stores either way.

Two rules in `prometheus/rules/stack.rules.yaml` read them. `SilenceWithoutIssue`
fires within minutes on a silence whose comment names no owner: a silence
nobody owns is the finding. `SilenceExpiresSoon` gives a week's notice, and
only to a silence that has already stood a week — the silence this repository
recommends is a five-hour one
([`runbooks/records/fit-the-saruman-ssds.md`](runbooks/records/fit-the-saruman-ssds.md) §1),
and a warning that fires the moment you create one is a warning you learn to
ignore. A thirty-day silence warns on day 23, a fourteen-day one on day 7, a
short one never. Both are warnings and route to `default`. The collector
stopping is `ScheduledJobStale`'s to report, like every other job in
[`runbooks/schedule-maintenance.md`](runbooks/schedule-maintenance.md).

**An expired silence stays visible without a second window.** Alertmanager
keeps one for five days after it ends, and `endsAt` is the difference between
deleted and lapsed — the moment of deletion, or the mark. Prometheus keeps the
series' history for thirty days, so
`last_over_time(homelab_silence_expires_timestamp_seconds[7d])` matches a page
that has returned to the silence that ended. The collector emits only live
silences for that reason: emitting expired ones would add nothing the history
does not hold, and would make the expiry rule count backwards from every
lapsed silence.

To list them from the monitoring host:

```bash
curl -sS http://localhost:9093/api/v2/silences |
  python3 -c 'import json,sys; [print(s["id"], s["status"]["state"], s["endsAt"], s["comment"][:60]) for s in json.load(sys.stdin)]'
```

### The dead man's switch

`AlertmanagerNotificationsFailing` catches delivery *errors*. It cannot catch a
webhook URL that is well-formed, reachable, and pointed at nothing — a 200 into a
deleted ntfy topic is a successful notification by every measure Alertmanager
has. That is not hypothetical: the webhook was the `ntfy.example.invalid`
placeholder for the entire life of the stack and nothing noticed, because the
only symptom is that alerts stop arriving, which is also what a healthy week
looks like ([#67](https://github.com/Gerrrt/HomeLab/issues/67)).

`prometheus/rules/watchdog.rules.yaml` holds one rule, `Watchdog`, whose
expression is `vector(1)`. It fires unconditionally and forever. **Its firing
carries no information; its absence is the entire signal.** One `continue: true`
— the only one in the tree — sends it to two places:

| Route | Destination | Cadence | Catches |
| --- | --- | --- | --- |
| `heartbeat` | external cron-monitor ping | 5m | Prometheus stopped evaluating, Alertmanager died, no outbound network |
| `default` | the real alert channel | 24h | the alert channel itself is a 200 into nothing |

Neither half substitutes for the other. The heartbeat proves delivery to a
*different* URL than real alerts use, so it cannot see a deleted topic; the daily
notification travels the identical URL your warnings travel, but nothing
machine-checks its absence.

**The Loki ruler has its own Watchdog, and Prometheus watches it**
([#837](https://github.com/Gerrrt/HomeLab/issues/837)). Every security alert is
evaluated by Loki's ruler, not Prometheus, and the table above proves only
Prometheus's path. `loki/rules/watchdog.rules.yaml` holds `LokiRulerWatchdog`,
also `vector(1)` and firing forever. Alertmanager routes it to `null`, because
its delivery is not the point: its *sending* is. The ruler re-sends a firing
alert every minute, so `loki_prometheus_notifications_sent_total` climbs while
the ruler is evaluating and has an Alertmanager to reach. Three Prometheus
rules read the ruler from there:

| Rule | Fires when |
| --- | --- |
| `LokiRuleEvaluationFailures` | a rule group fails to evaluate (warning) |
| `LokiRulerNotificationsFailing` | sends error or are dropped (critical) |
| `LokiRulerSilent` | nothing is sent for a 15-minute window, held for 5 more, so it pages at about 20 minutes; or the counter is absent (critical) |

Those are Prometheus rules, so the heartbeat above already proves the path
that would report them. One external check covers both evaluators.

**Why not a second external heartbeat for the ruler.** It was the first
design in #837. It would prove the ruler's path without depending on
Prometheus scraping Loki, but it needs a second check at the external service
and a second secret URL. As built, a dead Loki or a failed scrape is still
reported, by `InstanceDown` for the `loki` job and by `LokiRulerSilent`'s
`absent()`. So the only case a dedicated heartbeat would add is Prometheus
and the ruler failing at the same moment, and the Prometheus heartbeat already
pages for that. If that trade is ever wrong, the change is a `continue: true`
route from `LokiRulerWatchdog` to a second heartbeat receiver.

**The heartbeat half became a dead man's switch on 2026-09-09.** Until then all
four receivers pointed at `ntfy.sh`, the heartbeat included, and ntfy is a push
service: it delivers what it is sent and has no notion of an expected interval,
so it cannot notice a ping that never arrived — and absence is the entire
signal. The pings were being delivered to a topic nobody was waiting on
([#359](https://github.com/Gerrrt/HomeLab/issues/359)), and they were also
spending almost all of ntfy.sh's free daily budget, so real alerts were refused
at the end of every day ([#407](https://github.com/Gerrrt/HomeLab/issues/407)).
The heartbeat now pings a healthchecks.io check, period 5m and grace 15m, which
emails when a ping does not arrive; the three real channels stay on ntfy and
have the budget to themselves. (Since #136 only two of them use ntfy.sh at all,
as the off-network copy of what the in-house ntfy receives; see *Routing*.)

So now, if Prometheus stops evaluating, Alertmanager dies, or this host loses
outbound network, something external notices — in principle. That is the
failure [#214](https://github.com/Gerrrt/HomeLab/issues/214) lived through from
the other direction, and the heartbeat is cited as the answer to it in #214's
own resolution. It is armed and proven: on 2026-09-09 Alertmanager was stopped
for 18 minutes, the check went red and emailed, and the first ping after the
restart landed within two minutes; the daily route was confirmed the same
sitting ([#288](https://github.com/Gerrrt/HomeLab/issues/288), times in the
runbook).

`check_alert_channels.py --live` reports the destination on every deploy,
classifying the heartbeat's host as a watcher or a push service. A push service
is a **warning rather than a failure** on purpose: it cannot be fixed from this
repository — it needs an account on a watcher service and a decision about where
its notification goes — and a deploy-time check that is permanently red for a
known reason stops being read, which this repository has already written down
about `.gitleaksignore`. It read `ntfy.sh` and warned from 2026-09-07 to
2026-09-09; it reads `hc-ping.com` and passes since. That was the four steps in
[`runbooks/verify-the-alert-path.md`](runbooks/verify-the-alert-path.md), and
[#288](https://github.com/Gerrrt/HomeLab/issues/288)'s drill is runnable now.

The watcher lives off this host by necessity — a watcher here fails at the same
moment as the thing it is watching. Setting it up, the coupling between
`repeat_interval` and the external check's period and grace, and how to read
which half went quiet are in
[`runbooks/verify-the-alert-path.md`](runbooks/verify-the-alert-path.md).

This is the same reasoning `loki/rules/security.rules.yaml` already applies to
the firewall with `FirewallLogsStopped`, and the reason `SuricataLogsStopped`
waits nine hours where the firewall's rule waits thirty minutes: absence of
alerts is indistinguishable from absence of the service for an hour at a time,
so the fast answer is a heartbeat — which `prometheus/rules/ids.rules.yaml`
reads from the firewall's process table — and the log rule is the slow one. The
notification path was the one place that argument had not been turned on
itself.

### Scheduled jobs

The same inversion, applied to maintenance. `make backup`,
`make backup-firewall`, `make snmp-verify` and `make secrets-verify-backup` were
all commands someone had to remember, and nothing ran any of them
([#77](https://github.com/Gerrrt/HomeLab/issues/77)). A job that fails is loud;
a job that stops being run is silent, and silence is also what a healthy week
looks like.

Three of those four are now systemd timers on the monitoring host, beside many
more jobs since (the full schedule is in
[`runbooks/schedule-maintenance.md`](runbooks/schedule-maintenance.md));
`secrets-verify-backup` stays a human proof, below. Every run — timer or
human — goes through `scripts/run-scheduled.sh`, which records four gauges into
a textfile the node exporter already scrapes:

| Metric | Says |
| --- | --- |
| `homelab_job_last_success_timestamp_seconds` | when this job last exited 0. A failed run carries the previous value forward rather than clobbering it |
| `homelab_job_last_run_timestamp_seconds` | when it last finished, whatever the outcome |
| `homelab_job_last_exit_code` | 0, or 75 for "never started, another job held the lock" |
| `homelab_job_duration_seconds` | how long it took |

The threshold each job is held to is a *fifth* series,
`homelab_job_max_age_seconds`, written by `scripts/install-timers.sh` from the
same table that decides the cadence. That is what lets the rules in
`prometheus/rules/backup.rules.yaml` cover every job without naming any of them
— the ones that do name one concern the human proofs, such as
`verify-ca-key-backup`, below — and what makes `make check-timers` able to assert that a threshold is
at least twice its timer's real period.

Two things are deliberate and easy to undo by accident:

- **The label is `homelab_job`, not `job`.** `config.alloy`'s
  `discovery.relabel "metrics"` sets `job` on every target from that exporter,
  and scrapes default to `honor_labels: false` — so a `job` label in the file
  would arrive as `exported_job` and every rule would match nothing while still
  showing as loaded and healthy. `backup.test.yaml` has a case that pins this.
- **The staleness rules compare against a stored timestamp rather than using a
  long `for:`.** A long `for` measures continuous pending time in Prometheus's
  own memory, and one of the jobs being measured is the one that stops
  Prometheus. `UpsBatteryUnproven` records the same reasoning.

**What this does not prove.** Every one of these jobs runs on the machine it is
checking, with the key that is on that machine, against the disk that is in it.
`verify-backups` proves an archive still decrypts; it says nothing about a dead
disk or a fire. The jobs that prove anything beyond this shelf are the ones
that cannot be automated, because each needs a human to mount removable media:
`secrets-verify-backup` for the key, optional and with no deadline since
[ADR-0120](adr/0120-drop-the-age-key-proof-deadline.md), and since
[ADR-0048](adr/0048-carry-the-estates-backup-sets-with-the-second-recipient.md) `backup-offsite`
for the sets themselves, which carries the newest of each kind onto the
offsite drive and hashes it there ([ADR-0132](adr/0132-carry-the-offsite-copy-on-the-spare-drive.md)). `OffsiteCopyStale` nags at
ninety days instead. `trinity` has no such job: its household copy and
`HouseholdCopyStale` went with
[ADR-0122](adr/0122-drop-the-household-copy.md). Four outputs leave: `backup-firewall` copies each export
to `oracle` and fails if it cannot, so its failure alert doubles as "the config
has stopped leaving this host"; `backup-switch` does the same with `neo`'s
export; since
[#535](https://github.com/Gerrrt/HomeLab/issues/535) `backup-volumes` does the
same with each weekly set; and since
[#484](https://github.com/Gerrrt/HomeLab/issues/484) `backup-nas`, the media
tier's state off `smaug`, copies its set the same way. Four jobs first *fetch*
from another host: `backup-firewall`, `backup-switch` and `backup-nas`, and
`backup-wiki`, which runs the other way and pulls the wiki's `pg_dump` off
`oracle` to here. `verify-backups` hashes the far side of both
set directories every morning. No rule names any of them; the generic
pair carries them all.

Installing, tuning and troubleshooting all of it:
[`runbooks/schedule-maintenance.md`](runbooks/schedule-maintenance.md).

## Adding a monitored device

See [`runbooks/add-monitored-device.md`](runbooks/add-monitored-device.md). In
short:

- **A Linux host:** run Alloy with `LOKI_URL` and
  `PROMETHEUS_REMOTE_WRITE_URL` pointed at `https://10.0.99.20`, and
  `INGEST_CA_FILE` at the estate CA; `deploy-agent.sh` sets all three. The
  monitoring host needs the host's token, and its two ports on the ingest
  relay, added (the runbook).
- **A Linux host that may not push:** a firewall pass first, then
  `node_exporter` in that host's own compose stack, then a target in
  `prometheus/targets/node.yaml` with `instance` set to the hostname. The
  direction reverses when the segment demands it, and the tool reverses with
  it — `smaug` and `heimdall` are the two today, `heimdall`'s exporter
  installed as a package by its runbook rather than in a compose stack.
- **An SNMP device:** append a target to
  `prometheus/targets/snmp.yaml` and a module plus auth to
  `snmp-exporter/generator.yaml`. file_sd picks the target up within five
  minutes without a restart.

## Cardinality

The stack is small, but two things will bite if ignored:

- **The `ilo` SNMP module exposes ~1,300 metrics.** The HP Insight tree is
  enormous. It is scraped once a minute from one device, which is fine — but do
  not add a second module that broad without trimming the OID list in
  `generator.yaml`. All four modules together are ~1,500 metrics per scrape
  cycle.
- **Loki labels must stay low-cardinality.** `host`, `level`, `log_type`,
  `service_name` and `unit` are bounded. Never promote a request ID, IP address
  or timestamp to a label; use `|=` line filters instead. A MAC address is the
  same class of mistake, which is why the ADR-0019 rules extract `mac` with a
  query-time `| regexp` and it exists nowhere in the index.

`module` and `auth` are deliberately dropped by `labeldrop` in `prometheus.yaml`
after being converted to query parameters, so they never become metric labels.

## Operating

```bash
make up                    # render secrets, start everything
make ps                    # container status
make logs SERVICE=grafana  # tail one service
make reload                # reload Prometheus, Alertmanager, exporters; restart Alloy, relay, proxy, HA
make validate              # the local validation suite: CI's checks, less those that need its runners
make backup                # quiesce, archive, encrypt and verify the data volumes
make restore ARGS=--list   # the backup sets that exist
make down                  # stop, keep data
make nuke                  # stop, destroy data (prompts) — recoverable, see
                           #   docs/runbooks/restore-the-stack.md
```

Prometheus and Alertmanager are started with lifecycle endpoints enabled, so
rule and route changes apply via `make reload` without dropping the TSDB head
block. snmp-exporter serves `POST /-/reload` unconditionally, with no lifecycle
flag to enable.

`make up` runs that same reload as its last step. It has to: `docker compose up
-d` keys off the service definition, not the contents of the files it mounts,
so without the reload a re-rendered config would sit on disk while the
container served the copy it parsed at startup.
