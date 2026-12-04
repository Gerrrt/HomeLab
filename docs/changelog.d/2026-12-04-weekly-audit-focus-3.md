- **`scripts/README.md` says which validate rows `validate.sh` skips.** It
  said `validate.sh` runs every row of its validate table but the last seven.
  The weekly audit's focus 3 found that it never calls
  `check_close_keywords.py`, which CI runs as its own workflow, and a review of
  that fix found two more it skips, `check_hardened_boot.sh` and
  `require-no-skip.sh`, both CI-only, and two of the seven,
  `check_image_metadata.py` and `check_negative_fixtures.sh`, that it does run
  through `lint.sh`. The paragraph now names all eight skipped rows and where
  each runs. Two drifts in `.github/OVERVIEW.md` are open for the owner, since
  the audit may not edit `.github/`: the Dependabot section omits the
  Dockerfile and npm entries, and it says every workflow starts from
  `contents: read` where two start from none (Refs #2044, Refs #2045). The
  timer schedules, the workflow triggers, the script rows and the flags the
  runbooks use all matched.
