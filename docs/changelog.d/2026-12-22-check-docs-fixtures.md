- **Every check in `check_docs.py` has been shown something it must refuse.**
  Its self-test covered 4 of its 15 checks, so the other 11 could have stopped
  finding anything and still passed. Each of those now takes the repository it
  reads as `repo=`, and the self-test hands it a small one that agrees, then
  the same one with a single fact wrong, and compares the whole answer. What
  the checks accept and what they print are unchanged. The file's coverage
  floor goes from 41 to 84 and its mutation floor from 23 to 61, and the
  coverage total's from 75 to 77
  ([ADR-0179](../adr/0179-hold-python-test-coverage-to-a-floor-that-only-rises.md),
  [ADR-0197](../adr/0197-hold-the-python-suites-to-a-mutation-score-that-only-rises.md)).
