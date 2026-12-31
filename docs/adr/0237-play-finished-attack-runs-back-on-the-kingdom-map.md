# ADR-0237: Play finished attack runs back on the kingdom map

**Status:** Accepted · 2026-12 · builds on
[ADR-0235](0235-draw-the-lab-as-a-read-only-map-on-a-name-of-its-own.md)'s map
and [ADR-0189](0189-run-pinned-atomic-red-team-tests-and-assert-what-the-soc-raised.md)'s
attack tests

## Context

The lab attacks itself and writes down what its defenses noticed. The results
are tables in `docs/exercises/`, which say it exactly and show it to nobody.
Garrett asked for a page that shows an attack crossing the lab, and approved
the first form of it on 2026-12-30: a replay of finished runs, with nothing to
press that starts or changes anything.

A live view would need a path from the lab's segment to `trinity`, which holds
the household's data, or a second page on the lab's side. A replay needs
neither, if its results travel the way everything else reaches `trinity`: as a
file in a merged pull request.

## Decision

**A watch room on the kingdom map that plays recorded runs from a file in this
repository.**

- **The runs are one file**, `stacks/sensitive/kingdom/replays.json`, served
  with the page. No new question, handle, token, container, name or firewall
  rule. The page cannot reach the attack machines or `odin`.
- **"Caught" is worked out, never stated.** A run holds each move and the alerts
  `odin` raised. `replay.js` calls a move caught only when an alert came from
  the machine attacked, inside the move's window, by a rule meant to notice it.
  It means an alert was raised, not that the move was blocked or that anyone
  read it.
- **The seconds are the lab's own**: from the event on the attacked machine to
  `odin` writing the alert. More than 30 is *caught late*. A run without those
  times shows no number.
- **A run must agree with its record.** `scripts/test_kingdom.mjs` fails when a
  technique, a time or an alert in the file is not in the exercise's record, or
  when a move was missed and no issue is named.
- **Another sensor's record is shown but does not count.** `fenrir` saw the first
  recorded run and told nobody, so its moves are missed.
- **The replay is never mistaken for the live lab.** While it plays, every
  building drops its live state, the page says it is a recording, and live
  trouble is still named at the top.
- **The attack tests write their own.** `scripts/assert_atomics.py
  --save-replay`, on `odin`, writes a run from the timelines and the findings.
  An exercise driven by hand is written by hand.

## Consequences

- The first run is the
  [2026-12-29 relay](../exercises/2026-12-29-ntlm-relay.md), where `odin` caught
  none of six moves. The attack tests follow once they are run on Wazuh 5.0.
- Anyone on a segment that can open Glance can see which attacks went
  unnoticed. The same results are already public in `docs/exercises/`.
- A run appears only after a pull request merges and `trinity` deploys it, which
  can be the next morning.
- The replay shortens the waits between moves, so its pace is not the attack's.
- Buttons that start an exercise, and a live view, are still not decided. Each
  needs a decision of its own, and buttons need a login.
