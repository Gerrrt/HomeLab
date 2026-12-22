- **`gjallarhorn`'s firewall is written, and not yet applied.**
  [ADR-0214](../adr/0214-run-a-durable-sliver-team-server-behind-cloud-redirectors.md)
  has the operator console answer Hicks only, and nothing enforced it.
  [`build-gjallarhorn.md`](../runbooks/build-gjallarhorn.md) §4 now has an
  nftables table, `inet c2_in`, for the owner to load by hand.
  - It drops by default, where `ragnarok`'s `range_in` accepts. `sshd` answers
    Hicks and `phoenix`, the console (`31337/tcp`) answers Hicks, and the
    redirector's tunnel reaches the implant listener (`8443/tcp`) and nothing
    else. IPv6 gets neighbour discovery only, and forwarding is dropped.
  - Tested on `phoenix` in a throwaway network namespace, not on the guest: the
    ruleset parses, each admitted path opened, and another VLAN 30 address, the
    tunnel and IPv6 timed out on `22` and `31337`. Without it, the tunnel
    reached the console at `10.0.30.33`.
  - The runbook tests it from Hicks, `phoenix` and `alexander` before it is
    enabled at boot. The tunnel has to be named `wg-c2`: `redteam-c2-infra`'s
    example says `wg0`, which the fence admits to nothing.
  - [`security.md`](../security.md)'s rows for `gjallarhorn` and its redirector
    say written and not applied until it is.
