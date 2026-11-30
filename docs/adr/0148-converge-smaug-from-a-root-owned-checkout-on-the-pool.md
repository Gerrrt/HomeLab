# ADR-0148: Converge `smaug` from a root-owned checkout on the pool

**Status:** Accepted · 2026-11 · supersedes the second decision of
[ADR-0138](0138-keep-gerrrt-as-smaugs-administrator-account.md), that the
checkout on `smaug` "is never a deploy path", and amends
[ADR-0021](0021-converge-on-a-timer-instead-of-deploying-over-ssh.md)'s
list of the hosts that pull

## Context

`smaug` is deployed by hand. A change to `stacks/media`, or to one of the
root-run scripts its cron jobs call, reaches it in five steps:

1. it merges;
2. someone runs `scripts/smaug-fetch.sh` in a checkout of `main`;
3. that prints a block, which is pasted into a root shell on `smaug`;
4. the block fetches each file from the pinned commit and checks it against
   a sha256 before it replaces anything in `/mnt/erebor/apps/stack`;
5. someone runs `docker compose up -d` there.

[#1424](https://github.com/Gerrrt/HomeLab/issues/1424) built that to replace
a `curl` from `main`. It is safe, and it is the only host in the estate that
takes this much work.

The cdrip work of 2026-11-28 and 2026-11-29 deployed through it four times,
in [#1853](https://github.com/Gerrrt/HomeLab/pull/1853) and
[#1871](https://github.com/Gerrrt/HomeLab/pull/1871). Each time the files to
name were picked by hand, and one build failed because a file arrived 0770
root. Nothing compares what runs with `main` unless someone runs
`smaug-fetch.sh --verify`. The audit of 2026-11-13 found Audiobookshelf and
Jellyfin behind the repository in three different ways. That is #99's
problem, on the one host #99's answer never reached.

ADR-0021 kept `smaug` out for a reason it stated: the hosts that are pushed
to have "no key and no checkout", and are better served by a script that
ships them files. Both halves have since changed.

- **The checkout exists.** ADR-0138 kept `gerrrt` and its checkout, as a
  place to read from, never to deploy from. It lives in `gerrrt`'s home, and
  `gerrrt` can edit it, so it must not become what root runs. That reason
  holds. It is a reason against deploying from that checkout, not against
  deploying from any checkout.
- **No key is needed.** `converge.sh` needs an age key only to render
  secrets, and `stacks/media` has none, by decision
  ([#528](https://github.com/Gerrrt/HomeLab/issues/528)). Its `.env` is
  `.env.example`, copied as-is. The fetch is anonymous https. The gates are
  GitHub's public signing key and the public check-runs API.

`trinity` showed in #533 that the tier holding the household's real data can
pull, with the same script, the same pinned key and the same refusals.

## Decision

**1. `smaug` converges `stacks/media` on `main`, hourly, with
`scripts/converge.sh --stack media`.** The gates are the other hosts':

- a fetch of the public https URL;
- a hard stop on a dirty tree;
- the merge's signature against the pinned GitHub key;
- the merge's own push CI green, with the walk back to the newest green
  commit (#1026);
- a fast-forward and never anything else;
- the applied-revision record;
- the revival of a stopped service (ADR-0087).

It writes the same `homelab-deploy.prom`, so every rule in
`deploy.rules.yaml` covers `smaug` with no change but one.
`DeployRecordMissing` names the `converge-media` job.

**2. It converges a checkout that is root's, at
`/mnt/erebor/apps/converge/HomeLab`.** That checkout:

- is on the pool, so a TrueNAS update does not take it with the boot
  environment;
- is outside every home, so `gerrrt` cannot edit what root runs;
- is cloned from the https URL, so it holds no push credential.

Its keyring is `/mnt/erebor/apps/converge/gnupg`, on the pool for the same
reason. `gerrrt`'s checkout stays what ADR-0138 made it, a place to read
from. ADR-0138's other three decisions are unchanged.

**3. `scripts/smaug-up.sh` is `make up` on `smaug`.** It:

- copies `.env.example` to the stack's gitignored `.env`;
- builds `cdrip`;
- runs `docker compose up -d --remove-orphans`;
- records the applied revision with `record-applied.sh`.

It runs under the stack's deploy lock. TrueNAS has no `make` and no `sops`,
and the render step has nothing to render here. So this is the same deploy
without the step that cannot run. The first time it runs, it recreates the
containers that were created from `/mnt/erebor/apps/stack`. Revival finds
containers by their compose working directory, so only the converge
checkout's containers count.

**4. TrueNAS's cron runs `scripts/smaug-converge.sh` as root, hourly.** That
script stands in for the systemd unit `install-timers.sh` writes on the other
hosts:

- it sets the textfile directory and the keyring;
- it declares `converge-media` in `homelab-jobs.prom`, with the converge
  row's three hours;
- it runs `converge.sh` under `run-scheduled.sh`, so a failure is
  `ScheduledJobFailed` and silence is `ScheduledJobStale`.

Report-only is a file, `/mnt/erebor/apps/converge/report-only`, because
`smaug` has no `/etc/default/homelab-timers` that would survive an update.

**5. The root-run cron and init scripts run from the converge checkout.**
They are the collectors and `mark-clean-shutdown.sh`. They are code `main`
ships, and they reach the host by the same gate as the stack. So a merged
change to a collector is on `smaug` within the hour, and no fetch block is
needed to put it there. `/mnt/erebor/apps/stack` is retired once nothing
points into it. `smaug-fetch.sh` stays, as the fallback for a host whose
converge is broken, and its `--verify` stays as a check.

## Consequences

- **A merge is on `smaug` within the hour, with nobody at a shell.** The risk
  ADR-0021 accepted for `prometheus`, and #533 for `trinity`, now applies to
  the backup appliance too. Someone who can merge to `main` gets root on
  `smaug` within an hour. Before this, they got it at the next hand
  redeploy, which ran their code just the same. The window shrinks from
  "whenever someone next deploys" to an hour. The record of what was
  deployed, and the alerts on it, are what make an unexpected deploy
  visible.
- **No new key is on `smaug`.** The keyring holds GitHub's public key, and the
  checkout holds no credential. ADR-0045's property holds: the host holds
  no key that opens a backup.
- **A rip is still started by hand.** `makemkv` and `cdrip` are behind
  profiles, so `up -d` neither starts nor removes them. The rip commands run
  from `/mnt/erebor/apps/converge/HomeLab/stacks/media` now.
- **A hand edit on `smaug` stops deployment.** An edit in the converge
  checkout is a dirty tree. The run refuses, and `DeployDrifted` fires,
  every hour until a person decides what the edit is. It is the same contract
  as on the other hosts, and the end of fixing things on `smaug` by hand.
- **The checkout's file modes are not git's.** Files created under
  `erebor/apps`'s inherited ACL can come out 0770, which git would count as a
  change to every file. The clone sets `core.fileMode false`, and the
  runbook checks that the tree is clean before trusting it.
- **The first apply restarts the media services once,** when they are
  recreated from the new directory. After that, a run recreates only what a
  merge changed, as `make up` does elsewhere.
