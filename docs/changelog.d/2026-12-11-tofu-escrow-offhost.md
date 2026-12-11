- **`tofu/`'s state passphrase is rotated, and its escrow is off
  `prometheus`'s key.** `secrets/tofu.sops.yaml` joins the backup rule
  ([ADR-0206](../adr/0206-encrypt-the-backups-to-keys-no-host-holds.md)): the
  operator's key on `desktop-02` and the offline medium's. Re-encrypting alone
  would have changed little, since git history keeps every old escrow and the
  estate key opens them, so `scripts/rotate-tofu-passphrase.sh` changes the
  passphrase itself on `phoenix`. It rewrites the state twice through
  OpenTofu's fallback, set by `TF_ENCRYPTION`, by `state pull | state push`,
  so the state is never in plaintext on disk. Its `--self-test` rotates a
  canary state in CI. Backups of `phoenix`'s state taken before the rotation
  still open with the old passphrase until `golem` ages them out. Refs
  Gerrrt/Lemmiwinks#426.
