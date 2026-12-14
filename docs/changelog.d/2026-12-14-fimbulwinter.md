- **`fimbulwinter` is declared, not built.** ADR-0213's BloodHound guest for
  the range is now in `tofu/guests.tf` (VMID 131 on `gandalf`, template 901,
  a 32 GiB data disk on `range`, static `10.0.30.31`), with a runbook,
  [`build-fimbulwinter.md`](../runbooks/build-fimbulwinter.md), that builds
  template 901 on `gandalf` first. It runs `stacks/bloodhound` as a second
  *instance*: `make up STACK=bloodhound INSTANCE=fimbulwinter` reads
  `secrets/fimbulwinter.sops.yaml` and lays
  `stacks/bloodhound/instances/fimbulwinter.env` over `.env.example`, and
  `check_sops_rules.py` now checks an instance's secrets path too. The
  stack's Caddy takes its allow-list from `BLOODHOUND_ALLOWED_SOURCES`
  (default Hicks's `10.0.50.0/24`, so `eden` is unchanged); `fimbulwinter`
  adds `ragnarok`, which the runbook gives a reservation at `10.0.30.32`.
  The lab ingest token and the real age key follow in a second pull request
  once the guest exists.
