- **The wall says where a problem is and what to do.** The alert list on the
  office wall groups what fires by host, worst first, and each row names the
  host, the alerts, the oldest age and a "Do:" line with the first step. A
  node tile whose host has an alert turns amber, or red for a critical, and
  names the alert. The critical takeover adds the first step and the title
  of the runbook section to open. All of it comes from
  `stacks/sensitive/wall/alert-guide.json`, a static file beside the page,
  so the reader token still runs fixed queries only (ADR-0067). The fixed
  question `/api/q/critical_since` became `/api/q/alert_since`, which also
  answers for warnings, so every row can carry an age.
