# ADR-0176: Drill a restore of the newest volume set every month

**Status:** Accepted · 2026-12

> [!NOTE]
> Partly superseded, by [ADR-0206](0206-encrypt-the-backups-to-keys-no-host-holds.md), in its timer: the sets are
> encrypted to keys `prometheus` does not hold, so the drill is run monthly by
> the operator with the key brought for that run. What it checks is unchanged.
> The text here is left as written, per ADR-0001 and ADR-0115.

## Context

The estate's volume sets are written every Sunday and re-read every night:
`verify-backups` proves each archive decrypts, hashes to its manifest and
holds the volume its name claims. That is evidence a set can be read, not
that a restore works. A restore has been rehearsed once, on 2026-08-29
([`restore-the-stack.md`](../runbooks/restore-the-stack.md)), by hand.

That rehearsal's main lesson is why "the stack came back up" proves nothing:
dashboards, rules and datasources come from git, so a stack over empty
volumes looks healthy. The only proof is data that predates the set's stamp.

The 2026-11-30 audit handoff put a monthly restore drill in Q1. On
2026-12-04 the owner chose an automatic drill on the host over a monthly
reminder to do it by hand.

## Decision

**On the first Sunday of each month, a timer restores the newest
observability set into scratch volumes, checks what came back predates the
set, removes the volumes, and writes the result for Prometheus.**

- **It never touches the live stack.** `scripts/restore-drill.sh` does not
  call `restore-volumes.sh`, whose second phase stops the stack and
  overwrites volumes behind a typed confirmation that stays a person's. It
  extracts each archive into a volume it creates, under a project name that
  must start with `restore-drill`, and refuses to start if one already exists,
  so it only ever writes to a volume it made in that run. A lock of its own
  keeps two drills, by timer or by hand, from sharing those names.
- **It does not boot the stack.** Booting would need the rehearsal's overlay,
  an internal network and loopback binds to keep a second Alertmanager and
  exporter off the real channels and devices. Each volume is read offline
  instead, with the services' own pinned images: files came back and none is
  newer than the stamp; `promtool tsdb list` reads Prometheus's TSDB and its
  newest block ends within three days before the stamp; `grafana.db`, opened
  read-only by the host's Python, passes `quick_check` and its oldest user
  predates the stamp; Alertmanager's `nflog` and `silences` are there. First,
  every archive must match its manifest's sha256 and pass the nightly decrypt
  check, and the filesystem must hold the archives' measured decompressed
  size plus a reserve for the live stack (10 GB by default).
- **Only the newest set counts.** A drill of an older set, for diagnosis,
  prints its checks and records nothing. Removing the scratch volumes is
  itself a check, made before the result is recorded.
- **It reports per check.** `restore-drill-checks.prom` carries a 0 or 1 for
  each check and the time of the last full pass. `RestoreDrillFailed` names a
  failed check the same morning. `RestoreDrillMissed` fires when nothing has
  passed in 36 days, which is the monthly promise. The job's generic
  `ScheduledJobStale` is held to seventy days, twice the longest gap between
  first Sundays, by the rule every job in `install-timers.sh` follows.
- **It shares the `backups` lock** with the backup and verify jobs, so it
  never reads a set the weekly prune is deleting.
- **Control BKP-08** in the catalogue states the claim, with the job as its
  evidence.

## Consequences

- The owner installs the timer with `make install-timers` on the host and
  runs the first drill by hand with `make restore-drill`, recorded under
  `docs/exercises/`. Until then nothing has run on real data: the checks are
  proven against the throwaway sets of `restore-drill.sh --self-test`, and the
  `promtool` parse against a generated TSDB.
- A drill needs free disk for the decompressed set plus the reserve for an
  hour each month, and decompresses the set twice. If the host lacks the room,
  the drill fails `host/space` and says so.
- It does not prove the stack boots and serves on the restored data, which
  only the rehearsal did. It does not cover `oracle`'s copy or the sensitive
  tier's sets on `trinity`; a second drill there is a separate decision.
