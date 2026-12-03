- **Changelog entries are now files, folded weekly.** A new entry is written
  as `docs/changelog.d/YYYY-MM-DD-<slug>.md`, and
  `.github/workflows/changelog-fold.yml` folds the files into this changelog
  every Sunday through one pull request that a person merges
  ([ADR-0169](../adr/0169-write-each-changelog-entry-as-its-own-file.md)).
  In the 14 days to 2026-12-02, 267 commits touched `changelog.md` and 10 of
  the last 38 merged pull requests needed a "merge main" commit, most over
  this file. CI now runs `scripts/fold_changelog.py --check` on the entry
  files.
