# ADR-0207: Hold code merges for four hours before a host runs them

**Status:** Accepted · 2026-12

Amends [ADR-0021](0021-converge-on-a-timer-instead-of-deploying-over-ssh.md)
and [ADR-0159](0159-kick-converge-from-a-ci-green-ping.md), which stay as
written.

## Context

Three hosts converge `main` on their own: `prometheus` and `trinity` as their
operator, `smaug` as root ([ADR-0148](0148-converge-smaug-from-a-root-owned-checkout-on-the-pool.md)).
Before a host moves, `converge.sh` checks that the tip carries GitHub's merge
signature and that CI passed. Both prove a commit came through a GitHub
merge. Neither proves the owner made it. Whoever holds the owner's GitHub
session can open and merge a pull request, and since ADR-0159 the hosts apply
it within minutes of CI going green.

The ruleset asks for a review, but the repository has one person in it, and
GitHub cannot tell that person's approval from Claude's or a thief's
([ADR-0175](0175-hold-risky-pull-requests-for-the-owners-human-read-label.md)). A review
on 2026-12-10 raised this. The operator chose, the same day, to hold code for
four hours and be paged, over a second signing key checked on the host.

## Decision

**A commit on `main` whose own change reaches anything a deploy runs waits
four hours on each host before that host applies it, and the owner's phone is
told at once.**

- **What is held.** Each first-parent commit whose change against its first
  parent touches a path outside the deny-list `converge.sh` already uses to
  skip a deploy: `docs/`, `.github/`, `.claude/`, `ansible/`, `packer/`,
  `tofu/` and Markdown. So docs-only merges still land in minutes.
- **The clock is the host's.** Each host notes the first run that saw each
  commit, in `homelab-seen-<stack>` inside the checkout's `.git`, and a later
  run never restarts or shortens it. GitHub's timestamps are not used.
- **The host still moves.** It deploys everything below the first held
  commit, then each held commit when its own four hours are up, so a day of
  merges delays code but never stops the host.
- **The page.** `homelab_deploy_code_hold` is `1` while anything is held, and
  `DeployCodeHeld` (category security) goes to the phone at once and every
  four hours. `DeployBehind` stands down while it is `1`.
- **Two ways out, both from a shell on the host.** `make converge-release
  STACK=<stack>` releases what `main` holds up to its tip as fetched then,
  and records who asked and from where. `make converge-freeze STACK=<stack>
  REASON=...` writes the freeze record a failed deploy writes
  ([ADR-0164](0164-freeze-a-stack-after-a-failed-deploy.md)), so nothing
  applies until `make converge-unfreeze`. A GitHub account gives neither.
- `HOMELAB_CONVERGE_HOLD_MINUTES` sets the length; `0` turns it off.

## Alternatives

- **A second signature, from a hardware key, checked on each host.** It would
  stop a stolen session outright. But every merge would need the owner at a
  workstation with the key to sign it, including Dependabot's and Claude's,
  and the hosts would need a second keyring kept in step. The operator chose
  the hold.
- **Alert on merges that touch `converge.sh`, `systemd/` or `.github/`
  only.** A stolen session can do as much harm through any stack's
  `compose.yaml` as through those, and a page with no delay arrives after the
  code has run.
- **A hold of a day.** It would cover a night's sleep, but it would leave
  every fix a day late too. Four hours is the operator's choice: a merge made
  overnight runs before morning, and `DeployCodeHeld` has said so all night.

## Consequences

- Code reaches the house four hours after its merge, not minutes, unless the
  owner releases it. Docs-only merges are unchanged.
- The owner is paged for every code merge, most of them their own. That is
  the cost, and it is accepted: the page is what makes the four hours useful.
- **Residuals.** A merge the owner does not look at in four hours runs. A
  stolen session can still change `ansible/` or `tofu/`, which are not held,
  because no deploy runs them; a person on `phoenix` does, and reads the diff
  then. And a host's shell is still enough to release: whoever holds
  `prometheus`, `trinity` or `smaug` already runs code there.
- `scripts/converge.sh`, `docs/runbooks/converge-the-host.md`,
  `docs/security.md` and `docs/observability.md` say so.
