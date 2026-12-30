- **`network.md` says what `dot-alpine` is waiting for.** It said the guest
  stays on Alpine 3.24 until template 907 is rebuilt. 907 was rebuilt with
  Alpine 3.25 on 2026-12-22, and `dot-alpine` was not re-cloned
  ([`test-the-dotfiles-layers.md`](../runbooks/test-the-dotfiles-layers.md)).
  Read on 2026-12-30, the guest runs 3.24.2, and the re-clone is all that is
  left. No guest was changed.
