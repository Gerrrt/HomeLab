- **The Windows 11 lab guests get a second record of process creation, because
  Sysmon loses some at every boot.** A new GPO, `Lab - Audit Workstations`,
  turns on Security event 4688 on `carbuncle` and `siren`
  ([ADR-0247](../adr/0247-audit-process-creation-where-sysmon-drops-it-at-boot.md)).
  Refs #2426.
  - **Not applied yet.** It reaches the guests at the next `--tags gpos` run.
    Until then `verify.yml` fails on the missing GPO and on both guests.
  - **Not a full cover.** Lost image loads and registry events still have no
    second record, and whether 4688 catches the lost processes is not measured.
  - **No alert on a drop.** It would fire at every Windows 11 boot, and the only
    drops seen away from one came just before a Windows Update restart.
  - **A new runbook,**
    [`measure-sysmon-boot-drops.md`](../runbooks/measure-sysmon-boot-drops.md),
    counts the drops, tests on `carbuncle` whether the Sysmon config can prevent
    them, and checks 4688 against Sysmon.
