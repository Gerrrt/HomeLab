# ADR-0235: Draw the lab as a read-only map on a name of its own

**Status:** Accepted · 2026-12 · reuses
[ADR-0119](0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md)'s
fixed-question proxy for a second page

## Context

The lab's state is spread over Glance, Grafana and the office wall. Each
answers a question well, and none shows the whole estate at once: what there
is, what stands on what, and which part is in trouble. "Is it down, or is
something under it down?" still takes a person who knows the topology.

In December 2026 Garrett asked for one page to look over the entire lab, and
chose its look from a run of mock-ups: a walled kingdom seen from above, a
landmark for each machine, `morpheus` as the wall around it. He also asked for
buttons that start exercises and a live view of an attack. On 2026-12-29 he
approved the first step alone: the map, with real answers and nothing to press.

The wall page already solved the hard part. A browser picks a question by
name, trinity's Caddy holds the query and the token, and
`scripts/check_wall_proxy.sh` proves nothing else gets through.

Three facts about the data shape what a map can honestly say:

- Eleven things answer for themselves, by agent, scrape, SNMP or probe.
- The guests on `Saruman` and `gandalf` do not. A collector on each hypervisor
  writes whether they are running every ten minutes. Running is not healthy,
  and only three guests also report on the services inside them.
- The TVs, consoles, cameras, lights, sensors, desks and guest devices are
  watched by nothing.

## Decision

**A static page at `kingdom.matrix.elysium`, served by trinity's Caddy, that
draws every machine as a building and puts a word under each.**

- **The wall's pattern, not a new one.** Eight fixed Prometheus questions and
  Alertmanager's alert list, each a handle in the Caddyfile. The same reader
  token, method gate, 404 and Content-Security-Policy, and the same check, which
  now covers both sites. No container, no secret, no port and no firewall rule.
- **Read-only.** No handle changes anything. A button that starts an exercise
  would need a login and a place on the lab's side, and is a decision of its
  own.
- **No login**, as on the wall and Glance. It shows machine names, alert names
  and what depends on what, to the segments that can already open Glance. The
  household's half of the wall is left out, and so are addresses, what each
  camera covers and who owns which device.
- **"On" needs a fresh answer that says so.** Off, asleep, cut off, not
  answering, not watched and unknown each have a word and a drawing of their
  own. Color never carries the meaning alone. An answer older than 90 seconds,
  or a guest report older than 25 minutes, is unknown.
- **Off is judged by the rule that already exists.** A stopped guest is asleep
  only when `HypervisorGuestStopped` would excuse it: on-demand, disposable or
  still being built. Any other stopped guest is trouble.
- **What depends on what is one file**, `stacks/sensitive/kingdom/map.json`. When
  something is silent behind something else that is silent, the one nearest the
  edge is named as the cause and the rest are cut off.
- **The states are computed in one module with no page in it**, `state.js`, so
  `scripts/test_kingdom.mjs` tries each kind of outage on made-up answers in CI.

## Consequences

- A new machine needs an entry in `map.json`, a drawing and a place on the
  map. Until then the page names any guest it does not draw, and nothing else
  reminds anyone.
- The dependencies are written by hand. They hold power and network at the
  level of a host, not which service needs which.
- The page depends on `trinity`, `morpheus` and `neo`, so it cannot load while
  one is down. A page already open says it has lost contact and drops every old
  answer. With `prometheus` down it loads and says the monitoring is blind.
  Grafana, on `prometheus`, remains the fallback for the first case. A second
  copy elsewhere was considered and left for later.
- A guest's word can be ten minutes late, and its panel says so.
- Two fonts are vendored with their licenses, because the page loads nothing
  from outside.
- The wall page keeps its own layout and its own questions.
