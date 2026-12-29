# ADR-0233: Cut `odin` over to Wazuh 5.0, on a fresh store with an 8 GiB heap

**Status:** Accepted · 2026-12 · carries out phase 4 of
[ADR-0219](0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md);
supersedes [ADR-0118](0118-give-the-wazuh-indexer-three-gib-of-heap.md)

## Context

[ADR-0219](0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md)
moved `stacks/scratch` to Wazuh 5.0 and held `odin` on 4.14 until `Saruman`'s
RAM was installed. It is: sixteen 16 GB sticks, 251 GiB, fitted on
2026-12-24. Phases 2 and 3 gave 5.0 the lab's detections and monitoring, and
every soc rule that raises an alert now has a Sigma port with its replay cases
passing on 5.0.0.

Three things were measured on 5.0.0 for this decision:

- **The shard count stays roughly flat.** 5.0 keeps events, findings and
  metrics in data streams whose ISM policies roll over at 20 GB or 200 million
  documents and delete events an hour after rollover, findings at 90 days and
  metrics at 30. There are no daily indices. An empty install holds 102
  primary shards; scratch's held 131 after six days of replays. 4.14's 3 GiB
  heap buys about 75 at [ADR-0030](0030-give-the-security-tooling-its-own-guest-and-its-own-stack.md)'s
  25 per GiB.
- **Agents survive a new manager if the enrolment password does.** The 5.0
  manager accepts our `authd.pass` mounted read-only over the one it would
  generate. A 4.14.11 agent enrolled with it, and after the manager was
  recreated on an empty `etc` volume, the agent asked for a new key with the
  same password inside a minute and reconnected on 1514, with nothing done on
  the agent.
- **soc's agent config carries over.** The `default` group's `agent.conf`
  (the Sysmon channel, #1035) mounted at `/etc/wazuh-manager/shared/default/`
  is merged into what agents pull, as on 4.14.

## Decision

**`odin` runs `stacks/soc` on Wazuh 5.0.0, the layout scratch proved, on a
fresh store.**

- **8 GiB of heap, a 10 GiB container limit and a 24 GiB guest.** At 25 per
  GiB, 8 GiB buys about 200 shards, half again over what scratch measured. The
  limit keeps 4.14's ratio of off-heap to heap. The stack's limits add up to
  about 15 GiB, and `odin` grows from 16 to 24 GiB so the vulnerability feed's
  import bursts and the page cache keep the headroom ADR-0118 sized for.
  `Saruman` has about 178 GiB free with every guest up.
- **`WazuhIndexerShardBudgetNearlySpent` fires above 180**, nine-tenths of
  the new budget, the proportion ADR-0118 used.
- **The enrolment password is kept.** `WAZUH_REGISTRATION_PASSWORD` stays in
  `secrets/soc.sops.yaml` and renders, through a template in
  `wazuh/credentials/`, into the `authd.pass` the manager mounts. So the six
  domain guests and `garuda` re-enrol on their own after the cutover, and the
  MSIs' install parameters do not change. They stay 4.14 agents on 1514 and
  1515 until phase 5.
- **Every 5.0 volume is new.** The named volumes are `wazuh5-*`, and the two
  binds on the data disk are `wazuh5-indexer` and `wazuh5-manager-queue`. 5.0
  shares no file with 4.14, so nothing is migrated, and 4.14's volumes, its
  certificates (copied aside first) and its secrets in git history are the
  rollback: revert the change and start 4.14 on the store it left.
- **The 5.0 cert tool replaces soc's 4.14 copy**, run by the same
  `scripts/wazuh5-certs-mint.sh` scratch uses, with the CA and its key kept in
  `wazuh/ca/` on `odin`. `scripts/wazuh-certs-mint.sh` goes, and the
  generator image with it. The manager's leaf names `10.0.30.60`, which 5.0
  agents will verify on 1517.
- **Five passwords replace four values and two hashes.** The indexer's user
  file, its bcrypt hashes and `API_PASSWORD` go; `render-config.sh` renders one
  env file per component, as for scratch. Alloy's exporter signs in as the
  5.0 indexer's `admin`.
- **The detections are loaded, not mounted.** `scripts/wazuh5_ruleset.py load
  --container soc-wazuh-indexer` puts `stacks/scratch/wazuh/ruleset/` into the
  indexer and promotes nothing unless every replay case passes. Where the
  ruleset lives does not change here.

## Consequences

- The cutover is a gap in detection of minutes, between stopping 4.14 and 5.0
  answering, and the store starts empty: 4.14's alerts stay readable only by
  starting 4.14 again. `docs/runbooks/cut-odin-over-to-wazuh-5.md` is the
  procedure, and it rehearses nothing on `odin` that scratch did not.
- 4.14's indexer, manager and dashboard volumes stay on `odin` until phase 6
  deletes them, and with them the old data disk directories. The two
  collectors' systemd units key on `/srv/soc-data/manager-queue`, which stays
  until then; phase 6 moves them to the new path.
- `stacks/soc/wazuh/manager/` (4.14's `ossec.conf`, rules and replay cases)
  is no longer mounted but is still what `check_detection_config.sh`,
  `attack_layer.py` and the atomics plan read. Moving them onto the 5.0
  ruleset, and the ruleset into `stacks/soc`, is phase 6's.
  `WazuhAlertsNotIndexed` goes quiet on 5.0, as ADR-0219's phase 3 said it
  would.
- `check_tool_versions.py` accepts a 4.x agent under a 5.x manager until phase
  5. Any other gap still fails.
- The heap, the shard line and the guest size are a bound re-derived from
  measurement, as ADR-0030 says. If the steady state passes 180, the next
  question is which index family grew, not a ninth GiB.

## Alternatives considered

- **Upgrade 4.14's store in place.** There is no supported path (ADR-0219).
- **Reuse 4.14's volume names.** 5.0 would start on top of 4.14's files at
  paths it does not read, and the rollback would be a restore instead of a
  restart.
- **Let 5.0 generate its own enrolment password.** Every agent would then need
  its password changed by hand or by a run of `--tags soc` before it could
  re-enrol, and the MSIs' install parameters would change. Keeping it costs one
  template.
- **Six GiB of heap and a 20 GiB guest.** That buys about 150 shards, inside a
  week of scratch's growth from 102 to 131. 8 GiB is the smallest heap whose
  margin survives the arithmetic being wrong by half.
- **Wait for phase 5 and move the agents at the same time.** Two changes on the
  one SIEM at once is the failure mode ADR-0219 split the work to avoid.
