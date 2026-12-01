# ADR-0153: Drop conntrack-INVALID packets in DOCKER-USER on `prometheus` and `trinity`

**Status:** Accepted · 2026-12

## Context

`morpheus` logs blocked packets on Winterfell (`igc0.99`) whose source is a
Docker bridge address in `172.16.0.0/12`. On 2026-12-01 they were traced to
two hosts (Gerrrt/Lemmiwinks#404):

- **`prometheus`:** `speedtest-tracker`, on `observability_speedtest`, sends
  RST packets to Ookla servers on `8080/tcp` at :00 and :30, the times of its
  schedule.
- **`trinity`:** mostly Home Assistant, which sends RST+ACK to AWS on
  `443/tcp`, and a few from `glance` and `linkding`.

`oracle` sends none. There were about 460 a week. `morpheus` drops every one
by its default deny, so nothing is exposed. They are noise in the block log,
and they put container addresses on the wire.

The cause is in each host's conntrack. When a container sends a late RST or
FIN, the host's entry for that connection may already be gone. Conntrack
makes no new entry from a RST or a FIN, so the packet is ctstate INVALID.
Docker's `MASQUERADE` rewrites only packets that conntrack tracks, so this
one keeps the container's address. Docker's `FORWARD` rules still accept it,
and the host routes it out with its private source.

## Decision

**Insert `-m conntrack --ctstate INVALID -j DROP` at the head of
`DOCKER-USER` on both hosts. A oneshot unit, `homelab-docker-drop-invalid`
in `systemd/host/`, puts it there after every start of Docker.**

- **`DOCKER-USER`** is the chain Docker jumps to first from `FORWARD`, and
  the one it leaves alone on a restart. The rule sees only forwarded traffic,
  so the host's own sockets are untouched.
- **The unit** is `WantedBy=docker.service`, `After=docker.service` and
  `PartOf=docker.service`. Every start or restart of Docker, reboots
  included, starts it again. It adds the rule only when `iptables -C` does not
  find it, so the rule is never doubled. `systemctl stop` removes it.
- **`scripts/install-host-units.sh`** installs it. On `prometheus` it is
  installed beside the address waiter of ADR-0105. On `trinity`,
  `--profile sensitive` installs this unit alone. `--check`, which
  `make validate` and CI run, verifies the unit and compares the installed
  copy on whichever host runs its stack.

## Alternatives considered

- **`net.netfilter.nf_conntrack_tcp_be_liberal=1`.** Declined, because it
  does not fix this. It turns off the TCP window check for an entry that still
  exists, so an out-of-window packet stops being INVALID. A RST or a FIN with
  no entry is INVALID whatever that setting says, because conntrack's state
  table has no way from "no entry" to anything else on those flags. It would
  also loosen tracking for every connection on the host, to fix one class of
  packet.
- **Drop the packets at `morpheus` without logging them.** Declined. It hides
  the symptom in the one log that showed it, and the container addresses
  still cross the segment.
- **A `daemon.json` setting.** Docker has none for this.

## Consequences

- A packet that would have died one hop later at `morpheus` dies on its own
  host. Kubernetes' `kube-proxy` drops INVALID in its forward chain for the
  same reason.
- This is the first rule this repository writes in `DOCKER-USER`.
  [ADR-0128](0128-give-prometheus-a-key-only-sshd-and-no-host-firewall.md)
  declined rules there that narrow published ports by source, because a wrong
  one would drop the agents' pushes without any error. This rule matches no
  packet of a connection that conntrack tracks, so it cannot do that. ADR-0128
  stands: neither host has a host firewall.
- Only IPv4. Neither stack gives its containers IPv6 addresses.
- It is proved in Loki: no `{interface="igc0.99"}` block from a
  `172.16.0.0/12` source across at least two of `speedtest-tracker`'s runs
  after it is installed on both hosts.
