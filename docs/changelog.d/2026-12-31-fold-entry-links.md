- **The weekly changelog fold works again.** The 2026-12-27 run failed and
  opened no pull request, because some waiting entries link to other entries.
  The fold deletes the files those links name, so `check_docs.py` found dead
  links in the folded changelog. `scripts/fold_changelog.py` now turns a link to
  another entry into a link to that entry's date heading.
