- **The badge site has no re-assess button.** This corrects the
  2026-12-04 entry on the Silver quick wins, and ADR-0171 and ADR-0178, which
  say the owner saves a section "with its re-assess button". The site reads
  `.bestpractices.json` when a level's edit page is first opened, and only
  fills answers that are still unknown. An answer already given is never
  replaced from the file: `?reanalyze=1` on the edit page's URL marks each
  one that differs with ≠, and it is changed by hand. Read from the badge
  project's `projects_controller.rb`, `chief.rb` and `repo_json_detective.rb`:
  file answers carry confidence 3.5, below the override threshold of 4. [`security.md`](../security.md)
  now says so.
