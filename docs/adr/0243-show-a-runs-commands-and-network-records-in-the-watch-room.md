# ADR-0243: Show a run's commands and network records in the watch room

**Status:** Accepted · 2027-01 · builds on
[ADR-0237](0237-play-finished-attack-runs-back-on-the-kingdom-map.md)'s watch
room

## Context

The watch room says in plain words what an attack did and whether `odin` caught
it. Someone who knows the work wants the evidence: the command, the packets and
the alert. Garrett asked for terminal screens that show it beside the animation,
and approved a mock-up on 2027-01-01.

The evidence exists, but not in one place. The commands are in the attack tests'
plan or the attacker's shell history, and the network records are in Zeek's logs
on `fenrir`. This repository is public, and raw lines from either can carry an
address, a password or a hash.

## Decision

**Three screens under the map: what the attacker ran, what `fenrir` recorded,
and what `odin` raised.**

- **The lines are in `replays.json`**, in each move's `screen`, and reach
  `trinity` in a merged pull request like the rest of the run. The page still
  asks the lab nothing.
- **They are chosen and shortened by hand**, not copied whole. Times are
  Zeek's own. Machine names stand in for addresses. `odin`'s lines are not
  written at all: the page makes them from the alerts that count.
- **A command that can carry a password is left out, and the screen says so.**
  `scripts/test_kingdom.mjs` fails on an address, a MAC address, a long hex
  string, a password flag, or a new account's password. It catches the common
  shapes, not every secret, so each line is still read before it is committed.
- **What did not happen is said too.** A move with no network traffic of its own
  says that, rather than leaving the screen empty.
- **The screens do not decide the score.** `replay.js` still works out *caught*
  from the alerts alone.

## Consequences

- The first two runs have screens: the 2026-12-29 relay and the 2026-12-31
  attack tests. One command is withheld from each.
- The network lines are newer evidence than the exercise records, which stay as
  written. Nothing checks them against Zeek's logs once those are gone.
- A run without `screen` lines still plays, with the map alone. All of a run's
  moves have them or none do.
- `--save-replay` does not write them. Adding them is a step by hand.
