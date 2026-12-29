- **`garuda` was compared with the repository, read-only, and one runbook
  corrected.** Its two containers match `stacks/analyst/compose.yaml`, digests
  and settings both, and it has no converge, as intended.
  - It runs Docker without `homelab-prune-images`, as `eden` did.
    [`schedule-maintenance.md`](../runbooks/schedule-maintenance.md) now says so.
    Whether `garuda` should take the timer is open.
  - That runbook also said anonymous volumes come only from work on the
    monitoring host. `garuda` held nine unused ones, so it now says "mostly".
  - Its `homelab-patch-state` script and units are the copies of 2026-10-10,
    older than the repository's. Nothing on the host was changed.
