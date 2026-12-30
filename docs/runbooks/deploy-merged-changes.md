# Runbook: Get merged changes onto the hosts

A merge to `main` deploys itself on three hosts only: `prometheus`, `trinity`
and, since [ADR-0148](../adr/0148-converge-smaug-from-a-root-owned-checkout-on-the-pool.md),
`smaug`. Every other host takes a change by hand, in its own way, and some
changes have to go in a set order. This page is the map: what changed, which
hosts it touches, what to run on each, and in what order.

It restates no procedure. Each host's steps live in the runbook or README
linked from its section, and that page wins where the two differ.

## Read this part first

| Host | What it runs from this repository | How a change gets there |
| --- | --- | --- |
| `prometheus` | `stacks/observability`, the estate's timers | itself, hourly ([`converge-the-host.md`](converge-the-host.md)) |
| `trinity` | `stacks/sensitive` | itself, hourly (same runbook, §On trinity) |
| `oracle` | `stacks/wiki` | by hand, verified ([`stacks/wiki/README.md`](../../stacks/wiki/README.md#deploying-a-change)) |
| `alexander` | `stacks/lab` | by hand: `git pull`, `make up STACK=lab` |
| `odin` | `stacks/soc` | by hand: `git pull`, `make up STACK=soc` |
| `fenrir` | `stacks/sensor` | by hand: `git pull`, `make up STACK=sensor` |
| `eden` | `stacks/bloodhound` | by hand: `git pull`, `make up STACK=bloodhound` |
| `fimbulwinter` | `stacks/bloodhound`, as an instance | by hand: `git pull`, `make up STACK=bloodhound INSTANCE=fimbulwinter` ([`build-fimbulwinter.md`](build-fimbulwinter.md)) |
| `garuda` | `stacks/analyst` | by hand: `git pull`, `make up STACK=analyst` |
| `phoenix` | `tofu/` | by hand: `git pull`, then plan and apply ([`provision-lab-guests.md`](provision-lab-guests.md)) |
| `smaug` | `stacks/media`, its root-run collectors | itself, hourly (`converge-the-host.md`, §On smaug) |
| agent hosts | the Alloy agent | `deploy-agent.sh`, from the Mac |
| agent hosts | the textfile collectors | `make install-agent-collectors`, from the Mac |

Three rules decide the order:

- **Servers before clients.** A change that moves both ends of a connection
  deploys the end that answers first: the lab's ingest proxy on `alexander`
  before any lab agent, and the estate's on `prometheus` before `oracle`'s
  and `Saruman`'s agents.
- **`phoenix` plans only with `gandalf` up.** The tree's second provider reads
  `gandalf`, so every `tofu plan` needs it up
  ([ADR-0116](../adr/0116-build-the-range-attack-vm-with-opentofu-and-prove-it-with-a-script.md)).
  It is always on since
  [ADR-0125](../adr/0125-keep-gandalf-on-and-stop-ragnarok-on-a-timer.md), so
  this matters only when it is down.
- **A runbook's own order beats this page's.** When a change comes with
  steps of its own (a TLS move, a rebuild), do them in the order that
  runbook gives.

## 1. Find what changed

On the Mac, `git pull` first: `deploy-agent.sh` and
`install-agent-collectors.sh` ship this checkout's files, so a stale checkout
ships stale files.

Then list what changed since a host was last deployed. That is not the
checkout's `HEAD`: a `git pull` whose `make up` failed, or never ran, moves
`HEAD` and leaves the old configuration running (the 2026-10-01 incident in
`scripts/record-applied.sh`). For a host deployed by `make up`, read the
revision its last finished `make up` recorded, and compare that with `main`:

```bash
git fetch origin main && ./scripts/record-applied.sh --read lab
```

```bash
git diff --stat <the printed revision> origin/main -- stacks/lab stacks/observability/alloy scripts Makefile
```

Use the host's stack and path from the table above. An empty or `-dirty`
record means nothing is known about what runs: deploy, do not skip. A stack
reads more than its own directory. Every lab stack mounts files from
`stacks/observability/alloy/`, and `make up` runs scripts from `scripts/` and
the `Makefile`, so those paths count for every host.

For the tools run from the Mac, compare these paths against the last
deploy you know of:

- **The agent:** `stacks/observability/alloy/`, the image pin in
  `stacks/observability/compose.yaml`, and `scripts/deploy-agent.sh`.
- **The collectors:** `scripts/collect-*`, `systemd/agent/` and
  `scripts/install-agent-collectors.sh`.

Changes to `.github/` and to offline-only validation need nothing below. Not
every file under `docs/` or every `check_*` script is offline-only, though:
`make up` runs `scripts/check_mounted_config.py`, and the `firewall-claims`
timer reads `docs/firewall-claims.yaml`. A merge that touched one of those
reaches the hosts that run them.

## 2. `prometheus` and `trinity`

Nothing to do, unless the change is urgent or the host is in report-only
mode. Every hour each host fetches `main`, verifies its signature and CI,
and fast-forwards. A docs-only merge lands on that run. One that changes
anything a deploy runs waits out the four-hour [code hold](converge-the-host.md#when-code-is-held)
and any quiet window first, then gets its `make up`.

- **Now, not at the next run:** `make converge` on `prometheus`,
  `make converge STACK=sensitive` on `trinity`. Neither skips the code hold:
  for that, `make converge-release` with the same `STACK`, once you have
  checked that every held merge is yours.
- **Report-only mode:** if `/etc/default/homelab-timers` holds
  `HOMELAB_CONVERGE_APPLY=0`, converge reports and changes nothing, and
  `DeployApplyDisabled` says so. Report-only does not fast-forward, so a
  bare `make up` there redeploys the old revision (and on `trinity`, without
  `STACK=sensitive`, the wrong stack). Run the converge commands above by
  hand instead: the setting is read by the timer's unit, not by your shell,
  so a hand run verifies, fast-forwards and applies. Check that your shell
  does not export `HOMELAB_CONVERGE_APPLY=0`. Or turn the timer back on
  (*Letting it act* in [`converge-the-host.md`](converge-the-host.md)).
- **A change under `systemd/`:** converge does not install units. Run
  `make install-timers` from the deployment checkout (`PROFILE=sensitive`
  on `trinity`)
  ([`schedule-maintenance.md`](schedule-maintenance.md#install)).

Either way, `make check-timers` afterwards compares what is installed with
the repository.

## 3. `oracle`

The three steps in [`stacks/wiki/README.md`](../../stacks/wiki/README.md#deploying-a-change),
*Deploying a change*: fetch from the canonical URL, check that commit's CI,
then verify its signature, fast-forward to exactly it and `up -d`. Not
`make up`: `oracle` holds no age key, by design. If the change touched
`stacks/wiki/.env.example`, compare `/opt/wiki/.env` with it afterwards. If it
touched `systemd/host/docker-.scope.d/`, install that again
([*Denying the containers swap*](../../stacks/wiki/README.md#denying-the-containers-swap-once)).

## 4. The lab stack, on `alexander`

`git pull && make up STACK=lab`. This is the lab's ingest proxy, so it goes
before any of the guests in §5 when they changed together. If the stack's
README gives a proof for the change, run it before moving on.

## 5. The lab guests

On `odin`, `fenrir`, `eden`, `fimbulwinter` and `garuda`: `git pull`, then
the `make up` from the table (`fimbulwinter`'s names its `INSTANCE`). `eden` is on demand, so a change can
wait for its next start. Then check the guest's newest data in the lab's
Grafana is minutes old.

## 6. The agents and the collectors

From the Mac, after `git pull`:

- **The Alloy agent.** `make deploy-agent ARGS="<user>@<host>"` for `oracle`,
  `Saruman` and `trinity`, which push to `prometheus`; `trinity`'s from a
  Hicks workstation, since it does not take `prometheus`'s key
  ([`build-the-sensitive-tier-host.md`](build-the-sensitive-tier-host.md)).
  `gandalf` pushes there too, metrics only, from a Hicks workstation:
  `scripts/deploy-agent.sh --metrics-only --runtime native root@10.0.30.30`
  ([`build-the-playground.md`](build-the-playground.md)). For `oracle`, run it from the
  Mac with the agent's two tokens exported from the password manager, as
  [`add-monitored-device.md`](add-monitored-device.md) shows. Not from
  `prometheus`: its key on `oracle` reaches only the backup gate
  ([ADR-0204](../adr/0204-let-the-backup-keys-add-to-oracle-and-never-delete.md)).
  The target is `atropos@10.0.99.30`, by address
  ([#1526](https://github.com/Gerrrt/HomeLab/issues/1526)). For `phoenix` and `golem`, which
  push to the lab, add `--monitoring-host 10.0.30.40`.
  - **Tokens.** For a lab host, nothing is decrypted on the Mac: export
    `INGEST_TOKEN` and `INGEST_TOKEN_READER` from `secrets/lab.sops.yaml` on
    `alexander` first. For `Saruman`, `trinity` and `gandalf`, export them
    from the password manager.
    Header comments in `scripts/deploy-agent.sh` give the reason.
  - **Arrival check.** The script checks that the agent's data arrives. A
    missing or refused reader token, or a proxy it cannot reach, makes it
    skip that check with a warning and still exit 0. A skip is not proof
    either way.

    From the Mac it is **always** skipped for the four agents that push to
    `prometheus`: Hicks cannot reach `9090` or `3100` on `10.0.99.20`
    ([`network.md`](../network.md#hicks--vlan-50--trusted)), and should not.
    The lab's agents push to `10.0.30.40`, which Hicks can reach. After a
    skip, wait five minutes, then ask the stores over SSH. They answer on
    `prometheus`'s loopback, with no token. For `Saruman`:

    ```bash
    ssh robo@10.0.99.20 "curl -sG http://localhost:9090/api/v1/query --data-urlencode 'query=time() - timestamp(up{instance=\"Saruman\"})'"
    ```

    ```bash
    ssh robo@10.0.99.20 "curl -sG http://localhost:3100/loki/api/v1/query --data-urlencode 'query=sum(count_over_time({host=\"Saruman\"}[5m]))'"
    ```

    The answer is the second number in each `"value"` pair; ignore the long
    `stats` block Loki prints after it. The first query gives the age in
    seconds of each job's newest sample: expect two results, or three on a
    Docker host, each about a minute or less. The second counts log lines:
    expect more than 0, and skip it for `gandalf`, which ships no logs. The
    wait matters: sooner than five minutes, the count can include lines the
    old agent sent. An empty result means nothing arrived.
- **The collectors.** `make install-agent-collectors AGENT=<user>@<host>
  ARGS='--only <collector>'`, for each changed collector and each host that
  runs it. Without `--only` the installer tries every collector and starts
  each one whose prerequisites it finds, so an update to one can start
  others. Check a host first with `--check --only <collector>`, which
  changes nothing. The host's build runbook lists which collectors it
  runs.

## 7. `phoenix`

1. `git pull` in its checkout.
2. Check `gandalf` is up (it is always on, ADR-0125), and source `phoenix.env` as
   [`provision-lab-guests.md`](provision-lab-guests.md) does.
3. `tofu -chdir=tofu plan`. Read every line: the plan must touch only the
   guests the change meant to touch. Anything else is a stop, not an apply.
4. Apply, then whatever post-apply step the guest's runbook gives. For
   `ragnarok` that is always `scripts/finish-attack-vm.sh`; until it passes,
   forwarding is not off ([`build-the-playground.md`](build-the-playground.md),
   §5).

## 8. `smaug`

`smaug` converges itself, like §2's hosts, since
[ADR-0148](../adr/0148-converge-smaug-from-a-root-owned-checkout-on-the-pool.md).
TrueNAS's cron runs `converge.sh --stack media` hourly, as root, from
`/mnt/erebor/apps/converge/HomeLab`. A merge to `stacks/media`, or to a
collector that `smaug`'s cron runs, is deployed on the first run after its
four-hour hold. To run converge now, as root on `smaug`, which does not skip
the hold (the release line for `smaug` is in
[`converge-the-host.md`](converge-the-host.md#when-code-is-held)):

```bash
bash /mnt/erebor/apps/converge/HomeLab/scripts/smaug-converge.sh; tail -n 15 /mnt/erebor/apps/converge/last-run.log
```

A refusal is in that log, and in the same alerts as on the other hosts
([`converge-the-host.md`](converge-the-host.md), §On smaug).

## Open one-time steps

Some merges come with a step that is run once and is then done. Each one is
listed here while its issue is open, and leaves this page when the issue
closes.

None is open.

## If something goes wrong

| Symptom | Where to look |
| --- | --- |
| Converge refused | [`converge-the-host.md`](converge-the-host.md), *When it refuses*, by the refusal's own words |
| `oracle`'s step 3 stopped at a `&&` | the list under that step in the wiki's README names what each test refuses |
| A lab agent logs `x509` or `connection refused` | `alexander` is behind the agent: §4 first |
| `make up` failed naming a service | the service's healthcheck output is in the failure; [`recover-a-container-without-its-ports.md`](recover-a-container-without-its-ports.md) if it lost its ports |
| `tofu plan` hangs or fails on the `gandalf` provider | `gandalf` is off, or `phoenix.env` lacks the `TF_VAR_gandalf_*` lines |
| `smaug` did not take a merge | `/mnt/erebor/apps/converge/last-run.log` on `smaug`, then *When it refuses* in [`converge-the-host.md`](converge-the-host.md) |
