- **Actual counts failed logins per device again.** `ACTUAL_TRUSTED_PROXIES`
  still named Caddy's `172.28.99.2`, its address on `sensitive`, after #2258
  moved Actual onto `actual-front` alone. No request came from that address, so
  Actual took Caddy for the client: five wrong passwords from any one device
  would have locked every device out of the budget for fifteen minutes.
  `actual-front` now has a fixed subnet, `172.28.98.0/24`, whose only members are
  Caddy and Actual, and Actual trusts that subnet. It was found by the
  2026-12-21 audit (X222). The test from two devices is in the pull request.
