- **`trinity`'s I226 card is missing from its PCI bus.** The kernel log shows
  the card (`8086:125c`, `enp1s0`, driver `igc`) in every boot up to the
  power-off on 2026-11-03 at 09:17, and in none from the next boot, on
  2026-11-06 at 13:10, to today. The log does not say whether it was taken out
  or failed. `hardware.md`, `restore-the-firewall.md` and
  `build-the-sensitive-tier-host.md` said it was fitted, and a firewall restore
  onto `trinity` needs it; they now say it is missing.
  - The card's MAC begins `02:26:26`, as does the one in `morpheus`. That is a
    locally administered prefix, so it names no vendor. `morpheus`'s card shows
    no part number in PCI config, so a part number has to come off a label.
  - `hardware.md` again carries the result of the extended self-test on
    `smaug`'s `ZVTLQEZ7`. Read again today, the log holds that one test:
    *Extended offline, Completed without error*, at 28 hours.
