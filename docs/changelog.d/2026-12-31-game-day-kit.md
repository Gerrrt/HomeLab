- **The game-day kit is ready for its first run.** Reading it against today's
  rules found three faults, all fixed before anyone runs one
  ([#2169](https://github.com/Gerrrt/HomeLab/issues/2169)). No game day has
  run yet.
  - `AdGuardNotAnswering` linked to *Reversing it* in
    `forward-dns-to-adguard.md`, the steps for giving AdGuard up, when what
    the page needs is AdGuard started again. It now has its own section in
    [`triage-a-critical-alert.md`](../runbooks/triage-a-critical-alert.md#adguardnotanswering).
    `gameday.py` could not catch this: it checks that a link resolves, not
    that it helps.
  - [`run-a-game-day.md`](../runbooks/run-a-game-day.md) did not say to run
    `make docs` after adding a record, and a record without it fails CI.
  - GD-02 expects two pages, and a quick fix on the first could stop the
    second from firing. Its note now says to wait for both, and its recovery
    budget is 25 minutes, up from 15, because the wait counts against it.
