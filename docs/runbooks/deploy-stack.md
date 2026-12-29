# Runbook: Deploy the observability stack

**Target:** `prometheus` (10.0.99.20), VLAN 99
**Time:** ~10 minutes on a clean host

## Prerequisites

```bash
docker --version          # 24+ with the compose plugin
sops --version            # https://github.com/getsops/sops/releases
age --version             # https://github.com/FiloSottile/age/releases
openssl version           # issues the lab CA and Grafana's leaf
```

## First deployment

```bash
git clone <repo> HomeLab && cd HomeLab

make secrets-init     # generates an age keypair, creates the encrypted file
make secrets-edit     # replace every change-me value

# TLS. Grafana serves https from this leaf and Prometheus verifies it with the
# CA — see generate-certificates.md. All of them are required before the stack
# starts: the ingest proxy's is on 9090 and 3100 (#764), the syslog listener's
# and the firewall's client certificate are ship-firewall-logs.md §1's, and the
# tier CA is build-the-tier-ca.md's, whose root Alertmanager, blackbox-exporter
# and the probe mount.
make certs ARGS=--ca
make certs ARGS="--host grafana.matrix.elysium --ip 10.0.99.20 --dns grafana"
make certs ARGS="--host speedtest.matrix.elysium --ip 10.0.99.20 --dns speedtest-tracker"
make certs ARGS="--host prometheus.matrix.elysium --ip 10.0.99.20 --dns caddy"
make certs ARGS="--host syslog.matrix.elysium --ip 10.0.99.20"
make certs ARGS="--host morpheus.matrix.elysium --ip 10.0.99.1 --client"
make tier-ca ARGS=--mint

make validate         # confirm the configs are sound before starting anything
make up
```

`make up` renders the decrypted config and starts the twelve services outside a profile. Give it a
minute — Grafana waits on Prometheus reporting healthy and on Loki having started.

