- **The Kerberoast exercise's two accepted gaps are now detected, confirmed on the lab.**
  A re-run on 2027-01-01 ([exercise](../exercises/2027-01-01-kerberoast-rerun.md))
  drove the chain against the live Wazuh 5.0 estate: a roast scoped to `svc-sql`
  alone raised 100123 (the honey rule 100120 stayed quiet, as it should for a
  request that never touches the honey SPN), and signing in as the cracked
  `svc-sql` from `ragnarok` raised 100133. The config rule 100103 (an SPN added to
  a user), never queried in the 2026-12-15 run, fired too — its first confirmation
  on 5.0. All three findings landed within four to seven seconds, and the roast
  ticket came back AES256, not the RC4 the original run saw before ADR-0218. This
  closes [#2324](https://github.com/Gerrrt/HomeLab/issues/2324); the reuse of an
  ordinary user's credential stays out of scope
  ([#2433](https://github.com/Gerrrt/HomeLab/issues/2433)). Wraps up
  [#2324](https://github.com/Gerrrt/HomeLab/issues/2324).
