# Runbook: Run the Phoenix drill

**Target:** the six lab-domain guests on `Saruman` (VMIDs 150–155), rebuilt
from the repository by `phoenix`
**Time:** 5 hours, the recovery time objective (RTO) the first drill set on
2026-12-09. That is its working time, rounded up. Its clock read 13h 06m,
because it ran across a night; §5 says how the two differ
**You will need:** everything [`build-the-lab-domain.md`, *Rebuild from the
pipeline*](build-the-lab-domain.md#rebuild-from-the-pipeline) step 1 lists,
about half a day, and nothing else in the lab running that needs the domain

The drill asks one question: **can the repository alone rebuild the lab
domain, and how long does it take?** "Alone" means the repository, the age
key, `phoenix.env` and the two templates. No notes, no memory, and no edits
to a guest by hand. Anything that has to be done by hand is a finding,
because a step that exists only in someone's head is lost with them.

It is that runbook's rebuild, timed. The steps are the ones there. This page
adds the stopwatch, the rules that make a run count, and the record
([ADR-0156](../adr/0156-time-a-repository-only-rebuild-of-the-lab-domain-each-quarter.md)).

> [!CAUTION]
> This destroys the six guests. Step 3 of the rebuild, the backup to
> `golem`, is not optional here: it is what you go back to if the drill
> finds the repository cannot rebuild them. Never widen the destroy target
> past the six; the rebuild page says why.

---

## 0. When

Once a quarter, and after any change that the rebuild depends on: a new
template, a `tofu/` provider bump, a role added to `ansible/lab-domain.yml`,
or a Windows Server evaluation licence that has to be re-armed anyway.

## 1. The rules for a run that counts

- **The repository is the procedure.** Follow
  [*Rebuild from the pipeline*](build-the-lab-domain.md#rebuild-from-the-pipeline)
  from `main` as it stands that day. Do not read ahead in an old terminal's
  history.
- **Anything done by hand is written down at the time,** with the phase it
  belonged to. Each one becomes an issue, and the run's result is *missed*
  until a later run needs none of them.
- **The clock does not stop for a fix.** Time spent working out what the
  runbook meant is part of the recovery time.

**A pause is not recovery time.** If a run has to stop overnight, as the
first one did, the clock keeps running (that is the record), but the RTO is
set from the working time, and the row says how long the pause was. A
shorter target than the clock's is the useful one: an RTO that covers a
night's sleep would pass almost any later run.

## 2. Run it, with the clock

On `phoenix`, from the checkout on `main`:

```bash
scripts/phoenix-drill.sh start "lab domain, six guests"
```

Then do the rebuild's steps, and mark each phase the moment it ends. The
names below are the ones the As-run table expects:

| After the rebuild's step | Mark |
| --- | --- |
| 2, the templates' smoke test | `scripts/phoenix-drill.sh mark "templates"` |
| 3, the backup to `golem` | `scripts/phoenix-drill.sh mark "backup"` |
| 5–6, destroy and deregister | `scripts/phoenix-drill.sh mark "destroy"` |
| 7, apply | `scripts/phoenix-drill.sh mark "apply"` |
| 8, configure | `scripts/phoenix-drill.sh mark "configure"` |
| 9, verify passes | `scripts/phoenix-drill.sh mark "verify"` |

`scripts/phoenix-drill.sh status` shows the table so far. A run that cannot
finish is dropped with `abort`, and that is a result too: write it down.

## 3. Finish, and write it down

```bash
scripts/phoenix-drill.sh finish
```

It prints the phase table and a row for §5 below. In the same PR:

- **Add the row** to §5, with *met* or *missed* and what broke.
- **The first run sets the RTO.** Round its total up to the next hour (its
  working time, if it paused, as §1 says), and put it in the **Time:** line
  at the top of this page. The next runs are
  measured against it.
- **Open an issue for each step done by hand,** and link it from the row.
- **A changelog entry** with the phase table.

Once that PR is merged, record the run on the monitoring host, so that the
100-day deadline restarts and `ScheduledJobStale` stays quiet:

```bash
make phoenix-drill-record
```

It succeeds only when §5 on `main` has a row from the last 14 days.

## 4. If the rebuild fails part-way

Stop the clock with `finish`, so the time to the failure is recorded. Then
restore the six from `golem`, as step 3 made possible
([`build-the-backup-guest.md`](build-the-backup-guest.md)), and record the
run as *missed*. The fix is a PR to the rebuild page, and the next drill is
its proof.

## 5. As run

| Date | Scope | Total | Result |
| --- | --- | --- | --- |
| 2026-12-09 | lab domain, six guests | 13h 06m on the clock, about 4h 30m of work | *Missed*: sets the RTO at 5 h. The configure loop ended about 08:25 UTC, and the final full run began after a pause overnight, so `configure` reads 10h 37m. Done by hand: two prompts written for bash failed in zsh, root's shell on `phoenix` and `Saruman`, and ran in corrected form ([#2185](https://github.com/Gerrrt/HomeLab/issues/2185)). The full run after the stages did not report `changed=0` ([#2184](https://github.com/Gerrrt/HomeLab/issues/2184)). Everything else held: both templates, the six backups, the targeted destroy and apply, `verify.yml`, both endpoints activated |
