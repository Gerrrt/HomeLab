- **The human-read paths follow the estate**, from the 2026-12-21 audit. This
  covers about 75 rows in `.github/`, `CLAUDE.md`, the `.claude/` skills and
  commands, `.sops.yaml`, `ansible/`, `tofu/`, `secrets/*.example.yaml` and the
  gate scripts. Nearly all of it is comments and wording; the `tofu/` edits are
  comments and descriptions, so no plan changes. Four workflow steps change:
  - `eol-watch.yml`'s radar sync runs even when the end-of-life check fails.
  - `state-report.yml` and `weekly-audit.yml`'s patch guard no longer pipe
    into `grep -q` under `pipefail`, where an early exit could make the check
    pass or fail at random.
  - The weekly audit's focus is now the epoch week mod 6, not the ISO week, so
    there is no gap at the turn of the year. The switch repeats focus areas 3
    and 4 and skips 5 and 0, once.
