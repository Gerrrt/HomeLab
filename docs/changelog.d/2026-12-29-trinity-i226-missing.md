- **`trinity` is not the firewall's spare, and no spare is planned**
  ([ADR-0236](../adr/0236-keep-trinity-out-of-the-firewalls-recovery.md)).
  ADR-0034 would have wiped it to restore `morpheus`, and ADR-0038 reserved the
  name `zion` for a dedicated spare. The operator has dropped both. If
  `morpheus` dies, its configuration is restored onto a replacement bought
  then, and the house has no network until it arrives. `hardware.md`,
  `roadmap.md` and the runbooks now say so.
  - **What raised it: `trinity`'s I226 card is off its PCI bus.** The kernel
    log shows it (`8086:125c`, `enp1s0`, driver `igc`) in every boot up to the
    power-off on 2026-11-03 at 09:17, and in none from the next boot, on
    2026-11-06 at 13:10, to today. The log does not say whether it was taken
    out or failed, and where it is now is not recorded.
  - The card's MAC begins `02:26:26`, as does the one in `morpheus`. That is a
    locally administered prefix, so it names no vendor. `morpheus`'s card shows
    no part number in PCI config, so a part number has to come off a label.
  - `hardware.md` said Secure Boot was off on `trinity`. `mokutil` reads it as
    enabled, so that is corrected.
  - `hardware.md` again carries the result of the extended self-test on
    `smaug`'s `ZVTLQEZ7`. Read again today, the log holds that one test:
    *Extended offline, Completed without error*, at 28 hours.
