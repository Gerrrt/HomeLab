# ADR-0244: Lay the wall out around the kingdom map, in plain sentences

**Status:** Accepted · 2027-01 · builds on
[ADR-0119](0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md) and
[ADR-0235](0235-draw-the-lab-as-a-read-only-map-on-a-name-of-its-own.md) ·
supersedes the placement of the controls heat-map in
[ADR-0180](0180-show-the-controls-heat-map-on-the-wall.md)

## Context

On 2027-01-01 the wall read "6 alerts" and "controls: 1 of 30 unproven", and
Garrett had no idea what the second one meant. Of the six, four would clear by
themselves. The wall named rules and counted them; it did not say what was wrong
or whether anyone had to act.

The kingdom map had since drawn the whole lab, with rules, already tested, for
what each machine is doing. The wall had ten tiles for the same job and nothing
for the lab's guests. He approved a mock-up that puts the map on the wall.

## Decision

**The map takes the middle of the wall, and everything beside it is a plain
sentence about what someone should do.**

- **One map, drawn from one set of files.** The drawing moves out of
  `kingdom.js` into `draw.js` and `map.css`, and the wall loads those, `state.js`
  and `map.json` from `/kingdom/` on its own name. The wall asks the same seven
  questions about machines as the kingdom page, and judges them by the same
  rules. Only a building in trouble has its name on it.
- **Every alert has a sentence.** `stacks/observability/alert-words.yaml` holds
  one for each warning and critical rule, and `make docs` fails when one is
  missing. They are not annotations on the rules, because the rule tests compare
  annotations word for word.
- **What clears by itself is counted apart.** An alert with a `clears` line there
  is listed under "Clearing on their own" and leaves the headline alone. Today
  that is `DeployCodeHeld` only. A critical alert can never have one.
- **Controls are promises.** "29 of 30 kept", a bar for each, and the broken
  one's own claim with the day it was last proven. The panel is always there,
  where ADR-0180 showed it only when something was wrong.
- **What went:** the CPU figures, the eero tile, the speed test's ping, the WAN
  traffic and its sparkline. None of them asks anything of anyone. Glance's
  Network page has the eeros, and Grafana the rest. Their alerts still fire, and still reach the wall.

## Consequences

- The wall can now show a lab guest that is off, which it never could.
- It still cannot say which alert is firing inside the lab. ADR-0151 keeps the
  lab's alert names in the lab, so the wall says that one is waiting, and where
  to look.
- A new alert rule needs a line in `alert-words.yaml` in the same pull request.
- Marking an alert as clearing by itself hides it from the headline, so each one
  is a decision to make in review.
- The wall and the kingdom page now change together. `scripts/check_wall_proxy.sh`
  holds the shared folder to serving files only.
- If the map's files fail to load, the wall says so and keeps the rest.
