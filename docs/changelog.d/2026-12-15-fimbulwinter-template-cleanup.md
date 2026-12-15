- **`build-fimbulwinter.md` §1 now expects the build's red ending.** The
  first run of template 901 on `gandalf` made the template, then stopped on
  `403 Permission check failed (/storage/local, Datastore.Allocate)` while
  deleting its `cidata` seed. That privilege was revoked on `gandalf` by
  decision, and the seed holds only `phoenix`'s public key, so the runbook
  now has the template checked with `qm config 901` and the seed removed by
  hand with `pvesm free`, in place of the step's earlier guess that the
  build would stop on writing to `local`.
