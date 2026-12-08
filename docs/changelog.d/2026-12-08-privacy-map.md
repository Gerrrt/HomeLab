- **The household's data has a map.** Every row of
  `stacks/sensitive/services.yaml` now says what the service holds and what it
  sends out of the house, and `scripts/check_services.py` fails egress
  declared from a service whose networks are all internal.
  [`docs/privacy.md`](../privacy.md), written by `make docs`, puts the 24
  services in one table: 19 can reach past their host, 12 send something out,
  and 7 have a route nothing they do needs, listed there as follow-ups
  ([ADR-0199](../adr/0199-keep-a-household-data-map-written-from-the-ledger.md),
  [#2167](https://github.com/Gerrrt/HomeLab/issues/2167)). That finishes the
  Q4 privacy item of the 2026-11-30 audit plan, as a static map: a live
  egress report would need pass-rule logging and per-client DNS first.
