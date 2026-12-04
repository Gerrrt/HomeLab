# ADR-0173: Date each SOPS key from its own history, and alert on machine secrets left unchanged for a year

**Status:** Accepted · 2026-12 · builds on
[ADR-0172](0172-keep-an-inventory-of-every-credential.md)

## Context

The 2026-11-30 audit handoff asked for a check on the age of the secrets in
SOPS. A SOPS file records one `lastmodified` for the whole file, so it cannot
say which key changed. A file holding thirty keys looks fresh after any one
of them changes.

Git can say. SOPS rewrites a value's ciphertext only when the value changes,
and leaves every other line alone. This was checked against this
repository's history on 2026-12-04: the commit that added the login probe's
six keys to `observability.sops.yaml` changed those six lines, the MAC and
`lastmodified`, and nothing else. So the last commit to touch a key's line is
when that key last changed, and `git blame` reads it without a decryption key.

Which secrets should have a limit is a policy question. NIST SP 800-63B
advises against making people change their passwords on a schedule, because
it leads to weaker ones. Machine secrets are different: nobody has to
remember them, and an old token is more likely to have been copied somewhere
and forgotten. The owner chose, on 2026-12-04, a year for machine secrets and
no limit on personal logins.

## Decision

**`scripts/check_secret_age.py` dates every committed SOPS key by `git
blame`, and `SecretPastMaxAge` warns when one is older than its credential's
`max_age_days` in `controls/credentials.yaml`.**

- **The limit belongs to the credential, not the key.** A row with
  `max_age_days` applies it to every SOPS key the row names, so copies of one
  token in two files are held to the same limit.
- **365 days on machine secrets**: tokens, API keys, service and database
  passwords and the topic names and URLs that work as credentials. There is
  no limit on personal logins (admin passwords and their hashes), on
  `bootstrap-only` values, which are inert after the first start, or on
  `never` rows. The checker refuses a limit on the last two.
- **The alert, not CI, deals with age.** On `make up`, the observability
  stack writes `homelab_secret_last_changed_timestamp_seconds` and
  `homelab_secret_max_age_seconds` per key. CI checks only that each limit is
  well formed, and warns about a key already past it, because a date passing
  should not block an unrelated merge.
- **`make secret-age` prints every key's age** for the quarterly review in
  [`review-the-credentials.md`](../runbooks/review-the-credentials.md).

## Consequences

- No key is near a limit today. The oldest changed in August 2026, so the
  first alert cannot fire before August 2027.
- A rotation clears the alert once its ciphertext is committed and converge
  deploys it. A value changed on a host and never committed still reads as
  old, which is correct: a rebuild would bring back the old value.
- A shallow clone dates every line to its boundary commit. The checker
  refuses to report or write the series from one. The deployment checkouts
  are full clones (`converge-the-host.md`).
- Reformatting a SOPS file by hand would move every key's date. Nothing here
  does that: `make secrets-edit` goes through SOPS.
