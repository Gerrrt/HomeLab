# 2026-12-08: Atomic Red Team re-run, with T1482 on nltest

**Date:** 2026-12-08 · **Operator:** Garrett · **Issue:** #2160 ·
**Re-run of:** [2026-12-07-first-atomics-run.md](2026-12-07-first-atomics-run.md)

## Objective

This exercise re-runs the seven pinned Atomic Red Team tests on `carbuncle`.
T1482 is now upstream's nltest test in place of dsquery, which never ran in
the first run because `dsquery.exe` needs RSAT
([ADR-0195](../adr/0195-let-an-atomic-test-run-its-prerequisite-check-but-never-the-fetch.md)).
It checks that T1482 now runs, and that the SOC raises its expected 92032
alongside the other six expectations.

## Scope

- **Attacker:** `phoenix`, running `ansible/atomics.yml` from PR #2161's
  branch. Each test ran as `cmd.exe /c <line>` as carbuncle's local
  Administrator. T1482's `WHERE nltest.exe` check ran first, before its
  window opened.
- **Targets:** `carbuncle` only.
- **Window:** the run's timeline, `atomics-carbuncle-20261208T035955Z.json`,
  was written at 03:59:55Z (19:59 PST on 2026-12-07). The run took a few
  minutes before that, and each test's window is in the timeline.
- **Lab state:** the deliberate weakness tags were not changed. Nothing was
  silenced.

## Techniques

In the order run, as in the first run, except for test 4.

| # | ATT&CK ID | Technique | Tool | What was done |
| --- | --- | --- | --- | --- |
| 1 | T1087.002 | Account Discovery: Domain Account | `net` | Listed the domain's users and groups |
| 2 | T1069.002 | Permission Groups Discovery: Domain Groups | `net` | Listed local groups, domain groups and the two admin groups |
| 3 | T1018 | Remote System Discovery | `net` | Listed the Domain Controllers group |
| 4 | T1482 | Domain Trust Discovery | `nltest` | Listed the domain's trusts and trusted domains |
| 5 | T1053.005 | Scheduled Task | `schtasks` | Made a one-off task, then deleted it |
| 6 | T1547.001 | Registry Run Keys | `reg` | Set a Run value for Administrator, then deleted it |
| 7 | T1136.001 | Create Account: Local Account | `net` | Made a local account with a random password, then deleted it |

Tests 1 to 3 report a failed command, as in the first run: the DC refuses
`/domain` queries from a local account, and the process Sysmon sees is the
same. T1482 ran with no failed command.

## Expected detections

From the catalogue, written before the run.

| # | Source | Expected rule or signal |
| --- | --- | --- |
| 1 | Wazuh | 92036, net.exe started by cmd.exe |
| 2 | Wazuh | 92036 |
| 3 | Wazuh | 92036 |
| 4 | Wazuh | 92032, suspicious cmd shell execution, from nltest's parent |
| 5 | Wazuh | 92032 |
| 6 | Wazuh | 92302, Sysmon event 13 on a Run key |
| 7 | Wazuh | 60109 (event 4720, an account was created) and 92036 |

## Observed

From `scripts/assert_atomics.py` on `odin`, reading that day's `alerts.json`
against the run's timeline.

| # | Detected? | Rules raised from carbuncle in the test's window | Notes |
| --- | --- | --- | --- |
| 1 | Yes | 92031, 92036, 92039, 92052, 92057, 92154 | A command failed, as expected |
| 2 | Yes | 60642, 92031, 92036, 92052, 92057, 92154 | A command failed, as expected |
| 3 | Yes | 92031, 92036, 92052, 92057 | A command failed, as expected |
| 4 | Yes | 92032, 92052, 92057 | No command failed |
| 5 | Yes | 92004, 92032, 92057, 92154 | |
| 6 | Yes | 92041, 92052, 92057, 92302 | |
| 7 | Yes | 60109, 60110, 60160, 60170, 92036, 92040, 92052, 92057 | |

The script reported "7 of 7 tests raised every alert expected of them".

## Gaps and fixes

- **None in this run.** T1482's gap from the first run is closed by PR
  #2161, which swaps it to nltest and lets the plan run its check-only
  prerequisite. That PR also carries this record.

## Lessons

- The gap in the first run was the test, not the detection: once a trust
  query actually ran, 92032 fired as its replay case said it would.
- 92032 for T1482 is still generic. It fires on any process that `cmd /c`
  starts, so it says "a shell ran something", not "the trusts were listed".
  No stock rule names nltest. A local rule for the domain-discovery commands
  is the follow-up ADR-0189 already names.
- 92052 and 92057 fired again in nearly every window, as in the first run,
  which fits them coming from the way Ansible runs each command.
