- **The household page picks a real photo of the day.** Glance's `sub` turns
  `now.Unix` into NaN, so the day number the page picked by was garbage and
  matched no photo once the album held more than one. It counts days from
  Pacific time's year and day of the year instead. Corrects the 2026-12-12
  entry *The household page shows the photo it counted*, whose fix was right
  but not the whole cause.
