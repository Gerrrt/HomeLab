- **`prometheus` gets a host firewall, in log mode first (ADR-0203).** An
  nftables table of its own, `inet homelab_host`, loaded by
  `homelab-host-firewall.service`, admits `22` and the Grafana and
  speedtest-tracker UIs from three Hicks workstations, the ingest ports from
  the four agents that push (`oracle`, `trinity`, `Saruman`, `gandalf`),
  `6514` from `morpheus` and the decoy's ports from anywhere. It matches a
  published port by the port the client asked for, before Docker's DNAT, so it
  fences what ADR-0128 said a host firewall could not. Everything else is
  logged, and the new Loki rule `HostFirewallRefused` alerts on it.
  `install-host-units.sh` installs the files without starting them, and its
  `--check` fails a port the stack publishes that the ruleset does not name.
  `restore-the-stack.md` §Fence the host starts it in log mode, then enforces
  after a week with a 10-minute way back. Partly supersedes ADR-0128; its
  key-only `sshd` stands. The Loki test harness's lookback budget goes from
  150h to 160h, because the new rule's two cases took it to 150.2h.
