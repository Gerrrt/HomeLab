---
name: verify-cloud
description: Verify this cloud environment with the runbook's prompt and record the run.
disable-model-invocation: true
---
1. Read docs/runbooks/verify-the-cloud-environment.md, section "The prompt". The runbook is the
   only copy of the prompt; this skill does not restate it.
2. Carry out that prompt exactly as written: every check in order, its ground rules, its
   PASS/FAIL/NOT RUN table and totals.
3. Its last step records the run through a PR. Do that, changing nothing else.
