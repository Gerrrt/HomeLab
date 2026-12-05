# ADR-0171: Hold the repository to the OpenSSF Best Practices passing criteria

**Status:** Accepted · 2026-12

> [!NOTE]
> **Silver is reachable, 2026-12-04.**
> [ADR-0178](0178-work-toward-the-openssf-best-practices-silver-criteria.md)
> amends *Passing level only*: two-person review is a Gold criterion, and a
> bus factor of two is a SHOULD at Silver, so one maintainer does not rule
> Silver out. The rest of this ADR is unchanged.

## Context

OpenSSF Scorecard already scores this repository every week
(`scorecard.yml`). Scorecard is a machine reading of the repository's
settings and files. The OpenSSF Best Practices badge, at bestpractices.dev, is
the other half: a self-assessment against 67 passing-level criteria, each
answered with a status and the evidence for it, published on a public page
that anyone can read and question.

Most of the passing criteria were already met when this was weighed: a FLOSS
licence, a public tracker, a private vulnerability-reporting route, CI that
runs a test suite and linters on every pull request, static analysis, and
secrets kept out of the tree. Two were not: nothing told an outside
contributor how a change is made or what it must carry, and the policy that
new behaviour ships with a test was practised but written down only in
`CLAUDE.md`.

The badge site reads proposed answers from a `.bestpractices.json` at the top
of the repository when a project is added or re-assessed. A project is
registered and edited only by its owner, signed in to the site with GitHub.

Two other shapes were weighed:

- **Scorecard alone.** No new file, but Scorecard cannot see a written test
  policy, a disclosure process or how a reported vulnerability is handled,
  and those are the criteria an outside reader asks about first.
- **Answer the form by hand and commit nothing.** The answers would then live
  only on the badge site, where a pull request that changes a fact behind one
  cannot change the answer with it.

## Decision

**The repository meets the OpenSSF Best Practices passing criteria, its
answers to them are committed in `.bestpractices.json`, and its badge is shown
once the project is registered.**

- **The answers.** `.bestpractices.json` holds a status and a justification
  for each of the 67 passing criteria, with a link to the evidence where
  there is a file to link. It is a current-state document: a change that makes
  an answer untrue changes the answer in the same pull request.
- **The gaps closed.** `CONTRIBUTING.md` states how a change is made and what
  it must carry, including the test policy, for the `contribution`,
  `contribution_requirements` and `tests_documented_added` criteria.
- **Releases.** None. The estate is continuously delivered: `converge`
  deploys a commit on `main` once CI has passed it, so the version is the
  commit SHA, and the release-note and version-tag criteria are not
  applicable. `docs/changelog.md` stays the human-written record.
- **Registration.** The owner adds the project on bestpractices.dev, reviews
  each proposed answer there, and puts the badge in `README.md` and
  `TRUST.md` ([#2027](https://github.com/Gerrrt/HomeLab/issues/2027)). A
  cloud session cannot do this: it holds no sign-in to the site.
- **Passing level only.** Silver asks for two-person review and a bus factor
  above one, which a one-maintainer repository cannot honestly claim.

## Consequences

- **A public, criterion-by-criterion claim** that anyone can check against the
  repository, beside Scorecard's automated one.
- **Two answers are judgements a reviewer could read differently.**
  `version_unique` is met by the commit SHA, as the badge project's own entry
  answers it. `vulnerabilities_fixed_60_days` is met for the repository's own
  code, while third-party images carry fixable CVEs that `cve-scan.yml` keeps
  an issue open for until their publishers ship a fix. Both justifications
  say so.
- **Four answers are Unmet, none of them required for passing.**
  `version_semver` and `version_tags` (suggested; no releases),
  `build_floss_tools` (Packer, which builds the lab templates, is under the
  Business Source License) and `crypto_weaknesses` (SNMPv3 authenticates with
  HMAC-SHA-1). Each is a SHOULD or a SUGGESTED, and each justification names
  the exception rather than claiming it away.
- **One more file to keep true**, and nothing checks it automatically: the
  site re-reads it only when the owner saves a section with its re-assess
  button.
- **The site can lose the badge on its own.** It re-checks some answers, such
  as whether the project is maintained, and a lapse shows on the badge.
