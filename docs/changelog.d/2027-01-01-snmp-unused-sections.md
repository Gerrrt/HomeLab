- **SNMP data nothing reads is no longer collected, the iLO's licence key
  included ([#2357](https://github.com/Gerrrt/HomeLab/issues/2357)).** Three
  sections leave `generator.yaml`, and `snmp.yaml` is regenerated: 1,821 metric
  definitions become 1,534.
  - **The iLO's `232.9` (`cpqSm2*`)** put the iLO Advanced licence key into
    Prometheus as a label, and its event log as four series for each of 387
    entries. It was 1,618 of `shiva`'s 3,902 series.
  - **The iLO's `232.8` (`cpqSs*`)**, the drive boxes: 61 series. The drive,
    battery, PSU and temperature metrics the alerts use are in `232.3` and
    `232.6`, and stay.
  - **The firewall's `pfTables*`**: 533 of `morpheus`'s 3,291 series.
  - No rule, dashboard, test or script named any of the metrics removed. Series
    counts are from the live Prometheus on 2027-01-01, before the change.
  - The samples already stored, the key among them, are not purged: they age out
    at the 30-day retention, and encrypted backups hold them until those rotate.
    [`security.md`](../security.md#known-exposure) records it.
