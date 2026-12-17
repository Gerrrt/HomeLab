- **The manager's monitoring reads Wazuh 5.0.** Phase 3 of
  [ADR-0219](../adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md):
  5.0 removed the analysisd and remoted state files and `agent_control` that
  `scripts/collect-wazuh-manager-state.sh` read, so on a 5.0 manager it now
  reads the engine's metrics, remoted's stats and wazuh-db's agent list over
  the manager's own sockets, and writes the same series where they mean the
  same thing. `WazuhAgentsNotConnected`, `WazuhAnalysisdQueueFilling`,
  `WazuhEventsDropped` and the two state alerts carry across unchanged; on 5.0
  the dropped count includes events the engine's indexer connector could not
  index, which is what `WazuhAlertsNotIndexed` caught on 4.x. A new
  `WazuhRemotedCertificateExpiring` warns three weeks before the certificate
  5.0 agents connect to on 1517 runs out. On 4.x the collector behaves as
  before, and `odin` stays on 4.14; checked against a 5.0.0 manager, where all
  three sources read. `scripts/collect-wazuh-posture-state.sh` is still
  4.x-only. Refs [#1176](https://github.com/Gerrrt/HomeLab/issues/1176).
