- **Every warning and critical alert says what to do first.** The wall and
  Glance could say that an alert fired, but not where to start: 162 of the
  170 warning rules named no runbook. Each of the 231 warning and critical
  rules now carries a `first_step` annotation, one line, and a
  `runbook_url`. A warning with no runbook of its own points to a section of
  the new [`triage-a-warning.md`](../runbooks/triage-a-warning.md), one per
  family of alerts. `scripts/check_docs.py` now fails a warning or critical
  rule that is missing either, where it checked only the criticals'
  runbooks before. The phone notification shows the first step under the
  host. `make docs` writes `stacks/sensitive/wall/alert-guide.json` from the
  rules ([`alert_guide.py`](../../scripts/alert_guide.py)), so the wall and
  Glance can show each alert's first step and runbook without reading
  Alertmanager: they see only `ALERTS`, which carries no annotations.
