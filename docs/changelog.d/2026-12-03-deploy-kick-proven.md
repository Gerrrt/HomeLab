- **The deploy kick works end to end on `prometheus`.** After #2011 merged,
  the kick finished at 14:48:55 UTC and the converge unit started in the same
  second, finishing at 14:49:43. After #2012, the listener logged the ping
  for `abecd8ea` at 15:30:00, and converge ran two minutes later. That run
  had nothing to do, because the hourly run at 15:29:58 had already pulled
  the commit. Earlier, at 14:08, an interactive login on the host ran three
  `systemctl daemon-reload` and a `daemon-reexec`, which restarted the
  listener. Its first two connections failed (ntfy.sh did not resolve, then
  the connection was reset), and its retry loop reconnected within seconds.
  The listener on `trinity` has not yet been seen to take a ping
  ([`converge-the-host.md`](../runbooks/converge-the-host.md),
  [ADR-0159](../adr/0159-kick-converge-from-a-ci-green-ping.md)).
