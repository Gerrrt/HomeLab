- **`install-host-audit.sh` starts journald's audit socket by restarting
  journald.** On its first runs on `prometheus` and `trinity`, starting
  `systemd-journald-audit.socket` directly failed: systemd refuses to start a
  socket whose service is already running, and journald always is. The
  installer now enables the socket and restarts journald, which starts it
  first. Refs Gerrrt/Lemmiwinks#429.
