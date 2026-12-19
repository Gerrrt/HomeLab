- **Cloud environment verified at rev 8: 12 PASS, 0 FAIL, 0 NOT RUN.** The
  scheduled run came from a fresh setup run provisioned
  `2026-12-19T21:24:03Z`, the weekly cache rebuild of the rev 8 snapshot. Row
  0 passed: `setup-sha256` equals `cloud-setup.sh --setup-sum origin/main`.
  All 7 lint images were present at their pinned digests before any pull,
  `lint.sh --require-all` and `self-tests.sh --require-all` (2635 fixtures
  across 130 suites) were clean, there was no sops or age material, and 52G
  was free. The rev is the one the runbook records; `get_environment` was not
  available to the session.
