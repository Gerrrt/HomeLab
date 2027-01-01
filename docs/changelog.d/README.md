# Changelog entries waiting to fold

Each changelog entry starts life here as its own file, so two pull requests
never edit the same lines of [`changelog.md`](../changelog.md). Every Sunday
`.github/workflows/changelog-fold.yml` folds these files into it through one
pull request that a person merges
([ADR-0169](../adr/0169-write-each-changelog-entry-as-its-own-file.md)).
Until then, the newest entries are the files in this directory.

## Writing one

- **Name:** `YYYY-MM-DD-<slug>.md`, dated the day you write it, the slug in
  lower case letters, digits and hyphens: `2026-12-03-verify-skill.md`.
- **Content:** the entry exactly as it should read in the changelog, starting
  with a top-level bullet (`- **What happened.** …`). No heading: the fold
  puts it under its date.
- **Links:** relative to this directory, so `../adr/0169-….md` and
  `../runbooks/….md`. The fold rewrites them for `changelog.md`.
  A link to another entry file becomes a link to that entry's date, because
  the fold deletes the file.
- **A correction** is a new file that names the entry it corrects. Never edit
  an entry once it is written.

`python3 scripts/fold_changelog.py --check` is what CI runs on these files.
