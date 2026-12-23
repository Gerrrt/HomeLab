# Making a change

The repository is run by one maintainer, and pull requests from anyone are
held to the same rules as the maintainer's own. The full rules are in
[`CONTRIBUTING.md`](https://github.com/Gerrrt/HomeLab/blob/main/CONTRIBUTING.md);
this is the path through them.

## Before you start

- **Report a vulnerability privately.** A weakness, a leaked credential or a
  misconfiguration goes through a
  [draft security advisory](https://github.com/Gerrrt/HomeLab/security/advisories/new),
  never a public issue. [Security and privacy](security-and-privacy.md) has
  more.
- **Anything else is an issue**, on the bug form or the change form.
- **Start from a fresh `main`.** The documents move daily, and a branch cut
  from a stale checkout fixes lines that are already fixed.

## The pull request

1. **One change per pull request**, linked to its issue.
2. **Fill in the four sections** of the template: what changed, why, the
   blast radius, and what you actually ran.
3. **Run the checks** from [Getting started](getting-started.md) and say
   which, if any, you skipped.

`main` takes changes only by pull request, squash-merged, once the required
checks pass: lint, configuration validation, the hardened service boots, the
secret scan, and the close-keyword check.

## What a change must carry

- **Tests with new behaviour.** A new checker under `scripts/` ships with a
  `--self-test` and fixtures that fail it. Python line coverage may
  not fall below its recorded floor. A weekly run holds each suite's mutation
  score to its own.
- **Clean lint**, under the published style guide for each language.
- **True documents.** A fact that changes is changed in every current-state
  document that states it, in the same pull request.
- **No secrets** outside the encrypted files.
- **Pinned versions** only in `compose.yaml`, and in a built image's
  Dockerfile `FROM`; prose never pins one.

## Records are never rewritten

Two kinds of document are edited differently:

- **Records**, the changelog, the decision records and the exercise records,
  are never rewritten. A changelog entry is a new file in
  `docs/changelog.d/`. A changed decision is a new decision record that
  supersedes the old one. A correction is a new entry that names the one it
  corrects.
- **Current-state documents**, the README, the network, hardware,
  architecture and security documents, the roadmap and the runbooks, must
  stay true, and are changed whenever a fact changes.

## Close keywords

GitHub closes an issue for a close keyword anywhere in a pull request body or
a commit that lands on `main`, even mid-sentence. So an intended close is its
own sentence that starts with the keyword, and unfinished work is written as
a reference instead. A check fails any pull request whose close keywords sit
in prose.

## The owner's read

A pull request that touches a risky path (the workflows, the branch ruleset,
the secrets, the lab's Ansible and OpenTofu, the AI working rules, or the
gates' own scripts) fails a required check until the owner marks it as read.
That mark is the owner's alone to give.
