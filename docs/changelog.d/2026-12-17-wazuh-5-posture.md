- **The posture collector reads Wazuh 5.0.** On a 5.0 manager
  ([ADR-0219](../adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md))
  `scripts/collect-wazuh-posture-state.sh` takes agents from wazuh-db and both
  SCA and vulnerabilities from the indexer's state indices, asked as the admin
  certificate inside the indexer's container, because the 5.0 manager keeps
  its own indexer credential in a keystore. 5.0 stores one document per check
  and no score, so the score is rebuilt as 4.x made it from the passed and
  failed checks; the series and the three posture alerts are unchanged, apart
  from the scan-end time, which 5.0 does not keep. A failed read no longer
  ends the run under `set -e` on either version: it is written as a 0 for its
  source, so `WazuhPostureStateUnreadable` names it instead of
  `WazuhPostureStateStale` firing. `odin` stays on 4.14; checked against a
  5.0.0 indexer with sample state documents. Refs
  [#1176](https://github.com/Gerrrt/HomeLab/issues/1176).
