- **`Saruman`'s memory runs at 2133 MT/s, not 2400.** `dmidecode -t memory`
  reads *Configured Memory Speed: 2133 MT/s* on all eight RDIMMs. The
  E5-2680 v3 supports DDR4 to 2133, so the "trained at 2400 MHz" in
  `hardware.md`'s 2026-11-07 re-read was the sticks' rating as the iLO shows
  it. `hardware.md` and the roadmap's RDIMM row now say so, and record that
  HPE's QuickSpecs keep 2133 at two RDIMMs per channel on v3 CPUs, so the
  eight more RDIMMs on the buy list cost no speed. A fitted stick's label
  reads SK hynix `HMA82GR7AFR8N-UH`, 16 GB 2Rx8, so the buy list now names
  that part.
