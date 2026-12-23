# ADR-0228: Cap the memory a mutant may use

**Status:** Accepted · 2026-12 · amends
[ADR-0225](0225-measure-the-mutation-score-weekly-not-on-each-pull-request.md)

## Context

[ADR-0225](0225-measure-the-mutation-score-weekly-not-on-each-pull-request.md)
recorded three mutation runs whose hosted runner was shut down with no result.
It put that down to the size of the runs, split the weekly run into eight
shards for it, and said to add shards if one were shut down.

The first run of `mutation.yml`, on 2026-12-23, showed that was wrong. Shard 7
was shut down after 7 minutes, at 5,194 of 8,905 mutants, while shard 6 ran for
61 minutes and passed. The other seven shards passed too.

- **All four dead runs mutated `check_loki_coverage.py`.** The three earlier
  ones were for #2319 and #2331, the only changes to that file since the
  mutation score began. No run that mutated it on a runner has ever finished.
- **They ended alike.** Progress fell to one mutant every 0.7 to 0.8 seconds,
  that suite's own running time, then stopped for 27 to 47 seconds, and the
  runner was gone.
- **One of its mutants never stops growing.** In `split_fragments`, `i += 1`
  becomes `i = 1`, and the loop appends to a list for ever. On a workstation it
  grew by about 85 MB a second until it was stopped at 1 GB.
- **mutmut does not stop it in time.** It limits a mutant's time, to fifteen
  times the suite's, and not its memory.

Nobody watched a runner's memory run out, so the cause is inferred from these.

## Decision

**`check_mutation.py` gives every process of a mutation run at most 3 GB of
address space.** A runaway mutant raises `MemoryError`, its suite fails, and it
counts as killed, as one that times out already does.

- **3 GB** because mutmut runs one mutant a core and a hosted runner has 4 GB a
  core. Generating the mutants, the largest honest use, needs about 0.5 GB.
- **Eight shards stay,** for time: between them they ran for about three and a
  half hours, and a job's limit is 90 minutes. A shard that is shut down is now a question about its
  mutants, not a reason to add shards.

## Alternatives

- **More shards.** The mutant would take down whichever shard held it.
- **Skip that line with `# pragma: no mutate`.** It hides one mutant. The next
  `while` loop that appends would bring the failure back.
- **A shorter time limit.** It would have to be shorter than the slowest honest
  suite needs on a busy runner, and it bounds memory only by luck.

## Consequences

- A fixture that honestly needs more than 3 GB in one process fails under
  mutation. None does.
- Linux enforces the limit and macOS does not, so a run on a Mac still has to
  be watched. The self-test skips the cap's two fixtures there and says so.
