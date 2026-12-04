- **Wealthfolio is written into the sensitive tier, and not yet deployed.**
  The service, its Caddy block at `wealthfolio.matrix.elysium`, its two SOPS
  keys in the example file and the render step, its backup sentinel and
  restore owner, a blackbox probe, an SLO, the Glance links and the
  hardened boot in CI follow
  [ADR-0177](../adr/0177-add-wealthfolio-to-the-sensitive-tier-for-investments.md)
  ([#2059](https://github.com/Gerrrt/HomeLab/issues/2059)). The CI boot signs
  in, checks that the database on disk is encrypted, and checks that the
  server process does not hold the key in its environment. Compose refuses
  an environment-sourced secret on a read-only service, so the key is
  written to a tmpfs file at start, as ADR-0177's new note records.
  ADR-0022 and ADR-0023 gain their pointer notes. Deploying it needs the two
  keys added to `secrets/sensitive.sops.yaml` on `trinity` first.
