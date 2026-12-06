- **A decoy answers on the management segment.** OpenCanary runs on
  `prometheus` as part of the observability stack, with fake FTP, telnet, web,
  MSSQL, SSH (on 2222), MySQL, RDP, VNC and Redis services on its management
  address. Nothing legitimate connects to them, so any connection raises the
  critical alert `DecoyTouched`, naming the source and the port. Typed
  passwords are blanked before the events reach Loki. The image is built from
  a digest-pinned slim Python base with OpenCanary pinned by hash, and runs
  as `nobody` with no capabilities (#2113,
  [ADR-0187](../adr/0187-put-an-opencanary-decoy-on-the-management-segment.md)).
