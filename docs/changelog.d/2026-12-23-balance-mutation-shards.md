- **The weekly mutation run is split by measured time, and a hung mutant is
  stopped sooner.** The first full run on `main` passed with one shard at 76 of
  its 90 minutes and another at 5. `check_mutation.py` now splits on
  `scripts/mutation-seconds.json`, and gives a mutant five times its suite's
  time, not fifteen
  ([ADR-0232](../adr/0232-split-the-mutation-run-by-measured-time.md)). This
  also corrects the entry *A runaway mutant no longer takes the mutation run
  down*: that change's own fixtures could still do it, when a mutant multiplied
  their sizes by 1024. Their child processes now have a hard limit of 1 GB. The
  longest shard now takes 25 minutes. Three floors rise: `check_docs.py` to 64,
  `check_shared_blocks.py` to 48 and `check_mutation.py` to 41.
