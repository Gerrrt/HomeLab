- **Glance's Household and Garrett pages are gone** (ADR-0217, superseding
  ADR-0205). They added two tabs to the start page and the Garrett page mostly
  repeated the others, so the start page is back to nine tabs.
  `home.matrix.elysium` still answers, with the tier's root certificate, and
  now lands on Glance's Home page. The six keys the pages read leave the
  render but stay in SOPS until the next sops edit unsets them; the Immich
  key, the album's share link and the Paperless `homepage` token are still to
  be revoked in their apps.
