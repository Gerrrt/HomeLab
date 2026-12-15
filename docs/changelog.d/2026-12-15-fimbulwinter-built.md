- **`fimbulwinter` is built.** The range's BloodHound CE guest (VMID 131,
  `10.0.30.31` on `gandalf`) is up and always on, running
  [`stacks/bloodhound`](../../stacks/bloodhound) as its own instance, and
  `ragnarok`'s `bh-autoingest` ships every collector zip to it: a test run
  cleared the graph, uploaded and ingested end to end
  ([ADR-0213](../adr/0213-give-the-range-its-own-bloodhound-guest-and-ship-zips-to-it.md),
  [`build-fimbulwinter.md`](../runbooks/build-fimbulwinter.md)). Found and
  fixed on the way: `ragnarok` carried a stray `Docker` install that turned
  forwarding back on at boot, which `finish-attack-vm.sh` refused until it was
  purged.
