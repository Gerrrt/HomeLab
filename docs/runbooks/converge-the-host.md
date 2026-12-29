# Runbook: Let the host deploy itself

How `prometheus`, `trinity` and `smaug` converge on `main`, how to set each up,
and what to do when one refuses.

The decision and its reasoning are in
[ADR-0021](../adr/0021-converge-on-a-timer-instead-of-deploying-over-ssh.md).
This is the operating half. The schedule this joins is
[`schedule-maintenance.md`](schedule-maintenance.md), and the manual deployment
it does not replace is [`deploy-stack.md`](deploy-stack.md).

## Read this part first

`scripts/converge.sh` runs hourly on three hosts, each converging its own stack:

| Host | Stack | Unit | Runs as, from |
| --- | --- | --- | --- |
| `prometheus` | `observability` | `homelab-converge` | `robo`, `/home/robo/code/Gerrrt/HomeLab` |
| `trinity` | `sensitive` | `homelab-converge-sensitive` | the operator, `~/code/Gerrrt/HomeLab` |
| `smaug` | `media` | TrueNAS cron, `scripts/smaug-converge.sh` | root, `/mnt/erebor/apps/converge/HomeLab` |

`trinity` joined in #533 — before that the tier holding the household's real
data was the one tier deployed by hand. `smaug` joined in ADR-0148. The other stacks are still deployed by hand
([`deploy-merged-changes.md`](deploy-merged-changes.md)). Everything below applies to all three; the
differences are in §On trinity and §On smaug. On each host it does five things:

1. Fetches `main` from `https://github.com/Gerrrt/HomeLab.git` — anonymously,
   with no credential, over a URL that cannot push.
2. Refuses to continue if the checkout has uncommitted changes.
3. Refuses to continue unless the fetched tip carries a good GPG signature from
   GitHub's web-flow key.
4. Fast-forwards `main` — never a merge, never a rebase, never a rollback.
5. Runs `make up`, which is the same command a human runs. On `smaug`, which
   has no `make`, it runs `scripts/smaug-up.sh`, the same deploy without the
   render step.

