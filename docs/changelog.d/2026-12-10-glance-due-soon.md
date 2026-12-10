- **Glance's Maintenance page shows patch rings, VEX lapse dates and game
  days.** The *Updates* card names each host's patch ring and when it runs
  (ADR-0160). A new *Due soon* card lists each VEX statement that lapses
  within 30 days, or has lapsed (ADR-0186), and when the next game day is due
  (ADR-0200), each with what to do. None of these is a metric, so
  [`maintenance_facts.py`](../../scripts/maintenance_facts.py) writes them
  from the repository to `stacks/sensitive/wall/maintenance.json` through
  `make docs`, which the wall's Caddy serves and Glance fetches.
