- **`install-backup-gate.sh --check` logs in afresh.** On 2026-12-11 it
  reported `prometheus`'s backup key as unpinned after the key had been
  pinned on `oracle`: the check reused a multiplexed SSH master opened before
  the edit, which kept the old login. The check now passes
  `-o ControlPath=none`. Refs Gerrrt/Lemmiwinks#429.
