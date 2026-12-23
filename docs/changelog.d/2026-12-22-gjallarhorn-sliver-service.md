- **`build-gjallarhorn.md` now sets up Sliver as a durable service.** §2 step 3
  replaces the placeholder "not yet done" note with a systemd unit: a dedicated
  unprivileged `sliver` user, `SLIVER_ROOT_DIR=/var/lib/sliver`, the sandbox of
  `redteam-c2-infra`'s `sliver_teamserver` unit, and `sliver-server daemon`
  bound to `10.0.30.33:31337` behind §4's fence.
  - The operator config is cut as the same user and root directory, after the
    service is enabled, so it is signed by the CA the daemon makes. A config
    made as root against a different `~/.sliver` would be refused once the
    service ran as `sliver`.
  - §5 gains a verify step for the service: `enabled`, running as `sliver`, and
    listening on `31337`.
  - Written here, not yet set up on the live guest; nothing in the step has run
    there. Unlike §4's fence, which was applied and tested on 2026-12-22.
