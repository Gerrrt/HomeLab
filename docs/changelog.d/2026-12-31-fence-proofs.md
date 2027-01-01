- **The steps that enforce `prometheus`'s host firewall now prove it.**
  [`restore-the-stack.md` §Fence the host](../runbooks/restore-the-stack.md#fence-the-host)
  proved the logging, and later the fence, from a phone on the trusted Wi-Fi.
  `morpheus` has dropped that phone before `prometheus` since 2026-12-10, so
  the first proof could not work and the second passed with the fence off.
  - Both now run from `oracle`, and the fence's from `trinity` too: hosts on
    VLAN 99, which are what the fence is for. A quiet week of log mode counts
    only once the logging is proved.
  - The 10-minute way back and the failure path set `MODE=log` as well as
    stopping the unit. The unit stays enabled, so `MODE=enforce` left in the
    file would have shut the operator out again at the next boot.
  - `add-monitored-device.md` said a VLAN 99 host already reaches the ingest
    ports. It now says a new agent needs its address in the ruleset's `ingest`
    set.
  - Nothing changed on a host. Log mode has run since 2026-12-29, and enforcing
    is still to do. Refs [#2328](https://github.com/Gerrrt/HomeLab/issues/2328).
