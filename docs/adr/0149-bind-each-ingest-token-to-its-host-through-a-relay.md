# ADR-0149: Bind each ingest token to its host through a relay

**Status:** Accepted · 2026-11 · amends
[ADR-0067](0067-authenticate-the-ingest-ports-with-a-token-per-client.md),
whose proxy forwarded an agent's push straight to Prometheus or Loki

> [!NOTE]
> Extended to the lab, 2026-11-30. `stacks/lab/Caddyfile` sends each of the
> six lab tokens to ports of its own on a lab `ingest-relay`, which runs
> `bind.alloy` from the estate's directory unchanged beside a table of the
> lab's tokens. Measured first on `alexander`: two lab tokens write a job
> besides their own (odin `wazuh-indexer`, eden `bloodhound`), which a new
> `also_jobs` argument allows, and odin's Elasticsearch exporter labels node
> series with the node's address, so an address with no port is now kept
> like an `address:port`. The last bullet of *Consequences* below is closed
> by this. The text below is left as written.

## Context

[ADR-0067](0067-authenticate-the-ingest-ports-with-a-token-per-client.md)
gave every agent its own bearer token and every token one role. The proxy
answers *may this token push?* It did not answer *what may it push?* A
remote-write or Loki push body carries its own labels, and `host` is one of
them: each agent sets it from `ALLOY_HOSTNAME`. Prometheus and Loki take the
labels as sent. So the token named the host that pushed, and nothing
compared that with the host the data said it was from.

Rules and dashboards select on that label. `host="morpheus"` is how the
firewall, IDS and DHCP rules in `loki/rules/` find the firewall's lines, and
`host` and `instance` are how every per-host metric rule and panel tells one
host from another. A credential should vouch for the data it carries as far
as it can, so the label a series or stream claims has to agree with the token
that sent it.

Measured on 2026-11-30 against the live stores, the four agent tokens
(`oracle`, `trinity`, `Saruman`, `gandalf`) push:

- **metrics** under three jobs per host, `<host>-metrics`, `<host>-alloy`
  and `integrations/cadvisor`, always with `instance` equal to the host;
- `host` equal to the host, with two exceptions that are legitimate:
  `Saruman` reports the certificate of `shiva`, its own iLO, as
  `host="shiva"` (`ManagementCertificateExpiringSoon` groups by it), and
  every agent's `loki_write_*` series carry Alloy's `host` label for the
  endpoint, `10.0.99.20:3100`, which names no host;
- **logs** with `host` equal to the host on every stream, from `oracle`,
  `trinity` and `Saruman`. `gandalf` is metrics-only and pushes none.

The streams that name another host (`morpheus`, `neo`) come from the
monitoring host's own Alloy, which writes to Loki over the compose network
and never through the proxy.

## Options

**Loki multi-tenancy, a tenant per token.** Caddy sets `X-Scope-OrgID` from
the token's client, and Loki keeps each tenant's data apart. That binds the
data to the token without touching a body. It was rejected for what it costs
everything that reads across hosts:

- the Loki ruler evaluates a rule group inside one tenant. The authlog and
  syslog rules in `security.rules.yaml` read every host at once, and would
  need a copy per tenant, or a ruler that can query across tenants;
- Grafana's Loki data source would need a list of tenants, changed with every
  new agent, and a panel would no longer see a host the list forgot;
- the 30 days already stored are in tenant `fake`, and would have to stay in
  every query until they aged out;
- limits and retention are per tenant, so the ingestion limits sized for one
  tenant would have to be re-derived for six;
- Prometheus has no equivalent, so metrics would still need the relay below.

**Force the labels in a relay, one tenant kept.** Caddy cannot rewrite a
protobuf body. Alloy can: `prometheus.receive_http` and `loki.source.api`
accept the same pushes the agents already send, and `prometheus.relabel` and
`loki.relabel` rewrite labels before `prometheus.remote_write` and
`loki.write` pass them on. Nothing that reads the stores changes, and the
retention sizing stands, because what is stored is the same data with the
same labels.

**Label rewriting in Caddy, or a header the store honours.** Neither
Prometheus nor Loki (single-tenant) has a header that pins a label, and a
Caddy plugin to decode and rewrite snappy protobuf is a build of our own.

## Decision

**Agent pushes go through an ingest relay that forces the token's host.** A
second Alloy, `ingest-relay` in `stacks/observability/compose.yaml`, runs
`stacks/observability/ingest-relay/relay.alloy`. It has a pair of listeners
for each agent token, one for remote-write and one for Loki push, on ports
on the compose network only.

**The token picks the port.** The Caddyfile's token map already yields the
client and the role. It now also yields the client's two relay ports, and the
push routes forward to `ingest-relay:<port>` rather than to Prometheus or
Loki. A token reaches its own ports and no others, so what arrives on a port
came from that token. A metrics-only host has no Loki port, and its token is
refused on Loki's push path.

**What the relay forces, for metrics:**

- `instance` is the token's host;
- `host` is the token's host, unless it names a host listed for that token
  (`shiva` for `Saruman`) or has the form `address:port` (Alloy's endpoint
  label);
- `job` must be the host's own (`<host>-metrics`, `<host>-alloy`) or
  `integrations/cadvisor`, and a series under any other job is dropped.

**For logs:** `host` and `instance` are set to the token's host on every
stream, and `hostname` where a stream has one.

**The relay is its own container.** The host agent holds a read-only mount of
the root filesystem and the Docker API proxy. The relay mounts its config and
nothing else, publishes nothing, runs as the image's `alloy` user and with
every capability dropped. Its remote-write WAL is a tmpfs: it has to survive
a Prometheus restart, not one of its own.

**It is watched as an agent is.** Prometheus scrapes it as
`ingest-relay-alloy`, so `AlloyDown`, `AlloyRemoteWriteFailing`,
`AlloyComponentUnhealthy` and `LogEntriesDropped` cover it with no new rule.
`IngestRelayDroppingSeries` is new, and fires when a token's pushes name a job
that is not the host's own, because that is either a token used for what it
should not be or an agent's new job the relay has to be told about.

**ADR-0067 otherwise stands.** One token per client, a role per token, the
allowlist of paths, the reader's routes and the health routes are unchanged.
The reader still queries Prometheus and Loki directly.

## Consequences

- A new agent is the map line ADR-0067 asked for, plus two ports in that line
  and one block per pipeline in `relay.alloy`
  ([`add-monitored-device.md`](../runbooks/add-monitored-device.md)). An agent
  pointed at the proxy without them is refused, not silently relabelled.
- A host that starts a job of a new name has its series dropped at the relay
  until `relay.alloy` allows it. `IngestRelayDroppingSeries` says so within
  five minutes.
- A host that reports on another host, as `Saruman` does on `shiva`, needs
  that host named in its `reports_on`. Anything else it labels with another
  host's name is written under its own.
- The agents' URLs, tokens and configs are unchanged. The relay answers their
  pushes and holds the forward in memory and in its tmpfs WAL, so a relay
  restart can lose the samples it had not yet forwarded, at most about a
  minute. The agents' own WALs cover the relay being down, as they covered
  Prometheus.
- One more service in the running stack: eleven, not ten.
- The lab's proxy on `alexander` (`stacks/lab/Caddyfile`) is ADR-0067 moved
  one segment down and has the same shape. It is not changed here.
