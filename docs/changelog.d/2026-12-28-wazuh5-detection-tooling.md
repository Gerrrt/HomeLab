- **The detection tooling runs on Wazuh 5.0, and CI replays the rules odin
  runs.** Phase 6 of [ADR-0219](../adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md),
  first half. Since the cutover CI had still replayed 4.14's rules in a
  4.14 manager, while odin ran the 5.0 ruleset, which CI only checked
  statically. Now:
  - The ruleset moved from `stacks/scratch/wazuh/ruleset/` to
    `stacks/soc/wazuh/ruleset/`, and 4.14's `ossec.conf`, `local_rules.xml`
    and replay cases are gone, with the `wazuh-manager-4` stub that checked
    them.
  - `scripts/check_wazuh5_replay.sh` boots soc's pinned 5.0 indexer alone,
    with no network and certificates minted for the run, loads the ruleset
    and fails unless all 89 cases pass. `check_detection_config.sh` runs it
    in place of the 4.14 replay. Two things it waits out, measured: offline,
    the indexer hands its bundled standard ruleset to the engine a minute or
    so after it is healthy, and every promote reloads a space; until then
    logtest says the space "does not exist". `wazuh5_ruleset.py` now waits
    for the engine before replaying.
  - The ATT&CK map reads the 5.0 rules' tags: 34 techniques, two more than
    the 4.14 rules gave.
  - `atomics/catalogue.yaml` expects 5.0 rules: ours by `sigma_id`, the two
    stock ones as `windows-sysmon/<rule id>`. `scripts/assert_atomics.py`
    reads the indexer's findings itself, from the run's start to an hour
    after its end, in place of the manager's day-old `alerts.json`, so it can
    be run any day after a run.

  Refs #1176.
