- **The runbook asked for an arrival `PASS` the Mac cannot get.** Updating
  `Saruman`'s Alloy agent from the Mac, `deploy-agent.sh` skipped its arrival
  check: `10.0.99.20:9090` timed out. That is the firewall as documented, since
  Hicks reaches neither ingest port, so the check is skipped on every deploy
  from there to an agent that pushes to `prometheus`.
  [`deploy-merged-changes.md`](../runbooks/deploy-merged-changes.md) §6 now says
  so and gives two queries to run over SSH instead, and
  [`add-monitored-device.md`](../runbooks/add-monitored-device.md) says the
  script exits 0 after a skip. The script and the firewall are unchanged.
  `Saruman`'s own counters showed both stores accepting its data after the
  deploy, with nothing failed or dropped.
