- **The household page finds the album's photos.** It said the shared album
  was empty when it was not: Immich 3 returns an album share link without its
  photos, and its album endpoint no longer lists them either. The page now
  counts the album's photos through Immich's timeline, with the same share key,
  and fetches only the month that holds today's photo. Corrects the
  2026-12-10 entry *The household page is a family page*, which described
  asking for the album by its id.
