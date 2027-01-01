# Triage a critical alert

What to do first when a critical alert fires that is not a security alert
([`respond-to-a-security-alert.md`](respond-to-a-security-alert.md)) and has no
runbook of its own. Each alert's `runbook_url` links to its section here
([#842](https://github.com/Gerrrt/HomeLab/issues/842)).

The alert's own description says what it measured. This page says what to
check, in what order, and where to go next. Prometheus is at
`https://grafana.matrix.elysium:3000` (Explore) and, on the monitoring host,
`localhost:9090`.

## Before anything else

1. **Is it one alert or many?** Several critical alerts at once usually share
   a cause. A host down takes its disks, its containers and its scrape with
   it. Find the one at the bottom (power, the network, the host) before
   working the ones on top. Alertmanager inhibits the obvious pairs, not all
   of them.
2. **Is it the thing, or the thing watching it?** A dead exporter makes
   everything it measured look down. `BlackboxExporterDown` and
   `SnmpExporterDown` come before the alerts that depend on them.
3. **Write down what you changed.** Open an issue if it was not routine.

## InstanceDown

Prometheus has not been able to scrape a target for five minutes.

- **Can the host be reached at all?** `ping` it from the monitoring host, and
  check its power and network. If the host itself is down, its other alerts
  are symptoms.
- **If the host is up, the exporter is not.** For a Docker host,
  `docker ps` there. For `smaug`, the media stack's node-exporter
  (`docker ps` in the TrueNAS shell).
- **A target on another VLAN** also needs its firewall pass.
  `make check-firewall` shows whether a pass the docs claim is missing.

## EndpointUnreachable

A blackbox probe has failed for five minutes. The alert names the endpoint,
the host it lives on and how it was probed (`via`).

- **Both `address` and `dns` probes failing:** the service is down. Check the
  container on the host the alert names (`make ps STACK=…`).
- **Only `dns` failing:** the service is up and its name is not resolving.
  Check the host override on morpheus
  ([`add-a-host-override.md`](add-a-host-override.md)).
- **An https endpoint:** a certificate that no longer verifies looks exactly
  like this. Ask the endpoint itself what it serves, from the monitoring host:
  `openssl s_client -connect <host>:443 -servername <name> </dev/null 2>/dev/null | openssl x509 -noout -subject -enddate`.
  (`make certs ARGS=--list` reads only the local PEM files, and says nothing
  about the sensitive tier's ACME leaves.)
- **The container says healthy and its port is dead:** look for
  `ContainerNetworkingMissing` beside this. Docker may have started it
  without its published ports.

## ContainerNetworkingMissing

A running container lacks ports or networks it was created with. Docker could
not set them up when it started it, usually because the address it publishes
on did not exist yet. Its healthcheck can still pass, and `docker restart`
does not fix it. Check that the address exists, then force-recreate the
service: [`recover-a-container-without-its-ports.md`](recover-a-container-without-its-ports.md).
It travels through `alloy`, so it cannot report `alloy` itself: on the
monitoring host, `AlloyDown` with a healthy `alloy` container is the same
fault, and the runbook says how to ask the daemon directly.

## SiteDown

A household service has not answered its blackbox probe for ten minutes. The
ten is deliberate: a deploy restarting the service is not an outage. The alert
names the service and its host; all of them arrive as one notification.

On `trinity`, behind its Caddy:

- **One site firing:** the service behind it is down and Caddy is answering
  502 for it. `make ps STACK=sensitive` on `trinity`, then
  `docker logs sensitive-<service>`.
- **Every site firing, with `EndpointUnreachable` for `ntfy`:** Caddy itself,
  or `trinity`. Check `sensitive-caddy` first; if the host does not answer,
  see [InstanceDown](#instancedown).
- **A certificate that no longer verifies** looks exactly like this. If
  `TlsAcmeRenewalStalled` fired first, it is that: see
  [`build-the-tier-ca.md`](build-the-tier-ca.md).

On `smaug`, which is Jellyfin alone, with no Caddy and no certificate:

- **`InstanceDown` for `smaug` is firing too:** it is the host. See
  [InstanceDown](#instancedown).
- **Jellyfin still plays on a television:** the service is up and the path from
  `prometheus` is not. Check `Allow 8096 to smaug` on Winterfell's interface, in
  position, with [`build-the-nas.md`](build-the-nas.md) §0.6.
- **It does not play:** as root on `smaug`, `docker ps -a` and then
  `docker logs media-jellyfin`. A container that is running and does not answer
  has hung: `docker restart media-jellyfin`. If its database is damaged,
  [`build-the-nas.md`](build-the-nas.md) §6.3 restores it.

## BlackboxExporterDown

No probe is running, so every endpoint alert has stopped being evaluated.
`make ps` on the monitoring host, then
`make logs SERVICE=blackbox-exporter`. A config that no longer parses keeps
it in a restart loop; `make validate` names the line. If it is only stopped,
start it, from the deployment checkout:

```bash
docker compose -f stacks/observability/compose.yaml start blackbox-exporter
```

The alert resolves within about five minutes.

## SnmpExporterDown

Every SNMP device (morpheus, neo, mjolnir, shiva) will look unreachable
until this is fixed, so ignore their alerts until it is. `make ps`, then
`make logs SERVICE=snmp-exporter`. A failed render leaves it with no
`snmp.yaml`: `make render` re-renders it from the SOPS file.

## GatewayDown

dpinger and an independent probe both say the uplink is down. Check the modem
and the ISP before the firewall: power-cycle the modem, then check the ISP's
status page from a phone. `homelab_gateway_loss_ratio` shows whether it is
total or partial. Nothing in the estate needs the internet to keep running,
but the alert path does: pages reach phones over it.

## HostDiskCritical

A filesystem has less than 10% free.

- **Find what is growing:** `du -xh --max-depth=1 <mountpoint> | sort -h`
  on the host. On a Docker host, `docker system df` first: superseded images
  are the usual cause, and on the monitoring host, anonymous volumes left by
  validation runs are the next.
- **The monitoring host:** Prometheus's retention is capped by size
  (`PROMETHEUS_RETENTION_SIZE`), so it should not be Prometheus. Loki's
  chunks and the backup staging directory are the usual suspects.
- **Do not delete what you do not recognise.** `make prune-images`, and the
  backup retention in `schedule-maintenance.md`, are the safe levers.

## GuestDiskCritical

A filesystem inside a lab guest is below 10% free. The estate cannot reach the
guest directly: ssh to it from the lab, or run
`qm guest exec <vmid> -- df -h` on `Saruman`. On a Docker guest,
`docker system df` first; superseded images are what filled odin.

## GuestDiskWillFillIn24h

The same, forecast rather than reached. There is time to find the cause before
the guest goes read-only. Follow [GuestDiskCritical](#guestdiskcritical).

## ThinPoolWillFillIn24h

A thin pool on `Saruman` fills within a day. When it does, every guest on it
goes read-only at once.

- `lvs -o+data_percent` on `Saruman` shows which volume is growing.
- **Snapshots** are the usual cause and the quickest space back:
  `qm listsnapshot <vmid>`, then delete the ones nothing needs.
- **Extending the pool** is the other answer, and it is a decision. See
  [`fit-the-saruman-ssds.md`](records/fit-the-saruman-ssds.md) for what the disks hold.

## SmartDriveUnhealthy

A drive's own firmware says it is failing. Replace it. `smartctl -a <device>`
on the host has the attribute that tripped. For a disk in `erebor`, follow
[`replace-the-nas-disk.md`](replace-the-nas-disk.md). For any other disk,
first take the backup that covers that host:

- `make backup` for a stack's volumes (`STACK=sensitive` on trinity);
- `make backup-firewall` for morpheus;
- `vzdump` on `Saruman` for a lab guest.

## SmartDriveSpareLow

The drive is remapping faster than its reserve allows. It is not failed yet.
Plan the replacement now, and follow
[SmartDriveUnhealthy](#smartdriveunhealthy) for the swap.

## FilesystemRemountedReadOnly

The kernel remounted a filesystem read-only, almost always because the storage
under it failed. Nothing more will be written there, logs included.

- `dmesg | tail -50` on the host shows the error that triggered it.
- Treat it as a failing disk:
  [SmartDriveUnhealthy](#smartdriveunhealthy). Check `smartctl -a`, and back
  up before rebooting, because a remount read-only can become a filesystem
  that does not mount at all.

## DiskIoErrors

The kernel logged I/O errors against a disk. Same order as above:
`dmesg | tail -50`, then `smartctl -a` on the device it names. A single error
during a cable bump is survivable; repeated errors are a disk on its way out,
so follow [SmartDriveUnhealthy](#smartdriveunhealthy).

## IloHardwareDegraded

`Saruman`'s iLO reports a degraded or failed component. The iLO web UI,
reachable from Hicks, shows which. For the storage controller's battery,
[`replace-the-smart-storage-battery.md`](records/replace-the-smart-storage-battery.md).

## AdGuardNotAnswering

AdGuard on `trinity` has not answered DNS for five minutes. It is the only
forwarder behind Unbound
([ADR-0055](../adr/0055-forward-to-adguard-alone.md)), so no device in the
house can resolve an outside name. Names in `matrix.elysium` still resolve.

1. On `trinity`, from the deployment checkout, see whether it is running and
   what it last said:

   ```bash
   make ps STACK=sensitive
   docker logs --tail 100 sensitive-adguard
   ```

2. If it is stopped, start it. If it is running and not answering, use
   `restart` in place of `start`:

   ```bash
   docker compose -f stacks/sensitive/compose.yaml start adguard
   ```

   If the container is gone, `make up STACK=sensitive` creates it again.
3. Ask AdGuard, then the firewall. Both should say `NOERROR`:

   ```bash
   dig @10.0.99.40 example.org A | grep status
   dig @10.0.99.1 example.org A | grep status
   ```

   If only the firewall fails, Unbound may still have the forwarder marked
   down. On `morpheus`:

   ```bash
   unbound-control -c /var/unbound/unbound.conf flush_infra all
   ```

4. If AdGuard will not come back soon, add `1.1.1.1` under *System → General
   Setup → DNS Servers* on `morpheus` so the house has DNS while you work.
   Remove it afterwards: while it is there, some queries skip the filter.

To stop using AdGuard for good is a different job:
[`forward-dns-to-adguard.md`, *Reversing it*](forward-dns-to-adguard.md#reversing-it).

## UnboundNotAnswering

Unbound on morpheus is not answering, while AdGuard is not failing its own
probe. So the fault is the firewall's resolver, and every device in the house
resolves through it ([#841](https://github.com/Gerrrt/HomeLab/issues/841)).

- **Is it running?** In pfSense, Status → Services shows `unbound`. Start it
  if it is stopped.
- **Does it answer?** Diagnostics → DNS Lookup asks it directly. A name in
  `matrix.elysium` answers from the host overrides. An outside name needs the
  forward to AdGuard.
- **Is the forward intact?** Services → DNS Resolver should forward to
  `10.0.99.40` alone (ADR-0055).
- **To restore DNS while you work,** follow
  [`forward-dns-to-adguard.md`](forward-dns-to-adguard.md#reversing-it).

## GatewayFilesystemCritical

A filesystem on morpheus is over 90% full. pfSense keeps routing, but logs,
the RRD graphs, blocklist updates and Suricata stop writing
([#841](https://github.com/Gerrrt/HomeLab/issues/841)).

- **Find what grew:** Diagnostics → Command Prompt,
  `du -sh /var/log/* /var/db/* | sort -h | tail`.
- **Logs** are the usual cause. Status → System Logs → Settings sets their
  rotation size.
- **Suricata's own logs** grow on their own schedule; its log retention is
  under Services → Suricata → Global Settings
  ([`enable-suricata.md`](enable-suricata.md)).

## HostOnBattery

A laptop host has lost its mains adapter input. If `UpsOnBattery` is firing
too, the shelf has lost power: follow
[`shut-down-on-the-ups.md`](shut-down-on-the-ups.md). If it is not, this
host's power brick or its socket has failed. The laptop's cell is carrying it,
and [HostBatteryRuntimeLow](#hostbatteryruntimelow) is the deadline.

## HostBatteryRuntimeLow

Under thirty minutes of battery left at the current draw. Shut the host down
cleanly rather than letting the cell decide (`sudo shutdown -h now`). If it
is `prometheus`, the estate goes blind when it does. The external heartbeat
will report that, which is expected.
