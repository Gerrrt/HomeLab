- **The household page shows the photo it counted.** Immich lists an album's
  months as `2023-07-01` but fetches one only as `2023-07-01T00:00:00.000Z`, so
  the page counted 45 photos and then found none. It now sends the longer form,
  and says what Immich answered when that fetch fails. Corrects the 2026-12-11
  entry *The household page finds the album's photos*.
