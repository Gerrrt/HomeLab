# Sensitive stack

[![host: trinity](https://img.shields.io/badge/host-trinity-30363d?style=plastic)](../../docs/network.md#winterfell--vlan-99--management)
[![VLAN 99: Winterfell](https://img.shields.io/badge/VLAN%2099-Winterfell-f85149?style=plastic)](../../docs/network.md#winterfell--vlan-99--management)
![status: live](https://img.shields.io/badge/status-live-2ea043?style=plastic)
[![Caddy](https://img.shields.io/badge/Caddy-1F88C0?style=plastic&logo=caddy&logoColor=white)](https://caddyserver.com)
[![step-ca](https://img.shields.io/badge/step--ca-2b3a8c?style=plastic)](https://smallstep.com/docs/step-ca/)
[![AdGuard Home](https://img.shields.io/badge/AdGuard%20Home-68BC71?style=plastic&logo=adguard&logoColor=white)](https://adguard.com/adguard-home/overview.html)
[![Home Assistant](https://img.shields.io/badge/Home%20Assistant-18BCF2?style=plastic&logo=homeassistant&logoColor=white)](https://www.home-assistant.io)
[![Immich](https://img.shields.io/badge/Immich-4250AF?style=plastic&logo=immich&logoColor=white)](https://immich.app)
[![Paperless-ngx](https://img.shields.io/badge/Paperless--ngx-17541F?style=plastic&logo=paperlessngx&logoColor=white)](https://docs.paperless-ngx.com)
[![Vaultwarden](https://img.shields.io/badge/Vaultwarden-175DDC?style=plastic&logo=vaultwarden&logoColor=white)](https://github.com/dani-garcia/vaultwarden)
[![ntfy](https://img.shields.io/badge/ntfy-317f6f?style=plastic&logo=ntfy&logoColor=white)](https://ntfy.sh)
[![Miniflux](https://img.shields.io/badge/Miniflux-33658a?style=plastic)](https://miniflux.app)
[![Memos](https://img.shields.io/badge/Memos-4b5563?style=plastic)](https://usememos.com)
[![Mealie](https://img.shields.io/badge/Mealie-E58325?style=plastic&logo=mealie&logoColor=white)](https://mealie.io)
[![linkding](https://img.shields.io/badge/linkding-5856e0?style=plastic)](https://github.com/sissbruecker/linkding)
[![Actual](https://img.shields.io/badge/Actual-6B46C1?style=plastic&logo=actualbudget&logoColor=white)](https://actualbudget.org)
[![Wealthfolio](https://img.shields.io/badge/Wealthfolio-111827?style=plastic)](https://wealthfolio.app)
[![Stirling-PDF](https://img.shields.io/badge/Stirling--PDF-b91c1c?style=plastic)](https://github.com/Stirling-Tools/Stirling-PDF)
[![Glance](https://img.shields.io/badge/Glance-4b5563?style=plastic)](https://github.com/glanceapp/glance)
[![Mosquitto](https://img.shields.io/badge/Mosquitto-3C5280?style=plastic&logo=eclipsemosquitto&logoColor=white)](https://mosquitto.org)
[![ring-mqtt](https://img.shields.io/badge/ring--mqtt-1c9ad6?style=plastic)](https://github.com/tsightler/ring-mqtt)

ADR-0008's sensitive tier — the household's password manager, photos, documents
and home automation — on `trinity` (`10.0.99.40`, Winterfell / VLAN 99), the
ProDesk 600 G4 that [ADR-0034] made the tier's host after the firewall restore
was rehearsed on it. **Deployed there since 2026-09-28**, built by
[`build-the-sensitive-tier-host.md`](../../docs/runbooks/build-the-sensitive-tier-host.md)
under [#404]. It was authored ahead of the hardware, the way `stacks/lab` was, and
the first start found five things that the file could not show; the sections
below carry each of them. **It holds real data since 2026-09-28** — Immich's
first 615 photographs, which arrived before the off-estate copy that #404 step
10 then gated them on. [ADR-0122] has since dropped that copy;
[*What backs Immich up*](#what-backs-immich-up-and-what-does-not-yet) says
what that leaves exposed.

```bash
make up STACK=sensitive
```

| Service | Image | Port | Purpose |
| --- | --- | --- | --- |
| caddy | `caddy` | 443 (https) | The tier's published HTTPS port. Terminates TLS, routes by name to every service behind it ([#129]) |
| step-ca | `smallstep/step-ca` | *internal* (9000) | The tier's certificate authority — a root of its own with an intermediate beneath it, issuing to Caddy over ACME ([#130], [ADR-0037]) |
| home-assistant | `ghcr.io/home-assistant/home-assistant` | *internal* (8123) | Home automation, and what the `99 → 20` rule exists for — one pass, to the Hue bridge, scoped by [ADR-0035] ([#134]) |
| adguard | `adguard/adguardhome` | 53 (dns), on `10.0.99.40` only | The house's DNS filter, and since 2026-09-28 the **only** forwarder behind Unbound on `morpheus` ([ADR-0055], which replaces the fallback half of [ADR-0010]). It is never a client-facing resolver, and if it stops, outside names stop for the whole house. The one port besides Caddy's, published to the firewall's forwarder and the blackbox prober and answered for nothing else; the UI is behind Caddy at `adguard.matrix.elysium` ([#135]) |
| immich-server | `ghcr.io/immich-app/immich-server` | *internal* (2283) | The photo library — API and job workers in one container, reached as `https://immich.matrix.elysium` through Caddy ([#132]) |
| immich-machine-learning | `ghcr.io/immich-app/immich-machine-learning` | *internal* (3003) | Smart search, face detection and OCR for the server above. Behind the `ml` profile, on by default ([#132]) |
| immich-db | `ghcr.io/immich-app/postgres` | *internal* (5432) | Immich's Postgres, with VectorChord preloaded, on the internal SSD ([#132]) |
| immich-valkey | `valkey/valkey` | *internal* (6379) | Immich's job queue. Nothing durable — a tmpfs, rebuilt from the database on restart ([#132]) |
| paperless | `ghcr.io/paperless-ngx/paperless-ngx` | *internal* (8000) | The document archive: scan, OCR, index. On this tier by content — tax returns, passports, medical records — and the service [ADR-0023] classes as *durable* ([#133]) |
| paperless-db | `postgres` | *internal* (5432) | Paperless-ngx's own database. Metadata about documents; the documents themselves are files under `paperless-media` |
| paperless-broker | `valkey/valkey` | *internal* (6379) | Paperless-ngx's task queue and cache — the one archived volume in this stack whose loss costs nothing |
| vaultwarden | `vaultwarden/server` | *internal* (8080) | The operator's password manager, with the household's shared collections beside it as a convenience copy (their recovery path is hosted Bitwarden, below), at `https://vaultwarden.matrix.elysium` — Bitwarden's own clients and extensions, pointed at that URL ([#131]) |
| memos | `neosmemo/memos` | *internal* (5230) | The household's quick notes, at `https://memos.matrix.elysium`. Notes, not documentation — the second service beyond [ADR-0008]'s nine, by [ADR-0059] ([#145]) |
| ntfy | `binwiederhier/ntfy` | *internal* (8080) | Where the estate's alerts arrive: Alertmanager on `prometheus` publishes to `https://ntfy.matrix.elysium` and the phones subscribe there. Deny-all, three declared users ([#136]) |
| miniflux | `miniflux/miniflux` | *internal* (8080) | The household's feed reader at `https://miniflux.matrix.elysium`, and the tier's first service beyond ADR-0008's nine ([ADR-0057], [#147]). It polls every subscription on a timer, so it is a steady source of outbound traffic from VLAN 99 |
| miniflux-db | `postgres` | *internal* (5432) | Miniflux's own database: subscriptions, read state, stars and entries |
| mealie | `ghcr.io/mealie-recipes/mealie` | *internal* (9000) | The household's recipes, meal plans and shopping list at `https://recipes.matrix.elysium`. Beyond ADR-0008's nine, decided by its own ADR, and deployed 2026-09-29 ([#146], [ADR-0060]) |
| linkding | `sissbruecker/linkding` | *internal* (9090) | The household's bookmarks, at `https://links.matrix.elysium`. One SQLite file, one account, no second factor. The fourth service beyond ADR-0008's nine ([ADR-0061], [#144]) |
| actual | `actualbudget/actual-server` | *internal* (5006) | The household's budget at `https://actual.matrix.elysium`: the sync server for Actual's local-first clients, password login only, no bank sync. The fifth service beyond ADR-0008's nine, after Miniflux, Memos, Mealie and linkding, by [ADR-0062] ([#142]) |
| wealthfolio | `wealthfolio/wealthfolio` | *internal* (8088) | The household's investments and net worth at `https://wealthfolio.matrix.elysium`: holdings, buy and sell activity, dividends and performance. One password, its database encrypted under a key kept with the backups, Connect, the AI assistant, addons and custom price providers off, and MCP on for the household's own tools ([ADR-0220]). The seventh service beyond ADR-0008's nine, by [ADR-0177] ([#2059]) |
| stirling-pdf | `stirlingtools/stirling-pdf` | *internal* (8080) | The household's PDF editor at `https://pdf.matrix.elysium`: merge, split, sign, OCR, convert, so that none of it goes through a website. Keeps nothing, and its documents live only in memory ([#143], [ADR-0063]) |
| glance | `glanceapp/glance` | *internal* (8080) | The operator's start page at `https://start.matrix.elysium`, a page per subject: the estate's state as Prometheus sees it, maintenance, feeds, video, scores and markets. `https://home.matrix.elysium` serves the same Glance since [ADR-0217] retired the household's page. Keeps nothing ([ADR-0098], [ADR-0100]) |
| mosquitto | `eclipse-mosquitto` | *`mqtt` network only* (1883) | The MQTT broker the Ring Alarm reaches Home Assistant through. On an internal network of its own that only Home Assistant and ring-mqtt join, two users, an ACL, nothing on disk ([ADR-0104]) |
| ring-mqtt | `tsightler/ring-mqtt` | *none* | The bridge from Ring's alarm websocket to that broker: the base station, its sensors, keypads and arming, with Home Assistant discovery. Alarm devices only; the cameras stay the core Ring integration's. Signed in once by [`connect-the-ring-alarm.md`](../../docs/runbooks/connect-the-ring-alarm.md) ([ADR-0104]) |

Twenty-four services. Two are plumbing; Home Assistant and Vaultwarden are the first
household services and the shape every later one takes; AdGuard is the one the
household uses without ever knowing it; four are Immich, the service [ADR-0008]
names as the price of putting the tier on Winterfell at all; three are
Paperless-ngx, the archive of what the household cannot get back; ntfy is the one the
estate uses, to tell the operator what is wrong with the rest; two are
Miniflux, the first of the tier extras, decided by an ADR of its own before it
was written here; Memos is the second; Mealie is the third, the one the
household is meant to open for its own sake; linkding is the fourth; Actual
is the household's budget, the fifth; and Stirling-PDF, the sixth, is the one
that keeps nothing; Wealthfolio, the seventh, is the household's investments; Glance is the operator's start page,
the one place here that shows up and down ([ADR-0098]), served at the
household's address too since [ADR-0217] retired their page; and Mosquitto and ring-mqtt
are the Ring Alarm's way into Home Assistant ([ADR-0104]), the first service
that is plumbing for another rather than something anyone opens. What is
absent is as deliberate as what is here:

- **No Prometheus, Loki or Grafana.** The lab has its own because its
  telemetry must never reach VLAN 99 ([ADR-0007]); this host *is* on VLAN 99,
  so it is watched the way `oracle` is — an Alloy agent shipped by
  `scripts/deploy-agent.sh`, pushing to `10.0.99.20`, needing no new rule and
  no new port. The agent is not in this compose file for the same reason it is
  not in the lab's: it is the estate's, from the one `alloy/` directory every
  host's agent comes from. Converge does not deploy it: the agent here is as
  new as the last `deploy-agent.sh` run.
- **No other services planned.** The next one, whenever it comes, arrives as
  Home Assistant, Immich, Paperless-ngx, Vaultwarden, ntfy,
  Miniflux, Memos, Mealie, linkding, Actual, Stirling-PDF and Wealthfolio
  did — and, beyond ADR-0008's nine, after an ADR of its own, as [ADR-0057],
  [ADR-0059], [ADR-0060], [ADR-0061], [ADR-0062], [ADR-0063] and [ADR-0177]
  were for the last seven: a
  service with
  `expose:`, a block in the `Caddyfile`, its name as an alias on Caddy and in the resolver,
  its credential in SOPS where it takes one from outside, and a sentinel for its
  volume in `scripts/backup-volumes.sh`. A service in this file with `ports:`
  of its own is the one thing a review of it should refuse — AdGuard is the
  single argued exception, and `compose.yaml` makes the argument at DIFFERENCE 7
  so that the next one has to be made too.
- **No shared database.** Immich, Paperless-ngx and Miniflux each run a
  Postgres of their own — Immich's needs the vector extension and therefore a different
  image — and one database per service is what lets `backup-volumes.sh`
  attribute every volume to the one service that owns it and stop only that.
- **No Supervisor, no add-ons, no Zigbee coordinator.** Home Assistant
  *Container* has no add-on store, which is why it was chosen: an add-on is a
  second package manager outside `compose.yaml` and outside digest pinning.
  What an add-on would have supplied becomes a pinned service here on the day
  a device needs it. The Ring Alarm was the first, on 2026-10-22: Mosquitto
  and ring-mqtt are the two services the add-on store would have installed,
  pinned and hardened here instead ([ADR-0104]). Nothing else needs one. The
  Hue bridge is its own radio and the speakers are Wi-Fi, and no USB radio
  means where `trinity` sits is not this service's concern.
- **Two custom integrations, and they are ours.** `home-assistant/custom_components/`
  holds `ring_push_guard`, a version-gated patch that keeps Ring's push
  receiver alive. It is for `firebase_messaging` 0.4.5, the push client under
  the Ring integration, which shuts down on a push whose `crypto-key` header
  has two parameters and takes every real-time Ring event with it
  [ADR-0110](../../docs/adr/0110-patch-firebase-messagings-header-parsing-locally-until-upstream-ships-a-fix.md).
  Beside it,
  `pyatv_scan_guard` patches pyatv 0.18.0, whose scan by address asks a
  HomePod only for a service it does not answer, so the Apple TV integration
  cannot add one from another subnet
  [ADR-0113](../../docs/adr/0113-patch-pyatvs-unicast-scan-locally-until-upstream-ships-a-fix.md).
  Both are mounted read-only like the packages and are reviewed here. Neither
  is a HACS channel. Each patch is deleted when its fixed library reaches
  Home Assistant, and its component with it.

## Layout

```text
compose.yaml               twenty-four services, twelve networks, health-gated ordering;
                           Immich's machine learning sits behind the `ml` profile
Caddyfile                  every route the tier serves; validated in CI
home-assistant/            configuration.yaml, packages/ and custom_components/,
                           mounted read-only over the volume Home Assistant
                           writes its state to
.env.example               non-sensitive tunables — edit this, not .env:
                             the library's mount point, and the ML switch
adguard/AdGuardHome.yaml   AdGuard Home's whole configuration, blocklists included
glance/                    Glance's configuration: glance.yml and pages/, each
                           mounted read-only, and assets/icons; validated in CI
                           by its own binary
wall/                      the office wall dashboard (ADR-0119): static HTML,
                           CSS and JS, served by Caddy at wall.matrix.elysium
kingdom/                   the kingdom map (ADR-0235): every machine as a
                           building, served by Caddy at kingdom.matrix.elysium,
                           and the watch room that replays attacks (ADR-0237)
ntfy/server.yml            ntfy's settings; its users and access list come from SOPS
ntfy/templates/            message templates, mounted read-only
stirling-pdf/smoke.sh      proves the PDF engine works, not just its status endpoint;
                           run by check_hardened_boot.sh (#143)
mosquitto/                 the broker's config and ACL, mounted read-only, and a
                           smoke.sh that signs in as both users (ADR-0104)
ring-mqtt/smoke.sh         proves ring-mqtt reads its config under its hardening
wealthfolio/smoke.sh       proves the password hash signs in, the database is
                           encrypted, and the key is out of the server's environment
consume/                   untracked: drop a scan here and Paperless-ngx imports
                           and deletes it. Created by render-config.sh
export/                    untracked: where document_exporter writes. Likewise
```

Secrets are `secrets/sensitive.sops.yaml`, encrypted to this stack's own rule
in `.sops.yaml` — `trinity`'s key opens this file and nothing else of the
estate's (`secrets/sensitive.example.yaml` says why, and lists every key).
Run `make secrets-edit STACK=sensitive` from a `git worktree`, not from the
deployment checkout. An edit waiting for its pull request leaves that checkout
dirty, and the hourly `converge-sensitive` refuses until it is clean
([`converge-the-host.md`](../../docs/runbooks/converge-the-host.md), *The tree
is dirty*). The one file under
`certificates/` this stack reads is `tier-ca.pem`, the tier's root
certificate, written by `make tier-ca ARGS="--install …"` from the bundle
minted on the monitoring host; every leaf is obtained from step-ca at run
time and lives in Caddy's `/data` volume, never on disk here.

## Things worth knowing before editing

- **Caddy runs as root with one capability**, where a non-root user is the
  estate's default. `compose.yaml` measures why — the image's `/data` and
  `/config` are root-owned and a named volume inherits that — and names the
  command that re-checks the premise when the image moves. `cap_drop: [ALL]`
  plus `no-new-privileges` is what makes it acceptable; do not add capabilities
  to make something else work. step-ca keeps the same one capability for a
  different, also measured, reason: its binary ships with the
  `NET_BIND_SERVICE` file capability, and the kernel refuses to exec such a
  file against a bounding set without it — the first boot failed on
  `operation not permitted` before the process existed. It still runs as
  `1000:1000`.
- **No admin API.** `admin off` in the `Caddyfile` means a routing change is
  `make up STACK=sensitive`, which recreates the container, not `caddy reload`.
  The socket would have been unauthenticated and on the same network as every
  service it fronts.
- **step-ca is a CA of the tier's own, and its tree is not made here.** Not
  an intermediate beneath the estate's CA, which this file once claimed: that
  root carries `pathlen:0`, and a leaf beneath any intermediate of it fails
  `path length constraint exceeded` — measured, and decided in [ADR-0037].
  `make tier-ca ARGS=--mint` on the monitoring host mints the root and
  intermediate in this image and writes a bundle *without the root key*;
  `make tier-ca ARGS="--install …"` here populates the `step-ca-data` volume
  from it and writes `certificates/tier-ca.pem`. The image's entrypoint will
  not start without `config/ca.json`, and `DOCKER_STEPCA_INIT_*` is never
  set, because either would mint a root of its own. The key password is
  `STEPCA_PASSWORD` in SOPS, written to a private tmpfs at start and nowhere
  on disk. [`build-the-tier-ca.md`](../../docs/runbooks/build-the-tier-ca.md)
  is the procedure.
- **Every certificate is obtained over ACME, and every name is also an
  alias.** The `Caddyfile`'s `cert_issuer acme` block points at step-ca's
  directory and trusts the tier's root; leaves are seven days and Caddy
  renews them. step-ca validates the `tls-alpn-01` challenge by dialling the
  requested name on 443 from inside the compose network, so a name served in
  the `Caddyfile` must also appear under the `caddy` service's network
  `aliases` in `compose.yaml` — one line each, added together. A name with a
  block and no alias fails its first issuance with a DNS error at the CA.
- **The phones have to trust the tier's root.** The mobile app is the whole
  reason Immich was chosen over PhotoPrism ([#132]), and it talks to
  `https://immich.matrix.elysium` on a certificate a phone has never heard
  of. `certificates/tier-ca.pem` — the tier's root, not the estate's
  `ca.pem`, which vouches for nothing here ([ADR-0037]) — goes onto each
  phone as a user-installed root before the app is pointed at the server.
  The phone downloads it from `https://home.matrix.elysium/tier-ca.crt`,
  one of the `Caddyfile`'s three static routes (the wall and the kingdom map are the others), past a one-time browser warning —
  which is why its SHA-256 fingerprint is compared on the phone against the
  operator's copy before anything is pointed at the tier;
  Android's Immich app honours a user root, iOS needs the profile installed
  and then *enabled* under Certificate Trust Settings, which is the step
  people miss ([`build-the-tier-ca.md`](../../docs/runbooks/build-the-tier-ca.md)
  §6). Nothing about this changes when a leaf renews — the root is the same
  one.
- **Immich runs as the deploying user, and the library disk has to be owned
  by that user.** `immich-server` carries `${RENDER_UID}:${RENDER_GID}` the
  way Alertmanager does in the estate's stack, and writes only under
  `IMMICH_UPLOAD_LOCATION`; the format-and-chown of the USB disk is [#404]'s
  step, done once when the disk is prepared. The machine-learning container
  is the exception and runs as root with every capability dropped, for the
  measured reason `compose.yaml` gives: its image has no `/cache`, so the
  volume mounted there is created root-owned and nothing else could fetch a
  model into it. Both run read-only; the three places the two images write
  outside their volumes were found by running them, not by reading, and each
  is a `tmpfs` or an environment variable in `compose.yaml` with the finding
  beside it.
- **Machine learning is not on `sensitive`.** Its `/predict` has no
  authentication, and it decodes whatever image it is sent, in any format
  Pillow knows. So it joins only `immich-ml`, an internal network it shares
  with immich-server alone, and `immich-ml-egress`, its own way out for a
  model fetch. No other service here can reach port 3003 ([#978]).
- **The database and the job queue are not on `sensitive` either.**
  immich-valkey has no password, and the jobs in it are what the server's
  workers carry out, `FileDelete` among them, which unlinks the paths it is
  given. immich-db and immich-valkey join only `immich-backend`, an internal
  network shared with immich-server alone, with no egress network because
  neither fetches anything ([#1377]).
- **Machine learning is on, bounded, and one line from off.** `.env.example`
  sets `COMPOSE_PROFILES=ml`; blank it and `make up` starts twenty-three
  services instead of twenty-four. [#132] asked for the option because the ML is the most
  memory-hungry thing that will run in the estate, and [ADR-0034] chose a
  32 GB host over an N100 partly so that it need not be taken. A 4 GiB
  ceiling is what makes running it before there is data acceptable. If it
  is switched off, disable machine learning under *Administration ›
  Settings* too, or every upload queues jobs against a container that is not
  there.
- **The database password is set once.** Postgres reads `IMMICH_DB_PASSWORD`
  when it initialises its volume and never again; the server reads it on
  every connection. Rotating it in `secrets/sensitive.sops.yaml` therefore
  changes what the server sends and not what the database expects — `ALTER
  USER` inside the container is the other half, and `secrets/sensitive.example.yaml`
  says so beside the key.
- **80 is not published.** ADR-0012: a port is published when something
  off-host consumes it, and nothing consumes 80 — browsers on Hicks type
  `https`, and ACME's `tls-alpn-01` challenge runs over 443; the provisioner
  accepts no other challenge, and the `Caddyfile` disables the redirect
  listener Caddy would otherwise open on 80. A redirect is a later choice,
  made in `.env.example`, `compose.yaml` and the `Caddyfile` together.
- **Every routed name needs a host override.** `homeassistant.matrix.elysium`
  — and each name after it, `vaultwarden.matrix.elysium` included — has to be
  in `morpheus`'s resolver, pointed at `10.0.99.40`
  ([`add-a-host-override.md`](../../docs/runbooks/add-a-host-override.md)) —
  a name the resolver does not know never arrives. The certificate side is
  the alias bullet above, not a SAN: there is no leaf to put one on.
- **Home Assistant is an ordinary member of the network, not `network_mode:
  host`.** Upstream's example uses host networking and `privileged` for
  discovery and USB. Discovery is mDNS and SSDP, which are link-local, and
  every device it controls is on Skids, a VLAN away — nothing on 20 would be
  found from 99 however the container were attached. Devices are added by
  address, through the one pass [ADR-0035] writes down. It runs with every
  capability dropped, a read-only root and two tmpfs mounts, as root because
  the image has no other mode; `compose.yaml` numbers the differences.
- **Home Assistant's credentials are not in SOPS, and cannot be.** The Hue
  application key, the Ring token and everything else a config flow produces
  are written by Home Assistant into `/config/.storage`, inside the
  `home-assistant-config` volume. Nothing this repository renders can hand
  them in, so the volume is where the tier's most numerous credentials live,
  protected by [#404]'s disk-encryption decision and by the encrypted volume
  archive rather than by SOPS. [ADR-0035] records the deviation. A long-lived
  access token minted for another service goes in *that* service's SOPS file
  — the one that exists is `WALL_HA_TOKEN`, the `wall` user's, which Caddy
  uses for the wall page (below) — and TOTP is enrolled at first login, as [ADR-0022]'s
  floor requires. It is enrolled on the owner account since 2026-09-28.
- **Automations are YAML in `home-assistant/packages/`, not the UI editor.**
  `configuration.yaml` is mounted read-only from this directory and loads the
  packages directory beside it; there is no `automations.yaml`, because the
  UI editor's include fails hard on a file that does not exist and the file
  is one Home Assistant writes rather than one this repository ships. The
  packages README says the rest. Integrations and devices are still added
  through the UI: a config flow has no YAML form.
- **Home Assistant's HTTP settings are seeded into its volume, not written in
  `configuration.yaml`.** Since 2026.9 they live in `.storage/http`. A YAML
  `http:` block is imported once, as a *pending* config that reverts to
  defaults unless an admin promotes it within five minutes, and from 2027.2 it
  is not read at all. The defaults trust no proxy. So the store is written
  before Home Assistant's first start by `scripts/seed-ha-http.sh`, which
  `make up STACK=sensitive` runs first. It writes the *stable* slot with
  `pending` empty, which Home Assistant runs as-is: no trial, nothing to
  promote. It builds the file in the pinned image, from Home Assistant's own
  schema and store version.
  - **A fresh volume is seeded.** Proved 2026-09-29 against the real
    `compose.yaml` under a throwaway project: a request with
    `X-Forwarded-For` from `172.28.99.2` got `302`, from `.3` got `400`, and
    an unseeded control got `400` from both.
  - **An existing store is never overwritten.** A restored volume brings its
    own `.storage/http` back, and a live one may have been changed in the UI.
    `make up` only checks it, and warns if it does not trust Caddy.
  - **`scripts/seed-ha-http.sh --check`** reads it without changing anything.
  - **`--force`**, with Home Assistant stopped, rewrites it. That is the fix
    for the one symptom this prevents: `400: Bad Request` on
    `homeassistant.matrix.elysium`, with *"your HTTP integration is not set-up
    for reverse proxies"* in its log, as on `trinity`'s first start on
    2026-09-28.
- **Caddy has a fixed address, `172.28.99.2`, for one reader.** Home
  Assistant's `trusted_proxies` names the proxy it will believe
  `X-Forwarded-For` from, and a Docker-assigned address is not a name.
  `seed-ha-http.sh` reads the address from `compose.yaml`'s one `ipv4_address:`, so
  the two cannot drift. The
  network's subnet is fixed for that one line and nothing else. Its
  `ip_range` keeps Docker's own assignments in `.128` and up, because Caddy
  starts last and on 2026-09-28 found `.2` already taken by Vaultwarden.
- **AdGuard's configuration is the tracked file, every time.** `compose.yaml`
  copies `adguard/AdGuardHome.yaml` into a tmpfs on each start, with the admin
  hash substituted from `ADGUARD_ADMIN_PASSWORD_HASH`. A blocklist enabled in
  the UI is enabled until the next restart; the one that lasts is a commit —
  the same rule the estate's dashboards live by ([ADR-0004]). Two settings in
  that file are the ones to know before touching it: `ratelimit: 0`, because
  every query arrives from one address and the default 20 qps would throttle
  the whole house; and `allowed_clients`, which is `morpheus` and the blackbox
  prober on `prometheus` and drops everything else without a reply.
- **The admin password is a bcrypt hash, made once.** `make hash-password`
  prompts for it — never an argument, never in history — and the hash is what
  goes into `secrets/sensitive.sops.yaml`. AdGuard cannot carry a second
  factor ([ADR-0022]), which `security.md` already records.
- **Port 53 is published on `10.0.99.40`, not `0.0.0.0`.** `.env.example`
  says why: the host's own stub resolver holds `127.0.0.53:53`, and a wildcard
  bind fails on it. The forwarder edit on `morpheus` that makes any of this
  matter is [`forward-dns-to-adguard.md`](../../docs/runbooks/forward-dns-to-adguard.md),
  and it is the whole client-side change.
- **`trinity` converges this stack on a timer, as `prometheus` does its own**
  ([#533], [ADR-0021]). `homelab-converge-sensitive` fetches `main` hourly,
  verifies the merge's signature, fast-forwards the checkout on `trinity` and
  runs `make up STACK=sensitive`, so a merged Dependabot bump lands without
  anyone at a shell. It was installed report-only
  (`HOMELAB_CONVERGE_APPLY=0`) and let act by the step in
  [`converge-the-host.md`](../../docs/runbooks/converge-the-host.md#on-trinity).
  It was applying by 2026-12-02, when one of its `make up` runs failed and
  froze the stack (the changelog of that day). `DeployApplyDisabled` fires for
  `trinity` whenever that line is set again. By hand, it is
  `make converge STACK=sensitive`, not `git pull`. The timer is installed with
  the nightly backups by `make install-timers PROFILE=sensitive`, and
  `make validate` on `trinity` fails until both are, and again whenever an
  installed unit no longer matches the repository.
- **Memory limits are set from day one, and now a CPU ceiling too.** [#129]'s
  ask, and the one place this file departs from the lab's reasoning — a proxy
  and a CA have working sets a limit can be stated for without a machine to
  measure. Immich's four began as ceilings over a first boot on the
  monitoring host on 2026-09-09: server 413 to 699 MiB, Postgres 134 to 313,
  machine learning 235 to 340 idle and 1.02 GiB with both models loaded, Valkey
  under 8. Home Assistant's first boot, with no devices, read 316 MiB and 35
  tasks. AdGuard held 95 MiB with two blocklists (433k rules); the third list
  and its daily refresh peaked at 772 MiB, with about 830 the expected worst
  case, and that sets its 1536m. Paperless-ngx's were set before the box existed — `cpus: 4` of
  the ProDesk's six because OCR takes every core it is given for minutes, and
  `3072m` because upstream's floor is 2 GB for the whole install — and were
  first measured on the monitoring host on 2026-09-09 from the pinned images:
  747 MiB working set idle, 825 MiB consuming a one-page 200 dpi scan, 22
  processes. **On `trinity` on 2026-09-28** they held under a synthetic
  backlog — five one-page scans and one of 50 pages, all 300 dpi and
  image-only: a peak of 1716 MiB, no OOM kill, 3.0 cores at the busiest
  minute and 0.2 s throttled in total, 3 min 54 s for the 50 pages, and
  Vaultwarden through Caddy never slower than 19 ms meanwhile. Both limits
  stood. **Re-derived on 2026-11-21** from `container_memory_rss` over the
  TSDB's whole thirty days (2026-10-22 to 11-21), #114's way: Home Assistant
  peaked at 816 MiB, 80 % of its 1g, and went to 1536m. Every other service
  peaked at or under two-thirds of its limit (Immich's server 2046 of 3072,
  AdGuard 954 of 1536, the rest lower), and they stand. The medians and the
  other peaks: Home Assistant 536 median; Immich's server 821 median, machine
  learning 196 and 708, Postgres 7 and 344, Valkey 4 and 8; Paperless 688 and
  692; Stirling-PDF 757 and 868.
- **Caddy joins the operator's group.** It was added when Caddy read a leaf
  key that `gen-certs.sh` writes `0640`: root inside a container that has
  dropped `CAP_DAC_OVERRIDE` is bound by that mode like any other uid, and the
  pinned image died on `key.pem: permission denied` until `group_add` carried
  `RENDER_GID`, the way the estate's Grafana already does ([#131]). No leaf or
  key is mounted now (leaves come from step-ca over ACME), and whether
  anything Caddy still reads needs the group has not been re-measured, so it
  stays until a boot without it says otherwise.

### Paperless-ngx in particular

- **Its database and broker are not on `sensitive`.** The broker is a Valkey
  with no password, and Paperless takes Celery tasks as JSON as well as signed
  pickle, so anything that could open 6379 could queue Paperless's own tasks,
  `empty_trash` with a list of ids among them. Both join only
  `paperless-backend`, an internal network they share with Paperless alone.
  Neither fetches anything, so there is no egress network. Backups read the
  volumes, not a port, and are unchanged ([#1377]).
- **Paperless itself is not on `sensitive` either.** It reaches Caddy, and
  Caddy reaches it, over `paperless-front`, an internal network the two share
  alone, so it has no route out of the house. OCR in `eng` is in the image.
  A language the image does not ship, mail fetching or the update check would
  each need a route declared in `services.yaml` first
  ([#2190](https://github.com/Gerrrt/HomeLab/issues/2190)).
- **It runs as the operator, with nothing left to escalate to.** Upstream's
  rootless form — `user:` set, no `USERMAP_*` — as `${RENDER_UID}`, the uid
  that ran `make up`, with `cap_drop: [ALL]`. Measured on the boot above:
  `CapEff` and `CapBnd` both zero, `NoNewPrivs` set, the migrations and the
  index rebuild ran, a scan dropped into `consume/` was OCR'd to PDF/A and
  deleted afterwards as that uid. That last step is why the uid is the
  operator's: `consume/` is a bind mount owned by whoever runs the stack, and
  a file put there over SSH by that user is removable only by them.
- **`init: false`, twice, in a stack whose default is `init: true`.** The
  estate's reason for a real init as PID 1 is an image whose PID 1 never calls
  `wait()`; Paperless-ngx's PID 1 is s6-overlay, which is an init, and refuses
  to be anything else — with `docker-init` in the slot the container exits at
  once with `s6-overlay-suexec: fatal: can only run as pid 1`. Valkey's
  entrypoint is `tini` for the same reason. One init each is enough.
- **Not `read_only`, on purpose.** OCR renders every page to an image under
  `/tmp/paperless` and the working set scales with the document; a tmpfs there
  is charged to the container's memory limit, so a long scan would arrive as
  an OOM kill instead of a slow consume. What the container writes outside its
  volumes, from `docker diff`: s6's state under `/run/s6` and that scratch
  directory, and nothing else.
- **The ingest path is the existing one.** The web UI and the mobile apps
  upload over 443, on the pass Hicks already has. A backlog goes in over SSH,
  which the same named list carries — `rsync` into `stacks/sensitive/consume/`
  on `trinity` and the consumer picks it up on inotify. No share is exported
  and no port is published for it, and a scanner's scan-to-folder would need
  both: [#133] flags that as a device with hard-coded credentials on this
  segment, worth its own decision before it is a `ports:` line here.
- **The superuser is created from the environment, once.** `PAPERLESS_ADMIN_USER`
  in `.env.example` and its password in SOPS, the `GRAFANA_ADMIN_*` shape. The
  variable never changes an existing account, so a rotation is done in the UI
  first and recorded in SOPS after. **Enrol TOTP on that account at first
  login** — Paperless-ngx carries its own, under the user's profile in the
  web UI — before a single real document arrives; that is [ADR-0022]'s floor
  for this service, and it is the floor the SSO deferral rests on.
- **Storage is not the constraint; the photo library is.** A scanned page is
  a few hundred kilobytes, stored twice — the original and a PDF/A copy — plus
  a thumbnail, so ten thousand pages is on the order of 5–10 GB. The ProDesk's
  512 GB holds that many times over; ADR-0034's second drive is for Immich.

### Backing Paperless-ngx up

An OCR index can be rebuilt; the originals cannot. `backup-volumes.sh` covers
both halves [#133] asks for, and it needed two things to do so: an entry per
volume in its sentinel table — the string that proves an archive holds *that*
volume, read off the volumes after the boot above — and one for every other
volume in this stack, none of which had one, so a stack backup here refused
on the first of them — [#428]'s first half, landed the same day as its second,
the age recipient the script picks, which [#131] moved to the stack's own
secrets file. On `trinity`:

```bash
STACK=sensitive make backup
```

That stops the three Paperless containers, archives `paperless-media` (the
originals, the PDF/A copies, the thumbnails — the part that cannot be
rebuilt), `paperless-db-data` (the database: tags, correspondents, every
document's metadata), `paperless-data` (the index and the classifier, both
rebuildable) and `paperless-broker-data` (the queue, disposable), verifies
each by its sentinel, and starts them again. A restore is
[`restore-the-sensitive-tier.md`](../../docs/runbooks/restore-the-sensitive-tier.md);
the Postgres sentinel carries the major version in its path, so a bump from 18
has to move it, loudly.

The version-portable form is the exporter — `docker compose exec paperless
document_exporter ../export`, into `export/` — which writes every document with
a `manifest.json` that a fresh install of the *same* version re-imports.
Upstream is explicit that an export does not cross versions, so it is the
form to keep for a move between installs rather than the form to rely on
across an upgrade.

One thing this does **not** do, stated rather than implied. It is
scheduled: `homelab-backup-sensitive` runs it nightly on `trinity` and copies
each set to `oracle` ([#404] step 9). But **nothing here is a copy outside the
house**, and none is planned: [ADR-0122] dropped the household copy that
[ADR-0023] required and [ADR-0073] built. A loss of the house loses the
documents.

## Vaultwarden

The vault, and the service [#131] was mostly not about deploying: *"a
password vault
is the one service here where 'it is running' and 'it is recoverable' are
entirely different claims, and only the second one counts on the day it
matters."* What the service does is in `compose.yaml`; what has to be true
around it is here.

- **Every capability dropped, and root.** The same measurement Caddy records —
  `/data` is root-owned in the image and a named volume inherits it — with one
  difference: `ROCKET_PORT` is `8080`, so there is no privileged bind and
  nothing to keep. Started under exactly the compose file's options before this
  was written: healthy, `/alive` and `/admin` answering, nothing written outside
  `/data`, under 10 MiB resident.
- **Sign-up is off from the first start.** [#131] said "after the two accounts
  exist"; there is no such window. Accounts are created by invitation from
  `/admin`, and with no SMTP configured the invited address registers itself at
  the vault — so no SMTP credential exists to protect, and nothing on Hicks can
  ever open an account of its own.
- **The admin token is a hash.** `VAULTWARDEN_ADMIN_TOKEN` in SOPS is an
  Argon2id PHC string, so `docker inspect` shows a hash where on Grafana it
  shows the password. Generate it from the pinned image, on any machine with
  docker:

  ```bash
  docker run --rm -it --network none "$(COMPOSE_FILE=stacks/sensitive/compose.yaml ./scripts/image-for.sh vaultwarden)" /vaultwarden hash --preset owasp
  ```

  The string is five `$`-delimited fields, and compose reads a `$` in `.env`
  as a variable reference — written raw, the value reaches the container as
  `=19=65540,t=3,p=4` behind five warnings `make up` scrolls past.
  `render-config.sh` doubles every `$` on the way in; that was latent for every
  secret it writes, a Grafana password with a `$` in it included, and is fixed
  for all of them. The token itself is held nowhere in the estate. Keep it with
  the operator's other credentials: it is precisely the thing this vault cannot
  hold for you.
- **The name has its own certificate, and needs a host override.** The browser
  checks the certificate's SANs before Caddy sees a Host header, and
  `vaultwarden.matrix.elysium` gets a leaf of its own from step-ca because it
  is a site block in the `Caddyfile` and an alias on Caddy in `compose.yaml`
  (the alias bullet above). What it still needs from outside this stack is
  the host override
  ([`add-a-host-override.md`](../../docs/runbooks/add-a-host-override.md)).
- **TOTP on both accounts at first login.** [ADR-0022]'s floor — the thing
  [ADR-0008] offered *in place of* SSO, and the one service in the tier where
  that substitute exists and matters most. Settings → Security → Two-step login
  in the web vault, and the recovery code goes where the admin token goes.
- **What goes where inside it** — folders, the `Household` organization and
  its collections, and who sees which — is
  [`organize-the-vault.md`](../../docs/runbooks/organize-the-vault.md).
- **Before it holds anything real, three things fall due at once**, and they
  are the same moment observed three times:
  1. A verified restore — [`restore-the-sensitive-tier.md`](../../docs/runbooks/restore-the-sensitive-tier.md),
     which also records what has already been rehearsed and what has not.
  2. [ADR-0022]'s decision recorded: an identity provider, or the deferral
     re-accepted with reasons.
  3. [ADR-0023]'s *Independent* class met: the household's own credentials
     recoverable without this vault, and opened once from the other person's
     device without the operator present. The recommendation there is that the
     family's vault is hosted Bitwarden and this one keeps the operator's.

  All three are met. Immich's restore was rehearsed on the host on
  2026-09-28 and 09-29; Vaultwarden's was rehearsed with a seeded account on
  the monitoring host on 2026-09-09, not on `trinity` (the restore runbook's
  *What is proven, and what is not*). ADR-0022's record is
  [ADR-0075](../../docs/adr/0075-re-accept-the-sso-deferral-once-the-tier-holds-real-data.md),
  and the *Independent* test passed by 2026-11-21 on the recommended route:
  the household's credentials are in hosted Bitwarden, and the other person
  opened them from their own device and account without the operator. That
  closed [#404].

## Memos

The household's notes, and the second *Tier extras* service —
[ADR-0059] decided it before it was written. What the service does is in
`compose.yaml`; what has to be true around it is here.

- **Notes, not documentation.** Nothing about rebuilding or recovering the
  estate lives in Memos as its home; `docs/` is that, and [#124] is a `docs/`
  problem. A note on `trinity` is exactly as down as `trinity` is.
- **Not root, and no capabilities.** The image's data directory is
  `10001:10001`, so it starts as that uid and skips the entrypoint's `chown`
  and `su-exec`. Measured on the pinned image with exactly the compose file's
  options: healthy on `/healthz`, a user created, an upload stored, 15 MiB
  resident.
- **Close registration at first login.** The first account registered becomes
  the admin, and sign-up is a setting in the database rather than the
  environment, so it cannot be closed from this file. Register the admin at
  `https://memos.matrix.elysium`, then as that admin set *disallow user
  registration* in the instance's general settings before anything else. The
  household's accounts are created from the admin settings after that. Check
  it held, on `trinity` — the setting is readable without logging in, and the
  line should contain `"disallowUserRegistration":true`:

  ```bash
  docker exec sensitive-memos wget -qO- http://127.0.0.1:5230/api/v1/instance/settings/GENERAL
  ```

- **Password only.** Memos has no TOTP. [ADR-0022] records the tier's other
  services without one, and [ADR-0059] puts Memos beside them.
- **Not one file.** The database is WAL-mode — while it runs, a fresh
  `memos_prod.db` is a 4 KB header and everything else is in the `-wal`, which
  a clean stop checkpoints back — and attachments are files under `./assets`.
  The backup names all three.
- **Durable, under [ADR-0023].** The class required an off-estate copy
  before real notes, until [ADR-0122] dropped that requirement. It holds real
  notes since 2026-10-22, the household's shared plan, which also lives
  outside the estate, so this is not its only copy. What backs it up
  is the nightly volume set on `oracle`, age ciphertext, off-host and not
  off-estate, and [ADR-0122] says that is all there will be.
- **Two admins, and the settings that came with the first real notes**
  (2026-10-22), all in the database and none in this file: public access
  off, so a signed-out visitor gets nothing; the content length limit at
  32768 bytes; a Space for the plan; *Protected* as both accounts' default
  visibility. In the image pinned then, only a memo's author or an instance
  admin could edit a memo, which is why the household's second account is an
  admin. That has not been re-checked on the image pinned now.

## The household's address

`https://home.matrix.elysium` is the one address on this tier that people
who are not the operator are given. It was Homepage ([#137]), then Glance's
*Household* page ([ADR-0103], [ADR-0205]), until [ADR-0217] retired that page
with the Garrett page: two more tabs made the start page more cluttered, not
more useful.

- **The name now serves the same Glance** as `start.matrix.elysium`, so the
  household lands on its Home page. The tier's root certificate is still a
  download at `/tier-ca.crt` on the same name, for a household phone
  ([`build-the-tier-ca.md`](../../docs/runbooks/build-the-tier-ca.md)).
- **Probed.** The blackbox target `household-page` still asks
  `https://home.matrix.elysium/api/healthz`, which is Glance's health through
  that name.

## Glance

The operator's start page, at `https://start.matrix.elysium` — what the
browser opens to ([ADR-0098], [ADR-0100]). One page per subject,
each a file under `glance/pages/` and a tab along the top, so none carries
everything:

- **Home** (`home.yml`): the ticker strip, search, bookmarks, the time and
  weather, the week's meals from Mealie, the estate in brief with the
  fullest disk, the year and a random fact. Short on purpose.
- **Read** (`read.yml`): Following, each item marked with its feed's icon
  and a colour and label for its Miniflux category; the Reddit tabs, Hacker
  News, Lobsters and trending repositories.
- **Listen** (`listen.yml`): the podcasts in `GLANCE_PODCASTS`, one card per
  show, three to a row, each with that show's few newest episodes.
- **Watch** (`watch.yml`): the YouTube tabs at full width, as a grid.
- **Sports** (`sports.yml`): the teams in `GLANCE_TEAMS`, each with its
  record, last result and next game, and the table each sits in; and NBA,
  NFL, MLB and NHL scores from ESPN.
- **Markets** (`markets.yml`), wide, in three columns: the operator's funds
  (the TSP L 2060 fund with a year's sparkline; the 401(k) fund's
  mutual-fund twin, LIZKX, likewise; and the 529 portfolio's unit value, day
  and year, with a sparkline from the history that
  `glance/apps-script/record-529.gs` keeps); the full
  ticker list with charts and the day's market news; and Yahoo's most
  active, gainers and losers.
- **Homelab** (`homelab.yml`): a headline strip, the Estate panel with
  what needs you, what fired in the last 24 hours, uptime badges, hosts,
  every console by category, the Assurance card, the VMs on each
  hypervisor (Saruman's, and gandalf's range on a card of its own), when each
  stack was last deployed, and the changes merged to
  `main` most recently, less the dependency bumps.
- **Network & Storage** (`network.yml`): traffic per VLAN and at the WAN, the
  last speed test, pools, and a row per drive with its SMART verdict,
  temperature, wear and age, and the UPS.
- **Maintenance** (`maintenance.yml`): every scheduled job against its
  allowed age (backups and the off-site copy among them), the open
  `security` issues, pending updates and reboots with each host's patch
  ring and when it runs, the VEX statements that lapse within 30 days and
  when the next game day is due (*Due soon*), certificates by days left,
  whether Glance itself is behind its latest release, and upstream releases.
  The rings, lapse dates and game days are in no metric: `make docs` writes
  them to `wall/maintenance.json` from the repository
  (`scripts/maintenance_facts.py`), the wall's Caddy serves it with the
  page, and Glance fetches it inside each template, so without it the card
  says so and the rest still shows.
  The Glance release check and the releases list, like Homelab's recent
  changes, send
  `GLANCE_GITHUB_TOKEN`, a token with no permissions, so they are not limited to the 60 requests an hour GitHub
  gives the house's address.

`glance.yml` holds what they share: the server, the theme, and the
`&prometheus`, `&alertmanager`, `&fever`, `&hosts` and `&meals` anchors the
pages merge in. A new page
is a file under `pages/`, an `$include` line in `glance.yml` and a mount in
`compose.yaml`.

- **The estate, as Prometheus sees it.** The *Estate* panel asks the reader
  proxy on `prometheus` three things with the estate's reader token:
  the firing alerts, every blackbox probe (`min by (name, host)
  (probe_success)`) and every `up` series. That covers every VLAN, including
  the ones `trinity` cannot reach, and it agrees with Grafana because it is
  the same data. Alerts come first: a host that stops pushing leaves no `up`
  series to be 0, and only the alert rules notice that. Only `warning` and
  `critical` count, as those are what Alertmanager delivers. Watchdog always
  fires, so it is not counted; if it is missing, the panel says rule
  evaluation has stopped. An empty answer reads as "No data", never as
  "All clear".
- **Each alert says where and what to do.** Under the counts, *Needs you*
  lists each warning and critical, criticals first, with the host it is on,
  how long it has been active (`ALERTS_FOR_STATE`), the runbook section as a
  link, and a "Do:" line with the first step. The step, the runbook and the
  host's name for a scrape address come from `alert-guide.json`, the file
  `make docs` writes from the rules and the wall serves
  (`https://wall.matrix.elysium/alert-guide.json`; the name is a network
  alias of Caddy, signed by the tier CA Glance trusts). It is fetched inside
  the template, not as a subrequest, so a wall that does not answer costs
  the steps and says so, and the alerts still show. Below them, *From the
  logs and security rules* lists the Loki ruler's alerts, which only
  Alertmanager holds, with their own summary, first step and runbook, read
  through the reader's one Alertmanager path (`&alertmanager` in
  `glance.yml`,
  [ADR-0202](../../docs/adr/0202-let-the-reader-token-read-alertmanagers-alert-list.md)).
  They count in *Alerts firing* here, in the headline strip and on Home.
  What a silence holds is named under *Silenced*. A silence takes only those
  Loki-ruler alerts out of the count: the rest of the count is Prometheus's
  `ALERTS`, which knows nothing of silences, so a silenced alert from a
  Prometheus rule is still counted, still listed under *Needs you*, and also
  named under *Silenced*. *Silenced* is Alertmanager's `suppressed`, which
  takes in inhibited alerts too. If Alertmanager does not answer, the panel
  says so and shows the rest.
- **Assurance: whether the proofs still prove.** The *Assurance* card shows
  each SLO's error budget left over 28 days, any control that has used three
  quarters of its window or is unproven (ADR-0154), how long ago the restore
  drill last passed against its 36 days, silences that end within a week,
  and scheduled workflows that are late or disabled. Each part that is not
  well ends with a "Do:" line and its runbook.
- **Uptime is every probed service.** The *Uptime* card lists each name the
  blackbox exporter on `prometheus` probes, the household's apps among them:
  its border is whether it answers now, and its figures how much of the last
  24 hours and 7 days it did. A *Household* monitor that checked the same
  apps from Glance itself was dropped on 2026-12-10 as a second copy of it.
- **A snapshot, reloaded.** Glance renders the widgets once, when the page
  loads, and a widget's `cache` only bounds how old that answer may be. So
  `glance.yml` carries a small inline script that reloads the page once it is
  five minutes old, while the tab is visible and nothing is being typed. The
  Estate panel ends with how long ago it was checked.
- **Feeds from Miniflux, not from this file.** The repository is public, and a
  list of someone's Mastodon, Bluesky and YouTube subscriptions is about a
  person. The *Following* widget reads Miniflux's user `glance` through the
  Fever API (ADR-0057 keeps the REST API off), newest first, the latest 50
  across all its feeds. To add something to the page, log in to Miniflux as
  `glance` and subscribe:
  - a news site: its RSS or Atom URL, or the site, which Miniflux discovers;
  - Mastodon: `https://<instance>/@<user>.rss`, or `/tags/<tag>.rss`;
  - Bluesky: `https://bsky.app/profile/<handle>/rss`;
  - YouTube: `https://www.youtube.com/feeds/videos.xml?channel_id=<id>`.

  A home timeline has no feed, and nor do Instagram, Facebook or X.
- **Your own lists are in SOPS, not in these files.** Tickers, bookmarks,
  YouTube tabs, subreddits, followed teams and podcasts are
  `GLANCE_MARKETS`, `GLANCE_BOOKMARKS`, `GLANCE_VIDEO_TABS`,
  `GLANCE_REDDIT_TABS`, `GLANCE_TEAMS` and `GLANCE_PODCASTS` in `secrets/sensitive.sops.yaml`, each one line of JSON that
  Glance substitutes into the pages (the podcasts after `render-config.sh`
  turns each show into a card, as `GLANCE_PODCAST_SHOWS`). The Watch tabs
  hold only the channels listed in `GLANCE_VIDEO_TABS`: Glance cannot read a
  YouTube account, so a subscription reaches the page only once its channel
  id is in a tab. To change one:
  `make secrets-edit STACK=sensitive`, edit the line, keep it on one line
  with no single quote inside, then `make up STACK=sensitive`.
  `secrets/sensitive.example.yaml` shows the shape of each.
- **The TSP fund comes from a Google Sheet.** Yahoo has no TSP fund, the
  TSP's own price download refused a script with a 403, and Glance reads
  JSON, not a web page. So the operator's sheet, which already imports a year
  of daily prices from TSP Talk, feeds an import sheet holding only the date
  and the L 2060 price, and `glance/apps-script/publish-prices.gs` there
  copies that, as plain values, to a published sheet. Only the published
  sheet needs sharing by link. It holds no formula, so no import is computed
  inside Glance's 5-second fetch. Glance reads it from `trinity` through the
  Sheets API with a key restricted to that API. The portfolio sheet itself stays private. `GLANCE_TSP_SHEET_ID` and
  `GLANCE_GOOGLE_API_KEY` are in SOPS, and the example file has the steps.
  The 529 card reads a second tab of the same published sheet, `529`, holding
  the one portfolio's row of the plan's table and the date beside it. Each
  card takes only rows whose price is a number, so a header row anywhere is
  passed over rather than read as a price of zero. Until
  `GLANCE_TSP_SHEET_ID` names a published sheet it may still name the import
  sheet, which has the same tabs and the old timeouts. If the copy's trigger
  stops, the cards keep the last prices and show no error, so their dates
  are the check.
- **What is in the files is what anyone running this estate would see:** the
  consoles and addresses `docs/network.md` already lists, the weather
  (Bellevue, rounded to a city), Hacker News,
  the NBA, trending repositories, and a DuckDuckGo search box with no
  suggestions, so nothing is sent before Enter.
- **Every fetch is server-side except thumbnails.** Glance fetches from
  `trinity` over Winterfell's existing egress. The browser loads the page and
  YouTube's thumbnails from `i.ytimg.com`, and nothing else ([ADR-0100]).
  Icons are vendored under `glance/assets/icons` (Apache-2.0, see its
  NOTICE, which also names the three drawn here) and served by Glance; add
  an SVG there to use a new one. Following's feed icons are Miniflux's,
  inlined into the page as `data:` URLs, so they cost no fetch either.
- **Status on the Homelab page is Prometheus's.** `trinity` cannot reach
  VLANs 30 and 40, so a direct check of a console there would always read
  down, so nothing on the page checks directly. Memory leaves out ZFS's
  ARC, erebor shows free space (node_exporter cannot see the pool's used
  total), and each hypervisor's VM card says when it was last heard from. There is no
  Jellyfin stream count: it would need a firewall pass to smaug, which
  ADR-0100 leaves for a decision of its own.
- **YouTube's feeds fail now and then**, with a 404 or a 500, which is
  YouTube's and is open upstream as glanceapp/glance#910. A tab whose
  channels all fail shows an error until a fetch works.
- **No login and no Docker socket.** Glance has an optional login. It is
  off: the pages are reached from the same places the household's apps are,
  none shows a credential, and a login would sit in front of the household's
  page too. The Docker socket would be root on trinity behind a page with no
  login.
- **Booted in CI with a stand-in tier root.** Its trust bundle holds the
  tier's root, which CI does not have, so CI's hardened-boot step
  (`scripts/check_hardened_boot.sh --service glance`) makes a throwaway root
  in its place: that proves Glance starts under its hardening, not that it
  trusts the right CA. CI also runs Glance's own
  `config:validate` on the whole `glance/` directory
  (`scripts/check_glance_config.sh`), with the seeded validation values,
  which refuses a bad widget or a variable compose.yaml does not supply.
  `config:validate` never runs a template, so
  `scripts/check_glance_templates.sh` does: it boots the pinned Glance beside
  a stand-in that answers with the recorded replies in
  `glance/tests/templates.test.yaml`, renders each case's card and reads it
  back. The cases cover the Markets page's three fund cards, header rows,
  refusals and gaps included; the other cards were rendered by hand against
  a mock Prometheus and Fever, and against the live Prometheus on `trinity`
  (2026-10-21), page by page.
- **Measured before it was written**, on `trinity`, from the pinned digest with
  exactly the compose options: healthy, CapEff 0, read-only root with no tmpfs
  and nothing written outside its mount points, 13–14 MiB and 9 tasks. With
  placeholder keys, Prometheus and Miniflux's Fever endpoint each refused them
  over verified TLS, and every household health path answered through Caddy.
- **Adding it to the running tier.** On `trinity`:
  1. In Miniflux, as the admin, create the user `glance`, then as `glance` turn
     on Fever (`secrets/sensitive.example.yaml` has the clicks and how the key
     is derived). ADR-0057 pre-authorises a Fever credential on three
     conditions; this is the record the third asks for: **client Glance, user
     `glance` (not an administrator), set up on 2026-10-21**, both passwords
     generated and kept in the password manager.
  2. `make secrets-edit STACK=sensitive`: add `GLANCE_PROMETHEUS_TOKEN` (the
     estate's reader token) and
     `GLANCE_MINIFLUX_FEVER_KEY`. Commit the encrypted file. **Done
     2026-10-21**, the Fever key copied from Miniflux's own record of it and
     never printed. Fever answered `auth: 1` to it, and the reader proxy
     answered the token over verified TLS.
  3. Add `start` to `trinity`'s *Additional Names for this Host* on `morpheus`
     ([`add-a-host-override.md`](../../docs/runbooks/add-a-host-override.md)).
     **Done 2026-10-21**; it answered `10.0.99.40` from `trinity`.
  4. `make up STACK=sensitive`. Caddy is recreated for its new alias and site
     block, and step-ca issues the name's leaf on the first request. **Done
     2026-10-21**: 21 of 21 healthy, the page served over the tier's TLS,
     Glance at 6.6 MiB, all twelve household checks green, and the Estate
     panel reading live alerts, probes and targets.
  5. Point the browser's home page and new tab at
     `https://start.matrix.elysium`.
  6. Add the page to `stacks/observability/prometheus/targets/blackbox.yaml`
     beside the household page's, once it answers. **Added 2026-10-21** as `glance`,
     after the pinned exporter image with the `http_2xx_tier_ca` module and
     the tier CA probed it from `trinity` (`probe_success 1`). It is live once
     `prometheus` pulls the merge; `probe_success{name="glance"}` then reads 1.

## The wall page

The office wall dashboard, at `https://wall.matrix.elysium`, shown full-screen
by `heimdall`'s kiosk
([ADR-0119](../../docs/adr/0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md),
[`build-heimdall.md`](../../docs/runbooks/build-heimdall.md)). The kingdom map
fills the middle
([ADR-0244](../../docs/adr/0244-lay-the-wall-out-around-the-kingdom-map.md)).
Beside it, top to bottom: what needs someone, the promises the lab keeps, and
today's calendar. The header has the time, the weather, one card for whatever
matters now and the verdict. The foot has the house in one row and any source
whose answer is late. No container of its own: Caddy serves `wall/` as static
files, and `kingdom/` beside it.

- **The page chooses the question, never the query.** Each `/api/q/NAME` is a
  `handle` in the Caddyfile that rewrites to one PromQL query written there,
  and Caddy adds the reader token on the way to the ingest proxy on
  `prometheus`. A client's own query string is replaced, so
  `/api/q/ups?query=…` still asks the UPS question. Anything else under
  `/api/` is 404. Only GET and HEAD reach a handle: Prometheus reads a POST
  body's `query=` ahead of the URL's, so the method gate runs first, inside a
  `route` that keeps it there. `scripts/check_wall_proxy.sh` proves it in
  CI, against the pinned Caddy and an echoing stand-in upstream. For every
  question it checks that the client's query is ignored and the comment's
  query is sent. POST and DELETE get 405 without reaching upstream.
  Each `/api/am/NAME` must send exactly the Alertmanager path and query
  string its comment states.
  `/api/v1/query`, `/api/v1/alerts` and any name not listed get 404. The
  client's cookie is stripped and the token added. It also checks that the
  handles are exactly the questions `wall.js` asks. It was first measured by
  hand on 2026-11-17.
- **No credential in the page or on the Pi.** The token is
  `GLANCE_PROMETHEUS_TOKEN`, the estate's reader that Glance and Home
  Assistant already share, given to the caddy service. Its upstream's leaf
  is the estate CA's, so Caddy trusts the committed
  `stacks/observability/alloy/ingest-ca.pem` for that one transport.
- **It loads nothing from anywhere else.** The site's Content-Security-Policy
  allows only itself. The two fonts are the kingdom page's own files, and the
  stacks fall back to the Pi's DejaVu.
- **A change reaches the screen by itself.** The page reloads every six
  hours, and its files are served with `Cache-Control: no-cache`, so each
  load asks Caddy whether they changed instead of trusting the browser's
  copy. To see a change sooner, stop Chromium on `heimdall`; `lwrespawn`
  starts it again a second later on a fresh load.
- **Only what notifies counts.** The verdict and the alert list take
  `critical` and `warning` alerts only, as those are what Alertmanager
  delivers, the same rule the Glance *Estate* panel keeps. An `info` alert is
  recorded, never notified, and some fire for good
  (`HostBatteryTempNotMeasured`), so they leave "All quiet" standing and are
  counted on one muted line under it ("2 noted for the record"). `/api/q/alerts`
  still returns every firing alert, so the page sees Watchdog.
- **It says when it does not know.** No answer from Prometheus, or a
  Watchdog that is not firing, is shown in red as exactly that, never as
  "All quiet". While nothing needs anyone, two lines say how the lab stands:
  the backups, the restore test and the off-site copy, each by its most
  overdue job against its own allowance (`/api/q/backups`); and the security
  updates and reboots waiting (`/api/q/patches`). Overdue, failed, never
  succeeded or waiting is amber. What no host reports is left out rather
  than shown as none. The status bar
  names only a source that has fallen behind, with its age, amber from two
  and a half minutes and red from seven and a half or when it has never
  answered; with none behind it reads "all sources live". `heimdall`'s own
  temperature sits at its right end.
- **A critical alert takes over.** While one fires, a red panel covers
  everything but the header and the foot, so the clock and each
  source's age stay in view. When every critical has an age it names the
  oldest, since several at once usually share a cause and the first to fire
  is nearest it
  ([`triage-a-critical-alert.md`](../../docs/runbooks/triage-a-critical-alert.md));
  otherwise it says "one of N" and claims no order. It shows where the alert
  is and how long it has been active, from `ALERTS_FOR_STATE`
  (`/api/q/alert_since`); a rule with no `for:` writes none, so its age is
  left out. Its headline is the alert's
  plain sentence, with the rule's name under it, then what to do first and which
  runbook section to open, from `alert-guide.json`. Fetches give up after 20 seconds, and the takeover and verdict
  are judged again every five, so a poll that hangs cannot leave an old
  critical on the wall. A stale answer or a silent Watchdog never
  takes over: the verdict already says the wall cannot be trusted. The
  header's verdict reads as a count of what wants a person ("2 things need
  you"), not of rules firing.
- **Every alert says what is wrong, where, and what to do.** What fires is
  grouped by host, worst first, so one host with three alerts is one thing to
  do. Each has the host and a plain sentence ("prometheus: network-inventory
  failed"), how long it has lasted, what else is wrong there or what the failed
  job is for, and a "Do:" line with the first step. What does not fit is counted
  ("+2 more"). The sentences are `stacks/observability/alert-words.yaml`; the
  steps are each rule's `first_step`. `scripts/gen_docs.py` writes both, with the
  runbook titles and the hosts' names, into `alert-guide.json` (`make docs`; CI
  fails a stale copy or a rule with no sentence).
- **What ends by itself is counted apart.** An alert with a `clears` line in
  `alert-words.yaml` goes under "Clearing on their own" and not into the
  verdict. `DeployCodeHeld` is the only one. A critical alert cannot have one.
- **The security alerts come from Alertmanager.** The Loki ruler's alerts,
  the security rules among them, never reach Prometheus's `ALERTS`. The wall
  also asks `/api/am/alerts`: Alertmanager's active alerts that are not
  silenced or inhibited, a fixed query string the caller cannot change,
  through the one Alertmanager path the reader token may GET
  ([ADR-0202](../../docs/adr/0202-let-the-reader-token-read-alertmanagers-alert-list.md)).
  It takes from that list only the alerts Prometheus does not report, so nothing
  counts twice, and they group, mark buildings and take over like any other. A
  `none` alert on that list is never a fault, so it is left out:
  `LokiRulerWatchdog` always fires, and Alertmanager's copy of Watchdog can
  outlast a Prometheus that has stopped. `ALERTS` knows nothing of silences, so a
  silenced alert from a Prometheus rule stays on the wall; only the Loki ruler's
  leave it when silenced. The status bar ages the list as `alertmanager`.
- **The map is the kingdom page's own.** `draw.js`, `state.js`, `map.json` and
  `map.css` come from `/kingdom/` on the wall's name, so both pages draw and
  judge every machine the same way (*The kingdom map*, below). It asks the same
  seven questions (`KINGDOM` in `wall.js`). A building has a name and a ring only
  when it needs someone, and while one does the rest step back. Nothing on it
  moves. A machine that has stopped before its alert fires is named and listed
  as "just went quiet", outside the verdict. One the map does not draw is named
  in the status bar. If the files do not load, the page says so and tries again.
- **Promises are the controls catalogue** (`controls/controls.yaml`,
  `/api/q/controls`): one bar for each control Prometheus can prove, full while
  it holds, half and amber past 90% of its window, and an empty outline once it
  is broken. Under them is the first broken one's claim, when it was last proven
  and by which job or workflow.
- **The Internet is the last speed test.** Download and upload from
  speedtest-tracker, which runs every 30 minutes (`/api/q/speedtest`), and when
  it landed (`/api/q/speedtest_at`). "down" is when neither outside address
  answers a ping (`/api/q/internet`). A failed test exports only its result id,
  which the page reads to say "last test failed". It is amber under the bars
  `internet.rules.yaml` alerts on, 400 Mbit/s down and 100 up, and when the test
  is over 90 minutes old, which it also says.
- **The household half comes from Home Assistant, the same way.** Each
  `/api/ha/NAME` rewrites to `GET /api/states/<one entity>`. The rewrite ends
  in `?`, so the client's query string is dropped. Caddy adds
  `WALL_HA_TOKEN`, the token of HA's non-admin `wall` user. The entities are
  `weather.forecast_home`, the front, garage, garden and patio door contacts,
  the two window contacts, `input_boolean.house_empty` from
  `home-assistant/packages/presence.yaml` at `/api/ha/house_empty`, and
  `sensor.wall_alarm` from `home-assistant/packages/wall_house.yaml`, the
  house's one alarm panel.
  The page shows them as the header's weather and a one-line Home row: the
  alarm's mode; "House empty" while presence has marked it so, and nothing
  otherwise; any open door or window in amber; the hallway thermostat's
  temperature and humidity, then what it is set to and whether it is
  heating or cooling ("68° · 45% · heating to 70", a range in heat_cool,
  "away" while presence holds it there; read from `climate.thermostat` at
  `/api/ha/thermostat`); and the Litter-Robot, always: `ok`, what it wants in
  amber, or `—` when it cannot be read (`sensor.wall_litter` at
  `/api/ha/litter`, from `wall_house.yaml`). A row too long for the screen
  shortens the thermostat to its reading and target ("68° → 70"), then leaves
  out the UPS on mains and a healthy Internet; if the
  warnings are still too wide, each says how many instead of which
  ("6 doors & windows").
  The header's high and low, the next rain and the next sunrise or sunset
  are `sensor.wall_weather` at `/api/ha/forecast`, from
  `home-assistant/packages/wall_weather.yaml`, which asks
  `weather.get_forecasts` every fifteen minutes.
  The calendar is `sensor.wall_today` at `/api/ha/today`: the package
  `home-assistant/packages/wall_calendar.yaml` asks `calendar.get_events`
  every five minutes for the next seven days, from the calendars labelled
  `wall_calendar` in HA's UI, or from every calendar when none is labelled.
  It keeps each event's title, start, end and location. The page shows today and tomorrow in the Today panel, the
  rest of the week below them while there is room, and a countdown to the next
  timed event in its heading. In the header
  is a context card that shows one thing at a time, whichever matters now
  (`CONTEXT` in `wall.js`), in this order of precedence: the drive to the
  next event with an address, from an hour before it is time to leave
  (`/api/ha/commute`); Shabbat or Yom Tov, from six hours before candle
  lighting to havdalah (`/api/ha/shabbat`); the bins, from 16:00 the evening
  before pickup to noon on the day (`/api/ha/trash`);
  packages to go and get (`/api/ha/deliveries`); the open to-do items (`/api/ha/todo`); what is
  playing on the players labelled `wall_media` (`/api/ha/media`); and
  otherwise a Hebrew word of the day from a static list in the page. The
  others that also apply are named beside the card's title. Each source is a
  `wall_*.yaml` package and stays unavailable, its card hidden, until what
  it reads is set up in HA's UI: the Waze Travel Time integration (origin
  `Home`, region US, any destination, its polling off) and the label
  `wall_commute` on each calendar to route from, the Jewish Calendar
  integration, a to-do list labelled `wall_todo`, the trash helpers'
  pickup day, the 17TRACK integration with the household's account, and the label
  `wall_media` on each player to show. The
  commute card sends the next labelled event's location to Waze. The UPS is in the same row: mains, or
  battery and the minutes left. Booted on
  Home Assistant 2026.11.1 against its demo calendars on 2026-11-18: the
  sensor held both events, and with no calendar it read unavailable, which
  the page shows as `calendar · unavailable`. The alarm's real id names the city,
  so the package finds it and only its own id is written here. Booted on
  Home Assistant 2026.11.1 with a stand-in alarm, it followed the real one
  from disarmed to armed. HA has no read-only role, so the narrowing in
  Caddy is the read-only part (`docs/security.md`). Measured against the
  pinned Caddy with a stand-in HA on 2026-11-18: each handle reached only
  its entity with the token, `?x=1` was dropped, POST was refused with 405,
  and `/api/states/…` directly was 404.
- **Adding it to the running tier.** On `trinity`:
  1. Add `wall` to `trinity`'s *Additional Names for this Host* on `morpheus`
     ([`add-a-host-override.md`](../../docs/runbooks/add-a-host-override.md)),
     then check that `wall.matrix.elysium` answers `10.0.99.40`. **Done
     2026-11-17.**
  2. `make up STACK=sensitive` (or wait for the converge timer). Caddy is
     recreated for its alias, its mounts and the site block, and step-ca
     issues the name's leaf on the first request. **Done 2026-11-17.**
  3. `curl -s https://wall.matrix.elysium/api/q/alerts | head -c 200` from a
     Hicks host that trusts the tier's root: a JSON answer with
     `"status":"success"`. **Done 2026-11-17.**
  4. On `heimdall`, change the URL in `~/.config/labwc/autostart` to
     `https://wall.matrix.elysium/` and reboot (`build-heimdall.md` §7).
     **Done 2026-11-17.**
  5. The `wall` probe in
     `stacks/observability/prometheus/targets/blackbox.yaml`, committed
     commented out with the page, was enabled once step 3 answered.
     **Done 2026-11-17.** It is live once `prometheus` pulls the merge;
     `probe_success{name="wall"}` then reads 1.

## The kingdom map

Every machine in the lab as a building seen from above, at
`https://kingdom.matrix.elysium`, for any browser that can already open Glance
([ADR-0235](../../docs/adr/0235-draw-the-lab-as-a-read-only-map-on-a-name-of-its-own.md)).
Each building has its name at its foot, and a word under the name only when
there is something to say: *asleep*, *off*, *not answering*, *cut off*,
*unknown*, or its alerts. A name alone is a machine that is on, and a grey
building is one nothing checks. Selecting one shows its state in full, what it
is, what it depends on, what goes with it and what is firing on it. The
sentence at the top is worked out from the same answers. It has no login and
changes nothing.

- **It asks the way the wall page does.** Eight `/api/q/` questions and
  `/api/am/alerts`, each a handle in the Caddyfile with the reader token added
  there, under the same method gate, 404 and Content-Security-Policy.
  `scripts/check_wall_proxy.sh` proves it for both sites. It has no Home
  Assistant half. Alert first steps and runbook links come from the wall's
  `alert-guide.json`, served here as well.
- **The files.** `map.json` says what stands on the map, what each building
  depends on and which answer it reads. `state.js` turns answers into words.
  `landmarks.js` draws the buildings, and `draw.js` and `map.css` the whole map,
  for this page and the wall. `kingdom.js` asks and paints.
- **Where the words come from.** Hosts and SNMP devices answer for themselves
  every 30 seconds. A guest is on or off by its hypervisor's report, which can
  be ten minutes late, and *on* means only switched on unless the panel says
  more. A stopped guest is *asleep* when `HypervisorGuestStopped` would excuse
  it, and *off* otherwise. Anything without a fresh answer is *unknown*.
- **Adding a machine.** Give it an entry in `map.json`, a drawing in
  `landmarks.js` and a place in `CITY` in `kingdom.js`. Until then the line
  under the headline names a guest that is not drawn. `node
  scripts/test_kingdom.mjs` says what is missing.
- **When it can't help.** It needs `trinity`, `morpheus` and `neo` to load. An
  open page that loses them says so and drops its old answers. Use Grafana then.
- **The watch room** plays a finished attack run back on the same map, move by
  move, with what `odin` caught and how fast
  ([ADR-0237](../../docs/adr/0237-play-finished-attack-runs-back-on-the-kingdom-map.md)).
  It reads `replays.json`, which ships with the page, and asks the lab nothing.
  `replay.js` works out each result from the alerts in the run, and `watch.js`
  plays it. Beside the map, `screens.js` types out what the attacker ran, one
  command at a time with what each does, beside what `fenrir` recorded and what
  `odin` raised. A move lasts as long as it takes to read; *Back* and *Next*
  step through them
  ([ADR-0243](../../docs/adr/0243-show-a-runs-commands-and-network-records-in-the-watch-room.md)).
  *Caught* means `odin` raised an alert, not that the move was
  blocked; more than 30 seconds is *caught late*. To add a run, record the
  exercise, then add its entry to `replays.json`:
  [`run-the-atomic-tests.md`](../../docs/runbooks/run-the-atomic-tests.md) §5
  writes one for the attack tests. `node scripts/test_kingdom.mjs` fails if a
  run disagrees with its record.
- **The fonts** are Antonio and IBM Plex Mono, latin subsets from the
  `@fontsource` packages, under the SIL Open Font License. Each license is
  beside them in `kingdom/fonts/`.
- **Adding it to the running tier.**
  1. Add `kingdom` to `trinity`'s *Additional Names for this Host* on `morpheus`
     ([`add-a-host-override.md`](../../docs/runbooks/add-a-host-override.md)),
     then check that `kingdom.matrix.elysium` answers `10.0.99.40`. **Done
     2026-12-29.**
  2. Let `trinity` deploy the merge, or run `make converge-release
     STACK=sensitive` there. Caddy is recreated for its alias, its mount and the
     site block, and step-ca issues the name's leaf on the first request.
     **Done 2026-12-29.**
  3. Open the page and read the headline.
  4. The `kingdom` probe beside `wall` in
     `stacks/observability/prometheus/targets/blackbox.yaml` is live once
     `prometheus` pulls the merge; `probe_success{name="kingdom"}` then reads 1.

## ntfy

Where the estate's alerts are delivered since [#136], replacing ntfy.sh for
every channel but two. `compose.yaml` has the service, its measurements, and
DIFFERENCE 12. [`verify-the-alert-path.md`](../../docs/runbooks/verify-the-alert-path.md)
has the routing it serves and the cutover. What has to be true around it is
here.

- **Deny-all, and three users who can each do one thing.** `alertmanager`
  publishes to the three topics by bearer token and cannot read them. `phone`
  reads them by password and cannot publish. `reader` reads them by bearer
  token and cannot publish: it is the operator's MacBook, so a Claude Code
  session there can poll what was sent (`/<topic>/json?poll=1&since=12h`)
  with the token kept in `~/.config/ntfy/client.yml` and never printed. Nobody else can do either,
  anonymous or not, and nobody can sign up. The list lives in SOPS and is
  applied on every start, so a rotation is `make secrets-edit STACK=sensitive`
  and `make up`. Rotating the token means the monitoring host's copy too,
  `ALERTMANAGER_NTFY_TOKEN`.
- **Urgent and security go to ntfy.sh as well.** A phone off the home network
  cannot reach this service: nothing on the tier is exposed, and the WireGuard
  path goes to the lab. So the two channels that page carry a second webhook to
  their old ntfy.sh topics. `default` does not, and a warning raised while you
  are out waits in the twelve-hour cache until the phone is back on Wi-Fi.
- **The iPhone is woken through ntfy.sh, and learns nothing else from it.**
  iOS delivers only through APNs, which only ntfy.sh can reach. So
  `upstream-base-url` makes this server post a content-free poll request there:
  the SHA-256 of the topic's URL, and nothing else, as the pinned image's own log
  showed. The phone then fetches the message from here. ntfy.sh therefore
  learns that a message exists, and when. It never learns what the message
  says, and without this the iPhone sees an alert only when the app is opened.
- **The phones need the tier's root, the same as for Immich.** Each phone
  needs the root installed and, on iOS, enabled
  ([`build-the-tier-ca.md`](../../docs/runbooks/build-the-tier-ca.md) §6).
  Then, in the ntfy app on each phone:
  1. Add the three in-house topics, with server
     `https://ntfy.matrix.elysium` and user `phone`. The password is in the
     password manager; the topic names are in `secrets/sensitive.sops.yaml`.
     Each begins with its channel's word, because the iOS app shows the
     topic name and cannot rename a subscription. Android's can: give every
     subscription, the ntfy.sh pair included, a *Display name* in its
     settings.
  2. Keep the two ntfy.sh subscriptions. They are the off-network pager.
  3. On iOS, leave the app's *default server* at `ntfy.sh`. The upstream
     wake-ups arrive through it.
  4. Give `urgent` a sound that wakes you and `default` none. That per-topic
     difference is why [#66] split the channels.

  Android's app has to honour a user-installed root for the first step to
  work, and it does: on 2026-09-28 the Pixel (Android 13) subscribed with the
  tier's root installed under *Encryption & credentials › CA certificate* and
  no setting in the app, and both phones received a test message published
  with Alertmanager's token.
- **A dead ntfy is reported through ntfy.sh.** A blackbox probe of
  `/v1/health`, verified against the tier's root, raises `EndpointUnreachable`,
  and the failed deliveries raise `AlertmanagerNotificationsFailing`. Both are
  critical, so both route to `urgent` and its ntfy.sh copy. The probe is one
  of the blackbox probes `prometheus` makes of this tier's sites.
- **Nothing to back up.** `ntfy-data` holds `user.db`, rebuilt from SOPS on
  every start, and `cache.db`, at most twelve hours of notifications that were
  already delivered. [ADR-0023] classes ntfy as unclassed for the same reason.
  `backup-volumes.sh` skips the volume by name, which also keeps ntfy up
  through a backup, the moment a failed backup would want to page.
- **Alerts arrive as a title and a line.** `ntfy/templates/homelab.yml`
  renders each Alertmanager payload with a severity marker and the summary as
  the title, the description's first sentence and the host as the message,
  and a priority that follows severity. Critical is 5, which on Android is the
  loud channel and on iOS is time-sensitive. The full text stays in
  Alertmanager and Grafana. The ntfy.sh copies look the same. ntfy.sh
  cannot load a template file, so `render-config.sh` on the monitoring host
  passes this one inline, as URL parameters built from the file at every
  render. Change the file and `make render` there as well as `make up` here.
- **No second factor.** ntfy has passwords and tokens. The only human account
  is `phone`, which can read three topics of alert text and nothing else.
  [ADR-0022] leaves ntfy out of its table for that reason: it authenticates no
  household identity.

## Miniflux

The household's feed reader since [#147], and the first service on this tier
that [ADR-0008] did not name. [ADR-0057] decided it before it was written:
the placement, the outbound traffic, and why the account has no second
factor. `compose.yaml` has what was measured on the pinned image.

- **Adding it to the running tier** — done on 2026-09-29, and kept as the
  procedure for the next service. `trinity` was built before Miniflux was
  written, so it arrived as a later service does rather than by
  [`build-the-sensitive-tier-host.md`](../../docs/runbooks/build-the-sensitive-tier-host.md),
  which carries it for a rebuild. On `trinity`:
  1. `make secrets-edit STACK=sensitive`, and add `MINIFLUX_DBPASS` and
     `MINIFLUX_ADMIN_PASSWORD`, each from `make gen-secret`. The admin
     password goes in the password manager too. Commit the encrypted file.
  2. On `morpheus`, add `miniflux` to `trinity`'s *Additional Names for this
     Host* ([`add-a-host-override.md`](../../docs/runbooks/add-a-host-override.md)).
  3. `make up STACK=sensitive`. Caddy is recreated for its new alias and
     site block, and step-ca issues the name's leaf on the first request.
  4. `make backup STACK=sensitive ARGS=--list` after the next nightly run:
     `miniflux-db-data` is in the set.
- **First login.** Sign in at `https://miniflux.matrix.elysium` as
  `MINIFLUX_ADMIN_USER` (`admin` by default), with `MINIFLUX_ADMIN_PASSWORD`
  from SOPS. The account is created on the first start and never touched by
  the variable again. Rotate the password under *Settings*, or from the
  host if the UI is lost:

  ```bash
  docker exec -it sensitive-miniflux /usr/bin/miniflux -reset-password
  ```

  Then record the new value in `secrets/sensitive.sops.yaml`, the way
  Paperless's admin password is kept.
- **No second factor, and none to enrol.** Miniflux has no TOTP. Its passkeys
  (`WEBAUTHN`) are a second way to log in, not a second step — the password
  still logs in on its own — so they are left off. The one route to a factor
  is its OpenID Connect login, which waits on the identity provider [ADR-0022]
  keeps deferring. `docs/security.md` names Miniflux beside Immich and AdGuard
  for that reason.
- **The REST API is off.** It accepts the admin's own password over basic
  auth, which would be a second door to the account that nothing here uses.
  With it off, Glance reads it through the Fever endpoint instead.
- **The sync APIs stay off until a client wants them.** Fever and Google
  Reader are what third-party mobile clients speak. Fever is on for one
  user, `glance`, since 2026-10-21 (above); Google Reader is off. Each is turned on per
  user under *Settings › Integrations*, with a username and password of its
  own that bypasses the login page. Turning one on is [ADR-0057]'s decision 5:
  use a generated password, keep it in the password manager, and record here
  which client and when.
- **It reaches outward all the time, and never inward.** Every subscription
  is fetched on a timer (`POLLING_FREQUENCY`, sixty minutes by default), so
  this container is a steady source of outbound HTTPS from VLAN 99 on the
  firewall's graphs. The fetcher refuses every private, loopback and
  link-local address after DNS, so a feed URL cannot be pointed at the
  gateway, step-ca or anything else on Winterfell.
- **Export the subscriptions now and then.** `miniflux-db-data` is in the
  nightly set, and an OPML export is the portable half that survives a
  version the database cannot come back to:

  ```bash
  docker exec sensitive-miniflux /usr/bin/miniflux -export-user-feeds admin > miniflux-feeds.opml
  ```

  It is a reading list, not a secret. Keep it with the household's documents
  rather than in git.

## Mealie

The household's recipes, at `https://recipes.matrix.elysium`. It is on this
tier because the phones that use it are on Hicks, not because recipes are
sensitive ([ADR-0060]). Reaching it needs no rule beyond the `443` Hicks
already has.

- **Root with every capability dropped, as Vaultwarden runs.** `/app/data` is
  root-owned in the image. `PUID=0` and `PGID=0` make the entrypoint's
  user-switch a no-op, so it neither `chown`s nor `gosu`s. Measured before this
  was written, under exactly the compose file's options: healthy, a login
  answered, three recipes imported by URL, and nothing written outside
  `/app/data`. It used 224 MiB idle and 396 MiB at the peak.
- **SQLite, no database container, no SOPS secret.** The signing secrets are
  generated into the volume on the first start and backed up with it. The admin
  password is a hash in the database.
- **Sign-up is off from the first start.** The registration endpoint answers
  `403`. Accounts are made by the admin, and are for the two people ADR-0008
  assumes. A third person's account is [ADR-0022]'s trigger 3.
- **No second factor exists**, so there is none to enrol. [ADR-0060] records
  it beside Immich and AdGuard. OIDC is the route, the day an identity
  provider exists.
- **The first login is the default admin**, `changeme@example.com` /
  `MyPassword`, and it must be renamed and re-passworded before anyone else
  is told the address
  ([`build-the-sensitive-tier-host.md`](../../docs/runbooks/build-the-sensitive-tier-host.md#deploy-a-later-service)).
  Forgotten afterwards, the image's own script resets it on the running
  container:

  ```bash
  docker exec -it sensitive-mealie python3 \
    /opt/mealie/lib/python3.14/site-packages/mealie/scripts/change_password.py
  ```

  The path names the image's Python version. If a bump moves it,
  `docker exec sensitive-mealie find /opt/mealie -name change_password.py`
  finds it.
- **URL import fetches the page a user pastes**, from `trinity`, over
  Winterfell's existing egress, and never inward. Its `safehttp` transport
  refuses private, loopback and link-local addresses after DNS. That was
  measured against a container on this network, `10.0.99.1` and
  `10.0.99.20`, and no request arrived. `HTTP_ALLOW_LIST` is the one setting
  that opens it, and `compose.yaml` writes it out empty. Adding a host to it
  is a hole into Winterfell.

## linkding

The household's bookmarks, at `https://links.matrix.elysium` ([#144]). It is
the fourth service here that [ADR-0008] does not name, and [ADR-0061] is the
decision that put it on this tier. `compose.yaml` has the service and what was
measured on the pinned image. What has to be true around it is here.

- **Root for the bootstrap, uid 33 for everything that serves.** The image's
  `bootstrap.sh` runs as root, migrates, creates the superuser, and chowns the
  volume to `www-data`. Then uwsgi drops to 33. It keeps four capabilities out
  of `ALL` for that half and holds none afterwards. `compose.yaml` says what
  each one is for, including the one that only matters on the second start:
  without `DAC_OVERRIDE`, a migration fails and the container still reports
  healthy.
- **One account, and nobody signs up.** linkding has no self-registration. The
  superuser is created on first start from `LINKDING_SUPERUSER_NAME` in `.env`
  and `LINKDING_SUPERUSER_PASSWORD` in SOPS. After that, the variables do
  nothing, so a rotation is done in linkding's settings and recorded in SOPS
  afterwards. A second person's account is made in `/admin`, and it counts
  toward [ADR-0022]'s third trigger like any other account on the tier.
- **No second factor.** linkding has none of its own. It offers OIDC, or trust
  in a proxy header, and neither exists here yet. It sits with Immich,
  AdGuard Home, Miniflux, Memos and Mealie in `security.md`'s list of
  services that cannot carry one.
  [ADR-0061] records why that is accepted for a list of links, and that OIDC is
  how it would get one if [ADR-0022]'s decision brings an identity provider.
- **No favicons, on purpose.** `LD_DISABLE_BACKGROUND_TASKS` keeps linkding
  from asking a third party for an icon for every site in the list. Adding a
  bookmark still fetches that page's own title and description.
- **Archiving pages is not what this is.** The `-plus` image, with Chromium,
  would save snapshots. [ADR-0061] leaves that want to a different service and
  a new decision.
- **Adding it to the running tier**, as Miniflux is added. On `trinity`:
  1. `make secrets-edit STACK=sensitive`, and add `LINKDING_SUPERUSER_PASSWORD`
     from `make gen-secret`. It goes in the password manager too. Commit the
     encrypted file.
  2. **Done 2026-09-29.** `links` is one of `trinity`'s *Additional Names for
     this Host* on `morpheus`
     ([`add-a-host-override.md`](../../docs/runbooks/add-a-host-override.md)).
     It answered `10.0.99.40` from `morpheus` that day, with the reverse entry
     still `trinity`. Until step 3, HTTPS to it fails at the handshake: the
     running Caddy has no site for the name yet.
  3. `make up STACK=sensitive`. Caddy is recreated for its new alias and site
     block, and step-ca issues the name's leaf on the first request.
  4. `make backup STACK=sensitive ARGS=--list` after the next nightly run:
     `linkding-data` is in the set.
- **Backed up with the tier.** `linkding-data` is archived nightly with the
  other volumes. The sentinel is `secretkey.txt`, because `db.sqlite3` is
  already Vaultwarden's. The database and its `-wal` are reported beside it.
  A restore without the key logs everyone out, and loses nothing else. A Netscape HTML export from linkding's settings
  also imports into any browser, which makes it a copy nothing here is needed
  to read.

## Actual

The household's budget ([#142]), and the fifth service here beyond [ADR-0008]'s nine, after Miniflux,
Memos, Mealie and linkding.
[ADR-0062] is the decision and why it is Actual rather than Firefly III.
`compose.yaml` has the service and what was measured on the pinned image.
What has to be true around it is here.

- **Claimed before it is reachable.** Actual has no password setting. A fresh
  server offers "set a password" to the first client that reaches it, and
  accepts the answer once. `make up` runs `scripts/seed-actual-password.sh`
  first. It claims an empty volume with `ACTUAL_SERVER_PASSWORD` from SOPS,
  inside the pinned image with `--network none`, before the service ever
  starts, and on every run after that it logs in with the SOPS value as a
  check. The value is never handed to the container, so `docker inspect`
  does not show it and it is not in `.env`. `--check` checks the running
  service and changes nothing.
- **One password for the household, and one session for every device.** In
  password mode Actual has a single user. Every device that logs in is handed
  the same session token, and by default it never expires. Measured on
  26.9.0: a changed password leaves that token valid, so every device stays
  signed in. To sign every device out, stop the service, delete the sessions,
  and start it again:

  ```bash
  docker compose -f stacks/sensitive/compose.yaml stop actual
  docker run --rm --network none --user 1001:1001 --read-only --cap-drop ALL \
    -v sensitive_actual-data:/data --entrypoint node \
    "$(COMPOSE_FILE=stacks/sensitive/compose.yaml ./scripts/image-for.sh actual)" \
    -e "console.log(new (require('better-sqlite3'))('/data/server-files/account.sqlite').prepare('DELETE FROM sessions').run().changes)"
  make up STACK=sensitive
  ```

  It prints the number of sessions deleted (one). The old token then gets
  401, and the next login is issued a new one. Measured on a throwaway volume.
- **Changing the password.** Change it in Actual (*Settings › Change
  password*), or on `trinity` with
  `docker exec -it sensitive-actual node src/scripts/reset-password.js`, which
  needs a terminal. Then put the same value in SOPS. Change SOPS alone and the
  next `make up` warns that the SOPS password no longer logs in, and changes
  nothing. Follow a change made because the password leaked with the sign-out
  above.
- **Password login only.** `ACTUAL_ALLOWED_LOGIN_METHODS` is `password`.
  Header login would take the password in a header from any "trusted proxy",
  and the image trusts every private range by default. OpenID would be
  [ADR-0022]'s decision. Logins and the first-run claim allow five failures per
  client per fifteen minutes, and `ACTUAL_TRUSTED_PROXIES` names Caddy alone,
  so the client counted is the phone rather than the proxy. It names
  `actual-front`'s fixed subnet, `172.28.98.0/24`, whose only members are
  Caddy and Actual. Until 2026-12-22 it named Caddy's `172.28.99.2` on
  `sensitive`, which Actual left in #2258, so every login counted as Caddy's.
- **No bank sync.** GoCardless and SimpleFIN are configured in the app, and
  neither is. Transactions come in as imported files (OFX, QFX, QIF, CSV,
  CAMT). Turning bank sync on is a decision ([ADR-0062] §4). It puts a third
  party's credentials in `account.sqlite` and has the server reach out on a
  schedule.
- **Clients are a copy, not a backup.** Every client holds the whole budget,
  which survives losing this server. It does not survive a bad sync, which
  arrives on every client. The nightly set archives `actual-data` with the
  service stopped. The sentinel is `./server-files/account.sqlite`, and the
  budgets are in `./user-files`.
- **Durable, and no second factor.** [ADR-0023] classes Actual with Immich
  and Paperless-ngx: it may be down, it may not be lost. [ADR-0022]'s table
  has it among the services with no second factor. Actual has none short of
  OpenID.
- **The name needs a host override.** `actual.matrix.elysium` is a site block
  in the `Caddyfile` and an alias on Caddy, so step-ca issues it a leaf. The
  override on `morpheus` is
  [`add-a-host-override.md`](../../docs/runbooks/add-a-host-override.md)'s.

## Wealthfolio

The household's investments and net worth since [#2059]: accounts, holdings,
buy and sell activity, dividends and performance. [ADR-0177] is the decision,
and why it sits beside Actual rather than replacing it. `compose.yaml` has the
service and what was measured. What has to be true around it is here.

- **It is never unclaimed.** It will not start without
  `WEALTHFOLIO_SECRET_KEY` and `WEALTHFOLIO_PASSWORD_HASH`, both from SOPS, so
  there is no first-run page for anyone on Hicks to reach first.
  `wealthfolio/smoke.sh` signs in with the seeded hash on every CI boot, which
  is what catches a hash that compose's `$` handling mangled.
- **The key is part of the data.** The database is created encrypted under a
  key derived from `WEALTHFOLIO_SECRET_KEY` (`WF_DB_REQUIRE_ENCRYPTION`). An
  archive of `wealthfolio-data` without that key is unreadable, so the key is
  in the password manager as well as in SOPS, and a restore brings both back
  together. Never change it in place: a new key opens nothing the old one
  wrote.
- **One password, and changing it signs nobody out.** Sessions are signed
  cookies, 60 minutes, renewed while in use, and nothing is kept on the
  server. Logging out clears the cookie on that device only. Measured on
  3.13.1: a cookie issued before a password change was accepted after it.
  To change the password, put a new hash in SOPS and run
  `make up STACK=sensitive`. To sign every device out, which a lost phone
  needs, the key has to change, and with it the database:
  1. In the app, *Settings › Backup & Export › Backup & Restore*, select
     *Back up now*, then *Export* on that snapshot, password protected. Save
     the `.wfbackup` to a directory on `trinity` that only you can read, and
     keep its password in the password manager.
  2. Stop converge from applying (`HOMELAB_CONVERGE_APPLY=0` in
     `/etc/default/homelab-timers`), so nothing restarts the service, and
     add the new key: `make secrets-edit STACK=sensitive`, a new
     `WEALTHFOLIO_SECRET_KEY` from `openssl rand -base64 32`. Keep the old
     key in the password manager, beside the new one, until step 5: last
     night's archive opens only with it.
  3. Remove the container, then its volume, and start it once so the empty
     volume is created and encrypted under the new key:
     `docker compose -f stacks/sensitive/compose.yaml rm -sf wealthfolio`,
     `docker volume rm sensitive_wealthfolio-data`,
     `make up STACK=sensitive`, then
     `docker compose -f stacks/sensitive/compose.yaml stop wealthfolio`.
  4. Restore offline. The web UI cannot restore, and the service's own
     command writes the key file, so the one-shot run repeats it:

     ```bash
     IFS= read -r -s -p 'Backup password: ' pw; printf '\n'
     printf '%s' "$pw" | docker compose -f stacks/sensitive/compose.yaml \
       run --rm -T --no-deps -v /path/to/dir:/restore:ro wealthfolio \
       /bin/sh -c 'umask 077 && printf "%s" "$WEALTHFOLIO_SECRET_KEY" \
         > /run/wealthfolio/secret_key && unset WEALTHFOLIO_SECRET_KEY \
         && exec /usr/local/bin/wealthfolio-server db restore \
           /restore/portfolio.wfbackup --password-stdin --yes' \
       && make up STACK=sensitive
     unset pw
     ```

     Run it once without `--yes` first: it checks the file and prints a
     summary without replacing anything.
  5. Sign in and check the portfolio. Then turn converge back on, delete the
     `.wfbackup`, and drop the old key from the password manager once the
     next nightly archive has run under the new one.
- **The login limit is shared.** Five attempts a minute per peer, and behind
  Caddy every peer is Caddy. Six bad attempts from anywhere on Hicks lock
  everyone out for that minute.
- **Prices come from outside.** Yahoo Finance, OpenFIGI, Börse Frankfurt and
  the US Treasury calculator are on by default and need no key, so the
  container reaches out from VLAN 99 on its own schedule, as Miniflux does.
  Providers that need a key stay off, so no third party's key is stored.
- **No custom price providers.** The custom scraper accepts any URL,
  private addresses included, on purpose, and no setting turns that off. A
  signed-in client could point it at the firewall, step-ca or `prometheus`.
  So none is created ([ADR-0177] §6). A security no built-in provider prices
  gets manual quotes. Wanting a custom provider is a new ADR.
- **The cloud features stay off** ([ADR-0177] §7). Wealthfolio Connect is
  never signed in, so neither broker sync nor device sync runs: activity
  comes in as CSV from the brokers' statements, or by StonkSmith's push
  below. No AI provider key is entered. No addon is installed.
- **MCP is on, for the household's own tools** ([ADR-0220], superseding the
  MCP bullet of [ADR-0177] §7). `WF_MCP_ENABLED` is `true`,
  `WF_MCP_ALLOWED_HOSTS` is `wealthfolio.matrix.elysium` and
  `WF_MCP_AUDIT_ENABLED` is `true`. `/mcp` takes a Personal Access Token as a
  bearer, and only a signed-in session can make one, in *Settings › AI agent
  access*. The rules for a token:
  - It is for a tool that runs on a household machine. StonkSmith's
    `stonksmithdb wealthfolio --push` on the Mac is the first. A token is
    never given to a hosted AI assistant or any service outside the house:
    that is a new ADR.
  - It gets only the scopes its tool needs, and an expiry. StonkSmith's push
    needs Accounts (read), Holdings & value (read), Holdings (write), and
    Market data (write) only for a fund Wealthfolio cannot price itself.
  - It is named after its tool and machine (for example
    `stonksmith-macbook`), so the audit log says whose a call was, and it is
    kept in that machine's keyring.
  - A lost or retired machine means revoking its token on the same page. That
    needs no key rotation, unlike signing out a browser session.

  A tool's calls show in the agent activity log on that page. The log is in
  the encrypted database, so it is in the nightly archive too.
- **First start: turn the update check off.** *Settings › General ›
  Automatic updates*. It is stored in the database, not the environment, so
  nothing in `compose.yaml` can set it. Left on, the server asks
  `wealthfolio.app` for releases.
- **Backed up as a record, with the service stopped.** The nightly set
  archives `wealthfolio-data`. The sentinel is `./profiles.json`, there from
  the first start, and the databases are under `./profiles`. They are in WAL
  mode, so a copy taken while it runs could miss recent writes.
- **Durable, and no second factor.** [ADR-0023] classes it with Actual,
  Immich and Paperless-ngx. [ADR-0022]'s table has it among the services with
  no second factor. Wealthfolio supports OIDC, which waits on the identity
  provider ADR-0022 defers.
- **The name needs a host override.** `wealthfolio.matrix.elysium` is a site
  block in the `Caddyfile` and an alias on Caddy, so step-ca issues it a leaf.
  The override on `morpheus` is
  [`add-a-host-override.md`](../../docs/runbooks/add-a-host-override.md)'s.

## Stirling-PDF

The household's PDF editor since [#143]. It does the jobs that otherwise go to
a free converter website: merge, split, rotate, convert, OCR, sign, compress.
[ADR-0063] is the decision. `compose.yaml` has the service, the measurements
and DIFFERENCE 13. What has to be true around it is here.

- **Documents never reach a disk.** Uploads, intermediates and results live in
  `/tmp`, a 1 GiB tmpfs counted against the container's 3 GiB limit.
  Stirling deletes a job's files when the job ends, sweeps anything a failed
  job left every ten minutes, and a restart erases the rest. The one volume,
  `stirling-pdf-configs`, holds accounts and settings. If a document ever
  turns up there, something has gone wrong.
- **A big enough job fails instead of spilling.** A scan that fills the
  tmpfs, or an OCR that pushes the container past its limit, fails with an
  error, and the fix is to split the document. Caddy refuses uploads over
  256 MB before they reach it. On 2026-09-29 a 40-page 300 dpi OCR peaked at
  1.4 GiB. No household document is near the limit.
- **The admin comes from SOPS, once.** `STIRLING_ADMIN_USER` in `.env.example`
  and `STIRLING_ADMIN_PASSWORD` in SOPS, read on the first start against an
  empty volume and never again. A rotation is done in the UI first and
  recorded in SOPS after. SOPS matters here more than for Paperless, because
  the volume is not backed up and a rebuild recreates the admin from it.
  **Enrol TOTP at first login**, in the account settings, before the first
  real document. Stirling marks the seeded admin as MFA-required. That is
  [ADR-0022]'s floor.
- **Nothing phones home, and the hardening was checked, not just set.**
  Analytics, PostHog, Scarf, the update check, URL-to-PDF, the AI engine and
  the mobile QR upload are off. CORS is pinned to the one name, and the heap
  dump on OOM is off because it would write a document to `/configs`. The
  running app's `/api/v1/config/app-config` showed each of these on a boot
  with no route out.
- **Its hardening had two costs, both found by running it.**
  - The entrypoint `ln -s`es diagnostics shortcuts into `/usr/local/bin`
    under `set -e`, which kills the container on a read-only root. `/dev/null`
    mounted over the script it links makes it skip that step.
  - The PDF engine unpacks shared libraries into `/tmp`, so that tmpfs is
    `exec`. Without it the container is healthy and every pdfium tool
    answers 500, which is why CI and the check below run a tool rather than
    trusting the healthcheck.
- **LibreOffice runs sandboxed, as the same uid.** The service starts as
  `stirlingpdfuser` (1001), so the entrypoint cannot give LibreOffice a uid of
  its own. It keeps its Landlock and seccomp sandbox, and
  `STIRLING_LO_SANDBOX=required` refuses a conversion on a kernel that cannot
  provide it. Its startup log line says which: *"LibreOffice sandbox active
  (lo-sandbox: landlock ABI 8, seccomp active)"*.
- **Nothing to back up.** `backup-volumes.sh` skips the volume by name, and
  [ADR-0023] classes the service as unclassed. A rebuild costs the admin a
  TOTP re-enrolment.

CI does this on every change to the service or its image.
[`stirling-pdf/smoke.sh`](stirling-pdf/smoke.sh) runs after the hardened boot:
it logs in as the seeded admin, merges two pages through pdfium, and fails on
anything but a PDF back. On `trinity`, after a deploy, do the same by hand:
merge two PDFs in the UI, then

```bash
docker logs sensitive-stirling-pdf 2>&1 | grep -E 'sandbox active|UnsatisfiedLink'
```

The first line should appear; the second should not.

## The Ring Alarm: Mosquitto and ring-mqtt

The Ring Alarm's base station, sensors, keypads and arming reach Home
Assistant through these two, since [ADR-0104]. The core Ring integration
cannot see the alarm, because its library does not speak Ring's alarm
websocket. `compose.yaml` has the services and DIFFERENCE 14. What has to be
true around them is here.

- **The broker is reachable from two services and nothing else.** It is on
  `mqtt`, an internal network with no gateway, which only Home Assistant and
  ring-mqtt join. Each signs in as its own user. The ACL keeps ring-mqtt to
  `ring/#` and `homeassistant/#`, and anonymous clients are refused.
- **The passwords come from SOPS on every start.** `MQTT_HA_PASSWORD` and
  `MQTT_RING_PASSWORD` are hashed into a tmpfs password file when the broker
  starts. Home Assistant's copy is also typed into its MQTT integration once,
  so a rotation changes it there too
  ([`connect-the-ring-alarm.md`](../../docs/runbooks/connect-the-ring-alarm.md)).
- **ring-mqtt holds the Ring location owner's sign-in.** A shared user cannot
  change settings, and Ring's newer shared role returns no devices to the
  API. The refresh token is in `ring-mqtt-data`, made by hand with 2FA from
  the runbook. It is not in SOPS and not backed up: Ring rotates it in use.
- **It runs as plain Node, not through its image's s6 init,** as `RENDER_UID`
  on a read-only root. Its `/data/config.json` holds the broker password, so
  it is written to a tmpfs at start and linked into the volume.
- **Alarm only.** `enable_cameras` is off, so ring-mqtt starts no go2rtc.
  The cameras and doorbell remain the core integration's.
- **ring-mqtt is not on `sensitive`.** Without a working Ring token it serves
  an unauthenticated sign-in page on 55123. So it joins only `mqtt` and
  `ring-egress`, its own way out to Ring with no other member. Only the broker
  and Home Assistant, which holds the same Ring sign-in, can reach that page.
- **No disarm code.** Anyone signed in to Home Assistant can arm and disarm,
  as anyone the Ring app lets in can. ADR-0104 says why.

CI boots both under their hardening. [`mosquitto/smoke.sh`](mosquitto/smoke.sh)
signs in as each user and checks the refusals and the ACL;
[`ring-mqtt/smoke.sh`](ring-mqtt/smoke.sh) checks ring-mqtt read its
configuration and is waiting for a token. On `trinity`, after a deploy:

```bash
docker logs --since 10m sensitive-ring-mqtt 2>&1 | grep -E 'Device Discovery Complete|MQTT.*(connected|Error)'
```

## Readiness

[`services.yaml`](services.yaml) is the tier's readiness ledger: for each
service, what it holds, where that data lives, which controls prove its backup,
the runbook to use when it breaks, and whether anyone has reviewed it by hand.
`scripts/check_services.py` fails CI when a row disagrees with `compose.yaml`
or the backup script, or a service has no row. Edit the ledger, not this
table, then run `make docs`.

"Reviewed" is a person checking what no file can show: MFA on the admin
account, sign-up closed, default credentials gone. Write the date into the
row's `review` when it is done, and any gap into its `open`, by role.

<!-- BEGIN GENERATED services:sensitive (make docs; edit services.yaml, not this table) -->
| Service | Holds | Data lives | Restore proven | Reviewed | Open |
| --- | --- | --- | --- | --- | --- |
| `actual` | personal | volumes | never | not yet | — |
| `adguard` | household | disposable | never | not yet | — |
| `caddy` | secret | volumes | never | not yet | — |
| `glance` | operator | none | never | not yet | — |
| `home-assistant` | household | volumes | never | not yet | — |
| `immich-db` | personal | volumes | 2026-09-28 | not yet | — |
| `immich-machine-learning` | none | disposable | never | not yet | — |
| `immich-server` | personal | library | 2026-09-28 | not yet | — |
| `immich-valkey` | none | none | never | not yet | — |
| `linkding` | personal | volumes | never | not yet | — |
| `mealie` | household | volumes | never | not yet | — |
| `memos` | personal | volumes | never | not yet | — |
| `miniflux` | personal | none | never | not yet | — |
| `miniflux-db` | personal | volumes | never | not yet | — |
| `mosquitto` | household | none | never | not yet | — |
| `ntfy` | household | disposable | never | not yet | — |
| `paperless` | personal | volumes | never | not yet | — |
| `paperless-broker` | none | volumes | never | not yet | — |
| `paperless-db` | personal | volumes | never | not yet | — |
| `ring-mqtt` | secret | disposable | never | not yet | — |
| `step-ca` | secret | volumes | never | not yet | — |
| `stirling-pdf` | none | disposable | never | not yet | — |
| `vaultwarden` | secret | volumes | never | not yet | — |
| `wealthfolio` | personal | volumes | never | not yet | — |
<!-- END GENERATED services:sensitive -->

## Backup and restore

```bash
make backup STACK=sensitive
make restore STACK=sensitive ARGS="--dry-run --from latest"
```

`backup-volumes.sh` derives the volume list from `compose.yaml` and refuses a
volume it cannot verify, so each of the sixteen volumes it archives has a
sentinel entry there — `db.sqlite3` for Vaultwarden and `memos_prod.db` for
Memos, each read off a boot of the pinned image, beside the entries [#133]
read off boots of every other — and
`restore-volumes.sh` knows the uid each must come back owned by where that
uid is a constant. Five are skipped by name. `ntfy-data` is skipped because
ntfy rebuilds its users from SOPS on every start and its cache is notifications
already delivered. `adguard-work` is skipped because
archiving it would stop the house's only DNS forwarder, and nothing in it is
worth restoring. `immich-model-cache` is skipped because a
downloadable cache is not data, and a fresh host whose models have not been
fetched yet would otherwise fail the whole run on an empty archive.
`stirling-pdf-configs` is skipped because its admin is rebuilt from SOPS and
its settings from the environment, and no document is ever on it.
`ring-mqtt-data` is skipped because its one thing of value is a Ring refresh
token Ring rotates as it is used, so last night's copy is usually spent. Both
scripts encrypt to **every recipient of
`secrets/sensitive.sops.yaml`**, read from the file itself: `trinity`'s key,
and the technical second's once it joins the rule. Until [#131] they took the
first key in `.sops.yaml` whichever rule it belonged to, which would have
encrypted the estate's weekly backup to `trinity`'s key the day the placeholder
was filled — the two defects [#428] describes.

**When it runs, and where the sets go.** `homelab-backup-sensitive` runs it
every night at 04:30 ([#404] step 9). Each set is copied to `oracle` and
checked there by sha256 ([#535]). The run's outcome is the `backup-sensitive`
job in the estate's `ScheduledJob*` alerts, with a two-day threshold. At 06:30
`homelab-verify-backups-sensitive` reads every retained set again, here and
on `oracle`, along with the library's sets
([#856](https://github.com/Gerrrt/HomeLab/issues/856)). A set that rots after
the night it was written fails the next morning, as `verify-backups-sensitive`.
The units and their installer are in
[`schedule-maintenance.md`](../../docs/runbooks/schedule-maintenance.md#on-trinity-the-sensitive-profile).
What this does **not** give is a copy off the estate. `oracle` is in the same
room and on the same power. [ADR-0023] required that copy before Immich or
Paperless-ngx held a real file, and [ADR-0122] dropped the requirement: there
is no copy outside the house.
And the volumes are not the photographs: the library is a bind mount, and
no volume set contains it. Its own sets are the next section's.

## What backs Immich up, and what does not yet

The photographs are the household data most likely to be irreplaceable, and
[ADR-0023] classes Immich as *durable*: it may be down, it may not be lost,
and an off-estate copy whose staleness is visible was to exist before the
first real photo arrived. It did not; the warning below is the record. Three
things hold the data. Each is copied off the host now, and none is copied
off the estate. [ADR-0122] dropped that copy, so none will be: a loss of the
house loses the photographs.

> [!WARNING]
> **The first real photographs arrived before that copy did.** Two accounts
> uploaded 615 assets between 16:59 and 17:01 UTC on 2026-09-28 — the day the
> host was built, with the off-estate copy undelivered and [ADR-0022]'s record
> and [ADR-0023]'s *Independent* test still open. For their first day the USB
> disk was the only copy of the originals anywhere. Since 2026-09-29 a nightly
> set goes to `oracle` ([ADR-0064]), so losing the disk no longer loses them.
> That copy is in the same room and on the same power. [ADR-0122] dropped the
> off-estate copy on 2026-11-21, so `oracle`'s is the only other copy there
> will be.

| What | Where | Protected by |
| --- | --- | --- |
| The originals | `IMMICH_UPLOAD_LOCATION` — the USB disk | **Off-host:** `make backup-library`, nightly at 05:15 ([ADR-0064]). One encrypted archive of `upload/`, `library/`, `profile/` and `backups/`, two sets kept on `trinity`'s SSD (`LIB_KEEP`) and fourteen days of them on `oracle` (its own retention, `scripts/backup-gate.sh`; about 14 whole sets, so `oracle`'s room bounds how large the library can grow before the run's space check refuses), and `ARGS=--prove` hashes each original against `immich-db`. Each set is encrypted to the sensitive rule's recipients. **Off-estate: none**, by [ADR-0122] |
| Thumbnails and transcodes | The same disk, `thumbs/` and `encoded-video/` | Nothing, on purpose. They are derived from the originals, and a restore regenerates them from Immich's *Jobs* page. Only their `.immich` markers are archived, because the server will not start without them |
| Immich's own nightly database dump | `IMMICH_UPLOAD_LOCATION/backups/`, `.sql.gz`, fourteen kept, 02:00 by default | It sits on the same disk on purpose, so a copy of the disk is also a copy of the metadata. It rides in every library set, three hours old at most, so each set is a restore unit on its own |
| The live database | The `immich-db` named volume, on the SSD | `make backup STACK=sensitive`, since [#131] closed [#428]: sentinel `PG_VERSION`, owner `999`, encrypted to `trinity`'s own recipients, and copied to `oracle` by the same run. Immich's dump on the USB disk is the second route to the same metadata |

The restore that [#132] asks to see proven once is Immich's own: a fresh
install, the library tree back on its disk, and a dump fed to `psql` inside
`immich-db` before the server first starts. **Rehearsed on `trinity` on
2026-09-28** against copies of the real library, by both routes in the table —
Immich's dump, and the `immich-db` volume out of a `make backup` set — with
every one of the 615 originals hashed against the checksum the restored
database holds for it. The procedure, what it proved and what it did not are
[`restore-the-sensitive-tier.md` § Restore Immich](../../docs/runbooks/restore-the-sensitive-tier.md#restore-immich).
Upstream calls the database-first order a hard rule; on v3.2.2 the rehearsal
found it is a safety rule instead, and the runbook says why it is kept anyway.
**On 2026-09-29 it was rehearsed again from a library set pulled back off
`oracle`**, the case of losing the USB disk. The dump inside the set restored
into a scratch `immich-db`, `ok=615 bad=0` held, and the thumbnails and
transcodes regenerated.

## Validate before deploying

```bash
make validate
```

Every checker in `scripts/validate.sh` iterates `scripts/stacks.sh`, so this
stack is covered by everything the estate's is: `docker compose config`, the
image-pin and digest checks, `check_compose_health.py --probe` (which execs
each healthcheck binary inside the pinned image — `wget` in Caddy's, `step` in
step-ca's, `curl`, `pg_isready` and `valkey-cli` in Paperless-ngx's three), and
`check_caddyfile.sh`, which runs `caddy validate` and
`caddy fmt --diff` against the `Caddyfile` in the pinned image with a
throwaway certificate where the tier's root will be mounted (the issuer's
`trusted_roots`); no leaf or key is mounted in this stack.

What `make validate` still does **not** prove about this stack, in the order
it matters:

- **That it runs on `trinity`.** That is proved by running it there, which
  it has since 2026-09-28 under [#404], by
  [`build-the-sensitive-tier-host.md`](../../docs/runbooks/build-the-sensitive-tier-host.md)
  §9. Before the host existed, what had been run was the pieces in isolation,
  on the monitoring host: the Immich services on 2026-09-09 with these exact
  settings, an admin created, an upload made and the ML models fetched, which
  is how the read-only findings in `compose.yaml` were made; Paperless-ngx and
  its two dependencies the same way, a scan consumed and deleted as the
  operator's uid; Caddy with this `Caddyfile` under the compose file's options;
  Vaultwarden likewise; and a full `make backup` / `make restore` round trip of
  four of the volumes with a seeded account in the vault — the runbook says
  exactly what that proved. That was a rehearsal of the file, not of the host.
- **That the CA tree exists.** `step-ca` starts only against a populated
  volume, and the volume is populated by a procedure run on two hosts. A fresh
  `make up` on a bare `trinity` fails on `config/ca.json`, loudly and on
  purpose.
- **That ACME issuance works.** `caddy validate` provisions the issuer against
  a throwaway root and dials nothing. Whether step-ca answers, validates the
  challenge and signs is proved by the first `make up` — Caddy's log says
  `certificate obtained successfully` and the served chain verifies against
  `certificates/tier-ca.pem` — and it was proved once on the monitoring host
  under a throwaway project before this was written
  ([`build-the-tier-ca.md`](../../docs/runbooks/build-the-tier-ca.md) §*Verify*).
- **That the limits fit the workload.** 4 cores and 3 GiB for OCR are a
  statement about the ProDesk made on a different machine.
- **That Home Assistant keeps booting under its hardening.** It was booted
  once, on the monitoring host on 2026-09-09, from the pinned digest with the
  exact `compose.yaml` settings — read-only root, every capability dropped,
  the two tmpfs mounts, this directory's `configuration.yaml` — on an
  internal Docker network with no route out. It served onboarding, wrote only
  to `/config`, and logged one error it will log on every start: the `dhcp`
  discovery integration wants `CAP_NET_RAW` to sniff for devices, which on a
  bridge network a VLAN away from every device would sniff nothing, so the
  capability stays dropped and the line is expected. That was one boot of one
  digest, and Dependabot moves the digest monthly, so since 2026-09-23 CI
  re-runs it: `scripts/check_hardened_boot.sh` boots the service from this
  `compose.yaml` on an internal network, waits for its healthcheck, and reads
  read-only root, `CapDrop=ALL`, no capability added back (Home Assistant's
  CI step allows none) and no-new-privileges back from the running container
  ([#534](https://github.com/Gerrrt/HomeLab/issues/534),
  [#2418](https://github.com/Gerrrt/HomeLab/issues/2418)). A bump
  that does not boot hardened cannot merge. A service whose healthcheck can
  pass while its work fails also carries a `smoke.sh` in its config
  directory, which the check runs next; Stirling-PDF is the first. What it still cannot tell you is
  whether the integrations you add later load under the same hardening;
  `make check-hardened-boot` is the same boot, run by hand.
- **That AdGuard filters.** Its blocklists are downloaded on first start and
  live in the `adguard-work` volume from then on, so the first `make up` needs
  the internet and every later one does not. `make validate` checks the file
  parses as YAML and nothing about what it says; the blackbox filtering probe
  from `prometheus` is what checks the service actually blocks the canary, and
  enabling it is a step in the forwarder runbook.

[ADR-0004]: ../../docs/adr/0004-one-compose-stack-per-host.md
[ADR-0007]: ../../docs/adr/0007-defensive-estate-and-offensive-range.md
[ADR-0008]: ../../docs/adr/0008-place-services-by-data-trust.md
[ADR-0010]: ../../docs/adr/0010-keep-the-resolver-on-the-gateway.md
[ADR-0021]: ../../docs/adr/0021-converge-on-a-timer-instead-of-deploying-over-ssh.md
[ADR-0022]: ../../docs/adr/0022-expire-the-sso-deferral-when-the-tier-holds-real-data.md
[ADR-0023]: ../../docs/adr/0023-keep-the-household-recovery-path-outside-the-estate.md
[ADR-0034]: ../../docs/adr/0034-run-the-sensitive-tier-on-the-prodesk-and-make-it-the-spare-hardware.md
[ADR-0037]: ../../docs/adr/0037-give-the-sensitive-tier-its-own-root-and-issue-beneath-it-over-acme.md
[ADR-0055]: ../../docs/adr/0055-forward-to-adguard-alone.md
[ADR-0057]: ../../docs/adr/0057-add-miniflux-to-the-sensitive-tier-with-its-fetcher-kept-off-winterfell.md
[ADR-0059]: ../../docs/adr/0059-add-memos-to-the-sensitive-tier-for-notes-and-keep-documentation-in-docs.md
[ADR-0061]: ../../docs/adr/0061-add-linkding-to-the-sensitive-tier-behind-one-factor.md
[#124]: https://github.com/Gerrrt/HomeLab/issues/124
[ADR-0060]: ../../docs/adr/0060-add-mealie-to-the-sensitive-tier-as-recipes.md
[ADR-0062]: ../../docs/adr/0062-add-actual-to-the-sensitive-tier.md
[ADR-0063]: ../../docs/adr/0063-add-stirling-pdf-to-the-sensitive-tier-and-keep-its-documents-in-memory.md
[ADR-0177]: ../../docs/adr/0177-add-wealthfolio-to-the-sensitive-tier-for-investments.md
[ADR-0220]: ../../docs/adr/0220-turn-on-wealthfolios-mcp-server-for-the-households-own-tools.md
[ADR-0205]: ../../docs/adr/0205-make-the-household-page-a-family-page-with-a-shared-album.md
[ADR-0217]: ../../docs/adr/0217-retire-the-household-and-garrett-pages-from-glance.md
[ADR-0098]: ../../docs/adr/0098-add-glance-as-the-operators-start-page-beside-homepage.md
[ADR-0100]: ../../docs/adr/0100-grow-glance-into-a-homelab-page-and-keep-the-operators-lists-in-sops.md
[ADR-0103]: ../../docs/adr/0103-retire-homepage-and-serve-the-household-page-from-glance.md
[ADR-0104]: ../../docs/adr/0104-bring-the-ring-alarm-into-home-assistant-through-ring-mqtt.md
[ADR-0064]: ../../docs/adr/0064-copy-immichs-library-to-oracle-until-the-off-estate-copy-exists.md
[ADR-0073]: ../../docs/adr/0073-carry-the-household-copy-on-a-drive-the-holder-keeps.md
[ADR-0122]: ../../docs/adr/0122-drop-the-household-copy.md
[#129]: https://github.com/Gerrrt/HomeLab/issues/129
[#130]: https://github.com/Gerrrt/HomeLab/issues/130
[#131]: https://github.com/Gerrrt/HomeLab/issues/131
[#132]: https://github.com/Gerrrt/HomeLab/issues/132
[#133]: https://github.com/Gerrrt/HomeLab/issues/133
[#134]: https://github.com/Gerrrt/HomeLab/issues/134
[#135]: https://github.com/Gerrrt/HomeLab/issues/135
[#136]: https://github.com/Gerrrt/HomeLab/issues/136
[#137]: https://github.com/Gerrrt/HomeLab/issues/137
[#142]: https://github.com/Gerrrt/HomeLab/issues/142
[#144]: https://github.com/Gerrrt/HomeLab/issues/144
[#145]: https://github.com/Gerrrt/HomeLab/issues/145
[#147]: https://github.com/Gerrrt/HomeLab/issues/147
[#146]: https://github.com/Gerrrt/HomeLab/issues/146
[#143]: https://github.com/Gerrrt/HomeLab/issues/143
[#66]: https://github.com/Gerrrt/HomeLab/issues/66
[ADR-0035]: ../../docs/adr/0035-scope-the-99-to-20-rule-to-the-hue-bridge.md
[#404]: https://github.com/Gerrrt/HomeLab/issues/404
[#428]: https://github.com/Gerrrt/HomeLab/issues/428
[#533]: https://github.com/Gerrrt/HomeLab/issues/533
[#535]: https://github.com/Gerrrt/HomeLab/issues/535
[#2059]: https://github.com/Gerrrt/HomeLab/issues/2059
[#978]: https://github.com/Gerrrt/HomeLab/issues/978
[#1377]: https://github.com/Gerrrt/HomeLab/issues/1377
