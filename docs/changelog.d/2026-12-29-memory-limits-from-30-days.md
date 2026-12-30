- **Three memory limits now rest on thirty days of readings.** cAdvisor's
  `container_memory_working_set_bytes`, peak over 30 days, read on 2026-12-29:
  - **Loki** goes from 1536M to 1024M. Its peak was 521 MiB. The old limit was
    sized for the log flood of 2026-08-29, whose cause was fixed on 2026-09-04
    (#286). Another flood that size, 1015 MiB of RSS, would probably get Loki
    killed.
  - **Wealthfolio** goes from 512M to 256M. Its peak was 59 MiB.
  - **`probe`** had no limit and gets 1536M. Its peak was 543 MiB, and the
    kernel's own peak for the container rebuilt that day was 461 MiB after 13
    hours. `ContainerNearMemoryLimit` can now see it.
  - **Zeek** stays at 2048M. The lab's Prometheus keeps no per-container series for
    `fenrir`, and Zeek's `VmHWM` was 301 MiB over 21 hours, too short a window
    to cut from.
  - `make up` and converge do not start `probe`'s profile, so its limit applies
    only once a person recreates it
    ([`enable-the-login-journeys.md`](../runbooks/enable-the-login-journeys.md#after-a-change-merges)).
