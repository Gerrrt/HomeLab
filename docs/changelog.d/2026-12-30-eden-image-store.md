- **`eden` is off Docker's containerd image store too, so its containers have
  memory series.** `docker info` read `overlayfs`, the fault `fenrir` had. It
  was switched on 2026-12-30 and reads `overlay2`; its local cAdvisor endpoint
  names all five BloodHound containers.
  [`build-the-bloodhound-guest.md`](../runbooks/build-the-bloodhound-guest.md)
  §3 now checks the driver. No memory limit changed.
  - **`odin` read `overlayfs` the same day and has not been switched.** Its
    containers have no memory series until it is.
  - **A correction to `2026-12-30-fenrir-image-store.md`**, which says
    `fenrir`'s containers have "memory and OOM series". The OOM series exists
    but does not count: `container_oom_events_total` stayed at 0 through three
    real container OOM kills on `fenrir` that day, while the kernel's
    `oom_kill` counter read 3. The switch is for memory history only.
