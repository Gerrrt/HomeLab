- **A runaway mutant no longer takes the mutation run down.** The first run of
  `mutation.yml` passed seven shards and lost the eighth when its runner was
  shut down. This corrects the entry *The mutation score is measured weekly,
  not on each pull request* and ADR-0225, which put such shutdowns down to the
  size of the runs. All four mutated `check_loki_coverage.py`, where one mutant
  turns a loop's `i += 1` into `i = 1` and fills memory until the runner goes.
  `check_mutation.py` now lets a mutant's test add at most 2 GB, so that mutant
  counts as killed ([ADR-0230](../adr/0230-cap-the-memory-a-mutant-may-use.md)). The new
  fixtures for that suite also found a bug: an escaped quote in a filter could
  make `check_loki_coverage.py` misread where a rule's range starts. No rule
  has one.
