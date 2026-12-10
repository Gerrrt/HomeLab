- **The household page is a family page**
  ([ADR-0204](../adr/0204-make-the-household-page-a-family-page-with-a-shared-album.md)).
  `home.matrix.elysium` opens with a greeting and a photo of the day from one
  Immich album the household shares with the page, then a card for each
  person with their picture, a line about them and their own links, in warmer
  colours that only that page gets. Who is in it (`GLANCE_HOUSEHOLD_PEOPLE`)
  and the album's share-link key (`GLANCE_IMMICH_SHARE_KEY`) are in SOPS, and
  both are optional: until they are set, each card says what to set. The
  template check gained an `options` key for a case, and matches a fetched
  URL as a prefix.
