# ADR-0178: Work toward the OpenSSF Best Practices Silver criteria, and answer each one in the repository

**Status:** Accepted · 2026-12 · amends [ADR-0171](0171-hold-the-repository-to-the-openssf-best-practices-passing-criteria.md)

## Context

[ADR-0171](0171-hold-the-repository-to-the-openssf-best-practices-passing-criteria.md)
held the repository to the passing criteria and stopped there: "Silver asks
for two-person review and a bus factor above one, which a one-maintainer
repository cannot honestly claim." The passing badge was granted on
2026-12-03 ([project 17454](https://www.bestpractices.dev/projects/17454)).

That reason is wrong. A scoping pass on 2026-12-03 read the badge project's
own `criteria/criteria.yml` and found:

- **`two_person_review` is a Gold criterion.** Silver does not ask for it.
- **`bus_factor` is a SHOULD at Silver.** A SHOULD may be answered Unmet with
  a justification, and the badge is still granted. One maintainer is a
  justification, not a disqualification.

So a solo maintainer can reach Silver. What Silver does need is 55 criteria:
some already met, some not applicable to an estate that compiles and ships
nothing, seven that need a short written document, and four MUSTs that are
real work:

- **`access_continuity`.** Someone else must be able to triage issues and
  merge pull requests within a week of losing the maintainer.
  [`successor-handover.md`](../runbooks/successor-handover.md) covers the
  estate and its keys, not the GitHub project.
- **`crypto_weaknesses`.** A MUST at Silver, a SHOULD at passing. SNMPv3
  polling still authenticates with HMAC-SHA-1, because the devices are set
  that way, and the iLO 4 may not offer SHA-2.
- **`test_statement_coverage80`.** Measured at 67% for the Python checkers'
  self-tests on 2026-12-03, with no shell coverage measured at all.
- **`regression_tests_added50`.** Not measured. A sample suggests fewer than
  half of the bugs fixed in six months added a test.

Two other shapes were weighed:

- **Stay at passing.** The reason ADR-0171 gave is false, and leaving it
  standing in a current-state document fails `documentation_current`.
- **Claim Silver once all four MUSTs are done, and write nothing until then.**
  The seven write-ups are cheap, true today, and useful whether or not the
  badge follows. Holding them back buys nothing.

## Decision

**The repository works toward the Silver criteria, and `.bestpractices.json`
answers every one of the 55 alongside the passing ones.**

- **The answers.** Each Silver criterion gets a status and a justification,
  under the same rule as ADR-0171: a change that makes an answer untrue
  changes the answer in the same pull request. Where the Silver criterion
  shares a name with a passing one (`crypto_weaknesses`, `report_tracker`,
  `contribution_requirements`, `tests_documented_added`, `warnings_strict`,
  `static_analysis_common_vulnerabilities`, `dynamic_analysis_unsafe`), the
  one answer serves both.
- **The write-ups.** `CODE_OF_CONDUCT.md` adopts the Contributor Covenant 2.1.
  `GOVERNANCE.md` states the single-maintainer model and each role's duties.
  `CONTRIBUTING.md` names the coding standards. `SECURITY.md` gains the steps
  taken after a report is received. `docs/assurance-case.md` argues why the
  security requirements are met: threat model, trust boundaries, secure
  design and common weaknesses, each pointing to evidence that already
  exists.
- **The four open MUSTs are answered Unmet** with what is missing, until each
  is done. The badge is not Silver until they are, and no answer says
  otherwise.
- **Four more MUSTs are Unmet on a closer reading.** `build_repeatable` and
  `dependency_monitoring`: the packages the `cdrip` and `probe` Dockerfiles
  install on their pinned bases are neither reproducible nor scanned.
  `crypto_certificate_verification` and `crypto_verification_private`:
  Caddy's proxies to Velociraptor's GUI forward authenticated requests over
  TLS they do not verify. Each is smaller than the first four, and each is
  answered with what is missing.
- **`bus_factor` is answered Unmet**, with the justification: one maintainer.
- **`dco` is answered Unmet** for now. Every commit is the maintainer's or an
  automation's; adopting a sign-off would need an enforcing app that only
  the owner can install.

This amends ADR-0171's *Passing level only* clause. The rest of ADR-0171 is
unchanged.

## Consequences

- **The page at bestpractices.dev shows Silver in progress, not granted.**
  The site reads the Silver answers when the owner opens the Silver form and
  saves it with re-assess. A cloud session cannot do that step.
- **Four more files to keep true**: `CODE_OF_CONDUCT.md`, `GOVERNANCE.md`,
  `docs/assurance-case.md` and the new section of `SECURITY.md`. The
  assurance case is a current-state document and points to the threat model
  in `docs/security.md` instead of restating it, so it drifts less.
- **Silver then waits on eight MUSTs.** Four are real work: a GitHub role
  for the technical second, SHA-2 SNMPv3 or another route for the iLO,
  statement coverage to 80%, and evidence that half of fixed bugs add a
  regression test. Four are smaller: pin and scan what the two local
  Dockerfiles install, and verify Velociraptor's certificate at the proxy.
  Each is tracked on its own and none is decided here.
