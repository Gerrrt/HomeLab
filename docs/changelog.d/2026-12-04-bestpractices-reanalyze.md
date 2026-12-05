- **The badge site has no re-assess button.** This corrects the
  2026-12-04 entry on the Silver quick wins, and ADR-0171 and ADR-0178, which
  say the owner saves a section "with its re-assess button". The site reads
  `.bestpractices.json` when a level's edit page is first opened, and only
  fills answers that are still unknown. To pull in a changed answer, open the
  edit page with `?reanalyze=1&overrides=*` on its URL, then save; read from
  the badge project's `projects_controller.rb`. [`security.md`](../security.md)
  now says so.
