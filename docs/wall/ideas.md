# The wall's ideas ledger

Ideas for the office wall page (`stacks/sensitive/wall/`,
[ADR-0119](../adr/0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md)),
and what became of each. `/wall-critique`
([`.claude/commands/wall-critique.md`](../../.claude/commands/wall-critique.md))
adds new ones as `proposed`. Only the operator moves an idea to `accepted`,
`built` or `rejected`, and a rejected idea comes back only with what changed.

This repository is public, so the ledger names no person, school, room,
calendar entry or date from the household. Anything specific to the house
(the date a countdown counts to, whose calendar an event is on) lives in Home
Assistant, never here or in `wall.js`'s defaults.

The page is ambient first: it sits in the periphery and comes forward only
when something is wrong. It should pass a five-second test from the doorway,
show exceptions only, and put an age on every value.

| # | Idea | Data it needs | Effort | Status |
| --- | --- | --- | --- | --- |
| 1 | **Hero state.** One line, read from the doorway: "All quiet", or how many things want a person; the rest dims when all is well | `/api/q/alerts` | S | built in part: the verdict counts what wants a person ("2 things need you"). The other way round from the idea, it is the healthy buildings that dim while something is wrong ([ADR-0244](../adr/0244-lay-the-wall-out-around-the-kingdom-map.md)); no text does |
| 2 | **Time-of-day modes.** Morning (calendar, weather, meal plan), workday (lab health), evening (household only), night (clock, very dim) | the wall's clock, HA's sun entity | M | proposed |
| 3 | **Incident takeover.** A critical alert fills the middle of the screen with what is wrong, where, and how long it has been active | `/api/q/alerts`, `/api/q/alert_since`, `alert-guide.json` | S | built. It also says what to do first and which runbook section to open, from `alert-guide.json`, a static file generated from the rules' annotations. A security alert takes over too, from Alertmanager's list (`/api/am/alerts`, ADR-0202) |
| 4 | **Peripheral light.** One HA light shifts amber or red on a warning or critical, through an HA automation rather than the wall | HA, the alert path | S | proposed |
| 5 | **Deploy ticker.** The last merged change and its converge result, on one line | the deploy metrics | S | proposed |
| 6 | **Tonight's dinner** from Mealie | a fixed Caddy question to Mealie | S | proposed |
| 7 | **Photo of the day** from Immich memories | Immich, with a read-only key | M | proposed. A photo on a wall that guests see is a privacy choice before it is a feature |
| 8 | **Power card.** The UPS's state, charge and runtime | snmp_exporter | S | built: in the row at the foot, mains or battery and the minutes left |
| 9 | **Network map.** The estate diagram with its links coloured live | `docs/diagrams/`, link metrics | L | built as the kingdom map instead ([ADR-0244](../adr/0244-lay-the-wall-out-around-the-kingdom-map.md)) |
| 10 | **Defence of the day.** One count of what the sensors blocked | the SOC and sensor stacks | M | proposed |
| 11 | **Controls heat-map** tile | `controls/controls.yaml` | M | built ([ADR-0180](../adr/0180-show-the-controls-heat-map-on-the-wall.md)), and since [ADR-0244](../adr/0244-lay-the-wall-out-around-the-kingdom-map.md) as "Promises": a bar per control Prometheus can prove, always shown, with the broken one's claim. Controls proven by a required check have no series, so no bar |
| 12 | **Countdown** to one date the household chooses, set in HA | an HA `input_datetime` | S | proposed |
| 13 | **Kid corner.** The day's name, the weather as a large icon, sleeps until a chosen day | HA weather and calendar | S | proposed |
| 14 | **Seasonal accent.** One accent colour by month, inside the kingdom's palette | CSS custom properties | S | proposed. Any accent used for text has to pass `check_wall_css.py` |
| 15 | **Hourly layouts.** Two or three layouts on the hour, Grafana-playlist style | the existing panels | M | proposed |

## Rules every idea keeps

- **Each new reading is a new fixed question.** One `handle` in
  `stacks/sensitive/Caddyfile` per Prometheus query or HA entity. The proxy
  is never widened to let the page choose.
- **Sizes and contrast are checked.** Every font size at least 20px and in
  px, and every text colour at least 4.5:1 on each surface
  (`scripts/check_wall_css.py`, in CI).
- **Colour is never the only signal.** Red and green read alike to a common
  colour-vision deficiency, so a state also changes words or shape.
