# ADR-0164: Freeze a stack after a failed deploy

**Status:** Accepted · 2026-12

Amends [ADR-0021](0021-converge-on-a-timer-instead-of-deploying-over-ssh.md),
which stays as written.

## Context

ADR-0021 has `converge.sh` run `make up` when the checkout moves, hourly, and
since [ADR-0159](0159-kick-converge-from-a-ci-green-ping.md) also within
minutes of a merge going green. When `make up` fails, the run exits non-zero
and the checkout stays recorded as unapplied. The next run sees an unapplied
HEAD and applies it again.

That retry is right for a failure that clears by itself, such as a registry
that timed out. It is wrong for the common case, a change that does not work
on the host. Then every run, hourly and on every kick, renders the stack
again, recreates what compose says changed, and fails in the same place.
Each attempt restarts the household's services into the same broken state.
`ScheduledJobFailed` fires either way, so the retry tells the operator
nothing new.

## Decision

**A failed `make up` under converge freezes that stack, and nothing applies
to it again until a person clears the freeze.**

- **The record.** It is written at
  `git rev-parse --git-path homelab-freeze-<stack>`, beside the hold file,
  *before* the deploy starts. A deploy that exits 0 removes it, and one that
  fails rewrites its reason with the exit status. So a run killed part way,
  by the unit's timeout or a reboot, also leaves the stack frozen. It holds
  the revision, the time, the reason and the path of
  `homelab-freeze-<stack>.log`, the deploy's own output. That output matters
  on `smaug`, which has no journal and replaces `last-run.log` every run. It
  sits in the checkout's git directory, so it survives a reboot and never
  shows as a dirty tree.
- **What a frozen run does.** It is report-only, the same path as
  `HOMELAB_CONVERGE_APPLY=0`. It still fetches, checks the signature and CI,
  and records how far behind the host is. It still honours the hold file and
  starts stopped services, so a frozen stack keeps whatever is running up.
- **What it says.** `homelab_deploy_frozen` is 1, and `DeployFrozen` fires at
  once. `DeployBehind` and `DeployUnapplied` stand down while it does, so one
  cause raises one alert.
- **The way out.** `make converge-unfreeze STACK=<stack>`, which runs
  `converge.sh --unfreeze`. On `smaug`, which has no `make`, it is that
  command run as root. It prints the record, clears it and converges once. A
  second failure freezes the stack again. In a dry run or report-only mode it
  clears nothing, because those runs apply nothing.
- **No automatic rollback.** ADR-0021 already declined to move the host
  backwards, and a failed deploy is the worst time to start. An image bump
  can run a one-way migration, and the revision that ran before may no longer
  start against the data. Going back is a person's call.

## Consequences

- **A fix merged to main does not deploy by itself.** This is the cost, taken
  on purpose. Someone has to read `DeployFrozen`, look at the failure, and
  unfreeze once the fix is on main. The ADR-0159 kick no longer shortens a
  broken deploy, only a working one.
- **A failure that would have cleared by itself now waits for a person.** A
  registry timeout freezes the stack just as a broken change does. Telling
  the two apart from the exit status alone is not reliable, and a wrong guess
  restarts the stack again.
- **`smaug`'s stack freezes the same way.** `smaug-up.sh` is its `make up`,
  and its record sits in the same place in root's checkout.
- **A hand `make up` does not freeze anything.** A person typing it is already
  looking at the result.
