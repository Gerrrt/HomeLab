# ADR-0203: Fence `prometheus` with an nftables table of its own

**Status:** Accepted · 2026-12 · supersedes part of
[ADR-0128](0128-give-prometheus-a-key-only-sshd-and-no-host-firewall.md), its
"no host firewall" decision; the key-only `sshd` stands

## Context

[ADR-0128](0128-give-prometheus-a-key-only-sshd-and-no-host-firewall.md)
made `sshd` on `prometheus` key-only and decided against a host firewall.
Its reasons were two. A `ufw` policy would govern `22` alone, because
Docker's rules run ahead of `ufw`'s for the published ports. And a rule in
`DOCKER-USER`, which could fence those ports, "fails silently, on the one host
whose job is to notice that the others have gone quiet".

The monthly security review of 2026-12 (a private finding, 1 of 6) read
that reasoning against the code. `prometheus` holds the estate's CA key and
the age key that opens every backup set. VLAN 99 is one L2 domain, so
`morpheus` never filters between its hosts, and every host on it reaches
`prometheus` on every port: `22`, the ingest proxy's `9090` and `3100`, the
syslog listener's `6514`, Grafana's `3000` and speedtest-tracker's `8443`.
The tokens, the pinned certificate and the logins bound what each port
serves. Nothing bounds who may try. The first reason holds only for `ufw`.
The second is a reason to ship a firewall with a measurement and an alert,
not a reason to have none.

What reaches each port was measured on 2026-12-10, from `prometheus`:

- **Pushes to `9090` and `3100`:** the agents whose `<host>-alloy` job
  arrived in the 7 days before: `oracle` (`10.0.99.30`), `trinity`
  (`10.0.99.40`), `Saruman` (`10.0.30.20`) and `gandalf` (`10.0.30.30`).
  The estate's `ingest-relay` runs on `prometheus` itself. `trinity` also
  reads, with the reader token, for Glance and the wall.
- **`6514`:** `morpheus` (`10.0.99.1`), the one sender `syslog.alloy` keeps.
- **`22`:** the three Hicks addresses the SSH alert already expects for
  `prometheus robo`: `desktop-02` (`.90`), `laptop-02` wired (`.80`) and its
  Wi-Fi lease (`.100`). `ss` showed `.100` connected at the time.
- **`3000` and `8443`:** browsers on Hicks. `morpheus` passes the whole
  segment, so the measurement cannot name the hosts. The set below takes the
  same three.
- **The decoy's nine ports** (`21`, `23`, `80`, `1433`, `2222`, `3306`,
  `3389`, `5900`, `6379`) are the tripwire. Anything may touch them.

Docker 29.9 on the host uses its iptables backend through `iptables-nft`,
with the userland proxy on. A connection from the network to a published port
is DNAT'd in `PREROUTING` and crosses `FORWARD`, not `INPUT`.

## Decision

**`prometheus` gets a host firewall: a table of its own, `inet
homelab_host`, loaded by a unit.** `systemd/host/homelab-host-firewall.nft`
is the ruleset and `homelab-host-firewall.service` loads it before the
network and before Docker. `install-host-units.sh --install` installs both
but neither enables nor starts the unit. Starting it is a step of
[`restore-the-stack.md`](../runbooks/restore-the-stack.md#fence-the-host).

- **Its own table, not `DOCKER-USER` and not `ufw`.** Docker writes only the
  tables it made and never flushes another, so this one needs no restart
  with Docker. A packet any base chain drops is dropped, so a drop here
  holds whatever Docker's chains accept.
- **`input`** admits `22` from the three Hicks addresses, DHCP replies,
  ICMP, and anything from Docker's bridges.
- **`forward`** matches the port a client asked for (`ct original
  proto-dst`), because Docker has already rewritten the destination. It
  admits `9090` and `3100` from the four agents, `6514` from `morpheus`,
  `3000` and `8443` from the three Hicks addresses, and the decoy's ports
  from anywhere. Traffic from Docker's bridges, replies, and anything not
  addressed to `10.0.99.20` pass untouched.
- **Everything else is logged**, at most 20 a minute, with the prefix
  `homelab-host-fw input:` or `homelab-host-fw forward:`.
- **Two modes, `log` first.** `MODE` in `/etc/default/homelab-host-firewall`
  is `log` by default, which refuses nothing and logs what `enforce` would
  drop. `enforce` drops it. Any other value fails the unit, so a typo cannot
  leave the host open while the unit reads `active`.
- **An alert on the log.** `HostFirewallRefused` (Loki, warning, security)
  fires on any such line. In `log` mode it is the measurement: a week with no
  line from a host that should be served is the evidence that `enforce` is
  safe. In `enforce` mode it is a host knocking where it has no business,
  which was the lateral movement the same review found unobserved.
- **A check keeps the ruleset in step with the stack.**
  `install-host-units.sh --check`, which CI runs, fails when
  `stacks/observability/compose.yaml` publishes a port on the host's address
  that the ruleset does not name.

This replaces ADR-0128's "no host firewall, by decision" on `prometheus`.
ADR-0128's key-only `sshd` is unchanged. `trinity` is not covered: its own
ADR-0128-style reasoning in `security.md` stands until a decision of its own.

## Alternatives considered

- **`ufw` plus rules in `DOCKER-USER`.** Two tools, and the `DOCKER-USER`
  half has to be re-inserted after every Docker restart, as
  `homelab-docker-drop-invalid` does for its one rule. A table of its own
  survives both.
- **Fencing at `morpheus` only.** It cannot. Hosts on VLAN 99 reach each
  other without crossing it.
- **Straight to `enforce`.** It risks the failure ADR-0128 feared: an agent
  missing from the set loses its pushes, silently. `log` first turns every
  such packet into an alert before it is dropped.
- **Narrow the Hicks side to named hosts on `morpheus` instead of here.**
  Worth doing as well, by hand on pfSense, and it does nothing for VLAN 99.

## Consequences

- **A wrong address shuts out a host.** That is why the start is a runbook
  step with a timer that takes the table down again unless the proof
  finishes. The local console is the way back:
  `sudo systemctl stop homelab-host-firewall`.
- **A new agent, or a new port, needs a line in the ruleset** before it can
  reach `prometheus` once `enforce` is on. The `--check` catches a port;
  `HostFirewallRefused` catches a host.
- **Browsers on Hicks other than the three addresses lose Grafana and the
  speed test** once `enforce` is on. Add an address to `admin` to give one
  back.
- **A foothold on another VLAN 99 host no longer reaches `22`, the ingest
  ports or the UIs of `prometheus`**, and its attempts raise an alert. It
  still reaches the decoy, which is the point of the decoy.
- **Root on `prometheus` can still unload the table.** This fences the
  network side; it does nothing once someone holds the host. Getting the age
  key off the host is a separate decision.
