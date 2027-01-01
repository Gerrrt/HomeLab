- **`carbuncle` can hang when it is snapshotted while running, and the cause is
  not found.** Two of its eight `qm snapshot`s since 2026-12-22 hung, on
  2026-12-29 at 04:35 and 2026-12-31 at 11:37 PST. The other five domain guests'
  snapshots and `carbuncle`'s own nightly backups have not.
  - On 2026-12-31 the freeze and the disk snapshots worked, then the thaw timed
    out. The guest's disk was nearly idle for half an hour, until Windows
    stopped with bugcheck 0x154 on a failed page file read and restarted by
    itself. On 2026-12-29 it was reset by hand.
  - `Saruman`'s kernel log was clean and QEMU counted no failed disk operation.
    So the disk stopped answering, but whether Windows or the host lost the
    requests is not known: nobody read the disk's queues while it hung.
  - A test the same day did not bring it back. Forty snapshots of `carbuncle`
    alone, twenty back to back and twenty after five idle minutes each, all
    finished in about 20 seconds. At the earlier rate that would be about a 1 in
    100,000 chance, so something about the two hangs was missing from the test.
    Both came just after other domain guests were snapshotted, which was not
    tested. The disk's `io_uring` setting is neither blamed nor cleared.
  - Until the cause is known, shut `carbuncle` down before a manual snapshot. If
    it hangs again, read the disk's two request queues before resetting it: a
    reset loses the evidence. In `qm monitor 154`, run
    `info virtio-queue-status /machine/peripheral/virtioscsi0/virtio-backend 2`,
    then the same with `3`. `info virtio` lists the device paths.
  - All six domain guests now have a snapshot named `pre-2412-exercises`, to be
    rolled back together. `carbuncle` was rolled back to its own after the test,
    and its file system scan and domain trust are good. Refs #2412.
