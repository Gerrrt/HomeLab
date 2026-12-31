- **`ContainerOomKilled` could not fire, on any host, and now reads the kernel's
  log.** It watched cAdvisor's `container_oom_events_total`. cAdvisor counts
  kills by reading `/dev/kmsg`, and Alloy's container has no such device: when
  the open fails, cAdvisor turns OOM detection off and goes on exporting the
  series at 0. This settles what the 2026-12-30 entry on `HostOomKill` left as
  "not checked". The estate's agents have the restrictions of the
  one on `fenrir`, where three real kills left the counter at 0.
  - **The rule is now a Loki rule under the same name.** It reads the
    kernel's `oom-kill:` line from the journal, which every estate Docker host
    already ships, so no agent gains a device or a capability. Its tests use the
    lines `fenrir` logged for those three kills.
  - **It names the container by id, not by name.** The kernel knows nothing
    else. `docker ps -a | grep <id>` has the name, unless the container has been
    recreated since.
  - **The old rule had a passing unit test.** The test supplied a counter that
    moved, which is the part that never happens.
  - The *OOM kills (24h)* panel on the Docker Containers dashboard read the same
    counter, so it always said 0. It reads the same log line now.
  - **What it means for the past:** no alert from this rule never meant no kill.
    The estate's own history has not been searched. Not deployed yet, and not
    seen firing on an estate host.
