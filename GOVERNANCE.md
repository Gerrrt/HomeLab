# Governance

How decisions are made in this repository, who makes them, and what each
role must do. It is short because the project is small: one maintainer, run
in the open, configuring one home network.

## The model

**One maintainer decides.** This is a single-maintainer project, sometimes
called a benevolent-dictator model. The maintainer makes every final
decision, and the rules below are how those decisions are made visible and
held to account.

- **A decision of lasting consequence is an ADR.** Architecture, placement,
  what is bought, what is accepted as a residual risk: each is written as an
  architecture decision record in [`docs/adr/`](docs/adr), with the options
  weighed and the consequences. An accepted ADR is never edited. A changed
  decision is a new ADR that supersedes or amends it
  ([ADR-0001](docs/adr/0001-record-architecture-decisions.md),
  [ADR-0115](docs/adr/0115-mark-partial-supersession-with-a-note-and-check-the-back-links.md)).
- **Every change is a pull request.** `main` takes nothing else. A pull
  request merges only once the required checks pass, and a change to a risky
  path also waits for the maintainer's `human-read` label, the mark of having
  read the diff
  ([ADR-0175](docs/adr/0175-hold-risky-pull-requests-for-the-owners-human-read-label.md)).
  [`CONTRIBUTING.md`](CONTRIBUTING.md) says what a change must carry.
- **Work is tracked in the open.** Issues hold what is wanted and why;
  [milestones](https://github.com/Gerrrt/HomeLab/milestones) and
  [`docs/roadmap.md`](docs/roadmap.md) hold the order.

**Disagreement goes on the issue or the pull request.** Anyone may argue for
a different answer there, with evidence. The maintainer decides, and says
why. If the answer changes a recorded decision, the new reasoning becomes an
ADR, so the disagreement and its outcome stay on the record.

## Roles

| Role | Who | Responsibilities |
| --- | --- | --- |
| **Maintainer** | [@Gerrrt](https://github.com/Gerrrt), the repository's owner | Decides and records decisions as ADRs. Reviews and merges every pull request. Reads each risky pull request and is the only one who adds `human-read`. Triages issues. Receives and handles vulnerability and conduct reports ([`SECURITY.md`](SECURITY.md), [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md)). Holds the age keys that decrypt `secrets/`. Keeps the [OpenSSF Best Practices](https://www.bestpractices.dev/projects/17454) entry true. |
| **Technical second** | Named on the household's printed break-glass card, not here ([`docs/security.md`](docs/security.md#what-this-repository-deliberately-does-not-publish)) | Holds an age recipient of their own, so the secrets survive the maintainer ([`successor-handover.md`](docs/runbooks/successor-handover.md)). Takes the estate over, or hands it to someone who can, if the maintainer cannot continue. Holds no GitHub role yet, so they cannot yet merge here; see *Continuity*. |
| **Contributor** | Anyone with a GitHub account | Opens issues and pull requests. A pull request is held to the same rules as the maintainer's own ([`CONTRIBUTING.md`](CONTRIBUTING.md)) and follows the [code of conduct](CODE_OF_CONDUCT.md). Reports a vulnerability privately, never in a public issue. |
| **Automation** | Dependabot, the scheduled workflows, and AI coding sessions | Proposes changes as pull requests and files issues, under the same required checks as anyone. None of them merges a risky change or adds `human-read`. What each workflow does is in [`.github/OVERVIEW.md`](.github/OVERVIEW.md). The working rules for an AI session are in [`CLAUDE.md`](CLAUDE.md). |

## Continuity

If the maintainer is gone, the estate's own path is
[`docs/runbooks/successor-handover.md`](docs/runbooks/successor-handover.md):
what to read first, what breaks on its own, and how the secrets are
recovered through the technical second's key.

The GitHub project does not yet have that path. Nobody but the maintainer can
merge a pull request, close an issue or edit the badge entry, so the
OpenSSF `access_continuity` criterion is answered Unmet in
[`.bestpractices.json`](.bestpractices.json) until someone else holds a role
that can
([ADR-0178](docs/adr/0178-work-toward-the-openssf-best-practices-silver-criteria.md)).
