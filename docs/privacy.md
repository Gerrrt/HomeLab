# Household data map

What the sensitive tier holds, where it is kept, and what can leave the house
from it. The tier is where the household's own data lives (ADR-0008), so this
is the household's data map; the monitoring and lab stacks hold the estate's
telemetry, not the family's.

The table is written by `make docs` from two files and edited in neither of
them here:

- `stacks/sensitive/services.yaml` says what each service holds (`holds`),
  how sensitive that is (`data`), where it is kept (`state`), and what it sends
  out of the house and to whom (`egress`). A person writes those.
- `stacks/sensitive/compose.yaml` says which networks each service is on.
  *Route off the host* is read from it: a service on any network compose does
  not mark `internal: true` can reach the LAN and, through Winterfell's egress
  rule, the internet.

`scripts/check_services.py` fails CI when a row has no `holds` or `egress`,
or declares egress from a service whose every network is internal, so the
"sends" column cannot claim a flow the stack makes impossible. It cannot see
the opposite: a service that sends more than its row says. That is a review
by hand, at each image bump that changes what an app fetches, and at the
quarterly review in [ADR-0199](adr/0199-keep-a-household-data-map-written-from-the-ledger.md).

This is a static map, by decision. The firewall does not log its pass rules,
and AdGuard sees every query as coming from the firewall, so nothing in the
estate today could attribute a flow to a service; a live egress report would
need that logging first (ADR-0199, *Alternatives*).

## The map

<!-- BEGIN GENERATED privacy (make docs; edit stacks/sensitive/services.yaml, not this block) -->
24 services. 14 have a route off their host, 13 of them send something out of the house, and 1 have a route nothing they do needs.

| Service | Holds | Class | Kept | Route off the host | Sends out of the house |
| --- | --- | --- | --- | --- | --- |
| `actual` | The household budget: accounts, balances and every transaction | personal | volumes | no, internal networks only | nothing |
| `adguard` | Every DNS query the house makes, in its query log and statistics | household | disposable | yes | Cloudflare's and Google's DNS-over-HTTPS resolvers, which see every query it forwards<br>AdGuard's filter-list host, for blocklist updates |
| `caddy` | TLS private keys and certificates for every site in the tier | secret | volumes | yes | nothing |
| `glance` | Its own config and the operator's API keys for the start page | operator | none | yes | Open-Meteo, for the weather where the house is<br>Yahoo Finance, for the markets widget<br>Google's Sheets API, for sheets shared by link<br>Every feed and site its pages poll |
| `home-assistant` | The house's sensor and presence history, automations, and tokens for its cloud integrations | household | volumes | yes | The cloud services its integrations use: Ring, eero and Litter-Robot among them<br>Any other cloud integration set up in the app, which is the authority |
| `immich-db` | The photo library's metadata: places, dates, people and face embeddings | personal | volumes | no, internal networks only | nothing |
| `immich-machine-learning` | Photos in flight while it reads faces and objects; models only on disk | none | disposable | yes | huggingface.co, for a model it does not have yet |
| `immich-server` | The family's photos and videos, with their places, dates and faces | personal | library | yes | GitHub, for Immich's release check, unless it is turned off in the admin settings |
| `immich-valkey` | The photo library's job queue; nothing kept | none | none | no, internal networks only | nothing |
| `linkding` | Bookmarks, their titles and notes | personal | volumes | yes | The page of a bookmark being added, for its title and description |
| `mealie` | The household's recipes and meal plans | household | volumes | yes | The page of a recipe imported by URL, when someone imports one |
| `memos` | The household's notes and their attachments | personal | volumes | yes | The page a link in a note points to, for its preview card (title, description, image) |
| `miniflux` | Feed subscriptions and what has been read, in its database | personal | none | yes | Every subscribed feed, about once an hour |
| `miniflux-db` | The feed reader's subscriptions, entries and read state | personal | volumes | no, internal networks only | nothing |
| `mosquitto` | Alarm states and arming commands in flight; nothing kept | household | none | no, internal networks only | nothing |
| `ntfy` | Alert messages to the family's phones, and their topic names | household | disposable | yes | ntfy.sh, for the iPhone: the SHA-256 of a topic's URL and the time of each message, never its text |
| `paperless` | The household's scanned documents and their OCR text | personal | volumes | no, internal networks only | nothing |
| `paperless-broker` | The document archive's task queue | none | volumes | no, internal networks only | nothing |
| `paperless-db` | The document archive's index, tags and OCR text | personal | volumes | no, internal networks only | nothing |
| `ring-mqtt` | The Ring location owner's refresh token | secret | disposable | yes | Ring's cloud, for the alarm's state and commands |
| `step-ca` | The tier CA's private keys and its issuance records | secret | volumes | no, internal networks only | nothing |
| `stirling-pdf` | Documents in flight, in memory only; nothing kept | none | disposable | no, internal networks only | nothing |
| `vaultwarden` | The operator's vault and the household's shared collections, encrypted on the client, and the server's signing key | secret | volumes | yes | The website of each vault item, for its icon (the default icon service, never turned off) |
| `wealthfolio` | Household investments: holdings, trades and net worth | personal | volumes | yes | Yahoo Finance, OpenFIGI, Börse Frankfurt and the US Treasury, for prices of the symbols held |

Routes nothing needs:

- `caddy` (secret)
<!-- END GENERATED privacy -->

## Reading it

- **Class** is the ledger's `data`: `secret` (credentials or keys),
  `personal` (a family member's own records), `household` (the house's shared
  state), `operator` (the operator's tooling), `none`.
- **Kept** is the ledger's `state`: `volumes` are archived nightly,
  `library` is a host path with its own backup, `disposable` volumes are
  rebuilt rather than restored, `none` keeps nothing.
- **Sends out of the house** names destinations by purpose. A flow to
  another service in the tier, or to the estate's own hosts, is not egress.
- **Routes nothing needs** are services that could reach the internet and
  declare nothing they send there. Each is reach an attacker inside that
  container would have and the household would not miss. A database or
  queue loses it the way Immich's and Paperless's did (DIFFERENCE 15 and 16
  in `compose.yaml`): an internal network shared with its app alone. An app
  Caddy proxies to needs an internal network shared with Caddy instead of
  `sensitive`. Caddy itself keeps its route: it is the tier's door, and it
  proxies to hosts outside this one.
