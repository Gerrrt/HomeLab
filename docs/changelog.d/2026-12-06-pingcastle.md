- **A PingCastle health check of the lab domain, held to the weakness
  tags.** `ansible/pingcastle.yml` runs one health check on the PDC from a
  release pinned by sha256 in `ansible/pingcastle.json`, fetches the XML
  report to `phoenix` and removes everything it copied.
  `scripts/pingcastle_report.py` summarises a report, diffs two, and asserts
  one against the tags that were on: each tag's rules must be raised, and
  every rule raised must be explained by a tag or accepted with a reason. Six
  tags are mapped to a rule, and four are listed as not rated, with why.
  [ADR-0193](../adr/0193-rate-the-lab-domain-with-pingcastle-against-the-weakness-tags.md),
  [`rate-the-lab-domain-with-pingcastle.md`](../runbooks/rate-the-lab-domain-with-pingcastle.md).
  Not yet run; [#2136](https://github.com/Gerrrt/HomeLab/issues/2136) stays
  open until the first clean run is recorded.
