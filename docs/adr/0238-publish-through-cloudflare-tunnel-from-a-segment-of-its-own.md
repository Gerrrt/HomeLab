# ADR-0238: Publish through Cloudflare Tunnel from a segment of its own

**Status:** Accepted · 2026-12 · settles the design in
[#447](https://github.com/Gerrrt/HomeLab/issues/447) and builds nothing

## Context

The house publishes nothing. Its one inbound path is the WireGuard tunnel to
the lab ([ADR-0042](0042-terminate-the-remote-path-on-the-lab-and-route-it.md)).
Issue #447 was filed so that the design for publishing something would exist before
it was wanted. It described a rented server that relays requests over WireGuard
to a host on an isolated segment, and later named Cloudflare Tunnel as the
alternative to weigh against it.

There is still nothing to publish from the house. The portfolio and the
exercise write-ups are hosted elsewhere, and the user guide is on GitHub Pages
([ADR-0221](0221-publish-a-curated-user-guide-on-github-pages.md)). On
2026-12-31 Garrett chose to settle the design and leave the build waiting for a
reason.

The issue says a tunnel is closer to its goal because the inside host has no
inbound path. That does not separate the two. A host can dial out to a rented
server as well, as
[ADR-0214](0214-run-a-durable-sliver-team-server-behind-cloud-redirectors.md)'s
redirector design does. What separates them is cost, who patches the machine
facing the internet, and who can read the traffic.

Cloudflare's documentation, read on 2026-12-31, says:

- `cloudflared` only makes outbound connections, to port `7844` over TCP or UDP
  ([firewall rules](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/configure-tunnels/tunnel-with-firewall/)),
  and is available on every plan
  ([overview](https://developers.cloudflare.com/tunnel/)).
- A tunnel's credentials file can only run that one tunnel. `cert.pem` can
  create, delete and manage every tunnel in the account
  ([permissions](https://developers.cloudflare.com/tunnel/features/locally-managed-tunnels/tunnel-permissions/)).
- Below the Enterprise plan, video and other large files need one of its paid
  services
  ([terms](https://www.cloudflare.com/service-specific-terms-application-services/)).

The pages read do not say outright that Cloudflare sees requests unencrypted.
It is inferred here: they say Cloudflare applies its cache and web firewall
before forwarding a request, and can hand it to the service as plain HTTP.

## Decision

**When something must be served live from the house, it is published through
Cloudflare Tunnel, from a host on a new isolated segment. Until then nothing is
built.**

- **The gate is a service that has to run here.** Anything static, or that can
  be exported on a schedule, goes to the hosts that already serve such pages.
- **Cloudflare Tunnel, not a rented server.** It costs nothing a month, needs no
  forward on `morpheus` and leaves no internet-facing machine to patch. It
  takes a subdomain of a domain already owned.
- **Only content that is public anyway.** Cloudflare is trusted with every
  request and response. A login from Cloudflare Access can limit who gets in,
  but Cloudflare still sees what passes.
- **A segment of its own.** Not Winterfell, which manages everything, and not
  ImaginationLAN, which holds machines that are weak on purpose. The new one
  starts no connection to any other segment. It may reach the gateway for DNS
  and NTP, Cloudflare on `7844`, and the update sources its build names. Hicks
  may administer it.
- **The tunnel's configuration is a file in this repository.** It lists each
  published name and ends by answering 404 to anything else. The credentials
  file goes in `secrets/*.sops.yaml`. `cert.pem` does not stay on the host.
  `cloudflared` is pinned like any other image.
- **Nothing on `trinity`, and no household data.** The build still has to answer
  trigger 2 of
  [ADR-0022](0022-expire-the-sso-deferral-when-the-tier-holds-real-data.md), as
  restated in
  [ADR-0075](0075-re-accept-the-sso-deferral-once-the-tier-holds-real-data.md),
  in writing. The wiki stays internal
  ([ADR-0011](0011-keep-the-wiki-internal.md)).
- **The dynamic DNS record stays.** This tunnel does not give WireGuard an
  endpoint, so the change
  [ADR-0044](0044-answer-the-endpoint-with-dynamic-dns-from-morpheus.md)
  expects on the day #447 is taken applies only to a rented relay.

**The build decides the VLAN, the addresses and the host.** The host is an open
question. `Saruman` and `gandalf` have no trunk and no VLAN-aware bridge
([ADR-0224](0224-accept-sarumans-hicks-leg-and-what-it-gives-a-lab-escape.md)),
so the service needs a machine of its own, or a decision that changes one of
them.

## Alternatives considered

- **A rented server running WireGuard and a reverse proxy.** Rejected for now.
  It keeps Cloudflare out of the traffic, but it costs $5 to $24 a month by
  #447's estimate and is one more machine on the internet to patch and watch.
- **A port forward to the segment.** Rejected. It opens a second inbound path
  and points a public name at the house's address, which
  [`security.md`](../security.md#what-this-repository-deliberately-does-not-publish)
  withholds.
- **Decline to publish anything, ever.** Rejected. A live service is a
  plausible want, and without a recorded design it would be decided in a hurry.

## Consequences

- Nothing changes on any host, segment or firewall, and nothing is bought. #447
  stays open and waits on a reason.
- The build will need a new segment, its firewall rules, monitoring and a
  runbook. This record makes none of that work smaller.
- Once built, the published service depends on Cloudflare being up and keeping
  its terms. Nothing else in the house will depend on that tunnel.
- The weekly scan of the WAN
  ([ADR-0182](0182-scan-the-wan-from-outside-weekly-from-audit-sync.md)) should
  read the same after the build as before it. It will not notice the tunnel, so
  the build has to watch the published name some other way.

## What would reopen this

A rented server becomes the better answer if any of these is true:

- the content must not be readable by Cloudflare;
- it is video or large files;
- it is not a web service;
- Cloudflare ends the free plan or changes its terms;
- the ISP moves the house behind carrier-grade NAT, so that a relay is needed
  for WireGuard anyway.
