- **A container that is up but not working now raises a warning.** If the
  wiki's Postgres failed while `wiki-db` kept running, nothing said so:
  `ContainerGone` sees only a container that disappears, and the web probe's
  `/healthz` does not use the database. `collect-container-state.sh` now
  records each healthcheck's result as `homelab_container_healthy`, and
  `ContainerUnhealthy` fires when it has been bad for 20 minutes, which takes
  two of the collector's runs. It covers the wiki on `oracle` and the media
  stack on `smaug`
  ([#2356](https://github.com/Gerrrt/HomeLab/issues/2356), finding X211).
  - Measured on `oracle` by pausing `wiki-db` for 23 seconds: `/healthz`
    answered 200 throughout, and so did `/home` and `/sitemap.xml`, so none of
    the three can stand in for a check of the database. The collector read
    `wiki-db` as 0, and all three containers were healthy again within a
    minute.
  - The collector's `--created-only` is now `--no-running`, since health is
    written either way. `oracle` needs `make install-agent-collectors` for the
    script and its unit before the alert can see the wiki.
