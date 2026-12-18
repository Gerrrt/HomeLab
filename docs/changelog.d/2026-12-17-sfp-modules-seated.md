- **The two S+RJ10s are in `neo`, and their temperature is scraped and
  alerted on ([#1691](https://github.com/Gerrrt/HomeLab/issues/1691)).**
  Phase 1 §1.2 of
  [`move-the-wan-onto-neo.md`](../runbooks/move-the-wan-onto-neo.md). Both
  modules are genuine (MikroTik, S+RJ10, revision 3.17, EEPROM checksums good)
  and seated in `sfp-sfpplus1` and `sfp-sfpplus2` with no cables, outside the
  bridge. Seated, they read `sfp-module-present: no` at first: the
  2026-11-23 hardening had disabled every unused port, the two cages
  included, and the runbook had no step to enable them. It has one now.
  Enabled, they read 54 and 49 °C within a minute, and 51 and 56 °C two hours
  later, idle and uncabled; SNMP read 57 and 62 °C around the same time. The
  `crs326` SNMP module gains `mtxrOpticalTemperature` (rows 26 and 27, the
  cages' ifIndex) and `ifInErrors`, from a MIKROTIK-MIB fetched at
  RouterOS 7.22's path, because the 2013 copy at the pinned observium commit
  has no optical table. `SwitchSfpModuleHot` warns at 80 °C held for ten
  minutes. The WAN is still on `em0`, and the cutover window waits for the
  alert to be live.
