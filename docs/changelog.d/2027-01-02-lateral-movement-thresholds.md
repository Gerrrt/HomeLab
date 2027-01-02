- **The lab, guest and media lateral-movement alerts are set from real
  traffic.** All three warned on more than 10 blocked lines in ten minutes, a
  number chosen with no baseline (audit finding F0175). The owner replayed
  each rule's own expression, `sum by (interface)` with its `for: 5m`, over
  the 30 days of lines Loki held on 2027-01-02. They would have fired 126
  times: Lab 8, Guest 67, Media 51.
  - **Guest counts destinations now.** Ordinary devices on the guest network
    retry a few addresses in the house, up to 286 lines in ten minutes but
    never at more than 8 distinct destination:port pairs, so no line count
    works. `GuestAttemptedLateralMovement` has the IoT rule's two arms: more
    than 10 pairs, or more than 400 lines. A guest trying ten targets or
    fewer, below that volume, no longer warns; it is still blocked and logged.
  - **Lab stays at 10** and leaves out `7680/tcp` from the lab to Hicks:
    Windows Delivery Optimization, five of its eight.
  - **Media stays at 10** and leaves out `mediatv`'s retries at the Hue
    bridge on 80 and 443 and at `eero-trusted-1` on 80, 49 of its 51. The
    other two were segmentation proofs.
  - By the same reading the new rules would have fired 6 times: Lab 3, Guest
    1, Media 2. That is worked out from the flows, not replayed.
  - What reached the phone in those weeks is not confirmed: ntfy keeps twelve
    hours and Loki's ruler writes no `ALERTS`. Only the proof of 2026-12-08 is
    recorded as having paged.
  - A segmentation proof still trips all four alerts, by
    `segment_proof.py --check`. Each rule has fixtures either side of its
    number and of what it leaves out. Closes
    [#2384](https://github.com/Gerrrt/HomeLab/issues/2384).
