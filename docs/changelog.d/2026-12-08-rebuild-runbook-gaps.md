- **The lab-domain rebuild names three steps it had left to memory, before the
  first Phoenix drill.** Found while walking the drill through on paper, each
  of them would have been a step done by hand, and so a finding
  ([`run-the-phoenix-drill.md`](../runbooks/run-the-phoenix-drill.md) §1):
  the rebuild's password snippet appended a second `LAB_ADMIN_PASSWORD` and
  `LAB_DSRM_PASSWORD` pair instead of replacing the first, so the page's own
  check printed `NOT ok`; step 6 said to remove the six Wazuh agents but not
  how, and now looks them up by name and removes them by ID; and nothing after
  the apply re-pinned the new guests' host keys, so step 8 would have been
  refused with `REMOTE HOST IDENTIFICATION HAS CHANGED`. Step 7 now ends with
  `scripts/lab-known-hosts.sh`
  ([`build-the-lab-domain.md`](../runbooks/build-the-lab-domain.md#rebuild-from-the-pipeline)).
