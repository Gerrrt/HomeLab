- **The login journeys' second run, and failures that say where login went.**
  With #2018's step names, the round at 22:20 UTC on `prometheus` named both
  remaining faults. `home-assistant` stopped on `getByLabel(/password/i)`,
  which matched the password field and its show-password button; the journey
  now finds the password by its input type. `immich` timed out waiting for
  `/photos` without saying where it was. It and `home-assistant` now fail
  with the path the page stopped on (never the query, which can carry a
  token), so a forced password change or a first-login page reads as
  `/auth/change-password` rather than a timeout. The runbook says to clear
  Immich's *Require user to change password on first login* and log in once
  by hand. `paperless`, `glance-render` and `wall-render` passed
  ([runbook](../runbooks/enable-the-login-journeys.md), §1 and §4).
