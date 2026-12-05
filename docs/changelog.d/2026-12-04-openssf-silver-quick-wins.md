- **The repository works toward the OpenSSF Best Practices Silver criteria.**
  ADR-0171 and `security.md` said a one-maintainer repository could not reach
  Silver because it needs two-person review and a bus factor above one. That
  was wrong: two-person review is a Gold criterion, and a bus factor of two is
  a SHOULD at Silver.
  [ADR-0178](../adr/0178-work-toward-the-openssf-best-practices-silver-criteria.md)
  amends ADR-0171, and `.bestpractices.json` now answers all 55 Silver
  criteria. The written ones are done: a code of conduct (Contributor
  Covenant 2.1), [`GOVERNANCE.md`](../../GOVERNANCE.md) with the roles and
  their duties, the coding standards in `CONTRIBUTING.md`, the steps after a
  vulnerability report in `SECURITY.md`, and an
  [assurance case](../assurance-case.md). Silver is not held yet. Eight MUSTs
  are answered Unmet until they are done: `access_continuity`,
  `crypto_weaknesses`, `test_statement_coverage80`,
  `regression_tests_added50`, `build_repeatable`, `dependency_monitoring`,
  `crypto_certificate_verification` and `crypto_verification_private`.
