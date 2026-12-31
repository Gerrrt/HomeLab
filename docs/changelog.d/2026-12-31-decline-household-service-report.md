- **The monthly household service report is declined.**
  [ADR-0162](../adr/0162-hold-household-services-to-objectives-from-their-probes.md)
  had left it as not built.
  [ADR-0239](../adr/0239-decline-the-monthly-household-service-report.md)
  records why: Glance's *Assurance* card already shows each service's error
  budget, `SloErrorBudgetBurning` warns when one is at risk, and a report has
  no reader. Availability older than Prometheus's 30 days stays unrecorded
  ([#2325](https://github.com/Gerrrt/HomeLab/issues/2325)).
