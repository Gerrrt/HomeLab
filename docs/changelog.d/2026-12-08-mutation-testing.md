- **The Python suites are mutation-tested, and each score has a floor that
  only rises.** `scripts/check_mutation.py` runs mutmut over the 53 Python
  `--self-test` suites through a pytest shim that calls each script's
  `self_test()` in-process, in a scratch copy of the tree, and holds each
  suite's score to `scripts/mutation-floors.json` with coverage's ratchet:
  under the floor fails, two points over it fails until `make mutation-floor`
  records the gain. CI's new *Mutation score* job mutates only the suites a
  change touched; `make mutation` mutates all of them. The first full
  measure killed 28,848 of 54,438 mutants (53%) across 54 suites, from
  11% (`check_mounted_config.py`) to 80% (`check_services.py`)
  ([ADR-0197](../adr/0197-hold-the-python-suites-to-a-mutation-score-that-only-rises.md)).
  That finishes the Q4 mutmut item of the 2026-11-30 audit plan.
