# ADR-0210: Run the wiki drift check only from signed commits

**Status:** Accepted · 2026-12

## Context

`homelab-drift-check.service` on `oracle` runs the wiki's own checker,
`.claude/tools/drift-check` from Gerrrt/Lemmiwinks, every morning, as
`atropos`. HomeLab's own code reaches `oracle` only through a commit signed by
GitHub's web-flow key and pinned by fingerprint
([ADR-0082](0082-serve-the-wiki-over-tls-and-deploy-it-from-a-verified-checkout.md)).
The wiki's checker did not go through that gate. The monthly security review
recorded this (a private finding).

## Decision

`scripts/collect-drift-check.sh` runs the checker only from a commit GitHub
signed:

- It takes the newest commit on `origin/main`'s first-parent line that
  changed `.claude/tools/`. For a pull request merged on GitHub, that is the
  merge commit, which GitHub signs.
- It runs only if `git log --format=%GF` on that commit is the web-flow key's
  fingerprint, the pin `converge.sh` uses. `%GF` is empty unless gpg verified
  the signature, so one comparison asserts both.
- It runs the checker from a detached worktree at that commit, so the tools
  the checker calls are the verified copies too. The worktree is removed after
  the run.
- Otherwise it runs nothing and exits 3, which `DriftCheckFailing` raises.

The pages are still read from `origin/main`. The checker only reads them.

The comments in the collector and the unit now say plainly that `atropos` is
in the `docker` group. The signature check is the control, not the user.

## Alternatives

- **A separate user for the checker.** It would need its own copy of the `gh`
  login and the checkout, and the signature check would still be wanted.

## Consequences

- A change to the wiki's tools takes effect once it is merged through a pull
  request on GitHub. A tool change pushed straight to `main` stops the check,
  with exit 3, until it is merged that way.
- `atropos` must have GitHub's web-flow key in its gpg keyring. It already
  does, for the wiki deploy in `stacks/wiki/README.md`.
