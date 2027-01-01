- **Jellyfin has a probe and an availability objective.** Blackbox asks its
  `/health` from `prometheus`, so a Jellyfin that hangs in a running container
  pages as `SiteDown` after ten minutes instead of waiting for someone to try to
  play something. The objective is 99% over 28 days, with an RPO of nine
  days: `backup-nas` runs weekly, and the snapshot it archives may be two days
  old. It took one new firewall pass,
  `10.0.99.20 → 10.0.40.30:8096`
  ([ADR-0239](../adr/0239-probe-jellyfin-from-prometheus-through-one-pass.md)).
  `SiteDown`'s text used to assume `trinity` and its Caddy; it now covers
  `smaug` too ([#2326](https://github.com/Gerrrt/HomeLab/issues/2326)).
  Audiobookshelf and Navidrome still have no probe.
