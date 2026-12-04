- **The weekly audit is scanned for secrets before it publishes.** After
  Claude finishes, `scripts/prepare-audit-scan.sh` decodes the execution
  transcript, and gitleaks scans it with the patch and `pr-body.md`, using the
  same image and rules as CI's secret scan. A finding fails the job before
  the artifact is uploaded or the summary shows `pr-body.md`, so no pull
  request opens. Each run first proves gitleaks catches a planted token.
  Nothing has run it yet: the next Monday audit is the first
  ([ADR-0174](../adr/0174-scan-the-audits-transcript-before-it-publishes.md)).
