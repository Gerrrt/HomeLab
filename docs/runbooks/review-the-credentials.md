# Review the credentials

Once a quarter, read the credential inventory, confirm each credential is
still needed and held only where it says, and move the review date
([ADR-0172](../adr/0172-keep-an-inventory-of-every-credential.md)).
`scripts/check_credentials.py` warns in CI and in `make validate` once the
last review is more than 92 days old.

**Time:** about 30 minutes. **Where:** any checkout. Nothing here decrypts a
file or prints a value, so it suits a cloud session as well as a workstation.

## 1. Read every row

Open [`controls/credentials.yaml`](../../controls/credentials.yaml). For each
row in `credentials`, ask four questions:

| Question | If the answer is no |
| --- | --- |
| Is it still needed? A stack that was retired, a token for a job that no longer runs | Remove the value where `in` says, then the key from its template, then the row |
| Is it held only where `in` says? A copy pasted onto a laptop, a password in a note, a value printed into a transcript | Delete the stray copy. If it was ever outside the estate, the row's policy decides: `rotate-on-exposure` means rotate it now |
| Does it grant only what `grants` says? A token that gained a scope, an account that gained admin | Narrow it, or correct `grants` if the wider access is deliberate and an ADR says why |
| Is the policy still right? A vendor that now expires its keys, a bootstrap value that became live | Change `policy`, and say why in the PR |

For each `expires` row, look up its expiry where the issuer shows it: GitHub
under Settings, Developer settings, Personal access tokens, and
`CLAUDE_OAUTH_TOKEN_ISSUED` in `scripts/collect-workflow-state.py` for the
audit's token. Reissue any that lapse within the next quarter now, following
the row's `source`.

Then read the ages. In a full clone (not a shallow one):

```bash
make secret-age
```

It lists every key in a committed `*.sops.yaml`, oldest first, with the date
its ciphertext last changed and its credential's `max_age_days`
([ADR-0173](../adr/0173-hold-sops-keys-to-an-age-from-their-own-history.md)).
A key marked `OVER` is already firing `SecretPastMaxAge`: rotate it the way
its row's `source` or its template says. Rotate any that will pass its limit
before the next review now. A new row for a machine secret gets
`max_age_days: 365`; a personal login gets none.

Read `not_credentials` as well. A key listed there because it grants nothing
must still grant nothing.

## 2. Look for what is missing

The checker proves that every SOPS key, in the templates and in the encrypted
files, and every Actions secret this repository's workflows read has a row.
It cannot see:

- credentials held outside SOPS and Actions, which are `held:` rows;
- Actions secrets in Gerrrt/audit-sync, which are listed by hand;
- credentials stored inside an application's own volume, such as Home
  Assistant's device tokens. `secrets/sensitive.example.yaml` explains why
  those never pass through SOPS.

Ask whether anything was added since the last review in a place like these,
and add a row for it.

## 3. Record the review

In a PR, set `reviewed` to today's date and make any row changes from steps 1
and 2. Add a changelog entry as a file under `docs/changelog.d/`
([its README](../changelog.d/README.md)) that says what the review changed,
or that it changed nothing.

```bash
python3 scripts/check_credentials.py
```

It should end `credential inventory OK` with no warning.
