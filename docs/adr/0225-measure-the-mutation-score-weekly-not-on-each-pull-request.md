# ADR-0225: Measure the mutation score weekly, not on each pull request

**Status:** Accepted · 2026-12 · amends
[ADR-0197](0197-hold-the-python-suites-to-a-mutation-score-that-only-rises.md)

> [!NOTE]
> **Why the runners were shut down is corrected by
> [ADR-0230](0230-cap-the-memory-a-mutant-may-use.md), 2026-12.** It was one
> runaway mutant, not the size of the runs, so a shard that is shut down is
> not a reason to add shards. The weekly run and its eight shards stand.
>
> **The split is by measured time, not file size,** since
> [ADR-0232](0232-split-the-mutation-run-by-measured-time.md), 2026-12.

## Context

[ADR-0197](0197-hold-the-python-suites-to-a-mutation-score-that-only-rises.md)
put *Mutation score* in `ci.yml`, on every pull request and every push to
`main`, for the suites a change touched. It was not a required check, and
making it one was left to the owner. This settles that, from its first two
weeks: every CI run from 2026-12-08 to 2026-12-22, 431 of them finished.

- **It is usually quick.** The median run took 8 seconds, because most changes
  touch no Python suite. The 89 runs that mutated something had a median of
  1.4 minutes, a 90th percentile of 19.5 and a longest of 47.9.
- **It found no weakened suite.** It failed 23 times. In 20 a floor was
  missing or could rise: ten missing, seven stale, three both. In the other
  three the runner was shut down after 30 to 45 minutes, on the largest runs,
  with no result. The logs do not say why.
- **A lost run hid a real gap.** #2331 made `loki_scratch_config.py` a suite
  and gave it no floor. It merged before its run was shut down, and eight
  later runs failed on that floor, most of them for changes that had not
  touched it.
- **It could stop the deploy ping.** `deploy-ping.yml` fires only when all of
  CI succeeds. Twice on `main` this job alone kept a ping from being sent.
  Both were code, which waits four hours on the host anyway
  ([ADR-0207](0207-hold-code-merges-before-a-host-runs-them.md)).

## Decision

**`.github/workflows/mutation.yml` mutates every Python suite once a week.
`ci.yml` no longer runs it.**

- **Eight shards.** `check_mutation.py --all --shard I/N` splits the suites by
  file size, each into exactly one shard, because the largest single runs are
  the ones that were shut down. One shard's failure does not stop the others.
- **Under a floor fails, and so does a missing floor.** GitHub's email for a
  failed run is the notification, as for the other scheduled workflows, and
  `collect-workflow-state.py` watches that the schedule still fires.
- **A stale floor is reported, not failed.** The run prints the floor to set.
  A run that failed every week until someone recorded a gain would teach its
  reader to ignore it. `make mutation` still fails one.
- **`--base REF` stays,** for an author who wants the answer before merging.

## Alternatives

- **Make it a required check.** It would have blocked three pull requests that
  were otherwise green, none for a weakened suite: two runner shutdowns and
  one floor missing from another change. `mutation-floors.json` also needs the
  owner's `human-read` label
  ([ADR-0175](0175-hold-risky-pull-requests-for-the-owners-human-read-label.md)),
  so a pull request that improved a suite would have to wait for the owner.
- **Remove it.** Nothing else here asks whether a fixture would notice a wrong
  line, and in two weeks twelve suites' floors rose.

## Consequences

- A weakened suite is found up to a week after it merges, not before. The
  coverage floor ([ADR-0179](0179-hold-python-test-coverage-to-a-floor-that-only-rises.md))
  still runs on every pull request, inside the required *Validate configs*.
- Two gaps ADR-0197 names are closed: a mutmut bump that moves other suites'
  scores, and a fixture kept outside its script, are both seen within a week.
- A new suite merged without a floor fails the next weekly run, not its own
  pull request.
- A failure names a suite, not the change that weakened it. `git log` on the
  script since the last green run is where to look.
- If a shard is shut down as the large runs were, the number of shards goes up.
