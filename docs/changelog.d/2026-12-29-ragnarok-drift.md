- **The documents about `ragnarok` catch up with the guest, and Docker is off it
  again.** A read of it on 2026-12-29 found Docker back, forwarding on, and four
  documents behind the guest.
  - Docker had been removed on the morning of 2026-12-15 and was reinstalled that
    afternoon by the dotfiles bootstrap, whose package list has `docker.io`. Its
    daemon had set IPv4 forwarding to `1`, between the range bridge and VLAN 30,
    with Docker's own `FORWARD` drop policy the only thing blocking it. Docker is
    purged and forwarding reads `0`. The bootstrap now skips `docker.io` on this
    host ([dotfiles-Offense#418](https://github.com/dotgibson/dotfiles-Offense/pull/418)).
    `finish-attack-vm.sh` had not been rerun from `phoenix` when this was written.
  - [`build-the-playground.md`](../runbooks/build-the-playground.md) and
    [`build-gjallarhorn.md`](../runbooks/build-gjallarhorn.md) said Sliver runs on
    `ragnarok`. The rebuild of 2026-12-11 removed it, and only Kali's package is
    there, with no service. Both now say so. The install steps are unchanged.
  - `build-the-playground.md` said the address is not reserved, and
    [`network.md`](../network.md) that it comes from the pool. It is a
    reservation at `10.0.30.32`, below the pool.
  - [`systemd/README.md`](../../systemd/README.md) said every Packer-built guest
    keeps UTC. `ragnarok` has been on `America/Los_Angeles` since 2026-12-13.
