# ADR-0239: Probe Jellyfin from `prometheus` through one more pass

**Status:** Accepted · 2026-12 · fills the gap
[ADR-0162](0162-hold-household-services-to-objectives-from-their-probes.md)
named, in the direction
[ADR-0016](0016-open-casabonita-inward-and-keep-it-terminal-outward.md) set

## Context

ADR-0162 measures each household service by its blackbox probe and says a
service with no probe has no objective. Jellyfin is the one it names. The audit
of 2026-12-21 raised it again
([#2326](https://github.com/Gerrrt/HomeLab/issues/2326)).

What watches Jellyfin today is `ContainerNotRunning`, which sees a container
that has stopped, and `InstanceDown` for `smaug`. A Jellyfin that hangs inside a
running container is found by someone who cannot play anything.

Three things kept a probe from being one more line in the targets file:

- **No path.** `morpheus` passes `10.0.99.20 → 10.0.40.30` on `9100` and `22`
  and nothing else. A live target without a pass pages from the moment it
  loads.
- **`SiteDown` spoke only of `trinity`.** Its first step named that host's
  stack and its text named Caddy. `smaug` has neither.
- **The backup is weekly.** `backup-nas` pulls Jellyfin's state every
  Saturday, where the other household services are archived every night.

## Decision

1. **One Winterfell row:** `10.0.99.20 → 10.0.40.30:8096/tcp`, described
   `Allow 8096 to smaug`, above *Block access to CasaBonita*. It is host- and
   port-scoped like the two beside it.
2. **One target**, `http://10.0.40.30:8096/health`, in the existing `blackbox`
   job with the existing `http_2xx_plain` module, labelled `tier: household`.
   It is probed by address over plain HTTP because that is how the televisions
   reach it, and the media tier has no proxy or certificate.
3. **99% over 28 days**, ADR-0162's figure for what the household would not
   miss within the hour. The RPO is 216 hours: seven days between pulls,
   plus the two days old that `backup-nas` lets the snapshot it archives be. Any
   pull that succeeds then meets it. The RTO is 30 minutes, a target: the
   restore has not been timed.
4. **It pages as the other household services do**, through `SiteDown` after
   ten minutes. That alert's text now covers a service on either host.

## Alternatives considered

- **Export the container's health from `smaug`'s collector.** It needs no
  pass. But it is asked from inside the container, so it cannot see a port that
  is not published, and it is not the measure ADR-0162 defines. The objective
  would mean something different for this one service.
- **Probe from `smaug`.** It needs no pass either, and never leaves the host
  it is judging.
- **One pass for every media port.** Audiobookshelf and Navidrome have the
  same gap. They were not asked for here, and each would be a row of its own.
- **A warning instead of a page.** It needs a second rule for one service.
  Declined by the owner.

## Consequences

- **`prometheus` can reach Jellyfin's whole web interface and API**, not only
  its health path, because a firewall row names a port. Jellyfin has its own
  login, and Hicks and all of CasaBonita already reach the same port.
- **Nothing changes about what CasaBonita may start.** Replies return on
  state, so the segment's tripwire still reads zero.
- **`/health` proves that Jellyfin answers, not that it is well.** It returns
  200 with a body of `Degraded`, as `stacks/media/compose.yaml` records.
- **If the row is ever lost, `SiteDown` fires while every television still
  plays.** The runbook says so.
- **When `smaug` is down, two alerts fire**, `InstanceDown` and `SiteDown`, as
  for `trinity`.
- **The row has to exist before this merges.** The pull request waits for it,
  and for the probe to be run once by hand from the live exporter.
