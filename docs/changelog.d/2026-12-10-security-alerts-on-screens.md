- **Security alerts reach the wall and Glance.** The Loki ruler's 37
  alerts, 31 of them security rules, went to the phones but never to either
  screen, which read only Prometheus's `ALERTS`.
  [ADR-0202](../adr/0202-let-the-reader-token-read-alertmanagers-alert-list.md)
  lets the reader token GET one more path on the ingest proxy,
  `/alertmanager/api/v2/alerts`, and nothing else of Alertmanager's. The
  wall asks it through a fixed `/api/am/alerts` (active, not silenced, not
  inhibited) and Glance through `&alertmanager`; both add only what
  Prometheus does not report. Glance lists them under *From the logs and
  security rules* and names silenced alerts. `check_wall_proxy.sh` checks the
  new kind of handle against its comment, with a self-test case for it.
