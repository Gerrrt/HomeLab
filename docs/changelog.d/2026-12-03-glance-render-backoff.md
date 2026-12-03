- **`glance-render` counts failed fetches, and `sports` gets 6 s.** From 06:49
  to 13:52 UTC on 2026-12-03 the journey FAILed 17 of 29 rounds, the first
  FAILs seen live since #1987. Two causes were in the check. `sports` asks
  ESPN about each team one after another, and its 5-minute cache is cold at
  nearly every 15-minute round: FAILs named it at 2.1 to 5.3 s against 2 s.
  One round after 14:00 took 6.6 s. It now has 6 s, which two rounds running
  must pass to fail. And Glance backs off a failed card by 1, 4, 9, 16, then 25
  minutes, so a round can read the same failed fetch again: the 13:22 and
  13:52 rounds failed on `markets` cards that had not been fetched since the
  round before. A card in error or showing old data now needs three rounds
  in a row, which is longer than any wait; a slow page or an empty card still
  needs two. The `markets` timeouts themselves were real, and why Google
  Sheets took over 5 s is not known: from `prometheus`, its host answered in
  under 0.2 s. `home` and `household` were each slow at 12:06 and 13:07 on
  open-meteo, which `prometheus` could not reach at 13:57 or 14:06.
