- **The capacity report's pool row counts the quota datasets too.** Its
  second run on `prometheus`, after the disk table went to one row per disk,
  read `erebor` as 0% used of 15,558 GiB: the pool row summed only the
  datasets that share the pool's free space, and left out the two with a
  quota, though their data is the pool's. `erebor/pbs` alone held about
  620 GiB. The row now sums every mounted dataset's used, and the quota
  datasets keep their own rows and dates as before.
