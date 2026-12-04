# 2026-12-04: First restore drill of the observability volume set

**Date:** 2026-12-04 · **Operator:** Garrett · **Issue:** #2061 ·
**Re-run of:** *none*. The rehearsal of 2026-08-29 in
[restore-the-stack.md](../runbooks/restore-the-stack.md) was by hand and is
not an exercise file.

## Objective

This exercise proves that the newest weekly volume set of the observability
stack comes back as data, not only as archives that decrypt. It was the first
run of `scripts/restore-drill.sh` on real data
([ADR-0176](../adr/0176-drill-a-restore-of-the-newest-set-every-month.md),
control BKP-08). Before this run, the drill's checks had been proven only
against the throwaway sets of its `--self-test`.

## Scope

- **Host:** the observability host, run by hand with `make restore-drill`
  after `make install-timers` had installed `homelab-restore-drill.timer`.
- **Set:** `20261129T033026Z`, the newest complete set, written by the Sunday
  backup on 2026-11-29. Six volumes: `prometheus-data`, `alertmanager-data`,
  `loki-data`, `grafana-data`, `alloy-data` and `speedtest-data`.
- **Window:** finished by 15:42 PST on 2026-12-04.
- **What was touched:** six scratch `restore-drill_*` volumes, created and
  removed. The live stack was neither stopped nor written.

## Techniques

A recovery drill has no attack steps. It rehearses recovery from the impacts
below, which are the ones the volume backups exist for.

| # | ATT&CK ID | Technique the restore answers |
| --- | --- | --- |
| 1 | T1485 | Data Destruction |
| 2 | T1486 | Data Encrypted for Impact |
| 3 | T1490 | Inhibit System Recovery, which a set that decrypts but restores nothing would be |

## Expected

Written from the drill's design before the run: every check passes, and the
scratch volumes are gone at the end.

| # | Check | Expected |
| --- | --- | --- |
| 1 | `set/manifest`, `set/decrypts` | Every archive matches its manifest's sha256 and decrypts |
| 2 | `host/space` | Room for the decompressed set plus the 10 GiB reserve |
| 3 | `<volume>/restored`, `nonempty`, `predates` | Each of the six volumes restores, holds files, and holds no file modified later than the stamp plus one hour, the tolerance the check allows for the backup's own run |
| 4 | `prometheus-data/blocks` | `promtool` reads the TSDB, with its newest block ending no more than three days before the stamp and no later than the stamp plus one hour |
| 5 | `grafana-data/sqlite` | `grafana.db` passes `quick_check`, and its oldest user predates the set |
| 6 | `alertmanager-data/state` | `nflog` and `silences` are present |
| 7 | `host/cleanup` | No scratch volume is left |

## Observed

| # | Result | Detail |
| --- | --- | --- |
| 1 | Pass | Both set checks passed |
| 2 | Pass | 5,314,166 KiB to restore plus 10,485,760 KiB reserve, against 144,192,740 KiB free |
| 3 | Pass | Files back per volume: Prometheus 84, Alertmanager 2, Loki 45,425, Grafana 646, Alloy 14, speedtest 37. No file in any volume was modified later than the stamp plus one hour. The run printed no finer timestamps |
| 4 | Pass | The newest block ends 2026-11-29T02:00:00Z, 1.5 hours before the stamp |
| 5 | Pass | `quick_check` passed, and the oldest user predates the set |
| 6 | Pass | Both files came back |
| 7 | Pass | Every scratch volume was removed |

The drill closed with "restore drill passed: 20261129T033026Z came back into
6 scratch volumes, and they are removed".

## Gaps and fixes

None from the drill itself. One thing came to light alongside it: the first
converge primed by `make install-timers` refused to deploy, because `main` was
red. Two pull requests had each merged an ADR-0176 minutes apart. That was not
a drill fault, and #2065 fixed it by renumbering the second ADR to 0177.

## Lessons

- The set the drill reads can be up to a week old, because the volume backup
  is weekly (Sunday 03:30). The timer runs at 07:15 on the first Sunday of the
  month, after that morning's backup, so a scheduled drill reads a set a few
  hours old. A hand run mid-week reads the previous Sunday's set.
- At about 5 GiB decompressed, the set is small beside the host's free space.
  The 10 GiB reserve, not the set, is what dominates `host/space`.
- What the drill still does not prove is that the stack boots and serves on
  the restored data. Only the 2026-08-29 rehearsal has shown that.
