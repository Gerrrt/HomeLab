- **`fenrir` exports no per-container metrics, and the sensor runbook now says
  how to fix it.** Read on 2026-12-30: `docker info` says `overlayfs` on
  `io.containerd.snapshotter.v1`, there is no `/etc/docker/daemon.json`, and
  `sensor-alloy` logs `unable to create containerd client`. Its cAdvisor
  endpoint returns `container_memory_rss` and `container_oom_events_total` for
  `id="/"` alone, so `sensor-zeek`'s memory limit has no history to be sized
  from. The guest was built before `build-the-lab-guest.md` §3 wrote
  `daemon.json` ahead of Docker.
  [`build-the-sensor-guest.md`](../runbooks/build-the-sensor-guest.md) §4 now
  checks the driver, gives the switch to `overlay2` with an image prune before
  it, and checks that cAdvisor names `sensor-zeek`. No memory limit changed.
