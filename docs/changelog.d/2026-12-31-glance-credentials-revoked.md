- **The retired Glance pages' credentials are revoked, and #2351 is closed.**
  [ADR-0217](../adr/0217-retire-the-household-and-garrett-pages-from-glance.md)
  took the Household and Garrett pages away and left three credentials live.
  The owner has now deleted the Immich API key, the Immich album's shared link
  and the token of the Paperless-ngx user `homepage`, each in its app. The
  apps' databases, read on 2026-12-31, hold no API key, no shared link and no
  token for that user. The user itself is still there, with no token. The six
  keys the pages read, those three and three private lists that open nothing,
  are out of `secrets/sensitive.sops.yaml` and `controls/credentials.yaml`.
  Nothing rendered them, so nothing was redeployed (audit findings F0111 and
  F1133, [#2351](https://github.com/Gerrrt/HomeLab/issues/2351)).
