---
name: host-handoff
description: Write one paste-ready block for an SSH session on a lab host, for work a cloud session cannot do.
disable-model-invocation: true
argument-hint: "<host name>"
---
1. Read docs/security.md "What this repository deliberately does not publish". Nothing it lists
   goes in the block. No secrets, no decrypted values.
2. Find the runbook in docs/runbooks/ that covers this work on that host and read it first. If none
   does, say so and stop. Take host facts from docs/network.md, never from memory.
   A query to Prometheus or Loki runs on `prometheus` against `localhost:9090` and
   `localhost:3100`. The host's address on those ports, `10.0.99.20`, is the ingest proxy: TLS
   with a token per client (ADR-0067, ADR-0086). A plain `curl` to it gets nothing, and a
   query that greps the reply then reads as MISSING.
3. Write one fenced block to paste into an SSH session on the host, containing:
   - the branch, or the merged commit on main, the work is at;
   - the exact commands in order, each with the output it should print;
   - the rollback, in order;
   - the runbook and section each step comes from.
4. Reply with the block and nothing the host session does not need.
