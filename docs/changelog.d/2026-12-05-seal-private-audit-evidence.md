- **A private audit finding now keeps its evidence, sealed.** The weekly
  audit writes the evidence to `.audit-private/<id>.md`;
  `scripts/seal-audit-evidence.sh` encrypts it with age to the recipient in
  `.github/audit-evidence-recipient` and deletes the plain text before
  anything is packaged, and audit-private-sync in Gerrrt/audit-sync decrypts
  it into the finding's Lemmiwinks issue in place of "detail to be added"
  ([ADR-0185](../adr/0185-seal-private-audit-evidence-with-age.md), amending
  [ADR-0166](../adr/0166-open-pending-private-findings-from-lemmiwinks.md)).
  The `audit-patch` artifact is now kept 30 days.
  The recipient is the owner's post-quantum `age1pq1…` key, so both
  workflows build age v1.3.1 with `go install` instead of apt's 1.1.
