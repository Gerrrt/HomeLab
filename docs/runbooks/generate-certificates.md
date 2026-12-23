# Runbook: Generate the internal CA and leaf certificates

**Target:** the **estate's** PKI, under `certificates/` on the monitoring host
**Time:** a couple of minutes
**You will need:** nothing but `openssl` and this repository

> **There are two certificate authorities in this estate, and this runbook is
> one of them.** Check the table before issuing anything.
>
> | | The estate's CA (this runbook) | The sensitive tier's CA |
> | --- | --- | --- |
> | Issues for | Grafana, speedtest-tracker, the ingest proxy and the syslog listener on `prometheus`; Grafana and the ingest proxy on the lab guest; the wiki's Caddy on `oracle`; the pfSense GUI and `morpheus`'s syslog client certificate; the APC card | Everything Caddy serves on `trinity` |
> | Minted by | `make certs ARGS=--ca` — `openssl` | `make tier-ca ARGS=--mint` — step-ca, in its pinned image |
> | Leaves issued by | You, by hand, with `make certs` | step-ca over ACME; Caddy asks and renews on its own |
> | Leaf lifetime | 825 days | 7 days |
> | Root certificate | `certificates/ca.pem` | `certificates/tier-ca.pem` |
> | Root key lives | `prometheus`, plus one proved offline copy ([`back-up-the-ca-key.md`](back-up-the-ca-key.md)) | `prometheus`, and the same offline copy — never on `trinity` |
> | Who trusts it | The operator's browsers; Prometheus and blackbox by `ca_file`; the household devices that read the wiki ([ADR-0082](../adr/0082-serve-the-wiki-over-tls-and-deploy-it-from-a-verified-checkout.md)) | The household's devices, and the operator's |
> | Runbook | This one | [`build-the-tier-ca.md`](build-the-tier-ca.md) |
>
> They are two on purpose and cannot be one: this root carries `pathlen:0`,
> so nothing beneath it may be a CA, and a leaf beneath any intermediate of
> it fails `path length constraint exceeded` in every client here.
> [ADR-0037](../adr/0037-give-the-sensitive-tier-its-own-root-and-issue-beneath-it-over-acme.md)
> measured that and decided the rest. Nothing this runbook issues is for
> `trinity`; a `make certs` run there mints a third CA nothing trusts, and
> `make render STACK=sensitive` says so if the tier's root is missing.

The previous CA and leaf keys were committed to this public repository and had
to be removed by rewriting every commit — see
[`purge-git-history.md`](records/purge-git-history.md). Treat anything issued before
that rewrite as compromised, including the CA. What follows replaces it.

