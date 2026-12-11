# ADR-0159: Kick converge from a CI-green ping

**Status:** Accepted · 2026-12

> [!NOTE]
> Partly superseded, by [ADR-0207](0207-hold-code-merges-before-a-host-runs-them.md), for code: a merge that
> changes anything a deploy runs now waits four hours on each host, and the
> kick applies it only once that hold is up or the owner releases it.
> Docs-only merges still land within minutes.

Amends [ADR-0021](0021-converge-on-a-timer-instead-of-deploying-over-ssh.md);
it does not reverse it.

## Context

ADR-0021 deploys by pull: each converging host runs `converge.sh` from a timer,
fetches `main`, checks GitHub's signature and asks CI, and runs `make up`. The
timer is hourly (`*:25`), so a merge reaches the house up to an hour after it
lands, and on a day of many merges the host is often a few commits behind.

Three faster ways were weighed against what ADR-0021 protects: no inbound path
to a host, no credential on a host that can change the repository, and one
deployment path.

- **A shorter timer, every two to five minutes.** The no-op path is a fetch
  and no API call, so it is cheap when nothing changed. But on a busy day each
  run that finds a tip still in CI walks up to `HOMELAB_CONVERGE_WALK` commits
  below it, one anonymous API call each, and the house's one address shares 60
  an hour between both converging hosts and Glance (#1796). It also restarts
  Home Assistant many times an hour (#1573).
- **A webhook to the host,** through a relay (smee.io), a tunnel (Cloudflare,
  Tailscale Funnel) or a published port. Each one is an internet-reachable path
  into a host or a third party in the deploy path, which ADR-0021 exists to
  avoid.
- **A GitOps agent** (Watchtower, Komodo, Doco-CD, Flux, Argo CD). None keeps
  the signature gate, the CI walk, the deploy lock and the metrics converge
  already has. Watchtower is archived. Flux and Argo CD need Kubernetes.

## Decision

**A workflow posts each SHA that CI passed on `main` to an ntfy.sh topic. Each
converging host holds a subscription to it, outbound only, and on a message
starts its own converge service two minutes later. The hourly timer stays.**

- **`.github/workflows/deploy-ping.yml`** runs on `workflow_run` when CI
  completes on a push to `main`, and only for `success`. It has no
  permissions, checks nothing out and runs no repository code. It posts the
  SHA to `https://ntfy.sh/<DEPLOY_PING_TOPIC>`. With the secret unset it
  succeeds and says so.
- **`homelab-deploy-listen`** (`systemd/kick/`) holds `GET /<topic>/raw` open
  as a dynamic user with the filesystem read-only. For each line that is a
  40-hex SHA it writes the time to `/run/homelab-kick/kick`, and does nothing
  else.
- **`homelab-converge-kick.path`** sees that write and starts
  **`homelab-converge-kick.service`**, which sleeps 120 s so a burst of merges
  settles into one run. It then starts the same converge unit the hourly timer
  starts: `homelab-converge` on `prometheus`, `homelab-converge-sensitive` on
  `trinity`. The listener writes at most one kick per five minutes, which caps
  a flood at 12 runs an hour. The cap is not a `StartLimit` on the kick
  service, because systemd fails a path unit whose triggered unit hits its
  start limit, and a failed path unit stops watching. The kick service is
  `PartOf=` the path unit, so stopping the path also cancels a kick that is
  already waiting.
- **`scripts/install-deploy-kick.sh`** installs the three units, copies the
  listener to `/usr/local/lib/homelab`, and refuses to start it without
  `/etc/default/homelab-deploy-listen` (root's, `0600`) holding the topic.

**The ping carries no authority.** Converge ignores what the message says. It
fetches `main` itself, verifies the signature and asks CI exactly as on an
hourly run. A forged or replayed ping makes converge run early and find nothing
new: one fetch, no API call, no deploy. ntfy.sh topics are public to anyone who
knows the name, so the name is kept out of the repository (an Actions secret,
and a root-only file on each host). That keeps the noise down. It is not what
keeps the hosts safe.

**The same change ships with three guards in `converge.sh`,** made in the PR
before this one:

- **The path skip.** A change made only of files `make up` never reads (docs,
  Markdown, `.github/`, `.claude/`, `ansible/`, `packer/`, `tofu/`) is recorded
  applied without `make up`.
- **`HOMELAB_CONVERGE_QUIET`.** It holds other deploys until a window ends, and
  `homelab_deploy_deferred` keeps `DeployBehind` quiet meanwhile.
- **`CONVERGE_GITHUB_TOKEN`.** An optional token with no permissions lifts the
  CI ask off the shared anonymous limit.

Faster deploys would otherwise mean more Home Assistant restarts and more API
calls. These guards hold both down.

**`smaug` is not kicked.** TrueNAS's cron runs its converge hourly and has no
systemd units of ours. The media stack is the one a merge reaches last, and
that is accepted.

## Consequences

- A green merge reaches `prometheus` and `trinity` about CI's duration plus two
  to three minutes after it lands, against up to an hour before.
- One new outbound dependency, ntfy.sh, and a long-lived HTTPS connection from
  each host. If ntfy.sh is down or a ping is missed, the hourly timer converges
  as before. Nothing depends on the ping arriving.
- Each kicked run costs what an hourly run costs: one fetch, and one CI ask
  when there is something new. The ask is now for a tip CI has finished, so the
  walk below it is rare.
- No new credential that can write to the repository, no inbound port, and no
  second deploy path. ADR-0021's properties hold.
- Turning it off: `systemctl disable --now homelab-deploy-listen
  homelab-converge-kick.path` on a host, or delete the `DEPLOY_PING_TOPIC`
  secret to stop every ping.
