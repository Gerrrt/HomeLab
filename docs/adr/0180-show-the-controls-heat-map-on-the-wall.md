# ADR-0180: Show the controls catalogue on the office wall as a heat-map

**Status:** Accepted · 2026-12 · builds on
[ADR-0154](0154-keep-a-controls-catalogue-joined-to-existing-evidence.md) and
[ADR-0119](0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md)

> Partly superseded by [ADR-0244](0244-lay-the-wall-out-around-the-kingdom-map.md):
> the heat-map is now the wall's "Promises" panel, one bar per control, and it is
> always shown. The recording rule stands.

## Context

The 2026-11-30 audit handoff made a controls heat-map on the wall the Q2
capstone, and the wall's ideas ledger has carried it as idea #11 since then.
ADR-0154's catalogue already turns every control's evidence into
`homelab_control_proven`, 1 or 0. That says whether a control holds, not how
close it is to lapsing: a nightly backup proven 30 hours into a 36-hour
window reads 1, the same as one proven an hour ago.

The wall's rules shape the rest. It is ambient: it shows exceptions and keeps
colour for a warning or worse. Each reading is one fixed question in the
Caddyfile. Colour is never the only signal.

## Decision

**A new recording rule, `homelab_control_window_used_ratio`, gives each
control the largest share of its window any of its evidence has used, and the
wall reads it and `homelab_control_proven` through one new fixed question,
`/api/q/controls`.**

- **The ratio.** `(time() - last proven) / max age`, per piece of evidence,
  and the largest per control. Evidence that has never reported, or has no
  window, reads as `+Inf`, the same rule ADR-0154 keeps: a missing piece is
  never fresh. No alert reads it, for ADR-0154's reason: each piece of
  evidence already has its own staleness alert.
- **The heat-map** is one square per control, grouped by family: a quiet
  shade while it is inside half its window, a lighter one past half, yellow
  past 90%, and an empty red square once unproven, so the worst state changes
  shape as well as colour. The words under it name the unproven controls and
  those past 90%.
- **When it shows.** It takes the context card, after the commute, Shabbat
  and trash cards and before the household's others, while any control is
  unproven or past 90% of its window. The rest of the time it is one line
  under "All quiet", saying that every control holds or how many do not.
- **What it leaves out.** A control proven by a required check (CHG-01 to
  CHG-04, for example) has no series: main takes nothing that failed it, so
  every merge proves it. It has no square.

## Consequences

- A control the wall shows as unproven always has a staleness alert of its
  own firing beside it, which names what to fix. The heat-map is for seeing
  the whole catalogue at once, and the controls drifting toward their limit.
- The wall's reader token answers one more question. It is less than Glance
  and Grafana already show to the same networks.
- Needs `make up` of the observability stack for the rule and of the
  sensitive stack for the Caddyfile handle. Until both, the lab line in the
  status bar reads as having no answer.
