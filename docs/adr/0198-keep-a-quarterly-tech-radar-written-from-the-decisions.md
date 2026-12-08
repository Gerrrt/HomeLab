# ADR-0198: Keep a quarterly tech radar, written from the decisions

**Status:** Accepted · 2026-12

## Context

The 2026-11-30 audit handoff planned a quarterly tech radar for Q4. Nearly two
hundred ADRs adopt, trial or decline a tool, a platform or a practice, and
there is no one place that says which stand where. A reader who wants to know
whether Renovate, Sigma or Proxmox clustering is in use has to know which ADR
to open, and several declines (KICS, Checkov, pre-commit and the rest of the
handoff's list) were made in the plan, with no ADR at all.

A radar that is only prose goes stale the way an inventory table did before
`gen_docs.py`: the decision moves and the summary does not.

## Decision

**`docs/radar.yaml` places each tool, platform, technique and language in one
of four rings, adopt, trial, assess and hold, and cites the ADRs that put it
there. `docs/radar.md` is written from it by `make docs`. It is reviewed once
a quarter, and the weekly End-of-life watch opens an issue when it is
overdue.**

- **The rings** are the usual four, defined for this estate. Adopt: in use and
  proven, which means it has run and something would fail if it stopped.
  Trial: in use and decided, not yet proven over a quarter. Assess: worth
  deciding, not in use. Hold: declined or retired.
- **Every blip cites its decision.** One in adopt or trial must cite an ADR,
  and every ADR cited must exist. One in assess or hold may give a `why`
  instead, so the handoff's declines are on the radar without inventing an
  ADR for each.
- **The radar is a map, not a decision.** A blip moves when a decision does.
  Taking something off hold is a new ADR, never a radar edit alone.
- **Written, not checked.** `scripts/check_radar.py` renders the tables, and
  `gen_docs.py` calls it for the GENERATED block, so `make docs-check` in CI
  fails a stale table or a radar that breaks the rules above, with no CI step
  of its own.
- **Quarterly, with a reminder that needs nothing new.** `reviewed` dates the
  last full read. `check_radar.py --sync-issue` runs as a second step of
  `eol-watch.yml`, which already runs weekly with an issue-writing token, and
  opens one issue when the review is more than 92 days and a week old. The
  review is `review-the-tech-radar.md`.

## Consequences

- The first radar, reviewed on 2026-12-08, places every tool and practice
  the ADRs and the audit plan name; the counts are in `docs/radar.md`.
- A new ADR that adopts or declines something should add its blip in the
  same pull request. Nothing enforces that: the quarterly review's second
  step lists the ADRs accepted since the last one, which is what catches a
  missed blip.
- The rings say what the decisions say, not whether they are right. The
  review is a person's.
- No picture. The radar is four tables, one per ring, which read on a phone
  and in a diff. A rendered radar is a later choice, from the same YAML.
- The review issue is not a control: the catalogue (ADR-0154) proves
  controls from jobs, workflows and required checks, and a document's date
  is none of those.
