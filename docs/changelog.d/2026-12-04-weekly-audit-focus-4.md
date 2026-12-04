- **The sensitive-tier host runbook's key table names every key the example
  file requires.** `build-the-sensitive-tier-host.md` listed the values to put
  in `secrets/sensitive.sops.yaml` and left out three that
  `sensitive.example.yaml` and `compose.yaml` both require:
  `HA_PROMETHEUS_AUTHORIZATION`, `WALL_HA_TOKEN` and `HA_MEDIATV_MAC`. Found by
  the weekly audit's pass over `secrets/` and the stack `.env.example` files
  (week 2026-49, focus 4). The pass found no other drift in the SOPS rules, the
  example files, `tofu/` or `packer/`.
