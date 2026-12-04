- **SOPS keys are dated one by one, and machine secrets alert after a year.**
  `scripts/check_secret_age.py` reads when each key of each committed
  `secrets/*.sops.yaml` last changed from `git blame` on its ciphertext line,
  since SOPS rewrites a value only when it changes. Machine secrets in
  [`controls/credentials.yaml`](../../controls/credentials.yaml) now carry
  `max_age_days: 365`, and `SecretPastMaxAge` warns once a key is past its
  limit. Personal logins have no limit, following NIST SP 800-63B. `make
  secret-age` lists every key's age for the quarterly review. Today the
  oldest key changed in August 2026, so nothing is near the limit
  ([ADR-0173](../adr/0173-hold-sops-keys-to-an-age-from-their-own-history.md)).
  The Miniflux row is split in two, so its database password has a limit and
  its admin login does not.
