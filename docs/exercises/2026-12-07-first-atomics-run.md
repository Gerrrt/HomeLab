# 2026-12-07: First Atomic Red Team run on carbuncle

**Date:** 2026-12-07 · **Operator:** Garrett · **Issue:** #2128 ·
**Re-run of:** *none*

## Objective

This exercise runs the seven pinned Atomic Red Team tests of
`atomics/catalogue.yaml` on a lab domain endpoint for the first time, and
checks that the SOC raised each Wazuh rule the catalogue expects
([ADR-0189](../adr/0189-run-pinned-atomic-red-team-tests-and-assert-what-the-soc-raised.md),
[run-the-atomic-tests.md](../runbooks/run-the-atomic-tests.md)). Until this
run, every expectation had been proved only against replayed events in CI.

## Scope

- **Attacker:** `phoenix`, running `ansible/atomics.yml`. Each test ran as
  `cmd.exe /c <line>` as carbuncle's local Administrator.
- **Targets:** `carbuncle` only. The play visited the other five lab domain
  hosts, and each stopped at the plan with no tests.
- **Window:** 21:27:45Z to 21:31:07Z (13:27 to 13:31 PST), by the guest's
  clock. Each test's own window is in the table below.
- **Lab state:** the deliberate weakness tags were not changed for this run.
  Nothing was silenced.

## Techniques

The run whose result is recorded here is the second of the day. The first, at
21:15Z, found the bug in T1136.001 that *Gaps and fixes* describes. It made
no account, and nothing from it is scored here.

| # | Time (UTC) | ATT&CK ID | Technique | Tool | What was done |
| --- | --- | --- | --- | --- | --- |
| 1 | 21:27:45 | T1087.002 | Account Discovery: Domain Account | `net` | Listed the domain's users and groups |
| 2 | 21:28:18 | T1069.002 | Permission Groups Discovery: Domain Groups | `net` | Listed local groups, domain groups and the two admin groups |
| 3 | 21:29:02 | T1018 | Remote System Discovery | `net` | Listed the Domain Controllers group |
| 4 | 21:29:27 | T1482 | Domain Trust Discovery | `dsquery` | Queried for trusted domain objects. Did not run: see below |
| 5 | 21:29:52 | T1053.005 | Scheduled Task | `schtasks` | Made a one-off task, then deleted it |
| 6 | 21:30:23 | T1547.001 | Registry Run Keys | `reg` | Set a Run value for Administrator, then deleted it |
| 7 | 21:30:54 | T1136.001 | Create Account: Local Account | `net` | Made a local account with a random password, then deleted it |

Tests 1 to 4 report a failed command. For 1 to 3 that is expected: the DC
refuses `/domain` queries from a local account, and the process Sysmon sees
is the same. For 4, the command did not exist on the host. Every cleanup
succeeded, and `net user` on carbuncle afterwards found no leftover account.

## Expected detections

From the catalogue, written before the run.

| # | Source | Expected rule or signal |
| --- | --- | --- |
| 1 | Wazuh | 92036, net.exe started by cmd.exe |
| 2 | Wazuh | 92036 |
| 3 | Wazuh | 92036 |
| 4 | Wazuh | 92032, suspicious cmd shell execution, from dsquery's parent |
| 5 | Wazuh | 92032 |
| 6 | Wazuh | 92302, Sysmon event 13 on a Run key |
| 7 | Wazuh | 60109 (event 4720, an account was created) and 92036 |

## Observed

From `scripts/assert_atomics.py` on `odin`, reading that day's `alerts.json`
against the run's timeline (`atomics-carbuncle-20261207T213119Z.json`).

| # | Detected? | Rules raised from carbuncle in the test's window | Notes |
| --- | --- | --- | --- |
| 1 | Yes | 92031, 92036, 92039, 92052, 92057 | A command failed, as expected |
| 2 | Yes | 92031, 92036, 92052, 92057 | A command failed, as expected |
| 3 | Yes | 92031, 92036, 92052, 92057 | A command failed, as expected |
| 4 | No | 92052, 92057 | **Missed 92032.** `dsquery.exe` is not on carbuncle |
| 5 | Yes | 67022, 92004, 92032, 92057, 92154 | |
| 6 | Yes | 92041, 92052, 92057, 92302 | |
| 7 | Yes | 60109, 60110, 60160, 60170, 92036, 92040, 92052, 92057 | |

Six of seven tests raised every alert expected of them, and the script exited
1 for the seventh.

## Gaps and fixes

- **T1482 did not run.** `where.exe dsquery` on carbuncle finds nothing:
  dsquery ships only with the RSAT AD DS tools, which a workstation does not
  have. No dsquery process started, so neither Sysmon nor rule 92032 had
  anything to see. This is a gap in the test, not in the detection: the
  replay case still proves 92032 fires on the event the test would produce.
  `atomic_plan.py` could not catch it, because upstream's test declares no
  dependency. #2160 tracks it: either install RSAT on carbuncle or take a
  built-in trust-discovery test.
- **T1136.001 made no account on the first attempt.** The plan's random
  password was 27 characters. `net user /add` stops to ask Y/N on a password
  over 14 characters, and with no console the add was abandoned. The cleanup's
  delete then failed for lack of an account. The password is now 14
  characters, and this run's account was made and removed.
- **The plan failed on phoenix before any test ran.** `delegate_to:
  localhost` inherited group_vars' PowerShell shell, the same bug
  `pingcastle.yml` had. The controller tasks now pin a local connection.

The same pull request as this record makes both fixes.

## Lessons

- Most of what fired is generic. 92036 says "net ran from a shell", not "the
  domain's admins were listed". 92057 fired in every window, and 92052 in all
  but one, including T1482's, where no test process started. So those two
  most likely come from the way Ansible runs each command, not from the tests.
  That was not checked rule by rule. The catalogue rightly does not count them
  as evidence.
- `failed: true` in the timeline means different things. For tests 1 to 3 the
  DC refused the query, but the process still ran and was detected. For T1482
  the command was missing, and for the first T1136.001 attempt the add was
  abandoned, so nothing ran. Before reading a verdict, check why the test
  failed.
- The specific detections held: 92302 for the Run key, and 60109 for the new
  account.
