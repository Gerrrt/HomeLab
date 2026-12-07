- **BloodHound snapshots, a diff between collections, and an assertion of the
  weakness tags.** `scripts/bloodhound_paths.py` asks BloodHound CE's API the
  questions in `stacks/bloodhound/paths.json` (Kerberoastable and
  AS-REP-roastable users, unconstrained delegation, DCSync, delegation to
  computers, and any path from Domain Users to Domain Admins) and keeps the
  answers as sorted lines by name. `diff` compares two collections; `assert`
  checks one against the tags that were on, and prints the table for the
  exercise record. Snapshots stay on the Hicks workstation. Its self-test
  drives a stand-in server that checks each request's signature, and fails if
  `paths.json` and `group_vars/all.yaml` name different accounts.
  [ADR-0191](../adr/0191-diff-bloodhound-snapshots-against-the-weakness-tags.md).
  Not yet run against `eden`.
