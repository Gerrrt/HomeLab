- **ADR-0233: `stacks/soc` moves to Wazuh 5.0, with an 8 GiB heap on a
  24 GiB `odin`.** This is phase 4 of
  [ADR-0219](../adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md),
  the stack `diabolos` has run since phase 1, now in `stacks/soc`. It is
  written and checked here; it reaches `odin` when
  [`cut-odin-over-to-wazuh-5.md`](../runbooks/records/cut-odin-over-to-wazuh-5.md) is
  run there, and until then `odin` stays on 4.14
  ([#1176](https://github.com/Gerrrt/HomeLab/issues/1176)).
  - **The heap is sized for 5.0's shards, not 4.14's.** An empty 5.0 holds
    102 primary shards and scratch held 131 after six days, against the 75
    that 3 GiB buys at 25 per GiB. 8 GiB buys about 200, and its events,
    findings and metrics roll over by size, so the count stays near flat.
    The indexer's limit is 10 GiB and `odin` grows from 16 GiB to 24 now that
    `Saruman` has the RAM. ADR-0233 supersedes
    [ADR-0118](../adr/0118-give-the-wazuh-indexer-three-gib-of-heap.md).
    `WazuhIndexerShardBudgetNearlySpent` now fires past 180 shards, not 68,
    and `WazuhIndexerHeapPressure`'s tests are scaled to 8 GiB.
  - **The agents need nothing done.** The 5.0 manager reads its enrolment
    password from the same `WAZUH_REGISTRATION_PASSWORD`, mounted as
    `authd.pass`, so a 4.14 agent asks it for a key by itself and reconnects
    on 1514. Measured with a 4.14.11 agent against the pinned 5.0 manager.
    5.0 agents on 1517 are phase 5; `check_tool_versions.py` holds a 4.x
    agent under a 5.x manager to its own release until then.
  - **Every 5.0 volume is new**, named `wazuh5-*`, so 4.14's data stays on
    `odin` untouched as the rollback until phase 6.
  - **Five passwords replace 4.14's bcrypt hashes**, rendered into one
    Docker secret per component. `secrets/soc.example.yaml` and
    `controls/credentials.yaml` list them; Alloy's indexer exporter logs in
    with `WAZUH_INDEXER_ADMIN_PASSWORD`.
  - **The 4.14 cert tool and `scripts/wazuh-certs-mint.sh` are retired**,
    brought forward from phase 6: `stacks/soc` mints with the vendored 5.0
    tool through `scripts/wazuh5-certs-mint.sh`, as scratch does, into a
    gitignored `ca/` kept apart from the leaves. The 4.14 indexer and
    dashboard files go with them; `stacks/soc/wazuh/manager/` stays, because
    the detection checks and the ATT&CK layer still read its rules and tests.
  - **Runbooks:** `cut-odin-over-to-wazuh-5.md` is new, and
    `build-the-soc-guest.md` now builds a 5.0 `odin` from scratch.
