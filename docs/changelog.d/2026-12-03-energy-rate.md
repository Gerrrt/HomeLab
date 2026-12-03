- **The capacity report prices its energy.** `capacity/energy.yaml` now holds
  `usd_per_kwh: 0.2200`, the marginal rate worked out from the current
  electric bill's line items: the second-tier energy rate plus every per-kWh
  rider and credit, with the city tax on top. The house is always past the
  first tier, so that is what the rack's kWh cost; the fixed monthly charges
  do not move with it. The last three bills' all-in averages, 0.2197 to
  0.2211, agree. The file also records that the UPS card's About page
  confirms `ups_rated_watts` at 1200 W, the figure it had assumed from APC's
  datasheet. At the 291 W the report read today, the rack uses about 7 kWh a
  day, roughly 16% of the house's 42.6, or about $560 a year.