**A merged pull request is deployed within the hour,** or, if it changes
anything a deploy runs, once the four-hour [code hold](#when-code-is-held) has
passed. That is the point of it. If you need it sooner, `make converge` on the host does it now
(`make converge STACK=sensitive` on `trinity`), except for held code: a hand run
waits out the hold too, and `make converge-release` is what ends it.

**Every refusal is loud and leaves the host where it was.** Nothing here ever
overwrites a local edit, and nothing rolls the host backwards.

> **This is not how `oracle` and `saruman` are deployed.** They run Alloy and
> are pushed to with [`make deploy-agent`](../../scripts/deploy-agent.sh).
> Neither converges or has an age key. `oracle` has a checkout,
> `/opt/wiki/HomeLab`, used only for the wiki's hand-verified deploy
> ([`stacks/wiki/README.md`](../../stacks/wiki/README.md#deploying-a-change));
> `saruman` has none. ADR-0021 §"Three things it
> deliberately does not do" is why that is not changing.

## Set it up

The timer is installed by `make install-timers` along with every other job —
see [`schedule-maintenance.md`](schedule-maintenance.md) §Install. There is one
step specific to this job, and it belongs **before** that: `make install-timers`
primes every job by running it once, so an unimported key means convergence
fails its very first run.

### Import GitHub's signing key

Convergence verifies every commit against one fingerprint. Until the key is in
`robo`'s keyring, nothing on this host can verify anything, so every run refuses
and `DeployUnverified` fires. Do this once, on the monitoring host, as `robo`:

```bash
curl -fsSL https://github.com/web-flow.gpg | gpg --import
```

Then confirm you imported what you meant to. The fingerprint must be
`968479A1AFF927E37D1A566BB5690EEEBB952194`:

```bash
gpg --fingerprint 968479A1AFF927E37D1A566BB5690EEEBB952194
```

That file also contains `4AEE18F83AFDEB23`, which **expired on 2024-01-16** and
is not the key in use. Importing both is harmless — `converge.sh` accepts only
the fingerprint above — but do not confuse them if you are checking by eye.

### Prove it before trusting it

`--dry-run` does everything except the fast-forward and the `make up`:

```bash
make converge ARGS=--dry-run
```

A converged host prints `converged — <revision> is main` and nothing else. A
host that is behind lists the commits it would apply and stops. A host whose
checkout is at `main` but was never deployed from it says
`the checkout is at <revision>, but make up last applied <other>` and stops;
without `--dry-run` it runs `make up`.

### Start in report-only mode

**This is how a new host starts.** The timer is installed and watched for a
while before it is allowed to change anything. `prometheus` and `trinity` are
past this step and apply. Nothing sets it for you: without this line the timer
applies from its first run. Do this before
`make install-timers`, as root:

```bash
printf 'HOMELAB_CONVERGE_APPLY=0\n' | sudo tee -a /etc/default/homelab-timers
```

Every run then fetches, verifies and records, and applies nothing — deployment
stays a thing a human does with `make up`.

> **Every merge needs a manual apply while this is set, including config that
> would otherwise need no deploy at all.** This is the part that is easy to miss,
> because a merge in this mode looks like it landed: `git pull` moves the
> checkout, the files are on disk, and the containers bind-mount the directories
> they came from. Nothing has re-read them.
>
> It caught this change out on its first day. The merge that installed the agent
> also added `deploy.rules.yaml`, so Prometheus sat with 48 alerting rules where
> the repository had 53 — and the five missing ones were the rules that watch
> convergence, `DeployApplyDisabled` among them. The mode had silently disabled
> the alerting that reports the mode. `make reload` fixed it in one hot reload,
> no container restart:
>
> ```bash
> cd /home/robo/code/Gerrrt/HomeLab && make reload
> ```
>
> Prometheus re-reads rule files at startup and on `POST /-/reload`, and at
> nothing else. Loki is the exception that makes this easy to get wrong — it
> polls its rule directory, so its rules DO arrive on their own, and seeing them
> update is not evidence that Prometheus has.
>
> So while report-only is on, a deploy by hand is part of merging, not an
> optional follow-up. Report-only does not fast-forward, so unless you moved
> the checkout yourself, a bare `make up` or `make reload` redeploys the old
> revision: run `make converge` by hand instead, which reads the setting from
> the timer's unit and not from your shell, so it verifies, fast-forwards and
> applies ([`deploy-merged-changes.md`](deploy-merged-changes.md)). The check
> is one command:
>
> ```bash
> curl -s localhost:9090/api/v1/rules | jq '[.data.groups[].rules[] | select(.type=="alerting")] | length'
> ```
>
> Compare it against `cat stacks/observability/prometheus/rules/*.rules.yaml | grep -c '^      - alert:'`.
> Note the `jq` rather than a `grep -c` on the response: the API returns the
> whole document on one line, so `grep -c` counts that line and answers `1`
> however many rules are loaded.

Two alerts describe that state together, and reading them as a pair is the
point:

- `DeployApplyDisabled` (info) says the host is deliberately not deploying. It
  fires six hours in and **resolves by itself** on the first run after the line
  is removed.
- `DeployBehind` (warning) says how far behind it has got. In this mode that
  alert *is* the report and firing is expected, not a fault.

When only `DeployBehind` is firing, report-only is **not** the explanation and
something is genuinely refusing — see §When it refuses.

### Letting it act

Remove the line, then restart the timer:

```bash
sudo sed -i '/^HOMELAB_CONVERGE_APPLY=0$/d' /etc/default/homelab-timers
```

```bash
sudo systemctl restart homelab-converge.timer && sudo systemctl start homelab-converge.service
```

`DeployApplyDisabled` resolves on that run. Nothing else needs doing: the first
convergence catches up however many commits have accumulated, in one
fast-forward.

### On trinity

The same steps, as the operator — the `<you>` the build runbook installed as,
whose `~/code/Gerrrt/HomeLab` serves the tier — and with the profile and the
stack named. Do them in this order. Steps 1–3 come **before any**
`make install-timers PROFILE=sensitive` — on a fresh build that is before
[`build-the-sensitive-tier-host.md`](build-the-sensitive-tier-host.md) §12's
install, which points back here — because the installer primes the job and
applying is the default. On a host whose backup timers are already installed,
step 4 simply re-runs the install.

1. Import and check GitHub's signing key, exactly as §Import GitHub's signing
   key, as `<you>` rather than `robo`.

2. Prove it by hand. A bare `make converge` names `robo`'s checkout and is
   refused, so the stack is not optional here:

   ```bash
   make converge STACK=sensitive ARGS=--dry-run
   ```

3. Report-only first, **before** installing — `make install-timers` primes the
   job, and without this line its first run would apply:

   ```bash
   printf 'HOMELAB_CONVERGE_APPLY=0\n' | sudo tee -a /etc/default/homelab-timers
   ```

   The file is shared with `homelab-backup-sensitive` and
   `homelab-backup-library`; neither reads the variable.

4. Install it with the rest of the tier's schedule:

   ```bash
   make install-timers PROFILE=sensitive
   ```

5. Watch it. `DeployApplyDisabled` fires for `trinity` after six hours, and
   `DeployBehind` with it whenever `main` has moved. Each run says what it
   would have done:

   ```bash
   journalctl -u homelab-converge-sensitive.service -n 20 --no-pager | grep homelab-deploy
   ```

   While this lasts, every merge that touches `stacks/sensitive` — a Dependabot
   bump included — still needs `make converge STACK=sensitive` by hand. Use
   that rather than `git pull`: it is the same verified fetch, and it deploys
   what it moves to.

6. Let it act, when a few runs have read right:

   ```bash
   sudo sed -i '/^HOMELAB_CONVERGE_APPLY=0$/d' /etc/default/homelab-timers
   ```

   ```bash
   sudo systemctl restart homelab-converge-sensitive.timer && sudo systemctl start homelab-converge-sensitive.service
   ```

From then on a merged Dependabot bump to `stacks/sensitive` is on `trinity`
once the [code hold](#when-code-is-held) has passed, with nobody at a shell — the point of #533.

What differs from the monitoring host, and why:

- **The secrets are the tier's own.** `make up STACK=sensitive` decrypts
  `secrets/sensitive.sops.yaml`, whose `.sops.yaml` rule holds `trinity`'s
  age key and nothing else of the estate's (ADR-0020's shape). The unit points
  `SOPS_AGE_KEY_FILE` at `<you>`'s `~/.config/sops/age/keys.txt`, the same key
  the backups use.
- **It shares the `backups` lock** with `homelab-backup-sensitive`, which stops
  most of the tier at 04:30. The 04:25 run can hold it briefly; the backup
  waits. A run that starts mid-backup waits up to 900s and is late, not wrong.
- **`make up` there seeds Home Assistant and Actual** before starting anything
  (`stacks/sensitive/README.md`), so a converged deploy is the same deploy a
  human types — there is still one deployment path.
- **The checkout has no push credentials**, which convergence never needs: it
  fetches the public https URL.

### On smaug

`smaug` is TrueNAS, so it has no systemd timers of its own, no `make` and no
`sops`. The same `converge.sh` runs there as root, from a checkout of root's
on the pool, under TrueNAS's cron
([ADR-0148](../adr/0148-converge-smaug-from-a-root-owned-checkout-on-the-pool.md)).
Every command below is for a root shell on `smaug`: the UI's
**System → Shell**, or `sudo -i` after SSH as `gerrrt`. Root's `~` is `/root`,
so every path is written in full. Do the steps in order.

1. Clone the checkout, and tell git to ignore file modes. Files created under
   `erebor/apps` can come out 0770 through its inherited ACL, and without the
   second command git would count that as a change to every file:

   ```bash
   mkdir -p /mnt/erebor/apps/converge && git clone https://github.com/Gerrrt/HomeLab.git /mnt/erebor/apps/converge/HomeLab
   ```

   ```bash
   git -C /mnt/erebor/apps/converge/HomeLab config core.fileMode false && git -C /mnt/erebor/apps/converge/HomeLab status --short | wc -l
   ```

   The second command prints `0`. Any other number means the tree is dirty,
   and every run will refuse until it is fixed. Stop there and find out why.

2. Import GitHub's signing key into the keyring on the pool, then check it:

   ```bash
   mkdir -p -m 0700 /mnt/erebor/apps/converge/gnupg && curl -fsSL https://github.com/web-flow.gpg | GNUPGHOME=/mnt/erebor/apps/converge/gnupg gpg --import
   ```

   ```bash
   GNUPGHOME=/mnt/erebor/apps/converge/gnupg gpg --fingerprint 968479A1AFF927E37D1A566BB5690EEEBB952194
   ```

   The second command prints the key, with the fingerprint in groups of four.
   It does not say `No public key`.

3. Switch report-only on, then run one converge by hand:

   ```bash
   touch /mnt/erebor/apps/converge/report-only
   ```

   ```bash
   bash /mnt/erebor/apps/converge/HomeLab/scripts/smaug-converge.sh; tail -n 15 /mnt/erebor/apps/converge/last-run.log
   ```

   The log ends with
   `the checkout is at <revision>, but make up last applied nothing on record`
   and then `dry run — not applying`. Nothing has been deployed from this
   checkout yet. The line that starts `homelab-deploy` shows `verified=1` and
   `apply=0`.

4. Create the hourly job:

   ```bash
   midclt call cronjob.create '{"description": "converge stacks/media onto main (ADR-0148)", "user": "root", "command": "/bin/bash /mnt/erebor/apps/converge/HomeLab/scripts/smaug-converge.sh", "schedule": {"minute": "17", "hour": "*", "dom": "*", "month": "*", "dow": "*"}, "stdout": true, "stderr": true, "enabled": true}'
   ```

   It prints the new job as JSON. It shows in **System → Advanced Settings →
   Cron Jobs**.

5. Let it act. This is the cut-over. The run recreates the media containers
   from the new checkout, so Jellyfin, Audiobookshelf and Navidrome restart
   once, for under a minute. Do it when nobody is watching:

   ```bash
   rm /mnt/erebor/apps/converge/report-only
   ```

   ```bash
   bash /mnt/erebor/apps/converge/HomeLab/scripts/smaug-converge.sh; tail -n 15 /mnt/erebor/apps/converge/last-run.log
   ```

   The log ends with `converged — <revision> is main, and now deployed`, or
   with `converged to <revision>` if `main` moved since step 1. Then check
   that every container was created from the new checkout:

   ```bash
   docker ps --format '{{.Names}}  {{.Label "com.docker.compose.project.working_dir"}}'
   ```

   Every line ends with `/mnt/erebor/apps/converge/HomeLab/stacks/media`.

6. Point the root-run scripts at the checkout. These rewrite every cron job,
   and every init or shutdown script, whose command names
   `/mnt/erebor/apps/stack/`, and change nothing else:

   ```bash
   for id in $(midclt call cronjob.query | jq -r '.[] | select(.command | contains("/mnt/erebor/apps/stack/")) | .id'); do midclt call cronjob.update "$id" "$(midclt call cronjob.get_instance "$id" | jq -c '{command: (.command | gsub("/mnt/erebor/apps/stack/"; "/mnt/erebor/apps/converge/HomeLab/scripts/"))}')" >/dev/null && echo "cron $id updated"; done
   ```

   ```bash
   for id in $(midclt call initshutdownscript.query | jq -r '.[] | select(.command | contains("/mnt/erebor/apps/stack/")) | .id'); do midclt call initshutdownscript.update "$id" "$(midclt call initshutdownscript.get_instance "$id" | jq -c '{command: (.command | gsub("/mnt/erebor/apps/stack/"; "/mnt/erebor/apps/converge/HomeLab/scripts/"))}')" >/dev/null && echo "init $id updated"; done
   ```

   On the `smaug` of 2026-11-30 they print `cron 1 updated` through
   `cron 5 updated`, then `init 1 updated` and `init 2 updated`. Check that
   nothing still points at the old directory:

   ```bash
   midclt call cronjob.query | jq -r '.[].command'; midclt call initshutdownscript.query | jq -r '.[].command'
   ```

   No line contains `/mnt/erebor/apps/stack/`.

7. Retire the old directory once the next collector run has written its
   metric: the zpool collector runs every five minutes. Move it aside rather
   than delete it, so it can be put back:

   ```bash
   mv /mnt/erebor/apps/stack /mnt/erebor/apps/stack.retired
   ```

   After a week with `homelab_deploy_unapplied` at 0 and no
   `ScheduledJobFailed` for `smaug`, delete it:

   ```bash
   rm -r /mnt/erebor/apps/stack.retired
   ```

From then on a merge that touches `stacks/media`, or a collector `smaug`
runs, is on `smaug` once the [code hold](#when-code-is-held) has passed, and
a docs-only one within the hour. Ripping a disc starts from
`/mnt/erebor/apps/converge/HomeLab/stacks/media`
([`rip-a-disc.md`](rip-a-disc.md)).

What differs from the other two hosts, and why:

- **`scripts/smaug-up.sh` runs where `make up` would.** It writes the
  stack's `.env` from `.env.example`, builds `cdrip`, runs
  `docker compose up -d --remove-orphans` and records the revision. The
  stack has no secrets, so there is nothing to render.
- **Nothing reads `/etc/default/homelab-timers` on `smaug`.**
  `smaug-converge.sh` sets only `TEXTFILE_DIR`, `GNUPGHOME`, `PATH` and the
  report-only switch below, so the quiet window, `CONVERGE_GITHUB_TOKEN` and
  `HOMELAB_CONVERGE_HOLD_MINUTES` take `converge.sh`'s defaults there: no
  window, anonymous, four hours. There is no deploy-ping listener either; the
  hourly cron is the only trigger.
- **Report-only is a file, not a line in `/etc/default/homelab-timers`:**
  `/mnt/erebor/apps/converge/report-only`. `touch` it to stop applying, `rm`
  it to start again. `DeployApplyDisabled` fires while it exists, as it does
  for the line elsewhere.
- **The run's output is `/mnt/erebor/apps/converge/last-run.log`,** replaced
  each run. There is no journal for a TrueNAS cron job.
- **A converge now, by hand:**
  `bash /mnt/erebor/apps/converge/HomeLab/scripts/smaug-converge.sh`. To deploy
  a commit that will not verify or is red, run
  `scripts/converge.sh --stack media --allow-unsigned` or `--allow-red` with
  `GNUPGHOME=/mnt/erebor/apps/converge/gnupg TEXTFILE_DIR=/mnt/erebor/apps/textfile`
  in front of it.
- **If converge itself is broken,** deploy by hand from the same checkout,
  never by editing it. Fast-forward it, then run the deploy step:

  ```bash
  git -C /mnt/erebor/apps/converge/HomeLab pull --ff-only https://github.com/Gerrrt/HomeLab.git main
  ```

  ```bash
  bash /mnt/erebor/apps/converge/HomeLab/scripts/smaug-up.sh
  ```

  That skips the signature and CI gates, so check the commit first. The next
  converge run records whether it verifies. `scripts/smaug-fetch.sh` is for a
  `smaug` with no converge checkout at all, such as a rebuild before step 1.

## What it records

Fifteen gauges in `/var/lib/node_exporter/textfile_collector/homelab-deploy.prom`,
written on every exit path including the refusals, so a run that declined to
move still reports what the host is on.

| Metric | Question it answers |
| --- | --- |
| `homelab_deploy_revision_info{revision}` | What the checkout is on, which is what is deployed while `unapplied` is 0 |
| `homelab_deploy_commit_timestamp_seconds` | How old the checkout's revision is, which is the running configuration's age while `unapplied` is 0 |
| `homelab_deploy_behind_commits` | How far the checkout is behind `main`; `-1` means the fetch failed |
| `homelab_deploy_tree_dirty` | Whether someone edited a file on the host |
| `homelab_deploy_verified` | Whether the checkout's revision has a valid signature, which is the deployed one's while `unapplied` is 0 |
| `homelab_deploy_apply_enabled` | Whether this host applies what it fetches, or is in report-only mode |
| `homelab_deploy_unapplied` | Whether the checkout has moved past what `make up` last applied |
| `homelab_deploy_tip_ci` | What CI said about the fetched tip: `1` passed, `0` did not, `-1` not asked (nothing to deploy) or not finished |
| `homelab_deploy_ci_fallback` | `1` when this run deployed the newest commit below a tip still in CI, because that commit passed ([#1026](https://github.com/Gerrrt/HomeLab/issues/1026)). The host moved, and `behind_commits` is how far it still is from the tip. `0` on every other run, including a dry run that would have |
| `homelab_deploy_services_revived` | How many stopped stack services this run started again; `-1` means docker could not be asked |
| `homelab_deploy_services_stopped` | How many stack services meant to run this run left stopped, and why is in the journal; `-1` as above |
| `homelab_deploy_deferred` | `1` when this run had something to apply and left it for after `HOMELAB_CONVERGE_QUIET`'s window. `DeployBehind` stands down while it is `1` |
| `homelab_deploy_frozen` | `1` while a failed `make up` has frozen the stack (§"When a deploy fails"). `DeployBehind` and `DeployUnapplied` stand down while it is `1`, and `DeployFrozen` fires |
| `homelab_deploy_code_hold` | `1` while code merged to `main` waits out its four-hour hold here (§"When code is held"). `DeployCodeHeld` pages, and `DeployBehind` stands down |
| `homelab_deploy_hold_until_timestamp_seconds` | When the first held commit is free to apply, in epoch seconds; `0` when nothing is held |
| `homelab_deploy_hold_minutes` | The hold this host is configured with (`HOMELAB_CONVERGE_HOLD_MINUTES`, default 240). `0` is the hold turned off, and `DeployHoldOff` pages after an hour |

**Where the checkout is and what is running are two facts, and the first
version recorded only one.** On 2026-10-01 the checkout reached #781's merge by
a `git pull` by hand, and no `make up` ran. Convergence compared HEAD with
`main`, found them equal and reported `converged` every hour while Prometheus
served the pre-merge rules; every alert here read HEAD, so none fired. `make up`
now ends by recording the revision it applied (`scripts/record-applied.sh`, a
file inside the checkout's `.git`), and convergence deploys any checkout whose
HEAD differs from it. A hand pull therefore clears on the next run in apply
mode, and `DeployUnapplied` fires if it is still true after two. The first run
after this shipped has no record and redeploys once, which is expected.

`record-applied.sh` also writes one gauge of its own,
`homelab_stack_applied_timestamp_seconds{stack, revision}`, to
`homelab-applied-<stack>.prom` in the same directory: when that stack's last
`make up` finished, by convergence or by hand, and the revision it applied.
Glance's Homelab page lists it per stack. Nothing removes the file, so a stack
deployed once on a host that no longer runs it keeps its old line there until
someone deletes that host's `homelab-applied-<stack>.prom`.
It is written only where the deploy
user can write the directory, as on `trinity` and `prometheus`; elsewhere it is
skipped and the record inside `.git` is still written. The two stacks deployed
without `make up`, media on `smaug` and wiki on `oracle`, are dated instead by
`collect-container-state.sh`'s `homelab_container_created_timestamp_seconds`:
when compose last created a container, which a restart or a reboot does not
change.

A `homelab-applied-observability.prom` whose revision is not a commit in this
repository is not a deploy. Until its fix, `converge.sh --self-test`, and so
`make validate`, wrote its fixture's revision there on any host where the user
running it could write the directory. On a host that does not run that stack,
delete the file; on `prometheus` the next `make up` writes the true one.

Still, on this host, **`make converge`, not `git pull`**. It is the same fetch,
verified, and it deploys what it moves to.

The quickest read of "what is this host running" is the journal, which Alloy
already ships to Loki:

```bash
journalctl -u 'homelab-converge*' -n 20 --no-pager | grep homelab-deploy
```

`converge` is also an ordinary row in the `JOBS` table (`converge-sensitive` in
`SENSITIVE_JOBS` on `trinity`), so `ScheduledJobStale`,
`ScheduledJobFailed` and `ScheduledJobNeverRan` cover it exactly as they cover
the backups.

## What it skips, and when it waits

**A change `make up` never reads is recorded, not deployed.** When every file
changed since the last applied revision is under `docs/`, `.github/`,
`.claude/`, `ansible/`, `packer/` or `tofu/`, or is Markdown, convergence
fast-forwards, records the revision applied, and runs no `make up`. The journal
says `nothing make up reads changed`. Every `make up` of the sensitive stack
restarts Home Assistant ([#1573](https://github.com/Gerrrt/HomeLab/issues/1573)),
and a merge that only edits a runbook should not. The list is a deny-list, so a
path nobody thought of still deploys. Another stack's directory is not on it,
because a stack can mount another stack's config. A change set it cannot read
also deploys: no record, a dirty-tree record, or an empty diff. Anything that
does deploy waits four hours first (§"When code is held"). The skip is
only taken when the host is on what it last applied. After a `make up` that
failed part way, the containers may be half the new revision, so every run
deploys until one finishes, whatever the diff says. Renames count as a
deletion and an addition, so a file moved out of `stacks/` into `docs/`
deploys.

**A quiet window holds deploys that would restart something.** Set
`HOMELAB_CONVERGE_QUIET=21:30-06:30` (local time, wrapping midnight is fine) in
`/etc/default/homelab-timers`. A run inside the window that would run `make up`
stays where it is, exits 0, says `inside the quiet window`, and records
`homelab_deploy_deferred 1`, so `DeployBehind` does not page for a night of
waiting. The first run after the window applies. A docs-only change still
moves inside the window, because it restarts nothing. A malformed value fails
every run, rather than silently never deferring. On `trinity` this is what
keeps an overnight merge from restarting Home Assistant and Vaultwarden while
the house is asleep. On `prometheus` it is optional.

"Local time" is the host's zone. `trinity` keeps the house's,
`America/Los_Angeles`, set on 2026-12-01 so that `21:30-06:30` means the
household's night all year
([ADR-0167](../adr/0167-keep-trinity-on-house-time.md)). `prometheus` is
UTC, where the same value would be 13:30 to 22:30
in the house in winter. So on `prometheus`, write a window in UTC.

> **Changing a host's zone fires every calendar timer at once.** When
> `trinity` went from `Etc/UTC` to `America/Los_Angeles` with `timedatectl`
> at about 19:08 PST, every `OnCalendar=` timer on it fired at 19:08:46: both backups, their verification, the image prune, and
> the SMART and patch-state collectors. All exited 0, but `backup-sensitive`
> stopped the tier, Home Assistant and Vaultwarden with it, for the length of
> its copy in the middle of the evening, and the backups and the verify all
> started together, so only the shared `backups` lock kept them apart. Change a
> host's zone only at a time when a backup outage is acceptable, as if you
> were running `make backup` by hand, and check
> `systemctl list-timers 'homelab-*'` afterwards for the next run of each.

**A token lifts the API limit.** The CI ask is anonymous by default, 60 an hour
per address, shared by the three converging hosts and Glance (#1796). Set
`CONVERGE_GITHUB_TOKEN` in `/etc/default/homelab-timers` on `prometheus` or
`trinity` to a fine-grained token with **no permissions**, like `GLANCE_GITHUB_TOKEN`, and
the limit is the token's 5,000. It reads public data only and cannot push, so
the host gains no authority over the repository
([ADR-0021](../adr/0021-converge-on-a-timer-instead-of-deploying-over-ssh.md)
still holds). Convergence passes it to `curl` on stdin, never on a command line
`ps` can show. The `tee` in §Start in report-only mode creates that file
readable by every user, so once the token is in it:

```bash
sudo chown root:root /etc/default/homelab-timers && sudo chmod 0600 /etc/default/homelab-timers
```

## When another deploy is running

`make up` and `make converge` take the same per-stack lock, a file inside the
checkout's `.git` (`scripts/deploy-lock.sh`). On 2026-10-07 two sessions
deployed the observability stack eighteen seconds apart. Both recreated
alertmanager and blackbox-exporter at once, and one failed halfway on a
container-name conflict. Since then:

- **A hand `make up`** that finds the lock held prints who holds it and waits
  up to `HOMELAB_DEPLOY_LOCK_WAIT` seconds (900). If it is still held then,
  it exits 75 and changes nothing.
- **Convergence** waits up to `HOMELAB_CONVERGE_LOCK_WAIT` seconds (600). If
  it is still held then, it logs "still held the deploy lock", exits 0 and
  records nothing. The next hourly run asks again. Its own `make up` runs
  straight through the lock it already holds.

To see who holds it:

```bash
./scripts/deploy-lock.sh --holder observability
```

Empty output means it is free. The lock is the `flock`, not the file's text,
so a holder that died releases it, and stale text from one is not reported.

## When a service is stopped

Every run, on every path, including the refusals below, convergence looks for
a container of its stack that should be running and is not. That means the
compose working directory is this checkout's `stacks/<stack>`, the service is
active under the stack's own `COMPOSE_PROFILES` (so a profile-only helper like
the `capture` renderer never counts), the restart policy is `unless-stopped` or
`always`, and the state is exited or dead. If Docker or compose cannot answer,
both gauges read `-1` and nothing is started. It
starts each one with `docker start`, which uses the config it already had, so
this deploys nothing
([ADR-0087](../adr/0087-start-a-stopped-stack-service-from-the-converge-timer.md)).
It exists because a `docker kill` is a user stop, which `unless-stopped`
respects. On 2026-10-07 a scratch test killed containers by image, took the
production `alloy` with them, and nothing started it for 47 minutes.

`DeployServiceRevived` (info) says it happened. **Something stopped that
service, so find out what.** The journal names the container:

```bash
journalctl -u 'homelab-converge*' -n 50 --no-pager | grep -E 'started|leaving|held|backup'
journalctl -u docker --since today | grep 'stopping restart-manager'
```

It leaves a service alone in three cases.

| Case | Why | Until |
| --- | --- | --- |
| Stopped under 30 minutes ago | A runbook's deliberate stop, such as `docker stop alertmanager` in [`verify-the-alert-path.md`](verify-the-alert-path.md) | The first run after half an hour. `HOMELAB_CONVERGE_REVIVE_GRACE` (seconds) in `/etc/default/homelab-timers` changes it |
| Named in the hold file | A longer deliberate stop, such as a restore | The line is removed |
| `backups/volumes/.lock` is held | A hand-run `make backup` stops the services whose volumes it copies, and starting one mid-copy archives a live store. Convergence takes this lock itself, without waiting, and holds it until its starts finish, so a backup cannot begin in between. Timer-run backups share converge's `backups` lock and cannot overlap at all | The backup finishes |

**The hold file** is `.git/homelab-hold-<stack>` in the deployment checkout:
one compose **service** name per line (as in `compose.yaml`, so `caddy` for the
`ingest-proxy` container), `*` for all of them, and `#` for comments. Say why
in the comment:

```bash
printf '# restoring loki, #NNN\nloki\n' >> "$(git -C /home/robo/code/Gerrrt/HomeLab rev-parse --git-path homelab-hold-observability)"
```

It is outside the tree, so it is not drift. Anything it holds is still counted
in `homelab_deploy_services_stopped`, and `DeployServicesStopped` fires after
two hours, so a hold nobody came back to is not silent. A report-only host
counts what it would have started the same way.

## When a deploy fails

A `make up` that fails under converge freezes the stack
([ADR-0164](../adr/0164-freeze-a-stack-after-a-failed-deploy.md)). The
record goes beside the hold file before the deploy starts, and only a
deploy that finishes cleanly removes it, so a run that the unit's
30-minute timeout or a reboot kills part way leaves the stack frozen too.
The deploy's output is kept beside the record, in
`homelab-freeze-<stack>.log`. A failed run exits non-zero, so
`ScheduledJobFailed` fires once. From then on every run is report-only. It
fetches, verifies and records, honours the hold file and starts stopped
services, and applies nothing. `DeployFrozen` fires and stays until the
freeze is cleared. Without the freeze, every hourly run and every CI kick
would restart the stack into the same failure.

1. **Read what froze it.** In the deployment checkout:

   ```bash
   make converge ARGS=--dry-run
   less "$(git rev-parse --git-path homelab-freeze-observability).log"
   ```

   The dry run prints the record: the revision, the time and the reason,
   which is an exit status or "did not finish". The `.log` is the failed
   deploy's own output. On `trinity`, use `STACK=sensitive` and
   `homelab-freeze-sensitive`.
2. **Fix it forward on `main`.** A pull request like any other. Merging it
   deploys nothing while the stack is frozen.
3. **Unfreeze.** Once the fix is on `main`:

   ```bash
   make converge-unfreeze STACK=observability
   ```

   `STACK=sensitive` on `trinity`. It prints the record, clears it and
   converges once. If that deploy fails too, the stack freezes again with a
   new record. With `ARGS=--dry-run`, or in report-only mode, it only says
   what it would clear, because those runs apply nothing.

**On `smaug`** there is no `make` and no journal (§On smaug), and
`last-run.log` is replaced every run. As root, in the TrueNAS shell, read
the record and the failed deploy's output, then unfreeze with the
environment `smaug-converge.sh` sets:

```bash
cd /mnt/erebor/apps/converge/HomeLab
cat "$(git rev-parse --git-path homelab-freeze-media)"
less "$(git rev-parse --git-path homelab-freeze-media).log"
TEXTFILE_DIR=/mnt/erebor/apps/textfile GNUPGHOME=/mnt/erebor/apps/converge/gnupg \
  /bin/bash scripts/converge.sh --stack media --unfreeze
```

There is no automatic rollback. An image bump can run a one-way migration, so
going back to the revision that ran before is a decision, not a default. To
go back on purpose, revert the change on `main` and unfreeze.

## When code is held

A merge to `main` that changes anything a deploy runs waits four hours on
each host before that host applies it
([ADR-0207](../adr/0207-hold-code-merges-before-a-host-runs-them.md)). The
signature and CI gates prove a merge came through GitHub and passed; neither
proves the owner made it. So the first converge run that sees such a commit
starts its clock, records `homelab_deploy_code_hold 1`, and `DeployCodeHeld`
goes to the phone through the security receiver at once, and again every four
hours while the hold lasts. The alert names the time the first held commit is
free, in UTC.

What counts as code is the same deny-list as §"What it skips": a commit whose
own change is only `docs/`, `.github/`, `.claude/`, `ansible/`, `packer/`,
`tofu/` or Markdown is not held, and still lands in minutes. A host deploys
everything below the first held commit, so docs merged *after* held code wait
behind it. Each held commit keeps its own clock, from the first run that saw
it, kept in `git rev-parse --git-path homelab-seen-<stack>`; a later run never
restarts it. `HOMELAB_CONVERGE_HOLD_MINUTES` in `/etc/default/homelab-timers`
changes the length, and `0` turns the hold off. The setting is recorded as
`homelab_deploy_hold_minutes`, so a hold turned off is not silent:
`DeployHoldOff` goes to the phone once it has been `0` for an hour. The commit
the hold stops below is the one a deploy runs, so it must verify against the
pinned key as the tip must; one that does not is refused, and only
`--allow-unsigned` deploys it.

**First, look at what is waiting.** On GitHub, open
`https://github.com/Gerrrt/HomeLab/commits/main` and check that every merge
since the host's revision is one you made or meant. The journal lists the held
commits too. On `prometheus`, from a Hicks workstation, in one line:

```zsh
ssh robo@10.0.99.20 "journalctl -u 'homelab-converge*' -n 40 --no-pager | grep -A20 'is held until'"
```

On `trinity` it is the same with `rabbit@10.0.99.40`. On `smaug`, as root in
the TrueNAS shell: `grep -A20 'is held until' /mnt/erebor/apps/converge/last-run.log`.

**They are yours, and you want them now: release them.** One line each, from
a Hicks workstation:

```zsh
ssh robo@10.0.99.20 'make -C /home/robo/code/Gerrrt/HomeLab converge-release STACK=observability'
```

```zsh
ssh rabbit@10.0.99.40 'make -C ~/code/Gerrrt/HomeLab converge-release STACK=sensitive'
```

On `smaug`, as root in the TrueNAS shell, one line:

```bash
cd /mnt/erebor/apps/converge/HomeLab && TEXTFILE_DIR=/mnt/erebor/apps/textfile GNUPGHOME=/mnt/erebor/apps/converge/gnupg /bin/bash scripts/converge.sh --stack media --release
```

It lists what it releases, writes `revision=`, `at=` and `by=` (the account
and the address the SSH session came from) to
`git rev-parse --git-path homelab-release-<stack>`, and converges at once.
The release covers `main` as fetched by that run. A merge a minute later
waits its own four hours. Doing nothing is also fine: each host applies a
held commit on the first run after its time is up, and the alert resolves.

**One is not yours: freeze every host first, then look.** One line each:

```zsh
ssh robo@10.0.99.20 "make -C /home/robo/code/Gerrrt/HomeLab converge-freeze STACK=observability REASON='merge not mine'"
```

```zsh
ssh rabbit@10.0.99.40 "make -C ~/code/Gerrrt/HomeLab converge-freeze STACK=sensitive REASON='merge not mine'"
```

On `smaug`, as root in the TrueNAS shell, one line:

```bash
cd /mnt/erebor/apps/converge/HomeLab && TEXTFILE_DIR=/mnt/erebor/apps/textfile GNUPGHOME=/mnt/erebor/apps/converge/gnupg /bin/bash scripts/converge.sh --stack media --freeze 'merge not mine'
```

That writes the same freeze record a failed deploy does, so `DeployFrozen`
fires and every run is report-only until `make converge-unfreeze`
(§"When a deploy fails"). Then treat the GitHub account as compromised: sign
in from a known device, revoke its sessions and tokens, and revert the merge on
`main`. Unfreeze each host only once `main` is back to something you made.

## When it refuses

Every one of these leaves the host running what it was already running. None of
them is an emergency, and none of them is fixed by re-running the timer.

### The tree is dirty

```text
error: the deployment checkout has uncommitted changes (above).
```

Someone edited a file on the deployment host instead of in the repository.
Convergence has stopped and will stay stopped — this is the drift that used to
be destroyed silently at the next deploy.

Look at it first, then choose. There is no third option and no `--force`. On
`trinity` the checkout is `~/code/Gerrrt/HomeLab` rather than `robo`'s:

```bash
git -C /home/robo/code/Gerrrt/HomeLab status
```

```bash
git -C /home/robo/code/Gerrrt/HomeLab diff
```

To keep it, get it into the repository the normal way — a branch, a pull
request, CI. To discard it, `git checkout -- .` in that directory, and delete
any untracked files the status listed.

On `trinity` the usual dirty file is `secrets/sensitive.sops.yaml`, because
`make secrets-edit STACK=sensitive` was run in the deployment checkout and the
change is waiting for its pull request. `converge-sensitive` refused like this
at about 05:30 UTC on 2026-11-27 and again on 2026-11-28, both times during a
Glance secrets edit (#1779, #1796). Each one cleared within the hour, once the
pull request merged and the checkout was pulled back onto `main`, but
`ScheduledJobFailed` fired for each. Edit secrets from a worktree instead. The
age key is per user rather than per tree, so `make secrets-edit` works the same
from one:

```bash
git -C ~/code/Gerrrt/HomeLab worktree add -b gerrrt/some-secret ../secret-edit origin/main
cd ~/code/Gerrrt/secret-edit && make secrets-edit STACK=sensitive
```

Commit, push and merge from the worktree. Converge then deploys the merged
secret on its next run, and the deployment checkout never goes dirty.

### The tree is on another branch

```text
error: the deployment checkout is on 'gerrrt/some-work', not main.
Convergence only ever fast-forwards main. Someone left this checkout
somewhere else; put it back deliberately rather than letting a timer do it:
  git -C /home/robo/code/Gerrrt/HomeLab switch main
```

This one recurs, because the deployment checkout is also the tree people author
from — `prometheus`'s `robo` tree moves through dozens of branches in a working
day — and the hourly timer does not wait for that work to finish. Convergence
only ever fast-forwards `main`, so a converge that fires while a branch is
checked out refuses exactly as above, and its `ScheduledJobFailed` fires with
it.

No branch configuration is deployed — the branch check runs before any fetch or
`make up`. That is not the same as no effect: `revive_stopped` runs earlier in
the same pass, so a converge that then refuses may already have restarted a
stopped stack service, brought back on its last-applied configuration rather
than the branch's (see *When a service is stopped*). What the gate prevents,
every time, is shipping a half-finished branch.

`ScheduledJobFailed` reads the job's last exit code, so it clears on the next
*successful* converge — the checkout on `main` **and** clean, since uncommitted
edits carried across the switch are their own refusal. Put the tree back with
the `git switch` the error prints; if the alert outlives a run that should have
passed, the journal says what the last one refused on:

```bash
journalctl -u 'homelab-converge*' -n 20 --no-pager | grep homelab-deploy
```

While branch work is in flight the converge refuses on every run it overlaps,
so `ScheduledJobFailed` flaps for as long as the tree is left off `main` —
benign, but noisy. Authoring from a `git worktree` keeps the deployment
checkout on `main` while the work goes on, and the timer stays quiet.

### The tip did not verify

```text
error: <sha> did not verify (signature: E, key: B5690EEEBB952194).
```

`signature: E` means gpg could not check it at all, which almost always means
the key was never imported — do the import above.

```text
error: <sha> did not verify (signature: N, key: ).
```

`signature: N` means the commit carries no signature. `main` moved by something
other than a GitHub merge: a direct push past the pull request, or a tip served
by something that is not GitHub. **Look at it before you deploy it.**

```bash
git -C /home/robo/code/Gerrrt/HomeLab log --show-signature -1 FETCH_HEAD
```

If it is genuinely yours and you want it anyway, deploy it deliberately and by
hand rather than teaching the timer to ignore signatures:

```bash
/home/robo/code/Gerrrt/HomeLab/scripts/converge.sh --allow-unsigned
```

### CI did not pass, or has not finished

```text
error: CI did not pass on <sha> (above).
```

Before deploying a tip, convergence asks GitHub for the tip's own check-runs. These are
the four required `ci.yml` jobs that run on a push to `main`: Lint, Validate
configs, Boot hardened services and Secret scan. It lists each with its state above the
error ([#833](https://github.com/Gerrrt/HomeLab/issues/833)). It asks
anonymously, and only on a run with something to deploy.

The ruleset on `main` requires those checks before a merge
(`.github/rulesets/main.json`), so a red tip reaching `main` at all means the
ruleset was loosened, a check failed on the push run after passing on the pull
request, or someone merged with a bypass. Check the first:

```bash
make check-ruleset
```

Then fix `main` the usual way, with a new pull request. If the red tip is
genuinely what should run, deploy it deliberately and by hand:

```bash
/home/robo/code/Gerrrt/HomeLab/scripts/converge.sh --allow-red
```

`DeployTipRed` fires after two runs see the same red tip.

Only a check that **finished and failed** is a refusal. In these cases the tip
is a wait instead:

- A check is still queued or running.
- A check has no run at all.
- A check was `cancelled`.
- GitHub did not answer.

A wait on the tip does not mean staying put
([#1026](https://github.com/Gerrrt/HomeLab/issues/1026)). On a busy `main` a new
tip usually lands before the last one's CI finishes, and on 2026-10-07 that held
trinity on one revision for hours while newer commits had passed. So the run
walks `main`'s first-parent history down from the tip, newest first, and deploys
the first commit that:

- is a fast-forward from what the host runs,
- carries a good signature from the pinned key, and
- passed CI.

A red commit on the way is skipped, because a newer green commit carries its
changes. A commit that does not verify is skipped whatever its CI says, and
`--allow-unsigned` does not reach it. The journal names each commit it skipped
and why, and `homelab_deploy_ci_fallback` is `1` on a run that deployed one.

The walk looks at most `HOMELAB_CONVERGE_WALK` commits (default 10) below the
tip, counting skipped ones. The API calls are anonymous, 60 an hour per address,
and `prometheus`, `trinity` and `smaug` share one. So an ask that fails stops the walk,
and a tip whose own ask failed is not walked at all. Either way, with nothing
found, the run says so, exits 0, stays where it is, and the next hourly run
asks again.

A fallback whose `make up` failed is retried on the next run even if nothing
newer has passed: the walk offers the unapplied HEAD as its last candidate.

CI on `main` takes about four minutes, so a wait is normally one hour's delay at
most. `DeployBehind` fires once three hours pass with no run able to move the
host: a run that deployed a commit below the tip resets it. When it does, the
lines above the warning in the journal say which check is holding it:

| What the journal shows | Usual cause | What to do |
| --- | --- | --- |
| `missing` | A job in `ci.yml` was renamed | Rename it in `REQUIRED_CHECKS` in `converge.sh` and in `.github/rulesets/main.json`, together |
| `cancelled` | A manual cancel on the tip's run | Re-run it in GitHub |
| no lines at all | The API is unreachable, or the anonymous rate limit was hit | It clears by itself |

### It is not a fast-forward

```text
error: <sha> is not a fast-forward from <sha>.
```

Either `main` was rewritten, or somebody committed on the deployment host. The
two commands the error prints tell you which — the second one lists commits the
host has that `main` does not.

A rewritten `main` is a human decision to re-point the host at, and local
commits on the deployment checkout want rescuing to a branch before anything
else happens. Convergence deliberately resolves neither, because both
resolutions can roll the host onto a revision somebody replaced on purpose.

### It refuses the directory

```text
error: refusing to converge /home/robo/code/Gerrrt/HomeLab/.claude/worktrees/...
```

You ran it from a worktree or a second clone. `make render` writes into the
`.rendered/` of the tree it runs from, and no container mounts a worktree's
copy — so converging there would report success and change nothing. Run it from
`/home/robo/code/Gerrrt/HomeLab`, or on `trinity` from `~/code/Gerrrt/HomeLab`
with `STACK=sensitive`. A bare `make converge` on `trinity` lands here too: it
names `robo`'s checkout, which is not the one serving the tier.

## If something goes wrong

| Symptom | Cause | Fix |
| --- | --- | --- |
| `DeployUnverified` right after install | GitHub's key is not in `robo`'s keyring, so nothing can verify | The import above. This is the expected state between installing the timer and doing it |
| `DeployUnverified` with the key present | `HEAD` is a commit that did not come through a pull request — usually someone committing on the host | `git log --show-signature -1` on the host. Get the commit onto a branch and merge it properly |
| `DeployDrifted` | A file was edited on the deployment host | §"The tree is dirty". The edit is still there — this alert exists because it used to not be |
| `DeployBehind` **with** `DeployApplyDisabled` | Report-only mode — the host is fetching and recording but not applying | Working as intended. §Letting it act when you want it to deploy |
| `DeployBehind` **without** `DeployApplyDisabled` | Convergence is genuinely refusing | `journalctl -u homelab-converge.service -n 50` names the refusal; every case is in §When it refuses |
| `DeployFrozen` | A `make up` under converge failed, and the stack is frozen: nothing applies until a person clears it | §"When a deploy fails" |
| `DeployUnapplied` **with** `ScheduledJobFailed` | The checkout moved and `make up` is failing on it. Since ADR-0164 the first failure freezes the stack, so this pair means a `make up` by hand is failing | `journalctl -u homelab-converge.service -n 50`; the failure is `make up`'s own, so [`deploy-stack.md`](deploy-stack.md) §Troubleshooting |
| `DeployUnapplied` **with** `DeployApplyDisabled` | Report-only, and something moved the checkout by hand | `make up` from the checkout, or let it act |
| `DeployApplyDisabled` you did not expect | Somebody set `HOMELAB_CONVERGE_APPLY=0` and it was forgotten | That is what this alert is for. `grep CONVERGE /etc/default/homelab-timers` |
| A merged change is on disk but the stack does not have it | Report-only mode applies nothing, and Prometheus re-reads rule files only on reload | `make reload`, or `make up` if compose or a rendered file changed. Expected in this mode — §Start in report-only mode |
| Prometheus has fewer alerting rules than the repository | The same thing: a rule file landed and nothing reloaded | `make reload`. Loki polls its rule directory and updates on its own, so Loki being current is not evidence that Prometheus is |
| `DeployBehind` with `ScheduledJobFailed` | The refusal is real and recurring | The journal names it; every case is in §"When it refuses" |
| `DeployRecordMissing` for one host | That host declares a converge job but its `homelab-deploy.prom` is not arriving, while another host's is — so `DeployMetricsAbsent` stays quiet | The file on that host, then `journalctl -u 'homelab-converge*' -n 50` there. On `trinity` right after install, the priming run has not written it yet |
| `DeployMetricsAbsent` | `homelab-deploy.prom` stopped arriving, while the backup metrics still do | Two separate files fail independently. Check `node_textfile_scrape_error`, then the file itself. If the timer was never installed, `make install-timers` |
| `homelab_job_last_exit_code{homelab_job="converge"}` is 75 | It never started — the weekly backup held the `backups` lock for the full 900s | Expected at most once a week, on Sunday. Persistent means a backup is hanging: `systemctl list-units 'homelab-*'` |
| `homelab_job_last_exit_code{homelab_job="converge-sensitive"}` is 75 | The 04:25 run waited out `homelab-backup-sensitive`'s hold on the `backups` lock | Expected occasionally. Every night means the backup is hanging |
| The stack restarted at 03:25 and nobody deployed | Somebody merged a pull request | Working as designed — ADR-0021 §Consequences. `journalctl -u homelab-converge.service` names the revision |
| Convergence succeeds but a config change did not take | The container reads its config once at startup and nothing reloaded it | `make up` runs `reload-config.sh`, so this should not happen. If it does, it is a bug in that script's service list, not in convergence |
| `git fetch` fails every hour | No egress to github.com, or DNS | The host stays where it is, which is correct. `homelab_deploy_behind_commits` goes to `-1` rather than lying about the lag |

## Converge within minutes of a merge

The hourly timer is the backstop. The *Deploy ping* workflow and a listener on
`prometheus` and on `trinity` (not `smaug`) make a green merge converge about two minutes after CI finishes
([ADR-0159](../adr/0159-kick-converge-from-a-ci-green-ping.md)). The ping
carries no authority: the host's own converge unit runs, with every gate above.

Once, in the repository's settings, add the Actions secret `DEPLOY_PING_TOPIC`.
Its value is a random topic name of 20 or more characters, made of letters,
digits, `-` and `_`:

```bash
openssl rand -hex 16
```

Then on `prometheus`, and on `trinity` with `--profile sensitive`:

```bash
sudo install -m 0600 -o root -g root /dev/null /etc/default/homelab-deploy-listen
sudoedit /etc/default/homelab-deploy-listen      # DEPLOY_PING_TOPIC=<the same topic>
sudo scripts/install-deploy-kick.sh --install    # --profile sensitive on trinity
scripts/install-deploy-kick.sh --status
```

After the next merge, `journalctl -u homelab-deploy-listen -u homelab-converge-kick`
shows the ping, and two minutes later the converge unit's journal shows a run.

The topic stays out of every command line. The listener hands it to `curl` on
stdin, and `--status` prints each unit's state, not `systemctl status`, whose
process lines are full command lines. Converge does not update the listener:
it runs a copy in `/usr/local/lib/homelab`. After a change to
`scripts/deploy-listen.sh`, run `--install` again on each host. It restarts
the listener on the new copy.
To stop it on one host, run
`sudo systemctl disable --now homelab-deploy-listen homelab-converge-kick.path`.
To stop every ping, delete the secret.

## Turning it off

The timer is one of several installed together; removing just this one:

```bash
sudo systemctl disable --now homelab-converge.timer
```

On `trinity`, `homelab-converge-sensitive.timer`. `make validate` there then
fails until it is back, because a tier that serves without converging is the
hand-deployed state #533 ended.

The host then stays on whatever revision it is on until someone runs `make up`
or `make converge`, which is exactly the pre-#99 model. `homelab-deploy.prom` is
deliberately left in place — deleting it would make the host look like it had
never deployed rather than like it had stopped converging, and those are
different things.

`make install-timers` puts it back (`PROFILE=sensitive` on `trinity`).
