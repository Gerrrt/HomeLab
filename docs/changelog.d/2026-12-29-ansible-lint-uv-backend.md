- **`lint.sh` runs ansible-lint when pipx uses its uv backend.** pipx picks uv
  when it finds one, and that backend refuses the `-c` in `--pip-args` that
  holds ansible-lint to phoenix's ansible-core. On the macOS workstation
  ansible-lint was therefore reported as failed without linting anything.
  `lint.sh` now asks pipx which backend it chose and, for uv, hands the same
  two pins to `uv tool run --constraints`. The pip backend's command is
  unchanged, and so are the pins. The Galaxy fallback passes no pip flags and
  already ran on both.
