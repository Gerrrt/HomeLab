- **`check_loki_coverage.py` no longer passes a rule for reaching the wrong
  stream** ([#2355](https://github.com/Gerrrt/HomeLab/issues/2355), finding
  F0996). `KernelOomKill`, `FilesystemRemountedReadOnly` and `DiskIoErrors`
  were reported as reaching all six hosts. They reached `Saruman` only through
  its `varlog` stream, which is package logs, and its kernel lines are in the
  journal. The check counted any stream as reach, and looked for the lines
  themselves only on hosts a rule missed.
  - **It now looks for the lines on every host.** If they exist, the rule
    catches none of them, and the rule reads neither of that host's system logs
    (`journal`, `syslog`), it fails. If the rule does read one and its labels
    leave the lines out, it warns, because that is how a rule refuses `logger`
    or a user's own units. There is still no table of rules and hosts.
  - **It warns before the line exists.** A rule that reads a system log on
    another host, and on this one only `authlog` or `varlog` while the host
    ships a system log, is a latent gap.
  - **Run against the live Loki over 24 hours**, with the three rules as they
    were before [#2583](https://github.com/Gerrrt/HomeLab/pull/2583): 20 rules,
    6 hosts, exit 0, and four new warnings. Three are those rules on `Saruman`.
    The fourth is `SystemdUnitFailed` on `prometheus`: one
    failure, in both system logs, of a user's own scope, which that rule leaves
    to `UnitOomKilled` on purpose. With #2583's rules the first three pass. The run took 23 seconds, up from 13.
  - **What it still cannot see:** a rule that catches some of a host's lines
    and misses others. The shortfall looks the same as syslog's second copy of
    a journal line.
