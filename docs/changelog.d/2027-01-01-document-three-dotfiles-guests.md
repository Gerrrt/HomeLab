- **Three dotfiles guests are written down.** The daily network inventory check
  ([ADR-0157](../adr/0157-diff-the-firewalls-neighbours-against-network-md.md))
  failed on 2027-01-01 because `10.0.30.87`, `.88` and `.89` answered and
  [`network.md`](../network.md) held none of them. They are `dot-bazzite`
  (187), `dot-void` (188) and `dot-freebsd` (189), made by hand on `Saruman` on
  2026-12-30 and 2026-12-31. `network.md`,
  [`architecture.md`](../architecture.md), the network diagram and
  [`test-the-dotfiles-layers.md`](../runbooks/test-the-dotfiles-layers.md) now
  list them, and say that they are not in `tofu/` and have no Kea reservation.
  Nothing on the guests or the firewall was changed.
  - `.88` and `.89` are named in `Saruman`'s own journal. `.87` is matched to
    `dot-bazzite` by elimination: it was the one new guest left, and its VMID
    fits.
