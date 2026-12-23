- **The hyphenated checkers are held to the fixture rule too.**
  `check_negative_fixtures.sh` looked for `scripts/check_*` only, so the four
  `check-*.sh` could have had no fixtures and nothing would have said so. It now
  reads both spellings.
  - Three of the four already had a suite. `check-ruleset.sh`, which compares
    the ruleset on `main` with `.github/rulesets/main.json`, had none.
  - It has one now, offline, against a stubbed `curl`: drift in each direction,
    a changed parameter, a dropped required check, a ruleset switched off, and
    a request that fails. Nothing was added to `negative-fixtures-exempt.txt`.
