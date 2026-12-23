- **The bloodhound stack's socket proxy and Alloy match the other copies again.**
  Both blocks are copied by hand into six compose files, and bloodhound's had
  drifted: neither service had a healthcheck, Alloy waited only for the proxy
  to start, and Alloy had no memory limit on a guest it shares with the graph
  database. It now has the healthchecks the other five have and the 1024 MiB
  limit that soc, sensor and analyst give theirs, a bound and not a
  measurement. The socket proxies in bloodhound, sensor and analyst also had no
  `pids_limit`, because those files have no shared defaults to inherit it from;
  all three now set the 512 the others run with. Not deployed yet: `eden`,
  `fimbulwinter`, `fenrir` and `garuda` each need a `make up`.
