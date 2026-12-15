- **`fimbulwinter` gets its own token at the lab's ingest proxy.**
  `INGEST_TOKEN_FIMBULWINTER` joins the lab's Caddy map as `fimbulwinter
  agent` on the relay's next two ports, 9107 and 3107, bound in
  `ingest-relay/relay.alloy` with `bloodhound` as its extra job, as `eden`'s
  is. Its age key, written by `make secrets-init` on the guest on
  2026-12-15, replaces the placeholder in `.sops.yaml`.
  [`build-fimbulwinter.md`](../runbooks/build-fimbulwinter.md) §6 now says how
  the two ciphertexts reach the branch, since the guest's clone cannot push.
