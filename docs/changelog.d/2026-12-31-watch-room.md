- **The kingdom map has a watch room.** It plays a finished attack run back on
  the map, move by move, and shows which moves `odin` caught, how fast, and
  which raised no alert
  ([ADR-0237](../adr/0237-play-finished-attack-runs-back-on-the-kingdom-map.md)).
  The runs are a file served with the page, so it asks the lab nothing and can
  start nothing. The first is the
  [2026-12-29 relay](../exercises/2026-12-29-ntlm-relay.md), where none of the
  six moves raised an alert
  ([#2433](https://github.com/Gerrrt/HomeLab/issues/2433)).
  `scripts/assert_atomics.py` now takes every timeline of a run at once, and
  `--save-replay` writes the run for the watch room.
