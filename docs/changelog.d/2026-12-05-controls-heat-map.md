- **The office wall shows the controls catalogue as a heat-map.** A new
  recording rule, `homelab_control_window_used_ratio`, gives each control the
  share of its window its evidence has used, and the wall reads it through a
  fourteenth fixed question, `/api/q/controls`. One square per control,
  shaded by that share, takes the context card while a control is unproven
  or past 90% of its window; otherwise one line under "All quiet" says how
  many hold. Wall idea #11 is built
  ([ADR-0180](../adr/0180-show-the-controls-heat-map-on-the-wall.md)).
