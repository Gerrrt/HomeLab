- **Glance's Homelab page says where and what to do, and how the proofs
  stand.** The *Estate* panel lists each warning and critical under *Needs
  you*, criticals first, with the host it is on, how long it has been active,
  a link to its runbook section and a "Do:" line, all from the wall's
  `alert-guide.json`. A wall that does not answer costs the steps and says
  so; the alerts still show. A new *Assurance* card shows each SLO's error
  budget left, controls near the end of their window or unproven, the
  restore drill's age, silences that end within a week and scheduled
  workflows that are late or disabled, each with what to do when it is not
  well. `check_glance_templates.sh` can now point a URL a template fetches
  itself at its stand-in (`fetches`) and pick a widget by page (`page`), and
  has cases for both cards. A step that names a scrape address now names the
  host behind it, on the wall as well.
