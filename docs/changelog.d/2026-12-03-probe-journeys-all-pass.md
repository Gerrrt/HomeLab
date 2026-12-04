- **All five probe journeys pass on `prometheus`.** With the accounts'
  logins rendered, #2032's Home Assistant password locator and #2033's
  failure paths in, and the Immich probe account's password reset by an admin
  and set back to its SOPS value (the old one had stopped logging in, cause
  unknown), the first round after a restart passed every journey:
  `home-assistant`, `immich` and `paperless` in 1.4 to 2.2 s. Glance's
  weather and Google Sheets cards timed out in the same round, logged as not
  yet failures ([runbook](../runbooks/enable-the-login-journeys.md), §4).
