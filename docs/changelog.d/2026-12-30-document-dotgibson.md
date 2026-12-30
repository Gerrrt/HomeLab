- **`dotgibson` is written down.** VMID 199 on `Saruman` was the one guest the
  read of both hypervisors on 2026-12-30 found in neither `tofu/guests.tf` nor
  [`network.md`](../network.md). It boots the dotgibson live ISO to test it, and
  was made by hand on 2026-12-27. `network.md` now says so, says why it stays
  out of OpenTofu, and keeps it off `10.0.30.99`, which three template builds
  use. Nothing on the guest was changed.
