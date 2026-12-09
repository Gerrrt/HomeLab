- **The first Phoenix drill: the repository rebuilt the lab domain, and set
  the RTO at 5 hours.** The six guests were backed up to `golem`, destroyed,
  and rebuilt from `tpl-ws2025-eval` (912) and `tpl-win11-pro` (911) by
  `tofu/` and `ansible/lab-domain.yml`, from `phoenix`, following
  [`build-the-lab-domain.md`, *Rebuild from the pipeline*](../runbooks/build-the-lab-domain.md#rebuild-from-the-pipeline)
  ([ADR-0156](../adr/0156-time-a-repository-only-rebuild-of-the-lab-domain-each-quarter.md)).
  Timed by `scripts/phoenix-drill.sh`:

  | Phase | Finished (UTC) | Took | Elapsed |
  | --- | --- | --- | --- |
  | templates | 2026-12-09 04:45 | 0h 15m | 0h 15m |
  | backup | 2026-12-09 05:52 | 1h 06m | 1h 21m |
  | destroy | 2026-12-09 06:00 | 0h 08m | 1h 30m |
  | apply | 2026-12-09 06:32 | 0h 32m | 2h 02m |
  | configure | 2026-12-09 17:10 | 10h 37m | 12h 39m |
  | verify | 2026-12-09 17:36 | 0h 26m | 13h 05m |
  | finished | 2026-12-09 17:36 | 0h 00m | 13h 06m |

  The tagged stages ran 06:33 to about 08:25 UTC with no stage failing (the
  forest's clock-source read retried a few times, then passed). The final full
  run came after a pause overnight, so `configure` holds about 8h 45m of
  waiting, and the work took about 4h 30m. The RTO comes from the working
  time, rounded up, and `run-the-phoenix-drill.md` now says how a pause is
  handled. The result is *missed*:
  - two prompts written for bash failed in zsh, root's shell on `phoenix` and
    `Saruman`, and were run in corrected form
    ([#2185](https://github.com/Gerrrt/HomeLab/issues/2185)). This PR fixes
    the page;
  - the full run after the stages reported `changed` on all six: the local
    Administrator rotation on the four members and endpoints, and
    `dns_forwarder`, the honey account, `weakness_maq` and
    `weakness_spooler` on the DCs
    ([#2184](https://github.com/Gerrrt/HomeLab/issues/2184)).

  Everything else held: both template smoke tests, six encrypted and verified
  backups, a destroy and an apply of exactly six, `lab-known-hosts.sh`,
  `verify.yml`, and both endpoints activated on their retail keys (`DGPKG`,
  `4GDGT`) without the key on a command line. The four servers read
  `TIMEBASED_EVAL`, 180 days and a rearm count of 0, so the evaluation ends
  about 2027-06-07 and `LabWindowsEvaluationExpiring` fires about 2027-05-08.
  Before the drill, #2182 wrote down three steps the rebuild had left to
  memory.
