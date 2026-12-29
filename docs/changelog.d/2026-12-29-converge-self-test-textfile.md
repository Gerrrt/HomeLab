- **`converge.sh --self-test` no longer writes a false deploy to the host's
  own metrics.** Its fixtures called `record-applied.sh` without a
  `TEXTFILE_DIR`, so on a host whose user can write the real textfile
  directory each run left `homelab-applied-observability.prom` holding a
  throwaway repository's revision and the current time. Glance's Homelab page
  can list that as a deploy. `trinity`, which does not run `observability`, had
  such a file; a comparison on 2026-12-29 first took it for a leftover of an old
  deploy, until a self-test run rewrote it. On `prometheus` a run would have
  replaced the stack's true record until its next `make up`; that was not
  checked. Converge's own decisions were never affected: they read the record
  inside `.git`. The self-test now keeps the file in its fixture and checks that
  it does. A stray file already on a host stays until it is deleted
  ([`converge-the-host.md`](../runbooks/converge-the-host.md)).
