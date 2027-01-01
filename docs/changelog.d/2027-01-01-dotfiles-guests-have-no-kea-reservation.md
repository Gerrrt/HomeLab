- **The three hand-made dotfiles guests have no Kea reservation.** The entry of
  the same day that documented `dot-bazzite`, `dot-void` and `dot-freebsd` left
  open whether `10.0.30.87`–`.89` were reserved or set in the guest. The
  firewall's configuration, read on 2027-01-01, holds no reservation for them,
  so each address is set in the guest. [`network.md`](../network.md) now says
  so, and that no backup job selects them.
  [`test-the-dotfiles-layers.md`](../runbooks/test-the-dotfiles-layers.md) says
  that its removal steps do not apply to them either.
