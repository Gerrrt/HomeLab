# ADR-0187: Put an OpenCanary decoy on the management segment, on prometheus

**Status:** Accepted · 2026-12

## Context

[ADR-0155](0155-prove-detections-by-replay.md) left deception to its own
decision: OpenCanary, honey credentials and honeyfiles, "which needs segment
placement and firewall rules".

The firewall already sees probes that cross segments. Its logged blocks feed
`IoTAttemptedLateralMovement`, `GuestAttemptedLateralMovement` and their
twins. What it cannot see is movement inside one segment: a host on
Winterfell connecting to another host on Winterfell never passes `morpheus`.
Winterfell is the segment that administers the others, and its hosts hold the
estate's CA key, the age key to every backup, and the sensitive tier.

A decoy is a service nothing legitimate uses. Its value is that it needs no
threshold: the first connection is the signal.

## Decision

**OpenCanary runs on `prometheus` as the `opencanary` service of
`stacks/observability`, publishing nine decoy ports on the management address,
and any visitor event raises the critical alert `DecoyTouched`.** The owner
chose the host on 2026-12-05, over the wall Pi on Hicks and the lab sensor.

- **Where.** `prometheus` (`10.0.99.20`): Loki is on the same host, so the
  events need no new shipping path, and no firewall rule changes. It covers
  every Winterfell host and whatever the firewall already lets into
  Winterfell. It does not cover the household segments; a decoy there is a
  later decision.
- **What it answers.** FTP 21, telnet 23, a web login on 80, MSSQL 1433, SSH
  on 2222 (the real `sshd` keeps 22), MySQL 3306, RDP 3389, VNC 5900 and Redis
  6379, all bound to the management address only. These are the ports a scan
  for an easy foothold tries first. [ADR-0012](0012-publish-only-ports-with-an-off-host-consumer.md)
  publishes a port only for an off-host consumer; these nine are the
  deliberate exception, published for no legitimate consumer at all.
- **The image is built, not pulled**, like the CD ripper and the probe
  ([ADR-0147](0147-build-the-cd-ripper-on-smaug-from-debians-whipper.md)).
  Upstream's image is `python:3.10-bookworm` with build tools, vim and sudo.
  This one is the slim Python base pinned by digest, with OpenCanary 0.9.10
  and every dependency pinned by hash. Dependabot watches both.
- **Hardened as the stack's other services are.** It runs as `nobody` from
  start, every capability dropped, `no-new-privileges`, with a read-only root
  and two 1 MiB tmpfs mounts (the SSH decoy writes a fresh host key on each
  start). It binds 21, 23 and 80 through the namespaced sysctl
  `net.ipv4.ip_unprivileged_port_start=0`, not a capability, so the port on
  the alert is the port the visitor used. It has its own bridge network and
  shares one with nothing.
- **The alert.** `DecoyTouched` in `loki/rules/security.rules.yaml`, critical,
  `category: security`, grouped by source address and port. OpenCanary's
  events below `logtype` 2000 describe itself and are left out. It has
  behaviour tests like every Loki rule, including a case where another
  container's JSON carries the same fields. Its runbook section is in
  `respond-to-a-security-alert.md`.
- **Typed passwords never reach Loki.** A person who mistakes a decoy for the
  real service may type a real password. Alloy blanks OpenCanary's `PASSWORD`
  field, Redis `AUTH` and `HELLO` arguments, and NTLM responses before the
  line leaves the host. The username, source and port stay. This was checked
  against the pinned Alloy with escaped quotes in the values.
- **No healthcheck.** `check_compose_health.py --probe` runs each healthcheck
  inside its pulled image, and a built image has none, as with the probe. A
  stopped decoy is `ContainerNotRunning`.
- **In the controls catalogue** this is `DET-02`, with the Loki rule tests in
  *Validate configs* as its evidence.

## Consequences

- A port scan of `prometheus` from anywhere on Winterfell, or a credential
  spray at the obvious services, now pages. Before this, only a cross-segment
  probe did.
- The owner's own scans fire it too, from any host that reaches these ports.
  That is correct: the runbook says to note it in the silence and move on.
  Hicks' passes to Winterfell are by destination and port, so a scan from a
  workstation reaches only the ports already passed, and none of these.
- Nine more listening ports on the host that holds the most keys. Each one is
  OpenCanary's own Python code, running unprivileged in a container that can
  reach nothing it does not already face. That is the trade every decoy makes.
- OpenCanary's protocol emulation is shallow. A careful attacker can tell it
  from a real service. It is meant to catch the scan before the careful step.
- What is proved here is the rule, the image building and booting hardened,
  and the redaction. The decoy firing on a live connection is proved on the
  host after the first `make up`, by `nc -zv 10.0.99.20 21` from `oracle` or
  from `prometheus` itself, which should page within two minutes.

## Alternatives considered

- **The upstream `thinkst/opencanary` image.** About a gigabyte of packages
  a decoy never runs, which the weekly CVE scan would report every week, and
  run as root to drop privileges itself.
- **`network_mode: host`, as upstream's compose does.** It sees the real
  destination address without Docker's port mapping, and gives a decoy that
  is built to be attacked the host's network namespace. Docker's mapping
  keeps the source address, which is what the alert needs.
- **A decoy on `trinity`.** It is also on Winterfell and already ships logs,
  but it holds the household's secrets, and deliberately attracting traffic to
  it is the wrong trade.
- **Thinkst Canary, the commercial service.** Better emulation and an alert
  path outside the house, at a yearly cost, with events held by a third
  party.
