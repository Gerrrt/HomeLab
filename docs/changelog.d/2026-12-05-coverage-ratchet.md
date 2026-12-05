- **Python test coverage under `scripts/` has a floor that only rises.**
  `scripts/check_coverage.py` runs every Python `--self-test` suite with
  coverage.py watching, child processes included, and holds each file and
  the total to `scripts/coverage-floors.json`: below the floor fails, and two
  points or more above it fails until `make coverage-floor` records the gain.
  CI runs it in *Validate configs*. The first measure was 68.5% over 47
  files. Control CHG-04
  ([ADR-0179](../adr/0179-hold-python-test-coverage-to-a-floor-that-only-rises.md)).
