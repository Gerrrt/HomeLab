- **The ATT&CK coverage map counts the atomics.** `scripts/attack_layer.py` now
  reads `atomics/catalogue.yaml` as its fourth source, which
  [ADR-0190](../adr/0190-write-the-attack-coverage-map-from-the-rules.md)
  left to add. A technique scores 2, proved in CI, when a test for it has
  every rule it expects replayed. No score moves today: all ten tests'
  techniques were already at 3 from the 2026-12-31 exercise. T1053.005 and
  T1547.001 gain their first CI evidence, because only stock Wazuh rules catch
  them and the map does not read those. A new test now needs the map rewritten
  in the same pull request, and the runbook says so.
