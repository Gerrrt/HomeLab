- **`build-fimbulwinter.md` §1 now expects the build's red ending.** The
  first run of template 901 on `gandalf` made the template, then stopped on
  `403 Permission check failed (/storage/local, Datastore.Allocate)` while
  deleting its `cidata` seed. That privilege was revoked on `gandalf` by
  decision, and the seed holds only `phoenix`'s public key, so the runbook
  now has the template checked with `qm config 901` and the seed removed by
  hand with `pvesm free`, in place of the step's earlier guess that the
  build would stop on writing to `local`.
- **`scripts/prepare-bloodhound-guest.sh`** does `build-the-bloodhound-guest.md`
  §2's data disk and §3's installs in one re-runnable file, so
  `build-fimbulwinter.md` §4 is two lines from `phoenix` instead of a pointer
  to another guest's runbook. §4 also spells out the reboot that cloud-init's
  first boot needs, and §2 reboots `ragnarok` to take its reservation rather
  than releasing the lease under the session typing it.
