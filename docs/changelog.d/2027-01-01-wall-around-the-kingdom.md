- **The office wall is laid out around the kingdom map, and says what it means.**
  It used to count rules ("6 alerts", "controls: 1 of 30 unproven"). Now the
  kingdom map fills the middle, with a name only on a building in trouble, and
  the left side says in plain sentences what needs someone and what to do first
  ([ADR-0244](../adr/0244-lay-the-wall-out-around-the-kingdom-map.md)).
  - **Alerts that end by themselves are counted apart.** `DeployCodeHeld`, the
    four-hour wait on new code, no longer adds to "2 things need you".
  - **Controls are "Promises: 29 of 30 kept",** with the broken one's claim and
    the day it was last proven.
  - **All 247 warning and critical rules have a sentence,** in
    `stacks/observability/alert-words.yaml`. A rule without one fails CI.
  - **Gone from the wall:** the CPU figures, the eero tile, the ping, the WAN
    traffic and its sparkline. The eeros are on Glance's Homelab page
    and the rest in Grafana.
  - **The kingdom page looks the same.** Its drawing moved into `draw.js` and
    `map.css`, which both pages load; screenshots before and after are identical.
    Its test-box count is now 11, with the three built since.
  - `check_wall_proxy.sh` did not see a `handle_path` block, so one could have
    reached an upstream unchecked. It does now, and allows only the kingdom's
    folder of files. There was none before this change.
