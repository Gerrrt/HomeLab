- **`fenrir` keeps the operator's dotfiles tooling and Claude, by decision.**
  The dotfiles bootstrap ran there on 2026-12-29, and the hourly appliance
  check then failed `users`, `user_units`, `apt_sources` and `home_size`. The
  tooling stays, so the check and the documents change instead. This replaces
  the 2026-11-17 decision that `fenrir` holds nothing but the sensor.
  - `collect-appliance-state.sh` now allows `zsh` as the login shell, the
    `atuin-daemon` user unit, the 1Password and Charm apt sources, and a
    `$HOME` of up to 4096 MB, from 512. It measured 2755 MB that day. Any
    other shell, unit, source or listener still fails.
  - The cost is accepted in [`security.md`](../security.md): whoever takes the
    sensor also gets what the tooling is signed in to, Claude's login included.
  - Not yet on the guest when this was written. The installed collector is
    older than the repository's, so the four checks read 0 until
    `install-agent-collectors.sh --only appliance-state` runs from Hicks.
