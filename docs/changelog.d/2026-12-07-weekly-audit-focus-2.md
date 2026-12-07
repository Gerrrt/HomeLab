- **Weekly audit, stacks: the observability README now names the decoy.**
  `stacks/observability/README.md` listed eleven services and did not name
  `opencanary`, which `compose.yaml` runs in the default profile (ADR-0187); it
  now has a row for it, counts twelve, and moves `renderer` and `probe` to
  thirteenth and fourteenth. The rule-file lists add `slo` and `display`, and
  the alloy layout adds `logs.alloy`. The root README said the lab stack has six
  services, and the lab README said the estate has eleven; they say seven and
  twelve. The four "eleven services" comments in `compose.yaml` are outside the
  audit's scope: Refs #2152.
