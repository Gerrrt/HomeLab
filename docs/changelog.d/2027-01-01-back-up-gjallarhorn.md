- **`gjallarhorn` is to be backed up after all, in `ragnarok`'s job.** On
  2026-12-22 its state was accepted as losable. The owner revisited that on
  2027-01-01 ([#2369](https://github.com/Gerrrt/HomeLab/issues/2369)) and
  decided the work on it is worth keeping.
  [ADR-0245](../adr/0245-back-up-gjallarhorn-beside-ragnarok.md) adds VMID 132
  to the nightly job ADR-0211 designed, renamed `range-nightly`, with the same
  namespace, token, key and retention.
  [`back-up-the-attack-vm.md`](../runbooks/back-up-the-attack-vm.md) builds it
  for both guests, and
  [`build-gjallarhorn.md`](../runbooks/build-gjallarhorn.md) §9 now separates
  restoring a lost server from rebuilding one that may have been compromised.
  **Nothing has run yet:** neither guest has a backup until that runbook's §6
  passes.
