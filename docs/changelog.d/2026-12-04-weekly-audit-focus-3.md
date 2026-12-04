- **`scripts/README.md` no longer says `validate.sh` runs the close-keyword
  check.** The weekly audit's focus 3 found that the validate table claimed
  every row but the last seven, and `validate.sh` never calls
  `check_close_keywords.py`: CI runs it as its own workflow. The sentence now
  names it as the exception. Two drifts in `.github/OVERVIEW.md` are open
  for the owner, since the audit may not edit `.github/`: the Dependabot
  section omits the Dockerfile and npm entries, and it says every workflow
  starts from `contents: read` where two start from none (Refs #2044, Refs
  #2045). The timer schedules, the workflow triggers, the script rows and the
  flags the runbooks use all matched.
