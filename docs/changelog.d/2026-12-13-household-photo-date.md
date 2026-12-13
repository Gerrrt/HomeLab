- **The household photo says when it was taken.** Immich's timeline gives a
  photo's date as local time with no zone (`2026-11-08T16:05:48.047`), which
  the page read as RFC 3339, failed, and showed as January 1970. It reads the
  date and time without a zone now.
