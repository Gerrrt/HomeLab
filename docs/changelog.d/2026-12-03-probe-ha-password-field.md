- **The Home Assistant login journey no longer mistakes the "Show password"
  button for the password field.** With the probe rebuilt on `prometheus` at
  21:12 UTC, `home-assistant` failed at once with a strict mode violation:
  `getByLabel(/password/i)` matched two elements, the field and the button
  beside it, whose label is "Show password". The journey now asks for the
  field as a text box. One round of it alone, in a throwaway container with
  the probe's own account, passed in 2.5 s. `immich` still fails, waiting
  45 s for a page it never reaches, and its cause is not known.
