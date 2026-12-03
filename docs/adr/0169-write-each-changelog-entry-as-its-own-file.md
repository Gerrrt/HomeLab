# ADR-0169: Write each changelog entry as its own file, folded weekly

**Status:** Accepted · 2026-12

## Context

`docs/changelog.md` is the record of what happened, newest first, and nearly
every pull request adds to it. In the 14 days to 2026-12-02, 267 commits
touched it, and 10 of the last 38 merged pull requests needed a "merge main"
commit before they could land, most of them over this one file. Two pull
requests that each add an entry under the same date heading conflict even
though neither changes the other's text. With sessions run from a phone,
each conflict is a round trip to `/sync` and another CI run of about 18
minutes.

The file's rule stays: it is a record, and an entry is never rewritten. What
needs to change is only where an entry is written while its pull request is
open.

Three other shapes were weighed:

- **Fold on merge, by a workflow that commits to `main`.** Always current,
  but it gives a workflow write access to the branch converge deploys from,
  and the ruleset admits `main` only through a pull request.
- **Entry files, never folded.** No workflow at all, but the changelog stops
  being one page, and a directory listing on GitHub sorts oldest first.
- **Keep one file and settle conflicts with `/sync`.** The cost this ADR is
  written to remove.

## Decision

**A changelog entry is a file, `docs/changelog.d/YYYY-MM-DD-<slug>.md`, and a
weekly workflow folds the files into `docs/changelog.md` through one pull
request that a person merges.**

- **The file.** It holds the entry exactly as it will read in the changelog:
  one or more top-level bullets and no heading. Its name gives the date, the
  day the entry is written. Relative links are written from the file's own
  directory (`../adr/…`), so `check_docs.py` resolves them where they sit.
- **The fold.** `scripts/fold_changelog.py` moves each entry's text verbatim
  under its date heading, newest first, above anything already there, and
  rewrites only its relative links to suit `docs/`. It changes nothing
  already in `changelog.md`. `.github/workflows/changelog-fold.yml` runs it
  on Sundays and by hand, then opens or updates `changelog/fold`.
- **The gate.** CI runs `fold_changelog.py --check`, so an entry file that
  would not fold fails in the pull request that adds it.
- **A correction** is a new entry file that names the entry it corrects, as
  before; an entry already folded is never edited.

## Consequences

- **Two pull requests no longer conflict over the changelog**, since each
  adds a file nobody else writes. The fold pull request is the only one that
  edits `changelog.md`, once a week.
- **The newest entries are in two places until the fold merges**:
  `docs/changelog.md` and `docs/changelog.d/`. The changelog's introduction
  says so.
- **One more pull request a week** to read and merge. It contains only moved
  text, so reading it is a skim.
- **Instructions that say "add a `docs/changelog.md` entry"**, in runbooks
  written before this, mean an entry file now. CLAUDE.md says so once rather
  than each runbook being edited.
