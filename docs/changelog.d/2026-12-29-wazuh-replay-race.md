- **The Wazuh 5.0 ruleset is promoted in two steps, which removes the cause of
  the intermittent "the engine never loaded the test space".** It failed CI on
  2026-12-29 and again on 2026-12-30 UTC, where the log
  [the replay now prints](2026-12-29-wazuh-replay-log.md) showed the indexer
  reporting the test space loaded while the engine said it did not exist. The
  cause is a race in the 5.0.0 indexer's Content Manager. A promotion writes
  the policy first, with the draft's hash already on it, and the decoders
  later. Any cluster-state update in between makes the indexer load the space
  as it stands; with no decoders the engine drops the space's environment and
  answers 200, and the hash is recorded as loaded. The finished promotion has
  the same hash, so the space is never sent again, and no wait or poll could
  have helped. `wazuh5_ruleset.py` now promotes everything but the policy, then
  the policy alone, so the new hash only ever names a whole space. With the
  cluster state updated constantly during the load, on the pinned image, the
  old order failed six runs of eight and the new one none of eight. The
  self-test's fake indexer runs a load after every write and fails the old
  order. The promotion to custom goes through the same code, so it had the
  same race and has the same fix.
