- **A patch ring now records what each run left behind, and the alerts read
  that.** SecurityUpdatesPending fired for alexander on 2026-12-12 although
  every weekly run had worked: on a weekly ring the count of pending security
  updates never reaches 0, because new ones are published between runs. After
  each run, `homelab-ring-record` (written by `configure-patching.sh`) saves the
  security updates still pending. Two new alerts read it:
  SecurityUpdatesMissed, when a run left one uninstalled, and
  PatchRingRunOverdue, when no run has finished in the ring's period plus a
  day. SecurityUpdatesPending now covers only hosts with no ring record. Each
  ring host needs `sudo scripts/configure-patching.sh --install` again, and
  agent hosts need their collectors reinstalled.
