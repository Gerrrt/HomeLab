# ADR-0217: Retire the Household and Garrett pages from Glance

**Status:** Accepted · 2026-12 · supersedes
[ADR-0205](0205-make-the-household-page-a-family-page-with-a-shared-album.md)
· amends [ADR-0103](0103-retire-homepage-and-serve-the-household-page-from-glance.md)

## Context

[ADR-0103](0103-retire-homepage-and-serve-the-household-page-from-glance.md)
made the household's page a page of Glance, served at `home.matrix.elysium`.
[ADR-0205](0205-make-the-household-page-a-family-page-with-a-shared-album.md)
turned it into a family page with a photo of the day and a card per person,
and on 2026-12-14 a page of Garrett's own followed (#2246): his weather,
teams, meals, calendar, apps and a card per interest.

On 2026-12-15 Garrett looked at the result and rejected it. Glance cannot
hide a page from the bar of tabs, so each of these pages is one more tab on
the operator's start page, and the Garrett page was mostly widgets the other
tabs already show. Two more tabs made the start page more cluttered, not more
useful. He asked for both to go.

## Decision

**Glance has no Household page and no per-person page.** Both page files are
removed, with their mounts, their template tests, the warm-theme style block
that only the Household page used, its icon and the Homelab bookmark to it.

**`home.matrix.elysium` stays, and serves Glance as the start page does.**
The name is the one the household is told, it carries the tier's root
certificate at `/tier-ca.crt`, and the `household-page` probe and objective
measure it. Caddy no longer redirects its bare `/`, so it lands on Glance's
Home page. ADR-0103's acceptance that every Glance page is a URL away for
anyone on the household's page already covers this.

**The retired page's values leave the render, not yet SOPS.** Six keys are
no longer in `COMPOSE_VARS` or the compose file: `GLANCE_IMMICH_API_KEY`,
`GLANCE_PAPERLESS_TOKEN`, `GLANCE_IMMICH_SHARE_KEY`,
`GLANCE_HOUSEHOLD_PEOPLE`, `GLANCE_GARRETT_INTERESTS` and
`GLANCE_GARRETT_CALENDAR`. Only the owner can edit the encrypted file, so they
stay in it until his next sops edit unsets them, and
`controls/credentials.yaml` lists them as retired until then. The Immich key,
the album's share link and the Paperless `homepage` user's token are still
live in those apps until he revokes them.

## Consequences

- The start page has nine tabs again.
- The household has no page of its own. Anyone given `home.matrix.elysium`
  sees the operator's start page, which shows the estate's state but holds no
  credential.
- A per-person page, if one is wanted later, needs a way to keep it off the
  operator's bar of tabs first: a second Glance instance, for example. That
  is a new decision, not a revival of this one.
