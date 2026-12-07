# 2026-12-07: BloodHound baseline with every weakness tag off

**Date:** 2026-12-07 · **Operator:** Garrett · **Issue:** #2132 ·
**Re-run of:** *none*

## Objective

Prove at the graph level what `verify.yml` proves one primitive at a time:
with every weakness tag off, BloodHound finds none of the tags' attack
surface and no path from Domain Users to Domain Admins
([ADR-0191](../adr/0191-diff-bloodhound-snapshots-against-the-weakness-tags.md), #451).
This is the snapshot later collections are diffed against.

## Scope

- **Attacker:** `carbuncle`, collecting as an ordinary population user;
  the snapshot taken from a Hicks workstation through `eden`'s API.
- **Targets:** the lab domain, `ad.matrix.elysium`, over LDAP and SMB.
- **Window:** 2026-12-07, from 05:03 to about 05:47 UTC (9:03 to 9:47 PM PST on 2026-12-06). Snapshots at
  05:38:57 and 05:45:30 UTC.
- **Lab state:** all nine weakness tags absent, confirmed by a plain
  `verify.yml`; the honey account present, as it is by default
  ([ADR-0188](../adr/0188-plant-a-honey-account-in-the-lab-domain.md)).
  BloodHound's graph cleared before the ingest.

## Techniques

| # | Time | ATT&CK ID | Technique | Tool | What was done |
| --- | --- | --- | --- | --- | --- |
| 1 | ~05:25 | T1087.002, T1069.002, T1482 | Domain account, group and trust discovery | SharpHound 2.17.1 (`-c All`), the release `eden` serves | One collection from `carbuncle`, ingested into a cleared graph |
| 2 | 05:38 | — | Graph query | `scripts/bloodhound_paths.py snapshot` and `assert` | The six questions in `stacks/bloodhound/paths.json`, asserted against every tag off |
| 3 | 05:45 | — | Graph query | the same, with the narrowed query | Snapshot and assert again after the fix below |

## Expected detections

The checks are the deliverable; written from `paths.json` before the run.

| # | Source | Expected rule or signal |
| --- | --- | --- |
| 1 | BloodHound | None of `svc-sql`, `svc-backup`, `svc-sync`, `svc-web`, `svc-rbcd` or `ramuh`'s delegation in the graph |
| 2 | BloodHound | `svc-veeam` listed as kerberoastable |
| 3 | BloodHound | No path from Domain Users to Domain Admins |

## Observed

| # | Detected? | Where, and how long after the step | Notes |
| --- | --- | --- | --- |
| 1 | Yes | Both snapshots | All six tag-off checks `ok` |
| 2 | Yes | Both snapshots | The only kerberoastable account |
| 3 | Partly | First snapshot | A four-edge path: Domain Users `MemberOf` Users, Users `LocalToComputer` `leviathan`, `leviathan` `HasSession` Administrator, Administrator `MemberOf` Domain Admins. `assert` exited 1 |
| 3 | Yes | Second snapshot, after the fix | Empty; `assert` exited 0 |

Line counts in the passing snapshot: asreproastable 0, dcsync 3,
delegation-to-computers 0, domain-users-to-domain-admins 0, kerberoastable
1, unconstrained-delegation 2. The three DCSync lines and two
unconstrained-delegation lines are the domain's own: the DCs and the
replication groups.

The assert table from the passing run:

| Check | State | Expected | Verdict |
| --- | --- | --- | --- |
| `asreproast` in asreproastable | off | `User SVC-BACKUP@AD.MATRIX.ELYSIUM` | ok |
| `cd` in delegation-to-computers | off | `SVC-WEB@AD.MATRIX.ELYSIUM -[AllowedToDelegate]-> TITAN.AD.MATRIX.ELYSIUM` | ok |
| `dcsync` in dcsync | off | `SVC-SYNC@AD.MATRIX.ELYSIUM -[DCSync]-> AD.MATRIX.ELYSIUM` | ok |
| `honey` in kerberoastable | on | `User SVC-VEEAM@AD.MATRIX.ELYSIUM` | ok |
| `kerberoast` in kerberoastable | off | `User SVC-SQL@AD.MATRIX.ELYSIUM` | ok |
| `rbcd` in delegation-to-computers | off | `SVC-RBCD@AD.MATRIX.ELYSIUM -[AllowedToAct]-> TITAN.AD.MATRIX.ELYSIUM` | ok |
| `ucd` in unconstrained-delegation | off | Computer RAMUH.AD.MATRIX.ELYSIUM | ok |
| domain-users-to-domain-admins | any | nothing | ok |

## Gaps and fixes

- **The path query followed every edge type.** `LocalToComputer` only says
  which computer a local group lives on and grants nothing, so the first
  path was not an attack. The query now follows attack edges only, and the
  same collection then answered empty. Checked in the UI before the change.
  Fixed in the pull request that records this exercise.
- **The script needed Python 3.11** (`datetime.UTC`) while saying it runs on
  the Mac's system `python3`, which is 3.9. Fixed in the same pull request.
- **`labadmin`'s password on `carbuncle` was not `LAB_ENDPOINT_ADMIN_PASSWORD`.**
  The hand-built endpoints keep the one typed at setup, because the role sets
  it only on create. The runbook said otherwise and is corrected in the same
  pull request; the password was reset over SSH for this run.
- Defender's real-time protection was off for the collection, as the runbook
  directs, so no endpoint detection was expected and none was examined here.

## Lessons

- With every tag off, the graph has no route from an ordinary user to Domain
  Admins and none of the tags' surface. That is now a dated baseline, not an
  assumption.
- An unrestricted `shortestPath` finds structural edges. A path query that
  asserts "nothing" has to name the edges an attacker can walk.
- The domain Administrator has a session on `leviathan`. That is where it
  belongs. If it ever shows on a member, the narrowed query will find the path.
