- **The 2.5G WAN held for its first week**
  ([#1691](https://github.com/Gerrrt/HomeLab/issues/1691)). From the
  2026-12-18 cutover to 2026-12-26, `WanReceiveErrors` and
  `SwitchSfpModuleHot` never fired, and the two S+RJ10s peaked at 65 °C and
  69 °C, under the 80 °C alert. The issue closes and leaves the roadmap. One
  thing to watch: since the cutover, scheduled speed tests to five local ISP
  servers (Comcast, AP&T, EZEE Fiber, RippleFiber, Accretive) top out near
  550 Mbit/s, where they reached about 940 before. The other servers still
  reach about 950 over the same path, so the cause is upstream, not the new
  modules.
