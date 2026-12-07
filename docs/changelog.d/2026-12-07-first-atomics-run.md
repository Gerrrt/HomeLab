- **First Atomic Red Team run on the lab: 6 of 7 tests raised what the SOC
  must raise.** The seven pinned tests ran on `carbuncle` from `phoenix`, and
  `scripts/assert_atomics.py` on `odin` found every expected rule except
  T1482's 92032. That test never ran because `dsquery.exe` is not on the
  endpoint (#2160). The run first surfaced two bugs, fixed here. The
  playbook's controller tasks inherited the Windows hosts' PowerShell shell
  and failed on `phoenix`, the bug `pingcastle.yml` had. They now pin a local
  connection. T1136.001's random password was over the 14 characters
  `net user /add` takes without prompting, so the account was never made. It
  is now 14 characters.
  [2026-12-07-first-atomics-run.md](../exercises/2026-12-07-first-atomics-run.md).
  Closes #2128.
