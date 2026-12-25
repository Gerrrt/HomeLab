- **`make secrets-verify-backup STACK=gjallarhorn` now works.** The verifier's
  completeness check (section 5 of `scripts/verify-key-backup.sh`) read the list
  of keys the decrypt must contain from `stacks/<stack>/compose.yaml`, so a
  secret that belongs to no stack — gjallarhorn's operator config (ADR-0214) —
  died with `no such compose file` *after* the backup key had already decrypted
  the file. It now falls back to the keys `secrets/<stack>.example.yaml` defines
  when there is no compose file, requiring at least one of them in the result
  (an empty or truncated decrypt with a zero exit is still refused) and allowing
  deferred keys like `WIREGUARD_PRIVATE_KEY` to be absent.
  - The check moved into a `completeness()` function so it can be tested without
    sops or age — the real decrypt can only run where the private key lives, so
    CI never ran it. `scripts/verify-key-backup.sh --self-test` drives it with
    fabricated plaintext over both shapes, and `scripts/self-tests.sh` discovers
    it.
  - Stack secrets are unchanged: they are still held to their compose guards,
    and observability to its SNMP and Alertmanager names.
