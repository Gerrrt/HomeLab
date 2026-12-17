- **The lab's detections run on Wazuh 5.0.** Phase 2 of
  [ADR-0219](../adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md):
  soc's rules are now Sigma rules for the 5.0 indexer, in
  `stacks/scratch/wazuh/ruleset/`, with a custom-space decoder that keeps the
  directory-service fields the stock Windows decoder drops. Nine of soc's ten
  rules come across (100110 only quieted a 4.x rule 5.0 does not have), and so
  do five 4.x stock rules that soc's atomics cases rely on and 5.0 does not
  raise. `scripts/wazuh5_ruleset.py load` puts them into the indexer, replays
  49 cases on its test space and promotes nothing to the custom space unless
  all pass; on a fresh 5.0.0 all 49 passed and the `homelab` detector raised
  findings. `check` runs in CI and holds each regex to what the 5.0 engine
  was measured to run: no `(?i)`, no `/` by any spelling, and `@`, `#`, `~`,
  `&`, `<`, `>` and backslashes only inside a character class. `odin` stays on
  4.14. Refs [#1176](https://github.com/Gerrrt/HomeLab/issues/1176).
