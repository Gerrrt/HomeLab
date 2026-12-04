- **`network.md`'s Skids pool rows say pool, and the fourth HomePod is in the
  table.** With the gate on `morpheus` updated, `network-inventory` read the
  firewall for the first time on 2026-12-04 and failed on six addresses on
  VLAN 20. Five, `.101`, `.103`, `.104`, `.107` and `.108`, are pool
  addresses answering with a prefix another row already lists: leases that
  moved. The sixth, `10.0.20.24`, is the HomePod reservation the 2026-11-13
  audit found, in the notes and in no row. The seven pool rows now give no
  address, as `mobile-01`'s does, so a moved lease is not a finding and a new
  device in the pool is left to the unknown-device rules
  ([ADR-0157](../adr/0157-diff-the-firewalls-neighbours-against-network-md.md)).
  A prefix names a vendor, not a device, so which unit holds which lease was
  not confirmed.
  The diagram follows: four speakers, and no address on `alarm-hub`.
