- **The cloud environment's setup script is at rev 7.** Its snapshot predated
  the `setup-sha256` staleness check, so every session's banner asked for a
  rebuild. Only the `rev` line changed (6 to 7), and
  `docs/runbooks/verify-the-cloud-environment.md` mirrors the stored script.
  A session started within about an hour of the bump can still get the old
  snapshot.
