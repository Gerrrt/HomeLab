- **An ATT&CK coverage map, written from the rules.** `scripts/attack_layer.py`
  writes `docs/attack/coverage.md` and a Navigator layer, `layer.json`, from
  the Wazuh rules' `<mitre>` ids, a new `attack` annotation on fifteen Loki
  security rules, and the exercises index. Each technique is scored by its
  best evidence: 1 configured, 2 proved in CI by a replay or fixture case, 3
  seen on the lab. IDs are checked against the current techniques of ATT&CK
  20.1, kept in `docs/attack/enterprise-techniques.tsv`. The first map has
  fifteen techniques, ten proved in CI. The five configured only are the lab
  weakness rules 100100 to 100106, which still lack replay cases. `--check`
  runs in *Validate configs*, and `make docs` writes the map.
  [ADR-0190](../adr/0190-write-the-attack-coverage-map-from-the-rules.md).
