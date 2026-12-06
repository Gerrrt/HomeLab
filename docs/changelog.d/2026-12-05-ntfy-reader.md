- **The in-house ntfy has a third user, `reader`.** It reads the three alert
  topics by bearer token and cannot publish, so a Claude Code session on the
  operator's MacBook can see what was sent without SSH to `trinity`. Its token
  is `NTFY_READER_TOKEN` in `secrets/sensitive.sops.yaml`, with its one other
  copy in `~/.config/ntfy/client.yml` on the Mac; the inventory row is
  `ntfy-reader` ([`stacks/sensitive/README.md`](../../stacks/sensitive/README.md)).
