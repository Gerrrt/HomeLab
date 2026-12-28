- **The Wazuh 5.0 move is finished in the repository.** The last of phase 6
  of [ADR-0219](../adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md):
  - [`finish-the-wazuh-5-move.md`](../runbooks/finish-the-wazuh-5-move.md)
    is the hand-run end on `odin`: reinstall the two Wazuh collectors, remove
    4.14's fifteen volumes and its `indexer`, `manager-queue`, `manager-tmp`
    and `rollback-4.14` directories on the data disk, check the SOC is
    unchanged, and on or after 2027-01-02 delete the `pre-wazuh5` snapshot.
    Deleting 4.14's indexer deletes every alert it recorded before the
    cutover; 5.0 cannot read that store.
  - The Wazuh manager-state and posture collectors' units key on
    `/srv/soc-data/wazuh5-manager-queue`, not 4.14's `manager-queue`. Without
    this, removing the old directory would have stopped both without a word.
  - `check_tool_versions.py` no longer accepts a 4.x agent under a 5.x
    manager; every agent has been on 5.0 since phase 5.
  - `wazuh_rule_cases.py` keeps only `event_xml`, which the 5.0 replay uses.
    Its 4.14 `wazuh-analysisd` runner had nothing left to run.
  - The cutover runbook is done and moved to
    [`records/`](../runbooks/records/cut-odin-over-to-wazuh-5.md).
  - The roadmap entry leaves *last*. What follows is the re-triage of the
    image CVE issues #1008 to #1011 against the 5.0 images.

  Closes [#1176](https://github.com/Gerrrt/HomeLab/issues/1176).
