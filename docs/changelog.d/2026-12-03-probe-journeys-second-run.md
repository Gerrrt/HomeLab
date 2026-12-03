- **The login journeys say where a login went.** After the Home Assistant
  password fix, `immich` still timed out waiting for `/photos` without saying
  where it was. It and `home-assistant` now fail with the path the page
  stopped on (never the query, which can carry a token), so a forced
  password change or a first-login page reads as `/auth/change-password`
  rather than a 45 s timeout. Only a timeout is reworded: a closed page or
  browser keeps its own message. The runbook says to clear Immich's
  *Require user to change password on first login* and log in once by hand
  ([runbook](../runbooks/enable-the-login-journeys.md), §1 and §4).
