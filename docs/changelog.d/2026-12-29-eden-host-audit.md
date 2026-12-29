- **`eden` was compared with the repository, and three pages were wrong about
  it.** Its five containers match `stacks/bloodhound/compose.yaml` by image
  digest and by Compose's config hash, its patch ring passes `--check`, and it
  runs no converge, by design.
  - **Fixed on the host:** the checkout was 54 commits behind `main`, none of
    them touching a file the stack uses, and is now current. `sops` was 3.9.4
    and is now the pinned release, checked against `SOPS_SHA256`.
  - **Fixed in the docs:** `systemd/README.md` and `schedule-maintenance.md`
    said an agent host has no checkout, and `eden` runs its stack from one.
    Both also read as if every Docker host had `homelab-prune-images`. `eden`
    did not, and `build-the-bloodhound-guest.md` §6 never installed it. It has
    the step now.
  - **Still to do, from Hicks:** install `prune-images` on `eden`, and
    re-install `patch-state`, whose copies there differ from `main`'s in
    comments and usage text only.
