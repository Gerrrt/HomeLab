# ADR-0232: Split the mutation run by measured time, and stop a hung mutant sooner

**Status:** Accepted · 2026-12 · amends
[ADR-0225](0225-measure-the-mutation-score-weekly-not-on-each-pull-request.md) and
[ADR-0230](0230-cap-the-memory-a-mutant-may-use.md)

## Context

[ADR-0225](0225-measure-the-mutation-score-weekly-not-on-each-pull-request.md)
split the weekly mutation run into eight shards by the suites' file sizes. On
2026-12-23 the first full run on `main` passed, but one shard took 76 of its 90
minutes and another took 5.

- **Hung mutants held the runners.** mutmut lets a mutant run for fifteen times
  its suite's time plus a second. About 59 of the run's 205 minutes went by
  with nothing finishing, once for 16 minutes together.
- **Size does not predict time.** `bh_autoingest.py` and `wazuh5_ruleset.py`
  each cost about 14 minutes of a runner, and most suites under one. A few
  scripts changing size put both in the same shard.
- **A fixture could still take a runner down.** While this was being measured,
  one shard lost its runner twice. A mutant had turned the `1024**2` in the
  memory cap's own fixtures into `1024**3`, so a child process that sets its
  own cap asked for 16 GB. ADR-0230's cap does not hold such a child.

## Decision

**The shards are split by the seconds each suite cost in an earlier run, and a
mutant counts as hung after five times its suite's time plus a second.**

- **The seconds are recorded** in `scripts/mutation-seconds.json`, because
  every shard has to work out the same split. A suite the file does not name is
  weighed by its size. Each run prints every suite's seconds, and a person
  copies them in when the shards drift apart.
- **A stale cost fails nothing.** It only makes the shards less even.
- **Five, not fifteen.** The time it multiplies is measured while mutmut traces
  the suite, which is slower than a mutant's own run. A limit that is too short
  would show as a higher score, since a timeout counts as killed. No unchanged
  suite's counts moved.
- **The memory fixtures' children have a hard limit of 1 GB,** which a child
  cannot raise.

## Alternatives

- **A longer job limit, or more shards.** Either hides the hung time, and
  neither stops two slow suites landing together.
- **Time each suite at the start of the run.** Runners differ, so two shards
  could disagree and leave a suite out.
- **Estimate from the self-test's time and the number of mutants.** It put one
  shard at 60 minutes that took 19, because a killed mutant stops early.

## Consequences

- The first run split this way took 25 minutes in its longest shard and 12 in its
  shortest, 151 between them.
- A suite that honestly takes five times as long under a mutant now counts
  that mutant as killed.
- The recorded seconds have to be refreshed by hand.
