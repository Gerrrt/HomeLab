- **The containers' swap limit did not survive a `systemctl daemon-reload`, and
  a drop-in now holds it.** Every limited service sets `memswap_limit` equal to
  `mem_limit`, so that it cannot swap (#114). runc 1.5.2 writes that 0 into the
  container's cgroup and does not tell systemd, whose next reload puts back
  `max`. On 2026-12-30 nine of `prometheus`'s twelve limited containers had lost
  it, after `install-host-units.sh --install` reloaded systemd the day before.
  The three that still had it had started since. Peak swap over the 30 days
  before was 121 MiB for Grafana, 82 for speedtest-tracker, 71 for Loki and 46
  for Prometheus, on an unencrypted `/swap.img`. This corrects
  the 2026-12-23 entry on the dated history that left `security.md`, which said each default service has `memory.swap.max = 0`: true when a
  container starts, and not after a reload.
  - `systemd/host/docker-.scope.d/10-homelab-no-swap.conf` sets
    `MemorySwapMax=0` for every `docker-<id>.scope`, `probe` included.
    `make install-host-units` installs it on `prometheus` and `trinity`, and
    `install-host-units.sh --check` fails there until it is in place.
    `--prove-swap` showed both the loss and the fix on a throwaway scope.
  - It is not on the other Docker hosts, which do not use that installer.
    `wiki-app` on `oracle` peaked at 168 MiB of swap in the same 30 days.
