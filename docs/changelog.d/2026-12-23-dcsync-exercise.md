- **The DCSync exercise (#1477) ran on the lab, and both of its rules fired.**
  Granting `svc-sync` the two directory-replication rights on the domain head
  raised Wazuh 100105 (twice, one per right); replicating `krbtgt` from
  `ragnarok` with impacket `secretsdump` raised 100106 — its first confirmation
  on the lab — which keys on the one thing that separates the attack from
  housekeeping, that the replicating principal is not a domain controller. Zeek
  on `fenrir` logged the `drsuapi` `DRSGetNCChanges` flow on the span, alongside
  the legitimate DC↔DC replication that shares the wire; Suricata on `morpheus`
  saw nothing, as expected for intra-VLAN-30 traffic that never crosses the
  chokepoint ([ADR-0006](../adr/0006-detect-at-the-chokepoint.md)). That split —
  invisible to the firewall, plain on the mirrored bridge
  ([ADR-0068](../adr/0068-mirror-the-lab-bridge-to-zeek-with-tc-not-open-vswitch.md)) —
  is recorded as accepted-by-design, not a gap; no issue was opened. Rolling the
  weakness back deleted `svc-sync` and revoked its ACEs, and `verify.yml` showed
  the domain clean, but `krbtgt` was replicated during the run: the detection is
  of the touch, not of the exposure that a `krbtgt` rotation (twice) would clear.
  `T1003.006` moves to *seen on the lab* alongside `T1078.002`; the
  [exercise record](../exercises/2026-12-23-dcsync.md) has the detail.
