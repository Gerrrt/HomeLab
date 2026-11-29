# ADR-0146: Let Glance read Mealie's meal plan, with a user of its own

**Status:** Accepted · 2026-11 · supersedes the consequence of
[ADR-0060](0060-add-mealie-to-the-sensitive-tier-as-recipes.md) that the
front page "links to it and does not read it", and widens what
[ADR-0103](0103-retire-homepage-and-serve-the-household-page-from-glance.md)
says the Household page's keys can do

## Context

The household has started planning meals in Mealie, and the operator wants
the week's plan on the start page and on the Household page, so nobody opens
Mealie to see what is for dinner.

ADR-0060 ruled this out for Homepage: Mealie's API tokens carry every right
of the user they belong to, and there is no read-only scope. That is still
true of the pinned v3.31.0. Two ways around it were looked at first:

- **The meal-plan iCal feed.** v3.31.0 serves the household's plan at
  `/api/households/mealplans/ical/<token>`, read-only, unlocked by a secret
  in the URL. Glance cannot use it: its `custom-api` widget hands a template
  only a JSON parse of the body, and an iCalendar body parses to nothing
  (gjson returns an empty result for text that does not start as JSON), so
  the feed never reaches the template. Measured against Glance v0.8.8's
  source, 2026-11-29.
- **A user with fewer rights.** Mealie's permissions are four switches:
  invite, manage the group, manage the household, and organise the group's
  data. All four off is the floor. A member of the household with none of
  them can still create, edit and delete recipes and meal-plan entries in
  that household. There is nothing lower.

## Decision

**Glance holds the API token of a Mealie user of its own, `glance`, and
reads the next seven days of the household's meal plan with it.**

- `glance` is not an admin, has all four permission switches off, and
  belongs to the household whose plan it shows. *Advanced* is on, because
  Mealie only shows the API Tokens page to advanced users.
- The token is `GLANCE_MEALIE_TOKEN` in `secrets/sensitive.sops.yaml`. Glance
  sends it only to `recipes.matrix.elysium`, from `trinity`, in an
  `Authorization` header, which Caddy's access log redacts.
- The widget asks two things: `GET /api/groups/self`, for the group's slug in
  recipe links, and `GET /api/households/mealplans` for today through six
  days on. Both are reads. Glance has no way to send anything else from a
  page: what it fetches is written in `glance/`, and nothing a visitor types
  becomes a request.
- `glance` is a service account, like Miniflux's `glance` and Paperless's
  `homepage`. It is not a third person, so it is not
  [ADR-0022](0022-expire-the-sso-deferral-when-the-tier-holds-real-data.md)'s trigger 3.

## Consequences

- **A credential on the start page can now write.** Anyone who reads the
  token out of `trinity` or SOPS can edit or delete the household's recipes
  and meal plans, but cannot touch other households' data, users or
  settings. Mealie's data is backed up nightly with its volume, so a
  vandalised recipe is restorable. This is the cost ADR-0060 named, now
  accepted for a credential that never leaves `trinity`.
- **The Household page's promise changes by one word.** ADR-0103 says its
  numbers are read with read-only keys. The meal plan is read with a key that
  is not read-only. It is still the only thing that page reads from it, and
  the page still shows no status and nothing of the operator's.
- **Recipe names reach the page as text.** Recipes can be imported from any
  URL, so a name is untrusted. The template prints it through Go's
  `html/template`, which escapes it, and never through `safeHTML`.
- **The day is Mealie's zone, roughly.** The container has no time zones, so
  "today" is UTC minus eight hours, which is Pacific Standard Time. In summer
  the day changes at 01:00 instead of midnight.
- **If Mealie ever grows a read-only scope, or Glance learns to read
  non-JSON**, either is the way back to a key that can only read, and this
  ADR's cost goes away.
