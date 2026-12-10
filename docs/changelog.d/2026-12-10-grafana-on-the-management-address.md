- **Grafana and speedtest-tracker publish on the management address.** Their
  UIs were published on `0.0.0.0` through `BIND_ADDR`, unlike the ingest
  proxy and the syslog receiver, which already used `10.0.99.20`. `BIND_ADDR`
  is now `10.0.99.20` in `stacks/observability/.env.example` and as the
  compose default. Today that changes no reachability, since `prometheus` has
  one interface, but an interface added later no longer carries either UI.
  Docker's wait for the address at boot (ADR-0105) already covers it.
  `architecture.md` and `deploy-stack.md`'s bind checks say so.
