- **The login journeys' first run with accounts, and a runner that says where
  a journey stuck.** With the six `PROBE_*` keys rendered on `prometheus`,
  `home-assistant` failed twice with only `timed out after 60s`: Playwright's
  own step timeout equalled the journey's, so the race won and the step that
  hung was never named. A round that `docker restart` cut short also lost
  every journey after the one running, because an error closing its browser
  context escaped the round and nothing was written. Each step now gets three
  quarters of the journey's time, and a FAIL line carries the call log's
  "waiting for" or "navigating to" line, which names the locator or URL,
  never a line that could echo a typed password. A lost browser is launched
  again for the next journey, a failed context close is logged, and the
  round's textfile is written however the round ends. The Home Assistant
  journey finds its fields by label, as its web components' inner inputs do
  not reliably carry `name="username"`, and counts any page outside `/auth/`
  as logged in. `immich` and `paperless` had not finished a round when this
  was written ([runbook](../runbooks/enable-the-login-journeys.md), §4).
