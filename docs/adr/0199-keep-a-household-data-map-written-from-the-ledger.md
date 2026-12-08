# ADR-0199: Keep a household data map written from the ledger

**Status:** Accepted · 2026-12

## Context

The 2026-11-30 audit plan has a Q4 item, *Privacy data map and egress
report*: say what household data the estate holds, where it is kept, and
where it goes. On 2026-12-08 the owner scoped it to the household-data
services, the sensitive tier of ADR-0008, as a static map
([#2167](https://github.com/Gerrrt/HomeLab/issues/2167)).

What the repository already knew, and what it did not:

- **Where data is kept** was already checked. `stacks/sensitive/services.yaml`
  gives every service a `data` class and a `state`, and
  `scripts/check_services.py` holds `state` to `compose.yaml`'s volumes and
  the backup scripts.
- **What the data is** was nowhere but in prose: `data: personal` says how
  much it matters, not whether it is photos or a budget.
- **Where it goes** was scattered through `compose.yaml` comments,
  `docs/network.md` and the ADRs that added each service: Miniflux's feeds,
  Wealthfolio's price sources, ntfy's poll request to ntfy.sh. Nothing listed
  them together, and nothing said which services could reach the internet
  at all.
- **A live report is not possible today.** pfSense does not log its pass
  rules, and AdGuard sees every query as coming from the firewall, so no flow
  leaving the house can be attributed to a service.

## Decision

**Every row of the ledger says what the service holds and what it sends out
of the house, CI holds the second to the networks compose gives it, and
`docs/privacy.md` is written from both by `make docs`.**

- **Two new keys, required on every row.** `holds` names the data by kind,
  never by content. `egress` lists what leaves the house and to whom, by
  purpose, or `[]`. A flow to another service in the tier, or to the
  estate's own hosts, is not egress.
- **A route off the host is read, not written.** A service on any network
  compose does not mark `internal: true` has one; `network_mode: none` has
  none. `check_services.py` fails a row that declares egress from a service
  whose every network is internal: that row describes a flow the stack makes
  impossible.
- **A route nothing needs is reported, not failed.** A service with a route
  and `egress: []` is listed under *Routes nothing needs* in
  `docs/privacy.md`. Seven are on the first map. Each is a follow-up, not a
  regression, and failing CI on them would make the first commit of the map
  red.
- **The whole tier, `glance` included.** The scope is the tier rather than a
  hand-picked list, so a service added to the tier is on the map the day its
  row is written, and its row cannot be written without `holds` and
  `egress`.

## Alternatives

- **Every service in the estate.** The monitoring and lab stacks hold the
  estate's telemetry, not the family's. The owner chose the tier.
- **A live egress report.** It needs pass-rule logging on Winterfell and
  per-client attribution in AdGuard, which is a firewall change and a DNS
  change, each with its own decision. The static map is what can be checked
  in CI today; a live report would check this map, not replace it.
- **A separate file for the map.** It would repeat the ledger's service
  list, and two lists of the same services drift the way the README's table
  did before `gen_docs.py` wrote it.

## Consequences

- The first map: 24 services, 19 with a route off their host, 12 that send
  something out, and 7 with a route nothing needs. Of the seven, a database
  can lose its route the way Immich's and Paperless's did, on an internal
  network with its app alone; an app behind Caddy needs an internal network
  shared with Caddy in place of `sensitive`. Caddy keeps its route.
- What CI cannot see is a service sending more than its row says. That is
  checked by hand: at an image bump that changes what an app fetches, and
  once a quarter.
- The map is as true as the `egress` lines. Two of them carry a default the
  household has not turned off: Vaultwarden fetches each vault item's site
  for its icon, and Immich checks GitHub for releases.
