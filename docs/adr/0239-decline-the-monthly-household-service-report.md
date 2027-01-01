# ADR-0239: Decline the monthly household service report

**Status:** Accepted · 2026-12 · amends
[ADR-0162](0162-hold-household-services-to-objectives-from-their-probes.md)
· decides [#2325](https://github.com/Gerrrt/HomeLab/issues/2325)

## Context

[ADR-0162](0162-hold-household-services-to-objectives-from-their-probes.md)
gave each household service an availability objective and recorded how much
of its error budget is left. It noted that a monthly family service report
was not built, and what one would read. The audit of 2026-12-21 (F0135)
asked for that gap to be built or declined
([#2325](https://github.com/Gerrrt/HomeLab/issues/2325)).

Most of what a report would say is already shown or watched:

| What a report would say | Where it is now |
| --- | --- |
| How much of its error budget each service has left | Glance's *Assurance* card, live, over the same 28 days |
| A service is failing too often | `SloErrorBudgetBurning`, at warning |
| A service is down | `SiteDown`, which pages |
| How available a service was more than 30 days ago | Nothing |

The last row is the only one a report would fill. It would also need a reader
and a place. [ADR-0217](0217-retire-the-household-and-garrett-pages-from-glance.md)
retired the Household page, the natural place for one, and no one in the
household is recorded as asking for a report.

## Decision

**Do not build a monthly service report, for the household or for the
operator.** The objectives are read from the Assurance card, and the alert
says when one is at risk.

## Alternatives considered

- **A plain-language summary sent to the household.** Declined. It needs a
  recipient and a delivery channel, and neither exists.
- **A monthly history file for the operator.** Declined. It needs a script,
  its tests, a timer on `prometheus` and something to notice when it stops,
  and no decision needs the history today.
- **SLO attainment in the quarterly State of Elysian report.**
  [ADR-0201](0201-write-a-quarterly-state-of-elysian-report-by-counting.md)
  left it out because that report runs in GitHub and cannot reach
  Prometheus. That has not changed.

## Consequences

- **There is no availability history past 30 days.** Prometheus keeps no
  more than that, so whether a service met its objective last quarter cannot
  be answered.
- **Two things would reopen this:** someone in the household asks for a
  report, or a decision, such as changing an objective, needs a longer
  history. If the history is what is needed, keep the figures for longer
  first. A report can only show what was kept.
- The rest of ADR-0162 stands: the objectives, the recording rules and the
  alert are unchanged.
