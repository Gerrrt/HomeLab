# ADR-0205: Make the household page a family page, with a shared Immich album

**Status:** Superseded · 2026-12 · by
[ADR-0217](0217-retire-the-household-and-garrett-pages-from-glance.md) · accepted 2026-12
· extends [ADR-0103](0103-retire-homepage-and-serve-the-household-page-from-glance.md)

> [!NOTE]
> Wholly superseded: [ADR-0217](0217-retire-the-household-and-garrett-pages-from-glance.md)
> retires the Household page with its photo and family cards. The text here
> is left as written, per ADR-0001 and ADR-0115.

## Context

[ADR-0103](0103-retire-homepage-and-serve-the-household-page-from-glance.md)
made the household's page a page of Glance at `home.matrix.elysium`: a
directory of the household's apps, the time, the weather, two counts and,
since [ADR-0146](0146-let-glance-read-mealies-meal-plan-with-a-user-of-its-own.md),
the week's meals. On 2026-12-10 the operator asked why it was not more
household-friendly: a section for each person who lives here, pictures, and
the feel of home rather than of a link list. He chose a family page with
photos over one without, or over leaving it a directory.

Three things stand in the way:

- **This repository is public.** Names, faces and each person's own links say
  more about the people in a house than about a homelab, and
  [`docs/security.md`](../security.md) already withholds less than that.
- **Glance reads JSON, and the browser shows the pictures.** Glance can fetch
  an album's list server-side, but an `<img>` is fetched by the browser of
  whoever views the page, so whatever lets that browser load a photo is in
  the page.
- **Immich has no read-only key for one album.** An API key with
  `asset.view` sees every photo its owner can. A shared link is the one
  credential Immich scopes to a single album.

## Decision

1. **The household page becomes a family page.** It opens with a greeting and
   a photo of the day, then a card for each person, then the apps, help and
   the rest as before. It keeps ADR-0103's promise: no status, no feeds,
   nothing of the operator's.
2. **The people are in SOPS, not in this repository.**
   `GLANCE_HOUSEHOLD_PEOPLE` is one line of JSON: each person's name, the id
   of their picture, a line about them and their own links. It is not a
   credential, and it is in SOPS for the reason Glance's lists are
   ([ADR-0100](0100-grow-glance-into-a-homelab-page-and-keep-the-operators-lists-in-sops.md)).
3. **The pictures come from one shared Immich album.** The household picks
   an album for the page and shares it by link, with download and upload
   off. Its key, `GLANCE_IMMICH_SHARE_KEY`, can see that album and nothing
   else. Glance asks Immich for the album's list with the key in a header,
   so the list stays out of Caddy's access log. The photos are loaded by the
   browser, so their addresses carry the key, and **anyone who can view the
   page can read the key and open that album.** That is accepted: the page
   is reached by the household, who can already open every photo in Immich,
   and the album holds only what the household chose to put on its own
   front page. Deleting the link in Immich revokes it at once.
4. **Both values are optional.** Compose defaults them to empty, and each
   card says what to set. Merging this before they are in SOPS stops
   nothing.
5. **The warmer look is scoped by a marker, not a second theme.** Glance has
   one theme per instance. The photo card renders a `household-home`
   element, and a `:has()` rule in `glance.yml`'s `document.head` changes the
   theme's colour variables only where that element is.

## Consequences

- The household page is the one Glance page whose look and content depend
  on values a reader of this repository cannot see. A rebuild needs the two
  SOPS values, or the page shows its "what to set" lines.
- The share key is the first credential on any page of this estate that a
  viewer can read. It is in `controls/credentials.yaml` with that said, and
  rotating it is deleting the link and making a new one.
- An Immich album link can come back without its assets. The photo card then
  asks for the album by its id with the same key. If an upgrade changes both
  answers, the card says Immich answered and shows no photo, and nothing
  else on the page is affected.
- ADR-0103's "a directory, not a status page" still holds. "Nothing of the
  operator's" now has an exception: the operator is one of the people in
  the household, and he has a card like everyone else.
