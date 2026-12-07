- **The lab domain's first BloodHound baseline, every weakness tag off.**
  One SharpHound collection from `carbuncle`, snapshotted and asserted with
  `scripts/bloodhound_paths.py`: all seven tag checks hold (six weaknesses
  absent, the honey account present), and Domain Users has no path to
  Domain Admins. The first assert failed on a path through `LocalToComputer`,
  an edge that grants nothing, so the path query in
  `stacks/bloodhound/paths.json` now follows attack edges only. The script
  now runs on Python 3.9, and the BloodHound runbook no longer says
  `labadmin`'s password on the hand-built endpoints is
  `LAB_ENDPOINT_ADMIN_PASSWORD`.
  [ADR-0191](../adr/0191-diff-bloodhound-snapshots-against-the-weakness-tags.md),
  [the exercise](../exercises/2026-12-07-bloodhound-all-tags-off-baseline.md).
  This recorded run satisfies
  [#2132](https://github.com/Gerrrt/HomeLab/issues/2132).
