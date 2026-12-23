- **The socket-proxy and Alloy fixes are deployed on `eden`, `fimbulwinter`,
  `garuda` and `fenrir`.** `make up` took 2026-12-22's drift fix live on all
  four, which that entry listed as still to do. Every socket proxy now runs
  with the 512-process limit, and the two bloodhound guests' Alloy with its
  1024 MiB limit and healthcheck. Two hosts took upgrades merged since their
  last deploy: Alloy on `garuda`, and Zeek and Alloy on `fenrir`, whose
  checkout was 325 commits behind. Replacing Zeek stopped capture on `fenrir`
  for about 13 seconds, from 20:26:09 to 20:26:22 UTC, and traffic in that
  window was not recorded. Every `make up` passed its health checks, and each
  host's metrics and logs reached `alexander` after its restart. Each host was
  watched for only a few minutes.
