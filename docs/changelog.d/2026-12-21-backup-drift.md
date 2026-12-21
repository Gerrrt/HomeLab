- **The backup docs and scripts now match ADR-0204 and ADR-0206.** The
  2026-12-21 audit found 38 places that still described the old way: the
  backup runs deleting on `oracle`, and `prometheus` decrypting what it writes.
  - **The offsite copy would have refused every new set.** `backup-offsite.sh`
    checked each set against the stack's secrets recipients, which hold
    `prometheus`'s own key. Since ADR-0206 that key is in no set, so the next
    visit would have copied nothing and reported `NOT held` for every kind.
    It now checks against the `.sops.yaml` backup rule, as the scripts that
    write the sets do, and its self-test exercises the real lookup.
  - **The restore commands name the operator's key.** In
    [`restore-the-stack.md`](../runbooks/restore-the-stack.md) (the rehearsal
    and the cheap check), [`deploy-stack.md`](../runbooks/deploy-stack.md) and
    [`restore-the-firewall.md`](../runbooks/restore-the-firewall.md), a restore
    or dry run without `SOPS_AGE_KEY_FILE` stopped in phase 1.
  - **Retention on `oracle` is described as `oracle`'s own.**
    [`schedule-maintenance.md`](../runbooks/schedule-maintenance.md) now
    describes the `backup-retention` timer and what fails when it stops. The
    client scripts no longer claim to prune both sides, and their dead
    failure branches are gone. `oracle` keeps fourteen days of library sets,
    not two: a read-only check found 13 sets of 2.1 GB there, and
    [`stacks/sensitive/README.md`](../../stacks/sensitive/README.md) now says
    so ([ADR-0204](../adr/0204-let-the-backup-keys-add-to-oracle-and-never-delete.md)).
  - **BKP-07 and BKP-08 are person's runs, not timers**, in
    [`controls.md`](../controls.md). BKP-08 now states its windows: a monthly
    drill, alerted at 36 days, proven for 70.
