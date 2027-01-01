- **The LAPS and gMSA over-read weaknesses were proven end to end on the lab.**
  Signing in as the over-broad reader accounts and reading a computer's
  LAPS-managed local-admin password and a gMSA's managed password fired Wazuh
  rules 100129 and 100130 live on the 5.0 estate — each naming the reader, each
  carve-out (`Administrator`, `RAMUH$`) staying quiet. First lab confirmation of
  both rules, previously replay-only, and the first exercise to drive the
  read-audit path on the domain head
  ([exercise](../exercises/2027-01-01-laps-gmsa-read.md),
  [ADR-0229](../adr/0229-manage-labadmin-with-laps-and-give-ramuh-a-gmsa-each-with-a-reader-switch.md)).
  This completes [#2412](https://github.com/Gerrrt/HomeLab/issues/2412), the
  first of the ordered red-team additions
  ([ADR-0226](../adr/0226-order-the-red-team-additions-to-the-lab.md)).
