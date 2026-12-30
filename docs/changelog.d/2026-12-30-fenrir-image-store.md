- **`fenrir` is off Docker's containerd image store, so its containers have
  memory and OOM series.** Before, `docker info` said `overlayfs`, there was no
  `/etc/docker/daemon.json`, and `sensor-alloy` logged `unable to create
  containerd client`: its cAdvisor returned `container_memory_rss` and
  `container_oom_events_total` for `id="/"` alone. The guest was built before
  `build-the-lab-guest.md` §3 wrote `daemon.json` ahead of Docker.
  - Switched on 2026-12-30. `docker info` reads `overlay2`, and the local
    cAdvisor endpoint names all three containers, `sensor-zeek` included.
  - Zeek captured nothing for about 40 seconds, from 04:29:10 to 04:29:50 UTC.
  - [`build-the-sensor-guest.md`](../runbooks/build-the-sensor-guest.md) §4 now
    checks the driver, gives the switch with an image prune before it, and
    checks that cAdvisor names `sensor-zeek`.
  - No memory limit changed. The history to size `sensor-zeek`'s from starts
    on this date.
