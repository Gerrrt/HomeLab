- **An OOM kill on a lab guest now raises an alert, `HostOomKill`.** Lab guests
  push to `alexander`'s Prometheus, and every OOM rule was the estate's, so a
  container killed at its `mem_limit` there restarted with nothing said. Not
  deployed yet.
  - **It is not a copy of the estate's `ContainerOomKilled`.** That reads
    cAdvisor's `container_oom_events_total`. On `fenrir`, moved to `overlay2`
    the same day, the series exists for every container, but
    throwaway containers OOM-killed on purpose left it at 0 while their
    cgroup's own `oom_kill` read 1. The likely cause is that cAdvisor counts kills from
    `/dev/kmsg`, which the Alloy container does not have. A copy could never
    have fired.
  - **It reads `node_vmstat_oom_kill`**, as `NasOomKill` does for `smaug`. One
    of those kills moved it from 2 to 3. It names the guest and not the container;
    the guest's kernel log has the rest. It needs no cAdvisor series, so `odin`
    and `eden` need no storage driver switch to be covered. Both read
    `overlayfs` from `docker info` on 2026-12-30, a store cAdvisor cannot read.
  - **Not checked:** whether `ContainerOomKilled` can fire on the estate's own
    hosts. Their Alloy runs with the same restrictions.
