- **The dev workstations had no network from 2026-12-24 to 2026-12-29.**
  `devbox-linux` and `devbox-win` ran the whole time but had no IPv4 address,
  because `Saruman`'s `eno3`, the only uplink of `vmbr2`, had no link. No other
  guest uses that bridge.
  - **It began with the RAM install**
    ([`2026-12-24-saruman-256-gb.md`](2026-12-24-saruman-256-gb.md)), whose
    count of guests running again did not show it. From that boot on, each
    devbox received almost exactly what the other sent, and nothing from Hicks.
  - **The likely cause is the orange cable put back in the wrong port.**
    `neo`'s `ether8` came back up after the install while `eno3` did not. Which
    port it was in was not recorded.
  - **Both recovered without a reboot** once the link was back, at their
    reserved addresses, `10.0.50.30` and `10.0.50.31`. Logging in to them was
    not tested.
  - **It also made a full `tofu plan` take 15 minutes,** nearly all of it spent
    on these two guests. With their addresses back it takes 8 seconds.
