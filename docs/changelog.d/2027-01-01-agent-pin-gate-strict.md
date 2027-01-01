- **The SOC agent gate reads a version whole.** `check_image_pins.py` took the
  leading numbers of a pin and a tag, so a pin of `5.0.0.` passed and a
  `5.0.0-rc1` server counted as 5.0.0. Both must now be exactly `X.Y.Z`. Its
  self-test also names the three agents and their servers itself, where it had
  read them from the table it tests, so an agent dropped from that table now
  fails. Copilot's review of
  [#2590](https://github.com/Gerrrt/HomeLab/pull/2590) found both.
