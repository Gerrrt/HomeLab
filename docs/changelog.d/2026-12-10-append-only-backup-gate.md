- **The backup keys on `oracle` can add copies and never delete one
  (ADR-0204).** A forced command, `homelab-backup-gate`
  (`scripts/backup-gate.sh`), is all `prometheus`'s jobs key and `trinity`'s
  backup key may run once pinned: `list`, `manifests`, `sha256`, `get`,
  `mkdir`, `df`, `put` into a name that does not exist yet, and the three
  wiki-dump commands for `prometheus`'s key. A set is sealed once its
  `MANIFEST` lands. Retention moves to `oracle`'s own timer,
  `homelab-backup-retention`, which ages each copy by the time `oracle` wrote
  it, so a flood of new sets cannot push a good one out. The backup scripts
  send the gate's verbs whether or not the key is pinned yet, and no longer
  prune the far side. `scripts/install-backup-gate.sh` installs the gate and
  `--check` proves the pin. A new Loki rule, `BackupGateRefusedRequest`, alerts
  on a refused request. The restore runbooks read through `list` and `get`,
  and the Alloy deploy and the wiki's TLS copy for `oracle` move to the Mac.
  The steps are in `stacks/wiki/README.md`, *Pin the backup keys to the gate,
  once*.
