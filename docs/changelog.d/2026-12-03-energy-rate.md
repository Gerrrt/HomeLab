- **The capacity report prices its energy.** `capacity/energy.yaml` now holds
  `usd_per_kwh: 0.2212`, the all-in average from the current electric bill
  (average daily cost over average daily kWh), and records that the UPS
  card's About page confirms `ups_rated_watts` at 1200 W, the figure it had
  assumed from APC's datasheet. At the 291 W the report read today, the rack
  uses about 7 kWh a day, roughly 16% of the house's 42.6, or about $565 a
  year at that rate.
