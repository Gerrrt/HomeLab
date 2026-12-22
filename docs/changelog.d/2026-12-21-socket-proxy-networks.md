- **The soc and bloodhound socket proxies are alone with Alloy.** Each stack
  ran one network, with `docker-socket-proxy` on it beside every service, and
  the proxy allows `GET /containers/{id}/json`, which returns a container's
  environment. Both proxies now sit on an internal `socket-proxy` network shared
  with Alloy alone, as in stacks/lab and stacks/observability, and
  `check_compose_health.py` fails any stack where a socket proxy shares a
  network with a service other than Alloy.