> **The stack does not start without these.** Grafana serves https from the
> leaf issued below, and Prometheus verifies that certificate with `ca.pem` when
> it scrapes the `grafana` job, as does blackbox-exporter when it probes Grafana
> from the outside — so both files are a prerequisite of
> [`deploy-stack.md`](deploy-stack.md), not a someday step. `make render`
> refuses to run until they exist, because before it did, `make up` bind-mounted
> the absent files and Docker created directories in their place
> ([#69](https://github.com/Gerrrt/HomeLab/issues/69)). Grafana,
> speedtest-tracker and the ingest proxy on 9090 and 3100 on `prometheus`, and
> the wiki's Caddy on `oracle` ([#847](https://github.com/Gerrrt/HomeLab/issues/847)),
> terminate TLS with leaves from this CA; the wiki's leaf is issued and carried
> by [`stacks/wiki/README.md`](../../stacks/wiki/README.md#tls). Prometheus,
> Loki and Alertmanager themselves publish only on loopback, so nothing
> off-host reaches them except through that proxy; see
> [`security.md`](../security.md).

## Where things live

Everything lands in `certificates/`, which is gitignored — as are `*.pem` and
`*.key`. That is the control that matters. File modes are useful; not being a
tracked file is what stops a repeat of the last leak, and both `make validate`
and CI assert it.

| File | Mode | Secret? |
| --- | --- | --- |
| `certificates/ca-key.pem` | 0600 | **yes** — one copy, on the offline medium that holds the age key ([`back-up-the-ca-key.md`](back-up-the-ca-key.md)), and nowhere else. Never to another host |
| `certificates/ca.pem` | 0644 | no — this is what clients trust, distribute freely |
| `certificates/<host>-key.pem` | 0640 | **yes** — belongs only to that service |
| `certificates/<host>.pem` | 0644 | no |

The leaf key is 0640 rather than 0600 on purpose, and `gen-certs.sh` is right
where a stricter reading would say it is wrong. Grafana runs as `472:0` and the
key is owned by whoever ran `make certs`, so compose gives the container that
operator's gid as a supplementary group
([`compose.yaml`](../../stacks/observability/compose.yaml)) and the group read
bit is what lets it open its own key. The alternatives are worse: a
world-readable private key, or running Grafana as the operator's uid and
stranding it from its own 472-owned data volume. It also costs nothing —
`certificates/` is itself 0700, so no other local user can traverse to the file
whatever its own mode says. Tightening this to 0600 stops Grafana from starting.

## 1. Create the CA

Once, ever. Skip if `certificates/ca.pem` already exists.

```bash
make certs ARGS=--ca
```

Valid for ten years, `CN=Matrix Elysium Internal CA`. It refuses to overwrite an
existing CA: regenerating it invalidates every leaf it has signed and every
trust store holding it, so that has to be deliberate (`--force`).

## 2. Issue a leaf

```bash
make certs ARGS="--host grafana.matrix.elysium --ip 10.0.99.20 --dns grafana"
make certs ARGS="--host speedtest.matrix.elysium --ip 10.0.99.20 --dns speedtest-tracker"
make certs ARGS="--host prometheus.matrix.elysium --ip 10.0.99.20 --dns caddy"
```

The second is speedtest-tracker's UI (#914). Its `--dns` names the compose
service for symmetry with Grafana's; nothing verifies it today, because
Prometheus scrapes the tracker over plain HTTP on port 80.

The third is the ingest proxy's, for 9090 and 3100 on `10.0.99.20` (#764).
Every client dials the address, so the IP SAN is the one that is verified;
`prometheus.matrix.elysium` is its name because that is what the address is.
The clients that trust it are in the table under §4.

Include `--ip` for anything reached by address. Names under `matrix.elysium`
resolve through host overrides on `morpheus`
([`add-a-host-override.md`](add-a-host-override.md)), but not every name has
one (the APC card's does not), and every client of the ingest proxy dials the
address. A certificate without a matching IP SAN will be rejected at the point
you most want it to work.

`--dns grafana` is not decoration. Prometheus scrapes the `grafana` job over the
compose network, where the service answers to its short name, so
[`prometheus.yaml`](../../stacks/observability/prometheus/prometheus.yaml) sets
`server_name: grafana` and verifies that name against the leaf. Issue this
certificate with the FQDN alone and Grafana still serves fine in a browser while
the scrape fails with `x509: certificate is valid for grafana.matrix.elysium,
not grafana` — one target down, for a reason that reads like a trust problem.

Two limits the script enforces rather than lets you discover later:

- **A certificate with no `subjectAltName` is rejected outright** by every
  current browser and by Go's `crypto/tls` — which is what Prometheus,
  Alertmanager and Grafana are built on. The error, `x509: certificate relies on
  legacy Common Name field`, reads like a trust problem rather than a missing
  field.
- **Leaf lifetimes above 825 days are rejected by browsers.** A ten-year leaf
  looks like less future work and produces something nothing will trust.

Every issued certificate is verified against the CA before the script reports
success, so a chain that does not build fails here rather than at deploy time.

## 3. Check what exists

```bash
make certs ARGS=--list
```

Shows each certificate, its subject and its expiry, and marks expired ones. Worth
running before you debug a TLS error — an expired leaf and a misconfigured one
look identical from the client side.

## 4. Trust the CA where you need it — and write down where

Distribute `certificates/ca.pem` — never the key.

```bash
# Debian/Ubuntu
sudo cp certificates/ca.pem /usr/local/share/ca-certificates/matrix-elysium.crt
sudo update-ca-certificates
```

Firefox keeps its own store and will not read the system one; import it under
**Settings → Privacy & Security → Certificates → View Certificates → Authorities**.

On a phone — the household's, for the wiki since
[ADR-0082](../adr/0082-serve-the-wiki-over-tls-and-deploy-it-from-a-verified-checkout.md)
— send it `ca.pem` and install it as a certificate profile. On iOS, then
enable full trust for it under **General → About → Certificate Trust
Settings**; without that the profile sits installed and untrusted, and Safari
still warns. On Android, **Settings → Security → Encryption & credentials →
Install a certificate → CA certificate**. The tier's root is installed the same
way ([`build-the-tier-ca.md`](build-the-tier-ca.md) §6); a household phone
that reads both the wiki and the tier holds both, and they are two profiles,
not one.

**Then add a row here.** This table is the re-mint path's list: a new root
(`--ca --force`, or the key lost) has to be re-trusted in every one of these
places, and [ADR-0037](../adr/0037-give-the-sensitive-tier-its-own-root-and-issue-beneath-it-over-acme.md)
could only say "the Mac's system store and Firefox's separate one, at least,
and whatever else nobody wrote down". Nothing checks this table; importing
the certificate somewhere and not recording it is how it goes stale
([#496](https://github.com/Gerrrt/HomeLab/issues/496)).

| Where | How it trusts `ca.pem` | After a re-mint |
| --- | --- | --- |
| Prometheus on `prometheus` | `ca_file` — bind-mounted read-only by [`compose.yaml`](../../stacks/observability/compose.yaml), verifies the `grafana` scrape | Nothing to import: `make up` restarts it on the new file |
| blackbox-exporter on `prometheus` | `ca_file` in [`blackbox.yaml`](../../stacks/observability/blackbox/blackbox.yaml), same mount — the `http_2xx_lab_ca` probes | Same |
| The Alloy agents on `oracle`, `trinity` and `Saruman` | `tls_config { ca_file }` in [`config.alloy`](../../stacks/observability/alloy/config.alloy), reading `INGEST_CA_FILE`. [`deploy-agent.sh`](../../scripts/deploy-agent.sh) ships the committed copy, [`ingest-ca.pem`](../../stacks/observability/alloy/ingest-ca.pem), to `/etc/alloy` (#764) | Copy the new `ca.pem` over `ingest-ca.pem` and commit it ([`check_ingest_ca.sh`](../../scripts/check_ingest_ca.sh) fails until you do), then rerun `deploy-agent.sh` for each host. Saruman's runs from the Mac |
| Glance on `trinity` | `SSL_CERT_DIR`, a directory holding one file, `glance-ca.pem`: the tier's root and `ingest-ca.pem`, written by `render-config.sh` to `stacks/sensitive/.rendered/`. Go adds it to the image's public roots | `make up` on trinity once the commit above is pulled |
| Home Assistant on `trinity` | `REQUESTS_CA_BUNDLE`, the host's public roots plus `ingest-ca.pem`, from the same render step | Same |
| The lab's Alloy agents: `odin`, `fenrir`, `eden`, `fimbulwinter` and `garuda` in their stacks, and `phoenix` and `golem` through `deploy-agent.sh` | The same `INGEST_CA_FILE`, for the lab's ingest proxy on `alexander` ([#1430](https://github.com/Gerrrt/HomeLab/issues/1430)). Their four stacks mount the committed `ingest-ca.pem` from the checkout; `deploy-agent.sh` ships it to `phoenix` and `golem` as for the estate's hosts | Once the commit above is pulled: `make up STACK=soc`, `sensor`, `bloodhound` and `analyst` on their guests, and `deploy-agent.sh --monitoring-host 10.0.30.40` for `phoenix` and `golem` |
| [`deploy-agent.sh`](../../scripts/deploy-agent.sh)'s arrival check, wherever it runs | `curl --cacert` on the committed `ingest-ca.pem` | The commit above |
| Prometheus and the ingest proxy on `alexander` (the lab guest) | `ca_file` on Prometheus, the copy carried there with the lab leaf by [`build-the-lab-guest.md`](build-the-lab-guest.md) §5. The proxy serves that leaf on the lab's TLS ingest ports (#1430) | Reissue the lab leaf and carry both files through the Mac again — `99 → 30` is closed. The seven lab agents above then verify the new leaf against the new root |
| The operator's Mac — system keychain | **Not imported.** Confirmed on the device 2026-09-20: not present in Keychain Access, and an import attempt that day was refused with an "invalid key" error. ADR-0037's "the Mac's system store, at least" was wrong; Safari and Chrome do not trust the estate's CA | Nothing |
| The operator's Mac — Firefox | **Not imported.** Confirmed on the device 2026-09-20: not under Authorities. So no browser on the Mac trusts the estate's CA, and Grafana over `https` there warns until one does — which is a choice, not a defect, and importing it is the row you add here | Nothing |
| The operator's Windows PC — the current user's store | Imported 2026-11-25 with `certutil -user -addstore Root`, next to the tier's root, after both fingerprints matched the copies on `prometheus` and `trinity` and the committed `ingest-ca.pem`. Edge and Chrome read this store. Every revisited warning had been a click-through: an exception covers one leaf, and the tier's leaves change about every five days | `certutil -user -delstore Root "Matrix Elysium Internal CA"`, then import the new `ca.pem` the same way |
| pfSense's certificate manager on `morpheus` | Imported 2026-11-23 as *Matrix Elysium Internal CA (estate)*, the CA of the GUI's leaf, so the GUI serves the chain. pfSense does not use it to verify anything | Import the new `ca.pem` there, then reissue the GUI leaf as in *The pfSense GUI's leaf* |
| The monitoring host's own OS store | **Not imported.** Checked 2026-09-19: nothing under `/usr/local/share/ca-certificates/` and no match in the system bundle | Nothing |
| The Grafana image renderer | **Does not trust it** and cannot — Chromium reads NSS, not `SSL_CERT_FILE`; it ignores certificate errors instead ([`compose.yaml`](../../stacks/observability/compose.yaml), the renderer's `BROWSER_FLAGS`) | Nothing |
| Household devices, phones | **Only those that read the wiki, and none yet.** Until 2026-10-07 this row said *never*: the estate's CA was the operator's alone. [ADR-0082](../adr/0082-serve-the-wiki-over-tls-and-deploy-it-from-a-verified-checkout.md) put the wiki behind a leaf from it, so a phone that reads the wiki trusts this root as well as the tier's. Add a row per device when it is installed; none had been on the day this was written | Re-install the profile on every phone listed, and on iOS re-enable full trust |

## Renewal

Leaves expire in 825 days. There is no automation and deliberately no cron: a
lab with a handful of hand-issued leaves is better served by a reminder than by
a renewal daemon nobody maintains. The reminder is an alert, not a calendar
entry. The wiki's leaf is renewed the same way; its carrying to `oracle` is in
[`stacks/wiki/README.md`](../../stacks/wiki/README.md#tls).

That sentence is about *this* CA. The tier's certificates renew themselves —
Caddy re-issues each seven-day leaf from step-ca at a third of the way from
expiry, and nothing in this runbook applies to them. The day Grafana renews
from step-ca too, with `step ca renew` on a timer, this section and this
script retire together; that is ADR-0037's reopen condition, and it waits on
publishing step-ca's port to its first off-host consumer
([ADR-0012](../adr/0012-publish-only-ports-with-an-off-host-consumer.md)).
blackbox-exporter probes Grafana and the wiki by name and by address, verifies the chain
against `ca.pem`, and reads the expiry off the handshake — so what is watched
is the certificate actually being served, not a file on disk.
`TlsCertificateExpiringSoon` fires at 30 days and `TlsCertificateExpiryImminent`
at 7, one alert per certificate however many URLs serve it
([#91](https://github.com/Gerrrt/HomeLab/issues/91)). The ingest proxy's leaf is probed the same way, on `10.0.99.20:9090` and
`:3100`. The APC card's leaf
is read and verified the same way since 2026-11-24 (*The APC card's leaf*
below); it can't be renewed with the `make certs` lines that follow.
speedtest-tracker's leaf, on `:8443`, has no probe and no expiry alert:
nothing reads it, so its due date is `make certs ARGS=--list`'s to show.

```bash
make certs ARGS="--host grafana.matrix.elysium --ip 10.0.99.20 --dns grafana --force"
make certs ARGS="--host speedtest.matrix.elysium --ip 10.0.99.20 --dns speedtest-tracker --force"
make certs ARGS="--host prometheus.matrix.elysium --ip 10.0.99.20 --dns caddy --force"
```

Then restart whatever serves it. The CA does not change, so nothing needs
re-trusting. The alert resolves on the next probe of the new leaf, within a
couple of minutes of the restart.

Let it lapse and the failure is loud rather than quiet: the lab-CA probe
verifies, so an expired leaf fails it outright and `EndpointUnreachable` fires
for Grafana — alongside `up{job="grafana"}` going to 0, since Prometheus
verifies the same chain on its scrape.

### The lab's leaf

`grafana-lab.matrix.elysium` is the lab guest's leaf from this CA. Grafana serves it on `alexander` at `:3000`, and the lab's ingest proxy
serves it at `:9443` and `:13100`. It is due **2028-12-08**. No blackbox probe
reaches `10.0.30.40`, so `homelab-lab-cert-expiry.timer` on `alexander` reads it
daily off its own handshakes, with the collector the consoles below use. The
lab's Prometheus raises `TlsCertificateExpiringSoon` at 30 days and
`TlsCertificateExpiryImminent` at 7, per endpoint (`lab-ingest`, `lab-grafana`).
`TlsCertificateUnchecked` fires when a handshake fails, and
`CertExpiryStateStale` when the reader stops. Like every lab alert, they page
nobody ([ADR-0020](../adr/0020-run-the-lab-stack-in-a-guest-with-its-own-prometheus.md)):
they show on the lab's `/alerts` page and in its Grafana.

To renew, issue it again on the monitoring host:

```bash
make certs ARGS="--host grafana-lab.matrix.elysium --ip 10.0.30.40 --dns grafana --force"
```

Then carry the leaf and its key to `alexander` from Hicks, exactly as
[`build-the-lab-guest.md`](build-the-lab-guest.md) §5 does, and restart the
two services that load it at start, on `alexander`:

```bash
docker restart lab-grafana lab-ingest-proxy
sudo systemctl start homelab-lab-cert-expiry
```

The second line clears the alerts now rather than at the next daily run. Let
the leaf lapse and every lab agent's push fails verification on the same day.

## Management console certificates

Four consoles serve certificates the blackbox probes above cannot reach: each
answers Hicks only. Three are self-signed. The pfSense GUI's has been a leaf
from this CA since 2026-11-23, `morpheus-ui.matrix.elysium` (see *The pfSense
GUI's leaf* below).
`scripts/collect-cert-expiry.sh` reads each one's expiry off a handshake made
inside its own segment and writes `homelab_cert_expiry_timestamp_seconds`;
`ManagementCertificateExpiringSoon` warns at 30 days and
`ManagementCertificateExpiryImminent` pages at 7
([#857](https://github.com/Gerrrt/HomeLab/issues/857),
[ADR-0084](../adr/0084-read-management-certificate-expiry-from-inside-each-segment.md)).

| `endpoint` | Console | Read by | Reissue |
| --- | --- | --- | --- |
| `pfsense-ui` | pfSense GUI on `morpheus` | `make gateway-state` on the monitoring host, over its ssh, every 15 minutes | A leaf from this CA, 825 days, due 2029-02-25: *The pfSense GUI's leaf* below. Until 2026-11-23 it was pfSense's own self-signed certificate, 398 days, regenerated with `pfSsh.php playback generateguicert` |
| `pve-ui` | Proxmox UI on `Saruman`, `:8006` | `homelab-cert-expiry.timer` on Saruman, daily | `pvecm updatecerts --force`, then `systemctl restart pveproxy`, at Saruman's console |
| `ilo-ui` | iLO on `shiva`, `10.0.30.10` | the same timer on Saruman, which shares its segment | The iLO's own UI: **Administration → Security → SSL Certificate** |
| `truenas-ui` | TrueNAS UI on `smaug` | a root cron job on smaug ([`build-the-nas.md`](build-the-nas.md) §6.10), daily | **Credentials → Certificates**, then select it under **System → General → GUI** |

After reissuing, the alert clears at the next collection. For `pfsense-ui` that
is within 15 minutes. For the others it is the next day, or sooner if the
collector is run by hand: `systemctl start homelab-cert-expiry` on Saruman, or
the cron job's **Run Now** on smaug.

The two syslog TLS leaves are read the same way, from the same job
([#1049](https://github.com/Gerrrt/HomeLab/issues/1049)): `syslog-listener` off
the handshake on `10.0.99.20:6514`, and `syslog-client`, `morpheus`'s client
leaf, from the copy the listener pins in `certificates/`, because a client
certificate has no handshake to read. Both are this CA's, 825 days, due
2029-01-09. They raise `SyslogTlsCertificateExpiringSoon` at 30 days, not the
console pair, and are reissued by
[`ship-firewall-logs.md`](ship-firewall-logs.md) §1 and §3.

A console whose certificate cannot be read raises
`ManagementCertificateUnchecked` after six hours rather than going silent. Run
the collector with `--print` to see which probe failed.

### The pfSense GUI's leaf

The GUI serves `morpheus-ui.matrix.elysium`, with SANs for
`morpheus.matrix.elysium`, `10.0.99.1` (Hicks) and `10.7.7.1` (the LAN's
anti-lockout way in). It has its own name because `morpheus.matrix.elysium`
is already taken: that file is the syslog client leaf, and reissuing over it
would break log shipping. pfSense keeps the leaf and its key in `config.xml`,
beside the estate CA it imported as *Matrix Elysium Internal CA (estate)*, so a
config restore brings both back. Browsers on the Mac still warn, because
nothing there trusts this CA (§4).

To reissue, from the main checkout on the monitoring host:

```bash
make certs ARGS="--host morpheus-ui.matrix.elysium --dns morpheus.matrix.elysium --ip 10.0.99.1 --ip 10.7.7.1 --force"
ssh root@10.0.99.1 'install -d -m 700 /root/guicert'
scp certificates/ca.pem certificates/morpheus-ui.matrix.elysium.pem \
  certificates/morpheus-ui.matrix.elysium-key.pem root@10.0.99.1:/root/guicert/
```

Then import it and point the GUI at it, in the firewall's shell. The script
reads the files and prints only reference ids, so the key never reaches a
screen:

```bash
ssh root@10.0.99.1 'cat > /root/guicert/import.php' <<'EOF'
<?php
require_once("config.inc");
require_once("certs.inc");
$d = "/root/guicert/";
$cert = array("refid" => uniqid(), "descr" => "morpheus GUI (estate CA leaf) " . date("Y-m-d"));
cert_import($cert, file_get_contents($d . "morpheus-ui.matrix.elysium.pem"),
            file_get_contents($d . "morpheus-ui.matrix.elysium-key.pem"));
$certs = config_get_path("cert", []);
$certs[] = $cert;
config_set_path("cert", $certs);
config_set_path("system/webgui/ssl-certref", $cert["refid"]);
write_config("GUI certificate: reissued estate-CA leaf");
echo "cert ", $cert["refid"], "  caref=", ($cert["caref"] ?? "-"), "\n";
EOF
ssh root@10.0.99.1 'php -f /root/guicert/import.php && /etc/rc.restart_webgui'
```

`caref` should name the CA entry. If it prints `-`, the CA in the manager is
not the one that signed the leaf: import `ca.pem` first with `ca_import()`,
which is what the first install did. The previous leaf stays in the manager;
delete it in **System → Certificates** once the new one is served.

Then delete the staged copies, and check what is served from the firewall
itself, since the GUI is closed to the monitoring host:

```bash
ssh root@10.0.99.1 'rm /root/guicert/* && rmdir /root/guicert'
```

This deletes; it does not overwrite. `rm -P` has been a no-op since FreeBSD
13, and `morpheus`'s root is ZFS, which is copy-on-write, so no overwrite
would reach the old blocks anyway. That leaves no exposure the firewall does
not already carry: pfSense stores the same key in `config.xml` on the same
disk, which is what the root-only directory and the encrypted backups are
for.

```bash
ssh root@10.0.99.1 'echo | openssl s_client -connect 10.0.99.1:443 2>/dev/null | openssl x509 -noout -issuer -enddate'
```

The first install, on 2026-11-23, ran the same script with a `ca_import()`
of `ca.pem` ahead of it. The self-signed *GUI default* is still in the
certificate manager, as the rollback: select it under **System → Advanced → Admin Access → SSL/TLS
Certificate**.

### The APC card's leaf

`mjolnir`'s AP9641 card serves `mjolnir.matrix.elysium`, with an IP SAN for
`10.0.99.10`, since 2026-11-24. The name doesn't resolve, so the address is
what the probe and a browser use. The card makes its own key and a
certificate signing request, and imports a signed certificate, all from its
command line. Its key never leaves the card: `gen-certs.sh --csr` signs the
request and writes only the certificate. The leaf is good for 825 days, until
2029-02-26. The `ups-ui` probe verifies it against `ca.pem`, and
`TlsCertificateExpiringSoon` and `TlsCertificateExpiryImminent` read its
expiry.

**The card's key must be RSA.** The card's factory key is ECDSA P-256, and the
first leaf, on 2026-11-24, was signed for it. The card imported that leaf and
then dropped every TLS handshake at the point where it signs, on TLS 1.3 and
1.2 alike, before and after a reboot. Its TLS code appears to choose how to
sign from the certificate's signature algorithm, here this CA's
`sha256WithRSA`, not from its own key. An RSA 2048 key made on the card, under
the same CA, works. An ECDSA key would need an ECDSA-signed certificate, which
this CA can't issue.

Everything below runs from the main checkout on the monitoring host, as the
card's super user `apc`, whose password you type. The card offers no
curve25519, which `prometheus`'s SSH client is limited to, so each command
names the card's key exchange and host key. Silence the card and NUT first,
as in
[`update-the-ups-firmware.md`](update-the-ups-firmware.md) A.2: step 4
restarts the card.

```bash
cd ~/code/Gerrrt/HomeLab
O=(-o KexAlgorithms=ecdh-sha2-nistp256 -o HostKeyAlgorithms=ecdsa-sha2-nistp256)
```

1. **Make the request on the card, and copy it off.** For a renewal, skip
   `ssl key -d` and `ssl key -rsa 2048` and keep the key the card already has;
   `ssl cert -s` shows whether it's RSA. Otherwise, in one session at the
   card's prompt (`ssh "${O[@]}" apc@10.0.99.10`):

   ```text
   ssl key -d
   ssl key -rsa 2048
   ssl csr -q
   exit
   ```

   `-q` builds the request from the card's key and settings. Its subject and
   SANs don't matter, because the CA sets its own. Then:

   ```bash
   scp -O "${O[@]}" apc@10.0.99.10:ssl/nmc.csr ./certificates/mjolnir-nmc.csr
   openssl req -in certificates/mjolnir-nmc.csr -noout -text | grep 'Public Key Algorithm'
   ```

   You want `rsaEncryption`.

2. **Sign it.** `--force` when a leaf already exists:

   ```bash
   make certs ARGS="--host mjolnir.matrix.elysium --ip 10.0.99.10 --csr certificates/mjolnir-nmc.csr --force"
   ```

3. **Copy the certificate to the card and import it.** The card's `scp`
   writes an upload to its root directory whatever path you give, so name it
   there, and import it from there. An import of a path that holds nothing
   answers only `E100: Command Failed`:

   ```bash
   scp -O "${O[@]}" certificates/mjolnir.matrix.elysium.pem apc@10.0.99.10:nmc.crt
   ```

   Then at the card's prompt:

   ```text
   ssl cert -i nmc.crt
   ssl cert -s
   ```

   The card refuses a certificate that doesn't match its key, and then keeps
   serving the one it had. `ssl cert -s` should show the CA as issuer and
   `RSA (2048 bit)`.

4. **Restart the card's management interface**, at the same prompt. This
   restarts the network card only, not the UPS or its outlets, and SNMP is
   gone for about a minute. Until it's done, the card may serve the new
   certificate and still fail every handshake:

   ```text
   reboot -Y
   ```

5. **Check what it serves**, against the CA rather than by eye:

   ```bash
   curl -sSL --cacert certificates/ca.pem -o /dev/null -w '%{http_code}\n' https://10.0.99.10/
   ```

   You want `200`, after `-L` follows the card's redirect from `/` to
   `/home.htm`, as the probe does. `openssl s_client -verify_return_error` alone isn't enough:
   it reports `Verify return code: 0 (ok)` from the certificate even when the
   handshake then fails.

Delete `certificates/mjolnir-nmc.csr` and the silences afterwards. The request
isn't secret, but `certificates/` is for what this CA issues.

A factory reset of the card, or a downgrade below 2.4, which formats it,
brings back a self-signed certificate. That fails the `ups-ui` probe, and
`EndpointUnreachable` fires. Re-run steps 1 to 5 to recover. To go back to a
self-signed certificate on purpose: `ssl key -d`, then `reboot -Y`, and the
card makes a new key and certificate for itself. Set the probe's module back to
`http_2xx_self_signed` in the same change.

## If something goes wrong

| Symptom | Cause | Fix |
| --- | --- | --- |
| `x509: certificate relies on legacy Common Name field` | No SAN | Reissue; the script always sets one, so this is an older certificate |
| `x509: certificate is valid for <name>, not <other>` | Reached by a name or IP not in the SANs | Reissue with the right `--host`/`--ip` |
| `x509: certificate signed by unknown authority` | The client does not trust the CA | Install `ca.pem` — step 4 |
| Browser rejects a certificate that `openssl verify` accepts | Leaf lifetime over 825 days, or an old cert | Reissue with the default lifetime |
| `no CA yet` | No `certificates/ca.pem` | Step 1 |
| `already exists`, and the path is a real certificate | Guard against clobbering a CA or leaf | `--force`, once you are sure |
| `already exists`, but you never issued one | The path is a *directory*, not a certificate — see below | `rmdir` it, then reissue. `--force` will not help |

### `already exists` for a certificate that does not exist

`certificates/` is gitignored, so a clean clone has nothing in it. Docker does
not fail on a missing bind-mount source — it creates a **directory** — so a
`make up` that ran before the certificates were issued leaves
`certificates/ca.pem` and the Grafana leaf behind as empty directories
([#69](https://github.com/Gerrrt/HomeLab/issues/69)).

`gen-certs.sh` then refuses to issue anything, because it tests for an existing
certificate with `-s`, and `-s` is true of a directory:

```console
$ ls -ld certificates/grafana.matrix.elysium-key.pem
drwxr-xr-x 2 you you 4096 ... certificates/grafana.matrix.elysium-key.pem
$ make certs ARGS="--host grafana.matrix.elysium --ip 10.0.99.20 --dns grafana"
error: certificates/grafana.matrix.elysium-key.pem already exists — pass --force to replace it
```

`--force` does not get you out of this, and it fails *worse*: it gets past the
guard, `openssl` then cannot write its output to a directory, and because the
script sends `openssl`'s stderr to `/dev/null` the run dies with no message at
all — it prints `issuing …` and exits 1.

Remove the directories first — `rmdir` rather than `rm -rf`, since it refuses
anything non-empty and these should be empty:

```bash
rmdir certificates/*.pem
```

Then issue them from step 1.

## Also worth knowing

**This root cannot have an intermediate**, and that is a property rather than
an omission: `pathlen:0` is what keeps a leaf key lifted from Grafana from
ever signing anything else. It is also why the sensitive tier's step-ca is a
root of its own instead of sitting beneath this one — a decision made after
the alternative was built and measured to fail
([ADR-0037](../adr/0037-give-the-sensitive-tier-its-own-root-and-issue-beneath-it-over-acme.md)).
Lifting it means `--ca --force`, re-issuing every leaf, and re-trusting the
new `ca.pem` on every device that holds the old one — the table in
[step 4](#4-trust-the-ca-where-you-need-it--and-write-down-where) is that
list. A re-mint also starts `CaKeyBackupUnproven` the same minute: the new
key has no offline copy until you make one
([`back-up-the-ca-key.md`](back-up-the-ca-key.md)).

The CA key is **not** passphrase-protected, which is a deliberate trade. A
passphrase is what made the previous leak survivable, but it also makes every
issuance interactive — which is how a lab ends up with one ancient certificate
nobody dares reissue. The exposure is bounded instead by the key never becoming
a tracked file and never leaving this host except as one offline copy, on the
medium that holds the age key's, proved on the same ninety days
([`back-up-the-ca-key.md`](back-up-the-ca-key.md)). To change that, add
`-aes256` to the CA key generation in [`gen-certs.sh`](../../scripts/gen-certs.sh)
and accept the prompt on every issue.
