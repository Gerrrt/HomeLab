# ADR-0202: Let the reader token read Alertmanager's alert list

**Status:** Accepted · 2026-12

## Context

The office wall and Glance's Homelab page are where the operator looks first,
and both read alerts from Prometheus's `ALERTS` series with the reader token
([ADR-0067](0067-authenticate-the-ingest-ports-with-a-token-per-client.md),
[ADR-0119](0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md)). That
series has two gaps:

- **The Loki ruler's alerts are not in it.** Loki evaluates 37 alert rules,
  31 of them in `security.rules.yaml` (SSH brute force, sudo failures, logins
  from unexpected subnets), and sends them to Alertmanager. They never
  become a Prometheus series, so on 2026-12-09 neither screen could show a
  single security alert. A phone got the notification; the wall stayed
  "All quiet".
- **It carries labels, not annotations or silences.** The first step and the
  runbook now reach the screens through `alert-guide.json`, generated from the
  rules. What the guide cannot say is whether an alert is silenced, or what a
  Loki rule's annotations rendered to for this firing.

Alertmanager holds all of it: every alert from both rulers, its rendered
annotations, and whether a silence or an inhibition suppresses it. It is
published on loopback only, and ADR-0067's reader role reaches query
endpoints and nothing else.

The alternative considered on 2026-12-09 was to mirror the Loki alerts into
Prometheus with recording rules. The operator chose to read Alertmanager.

## Decision

**The ingest proxy serves the reader token one more path: `GET
/alertmanager/api/v2/alerts` on 9090, forwarded to Alertmanager's
`/api/v2/alerts`.** Nothing else of Alertmanager's API is reachable:

- **GET only, one path.** The same path with any other method gets the
  proxy's 401, so the token cannot post an alert. Silences, receivers, the
  status page (which includes the rendered configuration) and the UI stay
  refused. The allowlist in `stacks/observability/Caddyfile` names the path,
  so it remains an allowlist.
- **Alertmanager stays on loopback.** Its port is not published; the proxy
  reaches it on the compose network, as it reaches Prometheus.
- **The wall asks one fixed question.** `trinity`'s Caddy maps `/api/am/alerts`
  to that path with a fixed query string, `active=true&silenced=false&inhibited=false`,
  and drops the caller's own, the way each `/api/q/NAME` is one fixed PromQL
  query. `scripts/check_wall_proxy.sh` holds it to the comment above its
  handle, as it does the queries.
- **Glance reads the whole list,** silenced alerts included, to count the Loki
  ruler's alerts with the rest and to name what is silenced.
- **The screens take from Alertmanager only what Prometheus does not report.**
  An alert in both is counted once, from `ALERTS`, so Watchdog and the age from
  `ALERTS_FOR_STATE` keep working as they did.

## Alternatives

- **Mirror the Loki alerts into Prometheus.** A recording rule in Loki per
  security alert, written as a metric through remote-write. It keeps ADR-0067
  as it was, but it is a second copy of 37 rules to keep in step, it carries
  no annotations or silences, and a rule added to Loki without its twin would
  be invisible again.
- **Publish Alertmanager.** Its API can create silences and has no
  authentication, so publishing it would be a step back from ADR-0067.
- **A second token for Alertmanager.** It would read the same thing the reader
  token already can, through the same proxy, and be one more secret to rotate.

## Consequences

- What the reader token can read grows from metrics to alert state: alert
  names, labels, rendered annotations and silence IDs. Anyone who holds it,
  which is Glance, Home Assistant and the wall's Caddy, already sees the alert
  names through `ALERTS`; the annotations are the rules' own text, which is in
  this repository.
- A security alert now shows on the wall and on Glance, and a critical one
  takes over the wall like any other critical.
- The wall's status bar has an `alertmanager` source, so a list that stops
  answering is aged like the others. Glance says when Alertmanager does not
  answer, and still shows the Prometheus alerts.
- `docs/security.md`, `docs/network.md`, `docs/architecture.md` and the stack
  READMEs state the reader's reach as query endpoints plus this one path.