It then asserts on its own result: every service that declares a healthcheck
must reach `healthy`, and `make up` fails naming the service and the probe's
own output if one does not. That last part is the point — the failure it exists
for is a healthcheck pointed at an endpoint that answers 404, which reports a
permanent fault on a service that is working perfectly and looks in `make ps`
exactly like something that has always been that way
([#205](https://github.com/Gerrrt/HomeLab/issues/205)). The wait is bounded per
service by that service's own `start_period`, `retries`, `interval` and
`timeout`, so a slow start is not a failure and a broken probe does not hang
the deploy.

Loki declares no healthcheck — its image has no shell or client to run one
with — so the check cannot speak for it and says so by name rather than passing
over it. Alloy's healthcheck asks `/-/ready` through bash
([#845](https://github.com/Gerrrt/HomeLab/issues/845)).

`certificates/` is gitignored, so a clean clone has neither the CA nor the leaf
and the `certs` steps above are not optional. Skipping them used to produce a
stack that started and then failed obscurely: Docker creates a *directory* when
a bind-mount source is missing, so Grafana got directories where its cert and
key belong and Prometheus got one where its `ca_file` belongs. `make render`
now refuses to run in that state and names the step that was missed
([#69](https://github.com/Gerrrt/HomeLab/issues/69)).

### speedtest-tracker's first boot

`SPEEDTEST_APP_KEY` must be in the secrets before `make render`; its shape is
not one `make gen-secret` produces, so set it directly — the value never
reaches the terminal:

```bash
sops set secrets/observability.sops.yaml '["SPEEDTEST_APP_KEY"]' "\"base64:$(openssl rand -base64 32)\""
```

The tracker boots with a default login and with its Prometheus endpoint
switched off, and both live in its database, not in compose. Until the
second is done `/prometheus` is a 404 and `SpeedtestTrackerDown` fires
after 15 minutes (#914):

1. Open `https://speedtest.matrix.elysium:8443`, sign in with the default
   account the [upstream docs](https://docs.speedtest-tracker.dev/security/authentication#default-user-account)
   name, and change its email and password at once. The UI is published on
   `BIND_ADDR`; this login is all that stands in front of it.
2. **Settings → Data integration → Prometheus**: enable it. Leave the allowed
   IPs empty — Prometheus reaches it on the compose network, from an address
   that changes with the network.
3. Confirm the scrape: `curl -s localhost:9090/api/v1/query?query=up%7Bjob%3D%22speedtest-tracker%22%7D`
   reads `1`, and after the next :00 or :30, `speedtest_tracker_download_bits`
   has a value.

> **Back up `~/.config/sops/age/keys.txt` off this machine now.** Without it the
> encrypted secrets in the repository cannot be decrypted by anything, including
> you.

## Verify

```bash
make ps                                     # all twelve services up, healthy where they have a check
curl -s localhost:9090/-/healthy            # Prometheus
curl -s localhost:3100/ready                # Loki
curl -s localhost:9093/-/healthy            # Alertmanager
curl -sk https://10.0.99.20:3000/api/health # Grafana (-k: lab CA), on BIND_ADDR
```

The first three `curl`s pass wherever those services are bound, so confirm the binds
themselves are what `docs/architecture.md` claims (#70):

```bash
ss -ltn | grep -E ':(9093|12345)'        # 127.0.0.1 — Alertmanager and Alloy
ss -ltn | grep -E ':(9090|3100)'         # 127.0.0.1, and the ingest proxy on 10.0.99.20
ss -ltn | grep -E ':(3000|8443) '        # BIND_ADDR — 10.0.99.20, not 0.0.0.0
ss -ltn | grep -E ':6514 '              # INGEST_BIND_ADDR — 10.0.99.20, not 0.0.0.0: syslog over TLS (#1049)
ss -lun | grep -E ':(1514|514) '        # nothing: the UDP syslog listener was removed (#1049)
```

Confirm the per-container limits applied too. A limit that silently failed to
take is the thing they exist to defend against, and nothing in the stack would
report it (#71):

```bash
for c in prometheus alertmanager loki ingest-proxy ingest-relay snmp-exporter blackbox-exporter \
         opencanary speedtest-tracker grafana docker-socket-proxy alloy; do
  docker inspect "$c" --format '{{.Name}} init={{.HostConfig.Init}} pids={{.HostConfig.PidsLimit}}'
done
```

Every service should read `init=true` except `speedtest-tracker`, whose image
brings its own init and sets `init: false`, and `pids=512` except `alloy`, which
is `1024`. That reads back what Docker was *asked* for, so confirm the kernel
agrees — a stale cgroup directory will happily show you the old ceiling:

```bash
p=$(docker inspect -f '{{.State.Pid}}' prometheus)
cat "/sys/fs/cgroup$(cut -d: -f3 /proc/$p/cgroup | head -1)/pids.max"    # 512
```

`init=false` on grafana means the zombie leak is back:

```bash
docker exec grafana sh -c 'ls -d /proc/[0-9]* | wc -l'
```

which should be single digits and stay there, not climb by two every 30 seconds.

Confirm the size ceiling is armed, too. `PrometheusSizeRetentionActive` only
fires once the ceiling *bites*, so if the flag were ever dropped this would
silently read `0` and the rule would stay quiet forever — the #63 shape:

```bash
curl -s 'http://localhost:9090/api/v1/query?query=prometheus_tsdb_retention_limit_bytes'
```

`12884901888` is 12 GiB. `0` means there is no size bound in force.

Then in the UI:

1. **Prometheus → Status → Targets.** Every job `UP`. The four `snmp` targets
   take up to 45 seconds on their first scrape.
2. **Prometheus → Status → Rules.** Every rule loaded, none in error. The
   page lists 230: the 213 alert rules this repository counts everywhere
   else, plus the seventeen recording rules:
   `homelab_suricata_expected_interface`,
   `homelab_battery_runtime_seconds`, the two directions each of
   `homelab_wan_bits_per_second` and `homelab_wan_capacity_bits_per_second`,
   the controls catalogue's six (`controls.rules.yaml`, ADR-0154 and ADR-0180), and the
   household SLOs' five (`slo.rules.yaml`, ADR-0162). The page's number is always the
   alert-rule count plus the recording rules.
3. **Grafana → Dashboards → HomeLab.** Eight dashboards, populated.
4. **Grafana → Explore → Loki**, run `{host=~".+"}`. Logs should be arriving.
5. Confirm level normalisation is working — this has been silently broken
   twice:

   ```logql
   sum by (level) (count_over_time({host=~".+"}[1h]))
   ```

   At most five series, every name one of `critical`, `error`, `warning`,
   `info`, `debug`. Only `info` means the regex is not matching. A sixth name
   means a path is reaching Loki without being normalised.

   Then confirm nothing escaped labelling entirely — these two must return the
   same number:

   ```logql
   sum(count_over_time({host=~".+"}[1h]))
   sum(count_over_time({host=~".+", level=~".+"}[1h]))
   ```

   A gap is a source that bypasses all three normalising mechanisms; container
   logs did exactly that until #83. See `docs/observability.md`.

## Put the maintenance jobs on a timer

A deployed stack that nothing backs up is one disk away from being a git
repository and nothing else. This step is not optional, and until it is done
`ScheduledJobNeverRan` is what says so.

```bash
make install-timers
```

Then confirm:

```bash
systemctl list-timers 'homelab-*'
```

Full detail, including the one job that has no timer and never will, is in
[`schedule-maintenance.md`](schedule-maintenance.md).

One of those timers deploys this host. `converge` runs hourly, fetches `main`,
verifies its signature and runs `make up` — so after this runbook, the section
below stops being something anybody has to do. It needs one setup step of its
own, a single GPG import:
[`converge-the-host.md`](converge-the-host.md).

## Updating

**Normally you do not.** A merged pull request reaches this host on its own
([ADR-0021](../adr/0021-converge-on-a-timer-instead-of-deploying-over-ssh.md)):
a docs-only one within the hour, and one that changes anything a deploy runs
once its four-hour hold has passed
([`converge-the-host.md`](converge-the-host.md#when-code-is-held)).
What follows is how to deploy something *now* rather than waiting, and what the
timer is doing on your behalf.

**Unless the host is in report-only mode**, in which case none of that is true
and every merge needs one of the commands below —
[`converge-the-host.md`](converge-the-host.md) §Start in report-only mode says
how to tell, and why a merge in that mode looks like it landed when it has not.
That is the mode the agent was rolled out in.

```bash
make converge    # fetch main, verify it, fast-forward, make up — the timer's job, now
```

That run waits out the hold as the timer does. To deploy held code now, read
what is waiting and then release it, which also converges:

```bash
make converge-release
```

Or by hand, which is the escape hatch when the change is not on `main` yet:

```bash
git pull
make validate
make up          # recreates changed services, then reloads config on the rest
```

Note that a hand-deploy of something uncommitted leaves the tree dirty, which
**stops convergence** until it is committed or discarded — deliberately, because
the alternative is the timer destroying your edit at :25. `DeployDrifted` says so
within two hours.

`make up` recreates a container only when its *service definition* changes — a
changed bind-mounted config file is invisible to `docker compose up -d`. So
`make up` finishes by reloading Prometheus, Alertmanager, snmp-exporter and
blackbox-exporter from disk, and fails if any of them will not take the new
config. Alloy, the ingest relay and the socket proxy have no reload endpoint, so
it restarts them.

Before that reload it checks something the reload cannot: that each container is
actually mounting the file the repository has. `compose.yaml` bind-mounts seven
config files individually, and a single-file bind mount is pinned to the
**inode** — `git merge` writes a temporary file and renames it over the target,
so the container keeps the old inode and `/-/reload` returns 200 having
faithfully re-read the pre-merge bytes. A config-only commit changes no service
definition, so `docker compose up -d` recreates nothing and the stale mount
survives the deploy
([#355](https://github.com/Gerrrt/HomeLab/issues/355)). `make up` recreates only
the services that diverged and then asserts the recreate worked; `make
check-mounted-config` asks the same question read-only. Then it runs
`make check-container-health`'s script, which is the step that distinguishes
"the commands were issued" from "the stack came up". Both can be run again
later without a redeploy:

```bash
make reload                 # re-read the configs on disk
make check-container-health # ask the running stack whether its probes pass
```

A config-only change — Prometheus rules, Alertmanager routing, the rendered
snmp-exporter config — needs no compose round trip at all:

```bash
make render && make reload
```

## Rolling back

Images are pinned, so rolling back is a git operation:

```bash
git revert <commit>
make up
```

Revert on a branch and merge it if you can: a revert committed straight to the
deployment checkout is an unsigned local commit, which is both a non-fast-forward
against `main` and an unverified `HEAD`, so convergence stops until `main`
catches up. Fine as an emergency measure — that is what the escape hatch is for —
but it is a state to leave, not to stay in.

Data volumes survive `make down` and `make up`. Only `make nuke` destroys them,
it prompts, and it is recoverable from a backup set — see
[`restore-the-stack.md`](restore-the-stack.md).

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `GRAFANA_ADMIN_PASSWORD: unset` | `.env` not rendered | `make render` |
| `unsubstituted placeholders remain` | An `SNMP_*` credential key is missing from the secrets file | `make secrets-edit` |
| `compose.yaml mounts these certificates, which are missing or empty` | `make certs` was never run | [`generate-certificates.md`](generate-certificates.md) |
| `these are directories, not certificates:` | A `make up` predating the guard bind-mounted the absent certificates and Docker created directories | `rmdir` the paths it lists, then issue the certificates |
| SNMP targets `DOWN` | Community mismatch, or the device is not reachable from VLAN 99 | `make snmp-verify` (keeps the community out of your shell history) |
| Grafana panels empty, no error | Datasource UID mismatch | `make check-dashboards` |
| Loki `ready` returns 503, `waiting for 15s after being ready` | The 15 seconds start at the first request to `/ready`, so on a stack where nothing asks it, the first check after a start always sees this | Ask again after 15 seconds; once it says `ready` it stays ready until Loki restarts |
| Every log line labelled `info` | The level regex is not matching | See `docs/observability.md` |
| `make up` fails: `did not accept a reload within 60s` | A service started but never bound its listener, so it may be serving a stale config | `make logs SERVICE=<name>`; raise `RELOAD_TIMEOUT` only if the box is genuinely that slow |
| `make up` fails: `refused the reload` | The service is up and answering, and would not take the new config — it is still serving the one it last parsed | Read the `wget` output printed above it: a 500 names what will not parse; a 404 means that build serves no `/-/reload` (Prometheus needs `--web.enable-lifecycle`) |

## Backups

```bash
make backup                                 # quiesce, archive, encrypt, verify
make backup ARGS=--list                     # the sets that exist
```

To prove the newest set is readable, bring the operator's key for the run
([`restore-the-stack.md`](restore-the-stack.md#bring-the-operators-key-for-one-run)):
`prometheus`'s own key opens none of the sets
([ADR-0206](../adr/0206-encrypt-the-backups-to-keys-no-host-holds.md)).

```bash
SOPS_AGE_KEY_FILE=/dev/shm/operator-age-key.txt make restore ARGS="--dry-run --from latest"
```

`make backup` stops the services for the length of the copy — about ninety
seconds — because a copy of a live store is not a backup. It writes one
timestamped, age-encrypted, verified archive per volume into
`backups/volumes/<STAMP>/`, keeps the seven newest complete sets, and prunes
only after the new one has verified.

Prometheus and Loki data re-accumulates, so losing it is a hole in the record
rather than a loss of function. `grafana-data` is the exception and the reason
this matters: the dashboards are in git, but the users, the annotations, the
admin password and every UI edit that was never exported exist only in that
volume. Restoring any of it is [`restore-the-stack.md`](restore-the-stack.md).
