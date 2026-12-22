- **The socket-proxy isolation is deployed on `odin`, `eden` and
  `fimbulwinter`.** `make up STACK=soc` on `odin`, and `make up
  STACK=bloodhound` on `eden` and on `fimbulwinter` (with
  `INSTANCE=fimbulwinter`), took 2026-12-21's change live. On each host the
  internal `socket-proxy` network holds only `docker-socket-proxy` and Alloy,
  and container logs still reach `alexander`'s Loki after the restart, so
  Alloy still reads the proxy through the new network. Each host took
  everything merged since its last deploy with it: Velociraptor and Alloy
  updates on `odin`, a BloodHound patch release and Alloy on `fimbulwinter`,
  and on `eden`, last deployed long before the others, two BloodHound minor
  releases with their database and graph migrations, a Postgres patch
  release and the read-only, no-capabilities hardening of the compose
  services. Every `make up` passed its health checks, and no container had
  restarted when they were checked afterwards.
