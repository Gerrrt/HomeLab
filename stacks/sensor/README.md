# Sensor stack

[![host: fenrir](https://img.shields.io/badge/host-fenrir-30363d?style=plastic)](../../docs/network.md#imaginationlan--vlan-30--lab)
[![VLAN 30: ImaginationLAN](https://img.shields.io/badge/VLAN%2030-ImaginationLAN-2ea043?style=plastic)](../../docs/network.md#imaginationlan--vlan-30--lab)
![status: live](https://img.shields.io/badge/status-live-2ea043?style=plastic)
[![Zeek](https://img.shields.io/badge/Zeek-0a4d84?style=plastic)](https://zeek.org)
[![Alloy](https://img.shields.io/badge/Alloy-F46800?style=plastic&logo=grafana&logoColor=white)](https://grafana.com/oss/alloy-opentelemetry-collector/)
[![Docker Compose](https://img.shields.io/badge/Docker%20Compose-2496ED?style=plastic&logo=docker&logoColor=white)](https://docs.docker.com/compose/)

Zeek on a mirror of `Saruman`'s lab bridge, and the Alloy that carries its logs
to the lab's Loki. It runs on `fenrir` (`10.0.30.90`, ImaginationLAN / VLAN 30),
a guest on `Saruman`. **Built 2026-09-30** by
[`build-the-sensor-guest.md`], and proved by rebooting `Saruman` with the
mirror's timer disabled; this directory is the stack it deploys.
[ADR-0068] is the decision: why the mirror is `tc` and not Open vSwitch, why a
guest of its own, and what the hypervisor's gauge does and does not prove.

```bash
make secrets-init STACK=sensor     # on fenrir, once: its own age key and rule
make secrets-edit STACK=sensor     # INGEST_TOKEN, copied from the lab's INGEST_TOKEN_FENRIR
make up STACK=sensor
```

Since [#834] it **is** `make up STACK=sensor`. The stack has one secret, its
token for the lab's ingest proxy, and `make up` renders it from
`secrets/sensor.sops.yaml` ([`docs/security.md`] § Secrets). Before that it had
none and was brought up with plain `docker compose`.

| Service | Image | Port | Purpose |
| --- | --- | --- | --- |
| `zeek` | `zeek/zeek` | — (host network, capture only) | Protocol logs from the mirror on `ens19`: conn, dns, ssl, x509, smb, kerberos, ntlm, files and the rest, as JSON, rotated hourly |
| `alloy` | `grafana/alloy` | 12345 (localhost) | This guest's collector. It tails Zeek's current logs into the lab's Loki as `job="zeek"`, one stream per `log_type` |
| `docker-socket-proxy` | `tecnativa/docker-socket-proxy` | *internal* | Holds the Docker socket so Alloy does not: GET-only, the estate's allowlist ([#836](https://github.com/Gerrrt/HomeLab/issues/836)) |

## What it sees

Every frame on `vmbr0`, once. That includes the domain's east-west traffic:
LLMNR, NBT-NS, SMB, Kerberos, LDAP and ARP between the six guests. That traffic
crosses no router, so Suricata on `morpheus` never sees it. It excludes
`fenrir`'s own traffic, which is filtered out by BPF.

## JA4+ fingerprints

`zeek/ja4/` is FoxIO's
[`ja4-zeek-scripts`](https://github.com/FoxIO-LLC/ja4-zeek-scripts), vendored
unmodified at the commit in `zeek/ja4/VENDORED`, mounted read-only and loaded
by `local.zeek` ([ADR-0069], #776). No image is built. It adds these fields:

| Method | Where | Fingerprints |
| --- | --- | --- |
| `ja4`, `ja4s` | `ssl.log` | TLS client hello and server hello |
| `ja4h` | `http.log` | HTTP client |
| `ja4t`, `ja4ts`, `ja4l`, `ja4ls`, `ja4l_delta`, `ja4ls_delta` | `conn.log` | TCP client and server, latency, and latency deltas |
| JA4SSH | `ja4ssh.log` | SSH sessions |
| JA4D | `ja4d.log` | DHCP clients |

Methods are switched in the vendored `config.zeek` at load time, which is
FoxIO's default: all but JA4X.

**Not MIT.** JA4 is BSD 3-Clause. The rest of JA4+ is the FoxIO License 1.1,
which is fine for this non-commercial use and not for monetisation.
`zeek/ja4/NOTICE` is the statement of what covers what.

**What the scripts cost was never measured, and now cannot be.** ADR-0069
promised a comparison of `capture_loss.log`'s `percent_lost` and
`stats.log`'s `pkts_dropped` across the week before and the week after
JA4 went live on 2026-10-04. It was never made, and the logs it needed are
gone: `fenrir`'s archive, `/srv/sensor-data/zeek/archive`, now begins on
2026-12-07 (read 2026-12-22), so nothing from 2026-10-04 to 2026-10-11
survives.

**To update it**, re-vendor at a full commit SHA and review the diff, which is
upstream's change and nothing else:

```bash
scripts/vendor-ja4.sh <40-char commit sha>
```

```bash
scripts/vendor-ja4.sh --check    # is what's vendored still that commit, byte for byte?
```

Do not edit those files by hand. The EditorConfig checker excludes the
directory so that they can stay byte-identical to upstream.

**What proves it still works.** `--parse-only` proves the scripts load, not
that they write anything. `scripts/test_zeek_replay.py` builds a TLS client
connection from a lab address, replays it through the pinned image with
`local.zeek` and this package, and checks that `ssl.log`'s `ja4` equals the
JA4 the script computes from the same ClientHello, independently of Zeek. It
also checks that `conn.log` marks the client `local_orig`. Those two fields,
read from JSON logs, are all the replay proves: the table's other JA4+ fields
and `local.zeek`'s other loads are proven to load, not to write. A second replay
with an empty package must fail that check. CI runs it on every pull request,
so a Zeek bump or a re-vendor that changes the output fails before it reaches
`fenrir` ([ADR-0155](../../docs/adr/0155-prove-detections-by-replay.md)):

```bash
make test-zeek-replay
```

## What its memory limits rest on

Zeek's `VmHWM`, read on `fenrir`, was 286 MiB (103 anonymous, the rest the
mapped binary and scripts) over the 25 hours after the reboot of 2026-11-17. The
audit of 2026-11-13 read 144. No attack exercise ran in either, so the 2 GiB
limit is about 7x. Alloy peaked at 297 MiB, median 286, over the 12 days to
2026-11-18; over the 6.2 days to 2026-10-07 it read 293 and 280.

## What says it stopped

Not anything in this stack, and not the lab's Loki, whose ruler only
records and sends no alerts (ADR-0020, ADR-0245). Three rules elsewhere, each proving a different thing:

- **`ZeekMirrorInactive`**, on the estate, pages when
  `homelab_zeek_mirror_active` on the hypervisor reads 0. It reads 1 only
  while VM 190 runs, every port of `vmbr0` mirrors to `tap190i1`, and packets
  arrive. **That proves the mirror, not Zeek.**
- **`GuestServiceUnhealthy`**, on the estate, pages when the `sensor-zeek`
  container on `fenrir` is not `running healthy`, read on `Saruman` by
  `scripts/collect-guest-service-state.sh` ([ADR-0088](../../docs/adr/0088-let-a-named-lab-services-health-cross-read-through-the-guest-agent.md)). Zeek's healthcheck is
  `stats.log` freshness, so this sees a crashed or stalled Zeek in a running
  guest.
- **`ZeekConnLogStopped`**, in the lab's Prometheus
  ([`soc.rules.yaml`](../lab/prometheus/rules/soc.rules.yaml)), fires when
  this stack's Alloy has read nothing from `conn.log` for 45 minutes, or
  stops pushing. It keys on the tailer's component name,
  `loki.source.file "zeek"`, and the path `/zeek/logs/conn.log`, so a rename
  in [`zeek.alloy`](alloy/zeek.alloy) or the mount must be mirrored in the
  rule. Like every lab rule it pages nobody by name.

## Queries

In the lab's Grafana, against its Loki:

```logql
{job="zeek", log_type="conn"} | json | id_resp_p = "445"
{job="zeek", log_type="ssl"} | json | validation_status != "ok"
{job="zeek", log_type="kerberos"} | json | request_type = "TGS"
{job="zeek", log_type="ssl"} | json | ja4 != "" | line_format "{{.ja4}} {{.server_name}}"
```

[ADR-0068]: ../../docs/adr/0068-mirror-the-lab-bridge-to-zeek-with-tc-not-open-vswitch.md
[ADR-0069]: ../../docs/adr/0069-vendor-the-ja4-scripts-into-the-sensor-stack-rather-than-build-an-image.md
[`build-the-sensor-guest.md`]: ../../docs/runbooks/build-the-sensor-guest.md
[`docs/security.md`]: ../../docs/security.md
[#834]: https://github.com/Gerrrt/HomeLab/issues/834
