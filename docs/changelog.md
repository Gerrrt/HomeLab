# Changelog

What happened, and what it found, in the order it happened. Newest first.

An entry is written on the day and carries its date, and it is never
rewritten: a correction is a new entry that names the one it corrects. That
is what keeps this file from going stale — every sentence here is a claim
about a date, not about now. What is *outstanding* is the other file,
[`roadmap.md`](roadmap.md), and the shape of it; status is on the issue.

Everything below the first heading was moved out of `roadmap.md` on 2026-09-20
under [#577](https://github.com/Gerrrt/HomeLab/issues/577), verbatim. Each
block is filed under the latest date it names; a block that names no date is
filed under the date of the commit that wrote it. So "above" and "below" inside
an older entry, and a line like "the #414 paragraph above", refer to the
roadmap as it read that day, and the *Done* entries keep the shape they had
there. `check_docs.py` does not check this file, for the reason its module
docstring gives: it is a record, not a claim about now.

Since 2026-12-03 an entry is written as its own file in
[`changelog.d/`](changelog.d/README.md) and folded in here every Sunday
([ADR-0169](adr/0169-write-each-changelog-entry-as-its-own-file.md)), so the
newest entries may still be there.

## 2026-12-06

- **A decoy answers on the management segment.** OpenCanary runs on
  `prometheus` as part of the observability stack, with fake FTP, telnet, web,
  MSSQL, SSH (on 2222), MySQL, RDP, VNC and Redis services on its management
  address. Nothing legitimate connects to them, so any connection raises the
  critical alert `DecoyTouched`, naming the source and the port. Typed
  passwords are blanked before the events reach Loki. The image is built from
  a digest-pinned slim Python base with OpenCanary pinned by hash, and runs
  as `nobody` with no capabilities (#2113,
  [ADR-0187](adr/0187-put-an-opencanary-decoy-on-the-management-segment.md)).

- **A CVE finding that does not apply can be answered with VEX.** An OpenVEX
  statement in `vex/` marks one image digest not affected by one finding in
  one package, with the reason. `scripts/check_vex.py` refuses anything but
  `not_affected` with a justification and an impact statement, and stops
  applying a statement after 180 days or once its digest is unpinned. The
  weekly scan lists covered findings as *Not affected (VEX)*, with the reason,
  and closes an issue whose every finding is covered. No statements yet
  (#2110, [ADR-0186](adr/0186-answer-cve-findings-that-do-not-apply-with-vex.md)).

## 2026-12-05

- **The in-house ntfy has a third user, `reader`.** It reads the three alert
  topics by bearer token and cannot publish, so a Claude Code session on the
  operator's MacBook can see what was sent without SSH to `trinity`. Its token
  is `NTFY_READER_TOKEN` in `secrets/sensitive.sops.yaml`, with its one other
  copy in `~/.config/ntfy/client.yml` on the Mac; the inventory row is
  `ntfy-reader` ([`stacks/sensitive/README.md`](../stacks/sensitive/README.md)).

- **A private audit finding now keeps its evidence, sealed.** The weekly
  audit writes the evidence to `.audit-private/<id>.md`;
  `scripts/seal-audit-evidence.sh` encrypts it with age to the recipient in
  `.github/audit-evidence-recipient` and deletes the plain text before
  anything is packaged, and audit-private-sync in Gerrrt/audit-sync decrypts
  it into the finding's Lemmiwinks issue in place of "detail to be added"
  ([ADR-0185](adr/0185-seal-private-audit-evidence-with-age.md), amending
  [ADR-0166](adr/0166-open-pending-private-findings-from-lemmiwinks.md)).
  The `audit-patch` artifact is now kept 30 days.
  The recipient is the owner's post-quantum `age1pq1…` key, so both
  workflows build age v1.3.1 with `go install` instead of apt's 1.1.

- **The two locally built images are now repeatable, and their packages are
  scanned.** `cdrip` and `probe` install their apt packages from the Debian or
  Ubuntu archive snapshot of the moment their pinned base was built, so one
  commit always installs the same versions, and a Dependabot bump of the base
  moves them together. `scripts/scan-images.sh` now builds every stack
  Dockerfile and scans the built image instead of the bare base
  ([ADR-0184](adr/0184-install-built-images-packages-from-the-snapshot-their-base-names.md),
  amending [ADR-0147](adr/0147-build-the-cd-ripper-on-smaug-from-debians-whipper.md)).
  The Silver criteria `build_repeatable` and `dependency_monitoring` now read
  Met in `.bestpractices.json`.

- **Caddy now verifies Velociraptor's GUI instead of skipping the check.**
  The `soc` and `scratch` proxies to the GUI dropped `tls_insecure_skip_verify`
  for a trust pool holding Velociraptor's own CA certificate and the name
  `VelociraptorServer`. A new one-shot, `velociraptor-ca`, copies that one
  certificate out of `server.config.yaml` on each `up`, so Caddy never sees
  the CA's key ([ADR-0183](adr/0183-verify-the-velociraptor-gui-against-its-own-ca.md)).
  The Silver criteria `crypto_certificate_verification` and
  `crypto_verification_private` now read Met in `.bestpractices.json`.

- **Cloud environment verified at rev 7: 12 PASS, 0 FAIL, 0 NOT RUN.** The
  scheduled run came from a fresh setup run provisioned
  `2026-12-05T21:24:05Z`, the first verification of a rev 7 snapshot. Row 0
  passed: `setup-sha256` equals `cloud-setup.sh --setup-sum origin/main`. All
  7 lint images were present at their pinned digests before any pull, `lint.sh
  --require-all` and `self-tests.sh --require-all` (2121 fixtures across 110
  suites) were clean, there was no sops or age material, and 52G was free. The
  rev is the one the runbook records; `get_environment` was not available to
  the session.

- **Correction to the entry on pf hygiene's user-rule labels
  (2026-12-05).** That entry says current pfSense marks a user rule with
  `label "type=user_rule"`. It is `label "tags=user_rule"`: a read of the
  live ruleset found all 249 user rules labelled `id=`, `tags=user_rule` and
  `descr=`, and the job kept refusing every read until
  `scripts/check_pf_hygiene.py` matched it. It now reads `tags`, as a
  comma-separated list that holds `user_rule`.

- **Correction to the entry on shadowed and unused firewall rules
  (2026-12-05).** The `pf-hygiene` job's first live run read none of the
  firewall's user rules and reported "0 shadowed": current pfSense marks a
  user rule with `label "type=user_rule"` and `label "descr=..."`, not the
  `USER_RULE: <descr>` label ADR-0181 describes. `scripts/check_pf_hygiene.py`
  now reads both forms, and stops with an error when it reads no user rule,
  so a misread can no longer pass for a clean ruleset
  ([ADR-0181](adr/0181-find-shadowed-and-unused-firewall-rules.md)).

- **The WAN is scanned from outside once a week.** A workflow in the private
  Gerrrt/audit-sync scans every TCP port of the address the dynamic DNS name
  resolves to and files any open port not on its expected list as a
  `wan-scan` issue in Lemmiwinks. The name, the address and the result stay
  in those private repositories
  ([ADR-0182](adr/0182-scan-the-wan-from-outside-weekly-from-audit-sync.md)).

- **Shadowed and unused firewall rules are now found.** A new gate verb,
  `pf-counters`, returns `pfctl -a '*' -vsr`, and `scripts/check_pf_hygiene.py`
  reads it every 15 minutes as the `pf-hygiene` job. `PfRuleShadowed` (warning)
  names a user rule that an earlier `quick` rule makes unreachable.
  `PfRuleUnused` (info) names one with no packets for 30 days. Rules are named
  by interface, tracker and description only. Control CFG-04. Needs `make
  firewall-gate` from a Hicks workstation and `make install-timers` on
  `prometheus`
  ([ADR-0181](adr/0181-find-shadowed-and-unused-firewall-rules.md)).

- **The office wall shows the controls catalogue as a heat-map.** A new
  recording rule, `homelab_control_window_used_ratio`, gives each control the
  share of its window its evidence has used, and the wall reads it through a
  fourteenth fixed question, `/api/q/controls`. One square per control,
  shaded by that share, takes the context card while a control is unproven
  or past 90% of its window; otherwise one line under "All quiet" says how
  many hold. Wall idea #11 is built
  ([ADR-0180](adr/0180-show-the-controls-heat-map-on-the-wall.md)).

- **Python test coverage under `scripts/` has a floor that only rises.**
  `scripts/check_coverage.py` runs every Python `--self-test` suite with
  coverage.py watching, child processes included, and holds each file and
  the total to `scripts/coverage-floors.json`: below the floor fails, and two
  points or more above it fails until `make coverage-floor` records the gain.
  CI runs it in *Validate configs*. The first measure was 68.5% over 47
  files. Control CHG-04
  ([ADR-0179](adr/0179-hold-python-test-coverage-to-a-floor-that-only-rises.md)).

## 2026-12-04

- **The badge site has no re-assess button.** This corrects the
  2026-12-04 entry on the Silver quick wins, and ADR-0171 and ADR-0178, which
  say the owner saves a section "with its re-assess button". The site reads
  `.bestpractices.json` when a level's edit page is first opened, and only
  fills answers that are still unknown. An answer already given is never
  replaced from the file: `?reanalyze=1` on the edit page's URL marks each
  one that differs with ≠, and it is changed by hand. Read from the badge
  project's `projects_controller.rb`, `chief.rb` and `repo_json_detective.rb`:
  file answers carry confidence 3.5, below the override threshold of 4. [`security.md`](security.md)
  now says so.

- **The repository works toward the OpenSSF Best Practices Silver criteria.**
  ADR-0171 and `security.md` said a one-maintainer repository could not reach
  Silver because it needs two-person review and a bus factor above one. That
  was wrong: two-person review is a Gold criterion, and a bus factor of two is
  a SHOULD at Silver.
  [ADR-0178](adr/0178-work-toward-the-openssf-best-practices-silver-criteria.md)
  amends ADR-0171, and `.bestpractices.json` now answers all 55 Silver
  criteria. The written ones are done: a code of conduct (Contributor
  Covenant 2.1), [`GOVERNANCE.md`](../GOVERNANCE.md) with the roles and
  their duties, the coding standards in `CONTRIBUTING.md`, the steps after a
  vulnerability report in `SECURITY.md`, and an
  [assurance case](assurance-case.md). Silver is not held yet. Eight MUSTs
  are answered Unmet until they are done: `access_continuity`,
  `crypto_weaknesses`, `test_statement_coverage80`,
  `regression_tests_added50`, `build_repeatable`, `dependency_monitoring`,
  `crypto_certificate_verification` and `crypto_verification_private`.

- **The first restore drill passed on the host.** `make restore-drill`
  restored set `20261129T033026Z` into six scratch volumes, and every check
  passed: the manifest and decryption checks, about 5 GiB restored, the
  Prometheus TSDB read by `promtool`, `grafana.db` sound, and Alertmanager's
  state present. The scratch volumes were then removed. The timer is
  installed. Recorded in
  [the exercise file](exercises/2026-12-04-first-restore-drill.md)
  ([ADR-0176](adr/0176-drill-a-restore-of-the-newest-set-every-month.md)).

- **Wealthfolio is deployed on `trinity`.** It came up on 2026-12-04 after
  [#2063](https://github.com/Gerrrt/HomeLab/pull/2063) merged with its two
  SOPS keys, behind Caddy at `wealthfolio.matrix.elysium`
  ([ADR-0177](adr/0177-add-wealthfolio-to-the-sensitive-tier-for-investments.md),
  [#2059](https://github.com/Gerrrt/HomeLab/issues/2059)). Its roadmap entry
  leaves, and the lines in `architecture.md`, `network.md` and `security.md`
  that said it was not yet deployed now say it is. Its restore is not yet
  proven; the readiness table still says so.

- **Wealthfolio is written into the sensitive tier, and not yet deployed.**
  The service, its Caddy block at `wealthfolio.matrix.elysium`, its two SOPS
  keys in the example file and the render step, its backup sentinel and
  restore owner, a blackbox probe, an SLO, the Glance links and the
  hardened boot in CI follow
  [ADR-0177](adr/0177-add-wealthfolio-to-the-sensitive-tier-for-investments.md)
  ([#2059](https://github.com/Gerrrt/HomeLab/issues/2059)). The CI boot signs
  in, checks that the database on disk is encrypted, and checks that the
  server process does not hold the key in its environment. Compose refuses
  an environment-sourced secret on a read-only service, so the key is
  written to a tmpfs file at start, as ADR-0177's new note records.
  ADR-0022 and ADR-0023 gain their pointer notes. Deploying it needs the two
  keys added to `secrets/sensitive.sops.yaml` on `trinity` first.

- **Correction to the entry "Wealthfolio is decided for the sensitive tier,
  and not yet built" (ADR-0176).** That decision is
  [ADR-0177](adr/0177-add-wealthfolio-to-the-sensitive-tier-for-investments.md).
  #2062 merged minutes earlier with its own ADR-0176, the monthly restore
  drill, so two ADRs held the number and `check_docs.py` failed on `main`;
  the one that landed second was renumbered.

- **Wealthfolio is decided for the sensitive tier, and not yet built.**
  [ADR-0176](adr/0177-add-wealthfolio-to-the-sensitive-tier-for-investments.md)
  adds it as the household's investment and net-worth tracker beside Actual,
  which stays the budget ([#2059](https://github.com/Gerrrt/HomeLab/issues/2059)).
  The pinned image was measured under the tier's hardening. It never runs
  unclaimed, its database is encrypted under a key that therefore has to be
  kept with the backups, and its Connect sync, AI assistant, MCP server,
  addons and custom price providers stay off. Custom providers can reach
  private addresses on purpose, so no setting can make them safe on VLAN 99.

- **A restore of the newest volume set is drilled every month.**
  `homelab-restore-drill.timer`, on the first Sunday at 07:15, runs
  `scripts/restore-drill.sh`: the newest observability set is restored into
  scratch `restore-drill_*` volumes, read offline for data that predates its
  stamp (`promtool` lists the TSDB's blocks, `grafana.db` is a database,
  Alertmanager's state is there), and removed. The live stack is never
  touched. `RestoreDrillFailed` and `RestoreDrillMissed` (36 days) read its
  textfile; control BKP-08. Not yet installed or run on the host
  ([ADR-0176](adr/0176-drill-a-restore-of-the-newest-set-every-month.md),
  [restore-the-stack.md](runbooks/restore-the-stack.md)).

- **A risky pull request now waits for the owner to read it.** A pull request
  that changes a workflow, the ruleset, `CLAUDE.md`, `.claude/`, `secrets/`,
  `.sops.yaml`, `ansible/`, `tofu/` or a gate's own script fails the new
  required check *Human read* until it carries the `human-read` label, and a
  push takes the label off. Claude is barred from the label by `CLAUDE.md`,
  because GitHub cannot tell Claude's actions from the owner's on the same
  token. The checker is read from the base commit. New control CHG-03. The
  ruleset change needs `make apply-ruleset` by an administrator
  ([ADR-0175](adr/0175-hold-risky-pull-requests-for-the-owners-human-read-label.md)).

- **The weekly audit is scanned for secrets before it publishes.** After
  Claude finishes, `scripts/prepare-audit-scan.sh` decodes the execution
  transcript, and gitleaks scans it with the patch and `pr-body.md`, using the
  same image and rules as CI's secret scan. A finding fails the job before
  the artifact is uploaded or the summary shows `pr-body.md`, so no pull
  request opens. Each run first proves gitleaks catches a planted token.
  Nothing has run it yet: the next Monday audit is the first
  ([ADR-0174](adr/0174-scan-the-audits-transcript-before-it-publishes.md)).

- **SOPS keys are dated one by one, and machine secrets alert after a year.**
  `scripts/check_secret_age.py` reads when each key of each committed
  `secrets/*.sops.yaml` last changed from `git blame` on its ciphertext line,
  since SOPS rewrites a value only when it changes. Machine secrets in
  [`controls/credentials.yaml`](../controls/credentials.yaml) now carry
  `max_age_days: 365`, and `SecretPastMaxAge` warns once a key is past its
  limit. Personal logins have no limit, following NIST SP 800-63B. `make
  secret-age` lists every key's age for the quarterly review. Today the
  oldest key changed in August 2026, so nothing is near the limit
  ([ADR-0173](adr/0173-hold-sops-keys-to-an-age-from-their-own-history.md)).
  The Miniflux row is split in two, so its database password has a limit and
  its admin login does not.

- **Every credential is in one inventory.**
  [`controls/credentials.yaml`](../controls/credentials.yaml) lists 53
  credentials: where each is kept, what it grants and its policy (rotate on
  exposure, expires, bootstrap-only, or never with the reason). Keys that
  grant nothing are listed with the reason.
  `scripts/check_credentials.py` fails CI when a key in a
  `secrets/*.example.yaml` or a committed `*.sops.yaml`, or an Actions secret
  a workflow reads, has no row,
  and warns when the quarterly access review is overdue
  ([ADR-0172](adr/0172-keep-an-inventory-of-every-credential.md),
  [`review-the-credentials.md`](runbooks/review-the-credentials.md)). The
  first review is dated today. New control ACC-01.
  ([#2051](https://github.com/Gerrrt/HomeLab/issues/2051))

- **`scripts/README.md` says which validate rows `validate.sh` skips.** It
  said `validate.sh` runs every row of its validate table but the last seven.
  The weekly audit's focus 3 found that it never calls
  `check_close_keywords.py`, which CI runs as its own workflow, and a review of
  that fix found two more it skips, `check_hardened_boot.sh` and
  `require-no-skip.sh`, both CI-only, and two of the seven,
  `check_image_metadata.py` and `check_negative_fixtures.sh`, that it does run
  through `lint.sh`. The paragraph now names all eight skipped rows and where
  each runs. Two drifts in `.github/OVERVIEW.md` are open for the owner, since
  the audit may not edit `.github/`: the Dependabot section omits the
  Dockerfile and npm entries, and it says every workflow starts from
  `contents: read` where two start from none (Refs #2044, Refs #2045). The
  timer schedules, the workflow triggers, the script rows and the flags the
  runbooks use all matched.

- **Weekly docs audit 2026-49, focus 2 (stacks).** One drift corrected. [`observability.md`](observability.md) said thirty-seven rules carry `category: security`; the Prometheus and Loki rule files carry forty-seven (fifteen in `host.rules.yaml`, seven in `range.rules.yaml`, one each in `blackbox`, `ids`, `network` and `stack`, twenty-one in Loki's `security.rules.yaml`), so it says forty-seven. This is a new entry, not an edit: it corrects the count the 2026-11-29 audit wrote. Every other check in the area was clean: ten stacks, each with a README and a line in the root README and `architecture.md`; every compose service named in its stack's README; the 199 Prometheus and 36 Loki rule counts, the 31 and 17 in `stacks/lab`, fifteen scrape jobs, eight dashboards and 159 panels; every `stacks/` path a runbook cites. No image is older than what it shows.

- **The TSP and 529 cards get a values-only sheet to read.** `glance-render`
  kept failing on both cards because the Sheets API took over Glance's 5
  seconds. Opened in a browser on 2026-12-04, every tab loaded quickly, and
  the operator found the only formula in A1. The likeliest cause, unproven,
  is that Google computes the import when the API reads a sheet nobody has
  open. `glance/apps-script/publish-prices.gs` copies the three tabs as plain
  values to a separate published sheet, and refuses to overwrite a tab from an
  import that is loading, in error or empty. The tabs and ranges are the same,
  so the cards do not change. When this was written the published sheet did
  not exist and `GLANCE_TSP_SHEET_ID` still named the import sheet; the steps
  are in `secrets/sensitive.example.yaml`.

- **The sensitive-tier host runbook's key table names every key the example
  file requires.** `build-the-sensitive-tier-host.md` listed the values to put
  in `secrets/sensitive.sops.yaml` and left out three that
  `sensitive.example.yaml` and `compose.yaml` both require:
  `HA_PROMETHEUS_AUTHORIZATION`, `WALL_HA_TOKEN` and `HA_MEDIATV_MAC`. Found by
  the weekly audit's pass over `secrets/` and the stack `.env.example` files
  (week 2026-49, focus 4). The pass found no other drift in the SOPS rules, the
  example files, `tofu/` or `packer/`.

- **A patch ring run now refreshes the package lists first.** This corrects
  the 2026-12-03 entry that read `prometheus`'s first ring 1 run as "nothing
  to upgrade": it ran at 03:30 UTC on lists from 2026-12-02 03:19 UTC, because
  `apt-daily.timer` refreshes at a random time, at 05:39 UTC that day. The
  metric then read 25 pending security updates. `robo` ran
  `apt-get full-upgrade` at 14:07 UTC, and none was left when read on
  2026-12-04 at 03:03 UTC. Any ring host could miss a slot this way; whether
  `golem` and `odin`, which also found nothing on 2026-12-03, did so was not
  checked. `configure-patching.sh` now writes a fourth file, a drop-in that
  runs `apt-get update` before the upgrade and carries on if it fails. It has
  not been installed on any host: every ring host reads one `MISSING` from
  `--check` until `--install` is run there again. The same entry's 33 packages
  on `fenrir` were 34, counted from its log.

- **The weekly audit's sandbox starts, and its proof can pass.** This corrects
  the 2026-12-01 entry on the audit sandbox failing closed: as written, it
  could not have run. The audit has not run since that change. The same job,
  moved into the private review repository, failed closed on its first run on
  2026-12-03 for two reasons.
  - On the ubuntu-26.04 runners, the AppArmor profiles
    `bwrap-userns-restrict` and `unprivileged_userns` strip the nested user
    namespace that Claude Code's sandbox makes, so every command failed. A new
    step, *The sandbox can nest*, unloads them and stops the job before
    Claude runs if a nested namespace still cannot be made.
  - The probe, `touch ~/sandbox-probe`, was refused by Claude Code's
    permission check ("outside the working directories") before it reached
    the sandbox. A file probe under `.git` is refused as "sensitive" too. The
    probe is now `git ls-remote https://example.com/probe.git`: the
    permission rules allow it, the sandbox's network proxy blocks it, and
    *Prove the sandbox was on* passes only on Claude Code's report of that
    block. [`security.md`](security.md) says so.

- **`network.md`'s Skids pool rows say pool, and the fourth HomePod is in the
  table.** With the gate on `morpheus` updated, `network-inventory` read the
  firewall for the first time on 2026-12-04 and failed on six addresses on
  VLAN 20. Five, `.101`, `.103`, `.104`, `.107` and `.108`, are pool
  addresses answering with a prefix another row already lists: leases that
  moved. The sixth, `10.0.20.24`, is the HomePod reservation the 2026-11-13
  audit found, in the notes and in no row. The seven pool rows now give no
  address, as `mobile-01`'s does, so a moved lease is not a finding and a new
  device in the pool is left to the unknown-device rules
  ([ADR-0157](adr/0157-diff-the-firewalls-neighbours-against-network-md.md)).
  A prefix names a vendor, not a device, so which unit holds which lease was
  not confirmed.
  The diagram follows: four speakers, and no address on `alarm-hub`.

## 2026-12-03

- **The cloud environment's setup script is at rev 7.** Its snapshot predated
  the `setup-sha256` staleness check, so every session's banner asked for a
  rebuild. Only the `rev` line changed (6 to 7), and
  `docs/runbooks/verify-the-cloud-environment.md` mirrors the stored script.
  A session started within about an hour of the bump can still get the old
  snapshot.

- **All five probe journeys pass on `prometheus`.** With the accounts'
  logins rendered, #2032's Home Assistant password locator and #2033's
  failure paths in, and the Immich probe account's password reset by an admin
  and set back to its SOPS value (the old one had stopped logging in, cause
  unknown), the first round after a restart passed every journey:
  `home-assistant`, `immich` and `paperless` in 1.4 to 2.2 s. Glance's
  weather and Google Sheets cards timed out in the same round, logged as not
  yet failures ([runbook](runbooks/enable-the-login-journeys.md), §5).

- **`heimdall`'s throttle reading parses, and its supply has not sagged
  since boot.** This completes the 2026-12-03 entry on `heimdall`'s two
  collectors, which counted the series but did not read their values. On
  `prometheus`, `homelab_pi_throttle_read{instance="heimdall"}` reads 1, and
  all eight `homelab_pi_throttle_flag` series exist and read 0, including
  `under_voltage_now` and `under_voltage_since_boot`. So `DisplayPowerShort`
  has its input and nothing for it to fire on
  ([`build-heimdall.md`](runbooks/build-heimdall.md) §4).

- **`heimdall`'s two collectors are installed and scraped.** Prometheus on
  `prometheus` holds a `homelab_pi_throttle_read` series and a
  `homelab_wifi_signal_dbm` series for `instance="heimdall"`, so both
  collectors' timers are writing and the exporter is serving them
  ([`build-heimdall.md`](runbooks/build-heimdall.md) §4). That check
  counted the series and did not read their values. So it does not yet
  show that the throttle read parsed (`homelab_pi_throttle_read` 1), nor
  that the `homelab_pi_throttle_flag` series `DisplayPowerShort` reads
  exist. The wall's `wall-render` journey had already been passing on the
  probe.

- **The login journeys say where a login went.** After the Home Assistant
  password fix, `immich` still timed out waiting for `/photos` without saying
  where it was. It and `home-assistant` now fail with the path the page
  stopped on (never the query, which can carry a token), so a forced
  password change or a first-login page reads as `/auth/change-password`
  rather than a 45 s timeout. Only a timeout is reworded: a closed page or
  browser keeps its own message. The runbook says to clear Immich's
  *Require user to change password on first login* and log in once by hand
  ([runbook](runbooks/enable-the-login-journeys.md), §1 and §4).

- **`trinity`'s sensitive stack is unfrozen and deploying again.** This
  follows the 2026-12-03 entry on the false stale mount. Once converge on
  `trinity` had pulled the fix, `make converge-unfreeze STACK=sensitive` at
  about 21:05 UTC removed the freeze record
  ([ADR-0164](adr/0164-freeze-a-stack-after-a-failed-deploy.md)). Its
  one run then applied nothing: CI on `main`'s tip had failed "Validate
  configs", only because `check_gosu_skip.sh` hit the container registry's
  rate limit pulling Immich's Postgres image. One re-run of the failed job
  passed. The converge run at 21:40 UTC applied the tip with `unapplied=0`
  and `frozen=0`, and the mounted-config check raised nothing. So
  `DeployFrozen` has cleared, and the day's Home Assistant, Mealie and
  Miniflux updates are live
  ([`converge-the-host.md`](runbooks/converge-the-host.md)).

- **The Home Assistant login journey no longer mistakes the "Show password"
  button for the password field.** With the probe rebuilt on `prometheus` at
  21:12 UTC, `home-assistant` failed at once with a strict mode violation:
  `getByLabel(/password/i)` matched two elements, the field and the button
  beside it, whose label is "Show password". The journey now asks for the
  field as a text box. One round of it alone, in a throwaway container with
  the probe's own account, passed in 2.5 s. `immich` still fails, waiting
  45 s for a page it never reaches, and its cause is not known.

- **The capacity report prices its energy.** `capacity/energy.yaml` now holds
  `usd_per_kwh: 0.2200`, the marginal rate worked out from the current
  electric bill's line items: the second-tier energy rate plus every per-kWh
  rider and credit, with the city tax on top. The house is always past the
  first tier, so that is what the rack's kWh cost; the fixed monthly charges
  do not move with it. The last three bills' all-in averages, 0.2197 to
  0.2211, agree. The file also records that the UPS card's About page
  confirms `ups_rated_watts` at 1200 W, the figure it had assumed from APC's
  datasheet. At the 291 W the report read today, the rack uses about 7 kWh a
  day, roughly 16% of the house's 42.6, or about $560 a year.

- **Playwright 1.65.2 for the probe, image and library together.**
  Dependabot's #2019 moved the probe's base image to `v1.65.2-noble` alone,
  and its CI failed on the runner's self-test "the image's Playwright is the
  library's", as ADR-0163's note on Dependabot means it to: a library older
  than the browser it drives cannot be trusted to drive it. This bumps the
  image's digest-pinned `FROM` and the `playwright` library in
  `package.json` and its lockfile in one change, and supersedes #2019.

- **The OpenSSF Best Practices passing badge, earned.** The owner registered
  the repository on bestpractices.dev as
  [project 17454](https://www.bestpractices.dev/projects/17454), which read the
  answers from `.bestpractices.json` and reached passing on 2026-12-03
  ([ADR-0171](adr/0171-hold-the-repository-to-the-openssf-best-practices-passing-criteria.md)).
  The badge is in the README and `TRUST.md`, beside Scorecard's.

- **The OpenSSF Best Practices criteria are answered in the repository.**
  `.bestpractices.json` gives a status and evidence for each of the 67
  passing criteria, for bestpractices.dev to read when the project is added
  ([ADR-0171](adr/0171-hold-the-repository-to-the-openssf-best-practices-passing-criteria.md)).
  The criteria that were not met are closed by a new `CONTRIBUTING.md`, which
  states how a change is made and that new behaviour ships with a test.
  Registering the project and showing the badge need the owner's sign-in
  and are left on [#2027](https://github.com/Gerrrt/HomeLab/issues/2027).

- **Correction to ADR-0170's consequences.** It says cloud sessions install
  the `gh actions-lock` extension before changing a workflow's `uses:` lines.
  They cannot run it: the extension resolves references over GitHub's
  GraphQL API, which cloud sessions are refused. The lockfile for #2016 was
  generated on a workstation, and `CLAUDE.md` now says a `uses:` change
  hands that step to one
  ([ADR-0170](adr/0170-lock-every-workflows-actions-in-actions-lock.md)).

- **The login journeys' first run with accounts, and a runner that says where
  a journey stuck.** With the six `PROBE_*` keys rendered on `prometheus`,
  `home-assistant` failed twice with only `timed out after 60s`: Playwright's
  own step timeout equalled the journey's, so the race won and the step that
  hung was never named. A round that `docker restart` cut short also lost
  every journey after the one running, because an error closing its browser
  context escaped the round and nothing was written. Each step now gets three
  quarters of the journey's time, and a FAIL line carries the call log's
  "waiting for" or "navigating to" line, which names the locator or URL,
  never a line that could echo a typed password. A lost browser is launched
  again for the next journey, a failed context close is logged, and the
  round's textfile is written however the round ends. The Home Assistant
  journey finds its fields by label, as its web components' inner inputs do
  not reliably carry `name="username"`, and counts any page outside `/auth/`
  as logged in. `immich` and `paperless` had not finished a round when this
  was written ([runbook](runbooks/enable-the-login-journeys.md), §4).

- **A false stale mount froze `trinity`'s sensitive stack, and the check
  that raised it is fixed.** At 03:42 UTC on 2026-12-02, just after
  `trinity` moved to `America/Los_Angeles`
  ([ADR-0167](adr/0167-keep-trinity-on-house-time.md)), a converge
  `make up` recreated `immich-server` and then failed:
  `check_mounted_config.py` reported its `/etc/localtime` mount still stale
  after the recreate, so converge froze the stack
  ([ADR-0164](adr/0164-freeze-a-stack-after-a-failed-deploy.md)) and
  applied nothing for about 37 hours. The mount was correct. In the image
  `/etc/localtime` is an absolute symlink to `Etc/UTC`, and the checker read
  it through `/proc/1/root`, where the kernel resolves an absolute link
  against the reader's root. So it compared the host's Los Angeles zone with
  the helper image's own UTC file. While the host was on UTC the two
  happened to match. The checker now follows the link inside the
  container's root, and its self-test mounts over a symlinked
  `/etc/localtime` to prove it. `DeployFrozen` stays until a person runs
  `make converge-unfreeze STACK=sensitive` on `trinity` with this fix on
  `main`.

- **Workflow actions are locked in `.github/workflows/actions.lock`.** Every
  workflow is onboarded to GitHub's workflow dependency lockfile, which pins
  the actions each one runs, transitive ones included, by commit and by the
  source repository's id
  ([ADR-0170](adr/0170-lock-every-workflows-actions-in-actions-lock.md)).
  `gh actions-lock` rewrote the `uses:` lines from commit SHAs to exact
  release tags; the commit pin now lives in the lockfile. The Validate
  configs job runs GitHub's verify action, so a pull request with a stale
  lockfile fails.

- **`glance-render` counts failed fetches, and `sports` gets 6 s.** From 06:49
  to 13:52 UTC on 2026-12-03 the journey FAILed 17 of 29 rounds, the first
  FAILs seen live since #1987. Two causes were in the check. `sports` asks
  ESPN about each team one after another, and its 5-minute cache is cold at
  nearly every 15-minute round: FAILs named it at 2.1 to 5.3 s against 2 s.
  One round after 14:00 took 6.6 s. It now has 6 s, which two rounds running
  must pass to fail. And Glance backs off a failed card by 1, 4, 9, 16, then 25
  minutes, so a round can read the same failed fetch again: the 13:22 and
  13:52 rounds failed on `markets` cards that had not been fetched since the
  round before. A card in error or showing old data now needs three rounds
  in a row, which is longer than any wait; a slow page or an empty card still
  needs two. The `markets` timeouts themselves were real, and why Google
  Sheets took over 5 s is not known: from `prometheus`, its host answered in
  under 0.2 s. `home` and `household` were each slow at 12:06 and 13:07 on
  open-meteo, which `prometheus` could not reach at 13:57 or 14:06.

- **The deploy kick works end to end on `prometheus`.** After #2011 merged,
  the kick finished at 14:48:55 UTC and the converge unit started in the same
  second, finishing at 14:49:43. After #2012, the listener logged the ping
  for `abecd8ea` at 15:30:00, and converge ran two minutes later. That run
  had nothing to do, because the hourly run at 15:29:58 had already pulled
  the commit. Earlier, at 14:08, an interactive login on the host ran three
  `systemctl daemon-reload` and a `daemon-reexec`, which restarted the
  listener. Its first two connections failed (ntfy.sh did not resolve, then
  the connection was reset), and its retry loop reconnected within seconds.
  The listener on `trinity` has not yet been seen to take a ping
  ([`converge-the-host.md`](runbooks/converge-the-host.md),
  [ADR-0159](adr/0159-kick-converge-from-a-ci-green-ping.md)).

- **The capacity report's pool row counts the quota datasets too.** Its
  second run on `prometheus`, after the disk table went to one row per disk,
  read `erebor` as 0% used of 15,558 GiB: the pool row summed only the
  datasets that share the pool's free space, and left out the two with a
  quota, though their data is the pool's. `erebor/pbs` alone held about
  620 GiB. The row now sums every mounted dataset's used, and the quota
  datasets keep their own rows and dates as before.

- **Changelog entries are now files, folded weekly.** A new entry is written
  as `docs/changelog.d/YYYY-MM-DD-<slug>.md`, and
  `.github/workflows/changelog-fold.yml` folds the files into this changelog
  every Sunday through one pull request that a person merges
  ([ADR-0169](adr/0169-write-each-changelog-entry-as-its-own-file.md)).
  In the 14 days to 2026-12-02, 267 commits touched `changelog.md` and 10 of
  the last 38 merged pull requests needed a "merge main" commit, most over
  this file. CI now runs `scripts/fold_changelog.py --check` on the entry
  files.

- **`golem`'s first ring 1 run.** It ran at 03:30 PST, 11:30 UTC, on its
  house-time clock as the earlier entry today expected. It found nothing to
  upgrade and did not reboot. All six ring 1 hosts have now run once.
- **Ring 1's first patch run.** At 03:30 UTC `apt-daily-upgrade` ran on
  `prometheus` (nothing to upgrade), `oracle` (28 packages), `fenrir` (33),
  `eden` (12) and `alexander` (git and jq). Every run finished within six
  minutes, and none took a kernel. `golem` had not run, because its clock is
  `America/Los_Angeles` and the ring's times are each host's own: its 03:30
  is 11:30 UTC in winter. It stays on house time on purpose, since that puts
  its updates and any reboot after the backups it receives. The rows are in
  `patch-the-hosts.md` *As run*, and `golem`'s zone is now stated there, in
  `build-the-backup-guest.md` §2 and in `configure-patching.sh`'s header.
- **The probe runs the two-round `glance-render`.** It was recreated on
  `prometheus` at 05:54 UTC, after running the one-round check since
  2026-12-01. Its first two rounds passed. A Google Sheets timeout on
  `markets` and an open-meteo timeout on `home` and `household` were each
  logged once and not failed. The row is in `enable-the-login-journeys.md`
  *As run*.
- **The capacity report's first real run, and its disk table cut to the
  disks.** `make capacity-report` on `prometheus`: the rack averaged 291 W
  (300 W now), 195.8 kWh over the window, of which Saruman's iLO read 121 W
  (81.0 kWh); both extrapolated from 26.3 days, all Prometheus held. Rack
  inlet 22 °C, 27 °C at most. Nothing is filling soon: `Saruman`'s `/` at
  0.1 GiB a day is the nearest, in 2029. The table listed 60 rows for about
  15 disks, and its first, a fill date of 2028-10-19, was a mounted ZFS
  snapshot whose free space moves with the pool. It now shows one row per
  disk: rows on one device (Alloy's bind mounts of `/etc/hosts`,
  `/etc/hostname` and `/var/log`) at their shortest mountpoint, one row per
  ZFS pool (its datasets' used plus its free, where `smaug`'s thirty
  datasets were two pools, labelled live data because space only snapshots
  hold is not counted), a row of its own for a dataset with a quota
  (`erebor/pbs`'s 4 TiB, which can fill while the pool does not), and no
  snapshot mounts. Seven self-test cases use that run's shapes.

- **Project threads were running without the repository's hooks and
  rules.** The Claude Code docs say a thread in a claude.ai project loads
  `CLAUDE.md` and skills but not `.claude/settings.json`'s hooks, permission
  rules or `env`, and a thread checked on 2026-12-02 bore it out: Docker
  installed, dockerd not running, and no `/var/lib/homelab-cloud`, so it was
  not on the `HomeLab` environment either. CLAUDE.md now says what a thread
  does instead, and a new model-invocable `verify` skill carries the checks
  Claude Code runs before each commit; `/ship` now calls it. Lint had been
  the most common CI failure (13 of 25 failed CI runs from 2026-11-22 to
  2026-12-01, every one something `lint.sh` finds locally), so an async
  PostToolUse hook, `.claude/hooks/lint-edited.sh`, lints each edited file
  through the new `lint.sh --only`. The SessionStart banner now also returns
  after a compaction. On lab hosts, where the settings do apply, they ask
  before `ansible-playbook`, `tofu apply`/`destroy` and `make up`/`down`/
  `converge`, and deny `make nuke`.

## 2026-12-02

- **All nine ring hosts are on their patch rings.** `configure-patching.sh
  --check` read three OK on `oracle`, `odin`, `eden`, `golem` and `alexander`,
  and on `phoenix` and `fenrir` again. This closes out the five hosts the
  entry on `fenrir` below left to do. On `oracle`, `--check` read three
  MISSING before the install, the timer's next run is Thursday 2026-12-03 at
  03:30 UTC, and the five containers kept running. `odin`'s timer next runs
  2026-12-03 at 03:30 UTC. The timers on `eden` and `golem` were not read.
  No ring 1 host has had a ring run yet.

- **`fenrir` is on patch ring 1.** `configure-patching.sh --check` read three
  MISSING before the install and three OK after it. `apt-config dump` shows
  only the four security origins and the four Docker packages blacklisted.
  The sensor's three containers kept running through it, and no reboot was
  pending. The first ring run is Thursday 2026-12-03 at 03:30 UTC, and has
  not happened yet. With `phoenix` done too, five ring hosts are still to do:
  `odin`, `oracle`, `eden`, `golem` and `alexander`.

- **The ledger token moves to a repository nothing else writes.** Any workflow
  in a repository can read its Actions secrets, and a deploy key with write
  access can push a workflow file; a test against a throwaway repository on
  this date confirmed the second. Lemmiwinks also takes pushes from the wiki's
  sync key, so `audit-private-sync.yml` and `HOMELAB_LEDGER_TOKEN`, which went
  there earlier today under ADR-0166, move to the new private repository
  Gerrrt/audit-sync. It opens Lemmiwinks issues with an Issues-only token
  ([ADR-0168](adr/0168-hold-the-ledger-token-in-a-repository-nothing-else-writes.md),
  amending ADR-0166). This corrects the entry below on where the workflow
  runs.

- **Pending private findings get their Lemmiwinks issue without a person.**
  ADR-0165 left two manual steps per new private ledger row: open the issue in
  Lemmiwinks and edit the row's `Lemmiwinks#pending`. A workflow in Lemmiwinks
  with no AI in it, `audit-private-sync.yml`, now runs daily, opens the issue
  for each pending row on `main` and proposes the number here in one pull
  request that a person merges
  ([ADR-0166](adr/0166-open-pending-private-findings-from-lemmiwinks.md), which
  amends ADR-0165). Its token, `HOMELAB_LEDGER_TOKEN`, is held by Lemmiwinks and
  reaches only this repository; its rotation is in
  [schedule-maintenance](runbooks/schedule-maintenance.md#the-workflows-github-runs-and-the-audits-token).
  The audit still records no detail for a private finding, so the issue still
  says "detail to be added"; handing the detail over encrypted is deferred.
- **The deploy kick, `trinity`'s quiet window and the first two patch rings
  are in place.** None had been set up since #1938, #1933 and #1941
  merged: `install-deploy-kick.sh --status` found no units on either
  converging host, `HOMELAB_CONVERGE_QUIET` was unset, and
  `configure-patching.sh --check` reported three files missing on `trinity`.
  The `DEPLOY_PING_TOPIC` Actions secret is set. The listener and the kick
  path are active on `prometheus` and on `trinity` (`--profile sensitive`),
  each reading the topic from a root-only `/etc/default/homelab-deploy-listen`.
  The first green merge after this one should start converge about two
  minutes after CI. `trinity` holds deploys that would restart something from
  21:30 to 06:30. Its clock moved from UTC to house time the same night;
  that change and the docs that still call its hours UTC are their own
  follow-up. `trinity` is on ring 2 and `prometheus` on ring 1, both checked
  OK, with the rows in `patch-the-hosts.md`. The other seven ring hosts are
  still to do.

- **`prometheus` has the deploy kick and patch ring 1.** The listener and the
  path unit from `install-deploy-kick.sh` are running. `configure-patching.sh
  --check` reads OK for all three files, and the first ring run is Thursday
  2026-12-03 at 03:30.

- **The deploy-ping topic is off every command line.** Run on `prometheus`,
  `install-deploy-kick.sh --status` printed the topic: `systemctl status`
  shows each process's full command line, and the listener passed the topic
  to `curl` inside the URL. The same line was in `ps` for every local user.
  The listener now hands `curl` its URL on stdin (`-K -`), and `--status`
  prints one state line per unit. `--check` and the listener's self-test
  each fail a topic on `curl`'s arguments. `--install` now restarts the
  listener, so running it again puts a host on the new copy. The topic was
  not rotated.

- **`golem`'s build runbook says it is on patch ring 1.**
  `build-the-backup-guest.md` §2 still described the setup from before the
  rings: plain `unattended-upgrades`, daily, never rebooting. Since
  `configure-patching.sh --install` ran on `golem` (the *As run* row above),
  it takes the `-security` origins on Thursday at 03:30 and reboots at 04:15
  if one is needed. §2 now says so and runs that script. PBS's own packages
  and the Proxmox kernel stay with §13's monthly window, as before.

## 2026-12-01

- **`trinity` moved to house time, and the change fired every timer it has.**
  The evening's work on `trinity` set three things. The quiet window,
  `HOMELAB_CONVERGE_QUIET=21:30-06:30` in `/etc/default/homelab-timers`. The
  deploy kick, `scripts/install-deploy-kick.sh --install --profile sensitive`
  ([ADR-0159](adr/0159-kick-converge-from-a-ci-green-ping.md)), so a green
  `main` reaches it in minutes rather than at the next :25. And patch ring 2,
  `scripts/configure-patching.sh --install`: security updates on Sunday at
  04:00 and no automatic reboot. The window is read in the host's local time,
  and `trinity` was on `Etc/UTC` like the rest of the estate, where
  `21:30-06:30` is the household's afternoon. Rather than write it in UTC, an
  hour wrong for half the year, the host's zone went to `America/Los_Angeles`
  with `timedatectl` at about 19:08 PST
  ([ADR-0167](adr/0167-keep-trinity-on-house-time.md)). Every `OnCalendar=`
  time on `trinity` is now house time, the quiet window and ring 2's Sunday
  04:00 among them. Every other host keeps its zone: UTC on the monitoring
  host, `oracle` and the Packer-built guests, Pacific on `Saruman`. **The
  zone change fired every calendar timer on the host at 19:08:46 PST:** `backup-library`,
  `backup-sensitive`, which stopped the sensitive tier for its copy in the
  middle of the evening, `verify-backups`, `prune-images`, `smart-state` and
  `patch-state`. All of them exited 0. The unit comments, `systemd/README.md`,
  [`schedule-maintenance.md`](runbooks/schedule-maintenance.md) and
  [`patch-the-hosts.md`](runbooks/patch-the-hosts.md) now say `trinity`'s
  times are Pacific, and
  [`converge-the-host.md`](runbooks/converge-the-host.md) warns, beside the
  quiet window, that changing a host's zone fires every calendar timer at
  once.

- **Media: `cdrip` writes no name Windows refuses.** The Def Leppard
  *Vault: Greatest Hits 1980–1995* folder reached `music/` intact, but over
  the share Explorer showed it as `VUOTJ5~2` and would not open it: Windows
  allows no `:` in a name, so Samba offers a stand-in. whipper's
  `path_filter_vfat`, off by default, writes `_` for `: " * < > ? \ |`.
  [`build-the-nas.md`](runbooks/build-the-nas.md) §6.14 step 4 now sets it in
  `whipper.conf`, and [`rip-a-disc.md`](runbooks/rip-a-disc.md) says how to
  rename a folder ripped before it. The re-run advice there now moves only
  the album's own folder, not the artist's, and keeps the old copy until
  every track in it is accounted for.

- **Media: `cdrip`'s `/tmp` is 256m, and a re-run starts from an empty
  folder.** This corrects the entry "a track `cdrip` cannot read is skipped
  with `--keep-going`", which said to copy finished tracks aside before a
  second run. A rip of Def Leppard's *Vault* ran into an album folder left
  by an earlier attempt. whipper found no saved checksum for track 1,
  deleted it, and kept the 51,626,444-byte decoded copy it had checked
  open in `/tmp`, a 64 MiB tmpfs. The new rip of track 1 stopped at
  15,478,784 bytes, 3.6 KB short of full. All 20 retries wrote nothing, and
  the check of track 2 crashed. 64m also left no room for a track over
  about 6 min 20 s. `stacks/media/compose.yaml` gives `cdrip` 256m, and
  [`rip-a-disc.md`](runbooks/rip-a-disc.md) now says to move the album
  folder out of `rips/music/` before running again.

- **Media: a track `cdrip` cannot read is skipped with `--keep-going`.** The
  burned Reel Big Fish copy from the `--cdr` entry below ripped nine tracks,
  then gave up on track 10 after five reads that never agreed, which stopped
  the rip. Cleaned, and run again with `cd rip --max-retries 20
  --keep-going`, it finished the album without one or two of its 19 tracks.
  That run ripped tracks 1 to 9 again: whipper checks an existing file
  against the checksum saved in its cache, which `cdrip` keeps on a tmpfs, so
  on a new run the check fails and the file is deleted.
  [`rip-a-disc.md`](runbooks/rip-a-disc.md) now gives both options, and says
  to copy finished tracks aside before a second run.

- **Private audit findings now have a tracked home, and CI refuses one
  without.** The two `private` rows in
  [`docs/audit/FINDINGS.md`](audit/FINDINGS.md), `6ce6eec68d` and
  `1a7bc73c1d`, had `—` in the issue column, so nothing tracked them. Each
  now names an issue labelled `audit-private` in the private repository,
  Lemmiwinks#419 and Lemmiwinks#420, which holds the detail
  ([ADR-0165](adr/0165-track-private-audit-findings-in-lemmiwinks.md)). The
  new `scripts/check_private_findings.py`, run by `validate.sh`, CI and the
  audit's own PR job, fails a private row with no `Lemmiwinks#N` or with any
  summary but the placeholder. The audit's tokens cannot write to Lemmiwinks,
  so a new private row says `Lemmiwinks#pending`, which only warns, until the
  operator opens the issue.

- **Media: `cdrip` refuses a CD-R until told otherwise.** A burned copy of
  Reel Big Fish's *Greatest Hit... and More* stopped after the MusicBrainz
  match with `inserted disc seems to be a CD-R, --cdr not passed`: whipper
  checks every disc with cdrdao and stops on a CD-R unless `cd rip --cdr` is
  passed. The default command keeps that check, so a copy is still flagged.
  [`rip-a-disc.md`](runbooks/rip-a-disc.md) now gives the command with
  `--cdr`.

- **A reboot of `heimdall` with `nvmf-autoconnect` masked started the kiosk
  before the network.** Rebooted by hand at 16:23 PST: LightDM and the
  desktop session started at 7 seconds, Chromium at 10, the DHCP lease came
  at 10.6, and `NetworkManager-wait-online.service` succeeded at 13. Nothing
  was failed, and the wall was polling trinity again within the minute.
  After that software reboot, `vcgencmd get_rsts` read `1020`, where the boot
  after the morning's mains cut read `1000`: the extra 0x20 bit is the
  software or watchdog reset, so the `1000` fits a loss of power.

- **`heimdall`'s desktop waited for the network, through
  `nvmf-autoconnect`.** `nvme-cli`, from `prometheus-node-exporter-collectors`,
  enables `nvmf-autoconnect.service`, which is ordered after
  `network-online.target` and before `remote-fs-pre.target`. LightDM waits on
  `systemd-user-sessions.service`, which is ordered after `remote-fs.target`,
  so after the morning's mains cut the kiosk could not start until the online
  wait gave up at 67 seconds. With the 180-second wait set the same day, it
  would have waited up to three minutes. The unit is masked; the Pi has no
  NVMe-over-fabrics target. The same cut showed that the television stays in
  standby when power returns, until its power button is pressed
  ([`build-heimdall.md`](runbooks/build-heimdall.md) §2 and §8).

- **Correction: `heimdall`'s restart was a mains cut, from about 08:32:40
  PST.** This corrects the 2026-12-01 entry "`heimdall`'s
  `DisplayUnitFailed` was a lost DHCP exchange", which put the restart at
  about 08:30 and called its cause unknown. 08:30:10 is only where the card's
  copy of the journal ends, since journald syncs it every few minutes. The
  APC's once-a-minute reading at 08:33:28 found it on battery, and on battery
  for 48 seconds (`upsOutputSource` 5, `upsSecondsOnBattery` 48); the
  readings either side found it on mains. So the cut began at about 08:32:40.
  The Pi is not on the UPS ([`hardware.md`](hardware.md)), and its boot time
  is 08:33:31, so mains was back by then: the cut lasted about 50 seconds. Its
  firmware reads `get_rsts=1000` after that boot. All three Hicks eeros
  stopped answering ping during the cut and came back between 08:35:00 and
  08:36:00. That is the likeliest reason the Pi's first DHCP transaction
  never reached Kea: it associated 11 seconds into its boot, while the eeros
  were still restarting, and the retry that got its lease at 08:35:06 came as
  they returned. The 180-second wait covers a restart of that length.

- **`heimdall`'s `DisplayUnitFailed` was a lost DHCP exchange, not the Pi's
  Wi-Fi.** The Pi restarted uncleanly at about 08:30 PST (the previous boot's
  journal ends at 08:30:10 with no shutdown, and `get_throttled` shows no
  under-voltage; the cause is unknown). On the boot after it, it associated 11
  seconds in, but its first DHCP transaction never reached Kea on `morpheus`,
  which logged nothing until the retry at 08:35:06. The lease came at 95
  seconds, `nm-online` had given up at 60, and
  `NetworkManager-wait-online.service` stayed failed. After a
  `reset-failed` the alert cleared. A drop-in now gives the unit 180 seconds
  ([`build-heimdall.md`](runbooks/build-heimdall.md), *Three minutes to come
  online*).

- **A snapshot rebuild lags a `rev` bump by about an hour.** The setup
  script was bumped to rev 6 at about 16:52Z; a verification run at 17:22Z
  still got the `2026-12-01T11:42:20Z` snapshot and failed row 0, and the
  first rev 6 snapshot was provisioned `2026-12-01T17:46:55Z`, about 55
  minutes after the bump, where the next run passed 12/12 (#1966). So a bump
  alone does not make the very next session fresh. The runbook
  ([`verify-the-cloud-environment.md`](runbooks/verify-the-cloud-environment.md),
  *Setup script* and the row 0 remedy) and CLAUDE.md *Cloud sessions* now
  say to wait, re-check in a brand-new session, and never bump twice to chase
  it.

- **Cloud environment verified at rev 6: 12 PASS, 0 FAIL, 0 NOT RUN.** The
  scheduled run came from a fresh setup run provisioned
  `2026-12-01T17:46:55Z`, the first snapshot built at rev 6, so row 0 now
  passes: `setup-sha256` equals `cloud-setup.sh --setup-sum origin/main`.
  This closes out the earlier 2026-12-01 run's row 0 failure. All 7 lint
  images were present at their pinned digests before any pull, `lint.sh
  --require-all` and `self-tests.sh --require-all` (1891 fixtures across 99
  suites) were clean, there was no sops or age material, and 52G was free.

- **Cloud environment verified at rev 6: 11 PASS, 1 FAIL, 0 NOT RUN.** The
  run came from a cached snapshot provisioned `2026-12-01T11:42:20Z`, before
  #1945 changed `cloud-setup.sh` and the script was bumped to rev 6. Row 0
  failed: `setup-sha256` differs from `cloud-setup.sh --setup-sum
  origin/main` and the banner reads "Snapshot stale". The stored script is
  already at rev 6, so no further bump is needed; a session started on a
  fresh snapshot should pass it. The other eleven rows passed: 7/7 lint
  images present and pinned, `lint.sh --require-all` and `self-tests.sh
  --require-all` (1887 fixtures across 98 suites) clean, no sops or age
  material, 51G free.

- **The cloud environment's setup script is at rev 6.** It was bumped from
  rev 5 in the UI so new sessions rebuild their snapshot with #1945's
  `cloud-setup.sh` and pin files; sessions started before the bump keep
  reading "Snapshot stale". The runbook's copy of the stored script
  ([`verify-the-cloud-environment.md`](runbooks/verify-the-cloud-environment.md),
  *Setup script*), which #1958 had brought to rev 5, now shows rev 6.

- **The SessionStart banner moved into `cloud-setup.sh --banner`, under test.**
  The hook now only starts dockerd and calls it. `--self-test` covers the
  stale, predates, fresh and no-`origin/main` cases and the lint image count.
  - When lint images are missing in a cloud session, the banner starts pulling
    them in the background, logged in `/var/log/homelab-pull.log`, and says
    "pulling N missing". Tried here: one image removed, back in about 6 s.
  - The recorded `setup-sha256` now covers `cloud-setup.sh` and every pin file
    it reads, so a pin change on `main` marks the snapshot stale too.
    `--setup-sum origin/main` prints the value to compare against. Every
    snapshot from before this change reads "Snapshot stale" until the setup
    script's `rev` is bumped to 5.
  - `.claude/settings.json` denies bare `env`, `printenv` and `set`.

- **The cloud session's Stop hook now also holds it to `gen_docs.py
  --check`, and `.claude/` carries eight skills.** A stale GENERATED block
  used to surface only in CI's `make docs-check`; the hook now sends the
  session back with "run make docs, then commit the result", and never
  rewrites a file itself. `make docs`, `make docs-check` and `gen_docs.py`
  no longer prompt. The four new skills are `/verify-cloud` (the runbook's
  prompt, not a copy), `/sync` (rebase on `main`, resolving only generated
  blocks, counts and changelog entries), `/host-handoff` (a paste-ready block
  for an SSH session on a lab host) and `/correct` (a correcting changelog
  entry plus the current-state fixes).

- **`Saruman`'s hardening is now watched.** The `rc` kernel in the entry
  below had failed §6's check with nothing alerting, and so would the next
  one. `scripts/collect-hardening-state.sh` now re-runs every section's check
  of `harden-saruman.md` hourly, with ADR-0107's `down=90`, `SHUTDOWNEXIT no`
  and `nut-monitor` ordering and a check for snapshots older than seven days
  (`clean` exempt). `HardeningCheckFailed` fires after two failed runs. Run
  read-only on `Saruman` after the purge, all eleven checks read 1. It is not
  installed yet.

- **`Saruman`: a kernel package left behind again, and `/root`'s last CA
  scraps, are gone.** A re-check of the 2026-11-13 audit found
  [`harden-saruman.md`](runbooks/harden-saruman.md) §6's check failing again:
  `proxmox-kernel-7.0.14-28-pve-signed` was in `rc`. `dpkg.log` shows how:
  the 2026-11-29 `apt-get full-upgrade` installed 7.0.14-31, and the
  `apt-get autoremove` after it removed 7.0.14-28 but left its config.
  - It was purged and `proxmox-boot-tool refresh` was run. The check passes:
    no `rc` kernel packages, and `/boot` holds only 6.8.12-43, 7.0.14-30 and
    7.0.14-31, the kernels `proxmox-boot-tool kernel list` selects. Four
    non-kernel `rc` packages, `systemd-boot` among them, were left as §6 says.
  - `ca.srl`, `cert.csr`, `extfile.cnf` and `.rnd` from the 2025-09 self-made
    CA were read and deleted. None held a key, and nothing referenced them.
    The CSR and `extfile.cnf` still named the host's old `10.0.0.208`.
  - Every kernel update can leave one of these again, so §6's purge is part
    of updating `Saruman`, not a one-off.

- **Household services are held to objectives measured from their probes.**
  [ADR-0162](adr/0162-hold-household-services-to-objectives-from-their-probes.md).
  `slo/slos.yaml` gives each of the 13 `tier: household` services an
  availability objective over 28 days: 99.5% for passwords, home
  automation, photos, documents and the budget, and 99% for the rest. Each
  also has an RTO, an RPO and the backup jobs that hold its data.
  `scripts/check_slos.py` fails a household probe with no SLO, a window past
  Prometheus's retention, and an RPO shorter than its backup's period. It
  writes [`slos.md`](slos.md). `slo.rules.yaml` records each service's error
  ratio over 30 m, 6 h, 3 d and 28 d and its budget left. One alert,
  `SloErrorBudgetBurning`, warns on the slow pair of the multi-window burn
  rate and never pages, because `SiteDown` pages on the outages the fast pair
  would catch. The objectives are starting values. Login journeys wait for
  the Playwright probe container another session has taken on.

- **Every keylessly signed image is verified on its pinned digest in CI.**
  [ADR-0161](adr/0161-verify-the-signer-of-every-signed-image-in-ci.md).
  Of the 55 image repositories pinned in `stacks/`, six are signed; five of
  them keylessly: OpenTofu, step-ca, Vaultwarden, Trivy and BloodHound.
  `stacks/image-signers.yaml` names the release workflow that signs each, the
  repository whose run must have called it, and the ref built from the
  pinned tag. `scripts/verify_image_signatures.py` runs `cosign verify` on
  every pinned digest in *Validate configs*, then once as a foreign caller,
  which must be refused as an identity mismatch. Tried in a cloud session against the live
  registries with Sigstore's trusted root read from `sigstore/root-signing`:
  all five verified with their caller and release ref, and the foreign caller
  was refused. Not in `converge`:
  the digest is content-addressed and `main` takes nothing that failed CI,
  so the pull request is where the check belongs. Stirling-PDF signs with a
  key it does not publish beside the image, and stays unverified. Controls
  catalogue row `SUP-04`.

- **A browser probe for household logins, shipped off.**
  [ADR-0163](adr/0163-prove-household-logins-with-a-browser-probe.md). A
  `probe` service, built from `stacks/observability/probe/` and behind the
  `journeys` profile, runs one journey per app every 15 minutes in Chromium:
  log in to Immich, Paperless and Home Assistant and reach the page a
  logged-in person sees. It writes `homelab_journey_success`, `_duration_seconds`
  and `_last_run_timestamp_seconds` per journey to the textfile collector.
  Trust is the tier CA, loaded into Chromium's NSS database at start, and
  certificate errors are not ignored. `scripts/test_probe_trust.sh` proves it
  in CI: a throwaway CA's leaf is accepted and another CA's is refused with
  `ERR_CERT_AUTHORITY_INVALID`, under the service's own hardening. Its accounts do not exist yet,
  so it runs nothing until
  [`enable-the-login-journeys.md`](runbooks/enable-the-login-journeys.md) is
  followed; render writes its credentials only when the `PROBE_*` keys are
  in SOPS.

- **A public trust page.** [`TRUST.md`](../TRUST.md) lists every control in
  the catalogue (ADR-0154) with where anyone can see it proven:
  - on every merge, through a required CI check;
  - weekly, through a scheduled workflow, each with its live badge;
  - inside the house, through a timer whose freshness is in a Prometheus
    nobody outside can reach.

  The page says so instead of showing a freshness it does not have. A
  control is as public as its least public evidence. The table is written by
  `scripts/check_controls.py --write`, and CI fails when it drifts from the
  catalogue. Linked from the README. From the outside gap analysis of
  2026-11-30; its quarterly "State of Elysian" report is not built.

- **The switch LAN's way back into the firewall is signed off as complete.**
  The 2026-11-30 entry below, *The switch LAN is closed to the firewall
  itself*, said the anti-lockout path was not exercised with a packet. The
  operator has accepted it as working without a rack test: the serial cable's
  driver is installed, the console password is on hand, RouterOS 7 makes a
  port with `pvid=7` an untagged member of VLAN 7 on its own, and the
  anti-lockout is pfSense's stock rule, read off the live ruleset above every
  user rule. No test is outstanding, and none is to be proposed. The steps
  stay in `close-the-firewall-to-its-segments.md`.
- **The cloud environment verified: 12 PASS, 0 FAIL, 0 NOT RUN.** The first
  run on setup script rev 4, and a fresh setup run: `provisioned-at`
  `2026-12-01T10:18:36Z`, three minutes after the VM booted. The
  `setup-sha256` it recorded equals `main`'s `cloud-setup.sh`, so the banner
  reported no stale snapshot. That clears the "predates" banner named in the
  2026-11-30 verification entry. All seven lint images were present at their
  pinned digests before any pull. `lint.sh --require-all` and
  `self-tests.sh --require-all` (88 suites, 1654 fixtures) passed with nothing
  skipped. No row failed and none was left unrun.
- **The wall's page has a heartbeat (`WallKioskSilent`).** `DisplayDown`
  watches `heimdall`'s exporter, which stays up when the kiosk's Chromium
  freezes, crashes to a sad tab or sits on an error page. A new Loki rule,
  `loki/rules/display.rules.yaml`, fires when trinity's Caddy has logged no
  `/api/q/` request from `heimdall`'s address for 15 minutes. That is 30 of
  `wall.js`'s polls, and longer than the nightly reboot, the six-hourly reload
  or the longest Wi-Fi gap measured. The lines were already in Loki: Caddy logs
  the wall's requests and trinity's Alloy ships them. Three fixture cases:
  polling keeps it quiet; another client's requests do not; a page that loads
  but never asks fires. It is a warning and never pages: the first of at most
  two new alerts this heimdall work adds.

- **One report for energy, cost and capacity.** `make capacity-report` runs
  `scripts/capacity_report.py` on `prometheus`. It reads what is already
  collected and prints markdown:
  - the rack's energy over 28 days, estimated from `mjolnir`'s load times its
    rating in `capacity/energy.yaml` (the card reports output power as 0);
  - Saruman's energy, from its iLO power meter;
  - a cost line once `usd_per_kwh` is set or `--rate` is given;
  - the rack inlet temperature, from the DL360's ambient sensor;
  - each filling filesystem's "full on" date, from the last 7 days of change
    in free space.

  The UPS rating, 1200 W, is APC's datasheet figure for the 1500 VA model,
  not a polled value, and is marked there to confirm. From the outside gap
  analysis of 2026-11-30, its energy, cost and capacity item. Per-service
  apportioning and a dashboard are not built.
- **heimdall's supply is watched, not checked once.** `build-heimdall.md`
  read `vcgencmd get_throttled` by hand at the build and never again, and a
  sagging supply throttles a cool SoC, which `DisplayHot` cannot see.
  `scripts/collect-pi-throttle.sh` writes the eight `get_throttled` flags and
  a `homelab_pi_throttle_read` gauge every five minutes, from
  `homelab-pi-throttle.timer`. `install-agent-collectors.sh` now probes for
  the textfile directory, since `heimdall` runs Debian's exporter at
  `/var/lib/prometheus/node-exporter`, and gains a `pi-throttle` row. One
  grouped warning, `DisplayPowerShort`, fires on either under-voltage flag;
  the since-boot latch catches a sag between reads and clears at the nightly
  reboot. Not done here: the install on `heimdall`, from Hicks.
- **The wall's legibility is checked, and its labels are lifted to pass.**
  `wall.css` set its own floor in a comment, 20px labels read from seven
  feet, and nothing measured it. `scripts/check_wall_css.py` now fails CI on
  a font size under 20px or not in px, and on a text colour under WCAG AA's
  4.5:1 against any of the four surfaces text sits on. Its first run failed
  `--mute`, the colour of every label and the status bar: Tokyo Night's
  `#737aa2` is 3.49:1 on a node tile. It is now `#888fb6`, the least lift
  toward `--fg-dim` that clears 4.5:1 everywhere. The header's claim that
  hero numbers are at least 64px was not true (`.hero` is 44px) and is gone.
- **A critical alert takes over the wall.** While one fires, a red panel
  covers every card but the header and the status bar, and names the oldest
  critical, where it is, and how long it has been active. The age is
  `ALERTS_FOR_STATE`, a thirteenth fixed question (`/api/q/critical_since`).
  The runbook title the idea asked for is not on it: the annotations are
  Prometheus's alerts API, which the reader token cannot reach, and widening
  that is a decision for a new ADR, not a page change. The verdict now counts
  what wants a person ("2 things need you"). `docs/wall/ideas.md` records the
  fifteen ideas and what became of each, with no household detail, and
  `/wall-critique` scores the page and appends to it. Rendered at 1920x1080
  in Chromium against stand-in answers, with no console errors.
- **Glance's templates are run, not only parsed.** `config:validate` parses
  a custom-api template and never executes it, so a card that misreads its
  answer showed only on the page. `scripts/check_glance_templates.sh` boots
  the pinned Glance beside a stand-in Caddy that answers with recorded
  replies, renders each case's card and reads it back; CI runs it under
  `require-no-skip.sh`. Its first run caught the TSP card reading row 0 as
  the latest price: a header row in A1 showed `$0.0000` and pulled the
  sparkline to zero, and the 529 history line had the same flaw. Both now
  take only rows whose price is a number. Nine cases cover the three fund
  cards on Markets, with made-up figures and placeholders for every key and
  sheet id.
- **A failed deploy freezes its stack
  ([ADR-0164](adr/0164-freeze-a-stack-after-a-failed-deploy.md)).** When
  `make up` failed under converge, every later run, hourly and on every CI
  kick, applied the same revision again and restarted the household's
  services into the same failure. Now the failing run writes a freeze record
  beside the hold file and exits non-zero. Every run after it is report-only:
  it fetches, records, honours holds and starts stopped services, and deploys
  nothing. `homelab_deploy_frozen` and a new warning, `DeployFrozen`, say so,
  and `DeployBehind` and `DeployUnapplied` stand down meanwhile.
  `make converge-unfreeze STACK=<stack>` (`converge.sh --unfreeze`) prints the
  record, clears it and converges once. The cost is that a fix merged to
  main waits for a person. There is no automatic rollback, because image
  bumps can migrate one way. Converge fixtures cover the freeze, the thaw and
  a second failure, and a promtool case covers the alerts.
- **The probe renders the office wall and every Glance page.** Two journeys
  join the login journeys in `probe/journeys/`, and need no account.
  `wall-render` loads `wall.matrix.elysium` at the kiosk's 1920x1080. It
  fails on a console error, on any source the status bar names as stale,
  dead or unanswered, and on a clock that is not the current minute.
  `glance-render` reads every page in Glance's navigation as Glance's own
  front end does, and fails on a card in error or an empty one, naming the
  page and the card. Neither takes a screenshot, since both pages show
  household data. Each was run in Chromium against stand-ins with healthy and
  broken answers before this landed. They run once the `journeys` profile
  starts; no alert reads them yet.
- **The wall's proxy allowlist is proved in CI.** HA has no per-entity
  permission, so the wall's non-admin token can read every entity and call
  services. What narrows it is the Caddyfile's allowlist, and that was
  measured by hand once, on 2026-11-17. `scripts/check_wall_proxy.sh` runs
  the wall's real site block in the pinned Caddy, against a stand-in that
  echoes what reached it. It checks every question against the query in its
  comment, and every entity. It checks the method gate, the 404 for
  anything else under `/api/`, the token and the cookie, and that `wall.js`
  asks exactly the handles. It adds 43 cases, from the files, so a new
  question needs no edit there. Its self-test removes the method gate and
  shows why it matters: without it, a POST reaches HA's
  `/api/states/<entity>`, which sets that entity's state.
- **heimdall's clock is under the estate's clock alerts, and a test keeps
  it there.** `HostClockSkew` and `HostClockUnsynchronised` have no `role`
  filter, so they already covered the wall Pi; nothing said so, and nothing
  stopped a later `role!="display"`, copied from `InstanceDown`, from
  quietly dropping it. Two promtool cases now fire both for heimdall's own
  labels. Adding that exclusion to `HostClockUnsynchronised` was tried, and
  the test fails. `build-heimdall.md` names both. Not done here: checking
  that `node_timex_sync_status{instance="heimdall"}` exists in Prometheus.
- **The wall page moves a few pixels every ten minutes.** `wall.js` steps
  the whole stage around a loop of 14 offsets, none more than 4 px from the
  centre, so no edge or label sits on the same pixels for days. The set is
  an LED-backlit LCD, which does not burn in, but a static layout can leave
  a faint temporary image. `build-heimdall.md` said only that the panel
  does not burn in, and now says that too. Rendered in Chromium under a
  simulated clock: every offset reached, the loop wraps, no card leaves the
  1920x1080 frame, and no page errors.
- **heimdall's Wi-Fi is watched.** The wall reaches trinity over Hicks's
  Wi-Fi, and `build-heimdall.md` read the signal once, at the build.
  `scripts/collect-wifi-signal.sh` writes `homelab_wifi_signal_dbm` and
  `homelab_wifi_link_quality` from `/proc/net/wireless` every five minutes
  (`homelab-wifi-signal.timer`; Raspberry Pi OS has no `iw`, and
  node_exporter's wifi collector is off by default). One grouped warning,
  `DisplayWifiPoor`, fires after 30 minutes of a signal under -75 dBm, or of
  more than four carrier changes an hour, which node_exporter already
  counts. A failed read exits non-zero, so `DisplayUnitFailed` covers the
  collector itself. Not done here: the install on `heimdall`, from Hicks.
- **A leaking kiosk browser is caught before the wall freezes.** heimdall
  is a 2 GB Pi running one browser tab for a day at a time, and
  `HostMemoryPressure` only fires once less than 10% is left.
  `DisplayMemoryFalling` projects the last three hours of
  `node_memory_MemAvailable_bytes` six hours ahead. It warns after an hour of
  that projection falling under 10%: within the day, before the 04:30
  reboot clears it. Two promtool cases cover it. A leak of 5 MB a minute
  fires while 600 MB is still free and `HostMemoryPressure` is quiet. A
  steady Pi is quiet. Nothing is installed on the Pi; node_exporter
  already exports both series.
- **Each Glance page is held to a 2-second budget.** `glance-render` now
  times every page's content load. That is the request in which Glance runs
  each widget's upstream fetch, so a slow Sheets, Yahoo or ESPN answer shows
  as one named page over budget. A slow page still has its cards checked,
  and the journey reports everything together. Run against the pinned
  Glance with a card whose upstream answers in 3 seconds, it fails as
  "alpha: took 3.0 s, over the 2 s budget". With an upstream that answers at
  once, it passes.
- **How often each Glance page is opened is on the Logs dashboard.** A
  new row, "Glance usage", holds two panels. The first counts content loads
  per page and site over 30 days, which is Loki's whole retention, from
  trinity's Caddy logs; each opening of a page fetches
  `/api/pages/<slug>/content/` once. The second shows the same counts a day
  at a time, per site, over the last 30 days whatever the dashboard's range.
  A request that does not match a page on either site is dropped, not
  counted under a blank label. The browser probe on `prometheus` (`10.0.99.20`), which opens
  every page every 15 minutes, is left out, or it would outnumber every
  person. This answers the brief's keep-or-kill question for Glance pages,
  and ADR-0098's Homepage question, with numbers. The query was run against
  the pinned Loki with sample lines. It counted 5, 3 and 2 loads for three
  page and site pairs, and left out the probe's 40, the page shell and a
  third site's requests.
- **`glance-render` names why a card failed, and catches a card showing old
  data.** The first probe rounds failed on `markets` with its two Google
  Sheets cards "in error", and nothing said why. The pinned Glance
  logs no fetch error or timeout, so the card itself is the only record. Its
  source also explains the 5.0 s exactly: every custom-api request has a fixed
  5-second timeout, and a page load waits for any widget due a refetch. Each
  FAIL line now carries Glance's own reason, with each URL in it cut to its
  host, since a Sheets URL carries the sheet's id, which is kept in SOPS. The
  journey also had a gap: a card
  that fetched once and then fails keeps its old content and shows only a red
  notice in its header, which is how an expired key or a renamed sheet first
  looks. It passed unnoticed; it is now reported as showing old data. Run
  against the pinned Glance with a stand-in upstream, the new journey reported
  "connect: connection refused" for one card and "context deadline exceeded"
  for a card that had answered once. The old journey named neither reason and
  missed the second card.
- **`glance-render` fails only on a problem seen two rounds in a row.** The
  `markets` failures were read on `trinity` the same night. Glance had been up
  for four hours with no restart, and the deploy at 22:30 left it alone.
  AdGuard answered the only two Sheets lookups since then, at 22:29:36 and
  22:44:45, in under 30 ms. Nobody had opened Markets in those four hours, so
  the probe's round was Glance's first fetch, and its next round was Glance's
  retry. Both stalled past Glance's 5-second timeout after DNS had answered,
  on the way to Google or in its reply, which nothing in the house records.
  The same fetch takes 0.2 s now. One slow answer after hours with no reader
  is not an outage, so a problem now fails the journey only when the round
  before saw the same one: the same page over budget, the same card failing,
  the same card empty. A round that aborts partway, with Glance down or the
  runner's timeout hit, clears the count, so two sightings with an aborted
  round between them are not consecutive. A problem seen once is still
  logged, with Glance's reason, since that line is its only record. Run three rounds against the
  pinned Glance with a stand-in upstream: a refused card was logged in round
  1 and failed in round 2, and a card that went bad in round 2 failed in
  round 3. With Glance stopped for round 2, a card refused in rounds 1 and 3
  was only logged in round 3 and failed in round 4. The 22:29 and 22:44 rounds would still have failed at 22:44: the
  stall outlasted one interval. The 00:00 round would not have. Home, sports
  and household went over budget there, with Open-Meteo, ESPN and Yahoo all
  slow within 15 seconds while everything inside the house answered at once,
  and the 00:15 round passed.

## 2026-11-30

- **`prometheus` and `trinity` no longer put container addresses on
  Winterfell.** `morpheus` was blocking packets on `igc0.99` that had a
  `172.16/12` source, 70 in the last 24 hours before the fix. They were
  traced (Gerrrt/Lemmiwinks#404) to `speedtest-tracker`'s RSTs to Ookla on
  `8080` at each run, and to Home Assistant's RST+ACKs to AWS on `443`, with
  a few from `glance` and `linkding`. A container's late RST or FIN, sent
  after the host's conntrack entry is gone, is ctstate INVALID. It skips
  Docker's `MASQUERADE` and is still accepted by `FORWARD`. Nothing was
  exposed, because `morpheus` dropped every one.
  [ADR-0153](adr/0153-drop-conntrack-invalid-packets-in-docker-user.md)
  drops INVALID at the head of `DOCKER-USER` through
  `homelab-docker-drop-invalid.service`, which Docker starts after every
  start (#1927). It declines `nf_conntrack_tcp_be_liberal`, which does not
  cover a packet with no entry. Installed at 20:31 PST (04:31 UTC) on
  `prometheus` and 20:32 on `trinity`. From 20:33 to 21:37 PST, Loki held
  no such block across two speedtest runs, at 21:00:04 and 21:30:03 by its
  own log, while taking 32 other `igc0.99` lines. Before the install,
  `install-host-units.sh --check` on `prometheus` failed only the
  installed-copy and enabled checks. Rerun at 01:52 PST on 1 December, it
  passed on both hosts with no failures, `trinity` with `--profile
  sensitive`, and the unit was `active` and `enabled` on each.
- **Skids is closed to the firewall itself, to the WireGuard peers and to the
  switch LAN over IPv6, and its blocked probes now log.** The same
  derivation as Degens' entry below found the IoT segment with the same
  gaps. Applied on `morpheus` at 02:50 UTC on 1 December (18:50 PST) with
  `config.xml`'s own API over SSH, a minute after an encrypted export to
  `atropos`. 143 filter rules became 148.
  - **The firewall's own addresses.** Skids' claims row read
    `other: [Skids, WAN, link-local]`. It now passes DNS, NTP and ping to
    `10.0.20.1`, then blocks everything else to *This Firewall (self)*,
    IPv4+IPv6, logged. Nothing else was passed: the state table showed the
    segment using its gateway for DNS and ping only, Kea hands out
    `10.0.20.1` for DNS and no NTP server, and the firewall serves the
    segment no NUT, mDNS relay or UPnP. Skids had no host-scoped pass of its
    own to keep above the block; `trinity`'s rows into Skids sit on
    Winterfell's interface.
  - **The WireGuard peer subnet.** A logged *Block access to the tunnel
    peers* now stops a packet toward `172.31.0.0/24`, which the catch-all
    passed on toward `phoenix`.
  - **Blocked probes left no line.** None of Skids' six segment blocks
    logged, so `IoTAttemptedLateralMovement` had nothing to count: a week of
    Loki held no block from a `10.0.20.x` source to an internal prefix. They
    log now, and the rule counts every internal prefix but Skids' own and
    the peers, where it counted 30, 50 and 99. The dashboard panel follows
    it, and the rule's threshold changed after the first hour (below).
  - **The tripwire** points at a new alias, `Skids_Tripwire`: every internal
    prefix but `10.0.20.0/24`, and `fc00::/7`, IPv4+IPv6. It pointed at
    `Internal_Segments`, so a pass to Degens, CasaBonita or the peers was
    not logged. `TerminalSegmentReachedInternalNetwork` already read every
    destination from a `10.0.20.x` source.
  - **IPv6.** The switch-LAN block is IPv4+IPv6, so Skids' `inet6` row is
    empty.
  - Derived live, Skids reads `other: []` and `inet6: []`.
    `make check-firewall` with this branch's claims file passes against the
    live ruleset. Until this merges, the daily `firewall-claims` run fails on
    Skids' `inet6` and `other` rows, because `main`'s claims file still
    states the old ones.
  - **The first hour of the new lines**, 02:50 to 03:51 UTC, showed Skids
    is not quiet. Apple devices retry AirPlay toward a Hicks host on 7000,
    and they, and a Tuya plug, retry Home Assistant on `trinity`. All of it
    is blocked, now with a line. The peak was 73 lines in ten minutes, and
    the old threshold of 20 would have fired on it. It never touched more
    than 3 distinct destination:port pairs. So `IoTAttemptedLateralMovement`
    now fires on more than 10 distinct pairs in ten minutes, which is a
    scan, or on more than 200 lines, which is one port hammered. Both are to
    be re-read against the first weeks.
  - **The gateway block is loud.** Three Ring cameras took turns sending
    UDP to one port on `10.0.20.1`, about 5,000 packets in ten minutes each,
    14,017 *Block everything else to pfSense* lines in the hour. Nothing on
    the firewall serves that port, so these packets got nothing before the
    block either, and the alert does not count them. At that rate they
    would have been several times the firewall's present volume of about
    98,000 lines a day. On the owner's word, an unlogged block of that one
    flow, UDP from *Skids net* to that port on *Skids address*, went in
    directly above *Block everything else to pfSense* at 04:18 UTC, after
    another verified export to `atropos`. Every other probe of the firewall
    from Skids still logs.

- **Every documented release line is read against its end of life, weekly.**
  [ADR-0158](adr/0158-read-every-documented-release-line-against-its-end-of-life.md).
  The new `eol-watch.yml` runs `scripts/eol_watch.py` on Mondays. It reads the
  OS column of `network.md`'s host tables and checks each mappable value
  against endoflife.date. One issue (`security`, `infra`) lists anything past
  its end of life or within 180 days of it, and closes when nothing is due.
  Not tracked, and listed as such: pfSense's FreeBSD, the iLO, eero, RouterOS
  (the table records only `7`), rolling distributions, and Windows 11 rows
  with no feature release. Controls catalogue row `INV-03`;
  `collect-workflow-state.py` watches the schedule. Nothing has run yet: the
  first Monday run, or a `workflow_dispatch`, is the first reading.

- **The firewall's neighbours are diffed against `network.md` daily.**
  [ADR-0157](adr/0157-diff-the-firewalls-neighbours-against-network-md.md).
  The gate gains one read-only verb, `arp-table`. The new `network-inventory`
  job (08:20) compares each segment's ARP neighbours with its table in
  `network.md` and with the DHCP pools in `config.xml`. It exits 1 on an
  address outside every pool that no row holds, or on a documented address
  answered by another vendor's hardware. A documented host with no entry is
  reported and does not fail. The output names OUIs, never full MACs.
  Controls catalogue row `INV-02`. **Not live yet:** it needs
  `make firewall-gate` from a Hicks workstation, then `make install-timers`
  on `prometheus`. The asset-discovery item of the outside gap analysis; its
  firmware and end-of-life half is not started.

- **The Phoenix drill: a timed, repository-only rebuild of the lab domain.**
  [ADR-0156](adr/0156-time-a-repository-only-rebuild-of-the-lab-domain-each-quarter.md).
  Quarterly, and after any change the rebuild depends on, the six guests are
  rebuilt by following *Rebuild from the pipeline* as it stands on `main`.
  `scripts/phoenix-drill.sh` times each phase on `phoenix` and prints the
  record for the new runbook
  [`run-the-phoenix-drill.md`](runbooks/run-the-phoenix-drill.md). The first
  run's total sets the RTO; no number is stated before one is measured. A step
  done by hand makes the run *missed* and opens an issue. Nothing has been run
  yet. The controls-catalogue row and the deadline metric follow the first
  run, so that `ScheduledJobNeverRan` does not fire on a drill that has not
  had its first date. The third piece of the outside gap analysis.

- **Zeek is proven by replay.** [ADR-0155](adr/0155-prove-detections-by-replay.md).
  `scripts/test_zeek_replay.py` builds a TLS client connection from a lab
  address and replays it through the pinned Zeek with `local.zeek` and the
  vendored JA4 package. `ssl.log`'s `ja4` must equal a JA4 the test computes
  independently from the same ClientHello. On the first run both gave
  `t13d1111h2_47af8f603342_9ced094328c9`. A second replay with an empty JA4
  package must fail the check. CI runs it in *Validate configs*. This is the
  second piece of the outside gap analysis's proof-of-detection loop; the
  Loki half already existed as `test_loki_rules.py`. Sigma was declined, and
  deception and live canaries are left to their own decisions. Controls
  catalogue row `DET-01`.

- **A controls catalogue, joined to the evidence that already reports.**
  [ADR-0154](adr/0154-keep-a-controls-catalogue-joined-to-existing-evidence.md).
  `controls/controls.yaml` names 26 controls, each with the job, scheduled
  workflow or required check that proves it, and a CIS v8 and CSF 2.0
  mapping where one is certain. `scripts/check_controls.py` fails CI when a
  control names evidence that does not exist, or when a job or scheduled
  workflow backs no control and gives no reason. Four are not controls:
  `prune-images`, `recipient-state`, `ca-key-state` and
  `verify-ca-key-backup`, whose job time outlives a key rotation, so `KEY-01`
  reads the per-key proof metric instead. It also generates
  [`controls.md`](controls.md). `make up` writes
  `homelab_control_evidence_info` on `prometheus`, and five recording rules in
  `controls.rules.yaml` hold each piece of evidence to its own window and give
  each control's last proof and `homelab_control_proven`. A workflow counts
  only after its first finished scheduled run: `collect-workflow-state.py`
  now writes `homelab_workflow_has_run`. No alert was added, because each piece of
  evidence already has one. The first capstone of the outside gap analysis
  named further down.

- **The cloud environment verified: 12 PASS, 0 FAIL.** The first run recorded
  under the runbook's new *Last verified* section. A cached snapshot of setup
  script rev 3, `provisioned-at` `2026-12-01T03:06:53Z`, which is after the
  last `cloud-setup.sh` change on `main`. All seven lint images were present at
  their pinned digests before any pull, and `lint.sh --require-all` and
  `self-tests.sh --require-all` (82 suites) passed with nothing skipped.
  - The same PR has `cloud-setup.sh` record its own sha256 in
    `/var/lib/homelab-cloud/setup-sha256`, and the SessionStart banner compare
    it with `main`'s copy and say "Snapshot stale" when they differ. The banner
    now counts lint images against the current `compose.yaml` rather than the
    list written at provision time. This snapshot predates the checksum, so
    the banner says so until the setup script's `rev` is bumped to 4.
- **The weekly audit's sandbox fails closed and proves it was on.** This
  follows the entry further down, "The weekly audit's commands no longer see
  its token". The settings never set `sandbox.enabled`: the subprocess scrub
  ran each command sandboxed, but by default Claude Code runs commands without
  the sandbox when it cannot start, and `failIfUnavailable` takes effect only
  with `enabled: true`. The settings now carry `enabled`, `failIfUnavailable`
  and `allowUnsandboxedCommands: false`, plus `autoAllowBashIfSandboxed:
  false`, without which a sandboxed Bash command is approved whatever the
  allow list says. Claude's first command is
  `touch ~/sandbox-probe`, and a new step, *Prove the sandbox was on*, fails
  the job (so no PR opens), also when the action left no transcript, unless
  the transcript shows that call refused with
  "Read-only file system". From the same outside gap analysis. Its AppArmor
  point was already handled: the job sets
  `kernel.apparmor_restrict_unprivileged_userns=0` before Claude starts.

- **Scorecard re-scores only on a push that changes what it reads.** This
  narrows the entry further down, "OpenSSF Scorecard runs weekly": the
  workflow ran on every push to `main`, dozens a day. A push now triggers it
  only when it touches `.github/**`, a Dockerfile, `SECURITY.md` or `LICENSE`.
  The Monday run and `workflow_dispatch` are unchanged. No
  `branch_protection_rule` trigger was added: `main` is guarded by a ruleset,
  which `digests.yml` already diffs. From the outside gap analysis that entry
  names; its README-count claim (90 ADRs, 47 runbooks) came from a stale cached
  page, and the counts here (152 and 58) are right.

- **Correction to today's "Defender's cache build on `ramuh` still cannot
  finish" entry: the 60-minute cut is Defender's own, not the scheduled
  task's.** That entry said the cut lined up with the Cache Maintenance
  task's limit. The task allows 72 hours (`ExecutionTimeLimit` `PT72H`), and
  its definition is the same on `titan`.
  - Run once outside Task Scheduler, as `MpCmdRun -IdleTask -TaskName
    WdCacheMaintenance` from 19:10 PST, the build logged
    `rsignal failed with 0x80508018` at 20:10, 60 minutes after it started.
    `MpCmdRun` still exited 0 at 20:14, so its exit code says nothing about
    the build.
  - Task Scheduler's "exceeding the time allocated" event (329) on the
    scheduled runs only coincides with Defender's own cut.
  - CPU factor 100, 4 cores and a run outside the task all end at the same
    mark. `titan`'s build fit under it in 47 minutes and `ramuh`'s does not.
    No setting was changed on `ramuh`.

- **The lab is closed to the firewall itself, and its switch-LAN block and
  tripwire cover IPv6.** What was done for Degens the same day, applied to
  ImaginationLAN as far as ADR-0014 allows. Applied on `morpheus` at 19:01
  PST (03:01 UTC) with `config.xml`'s own API over SSH, three minutes after
  an encrypted export to `atropos`.
  - **The firewall's own addresses.** Lab hosts reached every port of the
    gateway and the WAN address but ssh, http and https.
    The lab now passes DNS, NTP and ping to `10.0.30.1`, below the existing
    `Saruman` NUT pair, and then a logged *Block everything else to pfSense*
    drops anything else to *This Firewall (self)*, IPv4+IPv6. Its source is
    any, so it also covers the peers, which had no pass to the gateway and
    fell to the default deny. That set is what was measured in use: Kea hands
    the segment `10.0.30.1` as its resolver, the domain controllers forward
    to it and take time from it, `Saruman` is the one NUT client, and a
    ten-minute capture of everything sent to the firewall's addresses on
    `igc0.30` held DNS and `Saruman`'s NUT and nothing else. A week of Loki
    cannot say more: the lab's passes do not log, and its logged lines were
    multicast to the default deny and the iLO's block.
  - **IPv6.** The segment's block to the switch LAN is IPv4+IPv6, so
    ImaginationLAN's `inet6` row in `firewall-claims.yaml` is empty.
  - **The tripwire.** The lab's rule points at a new alias, `Lab_Tripwire`,
    which nests `House_Segments` unchanged and adds `fc00::/7`, and is
    IPv4+IPv6. `LabSegmentReachedInternalNetwork` gained the IPv6 arm
    `TerminalSegmentReachedInternalNetwork` has. The peers' tripwire stays
    IPv4 toward `House_Segments`: the tunnel carries no IPv6.
  - **The lab reaches the peers through the firewall, and that is left as it
    is.** `alexander` routes `172.31.0.0/24` by its default gateway, so its
    packet to a peer arrives on `igc0.30`, passes *Allow internet* and goes
    back out to `phoenix`. So `Lab_Tripwire` does not name the peers, where
    `Degens_Tripwire` does. A week of Loki holds no line from or to
    `172.31.0.0/24`, and the one peer has not handshaken since `phoenix`
    last started.
  - **The segment blocks log.** Until now only the lab's block to the switch
    LAN and the peers' blocks logged, so a probe of the house from the
    segment that holds attack tooling left no line. At the owner's request
    the five blocks toward Degens, Skids, CasaBonita, Hicks and Winterfell
    log too, both families, applied at 20:13 PST (04:13 UTC) after another
    verified export. The attack VM scopes its scans to the lab and the range
    on the VM itself, so a line here is a scan or a guest that was not
    scoped. The new `LabAttemptedLateralMovement` warns on more than 10 in ten
    minutes from the lab or the peers toward any house prefix, the guest
    rule's shape and number, with `MediaAttemptedLateralMovement`'s two
    filters: TCP counts only as a bare SYN, so a late reply to a Hicks session
    is not a probe, and the firewall's own `.1` addresses do not count. Seven
    days of lines, the peers' included, held
    only one test probe, so the threshold has no baseline yet and is to be
    re-read against the first weeks.
  - `make check-firewall` against the live ruleset with this branch's
    claims file: 42 assertions, all pass. Until this merges, the daily
    `firewall-claims` run fails on ImaginationLAN's `inet6` and `other`
    rows, because `main`'s claims file still has the old ones.

- **The switch LAN is closed to the firewall itself, and its IPv6 catch-all
  is disabled.**
  The firewall-self part of the Degens work below, applied to `igc0`, where
  `neo` sits. Applied on `morpheus` at 20:01 PST (04:01 UTC on 2026-12-01) with
  `config.xml`'s own API over SSH, seconds after an encrypted export to
  `atropos`.
  - **What `neo` uses on the firewall, measured first.** An hour of pf state
    samples (every 20 s) held `neo`'s syslog to `10.7.7.1:5514/udp`, NTP to
    `10.7.7.1`, and its MNDP broadcast, which is not addressed to the
    firewall. Nothing else from `10.7.7.0/24` reached the firewall, and
    seven days of Loki held no block from a `10.7.7.x` source. The DNS,
    NTP and syslog passes already on the tab cover all of it, so no pass was
    added.
  - **The block.** A logged *Block everything else to pfSense* to *This
    Firewall (self)*, IPv4+IPv6, now sits under those three passes and above
    the six blocks toward the VLANs. pfSense's anti-lockout rule stays above
    every user rule and still passes ssh, http and https to `10.7.7.1`, kept
    by decision (ADR-0129). The
    switch LAN's `other` row went from the switch LAN's own address, the WAN
    address and the link-local to none. Its ssh, http and https rows are
    unchanged.
  - **IPv6.** The stock *Default allow LAN IPv6 to any rule* is disabled
    rather than replaced with paired blocks. `igc0` has only a link-local
    address, `neo` has IPv6 disabled, pfSense carries no IPv6 inside (#353),
    and the rule's counter read zero packets. Paired blocks would have kept
    an IPv6 path to the internet that nothing on the segment can use. The
    switch LAN's `inet6` row is now empty. The other half of that residual,
    the other segments' IPv6 catch-all reaching the switch LAN, is not this
    interface's rule and is left to those segments.
  - **Proven afterwards.** `make backup-switch` exited 0 through `swjump`.
    `neo`'s lines kept reaching Loki as `host="neo"`, starting with the
    export's login 17 seconds after the change, and `SwitchLogsStopped`
    stayed quiet. Home Assistant's `api-ssl` session from `10.0.99.40` kept
    moving data, about 90 KB in a minute. The anti-lockout path was read
    off the live ruleset, still above every user rule. It was not exercised
    with a packet: no `neo` port carries the switch LAN except the trunk to
    `morpheus`, and none is free. So the runbook's "second way back", a
    laptop cabled into `neo`, was missing a step.
    `close-the-firewall-to-its-segments.md` now has it: borrow a port over
    `neo`'s serial console, set its PVID to 7, and put it back afterwards.
    `make check-firewall` against the live ruleset with this branch's
    claims file passes on the switch LAN. Until this merges, the daily
    `firewall-claims` run fails on the switch LAN's `inet6` and `other`
    rows, because `main` still declares the old ones.

- **Hicks' gateway answers DNS-over-TLS probes with a reset.** This follows
  the entry further down, "Hicks is closed to the firewall itself past its
  gateway's services and the management passes". In the new block's first
  hour, an Android phone on Hicks tried `853/tcp` on `10.0.50.1` six times.
  That is the pattern of Private DNS in *Automatic* mode. Nothing serves `853`
  there, so before that change the phone was refused at once. Afterwards the
  SYN was dropped, which makes the fallback to `53` wait for a timeout.
  - *Reject DNS over TLS to the gateway* (TCP, Hicks net to Hicks address,
    `853`, not logged) now sits between *Allow ping to the gateway* and
    *Block everything else to pfSense*. It was applied on `morpheus` at
    04:06 UTC on 2026-12-01, the same way as that Hicks entry. `make
    backup-firewall` came first, then one PHP run touched only `opt2` rules
    and wrote one file to `/cf/conf/backup`.
  - From a Hicks workstation, `853` on `10.0.50.1` is now refused at once,
    and `854` still times out. `ssh admin@10.0.99.1 true` succeeds, the UI
    answers `200`, and DNS answers. Every Hicks assertion of
    `check_firewall_claims.py` passes live. A reject is a block, so
    `firewall-claims.yaml` is unchanged.

- **The media segment is closed to the firewall itself, to the WireGuard
  peers and to the switch LAN over IPv6, and its blocked probes now log.**
  What the guest segment got earlier the same day (the entry below, "The
  guest segment is closed to the firewall itself…"), applied to CasaBonita,
  where the 2026-11 review's derivation found the same gaps. Applied on
  `morpheus` at 18:58 local (02:58 UTC on 2026-12-01) with `config.xml`'s own
  API over SSH, in one read-modify-write, a minute after an encrypted export
  to `atropos`. Changes to Skids and Hicks landed on the same firewall
  minutes before; config history showed both, and both survived.
  - **What was measured first.** The live rules, the firewall's listeners,
    Kea's CasaBonita subnet, the NUT server's clients, a four-minute capture
    of traffic to `10.0.40.1`, and a week of Loki. The segment uses DNS and
    ping on its gateway, and `smaug` holds NUT there; Kea hands out DNS and
    the router and no NTP server, and `smaug` is the one NUT client on this
    segment. A week of Loki held no block from a `10.0.40.x` source to an
    internal prefix, because none of the segment's blocks logged.
  - **The firewall's own addresses.** Every port but ssh, http and https
    reached every address the firewall holds, the WAN address among them
    (`other: [CasaBonita, WAN, link-local]`). CasaBonita now passes DNS, NTP
    and ping to `10.0.40.1`, keeps *Allow NUT from smaug* and *Block NUT to
    pfSense*, moved up above the new block, and then blocks everything else
    to *This Firewall (self)*, IPv4+IPv6, logged. No other gateway service
    was in real use, so none was added. Derived live, the row reads
    `other: []`.
  - **The WireGuard peer subnet was passed.** A logged *Block access to the
    tunnel peers* now stops `172.31.0.0/24` on `igc0.40`.
  - **The segment blocks log, and `MediaAttemptedLateralMovement` warns.**
    Its first minutes held one benign source: `mediatv`'s late replies from
    its port 3001 to `trinity`'s Home Assistant, arriving after the state
    closed. The rule counts only a TCP SYN without ACK, UDP and ICMP, so a
    straggler is not an attempt. More than 10 in ten minutes, warning; the
    threshold has no baseline and is to be re-read against the first weeks.
    Neither it nor `GuestAttemptedLateralMovement` counts a block to any of
    the firewall's own addresses (`10.0.x.1`, `10.7.7.1`). The guest rule,
    from the entry below, left out only its own gateway, so a guest probing
    `10.0.99.1` counted as probing the house.
  - `close-the-firewall-to-its-segments.md` §4 now says how to rebuild
    Degens' and CasaBonita's tripwire aliases, logged blocks and tripwire
    rules. `restore-the-firewall.md` sent an older restore there for
    Degens' alias, and §4 had never described it.
  - **The tripwire missed Degens, Skids, the peers and IPv6.** It pointed at
    `Internal_Segments`. It now points at a new alias, `CasaBonita_Tripwire`,
    every internal prefix but `10.0.40.0/24` plus `fc00::/7`, and is
    IPv4+IPv6.
  - **IPv6.** The switch-LAN block is IPv4+IPv6, so the `inet6` row is empty.
  - ADR-0016's inbound passes are on the other segments' interfaces and were
    not touched. From `smaug` after the change, DNS on `10.0.40.1` answered,
    the gateway answered ping, and `upsc` read the UPS as on line.
  - `check_firewall_claims.py` against the live ruleset with this branch's
    claims file: every CasaBonita assertion passes. Until this merges, the
    daily `firewall-claims` run fails on CasaBonita's `inet6` and `other`
    rows, because `main`'s claims file still says `[LAN]` and
    `[CasaBonita, WAN, link-local]`.

- **Winterfell is closed to the firewall itself past the services it uses.**
  This is the firewall-self part of the Degens work below, applied to the
  management segment. Winterfell's `other` row read `[WAN, Winterfell]`: the
  catch-all *Allow internet* carried every port but ssh, http and https to
  `10.0.99.1` and to the WAN address.
  - **Measured first.** pf states on `igc0.99` toward the firewall's own
    addresses, sampled every five minutes from 03:00 to 04:00 UTC: DNS from
    `prometheus`, `oracle` and `trinity`, `prometheus`'s ssh and SNMP,
    `trinity`'s NUT, and a ping from the UPS card. Nothing reached the WAN
    address, and no host takes its time from the gateway. Loki held no
    blocked line toward a firewall address from the segment in 30 days,
    because none of those blocks logged.
  - **Applied on `morpheus` at 20:01 PST (04:01 UTC on 2026-12-01)**, with
    `config.xml`'s own API over `admin` SSH, after an encrypted export
    verified on `atropos`. Below *Block NUT to pfSense*: passes from *Winterfell net* to
    `10.0.99.1` for DNS, NTP and ping, one host-scoped pass for
    `prometheus`'s SNMP scrape, which had been riding the catch-all, and a
    logged *Block everything else to pfSense* to (self), IPv4+IPv6.
  - **Afterwards, from `prometheus`:** `make gateway-state` and
    `make backup-firewall` exited 0. The gate answered `version`. `dig` and
    `ping` against `10.0.99.1` answered. The `snmp` job kept scraping
    `morpheus`, and `upsc` on `trinity` read `OL`. `firewall-claims.yaml` is
    re-derived, and Winterfell reads `other: []`. Until this merges, the
    daily `firewall-claims` run fails on that row, because `main` still says
    `[WAN, Winterfell]`.

- **Claude Code cloud sessions have their own environment, and it verifies
  clean.** The `HomeLab` cloud environment's setup script runs
  `scripts/cloud-setup.sh`, which pre-pulls the seven `lint`-profile images
  through a registry mirror, warms the pinned pipx linters and installs the
  Galaxy collections. A SessionStart hook starts dockerd, a Stop hook holds a
  session to `check_docs.py`, and `.claude/` carries the permission rules and
  four skills (#1911, #1913). The first verification found two gaps the plan
  had not predicted, both addressed by #1915: the tofu linter's container did not
  trust the session proxy's CA (`x509: certificate signed by unknown
  authority`, not the missing network the plan expected), and the image has
  no ssh client, which `backup-volumes.sh --self-test` needs. A second run
  then showed the snapshot predating #1915, because a change to
  `cloud-setup.sh` on `main` does not rebuild it; CLAUDE.md now says to bump
  the setup script's `rev` line (#1916). After that bump, a fresh session
  passed all twelve checks: images survived the snapshot, `lint.sh
  --require-all` passed with no skip, 1512 fixtures across 82 suites passed,
  and the VM held no credential and no sops or age material. The check is
  now [`verify-the-cloud-environment.md`](runbooks/verify-the-cloud-environment.md).

- **Hicks is closed to the firewall itself past its gateway's services and
  the management passes.** This applies the firewall-self part of the Degens
  entry below to the workstation segment. The same derivation showed Hicks'
  `other` row as `[Hicks, ImaginationLAN, WAN, Winterfell]`: its own gateway,
  the lab's gateway (through *Allow Hicks access to ImaginationLAN*) and the
  WAN address all answered on every port but ssh, http and https.
  - Measured first. A week of Loki held 24,061 `filterlog` lines from Hicks
    and none to a firewall address, because the catch-all does not log and
    nothing from Hicks probed `10.0.99.1` past its passes. Samples of pf's
    state table over two minutes showed DNS and ping to `10.0.50.1`, and ssh
    and the UI on `10.0.99.1`, and nothing on `10.0.30.1` or the WAN address.
    Kea hands Hicks `10.0.50.1` as its resolver. No UPnP, NAT-PMP or mDNS
    service runs on `morpheus`, and no Hicks host speaks NUT.
  - Applied on `morpheus` at 18:57 PST (02:57 UTC on 2026-12-01), with
    `config.xml`'s own API over SSH, minutes after `make backup-firewall`
    wrote and verified an encrypted export on `atropos`. One PHP run read,
    edited and wrote the config. It refused to write if `config.xml` had
    changed since it read it, and it touched only `opt2` rules. The run wrote
    one new file to `/cf/conf/backup` and nothing else did in between.
  - Below *Block HTTP to pfSense* and above *Allow Hicks access to
    ImaginationLAN*: *Allow DNS to the gateway*, *Allow NTP to the gateway*
    and *Allow ping to the gateway*, Hicks net to Hicks address, and then a
    logged *Block everything else to pfSense* to *This Firewall (self)*,
    IPv4+IPv6. Every pass `network.md` enumerates to `10.0.99.1` sits above
    it. ADR-0031's wholesale reach to ImaginationLAN's hosts is unchanged.
  - The operator's admin path held. Before and after, from a Hicks
    workstation: `ssh admin@10.0.99.1 true` succeeded and the UI on
    `10.0.99.1:443` answered `200`. After, DNS and ping on `10.0.50.1`
    answered, NTP returned an offset, and TCP to two ports on `10.0.30.1`
    and to `10.0.50.1:22` went unanswered.
  - Derived live, Hicks reads `other: [Winterfell]`. What remains is the
    resolver and NTP on `10.0.99.1`, which `network.md` enumerates and the
    `other` question counts because they are not on Hicks' own gateway.
    `firewall-claims.yaml` carries the row and why.
  - Until this merges, the daily `firewall-claims` run fails on Hicks'
    `other` row, because `main`'s claims file still names four addresses.

- **Defender's cache build on `ramuh` still cannot finish, and `ramuh` is
  back on 2 cores.** The system-file cache build (MPLog
  `CCacheGenerator::Build`, trigger 4) has been cut off at exactly 60 minutes
  on every run since 2026-10-08, and restarts about every two hours.
  - With `ScanAvgCPULoadFactor` at 100 for one run, the build started at
    14:33 PST and was terminated at 15:33. The factor is back at 50.
  - With 4 cores (#1912, applied at 16:15 PST), the Cache Maintenance
    task ran from 16:29 to 17:29 PST and was terminated
    (`0x41306`) again. MsMpEng used about 0.7 of a core throughout, so the
    extra cores were not used.
  - `ramuh` is set back to 2 cores, keeping the per-guest `cores`
    override in `tofu/guests.tf`. The 60-minute cut lines up with the task's
    own limit more than with the CPU; reading the task's idle and stop
    settings is the next thing to try.

- **`prometheus`'s jobs log in with a key of their own
  ([ADR-0152](adr/0152-give-prometheuss-jobs-a-key-of-their-own.md)).** Until
  today they used `robo`'s default key, which is also on the GitHub account.
  The jobs log in to five places, read off Loki for 30 days and off the key
  lists on `smaug` and the switch: `root` (and `admin`) and `swjump` on
  `morpheus`, `backup` on the switch, `atropos` on `oracle` and `frodo` on
  `smaug`.
  - The jobs now hold `~/.ssh/id_ed25519_jobs`, `SHA256:CkpWKUuq`. It was
    added to all five beside the old key, with the options each line had.
    `frodo`'s line also gained `from="10.0.99.20"`, through TrueNAS's
    middleware, which accepted the option.
  - `make jobs-key` wrote the drop-in that picks it. Every job that uses
    these logins then exited 0 on it alone: the firewall and switch exports,
    the gateway, pkg and SMART collectors, `check-firewall`, the NAS pull,
    the wiki dump, `verify-backups` (610 s), and `backup-volumes --list` and
    `--copy-only`. The weekly volume set itself was not rerun.
  - The old key then came off all five: the switch's `backup` first, through
    `swjump`, then `atropos`, `frodo`, and `morpheus`'s `admin` and `swjump`
    in `config.xml`. Offered alone with no config, it is refused at each,
    and at `trinity`. `make jobs-key ARGS=--check` passes all 12 of its
    checks.
  - The old key stays on `prometheus` for pushes to GitHub, and on the
    switch's `gerrrt`, the operator's account. `swjump` now takes only the
    jobs' key, so `prometheus` has no way left to reach that login.
  - On the rerun, `check-firewall` exited 2 on a new IPv6 block on Degens
    that `firewall-claims.yaml` does not have yet. That block is the Degens
    guest-segment work landing; this change did not cause it.
- **"Client isolation on" for guests is no longer stated as a control.** The
  fourth finding of the 2026-11 review of Degens. The eero setting has never
  been tested from two guest devices, and the wired guests share an
  unmanaged switch that cannot isolate anything, so `security.md`'s threat
  table, `network.md` and `enable-suricata.md` now say what is shown and what
  is not. What the repository can add is detection on `morpheus`:
  `FirewallAddressClaimed` pages when the kernel logs a device answering ARP
  for one of the firewall's own addresses, or trying to rewrite one of the
  fourteen pinned entries. It hears the broadcast form of a spoof and not
  one sent to a single victim. Where the wired switch attaches, and whether
  the eero setting holds, are the owner's to measure; `network.md` says
  where it attaches is not yet recorded.

- **The guest segment is closed to the firewall itself, to the WireGuard
  peers and to the switch LAN over IPv6, and its blocked probes now log.**
  Three of the four findings of the 2026-11 security review of Degens.
  Applied on `morpheus` at 22:52 UTC with `config.xml`'s own API over SSH,
  seconds after an encrypted export to `atropos`.
  - **The firewall's own addresses.** `firewall-claims.yaml` asked about
    ssh, http and https only, and the catch-all carried every other port on
    every address the firewall holds. Degens now passes DNS, NTP and ping to
    `10.0.10.1` and then blocks everything else to *This Firewall (self)*,
    IPv4+IPv6, logged. `check_firewall_claims.py` gained a third question,
    `other`: which of the firewall's addresses a segment reaches on any TCP
    or UDP port beyond its own gateway's DHCP, DNS and NTP. It answers for
    the whole port range by probing each port a rule names and one port in
    each gap between them, and names addresses, never ports. Derived live,
    Degens reads `other: []`; every other segment's row still names its own
    gateway and the WAN address, recorded as they are.
  - **The WireGuard peer subnet was passed.** `172.31.0.0/24` is in no
    segment macro, so the catch-all passed a guest's packet on toward
    `phoenix`, and only `phoenix`'s routed policy stood behind it. A logged
    *Block access to the tunnel peers* now stops it on `morpheus`.
  - **Blocked probes left no line.** None of Degens' segment blocks logged,
    so a scan of the house from the guest Wi-Fi was invisible: a week of
    Loki held no block from a `10.0.10.x` source. They log now, and
    `GuestAttemptedLateralMovement` warns on more than 10 in ten minutes
    toward any other internal prefix. The threshold has no baseline yet and
    is to be re-read against the first weeks of lines.
  - **The tripwire missed three destinations and IPv6.**
    `TerminalSegmentReachedInternalNetwork` matched 30, 50, 99 and the
    switch LAN. It now matches every internal prefix but the source's own,
    the WireGuard peers, and an IPv6 pass to a ULA from the three terminal
    interfaces; seven days of logs match none of it. Degens' tripwire rule
    points at a new alias, `Degens_Tripwire`, and is IPv4+IPv6.
  - **IPv6.** The switch-LAN block is IPv4+IPv6, so Degens' `inet6` row is
    empty. A capture on `igc0.10` heard both guest eeros advertise a ULA
    prefix with router lifetime 0, the Hicks shape of 2026-11-17;
    `security.md` records it.
  - `make check-firewall` against the live ruleset with this branch's
    claims file: 42 assertions, all pass. Until this merges, the daily
    `firewall-claims` run fails on Degens' `inet6` row, because `main`'s
    claims file still says `[LAN]`.

- **`SshLoginOutsideExpectedSet` reads `Saruman`.** Its selector named
  `morpheus`, `prometheus`, `trinity` and `oracle`, and required a `source`
  label, which `Saruman`'s journal does not carry.
  - The selector now admits journal streams. A label filter straight after it
    keeps a journal line only when it is `Saruman`'s `ssh.service`, so the
    Ubuntu hosts are still read from auth.log alone.
  - The owner confirmed the set from 30 days of `Saruman`'s logins: root from
    `laptop-02` (`.80` wired, `.100` on Wi-Fi) and `desktop-02`, and
    `Saruman` to itself. Each is one line in the set.
  - `neo` stays out. RouterOS logs its logins in its own format, and
    `SwitchLoginFromUnexpectedSource` already holds an expected set for them.
  - Applied to the last 30 days on the live Loki, the new expression returns
    no `Saruman` login. The other results are unchanged from the rule as #1894
    left it.

- **`make up` now restarts the ingest relay, as it restarts Alloy.** The
  relay's token tables are mounted files that compose never sees change, and
  `reload-config.sh` did not list the relay. So a change to its config alone
  reached the container's view and not its process. Found while verifying
  #1900 on `prometheus`: the converge at 23:27 ran `make up` on the commit
  that splits the estate relay into `bind.alloy` and `relay.alloy`, and the
  relay kept running the graph it had loaded at 21:28. It was harmless
  there, because the old graph binds the same four tokens the same way, but
  a new agent's ports would have been refused until someone restarted the
  relay by hand. `restart_alloy` now takes the service's name, and the relay
  is restarted in a stack that declares one. Run against the live lab stack
  on `alexander`, the script printed `ingest-relay (restarted)`, the relay
  came back healthy, and all six lab tokens were writing within the minute.

- **`check_loki_coverage.py` reduces a rule stage by stage, and says when
  Loki refused its query.** The nightly `loki-coverage` run on `prometheus`
  failed from 22:30 UTC with "cannot reach Loki: HTTP Error 400", the night
  [#1894](https://github.com/Gerrrt/HomeLab/pull/1894) added
  `SshLoginOutsideExpectedSet`.
  - The reducer drops a rule's negative filters to find what the rule is
    looking for. It split the pipeline at every `!=` and `!~`, so
    `| login_from != ""` became a bare `| login_from`, and Loki refused the
    query. It now splits the pipeline into whole stages. A label filter with a
    negative comparison goes whole, and a parser, a formatter or a positive
    label filter stays whole.
  - A 4xx from Loki was reported as an unreachable Loki, because `HTTPError`
    is a `URLError`. It is now reported as a malformed query, a bug in the
    reduction, with the query and Loki's answer.
  - With the query fixed, the run reached the end and failed
    `FirewallRootSessionHeldOpen` and `FirewallGateRefusedRequest` on hosts
    other than `morpheus`. Both pin `host="morpheus"` and are about that
    device, so a rule whose every selector names one host with `=` is now
    skipped and named, like the rules that do not aggregate by host.
  - Run against the live Loki on `prometheus` over 24 hours from a scratch
    clone, every query was accepted. One rule/host pair still fails: lines
    the rule hunts exist on a host its selector does not name. That is a
    question about the rule, left to the owner, so the next run is expected
    to exit 1 with that pair named rather than 2.

- **`Saruman` is updated and rebooted, `harden-saruman.md` §5's reboot
  check passes, and §2 is done.** The entry of 2026-11-25 left that check owed.
  - **Updates.** On 2026-11-25 all 27 pending packages were installed, every
    one from Proxmox: `pve-manager` 9.3.1, `qemu-server`, `pve-firewall`, and
    the storage, cluster and access-control libraries. None was a kernel and
    nothing was removed. No service failed. An `apt-get full-upgrade` on
    2026-11-29 then installed kernel 7.0.14-31, and today's reboot is the one
    that runs it.
  - **§5.** After the reboot, `findmnt -t nfs4` shows the ISO share over
    NFSv4.2, `pvesm status` shows `smaug-iso` `active`, both `rpcbind` units
    are masked and inactive, and nothing listens on `111`, TCP or UDP.
  - **The rest came back.** The ten guests with `onboot` set started in
    their order, `golem` last, and its backup store went `active` once it
    was up. No unit failed. The firewall is enabled, `sshd -T` still reads
    `without-password` and `no`, and nothing is left to upgrade.
  - **`/root/pre-421-s3/`** was deleted on 2026-11-25. It held four copies
    of network configuration from before #421, 20 KB in all, and nothing
    had them open.
  - **§2.** The operator added a TOTP factor and recovery keys to
    `root@pam` in the web UI. `pvesh get /access/tfa/root@pam` lists one
    `totp` entry and one `recovery` entry, and a fresh login on `8006`
    asks for the code. Every section of the runbook is
    now applied, which completes the audit of 2026-11-13.

- **The jobs' key on `morpheus` runs only the gate, from 21:29 UTC.** This
  completes the entry below, "The jobs' SSH key on `prometheus` is held to a
  forced command on `morpheus` and taken off `trinity`", which left the key's
  own line unrestricted until `prometheus` converged onto
  [ADR-0150](adr/0150-hold-the-job-key-to-a-forced-command-on-the-firewall-and-off-trinity.md).
  - It converged at 21:28. The gate's hash there matched the checkout,
    `984d427b`. The first install, `3ccf3feb`, was replaced when the ADR
    was renumbered from 0149, because the gate's header names it.
  - `admin`'s *Authorized SSH Keys* in `config.xml` now give the key
    `restrict,from="10.0.99.20",command="/root/bin/homelab-gate"`. The
    temporary test key was removed in the same write, and pfSense rewrote
    `/root/.ssh/authorized_keys` to the three lines.
  - With the real key, `id`, `cat` and `sh -s` were refused for `root` and
    `admin`, `swjump` ran nothing, and `trinity` refused it.
  - Run by hand through their own `ExecStart` lines, `backup-firewall`,
    `backup-switch`, `gateway-state`, `pkg-state`, `smart-state-remote`
    and `firewall-claims` each exited 0. They wrote a fresh export of each
    device and new `morpheus` series, the DDNS record matching. No alert
    about them fired.
  - `SshLoginOutsideExpectedSet` no longer admits `admin` from
    `10.0.99.20`. That line was for the switch export's old jump.
  - Still to do by hand on `prometheus`: `sudo make install-timers`.
    `homelab-backup-switch.service` and `homelab-firewall-claims.service`
    changed only in their comments, and `install-timers.sh --check` reports
    them installed but not as committed until then.

- **`smaug`'s UI allowlist refuses the API from CasaBonita, as well as the
  UI.** [ADR-0139](adr/0139-keep-the-mcp-servers-api-key-on-smaug.md) kept the
  `ClaudeCode2` API key on the ground that the allowlist limits it to Hicks,
  and said that had not been tested from another segment. CasaBonita has no
  Wi-Fi to test from, so the request went from `morpheus` with its
  CasaBonita address, `10.0.40.1`, as the source: `403`. The same request from
  `desktop-02` on Hicks: `401`, the API asking for a key. The check is now part
  of `build-the-nas.md` §6.13 step 6, and `security.md` states the result.
  This closes the last open point of the `smaug` audit of 2026-11-13.
- **The lab's ingest tokens are bound to their guests too**, the estate's
  ADR-0149 on `alexander`. The lab's proxy sends each of its six agent
  tokens to ports of its own on a lab `ingest-relay`, which runs the
  estate's mechanism, now `stacks/observability/ingest-relay/bind.alloy`,
  mounted unchanged beside a table of the lab's tokens. Measured first on
  the lab's stores: every lab agent pushes logs, and two push a job besides
  their own (`odin` the Wazuh indexer's exporter, `eden` BloodHound's),
  which the token table now names. `odin`'s indexer series label `host`
  with the node's address, so the relay now keeps an address with no port
  as it already kept an `address:port`. On the estate that changes nothing
  stored today. Proved before the merge with the branch's relay and
  Caddyfile run beside the live lab stack on its real tokens: a log line
  and a series pushed with `odin`'s token and labelled as another guest
  were stored as `host="odin"`, a series under a job not `odin`'s was
  dropped (6 processed, 3 written), a `wazuh-indexer` series with an
  address in `host` was kept as sent, the reader's token and no token were
  refused on push, and the reader's queries answered 200. The proof left
  one log line (`app="ingest-relay-proof"`) and two stale series
  (`homelab_ingest_relay_proof`) under `odin` in the lab's stores. The
  lab's rules gain `IngestRelayDroppingSeries`, which is visible there and
  pages nowhere (ADR-0020).
- **The jobs' SSH key on `prometheus` is held to a forced command on
  `morpheus` and taken off `trinity`
  ([ADR-0150](adr/0150-hold-the-job-key-to-a-forced-command-on-the-firewall-and-off-trinity.md)).**
  Every collector, the firewall export and `make check-firewall` now send a
  verb to `scripts/firewall-gate.sh` instead of a shell command or a script on
  `sh -s`. The switch export jumps as `swjump`, a tunnel-only pfSense user
  whose key may open `10.7.7.2:22` and nothing else. Applied the same day,
  before merge:
  - The gate was installed as `/root/bin/homelab-gate` from a Hicks
    workstation with `make firewall-gate`, which read back the hash
    `3ccf3feb`.
  - `swjump` was created in `config.xml`. pfSense 2.9's
    `local_user_set_password` left the hash under `item`, and
    `local_user_set` refused the user until it was moved to `bcrypt-hash`.
  - `admin`'s *Authorized SSH Keys* gained the two operator keys that had
    been only in `/root/.ssh/authorized_keys`. pfSense rewrites that file
    from `config.xml`, so any user save would have dropped them.
  - A temporary key with the final `restrict,from=,command=` options ran
    every job's request through real `sshd` from the branch's scripts. The
    gateway, DDNS, certificate, NUT, pkg and SMART collectors all wrote
    their series, `check_firewall_claims.py` passed 35 posture assertions,
    as it does from `main`, and a jump through `swjump` reached `neo`.
  - Through the same key, `id`, `sh -s`, metacharacters, a pty, `sftp`,
    `scp`, a local forward and `-W` were all refused. `swjump` refused a
    command and every forward except the switch's SSH port.
  - On `trinity`, the key came off `rabbit`'s `authorized_keys`. In the
    fourteen days before, its 13 logins there were operators working
    through `prometheus`, not jobs. From `prometheus` it is now refused for
    `rabbit` and `root`, the host's two login accounts.
  - The job key's own line on `morpheus` stays unrestricted until this
    merges and `prometheus` converges, because the scripts on `main` still
    send shell commands.

- **Each estate ingest token is bound to its host**
  ([ADR-0149](adr/0149-bind-each-ingest-token-to-its-host-through-a-relay.md)).
  The proxy on `prometheus` sends an agent token's pushes to two ports of
  that token's own on a new service, `ingest-relay`, an Alloy that sets
  `host` and `instance` to the token's host and keeps only that host's own
  jobs before Prometheus or Loki store anything. Loki stays one tenant: the
  ruler, Grafana and retention read across hosts as before. Measured first
  on the live stores: every agent pushes `instance` equal to its host and
  three jobs, and `host` equal to its host but for `Saruman`'s `shiva`
  certificate series and Alloy's `loki_write_*` endpoint label, which the
  relay keeps. `gandalf` pushes no logs, so its token is now refused on the
  Loki push path. Proved before the merge with the branch's relay and
  Caddyfile run beside the live stack on the real tokens: a log line and a
  series pushed with `Saruman`'s token and labelled as another host were stored
  as `host="Saruman"`, `instance="Saruman"`, a series under the job
  `blackbox` was dropped (6 processed, 3 written), and `gandalf`'s, the
  reader's and no token were refused on push while the reader's queries
  still answered 200. The proof left one log line (`app="ingest-relay-proof"`)
  and one stale series (`homelab_ingest_relay_proof`) under `Saruman`. One
  new rule, `IngestRelayDroppingSeries`, with its tests, one more
  metric rule.
- **The lab stack is split across three Docker networks.** Network hardening
  on `alexander`, applying the observability stack's split of the same day to
  `stacks/lab`: until today every service shared the one `lab` bridge. Now
  Grafana shares `grafana` with Prometheus, Loki and the lab's ingest proxy;
  `docker-socket-proxy` shares the internal `socket-proxy` with Alloy alone;
  and Alloy, Prometheus and Loki keep `lab`. Each member was kept for a peer
  read from the configs: the scrape jobs, the `Caddyfile`'s upstreams, Alloy's
  push URLs and Grafana's datasources; the lab's Loki has no ruler. Loki's
  delete API is off (`deletion_mode: disabled`): nothing used it.
  [architecture.md](architecture.md#networks-inside-the-stack) has the table.
- **Logins between Winterfell hosts now raise an alert.** Until today, an SSH
  login from one VLAN 99 host to another could raise no alert. morpheus never
  routes that traffic, none of these hosts runs a Wazuh agent, and
  `SshLoginFromUnexpectedSubnet` passes any source on VLAN 99. Three critical
  Loki rules now cover it:
  - `SshLoginOutsideExpectedSet` fires when the host, user and source of an
    accepted login on `morpheus`, `prometheus`, `trinity` or `oracle` are not
    in an expected set. The set is written once, in the rule.
  - `FirewallRootSessionHeldOpen` fires when a root session on the firewall
    stays open for twenty minutes. That is twice the ten minutes for which
    robo's SSH multiplexing holds a master open.
  - `FirewallGateRefusedRequest` fires when the forced command on the
    firewall's job key refuses a request.

  The set was read off 30 days of Loki. Over that window it would have fired
  on five (host, user, source) pairs, none of them a job's:
  - `admin@morpheus` from `oracle` with a password before 2026-11-23, and
    from the firewall itself. `admin` from `prometheus`, the switch export's
    jump, stays in the set until that jump moves to a user of its own;
  - `rabbit@trinity` from `prometheus`, whose key has since come off
    `trinity`;
  - one password login on `prometheus` and one on `trinity`, each from the
    host itself.

  Of 2,538 root sessions on the firewall in that window, 19 stayed open for
  more than a minute. All 19 were people working as root through
  `prometheus`. There are 31 Loki rules now, and 221 in all.

- **The observability stack is split across four Docker networks.** Network
  hardening on `prometheus`: until today every service shared the one
  `observability` bridge. Now Grafana shares `grafana` with Prometheus, Loki
  and the renderer; speedtest-tracker shares `speedtest` with Prometheus
  alone; and `docker-socket-proxy` shares the internal `socket-proxy` with
  Alloy alone, as `oracle`'s `alloy-socket-proxy` already did. Everything
  else stays on `observability`. Each member was kept for a peer read from
  the configs: the scrape jobs, the ingest proxy's upstreams, Alloy's push
  URLs, Loki's ruler, blackbox's one `via: compose` probe of Alertmanager,
  and Grafana's datasources and renderer. Grafana's Alertmanager datasource
  is removed. No dashboard named it, `grafana_datasource_request_total`
  showed it used on two days in thirty, and the runbooks already silence over
  loopback. Loki's delete API is off (`deletion_mode: disabled`): nothing
  used it, and Grafana's network still reaches Loki.
  [architecture.md](architecture.md#networks-inside-the-stack) has the table.
- **`golem` reports its patch state.** The re-check after
  [#1878](https://github.com/Gerrrt/HomeLab/pull/1878) found every audit fix
  holding, and one gap: unlike `odin` and `phoenix`, `golem` had no
  `patch-state` collector, so updates waiting on it reached no alert.
  `build-the-backup-guest.md` §10 now installs it, and §13's weekly look
  includes `SecurityUpdatesPending` and `RebootRequired`.
- **Firewall and inventory hardening on `morpheus`: `trinity`'s ARP entry is
  pinned, the UPS card answers one Hicks host, and the corporate laptops are
  blocked from management.** Applied on 2026-11-30 with the owner's go-ahead,
  after a copy of `config.xml` was kept on the firewall.
  - `trinity`'s Kea reservation now has *Create a static ARP table entry* set,
    so `arp -an` shows `10.0.99.40` as permanent on `igc0.99`, on the MAC it
    already had. `morpheus` pins fourteen reservations now, not thirteen. Most
    of Winterfell's host-scoped passes name `trinity`'s address, and it was the
    one Winterfell host with passes of its own that was not pinned.
  - `mjolnir`'s card is reached from Hicks by `desktop-02` alone. A pass for its
    `22` and a logged block for the rest of Hicks sit above the segment's `22`
    row, and the card's `443` pass now has `desktop-02` as its source. The two
    UPS runbooks that open the card's UI say to use `desktop-02`.
  - `WORK_PC` holds both corporate laptops, `10.0.50.69` and `10.0.50.70`, and
    its description no longer names a model. Three logged blocks at the top of
    Hicks' rules stop it from reaching Winterfell, the switch LAN and
    ImaginationLAN. `security.md`'s threat row, "has no management access", is
    now a control. Until today no rule used the alias, which held one laptop.
    `pfctl -t WORK_PC -T show` lists both addresses.
  - `check_firewall_claims.py` passes against the live ruleset with no change
    to `firewall-claims.yaml`. Each of these rules is host-scoped, and the
    claims file records only segment-wide reach and the firewall's own
    addresses.
- **No MCP server runs on `phoenix`, and §6a's check can now say so.** This
  follows the entry below, "ADR-0143 and ADR-0144 are applied on `phoenix`",
  which found four sessions from before the managed-settings file still
  running their servers. All four have now closed. The check that
  `build-the-jumpbox.md` §6a gave, `pgrep -af 'mcp'`, could never print
  `no MCP server running`, because every Claude Code session's own command
  line names its `mcp__` tools, so it matched the sessions themselves, the
  fresh one running it included. §6a now leaves the sessions out and adds a
  check of what the fresh session itself started. Run from a session started
  on 2026-11-30, after the last old one closed, the host check printed
  `no MCP server running`, and the session's only child process was its shell.
  ADR-0144's condition for an audit, no MCP server process, holds.
- **`phoenix` runs its `patch-state` collector, and `build-the-jumpbox.md`
  §6 now installs only that one.** The step added on 2026-11-27 ran
  `install-agent-collectors` with no `--only`, so the script tried every
  collector in its table on `phoenix`. It installed `patch-state` and failed
  the other 19 on a missing `qm`, `smartctl`, `docker` or data path, then
  exited non-zero. `apt-patch-state.prom` is written, so
  `SecurityUpdatesPending` and `RebootRequired` can fire for `phoenix`. The
  step now passes `--only patch-state`, as the other guests' runbooks do. The
  same day Alloy on `phoenix` was redeployed to the pinned 1.22.0 from 1.21.3.
- **Wazuh's SCA scores and open vulnerabilities reach the lab's Prometheus.**
  SCA and vulnerability detection had been on since the SOC was built, and
  nothing watched either. `scripts/collect-wazuh-posture-state.sh` now runs
  hourly on `odin`. It reads each agent's last SCA scan from the manager's
  own databases, and its open vulnerabilities by severity from the indexer's
  state index. The indexer query runs inside the manager, with the
  credential compose.yaml already gives it. Four lab rules, each with promtool
  cases, watch them:
  - `WazuhScaScoreRegressed`, a score five points under its week's best;
  - `WazuhSevereVulnerabilitiesRose`, a High or Critical count above anything
    in the week before;
  - `WazuhPostureStateUnreadable` and `WazuhPostureStateStale`.

  `check_detection_config.sh` now fails CI if `ossec.conf` turns either
  feature off, with a fixture for each.

  Two things were measured before the rules were written. The alert stream
  could not be the source of "new": the morning's manager upgrade re-scanned
  and wrote 765 Active and 764 Solved vulnerability alerts. And the
  vulnerability label is `cve_severity`, because an alert's own `severity`
  overwrote it in the first promtool run.

  The first baseline is in `security.md`: 25–27% on the domain's Windows
  guests and 46% on `garuda`. This is the first half of the gap analysis's
  January batch. The second, the monthly security review, lives in the
  private Lemmiwinks repository, and nothing of its output comes here.
- **ADR-0143 and ADR-0144 are applied on `phoenix`.** The 2026-11-27 entry
  "`phoenix`'s audit closes out" decided both and applied neither. On
  2026-11-29 `/etc/claude-code/managed-settings.json` was written as
  `build-the-jumpbox.md` §6a gives it, root-owned and mode 644. A session
  started after it ran no MCP server, while the four started before it still
  ran theirs. The same day `phoenix` (170) joined `golem-nightly` with the
  `backup` tag, as `build-the-backup-guest.md` §8 gives it. It also carries
  `toolchain`, which no script reads. That night's run ended `OK` at 21:45 on
  `Saruman`, and `golem` holds `vm/170/2026-11-30T05:38:38Z`. The run took 45
  minutes against the night before's 18, because the first backup of a guest
  is a full one.
- **Every checker has a fixture suite or is a probe; the to-do list is
  empty.** The eight Docker-backed checkers that were `todo` in
  `negative-fixtures-exempt.txt` each gained a `--self-test`, which
  `self-tests.sh` runs in CI. Each boots the same pinned image the check uses.
  A clean input must pass, and an input broken the way the checker exists to
  catch must fail on that check's own line:
  - `check_glance_config.sh`, 4 fixtures: a misspelt widget type, an unseeded
    variable, and YAML that does not parse.
  - `check_caddyfile.sh`, 5: an unknown directive, two token-map keys from one
    variable, an unmounted leaf path, and a space-indented line for `fmt`.
  - `check_loki_rules.sh`, 3: a rule whose LogQL does not parse, and a file
    the ruler evaluates nothing from.
  - `check_detection_config.sh`, 7: a duplicate rule id, an id out of range,
    malformed XML, bad indexer JSON, an `ossec.conf` element
    `wazuh-analysisd -t` refuses, and a Zeek script that does not parse.
  - `check_dashboard_roundtrip.sh`, 3: a dashboard Grafana loads but the
    export would rewrite, and `allowUiUpdates: false`.
  - `check_gosu_skip.sh`, 4: an entrypoint that calls gosu as 999:999, one
    that never calls it as root (the control), and a stale list entry. The
    entrypoints are wrappers mounted over the postgres image's own.
  - `check_hardened_boot.sh`, 7: a probe service that must boot, then hit the
    proof cache, and fail with a writable root, a kept capability, no
    `no-new-privileges`, a healthcheck that never passes, or a failing
    `smoke.sh`.
  - `check_container_health.py`, 15: the duration parser and the deadline,
    then a throwaway compose project with containers that are healthy,
    unhealthy, without a health status, never started, exited, and without a
    healthcheck. Its exemption said a fixture would have to fake the daemon's
    answers; these are the daemon's real answers.

  Each suite was mutation-tested on `alexander`: every check a fixture names
  was disabled in turn, and the fixture for it failed. The suites that boot
  more than one container run their cases at once, so the slowest, the
  dashboard round trip, takes about 30 seconds.
- **`oracle`'s agent is hardened too, and `siren` is off on purpose.** Running
  `deploy-agent.sh` from #1879 against `oracle` started `alloy-socket-proxy`
  as 65534 with the socket's group and both containers read-only. Its three
  jobs are up and nothing was dropped. `gandalf` and `Saruman` run the native
  package, which that change does not touch. `siren`'s `up=0` is
  `onboot: 0` (ADR-0029): the lab automation shut it down at 15:37 on
  2026-11-29 after #1872's clock change, as the runbook describes.

- **Weekly docs audit 2026-49, ADRs: two current-state lines still said
  `smaug` was deployed by hand.** `deploy-merged-changes.md` opened with "two
  hosts only", `prometheus` and `trinity`, above a table whose `smaug` row says
  it converges hourly. `architecture.md` described `oracle`'s by-hand deploy as
  "like `smaug`'s", and its `smaug` row said nothing of the converge. Both now
  follow [ADR-0148](adr/0148-converge-smaug-from-a-root-owned-checkout-on-the-pool.md).
  Two ADR notes are for the owner to decide, in #1882 and #1883.

- **`smaug` is set to converge on `main`, like `prometheus` and `trinity`
  ([ADR-0148](adr/0148-converge-smaug-from-a-root-owned-checkout-on-the-pool.md)).**
  Until now a change reached `smaug` by hand. `smaug-fetch.sh` printed a
  block, someone pasted it into a root shell, and then ran
  `docker compose up -d`. The cdrip work of 2026-11-28 and 2026-11-29 went
  through that four times. The new path:

  - `converge.sh` gains `--stack media`, with a checkout of root's at
    `/mnt/erebor/apps/converge/HomeLab`, outside every home.
  - `scripts/smaug-up.sh` stands in for `make up`, which TrueNAS cannot run.
  - `scripts/smaug-converge.sh` is the hourly job TrueNAS's cron runs.
  - The root-run collectors move into the same checkout.

  The gates and the record are the other hosts': signature, green CI,
  fast-forward only, a hard stop on a dirty tree. `DeployRecordMissing` now
  names `converge-media`. It supersedes ADR-0138's second decision, that the
  checkout on `smaug` was never a deploy path. `gerrrt`'s checkout still is
  not one. **Authored, not yet live:** the setup is
  `converge-the-host.md` §On smaug, steps 1–7, run as root on `smaug`.

- **`deploy-agent.sh` had missed the compose hardening, and `soc` had not been
  redeployed since.** The deploy check of 1873 and 1874 found the new
  settings running on `alexander` and `prometheus`. The renderer rendered all
  six dashboards read-only with `make screenshots`. Two hosts still ran the
  old shape:
  - `odin`'s checkout was 253 commits behind, so `soc`'s proxy ran as root
    with a writable root. `make up STACK=soc` brought it to main, with the
    Wazuh 4.14.11 and Velociraptor 0.77.4 patch bumps. All seven services
    passed their healthchecks and all six ship logs.
  - `trinity`'s `alloy` and `alloy-socket-proxy` are started by
    `deploy-agent.sh` with `docker run`, which no compose check reads, and the
    script had not been changed. It now gives the proxy `--user 65534:65534`,
    the socket's group, `--read-only` and tmpfs `/run` and `/tmp`, and Alloy
    `--read-only` with tmpfs `/tmp` and `/root/.cache`. Run against `trinity`,
    both came up that way and data arrived. The run still ended on the
    dropped-entries warning: the new Alloy replayed one container's log from
    2026-11-01 and Loki refused about 404,000 entries as too old, all in the
    first minute, with none since.

- **Four checkers have fixture suites, and the exemption list is down to
  eight.** `check_alert_channels.py`, `check_dashboards.py`,
  `check_loki_coverage.py` and `check_versions.py` each gained a `--self-test`,
  which `self-tests.sh` now runs in CI:
  - `check_alert_channels.py`, 17 fixtures: #214's url_file that nothing
    renders, an empty rendered file, and each heartbeat destination that cannot
    detect absence or dies with the house.
  - `check_dashboards.py`, 22: an unprovisioned datasource uid, overlapping and
    overflowing panels, a collapsed row's hidden panel (#78), and #83's level
    picker against the agent.
  - `check_loki_coverage.py`, 11: #261's rule blind to a host producing its
    lines, against a fake Loki, and the parsers on regexes holding braces and
    an unbalanced `)`.
  - `check_versions.py`, 15: #292's two documents stale together, a pfSense
    claim read off the wrong device, and the appliance skip (#616), against
    fixture Prometheus series.

  Each suite was checked by breaking the code it guards. Three mutations first
  went uncaught: the collapsed-row fixture used a defect the whole-JSON walk
  finds anyway, a push-service heartbeat warned exactly like an unknown one, and
  a balanced `(for user)` never tested quote tracking. Each fixture was
  sharpened until its mutation failed it. `check_dashboards.py` and
  `check_versions.py` had their per-item loops moved out of `main()` to be
  testable. Their output is unchanged, which for `check_dashboards.py` was
  confirmed byte for byte in all three modes. `check_negative_fixtures.sh`
  failed on the four stale exemption lines until they were removed.

- **The socket proxies run non-root and read-only, the renderer read-only,
  and zeek's root is measured.** These were the seven root services and one
  read-only gap that `HARDENING_EXEMPT` recorded as not measured on
  2026-11-29. Each pinned image was booted on a GitHub runner against a root
  or writable control:
  - **docker-socket-proxy:** as 65534 with the socket's group added, it died
    on `Cannot create pidfile /run/haproxy.pid`. With `/run` and `/tmp` on
    tmpfs it ran read-only, answered `/version` and still refused
    `/containers/{id}/archive` with 403. The #186 reason it was writable, that
    the entrypoint generates `haproxy.cfg`, stopped holding once the command
    read the committed file. All six proxies now run that way. Their group is
    `DOCKER_GID`, which `render-config.sh` reads from `/var/run/docker.sock`,
    because Docker's gid differs between hosts. `check_socket_proxy.sh` now
    boots the proxy with the user, groups, read-only root and tmpfs mounts
    from `compose.yaml`, not as root.
  - **renderer:** read-only with a 256 MiB `/tmp` tmpfs rendered an external
    page and a local one to the same PNG as the writable control.
  - **zeek:** as 65534 with NET_RAW and NET_ADMIN, capture failed with
    `pcap_activate: socket: Operation not permitted`, so it stays root, and
    that is now its recorded reason.

  `HARDENING_EXEMPT` drops from 27 root and 15 read-only entries to 21 and 8.
  The proxies and the renderer change at each host's next `make up`.

- **`alexander`'s `authorized_keys` names five machines, not two.**
  `build-the-lab-guest.md` §2 said only Hicks's and `phoenix`'s keys belong in
  `garnet`'s file. A read on 2026-11-30 found five keys, each tied to a
  machine and each used in the previous 30 days: Hicks, `phoenix`,
  `desktop-02`, `laptop-02` and `root@Saruman` for deploys. The runbook now
  names those machines, with a fingerprint check, rather than trimming keys
  that are in use. `security.md` and `build-the-bloodhound-guest.md` §3,
  which took "the one" operator key from that file, follow. This closes the
  last open key finding from the audit of `alexander`.

- **A lab alert nobody has looked at now reaches the phone.** The audit of
  `alexander` found `PbsJobFailed` firing in the lab for four and a half days
  with nobody seeing it, because the lab pages nobody (ADR-0020).
  `collect-guest-service-state.sh` on `Saruman` now also asks `lab-prometheus`,
  through `alexander`'s guest agent, one fixed query: is a warning or critical
  lab alert firing now that was firing six hours ago. Only the 0 or 1 crosses,
  as `homelab_guest_lab_alerts_unattended`. The estate's new
  `LabAlertsUnattended` warns on it, so `default` carries it to ntfy.
  [ADR-0151](adr/0151-let-whether-a-lab-alert-has-gone-unattended-cross.md)
  records why the bit may cross and the alert's name may not. Not yet
  installed on `Saruman`.

- **The lab Loki's `/ready` 503 was the probing, not Loki.** The audit of
  `alexander` reported `/ready` answering `Ingester not ready: waiting for 15s
  after being ready` for four days. dskit's lifecycler starts that 15-second
  wait at the first request to `/ready` and never reverts once ready, and
  nothing in the lab asked it, so every hand check after a restart began the
  wait afresh. On 2026-11-30 a restarted Loki left alone for a minute still
  answered 503 to its first `/ready`, and 200 sixteen seconds later. The lab's ingest proxy now asks
  `/ready` every 30 seconds as an active health check on its Loki routes, and
  the comments in `compose.yaml` and `prometheus.yaml` and the row in
  `deploy-stack.md` say why. This corrects the audit's finding 4.
- **The systemd README's unit tables are written from the units.**
  `scripts/gen_docs.py` (`make docs`) rewrites each table between
  `<!-- BEGIN GENERATED … -->` markers from the timers' `OnCalendar=` and
  their services' `Description=`. `make docs-check` runs in `validate.sh` and
  CI, and fails when a source changed and the table did not. Writing the
  tables the first time added `homelab-workflow-state`, which was installed
  and alerting but missing from the table that claims to be the schedule.
  The rows now use the units' own wording. The two notes the old rows carried,
  converge installing report-only and trinity's SMART read needing root, are
  hand-written prose under the tables. The generator refuses a schedule it
  cannot put into words, a unit with no description, a marker it has no
  generator for and a version in its output. It is the first of the README
  inventories to move: it covers inventories only, and prose stays
  hand-written.
- **Convergence skips a deploy that would change nothing, and can wait for
  morning.** `converge.sh` now records a revision applied without `make up` when
  every changed file is one `make up` never reads: docs, Markdown, `.github/`,
  `.claude/`, `ansible/`, `packer/` and `tofu/`. A docs-only merge no longer
  restarts Home Assistant on `trinity` (#1573). `HOMELAB_CONVERGE_QUIET`
  (`HH:MM-HH:MM`) holds any other deploy until its window ends. Such a run
  records the new `homelab_deploy_deferred 1`, and `DeployBehind` gains a
  second `unless` on that gauge, so a night of waiting does not page. An
  optional `CONVERGE_GITHUB_TOKEN` (no permissions) raises the CI ask from the
  shared anonymous 60 an hour to 5,000, and reaches `curl` on stdin only. This
  is the first half of the brief's deploy-on-merge answer; the CI-green ping
  that starts converge early follows separately. Nothing changes on a host
  until the window or the token is set in `/etc/default/homelab-timers`. The
  path skip applies on the next converge.
- **Every script, timer and workflow has a row in its README, and CI checks
  it.** `gen_docs.py --check` now also fails a file under `scripts/`, a timer
  under `systemd/` or a workflow under `.github/workflows/` that its README never
  names in backticks. Those tables stay hand-written, because their rows are
  prose, but a new file with no row now fails a PR. The first run found five
  that had none: `cloud-setup.sh`, `collect-workflow-state.py`, the
  `homelab-wazuh-posture-state` agent timer, `homelab-ragnarok-stop` and
  `scorecard.yml`. Rebased onto the controls catalogue's merge, it found five
  more, all new that day: `check_controls.py`, `test_zeek_replay.py`,
  `eol_watch.py`, `check_network_inventory.py` and `phoenix-drill.sh`. Each now
  has its row.
- **The systemd README's unit tables are written from the units.**
  `scripts/gen_docs.py` (`make docs`) rewrites each table between
  `<!-- BEGIN GENERATED … -->` markers from the timers' `OnCalendar=` and
  their services' `Description=`. `make docs-check` runs in `validate.sh` and
  CI, and fails when a source changed and the table did not. Writing the
  tables the first time added `homelab-workflow-state`, which was installed
  and alerting but missing from the table that claims to be the schedule.
  The rows now use the units' own wording. The two notes the old rows carried,
  converge installing report-only and trinity's SMART read needing root, are
  hand-written prose under the tables. The generator refuses a schedule it
  cannot put into words, a unit with no description, a marker it has no
  generator for and a version in its output. It is the first of the README
  inventories to move: it covers inventories only, and prose stays
  hand-written.
- **A green merge can converge within minutes (ADR-0159).** The new
  *Deploy ping* workflow posts each SHA that CI passed on `main` to an ntfy.sh
  topic named by the `DEPLOY_PING_TOPIC` secret. On `prometheus` and
  `trinity`, `homelab-deploy-listen` holds that subscription as a dynamic user
  and touches a file. A path unit then starts the host's own converge unit two
  minutes later, with every signature and CI gate unchanged. The ping carries
  no authority, so a forged one costs one fetch. The hourly timer stays as the
  backstop. It is installed by `scripts/install-deploy-kick.sh`, and nothing
  happens until the secret is set and a host runs the installer
  (`converge-the-host.md`, *Converge within minutes of a merge*).
- **Each Linux host has a written patch ring (ADR-0160).**
  `scripts/configure-patching.sh`, run on the host, writes its
  unattended-upgrades schedule and reboot policy:
  - ring 0 (`odin`, `phoenix`): daily, rebooting itself;
  - ring 1 (the other Linux hosts): Thursdays, rebooting itself;
  - ring 2 (`trinity`): Sundays, and never rebooting itself.

  Security origins only. Docker Engine, containerd and the compose plugin are
  kept out of unattended runs and taken by hand in the monthly window. The
  script refuses a Proxmox host, and a host with no ring.
  `SecurityUpdatesPending` and `RebootRequired` are unchanged. The ring table
  and what stays manual are in `patch-the-hosts.md`. Nothing changes on a host
  until someone runs `--install` there.
- **The sensitive tier has a readiness ledger, held to the stack.**
  `stacks/sensitive/services.yaml` gives each of the 23 services a row:
  - what it is for, by role;
  - the most sensitive data it holds;
  - where that data lives;
  - which catalogue controls prove its backup (`BKP-05`, `BKP-06`);
  - its runbook;
  - when a restore of it was last proven;
  - when its readiness was last reviewed by hand, and what is still open.

  The new `scripts/check_services.py` (`make check-services`, in `validate.sh`
  and CI) fails a missing or orphan row, and a `state` that disagrees with
  `compose.yaml`'s named volumes or `backup-volumes.sh`'s `DISPOSABLE` table.
  It also fails an unknown control id, a service with no healthcheck and no
  stated reason, a runbook that does not exist, and a date in the future.

  A `gen_docs.py` generator writes the readiness table into the stack's
  README. Only Immich's restore is on record (the 2026-09-28 rehearsal).
  Every `review` starts empty and shows as "not yet", because MFA, sign-up
  and default credentials can only be checked by a person.

## 2026-11-29

- **`shiva`'s block on `morpheus` did not exist until today, and is now in
  place and tested.** This corrects the 2026-11-13 entry *`shiva` re-read over
  Redfish, from `Saruman`*. That entry says a block on `igc0.30` from
  `10.0.30.10` to anything off the segment sits above *Allow internet*, and
  [#1487](https://github.com/Gerrrt/HomeLab/pull/1487) wrote the same into
  `hardware.md`, `network.md`, `security.md` and `SECURITY.md`. The rule had
  not been added. A check in pfSense on 2026-11-24 was taken as confirming
  it, but nobody read the rule list. Read today, ImaginationLAN held no rule
  naming `10.0.30.10`, so the iLO had kept the lab's outbound internet through
  *Allow internet* the whole time.
  - The rule was added at the top of ImaginationLAN: Block, IPv4, any
    protocol, `10.0.30.10` to `! 10.0.30.0/24`, logged.
  - The test was a virtual-media *Insert Media* from the iLO with
    `http://1.1.1.1/test.iso`. The firewall log shows the rule blocking nine
    SYNs from `10.0.30.10` to `1.1.1.1:80` (three connection attempts, each
    retried), and its counter read 576 B. No reply came back.
  - The four current-state documents now date the block 2026-11-29. It covers
    IPv4 only. The iLO holds just a link-local IPv6 address, because the lab
    routes no IPv6.

- **`golem` patches Debian's updates itself, and its upkeep is written down.**
  A re-check after the audit ([#1774](https://github.com/Gerrrt/HomeLab/pull/1774))
  found ten updates waiting, two of them Debian security fixes and one a
  kernel. They were applied and `golem` rebooted onto the new kernel.
  `build-the-backup-guest.md` §2 now installs `unattended-upgrades` for
  Debian's origins, and masks systemd's SSH generator, which logged an
  `AF_VSOCK` error on every boot. §10 turns PBS's own mail off: it had no
  route off the lab, and three job reports sat undelivered in Postfix's
  queue. The new §13 lists what still needs a person: Proxmox's packages
  monthly, a reboot and old-kernel purge after a kernel, the `/alerts` look,
  and the quarterly restore. Two old kernels were purged, keeping one
  fallback.

- **`golem` now says when a backup was last restored, and
  `PbsRestoreTestOverdue` fires after 35 days without one.** 50 days passed
  between the restore of 2026-10-07 (the correction below) and the one of
  2026-11-26, and nothing noticed.
  - **The signal.** PBS logs every restore as a `reader` task by
    `Saruman`'s token. A nightly backup opens none: the two nights before
    the 2026-11-26 restore had 32 backup tasks and no reader. A disk
    restore's log registers the image early, as
    `register chunks in 'drive-scsi0.img.fidx' as downloadable`. PVE's
    *Show Configuration* also opens a reader, but fetches only `.blob`
    files. `scripts/collect-pbs-task-state.py` now publishes
    `homelab_pbs_restore_last_timestamp_seconds{store}`. It is the end of
    the newest reader task that ended `OK` and registered a `drive-*` image
    or a `.didx` archive, and 0 when the task log holds none. It reads logs
    newest first and stops at the first match. Run with `--print` on
    `golem`, it read `1795758139`, 2026-11-27 05:42 UTC. That is when the
    2026-11-26 restore's last image finished, 21:42 PST.
  - **The rule.** `PbsRestoreTestOverdue` in `stacks/lab` fires at 35
    days, with a firing case and a quiet case in `lab.test.yaml`.
    `build-the-backup-guest.md` §9 now restores one guest's nightly a
    month, a different guest each time. The rule sees the read, not the
    boot, so the boot check and the changelog entry stay the operator's.
  - **Not deployed yet.** `golem` runs the old collector until
    `install-agent-collectors.sh --only pbs-task-state root@10.0.30.80` is
    run from `Saruman`, and the rule loads when `stacks/lab` next deploys on
    `alexander`.
- **The `large_data` overcommit the 2026-11-26 restore warned about is
  watched, and nothing was changed.** The 2026-11-26 entry recorded LVM's
  warning that `Saruman`'s thin volumes sum to under 2.00 TiB on an
  876.21 GiB pool. ADR-0081 accepted that overcommit on 2026-10-06, on the
  condition that what is written stays well under the pool. Read by the
  operator on `Saruman` today:
  - **`lvs`:** `large_data` 55.83% data and 2.02% metadata. `pve/data` is
    at 3.51% and 0.36%.
  - **`thin-pool-state.prom`:** it matched to within a tenth of a point,
    written at 15:00:36 PST. `homelab-thin-pool-state.timer` next ran ten
    minutes later.

  So `ThinPoolNearlyFull` (80% data, 60% metadata), `ThinPoolWillFillIn24h`
  and `ThinPoolStateStale` in `stacks/observability` are reading live
  numbers. Autoextend would change nothing: `vgs` shows 124.00 MiB free in
  `large_data`, so the pool has nothing to extend into. The first look for
  a thin-pool alert searched `stacks/lab` alone, which is why it found none.
- **Correction to the 2026-11-26 entry "A nightly backup of the lab domain
  restores and boots".** It says that entry's restore was the first since
  2026-10-03. `golem`'s task log shows another between them. On 2026-10-07,
  between 13:26 and 13:31 UTC, `Saruman`'s token read
  `vm/155/2026-10-07T06:48:48Z`'s `drive-scsi0` and TPM-state images, so
  that nightly was fully restored. The repository has no record of it.

- **Every long-running service is held to `cap_drop: [ALL]`, a read-only root
  and a non-root user.** `check_compose_health.py` now checks all three, next
  to its no-new-privileges guard. A survey of the 69 long-running services found
  every one dropping every capability, and the Docker socket only in the six
  socket proxies. 20 had no read-only root. Five of those were the Alloys in
  `analyst`, `bloodhound`, `lab`, `sensor` and `soc`, which had drifted from the
  estate's Alloy, measured read-only under #186. They now carry the same
  `read_only: true` and `/tmp` and `/root/.cache` tmpfs mounts, which take
  effect at each host's next `make up`. The other 15 are in a new
  `HARDENING_EXEMPT` table, each with the reason its `compose.yaml` already
  records. The screenshot renderer is the exception: it is listed as not
  measured. A `user:` of root fails statically. With no `user:`, `--probe`
  reads the image's own user, which is cached per digest like the binary
  proofs. The first probe run found 26 more services running as root, so 27
  in all with `bloodhound`'s chosen uid 0. 20 have a measured reason in their
  stack's comments. The six socket proxies and zeek have none, and are listed
  as not measured as non-root, which leaves them open. `security.md` named
  only Alloy, speedtest-tracker and MakeMKV as running as root. In the
  estate's stack that list now reads Alloy, speedtest-tracker and the socket
  proxy, and it points to the table for the rest.

- **Media: `cdrip`'s first build loaded no patch, and its `COPY` now sets
  the mode.** §6.14's fetch and build ran on `smaug` from `f17c8cc3`.
  `--version` printed `whipper 0.10.0` under a `PermissionError` on
  `cdrip_copymode.py`, so whipper ran without the `chmod` fix and the first
  rip would have died as the trial's first did. Files root fetches into
  `erebor/apps` are `0770 root:root` by the dataset's inherited ACL, `COPY`
  kept that, and 65534 could not read the file; the trial had built from
  `0644` copies. The Dockerfile's `COPY` sets `--chmod=0644`, and §6.14 step
  3 now checks that the patch loaded, not only that whipper starts.
  With that, §6.14 is done: a 13-track CD ripped through the deployed
  service, every track AccurateRip-accurate, and it played in Navidrome.

- **Media: `cdrip` saves each album's cover.** The first two albums reached
  Navidrome with no art: whipper fetches none unless asked, and neither
  album's FLACs carried any. The rip now passes `--cover-art file`, which
  saves the release's front cover from the Cover Art Archive as `cover.jpg`
  in the album folder, the first place Navidrome looks. whipper moves that
  file out of `/tmp` with `shutil.move`, whose `copystat` chmods, so the patch
  that ignores `EPERM` from `copymode` now covers `copystat` too. ADR-0147
  gains a note, and `rip-a-disc.md` says how to add a cover to an older album.

- **Focus 0 checks every ADR's Decision about once a year.** It checked the
  Decision of the 15 newest ADRs against the code, so of 147 the oldest 132
  never had that check. The workflow now picks 15 of those 132 as
  `ADR_WINDOW`, and the window moves on by 15 every six weeks, one focus-0
  cycle: about 54 weeks for all of them. The focus-0 *Coverage* list grows
  from fifteen lines to thirty. The last focus-0 run used 59 turns of 150.

- **A new checker cannot land without fixtures.** `self-tests.sh` runs every
  suite it finds, but a `check_*` with no suite was simply not found, and 14
  of the 28 had none. `scripts/check_negative_fixtures.sh`, run by `lint.sh`,
  fails a `check_*` that has neither a `--self-test` suite nor a line in
  `scripts/negative-fixtures-exempt.txt`. The 14 are listed there: two as
  `probe` (`check_socket_proxy.sh` and `check_syslog_senders.sh` send what
  must be refused against the pinned image), twelve as `todo`. The list only
  shrinks: an entry for a checker that gained a suite, or that is gone, fails.
  It checks that a suite exists, not that it holds a known-bad case.
  `scripts/README.md` also gains the row `check_image_metadata.py` missed, and
  `lint.sh`'s image block gets back its `printf '%s\n'`, which was committed
  with the `\n` as a literal line break.
- **`titan`'s audit: the last three findings, read rather than left.**
  - **The fs-freeze timeouts.** This is the open line in the 2026-11-25
    `Saruman` entry. In `Saruman`'s task logs, the nightly backup's freeze of
    `titan` failed twice: on 2026-11-08 and on 2026-11-13, with
    `couldn't hold writes: fsfreeze is limited up to 10 seconds` (`0x80042314`)
    and VSS 12340 and 12298 on the guest. Both runs still finished, without a
    quiesced filesystem. From 2026-11-14 to 2026-11-29 every freeze went
    through. Three runs (2026-11-10 and 2026-11-24 on `titan`, 2026-11-27 on
    `ramuh`) logged `unable to check guest fs freeze status - got timeout` and
    then froze and thawed normally. The cause of the two failures is
    unconfirmed: VSS could not hold writes for ten seconds, which is what one
    mirrored spindle pair under the nightly window would do. Nothing to fix
    while it does not recur.
  - **The feature firewall rules** are Windows's shipped allows, with nothing
    listening behind them. They are left as shipped, and
    `build-the-lab-domain.md` §10 now says so.
  - **The log noise.** `PendingFileRenameOperations` holds an Edge updater
    folder that it removes at the next boot. CertEnroll 86 is the SCEP client
    at boot, with no CA to enrol from. The Kerberos 5 and GroupPolicy 1126 of
    2026-11-24 were a new problem: every lab guest boots with its clock 8 hours
    behind, because Proxmox presents a `win11` guest's RTC in `Saruman`'s
    Pacific time and the guests run on UTC. w32time corrects it about a minute
    after boot (event 52, offset 28801 s). ADR-0029 named the trap, and
    [#1868](https://github.com/Gerrrt/HomeLab/issues/1868) now tracks closing
    it.

- **Lab domain: the guests' clocks are right from boot (#1868).** Every
  lab guest booted 8 hours behind. Proxmox presents an `ostype=win*` guest's
  RTC in `Saruman`'s Pacific time, and the guests run on UTC, which Windows
  also takes the RTC to be in. The six were built on Pacific and moved to UTC
  by `roles/base`'s first real run, which is when this began. ADR-0029 named
  the trap. Until w32time stepped the clock, about a minute after boot,
  Kerberos failed: `titan` logged Kerberos 5 and GroupPolicy 1126 on
  2026-11-24, then w32time 52 with an offset of 28801 s.
  - **Fixed** with `localtime=0` on the six VMs and on templates 911 and 912,
    set through the API on 2026-11-29. Neither `bpg/proxmox` nor the Packer
    builder has the option, so `wait-for-sysprep.sh` now sets it on each
    Windows build before conversion, and a full clone copies it.
    `tofu plan` reports no changes.
  - **Applied** by a cold restart of each guest, since the RTC mode is read
    at VM start: `titan`, `ramuh`, `carbuncle`, `bahamut`, then `leviathan`.
    `siren` was booted for the check and stopped again. Each booted on time,
    with no step at boot. `verify.yml`'s new check, "the clock was right at
    boot", fails on `titan`'s 2026-11-24 boot and holds on today's.
    `verify.yml` then held on all five running guests: `bahamut` 71 checks,
    `leviathan` 38, `titan` 31, `carbuncle` 29, `ramuh` 27.
- **Weekly audit 2026-48, focus 1 (`ansible/`): three doc fixes.**
  `ansible/README.md` now lists `weakness_unsigned_ldap`, `weakness_maq` and
  `weakness_spooler` among the roles, and `lab_domain` among the groups.
  `build-the-lab-domain.md`'s tag table now has the `unsigned_ldap`, `maq`,
  `spooler` and `sysmon` tags, and says nine weakness tags, not six. The
  inventory addresses, the playbooks, the role use and the `phoenix.env`
  variables matched.

- **OpenSSF Scorecard runs weekly.** `.github/workflows/scorecard.yml` scores
  the repository every Monday and on every push to `main`, publishes the
  result, and uploads its SARIF to code scanning. Every action in it is pinned
  to a commit SHA, and Dependabot's `github-actions` entry keeps them current.
  Code-Review and Branch-Protection are expected to score low for a
  one-maintainer repository; [`security.md`](security.md#openssf-scorecard)
  says why.

- **The weekly audit's commands no longer see its token.** The job set no
  subprocess scrub: claude-code-action turns
  `CLAUDE_CODE_SUBPROCESS_ENV_SCRUB` on only for `allowed_non_write_users`,
  which the audit does not use. It is set in the step now. The job installs
  `bubblewrap` and `socat`, which the scrub's sandbox needs and which the
  action installs only in that same case. It denies reads of `/proc`, `/sys`,
  the runner's `_temp` and the home config directories, and allows the
  sandbox only `api.github.com` and `github.com`. The pinned action installs
  Claude Code 2.1.332, which already refuses `/proc` by itself. Prompted by an
  outside gap analysis of the audit system; its other claims are being checked
  against the repository before anything else is adopted. See
  [`security.md`](security.md#the-weekly-audit-cannot-read-its-own-token).

- **Tracked images carry nothing but pixels.** A new lint check,
  `scripts/check_image_metadata.py`, fails a PNG with any chunk beyond the
  ones a renderer needs (EXIF, text chunks other than `Software`, private
  chunks) or with bytes after IEND. It fails a JPEG with EXIF, XMP, IPTC or a
  comment. Its first run found two of the ten tracked images carrying their
  draw.io source. `docs/diagrams/previous/Network_Diagram.png` had it in a
  `tEXt` chunk. `matrix_elysium.png` had 9.9 MB of another diagram after IEND,
  whose labels name devices by room, against
  [`security.md`](security.md#what-this-repository-deliberately-does-not-publish).
  Both were stripped with the script's `--strip`. The decoded pixels are
  byte-identical, and `matrix_elysium.png` went from 12.5 MB to 2.6 MB. Git
  history still holds the old files.

- **`network.md` names each Wi-Fi network's wired eero.** It is the unit
  reserved at `.11`: `eero-trusted-1` in the media room on `ether6`,
  `eero-iot-1` in the bedroom on `ether21`, and `eero-guest-1` in the kitchen
  on `ether23`. The rooms were reported by the operator and match the
  reservation names on `morpheus`. The ports were read from `neo`'s
  forwarding table the same day. The other five eeros mesh.

- **`network.md` names the UPS card's switch port, `ether5`.** `mjolnir`'s
  AP9641 MAC is learned there on `neo`, untagged in VLAN 99. Winterfell's
  notes now say so, as CasaBonita's already did for `smaug`'s `ether17`.

- **The Xumo Stream Box has a Kea reservation at `10.0.40.50`.** It held a
  lease, which moved from `.101` to `.100` between 2026-11-11 and 2026-11-28.
  The reservation on `morpheus`'s CasaBonita server sits below the
  `.100–.200` pool, beside the television's at `.40`, so no lease can take
  it. `network.md`'s row and note and the diagram say `.50`; the 2026-11-28
  entry's `.100` was true when written.

- **Weekly docs audit 2026-48, focus 4 (secrets, tofu, packer).** One doc fix:
  `packer/README.md` named neither `ubuntu/prune.sh` nor
  `ubuntu/no-initramfs-network.sh` under *What is here*, though the Ubuntu
  build runs both and the template runbook describes them. It names both now.
  Every `secrets/*.sops.yaml` has a `sops:` block and a rule, every rule
  matches a file or is a documented placeholder, and every example's keys match
  its encrypted twin. Ledger: `docs/audit/FINDINGS.md`.
- **Weekly docs audit, week 2026-48, stacks (third pass).** Two counts and a
  list had drifted. `docs/observability.md` said eleven rules carry
  `category: security`; the Prometheus and Loki rule files carry thirty-seven,
  so it says thirty-seven. The root README's repository-layout comment for
  `stacks/media` omitted MakeMKV and now names it. Every stack has a README and
  is listed in the root README and `docs/architecture.md`, every compose
  service is named in its stack's README, and the alert counts, scrape jobs,
  dashboards, Alertmanager receivers and the ports and paths that runbooks name
  in `stacks/` all matched. Ledger: `docs/audit/FINDINGS.md`.

- **The scheduled GitHub workflows have a heartbeat.** cve-scan, digests, the
  weekly audit, wiki-watch and Scorecard run only on GitHub's schedule.
  GitHub stops a public repository's schedules after 60 days without
  activity and tells nobody. A new daily job, `workflow-state`
  (`scripts/collect-workflow-state.py`), records each workflow's state and
  newest finished scheduled run from the public API. Three warnings read it:
  `ScheduledWorkflowStale`, `ScheduledWorkflowDisabled`, and
  `AuditTokenExpiringSoon`, which fires 30 days before the audit's one-year
  `CLAUDE_CODE_OAUTH_TOKEN` lapses. The issue date in the script is
  2026-11-26, the day the audit was added (#1773). The clock is "last run",
  not "last success": the first live read found `digests` had failed on each
  of the four Mondays since 2026-11-02. Each failure was reported, and none
  of them means the schedule stopped. 190 Prometheus rules now, 218 in all.
  [`schedule-maintenance.md`](runbooks/schedule-maintenance.md#the-workflows-github-runs-and-the-audits-token)
  has the rotation steps.

- **Weekly docs audit, week 2026-48, stacks (second pass).** Three current-state
  documents still called MakeMKV undeployed after the 2026-11-28 entry
  recorded it deployed and its `Allow 5800 to smaug` pass created:
  `stacks/media/README.md` (twice) and `docs/architecture.md`. They say so now,
  and the root README's media row names MakeMKV. `stacks/observability/README.md`
  named neither `archiver`, `gitleaks`, `trivy` nor the seven `lint` profile
  services in `compose.yaml`; it names all ten now. Every service in the other
  stacks is in its README, the alert counts (187 metric, 28 log, 25 and 13 in
  `stacks/lab`), the fourteen and six scrape jobs, the eight dashboards and 156
  panels, and Alertmanager's receivers match their prose. Ledger:
  `docs/audit/FINDINGS.md`.
- **Weekly docs audit 2026-48, focus 0 (ADRs).** One doc fix:
  `build-the-nas.md`'s step on `rips/` named `builtin_users` Modify as the
  entry that lets `samwise` move rips. ADR-0134 replaced that entry with one
  for `samwise` on 2026-11-25, so the sentence now names `samwise`'s own
  Modify entry. The ADR numbers, status lines, supersession links and README
  counts were all current.

- **Media: a ripped album was lost from the share, and `erebor/media` gets a
  nightly snapshot task.** The 13-track CD ripped in the `cdrip` trial on
  2026-11-28 was deleted from `rips/music/` at 06:05 while being moved into
  `music/`. It was on no other path on `smaug`, the share has no recycle bin,
  and `erebor/media` had no snapshots, so the CD was ripped again.
  [`build-the-nas.md`](runbooks/build-the-nas.md) §4.2 now specifies a daily
  snapshot of `erebor/media`, kept two weeks. It is an undo, not a backup.
  The task was created at 09:55 and the first snapshot taken by hand. Windows'
  Previous Versions tab lists the snapshots, but copying a folder out of one
  hung File Explorer, so restores go through the root shell.

- **The lab's leaf has an expiry watch.** `grafana-lab.matrix.elysium`,
  served by Grafana and the ingest proxy on `alexander` and due 2028-12-08,
  was read by nothing: no estate probe reaches `10.0.30.40` and the lab runs
  no blackbox exporter (audit of `alexander`, 2026-11-13, finding 8). ADR-0084's
  collector now runs there too, as `homelab-lab-cert-expiry.timer`, reading
  `:9443` and `:3000` daily. Four lab rules read it:
  `TlsCertificateExpiringSoon` at 30 days, `TlsCertificateExpiryImminent` at
  7, `TlsCertificateUnchecked` and `CertExpiryStateStale`. The installer gates
  it on a marker directory, `/etc/homelab/lab-guest`, which
  `build-the-lab-guest.md` §6 creates. `generate-certificates.md` gains *The
  lab's leaf*, with its renewal. Not yet installed on `alexander`.

## 2026-11-28

- **The Xumo Stream Box is at `10.0.40.100`, not `.101`.** The 2026-11-11
  entry read `.101` from a lease, and the box has no reservation, so its
  address moved. On 2026-11-28 its MAC was learned on `neo`'s `ether16` in
  VLAN 40 and `morpheus`'s ARP table had it at `.100`. The household wiki
  listed it as an unnamed device on `ether16`; the operator named it.
  `network.md`'s row is corrected and now says the address is a lease.

- **`trinity`: `converge-sensitive` refused twice because a secrets edit was
  in progress in its deployment checkout.** At 05:26 UTC on 2026-11-27 and
  05:30 on 2026-11-28 the only dirty file was `secrets/sensitive.sops.yaml`.
  Both were Glance edits made with `make secrets-edit` in `~/code/Gerrrt/HomeLab`
  that were waiting for their pull requests (#1779, #1796). Each cleared on the
  next run, after the merge and a pull, but `ScheduledJobFailed` fired for
  each. `converge-the-host.md` (*The tree is dirty*) and
  `stacks/sensitive/README.md` now say to edit secrets from a worktree. Running
  `sops -d` from outside the tree confirmed that the age key does not depend
  on which tree it runs in.

- **Media: `cdrip`, whipper for audio CDs, added behind the `cd` profile, and
  the estate's first image built rather than pulled (ADR-0147).** No
  maintained whipper image exists, so `stacks/media/cdrip/Dockerfile`
  installs Debian's package on a base pinned by digest. `check_image_pins.py`,
  `scan-images.sh` and Dependabot now cover a `build:` and its `FROM`, and
  `smaug-fetch.sh` installs a file into a subdirectory. A trial on `smaug`, in
  a project of its own, ripped a 13-track CD with no capabilities. Every
  track was AccurateRip-accurate, the drive's read offset is +6, and memory
  peaked at 106.5 MiB. The first rip died on `chmod` in `erebor/media`, whose
  `aclmode=restricted` refuses it, and the image now ignores that one
  `EPERM`. The deploy is `build-the-nas.md` §6.14.

- **`network.md`'s LAN row said the switch LAN reaches "Everything"; it reaches
  the gateway's DNS, NTP and syslog.** The cell went from "Nothing" to
  "Everything" on 2026-09-01 (#104), when *Default allow LAN to any* still
  stood. The six blocks of 2026-09-02 made it wrong the next day. The
  2026-09-06 entry corrected the prose but not the cell, and its footnote
  has described the closed state since. `successor-handover.md` carried the
  same claim, that the switch LAN reaches every segment, as a path into
  Hicks's management; it now names ImaginationLAN's two host-scoped passes to
  `10.0.99.20` instead. Found during the household wiki sweep.

- **`prometheus`: converge refused from 15:27 UTC because the deployment
  checkout was left on a branch.** The screenshot re-shoot was committed on
  `gerrrt/update-screenshots` in `robo`'s tree. It merged as #1803 at 15:44,
  but the tree stayed on the branch. Every hourly converge then exited 2 on the
  branch check, so four warnings fired on `prometheus` and stayed up:
  `ScheduledJobFailed` and `ScheduledJobStale` for `converge`, `DeployUnapplied`
  (HEAD was the branch commit, never applied), and `DeployUnverified` (a
  commit made on the host carries no GitHub signature). The tree was clean and
  its one commit was on `main` as #1803, so `git switch main` lost nothing. It
  was switched back at about 23:50. `docs/images/README.md` now says to commit
  a re-shoot from a worktree, so the deployment checkout stays on `main`.

- **MakeMKV is deployed on `smaug`, and its hardening is measured**
  ([#1454](https://github.com/Gerrrt/HomeLab/issues/1454), ADR-0114).
  `build-the-nas.md` §6.11 was done end to end. The first start failed: the
  front end's nginx carries `NET_BIND_SERVICE` as a file capability, and the
  set written from the image's design lacked it. One trial per capability
  then kept `CHOWN`, `DAC_OVERRIDE`, `KILL`, `SETGID` and `SETUID`, and
  dropped `FOWNER`. A full DVD rip peaked at 498.5 MiB, so the ceiling went
  from 2g to 1536m. `Allow 5800 to smaug` was created, the *Movies* library
  plays on a television, and the `igc0.40` tripwire still matched 0 packets.

- **Weekly docs audit, week 2026-48, stacks.** Two READMEs corrected.
  `stacks/media/README.md` said `stacks/sensitive` puts seventeen services
  behind Caddy; its compose file has twenty-three. `stacks/observability/README.md`
  did not name `renderer`, the screenshot service behind the `capture` profile;
  it does now. Ledger: `docs/audit/FINDINGS.md`. Refs #1805.

- **Lab domain: #1770 applied to `siren`, the last guest without it.** The
  2026-11-27 entry left `siren` out because it was stopped (`--onboot 0`). It
  was started for the run and shut down again after it. `lab-domain.yml
  --limit siren --tags base,sysmon,soc,exporter` ran from `phoenix` after a
  `--check --diff` run that predicted the same changes. It removed the Sysmon
  zip and its unpacked folder and the Wazuh, Velociraptor and exporter MSIs,
  and cut the textfile directory to SYSTEM and Administrators. Nothing
  reinstalled. `siren` had no `Panther\unattend.xml`, so #1778 changed nothing
  there. `verify.yml` then held: 28 checks. Both PRs are now on all six guests.
- **Weekly audit, scripts, systemd and workflows: one row was short.**
  `scripts/README.md` said `check_tool_versions.py` checks the Packer plugin
  and Galaxy collection pins; it also checks the Alpine and Gentoo cloud image
  pins, and the row says so now. Every script has a row and every named script
  exists, every timer schedule matches its `OnCalendar`, and the runbooks' script
  names and flags exist. `.github/OVERVIEW.md` has the same gap and is not
  editable by the audit (Refs #1799), and still lacks rows for two workflows
  (Refs #1795).

## 2026-11-27

- **`phoenix`'s audit closes out (ADR-0143, ADR-0144).** The 2026-11-27
  recheck of `phoenix` found its `packer` and `tofu` at 1.16.1 and 1.13.1. The
  pins in `stacks/observability/compose.yaml` have been 1.16.2 and 1.13.9 since
  the bumps of 2026-11-08 ([#1313](https://github.com/Gerrrt/HomeLab/pull/1313),
  [#1319](https://github.com/Gerrrt/HomeLab/pull/1319)), and both runbooks'
  `V=` lines still named the old tags. The earlier audit had compared the
  binaries with `required_version`, which both still met. Both were
  reinstalled from their checksummed release zips the same day, and `tofu
  validate` and `packer validate -syntax-only` passed. The two runbooks now
  read `V=` from `compose.yaml`. The same recheck found nothing had backed up
  `tofu/`'s state since `build-the-backup-guest.md` §9 deleted its proof, so
  ADR-0143 adds `phoenix` to the nightly job. It also found the agent session
  on `phoenix` still launching two `npx` MCP servers, so ADR-0144 accepts the
  sessions and refuses the servers with a managed-settings file.
  `build-the-jumpbox.md` §6 gains the textfile-collector step whose absence
  left `SecurityUpdatesPending` and `RebootRequired` blind to `phoenix`.
  Neither ADR is applied yet.
- **Household wiki swept against the repository
  ([#1457](https://github.com/Gerrrt/HomeLab/issues/1457)): 269 corrections
  on 73 pages.** Every page was read against `network.md`, `hardware.md`,
  `architecture.md` and the ADRs for the issue's fact groups D1–D11 and
  anything else they contradicted. The largest groups were the `curl`
  commands still aimed at `10.0.99.20:9090` and `:3100` (behind the ingest
  proxy since 2026-09-30, so they now run against `localhost` on
  `prometheus`), `trinity`, `smaug`, the offsite copy and the switch backup
  still described as not built, the passes added to the firewall since
  September, and SSH described as still taking passwords. Passages inside a
  page's "kept as written" callouts were left as the record they are.
  The edits went in through the wiki's REST API under a personal access token,
  so each page's history shows them. An API key cannot save a page in this
  Wiki.js: saves need a user. The sweep also found
  `hardware.md`'s U18 row still saying `gandalf` is off between range
  sessions, against ADR-0125; it says always on now. The pages' HTML would not
  re-render: the server renders through headless Chrome, and inside
  `wiki-app`'s 512 MiB, beside the app's 417 MiB, Chrome lost its renderer on
  every page and each render timed out. `wiki-app` gets 1 GiB now
  (`stacks/wiki/compose.yaml`).
- **The read-only audit of `leviathan` (2026-11-13, re-checked 2026-11-25,
  and followed up from `phoenix` on 11-26 and 11-27).** AD is healthy:
  `dcdiag` is clean, replication shows no failures either way, the five GPOs
  and SYSVOL match `bahamut`, the agents run their pins, and all six ADR-0083
  weaknesses were off. Each finding is now closed or decided:
  - **Claude Code, Git and a repository checkout were on both DCs,** put
    there by the owner for the audit, with a Domain Admin console session
    running beside them. All three were removed from both DCs over SSH from
    `phoenix` on 11-26, and the console sessions were signed out.
    `LAB_ADMIN_PASSWORD` is not rotated, by the owner's decision.
  - **13 DNS root hints on each DC.** Cleared by the 11-26 run of
    `--tags forest,replica`, and kept cleared across a restart by #1769
    (the correction below names that run).
  - **One cumulative update behind:** not a finding under ADR-0137.
  - **Print Spooler running on both DCs:** disabled by ADR-0141's `spooler`
    switch, applied. The *File and Printer Sharing (Restrictive)* firewall
    group is enabled for different profiles on the two DCs, but the plain
    group is enabled on every profile on both, so that difference admits
    nothing extra. No change.
  - **`Panther\unattend.xml` survived on the four servers**, though
    `SetupComplete.cmd` deletes it. They were cloned on 2026-10-07 from a
    template built before #1103 added that delete, and the file held no
    password. #1778's `roles/base` removes it, as the entry below records.
  - **No certificate on either DC, so no LDAPS or PKINIT.** Deliberate
    under ADR-0145, as its entry below records.
  - **`dsHeuristics` unset:** kept as shipped by ADR-0141. **Runbook §10's
    WinRM row** was already corrected on `main`.
  - **Not checked:** the Wazuh and Velociraptor server side on `odin`. Both
    DCs' agents report connected sessions to it.
- **Weekly audit, scripts and systemd: 14 scripts and one timer were
  undocumented.** `scripts/README.md` had no row for `scan-images.sh`,
  `cve_report.py`, `wiki_watch.py`, `test_loki_rules.py`,
  `loki_scratch_config.py`, `check_ingest_bind.py`, `check_ingest_ca.sh`,
  `prune_superseded_images.py`, `ensure-textfile-dir.sh`,
  `render-trust-bundles.sh`, `install-host-units.sh`, `collect-port-state.py`,
  `import-cloud-template.sh` or `requirements-lint.txt`, and
  `systemd/README.md` none for `homelab-range-state`. Each has a row now. Every
  other unit's schedule matches its `OnCalendar`.
- **Lab domain: ADR-0145 records that the domain runs no AD CS, and
  `verify.yml` holds it to that.** The `leviathan` audit found no
  certificate on either DC: `LocalMachine\My` is empty, `636` and `3269`
  listen with nothing behind them, and KDC 19/29, CertEnroll 86 and Directory
  Service 1220 are logged at boot. The repository never said whether this was
  meant. It is now deliberate. An enterprise CA would bring the ESC paths
  outside ADR-0083's switch model, and would complete the coercion relay path
  that ADR-0141 says does not exist. The events are expected noise. Both DCs
  read the same on 2026-11-27: no enrollment service, no AIA CA and an empty
  `NTAuthCertificates`. An AD CS exercise is a later ADR, as switches.
- **Docs: `ansible/README.md` now lists `endpoint_admin`.** The weekly audit
  (2026-48, focus: ansible) found the role, its tag and
  `LAB_ENDPOINT_ADMIN_PASSWORD` in the playbook and the runbook's tag table
  but not in the README's roles, tags or secrets list. Added all three. No
  code changed.
- **Weekly docs audit 2026-48, focus 2: two rule counts corrected.**
  `docs/observability.md`'s unit-test coverage paragraph said "all eight in
  `deploy.test.yaml`" and "all sixty-one in `host.rules.yaml`"; the rule files
  hold ten and sixty-seven. It now says ten and sixty-seven. The 187-of-187
  total was already right.
- **Lab domain: #1770 and #1778 applied to every guest but `siren`.**
  `lab-domain.yml --limit 'lab_domain:!siren' --tags base,sysmon,soc,exporter`
  ran from `phoenix` after a `--check --diff` run that predicted the same ten
  changes. `roles/base` removed `Panther\unattend.xml` on `bahamut`,
  `leviathan`, `titan` and `ramuh`. `carbuncle` had none. On `carbuncle`,
  #1770's roles removed the Sysmon zip and its unpacked folder and the Wazuh,
  Velociraptor and exporter MSIs, and cut the textfile directory to SYSTEM and
  Administrators. The other four already had #1770, and nothing reinstalled.
  `verify.yml` then held on all five: `bahamut` 69 checks, `leviathan` 36,
  `titan` 30, `carbuncle` 28, `ramuh` 26. `siren` (`.55`) answered no route to
  host and was not run or checked. It still needs both, at its next run.
- **Correction to the 2026-11-26 entry "the DCs' root hints came back after
  every DNS restart".** That entry says what cleared both DCs' in-memory hints
  between two reads that morning is not known. It was the
  `lab-domain.yml --limit dcs --tags forest,replica` run from `phoenix` at
  about 06:03 UTC, during the `leviathan` audit, which removed all 13 on each
  DC. The hints were back that morning because both DCs rebooted on
  2026-11-24 and reloaded them from `cache.dns`.
- **Glance: its memory ceiling rises from 96m to 256m.** The deploy of
  [#1779](https://github.com/Gerrrt/HomeLab/pull/1779) added Listen, which
  parses whole podcast feeds. The OOM killer stopped `sensitive-glance` at
  96 MiB on its first load, and Docker restarted it in a loop, so
  `start.matrix.elysium` was down until this change was deployed. An
  unlimited copy on trinity, with every page loaded at once from cold, peaked
  at 157 MiB and settled at 85 MiB.
- **Lab domain: Domain Admins keep network logon on members, for now.**
  [ADR-0142](adr/0142-keep-domain-admins-network-logon-on-members-until-the-titan-exercises.md)
  takes the decision ADR-0140 left open. Read on `titan`: its only local
  administrators are `AD\Domain Admins` and its own `Administrator`, and SMB
  signing is still not required, so it is still the relay target. A deny now
  would leave the three exercises that land on `titan` (#1478, #1480 and the
  NTLM relay, #1781, opened today) nothing to land as. The GPO is unchanged.
  The question is revisited when those three are recorded, and a deny then
  needs a Tier 1 group that administers `Servers` first.
- **`titan` read after its audit, 2026-11-27.** The audit's finding 1 is
  closed on the box: the console and RDP denies name Tier 0, Domain and
  Enterprise Admins, nobody is logged on, Git and Claude Code are gone, and the
  only profiles are the local `administrator` and `Public`. The installers
  #1770 removes are gone and the textfile directory is SYSTEM and Administrators
  only. Still as the audit found, by decision: no update since 2026-01-14
  (ADR-0137), and C: at 59 GB of 80 until the rebuild, which the evaluation
  licence requires before about 2027-04-05.
- **Lab domain: `roles/base` now removes `Panther\unattend.xml`, and
  `verify.yml` holds every guest to having none.** This corrects the
  2026-10-09 #1099 entry, which says `SetupComplete.cmd` deletes the file. It
  does, but only on clones of a template built after #1103. The leviathan audit
  (2026-11-13 to 2026-11-26, read-only) found the file on `bahamut`,
  `leviathan`, `titan` and `ramuh`, dated 2026-10-07, with no `PlainText=true`
  element in it. All four carry a `SetupComplete.cmd` byte-identical to
  `be31da31`, the version from the morning of 2026-10-07. It has no Panther
  delete and no scrubfail guard. #1103 added both on 2026-10-09, and 912 has
  not been rebuilt since, so the scrub never ran on them. `roles/base` had kept
  the file on purpose ("Setup scrubbed its password"), so the repository said
  both. It now removes the file, as `SetupComplete.cmd` does. The endpoints
  (`.54`, `.55`) were not reachable to check. Not yet applied: the next
  `--tags base` run removes it, and until then `verify.yml` fails `no
  unattend.xml in Panther` on each guest that has it.

- **The lab's four large services have memory limits, and the lab guest's
  Docker cannot see its containers.** Sizing them from
  `container_memory_rss`, as #114 did for the estate, found that
  `alexander` has never exported per-container series. It runs Docker 29 on
  the containerd image store, which cAdvisor cannot read, the same trap
  `trinity` hit on 2026-09-28. The limits were therefore sized from each
  service's own `process_resident_memory_bytes` over 2026-11-10 to 11-25,
  checked against the cgroup's anonymous and mapped memory, and with
  Grafana's fourteen plugin processes counted from the cgroup: Prometheus
  1024M, Loki 768M, Grafana 1536M, Alloy 768M, each with no swap.
  `build-the-lab-guest.md` §3 gains the `daemon.json` step it was missing,
  and the switch-over for a guest already running the containerd store.
  `alexander` has not been switched yet.

## 2026-11-26

- **A nightly backup of the lab domain restores and boots, and `smaug`'s
  snapshots of `erebor/pbs` are as `build-the-backup-guest.md` §3 sets
  them.** These are the two backup checks the `golem` audit left open. Its
  entry below records no test restore since 2026-10-03.
  - **The restore.** The operator ran `build-the-backup-guest.md` §9 on
    `Saruman`, against a real nightly rather than a fresh test backup. It
    used `bahamut` (150), the domain's PDC, from that night's 21:00 PST run,
    `vm/150/2026-11-26T05:00:07Z`. This snapshot was not yet verified, since
    PBS verifies on Sundays. `qmrestore … 979 --storage large_data --unique 1`
    decrypted with the key fingerprint `golem.enc` holds and wrote all three
    images: EFI, the 60 GiB system disk and the TPM state. The system disk
    took 218 s at 281 MB/s, 62% of it zeroes, and the whole restore 4 min
    56 s. Before boot the copy was renamed, had `onboot 0`, and had its NIC
    set `link_down=1`. That copy of a domain controller never reached the
    network. It booted, and within a few minutes the guest agent answered
    over virtio-serial with *Windows Server 2025 Standard Evaluation*. Then
    `qm destroy 979 --purge` removed it and its three volumes. There was no
    test snapshot to delete on `golem`, because the nightly stays as §8
    keeps it.
  - **`smaug`, read-only, at the console.** `zfs get atime erebor/pbs` is
    `on`. The periodic snapshot task for `erebor/pbs` is enabled and not
    recursive. It runs daily at 00:00, keeps 2 weeks (the 14 days §3
    asks for), and names snapshots `auto-%Y-%m-%d_%H-%M`. Its last run,
    2026-11-26 00:00 PST, is `FINISHED` and made
    `erebor/pbs@auto-2026-11-26_00-00`. Seen from `golem`'s side, the
    mount's `.zfs/snapshot` held exactly fourteen, `auto-2026-11-13_00-00`
    to `auto-2026-11-26_00-00`, one a day with no gap.
  - **Seen in passing.** LVM warned during the restore that the thin
    volumes on `Saruman`'s `large_data` sum to under 2.00 TiB, against a
    volume group of under 894.22 GiB. The pool was 55.85% used, and
    autoextend is off. The restore's 64 GiB was temporary. Nothing was
    changed.
  - **The runbook.** §9 now gives the command that unlinks the copy's NIC
    before it boots, the guest-agent check that the copy booted, and how
    to run the same restore from a nightly.

- **`smaug`'s orphaned `media_jellyfin-config` volume is gone.** The re-check
  after the 2026-11-13 audit closed found that `build-the-nas.md` §6 still said
  its removal was not yet done. `docker volume ls` lists only the declared
  `media_jellyfin-cache`, so the line now records it as done. The day it was
  removed was not recorded.
- **`golem` runs the host firewall `build-the-backup-guest.md` §2 added
  on 2026-11-25.** This completes that entry, which said the ruleset was
  not yet applied, and closes the last finding of the audit of 2026-11-13.
  The ruleset was loaded live first, with the Debian default kept beside it.
  A fresh SSH login from the Mac worked under it. `Saruman` got `200` from
  `8007`, and the same request from `alexander` timed out. Only then was
  `nftables.service` enabled at boot. The NFS datastore stayed readable, and
  Alloy logged no error. `22` and `8007` are still the only ports on an
  address other than loopback.
- **`build-heimdall.md` §2 masks `packagekit.service`.** A re-check of
  `heimdall` after the 04:30 boot found Raspberry Pi OS's
  `10-gui-pkinst.rules`, there since the build, which lets any `sudo` member
  install or remove packages through PackageKit with no password, over SSH as
  well. That undid part of 2026-11-25's "sudo asks for the password". The
  same check found that the 06:04 unattended-upgrades run installed
  `browser-choice` 0.4, a new dependency of `rpd-applications` 1.39: a
  browser picker, harmless, but a reminder that the daily upgrades can add
  packages as well as update them. Masked on the Pi the same day.

- **`phoenix` runs ADR-0135.** `build-the-jumpbox.md` §6a, merged in
  [#1756](https://github.com/Gerrrt/HomeLab/pull/1756), was applied on
  `phoenix`. `10-phoenix.conf` gained `DisableForwarding yes`, and cloud-init's
  `50-cloud-init.conf` was removed. `sshd -t` passed and the reload kept the
  open Claude Code remote session. `sshd -T` reads `no` for password,
  keyboard-interactive and root login and for X11 forwarding, and
  `disableforwarding yes`. An `ssh -N -L` from a workstation logged in, and
  the forwarded connection was refused as administratively prohibited.
  `security.md` row 20 now says applied. Refs
  [#1496](https://github.com/Gerrrt/HomeLab/issues/1496).

- **Lab domain: the `bahamut` audit's last two findings.** The staging
  leftovers: `C:\ProgramData\lab` on every guest kept the Wazuh, Velociraptor
  and exporter MSIs, the Sysmon zip and its unpacked folder, all readable by
  `BUILTIN\Users`. The Velociraptor MSI carries its client config. `BUILTIN\Users`
  could also write into the exporter's textfile directory, so any local user
  could forge a gauge, the licence clock included. `roles/soc_agents`,
  `exporter` and `sysmon` now delete their installers once installed (installed
  is decided by product code or version, so nothing reinstalls). `roles/exporter`
  limits the textfile directory to SYSTEM and Administrators with inheritance
  cut, and `verify.yml` checks both. Applied and tested on `leviathan`: a second
  run changed nothing, `licence-clock` still rewrote its gauge as SYSTEM, and
  the exporter served it. The other five follow on the next run. The DFSR
  5014/5004 pair both DCs log nightly around 05:00 UTC is the snapshot backup
  freezing each guest in turn. `build-the-backup-guest.md` §8 now says so.
- **Lab domain: the `bahamut` audit's decisions applied to the live domain.**
  After #1765, #1769 and ADR-0136's GPO (#1757) merged, `lab-domain.yml
  --tags forest,gpos,unsigned_ldap,maq,spooler` ran on the DCs and members
  from `phoenix`. It set the machine account quota to 0, disabled Print Spooler
  on both DCs, applied the Tier 0 logon denial, and cleared `bahamut`'s root
  hints and `cache.dns`. `verify.yml` then held on all four: `bahamut` 66
  checks, `leviathan` 33, `titan` 27, `ramuh` 23. The endpoints were off and
  not checked.
- **Correction to the entry below, "what the `bahamut` audit found,
  decided (ADR-0140)".** That decision is
  [ADR-0141](adr/0141-switch-three-of-the-dcs-shipped-defaults-and-keep-dsheuristics.md).
  #1762 merged three minutes earlier with its own ADR-0140, so two ADRs held
  the number and `check_docs.py` failed on `main`; the one that landed second
  was renumbered. ADR-0140 is #1762's, on Domain Admins network logon.
- **Lab domain: the DCs' root hints came back after every DNS restart.**
  `verify.yml`'s "no root hints" check failed on both DCs during the `bahamut`
  audit. `roles/dns_forwarder` removed the hints from memory only, and the
  service reloads them from `cache.dns` at start. A restart on `leviathan` took
  it from 0 hints to 13; with `cache.dns` set aside it came back with 0. The
  role now leaves `cache.dns` holding one comment line (a missing file loads
  no hints too, but logs errors 1000, 1004 and 1501 at every start), and
  `verify.yml` checks the file. Tested on `leviathan`: applied, a second run
  changed nothing, and a restart kept 0 hints with resolution working.
  `bahamut` changes on the next run. What cleared both DCs' in-memory hints
  between two reads that morning is not known.
- **Lab domain: what the `bahamut` audit found, decided (ADR-0140).** The
  read-only audit of the PDC emulator (2026-11-13 to 2026-11-25, with
  `leviathan` read for the same points) found four things on the DCs that the
  repository contradicted or did not mention. Each is now decided in
  `ansible/` and asserted by `verify.yml`:
  - **LDAP signing was enforced on both DCs**, though ADR-0029 said it was
    removed. Directory Service event 2888 recorded rejected unsigned binds,
    last on 11-17. It is now the `unsigned_ldap` switch, absent by default,
    which leaves the box as it is.
  - **`ms-DS-MachineAccountQuota` was 10** and **Print Spooler ran on both
    DCs**, and neither was declared. They are now the `maq` and `spooler`
    switches. Their absent side is the hardened one, so the first plain run
    sets the quota to 0 and disables Spooler on both DCs.
  - **`dsHeuristics` is unset**, and events 3051 and 3054 fire at boot. It is
    kept as Server 2025 ships it, and `verify.yml` asserts that.
  - Not in this change: the pending 2026-11 updates. ADR-0137 already
    decided those (not patched in place). The audit's staging-leftovers and
    DFSR-noise findings follow separately. The tags have not yet been
    applied to the live domain.

- **The read-only audit of `ramuh` (2026-11-13, re-checked 2026-11-25, and
  checked from `phoenix` today) changes nothing on the guest.** It shares
  most of what the `titan` audit found. ADR-0136, ADR-0137 and the disk and
  `5985` fixes in the entry for that audit cover `ramuh` too.
  - **What matches:** `verify.yml` passes on `ramuh` (23 checks). All six
    ADR-0083 weaknesses are absent. Wazuh, Velociraptor, Sysmon's config hash
    and `windows_exporter` match their pins. `sshd` takes `phoenix`'s key
    alone. A connect scan of every TCP port found only `22` open from
    `phoenix` and only `9182` from `alexander`, which is what the firewall
    admits. Prometheus reads `up` 1 for `ramuh`, and so does
    `homelab_wazuh_agent_active`.
  - **Corrected here:**
    - `architecture.md` and `network.md` said the four servers were built by
      hand on 2026-09-24 and 25. All four were installed on 2026-10-07, when
      the six were rebuilt from the templates for #448.
    - `group_vars/all.yaml` and `build-the-lab-domain.md` said Ansible logs on
      to a member as `AD\Administrator`. `ramuh`'s Security log shows
      `RAMUH\Administrator` for each of `phoenix`'s logons, so a member
      resolves the name to its own local account. ADR-0136 keeps network logon
      for Domain Admins for `phoenix`'s sake, and on members that reason does
      not hold. The runbook now says so and leaves the decision open.
    - `LabWindowsEvaluationExpiring` said "Rearm it". All four servers have
      no rearm left (the entry of 2026-10-08), so the alert now says to
      rebuild from a fresh template.
  - **Open, each a decision for the repository:**
    - ADR-0029, `architecture.md` and runbook §5 promise an SPN "on a real
      service". `roles/weakness_kerberoast` creates the account and SPN only,
      and nothing installs a service.
    - The Print Spooler runs on `ramuh`, the host the `ucd` tag gives
      unconstrained delegation. The repository never mentions it.
    - There is no LAPS. `roles/base` sets every guest's local Administrator to
      the same `LAB_ADMIN_PASSWORD`, so one cracked hash opens all six.
      The password dates on 2026-10-07 belong to one run.
  - **Found in passing, not `ramuh`'s:** `verify.yml` fails "no root hints" on
    both DCs. `bahamut` also fails ADR-0136's Domain Admins deny, as expected
    until the next `--tags gpos` run.
  - `ramuh`'s nightly VSS flush timeouts (2026-11-07 and 08) have not
    recurred. `sshd` crashed once on 2026-11-08 and has not since.
- **Correction to the 2026-11-25 entry on the read-only audit of `titan`.**
  That entry says ADR-0136 leaves Domain Admins network logon on members
  because network logon "is how Ansible reaches the guests". It isn't. On a
  member, Ansible's `Administrator` is the member's own local account:
  `whoami` over `phoenix`'s SSH path printed `titan\administrator` today. Only
  on the DCs is it the domain's. The `ramuh` entry above found the same from
  `ramuh`'s Security log. ADR-0140 records the corrected reason and
  leaves the rights as they are. Nothing in the pipeline needs Domain Admins to
  log on to a member over the network, so whether to deny it is a decision
  still to take. The cost is that it would also refuse a relayed Domain Admin
  on `titan`.
- **`titan` read on 2026-11-26, after the audit.** The audit's session and
  tooling are gone: no Git, no Claude Code, no `Administrator.AD` profile, no
  saved credentials. The guest rebooted at 22:52 UTC on 2026-11-25. The
  rights it applies still name only `Tier 0 Admins`, because ADR-0136 has not
  been applied with `--tags gpos`. C: is still 59 GB of 80, as expected until
  the rebuild. WinRM is disabled, no VSS errors have been logged since
  2026-11-14, all six agent services are running, and 131 days of the
  evaluation licence are left.

## 2026-11-25

- **`build-heimdall.md` §2 masks `systemd-rfkill`.** The reboot that
  confirmed the entry "`heimdall` runs the hardening `build-heimdall.md` §2
  added today", at 15:53, was the first boot with Bluetooth off.
  `systemd-rfkill.service` hung for its full 90 seconds on it and failed, and
  `DisplayUnitFailed` fired. It had finished normally on the three boots
  before. Run again by hand at 16:15, it found only the Wi-Fi switch and
  exited at once, so the cause is not known. Nothing on the Pi switches a
  radio, so §2 now masks the service and its socket, with the undo in §9.
  Applied on `heimdall` the same day.

- **`smaug`: TrueNAS Connect off, the media stack redeployed, and `eno1`
  static.** This completes three of the five items the entry "`smaug`:
  three decided changes applied" left to the operator.
  - **§6.12** (ADR-0133): the paging path was proved first and the
    `Watchdog` had reached the phone. `tn_connect.config` reads
    `False DISABLED`, the `truenas_connect` certificate is gone, and `smaug`
    is off the vendor's portal.
  - **The redeploy.** `smaug-fetch.sh` from `6445c6d3` installed the
    compose file, `.env` and all six root-run scripts, every sha256
    matching. Five had drifted: the compose file, `.env` (which lacked the
    six `MAKEMKV_*` keys; every value it had matched), `mark-clean-shutdown.sh`,
    and, since the audit, `collect-smart-state.sh` and
    `collect-cert-expiry.sh`. The block was first run as `gerrrt`, which left
    the files owned by it; they were given back to `root:root` before the
    `up`. Jellyfin now runs `12.4.0` (was 12.2) and Audiobookshelf `2.38.0`
    (was 2.36.1); Navidrome and node-exporter were current. All four answer
    their health endpoints. `@pre-jellyfin-12.2` and the superseded images
    stay until the upgrade has run a day.
  - **`eno1` is static** (`build-the-nas.md` §0.3), with Nameserver 1 set to
    `10.0.40.1`, which DHCP had been supplying. §0.3 now says to set it
    first.
  - Still the operator's: the `gerrrt` account and the leftover images and
    snapshot.

- **`smaug`: three decided changes applied, from a session on the box.**
  The rest of what the 2026-11-13 audit found is still the operator's: §6.12
  (TrueNAS Connect), eno1's static address, the media redeploy, the
  `gerrrt` account and the leftover images.
  - **`bilbo` is read-only** on the `media` share (ADR-0134,
    `build-the-nas.md` *Make `bilbo` read-only*). `builtin_users` Modify was
    replaced by `samwise` Modify, recursively. From Hicks, `bilbo` read and
    was refused a write, `samwise` wrote and deleted, and Jellyfin played on
    a television.
  - **§6.13**: the UI is allowlisted to `10.0.50.0/24` with an HTTPS
    redirect; NetBIOS, mDNS and WS-Discovery are off; usage collection and
    Docker's image-update check are off. No television used SMB.
  - **`erebor/pbs` has its 4 TiB quota.** `golem`'s `df` showed `3.7T`, not
    the `4.0T` `build-the-backup-guest.md` §3 promised: NFS reports the quota
    less the dataset's 311 GiB of snapshots. The runbook now says so.
  - **`erebor/apps@auto-2026-09-19_23-00` is deleted**: 1.2 MiB, no holds,
    left by the 23:00 schedule the task no longer runs.

- **The read-only audit of `titan` (2026-11-13, re-checked today) leaves
  four changes in the repository, and none yet on the guests.** What it found
  matching: the shares and their ACLs, the decoy, inbound SMB signing off, the
  agents, Sysmon's config hash, the exporter, `phoenix`'s key alone in
  `sshd`, and all six ADR-0083 weaknesses absent. What it found wrong, and
  where each goes:
  - **`AD\Administrator` could log on to a member's console**, because *Deny
    Tier 0 Logon on Members* named only `Tier 0 Admins`. ADR-0136 adds Domain
    and Enterprise Admins to the interactive and RDP denies and leaves
    network logon, which is how Ansible reaches the guests. `roles/gpos` and
    `verify.yml` carry it. It takes effect at the next
    `--tags gpos` run from `phoenix`.
  - **No Windows patch since the template's baseline (2026-01-14), and five
    pending.** ADR-0137 makes that the design: the six are refreshed by
    rebuild before each licence expiry, not patched in place.
  - **C: is 59 GB on `titan`'s 80 GB disk**, because Setup put the recovery
    partition after it. The template now creates it before C:, and
    `roles/base` grows C: into the disk. Neither touches a live guest's
    partitions, so `titan` and `ramuh` change at their next rebuild.
  - **`build-the-lab-domain.md` §10 still listed `5985` on the four servers.**
    `SetupComplete.cmd` disables WinRM on every clone, and `titan` has no
    listener. The section now says so.

  The nightly VSS freeze failures seen at about 05:05 between 2026-11-07 and
  2026-11-14 have not recurred. Their cause is not established.

- **`build-the-backup-guest.md` §2 gains a host firewall for `golem`.**
  The audit of 2026-11-13 left the choice open, and the entry below lists it
  as the last thing not done. `golem` can delete every backup the lab has,
  and its `sshd` and PBS's UI answered all of VLAN 30. In the fourteen days
  before, only `Saruman` (`10.0.30.20`) and Hicks addresses reached `8007`
  or logged in on `22`, apart from `Saruman`'s old address, last seen on
  2026-11-07. The `nftables` ruleset admits `22` and `8007` from those two,
  and replies to what `golem` starts itself, which covers the NFS mount and
  Alloy's push. It is loaded live first, and enabled at boot only after a new
  SSH login from the Mac and `Saruman`'s request to `8007` both work.
  §11 gains a row for a source left out of the set. `security.md`'s `golem`
  row says the firewall is written and not yet applied.
- **`heimdall` runs the hardening `build-heimdall.md` §2 added today.** This
  completes the entry "`build-heimdall.md` closes what a second audit of
  `heimdall` could still raise", which said the steps were not yet applied.
  The operator gave the password at the Pi; the steps ran from the Mac.
  - **Purged:** Firefox and VLC, 41 packages with their dependencies.
  - **Consoles:** the `tty1` autologin drop-in is gone and `tty1` shows a
    login prompt; `serial-getty@ttyAMA10` is masked. The only sessions left
    are lightdm's on `seat0` and SSH.
  - **Firewall:** the §2 ruleset was loaded live first. A new SSH login
    (without a shared connection) and the scrape from `prometheus` both
    worked under it, 1639 `node_` series and `up` 1, before
    `nftables.service` was enabled at boot. Only 22 and 9100 listen.
  - **Radio:** `dtoverlay=disable-bt` is in `config.txt`. It takes effect
    at the next boot, the nightly one at 04:30.

  No unit was failed afterwards, and Chromium kept running throughout.

- **`golem`'s §2 is whole, and the first nightly on the new release
  backed up clean.** This closes most of the *not done* list in the entry
  below.
  - **Second factor.** `root@pam` has a TOTP entry, enrolled by the operator
    in the web UI.
  - **Alloy.** The operator redeployed it from the Mac by
    `deploy-agent.sh --runtime native --monitoring-host 10.0.30.40`, and its
    arrival check passed. `CUSTOM_ARGS` now carries `--disable-reporting`,
    and the agent logged no error and no usage report in the half hour after.
  - **`zfs-zed`.** It is disabled and stopped. `zpool list` said *no pools
    available* first. §2 now does the same, so a rebuild repeats it.
  - **The nightly.** The 21:00 PST job backed up all eight guests, 150–155,
    160 and 162. Each task ended OK, in 2 to 11 minutes, much as on earlier
    nights. The collector, run afterwards, counted 0 unencrypted snapshots,
    and its newest snapshot was `garuda`'s from that run.
  - **Still open.** There is no host-firewall decision for `golem`, and no
    test restore recorded since 2026-10-03.
- **`build-the-backup-guest.md` §2 is applied on `golem`, except the second
  factor, and its pending updates are installed.** It closes most of what the
  audit of 2026-11-13 found on the box. Until today that audit had changed the
  runbook and nothing on `golem`.
  - **`sshd`.** `/etc/ssh/sshd_config.d/10-golem.conf`, as §2 writes it.
    Every login in the fourteen days before used a key, except two password
    logins from `desktop-02` on 2026-11-13, a minute before its key was copied
    in, so every host that logs in had a key first. `sshd -T` reads
    `without-password`, `no`, `no`, and a password login is refused with
    `Permission denied (publickey)`.
  - **`rpcbind`.** `rpcbind.socket`, `rpcbind.service` and
    `nfs-blkmap.service` are disabled and stopped. Nothing listens on `111`.
    `22` and `8007` are the only ports on an address other than loopback.
  - **Updates.** `apt full-upgrade` installed the 60 pending updates, 20 of
    them from `trixie-security`, and the new kernel they pulled in. PBS moved
    up a point release. No configuration file was replaced, and the drop-in
    and the disabled units survived the upgrade.
  - **Reboot.** `golem` rebooted onto the new kernel with no PBS task running,
    two hours before the nightly job. Afterwards there were no failed units.
    The datastore was mounted and readable, and `sshd` and `111` read as
    above. The collector, run by hand, reported verify, prune and garbage
    collection OK and no unencrypted snapshot. Alloy had logged no error.
  - **Not done.**
    - `root@pam` has no second factor, so the UI on `8007` still takes its
      password alone. Enrolling TOTP needs the operator's authenticator.
    - `golem`'s Alloy is older than `main`. Its config dates from 2026-11-12
      and lacks `--disable-reporting`, and it logged five failed usage
      reports in the 24 hours before. The redeploy is from the Mac, by
      `deploy-merged-changes.md`.
    - `zfs-zed` still runs, with no pool to watch.
    - No host firewall, and nothing decides either way for `golem`, as
      ADR-0128 does for `prometheus`.
    - The first nightly backup on the new release had not run when this was
      written.
  - **Corrects the 2026-11-15 entry on `alexander`'s `sshd`.** It says the
    same weakness was "closed on `golem` by the audit of 2026-11-13". The
    audit closed it in the runbook only. On the box it stayed open until this
    entry.
- **`build-heimdall.md` closes what a second audit of `heimdall` could
  still raise.** A full re-check on 2026-11-24 at 21:25 found every
  finding of the first audit still fixed, and five hardening gaps nobody
  had raised. None is reachable from the network today. §2 now:
  - **Adds a host firewall.** `nftables` was installed with an empty
    ruleset, so only the absence of other listeners kept the Pi at 22 and
    9100. The ruleset drops everything but SSH, the scrape from
    `10.0.99.20` alone, ICMP and DHCP replies. It is loaded live first, and
    enabled at boot only after a new SSH login and the scrape both work.
  - **Ends the `tty1` shell.** The Imager's desktop autologin also logged
    the user into a text shell on `tty1`. Since 2026-11-23 sudo asks for a
    password, so a keyboard gave the user and not root, but the kiosk only
    needs lightdm's autologin on `vt7`.
  - **Masks the serial console** on `ttyAMA10`, the debug UART, which
    nothing uses.
  - **Turns the radio off** with `dtoverlay=disable-bt`. Masking
    `bluetooth.service` had left `hci0` up.
  - **Purges Firefox and VLC.** On 2026-11-24, 16 of the Pi's 18 pending
    upgrades were VLC's. About 40 packages go with them.

  `security.md`'s paragraph on the Hicks pass now names the firewall. The
  steps need the operator's password at the Pi, so they are written here
  and not yet applied.

- **The operator's Windows PC trusts both roots.** Every lab site warned
  again after its warning had been accepted, because the PC trusted neither
  root. A click-through covers one leaf, and Caddy renews the tier's
  seven-day leaves about every five days. The estate's root and the tier's
  root are now in the current user's Windows store, checked by fingerprint
  first. Windows then verified `wall`, `homeassistant`, `start`, `immich`,
  `vaultwarden`, `lemmiwinks` and Grafana on `:3000` with no warning. The
  row is in `generate-certificates.md`'s trust table.

- **The `pre449weaknesses` snapshots on 150–153 are deleted.** This
  follows the entry below on `harden-saruman.md`, which left them unchanged
  for the operator to decide. Taken on 2026-10-07 as #449's baseline,
  disk-only, they were still there seven weeks later, where rolling back a
  domain controller would roll back the domain's update sequence numbers.
  On the operator's word, `qm delsnapshot` ran on each guest in turn with
  the guest running. No `pre449weaknesses` volume or config entry is left,
  all four guest agents answer, and `large_data` went from 62.7 % to 56.3 %
  used.

- **`harden-saruman.md` is applied on `Saruman`, except §2 and §5's
  reboot check.** It closes what the audit of 2026-11-13 found on the host.
  - **§1.** A drop-in, `/etc/ssh/sshd_config.d/10-keys-only.conf`, turns off
    password and keyboard-interactive logins and X11 forwarding, and keeps
    root to keys. Every SSH login since 2026-09-25 had used a key. `sshd -T`
    reads `without-password`, `no`, `no`, `no`. A password attempt is offered
    `publickey` only and refused, and a key login still works.
  - **§3.** `phoenix@pve!builder2` is removed. `pveproxy`'s access logs held
    no request from it, against 1,101 from `builder`. `pveum user token list`
    shows `builder` alone.
  - **§4.** `1password-cli`, `glow` and `gum` are purged, and the 1Password,
    charm and debug-symbol sources and their keyrings are gone.
    `debian.sources` names each suite once, from `deb.debian.org` and
    `security.debian.org`, with `contrib` kept. `apt-get update` warns of
    nothing. `sources.list.d` holds `ceph.sources`, `debian.sources`,
    `hpe-mcp.list` and `proxmox.sources`.
  - **§5.** `rpcbind.socket` and `rpcbind.service` are disabled, stopped and
    masked, so no other unit's dependency can start them. Nothing listens on
    `111`. The ISO store is still mounted over NFSv4.2 and `active`, and a
    fresh NFSv4 mount of the share with both masked succeeded. The reboot
    check is owed.
  - **§6.** The self-made CA, its leaf and chain, the `pveproxy-ssl.*`
    copies and `cluster.fw.new` are deleted from `/root`. None was in use:
    `8006` serves a different certificate, and `cluster.fw.new` matched the
    live file. `pre-421-s3/` stays until the operator decides.
    `proxmox-kernel-6.8.12-9-pve-signed` and six `rc` kernel packages are
    purged. `/boot` and GRUB hold 6.8.12-43, 7.0.14-28 and 7.0.14-30, the
    three `proxmox-boot-tool kernel list` selects.
  - **Not done.** §2, a second factor on `root@pam`, is the operator's.
    The `pre449weaknesses` snapshots and the fs-freeze timeouts on `titan`
    and `ramuh` are not part of the runbook and are unchanged.

- **Two agent collectors no longer qualify for every Ubuntu guest.**
  `install-agent-collectors.sh` installs a row on any host where its
  requirement exists. `thin-pool-state` required `lvs` and `range-state`
  required `nft`, and `alexander` has both, from the installer's LVM layout
  and from `nftables` coming in with `ubuntu-standard` and Docker's
  `iptables`. A full run there would have installed `Saruman`'s pool
  collector and `gandalf`'s range collector on a lab guest. Re-checking
  the audit of `alexander` found it. `thin-pool-state` now requires
  `pveversion`, and `range-state` requires
  `/usr/local/sbin/homelab-ragnarok-stop`, the helper it reads its deadline
  from. Both units' `ConditionPathExists` match. The installed units on
  `Saruman` and `gandalf` now differ from the committed ones, so `--check`
  reports them stale until `--only thin-pool-state` and `--only range-state`
  are re-run there.

- **`neo` is on RouterOS 7.24.7 long-term.** Upgraded from 7.24.6 at
  01:00 UTC under a one-hour silence on `component=~"internet|network"`,
  after a verified `make backup-switch`. The download staged in RAM and left
  flash at about 3 MiB free, so the space worry of 2026-11-13 did not bite;
  the first attempt broke off at 9 MiB and a retry finished. RouterOS came
  back after about four minutes, then the RouterBOARD firmware went to 7.24.7
  with a second reboot of about a minute and a half. Afterwards the services,
  users, `mgmt` list, input filter, IPv6 setting, device-mode features, SNMP
  and remote logging read as before; the only change was device-mode's
  `allowed-versions`, which the release notes said 7.24.7 updates. The SNMP
  scrape, `make snmp-verify`, Home Assistant's api-ssl session, `routeros`
  lines in Loki and a second `make backup-switch` all passed.

- **The lab no longer claims to watch Loki's readiness.** `stacks/lab/compose.yaml`
  and `prometheus.yaml` both said the `loki` scrape job observes readiness. It
  reads `/metrics`, which answers while `/ready` returns 503. The audit of
  `alexander` on 2026-11-13 found `/ready` at 503 for four days with ingest
  running, and a re-check on 2026-11-25 saw one 503 and then 45 of 45 at 200.
  Both comments now name what is watched: the process, through
  `InstanceDown`, and ingest, through `LokiIngestionStalled`.

- **A new technical second replaces `age19mkg76…` on the estate's files.**
  The medium holding that key's private half, and the CA key's offline copy,
  is misplaced, not known to be exposed, so nothing it opens is rotated.
  A new key, `age1egznz…`, was generated straight onto a fresh USB stick
  (the old installer stick, wiped). `secrets/observability.sops.yaml` and
  `secrets/tofu.sops.yaml` were re-keyed to the live key and the new one,
  and `make secrets-verify-backup` proved the new key opens them before
  `age19mkg76…` was taken off the catch-all rule. `remove-recipient.sh`
  refused because the key is on three rules, so that rule was edited by hand
  and both files re-keyed with `sops updatekeys`. `secrets/sensitive.sops.yaml`
  was re-keyed on trinity, whose key is the only other that opens it, in a
  temporary directory there, and the new key proved to open it.

- **The lab is off `age19mkg76…` too, so that key now opens nothing.**
  This follows the entry above on the new technical second. The sensitive
  tier went with it in #1744, re-keyed on trinity. `secrets/lab.sops.yaml`
  could be re-keyed only on alexander, which prometheus cannot reach, so it
  was re-keyed there in a temporary directory, carried over from the
  operator's Mac. The new key opens it, and `age19mkg76…` is in no rule
  and no secrets file.

## 2026-11-24

- **An audit of `Saruman`, read-only, found its management plane open to a
  password behind the firewall, an undeclared API token, and two snapshots
  that could roll back the domain.** It was read on the box on 2026-11-13,
  against this repository at `2276e75`.
  It is filed on 2026-11-24, when it merged. A read of the box that day
  found every item below as described, except ADR-0107.
  [`harden-saruman.md`](runbooks/harden-saruman.md) is new and holds the
  fixes, none of them applied yet.
  - **What matched.** 21 guests with the VMIDs and names in `network.md`
    and `tofu/`, and the `on-demand` tag on exactly the guests that should
    carry it. Templates 901 and 903–912 are present, and 902 is on `gandalf`.
    `golem-nightly` holds exactly the `backup`-tagged guests. Both firewall
    levels are on with `policy_in: DROP`, `local_network` is `10.0.30.20`,
    and `management` holds only that address. The Zeek mirror runs on 14 of
    14 ports. There is no Docker. No updates were pending, and the newest
    kernel was running. The array, the cache battery, ECC and the SSDs' SMART
    all read OK, and all 12 collectors were fresh. The fans, PSUs and
    temperatures were read through `shiva` the same day and are OK.
  - **What did not.**
    - [ADR-0107](adr/0107-subscribe-trinity-to-the-ups-and-bound-saruman-s-guest-stop.md)'s
      `Saruman` half was not applied. It was applied the same day, in its
      own change.
    - `sshd` took root's password and allowed X11 forwarding, and
      `root@pam` had no second factor on `8006`.
    - A second token, `phoenix@pve!builder2`, has no expiry and privilege
      separation off. Nothing in this repository names it, and its access
      logs show no request from 2026-10-12 on.
    - The `pre449weaknesses` snapshot from 2026-10-07 is still on 150–153.
      Rolling back a domain controller five weeks would roll back the
      domain's update sequence numbers.
    - The nightly backup's fs-freeze times out on `titan` (152) and `ramuh`
      (153). The 2026-11-07 run failed for `garuda` with a write timeout to
      `golem`.
    - The 1Password, charm and Proxmox debug-symbol apt sources are
      configured, and Debian is listed twice. An old self-made CA with its
      key, and copies of `pveproxy`'s certificate, sit in `/root`.
    - `rpcbind` listens on `111`. One spindle reads a reallocated sector of
      1, which only the iLO watches.
  - **Corrected here.** `security.md` said the firewall admits `8006` and
    `22` from Hicks. It admits `8007` too, as ADR-0014 decided and
    `network.md` says, and nothing listens there. The audit also listed the
    Ceph source and `ceph-common` and `ceph-fuse` as unneeded.
    `libpve-storage-perl` and `pve-qemu-kvm` depend on both, so they stay,
    and the runbook says so.
  - **Not decided here.** Deleting the snapshots and the freeze on the
    two Windows servers are left to the operator. Neither is a host setting.

- **The wall page's files are served with `Cache-Control: no-cache`.** The
  card-by-card review's changes, below, reached `trinity` at `c5374a15`,
  but `heimdall`'s kiosk kept running the old `wall.js` through a Chromium
  restart: it fetched neither the page nor the script, and asked for the
  removed `/api/q/rtt`, `/api/ha/office_light` and `/api/ha/dogs`, each a
  404. Caddy sent no caching header, so Chromium kept its copy on a
  freshness it guessed from the files' age. Deleting its `Cache_Data` and
  restarting it loaded the new page, which then asked only for routes that
  answer. Without the header, the page's six-hourly reload would not have
  brought in a change either.
- **`heimdall` runs October 2026's bootloader.** This completes the entry
  "`heimdall` runs the new §2 steps, and its bootloader is staged on the
  card, not written by `flashrom`". The operator rebooted it, and it was up
  again at 15:39:52. `rpi-eeprom-update` then read "up to date", CURRENT
  2026-10-30 where it had read 2025-06-13. `pieeprom.upd` and
  `recovery.bin` were gone from `/boot/firmware`, so the recovery boot
  wrote the chip and cleaned up after itself. The kiosk came back on the
  wall page at 1920 × 1080, Wi-Fi without the seed files, and only 22 and
  9100 listened. No unit had failed, `throttled=0x0` at 54.3 °C, and
  `prometheus` read `up` 1. The journal kept the previous boot, which ended
  cleanly at 15:39:27.

- **The wall page changes after the operator's card-by-card review**
  ([ADR-0119](adr/0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md),
  `stacks/sensitive/README.md`, *The wall page*). Not yet deployed or seen
  on the television when this was written.
  - **Tiles:** ten, five to a row. `gandalf` joins by CPU, as it has been
    always on since ADR-0125 and already reports to Prometheus, and the eero
    mesh is one tile, how many access points answer their ping. The lab's
    guests report to `alexander`'s Prometheus and stay off.
  - **Internet:** the big figures were the WAN port's traffic at that
    moment, which read like a speed test and was not one. They are now
    speedtest-tracker's last result and its age; the traffic is the line and
    sparkline beneath. The connect time to 1.1.1.1 and `/api/q/rtt` are gone,
    as the test's ping replaces them.
  - **Dogs:** the card is gone, and `wall_dogs.yaml` with it, its two
    buttons and two intervals included. It was not as useful as hoped.
  - **Home row:** the office lights and `binary_sensor.wall_office_lights`
    are gone. "House empty" shows while presence has marked it so, the
    thermostat shows what it is set to, and the Litter-Robot shows always.
  - **Status bar:** it names only a source that has fallen behind, and
    otherwise reads "all sources live".

- **`heimdall` runs the new §2 steps, and its bootloader is staged on the
  card, not written by `flashrom`.** This corrects the entry "A re-check of
  `heimdall` found its bootloader never updates, and nothing watching it",
  whose §2 said each boot writes the chip while the Pi runs. Applied at
  14:12 with the operator's password:
  - **Updates:** `52heimdall-unattended-upgrades` now also sets
    `Remove-Unused-Dependencies "true"`.
  - **Bootloader:** with the drop-in, `rpi-eeprom-update -a` found no
    `/dev/spidev10.0`, so it could not use `flashrom`. It copied
    `pieeprom.upd`, its signature and `recovery.bin` to `/boot/firmware`
    and logged "EEPROM updates pending". The next boot's `recovery.bin`
    writes the chip, so October 2026's bootloader runs from the next boot.
    A later release is staged at the first 04:30 boot after the package
    brings it, and written at the second. §2 now says so.
  - **Leftovers:** the first try at the purge hit `apt-daily`'s lock, taken
    by its timer the same minute. Re-run with a lock timeout, it purged
    `rpi-connect-lite` and autoremoved the five VNC libraries. Nothing is
    left in dpkg's `rc` state and nothing is autoremovable.
  - Afterwards only 22 and 9100 listened and no unit had failed.

- **A re-check of `heimdall` found its bootloader never updates, and nothing
  watching it.** It was read-only, from the Mac on Hicks, after the
  2026-11-23 audit's fixes. All twelve findings held on the Pi: only 22 and
  9100 listened, sudo asked for the password, the seed files were gone,
  Chromium ran under `lwrespawn`, and the journal kept four boots, each with
  its cause. Two things a new audit would still find:
  - **The bootloader stayed at June 2025.** The `rpi-eeprom` package went
    to 28.38 unattended at 06:09, carrying October 2026's bootloader.
    `rpi-eeprom-update.service` runs with `-s` at boot, and writes only when
    the chip is older than Raspberry Pi's floor for critical fixes. The 09:10
    boot logged "Skipping automatic bootloader upgrade". `build-heimdall.md`
    §2 said the nightly reboot made upgraded firmware run, which was true of
    the boot partition's firmware and not of the bootloader.
    `build-heimdall.md` §2 now drops the `-s` with a drop-in, so each boot
    writes the newest default release.
  - **No rule read what `heimdall` exports.** `InstanceDown` leaves it out
    by design, and the nightly `HostRebooted` is `info`, which is never sent.
    `apt_upgrades_pending`, `node_systemd_unit_state` and the SoC's
    temperature reached Prometheus and stopped there. Four warnings now read
    them, selected by `role="display"`: `DisplayUpdatesStalled`,
    `DisplayUnitFailed`, `DisplayHot` and `DisplayDown`. None pages. The
    `node.yaml` comment that the scrape was for the throttle state is
    corrected: `node_exporter` does not report it.
  - **What the VNC purge left.** Five libraries were autoremovable, and
    `rpi-connect-lite` was removed but not purged. §2 now purges it, runs
    `apt autoremove --purge`, and sets unattended-upgrades to remove unused
    dependencies from then on.
  - The new §2 steps need the operator's password at the Pi, so they are
    written here and not yet applied.

- **The hourly converge flaps `ScheduledJobFailed` when the deployment
  checkout is left on a branch, and `converge-the-host.md` now says so.**
  `prometheus`'s `robo` tree is both the host's deployment checkout and the
  tree branches are authored from, and `make converge` fast-forwards `main`
  only — so a converge that fires mid-branch refuses at the branch check,
  before any fetch, and its `ScheduledJobFailed` fires with it. Seen today: the
  tree sat on `gerrrt/hicks-pool-leases`, then `gerrrt/close-morpheus-audit`,
  across the 18:27 and 19:28 converges, which both exited 2.
  `ScheduledJobFailed` reads the last exit code, so it clears only on a
  *successful* converge — the tree on `main` and clean; the 20:27 run was the
  first to find it so, and cleared it. No branch configuration reached a
  service (the branch check precedes the fetch), though `revive_stopped` runs
  before that check, so a refused run can still restart a stopped stack
  service. *When it refuses* gains a subsection with the detail, and the
  `git worktree` that keeps the checkout on `main` and the timer quiet.

- **NUT on `morpheus` had no stall spell in the 18 h 20 min after the
  driver's retry change.** This updates the entry "The audit of `morpheus` of
  2026-11-13 is closed", which recorded 16 h 42 min. Read in Loki at 20:56
  UTC, counting from the change at 02:36 UTC. The one spell in that window,
  19:37:21 to 19:38:56, lasted 95 seconds and was the card restarting into
  firmware 3.6.1.2 (entry "`mjolnir`'s card runs 3.6.1.2"); the stalls the
  change answers lasted 2 to 8 seconds. Afterwards `upsc` read `OL` at 100 %
  charge and no NUT alert was firing. The stalls came from the card, and the
  new firmware had run about 1 h 15 min, so these hours do not say whether
  3.6.1.2 still stalls. The 14-second retry budget rides out every stall
  measured either way.

- **The audit of `morpheus` of 2026-11-13 is closed.** This completes the
  entry "`morpheus` audited, read-only, on 2026-11-13, and re-read on
  2026-11-23". A re-check on 2026-11-24 found every finding fixed on the box,
  recorded, or decided:
  - **Firewall and SSH.** `make check-firewall` passes 35 of 35. The admin UI
    and `sshd` time out from Winterfell on the WAN address, and `sshd` takes
    keys only ([#1503](https://github.com/Gerrrt/HomeLab/pull/1503)).
  - **Passes.** `network.md` gives the Hicks SSH pass into `smaug` its reason
    and names `gandalf`'s pass into Winterfell. `smaug` takes keys only for
    both its SSH users ([#1707](https://github.com/Gerrrt/HomeLab/pull/1707)).
  - **Hicks leases.** All three unnamed pool leases are identified, and
    `desktop-01` holds its `.20` reservation again
    ([#1716](https://github.com/Gerrrt/HomeLab/pull/1716)).
  - **NUT.** No *data stale* spell in Loki for 16 h 42 min after the driver's
    retry change at 02:36 UTC
    ([#1702](https://github.com/Gerrrt/HomeLab/pull/1702)), against 5 to 47 a
    day before it. The operator closed the audit before the full day the
    change's entry set as its bar. No alert stands in for it:
    `NutUpsDataStaleFrequent` warns only above 24 spells in a sliding hour,
    and the worst hour before the change had 12, so a return to the old rate
    would be silent. Counting `Data stale` lines in Loki is the check.
  - **The NVMe at U15** runs at 64 °C, below its warning threshold, and the
    operator found the tray's airflow fine.
  - **Restore.** The restore onto the spare stands on its rehearsal of
    2026-09-27 (`restore-the-firewall.md`).

  What remains is upkeep, not findings: pfSense's 37 pending base packages
  wait for the next release, and `SystemUpdateAvailable` says when.

- **Five warnings on `gandalf` were the estate's general host rules firing on the
  range host's resting state — the exclusions the estate already has were missing
  from the `#1651` monitoring onboarding.** `HypervisorGuestStopped` paged on the
  three targets and `ragnarok`, all stopped by design, and `SmartDriveBadSectors`
  on the range SSD's known 8 reallocated sectors. All four range guests are now
  tagged `on-demand` ([ADR-0079](adr/0079-tag-on-demand-guests-and-leave-them-out-of-the-stopped-guest-alert.md)),
  which `HypervisorGuestStopped` excludes — not `disposable`
  ([ADR-0071](adr/0071-run-disposable-investigations-on-a-guest-that-is-destroyed.md)),
  which the targets would outlive, since they are reverted and kept rather than
  destroyed. `ragnarok`'s tag is declared in `tofu/guests.tf` so an apply keeps
  it; the targets, not in `tofu/`, are tagged by hand. The SSD's 8 — stable since
  2026-11-13, overall assessment passing, ~90% endurance left — is recorded in
  `render-smart-baselines.sh`, so `SmartDriveBadSectors` accepts it and still
  pages if it grows. `build-the-playground.md`'s *Monitoring the host* now lists
  both as onboarding steps.
- **`heimdall` took its first Chromium upgrade unattended.** The first
  nightly reboot fired at 04:30. At 06:08, unattended-upgrades took Chromium
  from 156.0.8078.79 to 156.0.8078.108 from Raspberry Pi's archive, the
  origin `build-heimdall.md` §2 added the evening before. Nothing else was
  left pending. The kiosk's Chromium had started at 04:30, so it kept running
  the old code. This is the lag the 04:30 time accepts: an upgrade runs from
  the next night's reboot. The operator rebooted the Pi at 09:10 to start the
  new version early, and the kiosk came back on 156.0.8078.108 under
  `lwrespawn`, with `throttled=0x0` and nothing failed.
- **The three Hicks pool leases the `morpheus` audit could not name are
  named.** The operator identified them, and `morpheus`'s ARP table placed
  them on 2026-11-24. `.101` is `mobile-02`, whose row moves from `.109`, and
  `.100` is `laptop-02` on Wi-Fi under a private address. `.105` was
  `desktop-01` on its board's second Ethernet port, one MAC above the reserved
  one, so its `.20` reservation and static ARP entry did not apply. The
  operator re-pointed the reservation to that port, `morpheus`'s static entry
  for `.20` now names it, and the desktop moves there at its next renewal.
  `mobile-01`'s row, which claimed `.105`, now says pool. Refs #1503.

- **`heimdall` runs every step of `build-heimdall.md` and has rebooted onto
  them.** This completes the entry "An audit of `heimdall` found that its
  browser never updated by itself", which left the sudo file in place and the
  Pi not yet rebooted.
  - **sudo asks for the password.** The operator removed
    `/etc/sudoers.d/90-cloud-init-users` at the keyboard, and `sudo -k -n true`
    over SSH now answers `a password is required`.
  - **A reboot at 21:26 brought everything back.** Wi-Fi came up without
    the seed files, and Chromium came back on the wall page under
    `lwrespawn`, at 1080p. The journal kept the previous boot. Only 22 and
    9100 listened, nothing had failed, and `prometheus` read `up` 1. The
    first 04:30 reboot is on 2026-11-24.

- **Correction to the 2026-11-24 entry on `gandalf`'s §4 tooling removal: the
  deleted root SSH key was Proxmox's own node key, not a dedicated github credential, and
  removing it broke root self-SSH.** The key at `/root/.ssh/id_rsa` carried the
  comment `root@gandalf` and its public half was the node's own line in
  `/etc/pve/priv/authorized_keys`; the `github.com` in root's `known_hosts` was a
  trace of root having reached github over SSH, which is what the 2026-11-13 audit
  flagged. Deleting it left `ssh root@localhost` refused with `Permission denied
  (publickey)` — no day-to-day effect on this single, un-clustered node, but not
  Proxmox's intended state. It was restored on 2026-11-23, minutes later, with `pvecm updatecerts`,
  which regenerated a fresh RSA node key and re-merged `authorized_keys`; the
  stale orphaned `root@gandalf` entry and the github `known_hosts` line were then
  removed by hand, and `ssh root@localhost` succeeds again. The fresh key is not
  registered with github, so no credential on the host reaches the repository;
  revoking the old key on github, if it was ever added there as a deploy key, is
  off-host and the owner's. The `.claude` removal stands.

- **`mjolnir`'s outlet groups are polled, and the card's last settings are
  recorded.**
  - **Outlet groups.** The card's outlet-group status and config tables are
    now in `generator.yaml`. The control table, which switches the groups,
    is left out. Read on 2026-11-24, every group was on, had no load shedding
    of any kind, and had a 90-second turn-off delay and a 0-second turn-on
    delay. `UpsOutletGroupOff` pages when a group is off for five minutes.
    In practice that is only group 2. Turning off group 1 (the firewall and
    the core switch) or group 3 (the MokerLink) cuts the monitoring path
    first, and the external `Watchdog` heartbeat is what notices.
    `UpsOutletGroupLoadShedEnabled` and `UpsOutletGroupDelayChanged` warn
    when a setting moves. `UpsOutletGroupsUnread` warns when any group or
    column those rules read is missing. `hardware.md` no longer says the
    settings are unread.
  - **The card's users and SNMPv3 access.** The users are `apc`,
    `prometheus`, and the factory `device` and `readonly`. SNMPv3 is allowed
    from `prometheus` and `morpheus` only. The owner fixed the card's clock,
    and the 2026-11-13 SSH login from `prometheus` was the owner's.
  - **`Saruman`'s half of ADR-0107 checked on the box.** All four ordered
    guests have `down=90`. Each config file also shows a copy of the setting
    without `down=90`, which is a snapshot's saved settings. NUT is 2.8.1,
    with `SHUTDOWNEXIT no`, and `nut-monitor` is ordered before
    `pve-guests` and active.
  - Alert rules: 210 in all, 182 in Prometheus.
- **An audit of `heimdall` found that its browser never updated by itself.
  `build-heimdall.md` now trims it to a kiosk.** It was read-only, from the
  Mac on Hicks. The same evening every new step was applied to the Pi except
  removing the passwordless sudo file, which needs the operator's password at
  the keyboard. After that, only 22 and 9100 listened and `prometheus` still
  read `up` 1. The Pi had not yet rebooted onto the changes.
  - **Chromium was never upgraded unattended.** `unattended-upgrades`
    allowed Debian's origins only. Chromium, the kernel, the firmware and the
    EEPROM come from Raspberry Pi's archive, and its Chromium outranks
    Debian's by its epoch. Ten such upgrades were pending, among them Chromium
    156.0.8078.79 to .108 and a lightdm security fix. The installed Chromium
    came from the build's own `apt full-upgrade` on 2026-11-17. ADR-0119 and
    §2 had said the browser took updates unattended.
    §2 now adds Raspberry Pi's origin, and a reboot every night at 04:30, so
    that an upgraded Chromium and kernel actually run.
  - **The kiosk user had root without a password,** from the Imager's
    cloud-init sudoers file. That user is logged in on `tty1` and the desktop
    at all times. §1 now removes the file, and turns off sshd's X11 and TCP
    forwarding.
  - **The Imager's seed files were still on the boot partition,** readable by
    any local user: the password's hash and the Wi-Fi passphrase, a second
    copy beside NetworkManager's. §1 now turns cloud-init off and removes
    them.
  - **rpcbind listened on 111 and avahi on 5353,** with no host firewall, and
    Bluetooth was pairable. §2 now masks them and CUPS, and purges three
    unused remote-desktop packages.
  - **Eight reboots after the build day left no cause.** The journal was
    in memory only. `node_boot_time_seconds` shows them, from 2026-11-18 to
    2026-11-21. §2 now keeps the journal on the card, capped at 64 MB.
  - **The kiosk did not come back after a crash.** §7 now starts Chromium
    under `lwrespawn`.
  - **The purge ran on 2026-11-23.** This corrects the 2026-11-23 entry
    "`build-heimdall.md` installs the exporter without apt's
    recommendations", which said the purge was still to run. It ran at 19:49,
    and three libraries it left behind went at 19:59. §2's line now names
    them. `systemctl --failed` is empty.
  - **§0's Wi-Fi read used `iw`, which Raspberry Pi OS does not ship.** It
    now reads `/proc/net/wireless` and `nmcli`: −52 dBm on channel 36 at
    270 Mbit/s.
  - **What held:** key-only SSH with root login off, the kiosk line and
    flags, blanking off, the 1080p `kanshi` profile, only the tier's root in
    Chromium's store, 52 °C with `throttled=0x0`, and no card errors.

- **`gandalf` is now monitored ([#1651](https://github.com/Gerrrt/HomeLab/issues/1651),
  [ADR-0126](adr/0126-monitor-gandalf-now-that-it-stays-on.md)).** ADR-0125 keeps
  the range host on, so ADR-0017's reason for giving it no monitoring — off
  between sessions — is gone. `gandalf` now runs `Saruman`'s Grafana Alloy agent
  in metrics-only mode: node metrics and two host collectors push to `prometheus`
  over `morpheus`'s ingest proxy on one host-scoped bearer token, and no logs
  leave the range host (its journal can carry the attacker's segment, so
  `deploy-agent.sh --metrics-only` ships `config.alloy` without `logs.alloy`). The
  `pve-firewall-state` and new `range-state` collectors record the host firewall,
  the `vmbr1_host_in` ingress table, `vmbr0`/`sshd` forwarding, and the
  `homelab-ragnarok-stop.timer`'s state and deadline — the barriers
  `build-the-playground.md` §7's per-session read-back checked by hand.
  `range.rules.yaml` adds seven alerts over them. Built and deployed across
  #1676, #1679, #1682, #1685 and #1693; verified live on 2026-11-23 — 0 push
  failures and the `range_scope` tables enforcing with 0 out-of-scope packets.
  The §4 tooling removal on `gandalf` was applied the same day: the
  GitHub-capable root SSH key (`/root/.ssh/id_rsa`) and the `.claude` footprint
  were removed and verified gone, with nothing on the host or in the repo using
  or re-provisioning the key, so the host now matches §4's *Nothing else on
  `gandalf`*.

- **Two `mjolnir` settings are now read and watched.** The 2026-11-13 audit
  found nothing would notice either one changing.
  - **The pack's age.** `generator.yaml` now reads the card's *Last Battery
    Replacement* (`upsBasicBatteryLastReplaceDate`). That field holds a month
    and year, and the generator's regex splits it into `...Year` and
    `...Month`. `UpsBatteryPackAging` warns at three years, the bottom of
    APC's three-to-five-year rating for the APCRBC115. The pack fitted in
    August 2026 reaches that in August 2029.
  - **Input sensitivity.** `upsAdvConfigSensitivity` is read too, and
    `UpsInputSensitivityChanged` warns if it leaves medium for 30 minutes. A
    card reset would put it back to high without a word.
  - **A guard.** `UpsCardReadingMissing` warns when the card answers but
    either reading is absent. A date in a format the regex doesn't match
    would otherwise keep both rules quiet for ever.
  - Both OIDs were read off the card with `snmp-walk.sh` before the
    generator was changed. `snmp.yaml` gains the two GETs, and `ups.test.yaml`
    gives each rule a firing case and a quiet one. The alert rules now
    number 206: 178 in Prometheus and 28 in Loki.
- **`neo`'s configuration is now backed up nightly.** Until today it lived
  only on the switch, which a re-check after the switch audit found; a dead
  `neo` meant rebuilding it by hand from `network.md` and the wiki's port
  map. `make backup-switch` is `backup-firewall.sh` with
  `BACKUP_DEVICE=switch`: it logs in as a new user `backup` (group `read,ssh`,
  from `10.7.7.1` only, `prometheus`'s key) through morpheus, takes
  `/export`, encrypts it to the firewall export's recipients, verifies it and
  copies it to `oracle`, keeping thirty a side. `homelab-backup-switch.timer`
  runs it at 09:45. The export carries no password or key, and the restore in
  [`swap-the-switch.md`](runbooks/swap-the-switch.md) lists the four things
  to put back by hand. It is not carried on the offsite medium; a fire that
  takes `prometheus` and `oracle` takes the switch too, and its rebuild is
  documented.
- **`UpsOnBattery` now pages on a short transfer.** On 2026-11-21 the UPS
  ran on battery for 82 seconds, for distorted input, and nothing paged. The
  rule was `upsSecondsOnBattery > 0` for 30 seconds, which needs two scrapes in
  a row a minute apart. One scrape read 42 seconds, the alert went pending, and
  the next read 0. It is now `max_over_time(upsSecondsOnBattery[2m]) > 30`
  with no `for`, so any scrape that reads more than 30 seconds on battery
  pages. A transfer that ends inside 30 seconds still does not, like the
  1-second one on 2026-11-07. `ups.test.yaml` replays both.
  `shut-down-on-the-ups.md` puts the outside limit for the rule firing at about
  three and a quarter minutes. That is a scrape starting up to 90 seconds after
  the cut, up to 45 seconds for it to finish, and up to 60 seconds to the next
  evaluation. The page then goes out with no group wait. The runbook also
  separates a rule that never fired from a page that was never delivered.
- **`neo`'s device-mode now switches off the RouterOS features a switch
  never uses.** socks, fetch, pptp, l2tp, bandwidth-test, sniffer, ipsec,
  romon, proxy, hotspot, smb, email and zerotier are off; `scheduler` stays
  on for the log heartbeat. It was the last open finding of the switch
  audit. The first request timed out before the button press reached it and
  changed nothing; the second applied after one reboot. Home Assistant,
  SNMP and the log stream were back within two minutes.
  [`network.md`](network.md) lists it with the switch's other settings, and
  [`swap-the-switch.md`](runbooks/swap-the-switch.md) §1.3 now sets it on a
  new unit.
- **Correction to the 2026-11-23 entry on `mjolnir`'s eight silent days: the
  card's event log gives the cause, and it is the move into the 32U rack
  ([#919](https://github.com/Gerrrt/HomeLab/issues/919)).** That entry said
  the cause was not established and the log had not been read. The owner read
  it on 2026-11-24. The card's clock keeps UTC−7, and the times below are
  UTC.
  - **2026-10-30 01:34.** All three outlet groups were commanded off,
    sequenced, and the output was off at 01:36. No web or SSH user was
    logged in to the card. Everything on the UPS lost power with it, which
    is the silence Prometheus measured from about 01:40.
  - **2026-11-04 16:29.** The card cold-started, so the UPS had been
    unplugged. Its output came back on at 16:43.
  - **2026-11-05 to 2026-11-06.** The card had an IPv4 lease from 20:56 on
    2026-11-05 and lost it at 06:56 the next morning. It had a lease again
    from 20:41, and Prometheus read it from about 22:30.
  - **Still open.** NUT on `morpheus` logged *Driver not connected* until
    20:59 on 2026-11-07, about 22 hours after the card answered SNMP again.
    The card's log does not explain that gap.
- **Other card settings recorded in `hardware.md`.** The battery date is
  right: the card stores a month and year only. SSH stays on, input
  sensitivity is now medium, and group 1's load-shedding values are set so
  they cannot fire. Group 1's overload shed and every group's delays are
  still not read.
- **`build-heimdall.md` installs the exporter without apt's recommendations.**
  `openipmi.service` and `smartmontools.service` had been failed on `heimdall`
  since its first scrape on 2026-11-17, through the 2026-11-21 reboot.
  `prometheus-node-exporter` recommends the collectors package, which
  recommends `ipmitool` and `smartmontools`, and `ipmitool` recommends
  `openipmi`. The Pi has no management controller and its card reports no
  SMART data, so both fail at boot. Nothing alerted: `SystemdUnitFailed`
  reads Alloy's journals, and `heimdall` runs no Alloy. §2 now installs with
  `--no-install-recommends`, names the collectors package so the apt and
  reboot metrics stay, checks `systemctl --failed`, and gives the purge for a
  Pi built the old way. That purge is still to run on `heimdall`, from the
  Mac, since `prometheus` reaches it only on 9100.
- **`successor-handover.md` and `build-the-tier-ca.md` name the alerts on
  the sensitive tier's certificates.** Both still said nothing paged on them
  until #426 landed, and the handover said a dead step-ca would be found by a
  browser a week late. #718 added `TlsAcmeRenewalStalled` (36 hours,
  critical) and #426 the warning, `TlsAcmeRenewalLate` (48 hours), for every
  `renewal: acme` target. The handover's outage budget is corrected too:
  ADR-0037 gives two to seven days after step-ca stops answering, usually
  about five, not seven. Found re-checking the `prometheus` audit.

- **`network.md` declares two passes into other segments, `smaug` stops
  taking passwords, and the diagram catches up.** The audit of `morpheus` left the Hicks SSH pass into `smaug`
  (`desktop-02` → `10.0.40.30:22`) declared but unexplained. It stays: on
  2026-11-23 the operator recorded it as where `smaug` is administered from by
  hand. Review then found what that path is: since 2026-11-13 the
  administrator `gerrrt` had logged in through it **by password**, allowed
  twice over, on the user and in the SSH service's *Password Login Groups*,
  while `network.md` and `build-the-nas.md` said `smaug`'s SSH answered
  `frodo` alone, key-only. Both settings were cleared on 2026-11-24, and
  `smaug` now offers every user `publickey` alone. A re-check of the box on 2026-11-24 found `Allow metrics from gandalf`
  (`10.0.30.30 → 10.0.99.20:9090`, #1651) in force while `network.md` still
  called `Saruman` the one ImaginationLAN host with a path into Winterfell;
  it now names both. The network diagram's foot for VLAN 30 lists the
  gandalf pass, and the rack row no longer calls `gandalf` off (ADR-0125
  keeps it on). `build-the-playground.md` stops saying the range is not
  monitored.

- **`mjolnir`'s factory `device` and `readonly` accounts are disabled.** The
  owner read the card's user list. That settles the last account question
  the audit left open, and [`hardware.md`](hardware.md) now says so.

- **`mjolnir`'s card update moves to 3.6.1.2.** Schneider has taken the 2.5.x
  NMC3 packages off its site, and its support said that 3.6.1.2 installs with
  the free update utility, without the Secure NMC subscription its own notes
  ask for, and directly over 2.0.0.6. The package downloaded today is signed
  by Schneider Electric USA; Schneider publishes no checksum for it. Part A of
  [`update-the-ups-firmware.md`](runbooks/update-the-ups-firmware.md) now
  installs it and checks the signature, and `hardware.md` follows. Nothing
  has been installed yet. Refs #1698.

- **The console cable for `neo` is on hand.** The operator already had the
  USB-to-RJ45 serial cable the roadmap listed as still to buy since
  2026-10-16, so its row leaves *Everything still to buy* and it is listed
  under `hardware.md`'s accessories. The README's count of outstanding
  purchases goes from 11 to 10.

- **`mjolnir`'s card runs 3.6.1.2.** Installed by Part A of
  [`update-the-ups-firmware.md`](runbooks/update-the-ups-firmware.md) at
  about 19:38 UTC: AOS and the Smart-UPS application went from 2.0.0.6 and
  2.0.0.5 to 3.6.1.2, by a plain `scp` with no Secure NMC subscription. The
  package also carried boot monitor 2.1.0.3; the installed boot monitor
  wasn't read. The card was back on SNMPv3 within two minutes. Afterwards
  Prometheus read the low-battery duration at 16 minutes, sensitivity medium,
  all three outlet groups on with a 90-second off delay, and the battery date
  unchanged; the HTTPS probe passed, and NUT on `morpheus` read `OL` with all
  three clients logged in. The card kept its SSH host key and factory TLS
  certificate. Its SSH dropped CBC and the SHA-1 group exchange and gained
  AES-GCM, but still offers no curve25519, so `prometheus`'s SSH client needs
  the card's algorithms named; the runbook now says how. The UPS's own
  firmware, Part B, is still waiting for a planned outage. Refs #1698.

- **The two S+RJ10 modules for `neo` are ordered.** Two genuine MikroTik
  S+RJ10, Amazon item B07YJ38TPG, ordered on 2026-11-24 and due between 15
  and 27 December. A 10Gtek pair was considered and passed over: the variant
  offered runs at 10G only, which has no rate in common with the CODA56's
  2.5G port or `igc0`, and it is not the module
  [ADR-0131](adr/0131-carry-the-wan-through-neos-sfp-cages-at-2-5g.md)
  chose. Bought, so their row leaves *Everything still to buy* and the
  README's count goes from 10 to 9; delivery is tracked on
  [#1691](https://github.com/Gerrrt/HomeLab/issues/1691), and they join
  `hardware.md` when they are in hand.

- **`mjolnir`'s card runs boot monitor 2.1.0.3**, read by the owner on its
  *About → Network* page. That's the version the 3.6.1.2 package carried, so
  the entry above that left it unread is settled.
- **`gen-certs.sh --csr` signs a request made on another device.** The key
  stays on the device and no key is written here. The CA sets the subject
  and SANs whatever the request asked for, and refuses a request whose own
  signature doesn't verify. It's for the APC card, which can make a key and
  a request on its command line. `generate-certificates.md` has the card's
  steps, which end by switching its probe to `http_2xx_lab_ca`. The card
  still serves its factory certificate until those steps are run.

- **A CPU near its critical temperature now alerts.** `HostCpuHot`, a
  warning in `host.rules.yaml`, fires when a host's hottest coretemp core has
  held within 10 °C of that core's own critical point for ten minutes. Before
  it, nothing read `node_hwmon_temp_celsius`. The audit of `prometheus` of
  2026-11-13 watched the laptop peak at 92 °C against 105 (finding 10), and a
  failed fan would have shown only as `InstanceDown` after the shutdown. The
  margin is measured: over 29 days, no host held within 22 °C of critical for
  ten minutes, and prometheus's brief peaks came within 13. Other chips are left
  out, because smaug's DIMM sensors report a critical point of 0 °C.

- **`mjolnir`'s card serves a leaf from the estate CA, and its probe verifies
  it.** `mjolnir.matrix.elysium` with `10.0.99.10`, until 2029-02-26, signed
  from a request the card made, so its key never left it. The first attempt
  used the card's factory ECDSA P-256 key. The card imported that leaf, then
  dropped every TLS handshake for about 25 minutes, through one reboot, until
  it was given an RSA 2048 key and a leaf for that. SNMP, NUT and the shutdown
  path were unaffected, and the card and NUT alerts were silenced throughout.
  Its `scp` writes uploads to its root whatever path is named, which is what
  the first `E100` on import was. The `ups-ui` probe moves to
  `http_2xx_lab_ca`, and `generate-certificates.md` records the steps that
  worked. This was audit item 11.
- **A re-check of `mjolnir` found three stale documents.** The UPS dashboard's
  text panel said runtime still sat on the fabricated `63`, but it moved
  between 29 and 45 minutes over the past week. It also said nothing watched
  the self-test schedule, but `UpsSelfTestScheduleOff`, `UpsSelfTestStale`
  and `UpsSelfTestFailed` do; the last test, on 2026-11-18, passed.
  `fit-the-ups-battery.md` still listed a screenshot and the shelf as to-do,
  and both were done in October. `schedule-maintenance.md` gains the card
  leaf's renewal date, 2029-02-26.

- **#1698 is split.** Its card half is done: 3.6.1.2, installed and verified
  today. The UPS's own firmware, 09.8 to 15.0, needs the output off, so it
  waits for a planned outage, and moves to
  [#1731](https://github.com/Gerrrt/HomeLab/issues/1731).
  `update-the-ups-firmware.md` and `hardware.md` point Part B there. That
  closes the `mjolnir` audit: every finding is fixed and verified, decided,
  or tracked in #1731.

- **The offsite copy moved to the spare drive
  ([ADR-0132](adr/0132-carry-the-offsite-copy-on-the-spare-drive.md)).** The
  5 TB WD drive labelled `HOUSEHOLD`, spare since ADR-0122, now carries the
  newest backup set of each kind in place of the second age recipient's
  medium. It holds no key, so the sets and a key that opens them are no
  longer on one medium. The first copy to it ran on 2026-11-24 and proved
  every set: observability `20261122T033021Z`, NAS `20261123T200914Z`, wiki
  `20261124T044752Z` and firewall `config-20261124T044012Z`. That reset
  `offsite-copy`, which was 62 days old.

## 2026-11-23

- **NUT's driver on `morpheus` retries for 14 seconds, not 6.** The *data
  stale* spells come from the UPS card, not the network. A 45-minute capture
  counted 93 stalls in which the card answered nothing for 2 to 8 seconds, about
  twice a minute; ICMP to it lost nothing. NUT's defaults give up at about 6
  seconds, so only the two stalls longer than that, 7.1 and 8.2 seconds, became
  spells, each logged the second its stall passed 6 seconds. At 18:36 local
  *Extra Arguments to driver* gained `snmp_timeout = 2` and `snmp_retries = 6`,
  about 14 seconds for each unanswered request. The first hour after had no
  spell while 10 of the exporter's scrapes waited out a stalled request, but 13 of the 49 hours
  before also had none, so a clean day is the bar. Why the card stalls is still
  open. `shut-down-on-the-ups.md` carries the two lines and the reasoning.

- **`update-the-ups-firmware.md` is written, for #1698.** Reading the release
  notes changed the plan for both updates. The card's current firmware, 3.6.1.2,
  installs only through Schneider's Windows SNS tool and with a paid Secure NMC
  subscription, so the runbook takes the card to the last free line, 2.5.x,
  by SCP from `prometheus`, with no outage. APC's table says the Smart-UPS X
  (ID 20) can't load firmware with its output on, so the UPS's move from 09.8
  to 15.0 shuts down everything `mjolnir` powers. The runbook keeps it for an
  outage already planned for something else, with the Mac cabled straight to
  the card, since `neo` is dark too.
- **The weekly digest check is green on its tool pins again.** It had been red since
  2026-10-19. The Velociraptor digest it also flagged already landed in #1662, the
  first bump Dependabot's grouped shared-config entry carried to `soc` and `scratch`
  together. Three tool pins moved:
  - `ansible.windows` 3.8.0 → 3.9.2. The changelog's one breaking change is to `dsc3`,
    and nothing here uses it, nor `win_dns_record`, `win_template` or `win_updates`,
    the other modules it changed.
  - The Alpine cloud image, 3.24.2-r2 → 3.24.4-r0.
  - The Gentoo cloud image, 20261004T164559Z → 20261122T164601Z. The old build had
    been pruned upstream, so the check could not even ask about it.

  Both images were re-pinned by the rule in `import-cloud-template.sh`: each was
  downloaded, its `.asc` verified against the key that script names, and its SHA-256
  taken from the verified file. Neither is proven where it runs yet: the import and
  Packer build on Saruman, and the playbooks against the Windows lab from phoenix,
  are the operator's.

- **Alertmanager has its own DNS fallback
  ([ADR-0130](adr/0130-give-alertmanager-its-own-dns-fallback.md)).** With
  AdGuard on `trinity` as `morpheus`'s only forwarder (ADR-0055), a `trinity`
  outage left the ntfy.sh copy of every urgent page, and the healthchecks.io
  heartbeat, unable to resolve. The only page was healthchecks.io calling
  Alertmanager dead. That happened on 2026-11-13, and the audit of
  `prometheus` recorded it as finding 4. Alertmanager's compose service now
  lists `10.0.99.1`, `1.1.1.1` and `9.9.9.9`. A scratch container measured
  that Docker's embedded resolver moves to the next server when `morpheus`
  answers `SERVFAIL`, and still takes the `matrix.elysium` overrides from
  `morpheus`. The house's DNS is unchanged.
- **The last of `morpheus`'s audit leftovers are tidied.** After a fresh
  `make backup-firewall`, in one config write:
  - Winterfell's catch-all now has a description, *Allow internet*, as most
    segments' catch-alls do.
  - The `LAN_DHCP` gateway is gone. The LAN's address is static, and nothing
    referred to that gateway or monitored it.
  - `Saruman`'s reservation no longer says it is "inside the DHCP pool":
    `10.0.30.20` is below ImaginationLAN's pool, `.100` to `.200`.
  - A DynDNS cache file from 2026-09-21 that matched no configured entry was
    deleted; the live one is untouched.

  `make check-firewall` still passed 35/35, and both gateway monitors kept
  running. Still open from the audit: the two Hicks devices nobody has
  identified (`.105` is back), the cause of NUT's brief stale spells, and the
  NVMe's temperature (64 °C).

- **The firewall no longer passes Hicks to `mjolnir`'s card on HTTP, and its
  firmware was found behind.** The last two items of the 2026-11-13 audit
  that needed no visit to the card. *Allow HTTP to Mjolnir*, a pass on Hicks
  to `10.0.99.10:80`, was deleted from `morpheus`: the card keeps 80 closed,
  and the rule had matched no packet since the firewall's last boot.
  *Allow HTTPS to Mjolnir* stays, and the segment-wide SSH pass still reaches
  the card's `22`, which the operator has yet to decide on. Eleven passes to
  Winterfell remain above the block. The firmware was read against APC's site:
  the card's AOS 2.0.0.6 against 3.6.1.2, and the UPS's 09.8 against 15.0;
  `hardware.md` records both. Updating them is left to the operator.

- **`neo`'s remaining audit findings, applied.** From the 2026-11-13 audit:
  the switch's own input filter and its `ssh`, `winbox` and `www-ssl`
  services, and the admin user's address, are narrowed from all of
  `10.0.99.0/24` to the switch LAN and desktop-02, with SNMP from
  `prometheus` and `api-ssl` from `trinity` as named rules of their own.
  `api-ssl` takes TLS 1.2 only, IPv6 is disabled on the switch, and the
  unused ports are disabled. Applied under a five-minute automatic revert,
  cancelled once SSH, the SNMP scrape and a fresh TLS 1.2 handshake from
  `trinity` were proven. device-mode, which needs a button press, is not done.

- **#922 closed: the 2000/250 plan stays, and the WAN moves off `em0`
  through `neo`'s SFP+ cages at 2.5G
  ([ADR-0131](adr/0131-carry-the-wan-through-neos-sfp-cages-at-2-5g.md)).**
  #922's own data, 2026-10-10 to 2026-11-09, said the 2.5G path bought no
  throughput and pointed to a downgrade. What changed the answer is
  2026-11-22's finding that `em0` itself is the WAN's fault. Every design
  that takes the WAN off `em0` ends it, and #922's sketch is one of them,
  with the CODA56's 2.5G port now trusted where the XB7's was not. The free
  alternative, VLAN 2 on the existing gigabit trunk with the modem on a
  copper port, was recommended and fixes `em0` as well. The operator chose
  the two-module build, so that the plan's 2000 is usable in aggregate and
  the trunk goes to 2.5G. MikroTik's S+RJ10 guidance warns against two
  modules side by side on a passive switch, which is this design, so the
  runbook reads an hour of idle temperatures and puts an alert on them before
  the cutover, and the copper-port VLAN stays the fallback. The two S+RJ10s
  entered *Everything still to buy*. The build is
  [#1691](https://github.com/Gerrrt/HomeLab/issues/1691), by
  [`move-the-wan-onto-neo.md`](runbooks/move-the-wan-onto-neo.md). Until then
  the remedy for `WanReceiveErrors` is still rebooting `morpheus`.
- **`morpheus`'s GUI serves a leaf from the estate CA.** It was pfSense's
  default self-signed certificate, 398 days, due 2027-04-16, which the
  2026-11-13 audit listed. The new leaf is `morpheus-ui.matrix.elysium`, 825
  days, due 2029-02-25, with SANs for `morpheus.matrix.elysium`, `10.0.99.1`
  and `10.7.7.1`. It has its own name because `morpheus.matrix.elysium` is the
  syslog client leaf. The CA and the leaf were imported into pfSense's
  certificate manager from the firewall's shell, after a fresh
  `make backup-firewall`, so the key never reached a screen, and the staged
  copies were deleted afterwards. The handshake on both addresses verifies
  against `ca.pem`, and `pfsense-ui`'s expiry reads 2029-02-25. The
  self-signed certificate stays in the manager as the rollback. Browsers on
  the Mac still warn, since nothing there trusts this CA.
  `generate-certificates.md` has the reissue steps and a trust-table row.

- **`morpheus`'s three add-ons are updated: Suricata, net-snmp and System
  Patches.** Each was installed with `pfSense-upgrade -y -i`, the path Package
  Manager uses, after a fresh `make backup-firewall`; four packages in all,
  Suricata's engine among them. That is four of the 41 pending updates the
  2026-11-13 audit found. The other 37 are packages pfSense itself is built
  on (PHP, Unbound, OpenVPN, strongSwan and others). `pfSense-upgrade -c`
  reports the system up to date, so they wait for pfSense's next release
  rather than a raw `pkg upgrade`, which can break the web UI and its
  configuration scripts. The Suricata install stopped both instances and did
  not start them again; they were started by hand within a minute, before
  `SuricataStopped` could fire. `enable-suricata.md` now has an *Updating the
  package* section that says so. Afterwards both interfaces were running
  and reaching Loki, `make check-firewall` passed
  35/35, and no new alert fired.
- **`morpheus`'s console menu asks for a password.** The 2026-11-13 audit
  found a root session sitting at the console menu on `ttyv0`. It was not a
  session anyone had left open: with *Password protect the console menu* off,
  pfSense's `getty` logs root in automatically at every boot, so the menu,
  and its shell, were open to anyone at the rack. Sunday's reboot had ended
  the audit's session and started another. *Password protect the console
  menu* is now on (System → Advanced → Admin Access), `ttyv0`'s `getty` runs
  without autologin, and no console session is open. The console is still
  the way back when the UI is unreachable; it now takes `admin` and the web
  UI's password first, which `close-the-firewall-to-its-segments.md` and
  `restore-the-firewall.md` now say.

- **The monitoring host's weekly prune also removes anonymous volumes that
  no container uses.** The 2026-11-13 audit of `prometheus` found 69 of them,
  and there were 99 by today, left behind by validation and scratch runs.
  They were pruned by hand today (121.5 MB reclaimed), and the three
  `prometheus_` volumes from the 2025 compose project were removed with them.
  `make prune-images` now runs `docker volume prune` after the image prune,
  filtered to volumes labelled `com.docker.volume.anonymous`, so a named
  volume survives even while its stack is down. The filter is explicit
  because prune's own anonymous-only default depends on the request's API
  version, and a request below 1.42 takes named volumes too. A probe on the
  host proved it both ways, including with `DOCKER_API_VERSION=1.41`: a
  dangling anonymous volume went, and a dangling named one stayed. The
  agent hosts' copy is unchanged. The unit's
  description changed, so the next `sudo make install-timers` on
  `prometheus` is what brings the installed unit back in line.

- **The firewall's own addresses are closed to every segment, and its `sshd`
  takes keys only
  ([ADR-0129](adr/0129-close-the-firewalls-own-addresses-and-take-passwords-off-its-ssh.md)).**
  A read-only audit of `morpheus` on 2026-11-13 found every segment reaching
  the admin UI and `sshd` on the WAN address: each interface's *Block … to
  pfSense* rows named only that interface's own address. From `prometheus`,
  https there answered 200 and port 22 gave a banner, though `network.md` said
  Winterfell was blocked from the UI. Hicks also reached both on the lab's
  gateway, through *Allow Hicks access to ImaginationLAN*. `sshd` accepted
  passwords; `admin` had logged in by password from Hicks and from `oracle`
  that week. The blocks now name *This Firewall (self)*, Winterfell gains
  *Allow SSH to pfSense from prometheus*, and *SSHd Key Only* is *Public Key
  Only*, by
  [`close-the-firewall-to-its-segments.md`](runbooks/close-the-firewall-to-its-segments.md).
  `make check-firewall` was blind to it, because the WAN address is in no
  segment. It now also asks which of the firewall's addresses each segment
  reaches on ssh, http and https, with fixtures in CI.
  Applied the same day, with the three administering keys proved first.
  `make check-firewall` passed all 35 checks, where it had failed 21. From
  `prometheus`, the WAN address answered neither https nor ssh, `sshd -T`
  read `passwordauthentication no` and `kbdinteractiveauthentication no`, and
  a password login was refused. The dead *Allow SSH from Mac to WSL* rule,
  whose two ends are both on Hicks, was deleted at the same time. The Hicks
  desktop's SSH pass into `smaug` stays, as `network.md` declares it.
- **The rack's temperature has fixed limits.** The probe's first reading, at
  15:26 UTC after the deploy, was 22 °C: the card reports whole degrees in
  `uioSensorStatusTemperatureDegC`, not the tenths PowerNet-MIB describes. That
  settles what the probe entry below this one left open, and
  `RackAmbientTemperatureHigh` (warning, over 30 °C for fifteen minutes) and
  `RackAmbientTemperatureCritical` (critical, over 35 °C for ten) are added.
  35 °C is the top of ASHRAE class A2, the DL360's rated inlet limit.

- **`neo`'s log leaves the switch
  ([ADR-0127](adr/0127-relay-neos-log-through-morpheus.md), accepted).**
  The core switch kept its log in RAM, 1,000 lines deep. It now sends
  `info`, `warning`, `error` and `critical` over UDP to syslog-ng on
  `morpheus`'s switch-LAN address, which relays them over the existing pinned
  TLS connection as `host="neo"`. One new pass on `igc0`, *Allow Neo syslog to
  Firewall*, to `10.7.7.1:5514` and nothing else. Lines on that path get a fixed
  `app="routeros"` in Alloy, and the firewall's Loki rules now require
  `host="morpheus"`, so neither guard alone lets a `neo` line raise or silence
  a firewall alert. Two new rules, `SwitchLoginFromUnexpectedSource` and
  `SwitchLogsStopped`, take the Loki count to 28. Three findings on the way:
  - The ADR assumed both syslog-ng sources on `morpheus` set
    `flags(no-hostname)`. The live one is generated by the package and cannot,
    and `ship-firewall-logs.md` §3 described a `network()` source that was
    never what ran. pfSense's path now gets a rewrite that sets `morpheus`
    instead, and §3 describes what is on the box.
  - Home Assistant's API session logged in once in four hours, so it was no
    heartbeat for an absence rule. `neo` now logs one line every five minutes
    from a scheduler entry, `log-heartbeat`.
  - `ether4`, `mjolnir`'s card, had 48,057 link-downs in 16 days of uptime,
    about one every seven seconds by the afternoon: 987 of the 1,000 lines in
    the buffer. Nothing saw it, because nothing read the switch's log. Not
    fixed here.

- **The agent's log pipeline is its own file, so the range host can ship
  metrics and no logs ([#1651](https://github.com/Gerrrt/HomeLab/issues/1651),
  [ADR-0126](adr/0126-monitor-gandalf-now-that-it-stays-on.md)).** `config.alloy`
  mixed the metrics and log pipelines, and `gandalf`'s journal and auth logs
  can carry what happens on the attacker's segment. The log sources, the level
  normaliser and `loki.write` move to a new `logs.alloy`, deployed with
  `config.alloy` everywhere but a metrics-only host. `deploy-agent.sh` gains
  `--metrics-only`: it omits `logs.alloy` (and refuses a docker host, whose
  `docker.alloy` needs the log pipeline) and verifies metrics alone. The five
  stacks that mount `config.alloy` individually now mount `logs.alloy` beside
  it; the observability stack mounts the whole directory, so it picks it up.
  `build-the-playground.md` §7 gives `gandalf`'s deploy command. The split was
  checked with `alloy validate` on the whole directory and on `config.alloy`
  alone (the metrics-only case), both clean, so every cross-file reference
  resolves and the metrics-only config has no dangling one.

- **`prometheus` will take SSH keys only, and stays without a host firewall
  ([ADR-0128](adr/0128-give-prometheus-a-key-only-sshd-and-no-host-firewall.md)).**
  The root-only reads that finished the 2026-11-13 audit were taken today.
  `sshd -T` read `passwordauthentication yes` and `x11forwarding yes`, from
  cloud-init's drop-in, and `ufw` was inactive, on the host that holds the CA
  key and the age key that opens every backup set. `restore-the-stack.md`
  gains *Make `sshd` key-only*, the same drop-in `trinity` and `phoenix` use,
  and §3 of a rebuild runs it first. No host firewall, as on `trinity`:
  Docker's rules run ahead of `ufw`'s for the published ports, so a policy
  would cover `22` alone. A new `security.md` row records both. The step was
  applied the same evening. `sshd -T` read `no` for all four settings, a
  password login and a keyboard-interactive login were refused, and a key
  login from Hicks succeeded after the reload. The same reads found the SSD reports only
  `Wear_Leveling_Count`, normalised 178 against a threshold of 100, so it has
  no wear percent and no `homelab_smart_percentage_used` series, which is
  correct.
  The rest of the audit's finding 8 was applied too. `ModemManager`,
  `udisks2`, `multipathd` and `bolt` are masked, and `b43`, which loaded
  without firmware for the unused BCM4331 Wi-Fi on every boot, is
  blacklisted with its two buses. After that, no unit had failed, no target
  was down, and the USB NIC stayed up. `restore-the-stack.md` gains *Trim what
  the laptop does not use*, so a rebuild does the same.
- **The range monitoring of ADR-0126 is built in the repository, not yet
  deployed ([#1651](https://github.com/Gerrrt/HomeLab/issues/1651)).** A new
  collector, `scripts/collect-range-state.sh`, reads `gandalf`'s own controls
  — the `vmbr1_host_in` ingress barrier, `vmbr0` and `sshd` forwarding, and the
  `ragnarok` stop timer with the deadline it set. The deadline comes from one
  place: `ragnarok-stop.sh` gains a `deadline-epoch` subcommand so the monitor
  reads the timer's own effective deadline rather than a second copy of its
  logic. `stacks/observability/prometheus/rules/range.rules.yaml` adds seven
  alerts — `PveFirewallZeroRules` (the firewall on with no host rules, which
  the collector measured but nothing read), the ingress barrier down,
  `vmbr0`/`sshd` forwarding on, the stop timer failing
  (`RagnarokStopTimerInactive`, `RagnarokPastDeadline`, which excludes a dpkg
  wait so a protected install is not mistaken for a failed timer), and
  `RangeStateStale` for the collector itself stopping — each with a firing and
  a quiet promtool test. Host uptime is deliberately not alerted: an always-on
  host has no "up too long" fault. `install-agent-collectors.sh` gains the
  `range-state` row and `systemd/agent/` its unit pair, and
  `build-the-playground.md` §7 gains the install steps, host-only (no
  `guest-disk-state`, which reads inside a guest) and upgrading the stop helper
  first.
  - Still to deploy, needing the lab and the firewall: the `morpheus` pass
    (`10.0.30.30 → 10.0.99.20:9090`, metrics only), a **metrics-only** Alloy
    config and deploy check so the range host ships no logs, and installing
    the collectors on `gandalf` plus a converge. The runbook marks these *not
    yet deployed*.
- **The range host will be monitored now that it stays on
  ([ADR-0126](adr/0126-monitor-gandalf-now-that-it-stays-on.md),
  [#1651](https://github.com/Gerrrt/HomeLab/issues/1651)).** ADR-0125 made
  `gandalf` always-on, so ADR-0017's reason for *No monitoring* — a host off
  by design — is gone, and ADR-0126 supersedes that clause. `gandalf` gets the
  Alloy agent and the `pve-firewall-state` and guest-state collectors
  `Saruman` already runs, pushing hypervisor state (the ADR-0028 class, not
  guest telemetry) outbound to `prometheus` over one new host-scoped pass on
  `morpheus`. The alerts are three: the host firewall off or `ACCEPT` (the §7
  read-back as a rule, the main gap), `ragnarok` still running when its
  timer should have stopped it (a backstop to the ADR-0125 timer), and the
  SSD's SMART and pending
  Proxmox updates. Not host uptime: an always-on host has no "up too long"
  fault, which would be the permanently-firing rule ADR-0017 warned of. The
  script, the pass and the rules are built under #1651; this is the decision.
- **The UPS card's temperature probe is bought, plugged in, and read.** The
  APC AP9335T decided on 2026-10-16 leaves *Everything still to buy*; the
  operator reported it in the card's universal I/O port on 2026-11-23. The
  `apc_ups` module now walks `uioSensorStatusTable`, where an NMC3 reports a
  probe on that port, and three rules watch it: `UpsTemperatureProbeMissing`
  if the table comes back empty while the card answers, which is also the
  check that the right table was chosen; `UpsTemperatureProbeCommsLost`; and
  `RackAmbientTemperatureAlarm` on the card's own alarm. No fixed temperature
  limit yet: PowerNet-MIB says the Celsius column is in tenths of a degree,
  APC's cards have been seen to report whole degrees there, and the first
  readings settle which.
- **NUT is watched from its own logs.** The 2026-11-13 audit of `mjolnir`
  found that nothing watched the shutdown path itself, which is how the
  driver could stay down until 2026-11-07 with only the generic card-silence
  alerts firing. Every `upsmon` but `smaug`'s was already in Loki: `morpheus`'s
  through pfSense's syslog, `Saruman`'s and `trinity`'s through the journal.
  `loki/rules/nut.rules.yaml` adds `NutDriverNotConnected` and
  `NutCommunicationsLost`, both critical, and `NutMonitorFailedToStart`. They
  were evaluated against the 48 hours to 2026-11-23 and would not have fired.
  The brief *data stale* spells, about a hundred a day, are left alone: their
  cause is not established, and they do not line up with the Prometheus
  scrape of the card.
- **`mjolnir`'s card was silent for eight days, and the UPS shutdown was
  disarmed for at least two of them.** This records what the 2026-11-13
  read-only audit of `mjolnir` found and no entry had written down.
  - **The card.** It answered no SNMP from about 01:40 UTC on 2026-10-30 to
    about 22:30 on 2026-11-06 (`up{device="mjolnir"}` 0 throughout, measured
    at five-minute steps). `InstanceDown`, `SnmpTargetUnreachable` and
    `EndpointUnreachable` fired the whole time, and nothing acted on them.
  - **NUT.** `morpheus`'s own log keeps about a week. It began on 2026-11-05
    with `upsmon` logging *Poll UPS [mjolnir] failed - Driver not connected*,
    and went on doing so until 20:59 on 2026-11-07, 23,048 times. Its NUT
    configuration files were rewritten at 12:56 on 2026-11-08. For as long as
    the driver was down, a mains cut would have halted nothing in order, and
    every host would have dropped when the pack ran out.
  - **The cause is not established.** The card came back during the move into
    the 32U rack ([#919](https://github.com/Gerrrt/HomeLab/issues/919)), but
    it went silent a week before that started, and the card's event log, which
    would say, has not been read.
  - **What no rule could see.** The card-silence alerts are generic, and
    nothing watches NUT itself: a driver that stays down while the card
    answers SNMP would raise nothing at all. On 2026-11-22 `morpheus` still
    logged 190 to 320 *data stale* or *communications lost* lines a day, each
    spell lasting one to ten seconds.
- **The low battery duration is under *Configuration → Shutdown*.**
  [`shut-down-on-the-ups.md`](runbooks/shut-down-on-the-ups.md) §0.2 had sent
  the operator to *Configuration → UPS → General*, which does not have it.
  §3.8 and §6.5 send you back to 0.2, so the one fix corrects all three.
- **`morpheus` audited, read-only, on 2026-11-13, and re-read on 2026-11-23.**
  Segmentation held: `make check-firewall` passed, NAT had one `rdr`, and the
  VLANs, Hicks' passes, the resolver and Suricata matched the repository. Two
  findings were worse than anything else, and
  [#1503](https://github.com/Gerrrt/HomeLab/pull/1503) carries them: every
  segment reached the admin UI and `sshd` on the firewall's WAN address, and
  `sshd` accepted passwords. On 2026-11-23 both were still so on the box. The
  rest, as they stood on 2026-11-23:
  - **Fixed here.** `network.md` now declares the undeclared Hicks SSH pass
    into `smaug` (the count is ten), the eighth Skids reservation at `.24`,
    and the thirteen reservations `morpheus` pins in its ARP table.
    `hardware.md` no longer says nothing collects pfSense's release:
    `check_versions.py` does, from SNMP.
  - **Alerts added.** NUT on `morpheus` marked the UPS's data stale 1,363
    times in the fortnight to 2026-11-23, never for more than 5.2 seconds and
    never more than 12 times in a sliding hour. `NutUpsDataStaleFrequent`,
    added to #1673's `loki/rules/nut.rules.yaml`, warns when an hour has more
    than 24; a spell that lasts is that file's `NutCommunicationsLost`.
    `NutUpsUnreadable` asks `upsc` on the firewall every 15 minutes from
    `make gateway-state` (`scripts/collect-nut-state.sh`) and pages at 30
    minutes, which needs no log line at all: Loki holds no `upsmon` or `upsd`
    line from `morpheus` for 2026-11-06, the middle of the driver outage. The
    cause of the stale gaps is not found. The two syslog TLS
    leaves, due 2029-01-09, had no expiry alert. `make gateway-state` now
    reads them, morpheus's client leaf from the pinned file through a new
    `--file` in `collect-cert-expiry.sh`, and
    `SyslogTlsCertificateExpiringSoon` warns at 30 days.
  - **Done elsewhere.** `trinity` subscribes to NUT
    ([#1596](https://github.com/Gerrrt/HomeLab/pull/1596)). The `netstat`
    left running on `em0` since 2026-11-07 is gone.
  - **Left for the operator, on the box.** The dead *Allow SSH from Mac to
    WSL* rule, whose two ends are both on Hicks, is still loaded. The 41
    pending package updates are still pending; the base system is current.
    The GUI still serves pfSense's default self-signed certificate, due
    2027-04-16 and watched by `ManagementCertificateExpiringSoon`. A root
    console session is still open on `ttyv0`. Two Hicks leases with no row
    in `network.md`, one with an Amazon prefix, had expired by 2026-11-23,
    so they were not identified. The NVMe read 61 °C, against 64 on the 13th.

- **The SSD wear fix of 2026-11-13 did not fix it.** This corrects that day's
  entry for the `prometheus` audit, which said a raw value outside 0–100 now
  falls back to the normalised column. That change was deployed, and on
  2026-11-22 the collector still rendered `-78` for the Apple SSD SM256E. Its
  figure therefore comes from `Wear_Leveling_Count` or
  `Media_Wearout_Indicator`, whose normalised column was not range-checked
  either. All three ATA wear spellings now drop a life-left value outside
  0–100. Which attribute the drive reports was not read, because `smartctl`
  needs root. Until it is, the drive has no wear series and
  `SmartDriveWearHigh` cannot fire for it. NVMe's `percentage_used` keeps its
  meaning, which can exceed 100.
- **`SystemdUnitFailed`: a system unit failing twice in 48 hours now
  warns.** A re-audit of `prometheus` found `logrotate` failing every night
  since 2026-10-16 on both `prometheus` and `oracle`, seen by nothing. The
  `cloud-init` and `cloud-init-base` packages each ship a rotation for the
  same log. The audit of 2026-11-13 had read `systemctl --failed` as empty
  minutes after a reboot, which clears that state. The rule reads PID 1's own
  journal line, like `UnitOomKilled`. Run against the live store, it returned
  exactly those two units. The duplicate config itself is fixed on each host,
  not here.

## 2026-11-22

- **The range on `gandalf` is built
  ([#421](https://github.com/Gerrrt/HomeLab/issues/421) closed).** The whole of
  [`build-the-playground.md`](runbooks/build-the-playground.md) has run: the
  host and its two bridges (§1–§2), `Saruman` at `.20` and the closed
  management plane (§3–§4), the attack VM `ragnarok` on template 902 (§5), the
  three targets (§6), the four-property and leak proofs that ran before any
  vulnerable image (§8–§9), and now the C2, Sliver (§5, #1481). Gated on #414
  and the SOC, both long met. What is left on the range is the exercises, each
  its own issue in the `last` milestone. Its roadmap entry leaves with this.
- **Sliver is the range C2, installed on `ragnarok`, and a target beaconed
  back ([ADR-0095](adr/0095-run-sliver-as-the-range-c2-on-the-attack-vm.md),
  [#1481](https://github.com/Gerrrt/HomeLab/issues/1481)).** `build-the-playground.md`
  §5 gains *The C2*. The server (v1.7.9, signature verified against Sliver's
  own minisign key) runs as a `sliver` systemd daemon, operator console on
  `31337/tcp` on the lease, added to §5's reachability list. The install
  lifted the outbound scope and `systemctl restart nftables` put it back, with
  forwarding still `0` — the thing #1481 names, because installing Docker would
  have turned it on. An mTLS listener on `172.30.30.10:8443` and a Linux beacon
  run on `ms3-ub1404` (VMID 101) produced a call-back from `172.30.30.101`,
  with the scope on — a range-local reachability proof on `vmbr1`, which Zeek
  does not see, not a SOC-visibility one (that is a later exercise with a
  domain host on VLAN 30). The scope restore was the lightweight reload; the
  full `finish-attack-vm.sh` re-prove (§8 check three, the raw-Ethernet path)
  needs `phoenix`'s credentials and is left for the next session. The target
  was reverted to `clean`. The install is on the running
  VM, not the template, so a `tofu` rebuild of `ragnarok` reruns §5's steps,
  as the targets are redone — Sliver is VM state (ADR-0095). The install left
  one stale test-beacon record on the server, which Sliver prunes an hour
  after its last check-in. This is the last piece of
  [#421](https://github.com/Gerrrt/HomeLab/issues/421)'s build.
- **`gandalf`'s two audit leftovers are cleared
  ([#421](https://github.com/Gerrrt/HomeLab/issues/421)).** This corrects the
  audit-fixes entry below, which recorded both as still open.
  `build-the-lab-templates.md` deletes the `PhoenixIsoCleanup` role that the
  2026-11-09 revoke had left defined with no ACL, and `build-the-playground.md`
  §1 removes the empty `local-lvm` thin pool, since nothing of the range goes
  on the M.2; its 141 GiB stays free in the `pve` volume group. Both ran on
  `gandalf` that night.
- **`gandalf` stays on, and the attack VM stops on a timer instead
  ([ADR-0125](adr/0125-keep-gandalf-on-and-stop-ragnarok-on-a-timer.md),
  [#1647](https://github.com/Gerrrt/HomeLab/issues/1647)).** ADR-0125
  supersedes ADR-0124 the day it was accepted. The host power-off timer was
  installed at 17:44 and removed at 19:26, never having fired. The exposure
  ADR-0124 bounded is `ragnarok` on VLAN 30, and a host that turns itself off
  makes every session start at the rack. `scripts/range-poweroff.sh` becomes
  `scripts/ragnarok-stop.sh`. The deadline is six hours after the VM starts,
  and an extension is stored with the QEMU process's PID, so it never carries
  into the next start. The warnings also go inside the VM through the guest
  agent. The `dpkg` wait asks the agent about the VM's lock, and the stop is
  `qm shutdown` with a forced stop after three minutes. `build-the-playground.md`
  §7 now installs it and removes the old timer, and §1's *After Power Loss*
  stays at *Power Off*, with ADR-0125's reason.
  - The `--self-test` has 27 fixtures. Three deliberate breaks each failed
    at least one: an extension that ignores the PID, a stopped VM that keeps
    its extension, and a stop without the PID read again.
  - Review on the PR caught three things:
    - The check now reads the PID again just before `qm shutdown`, so a VM
      restarted during the guest-agent calls is not stopped by the old run's
      deadline.
    - The default deadline comes from the QEMU process's start in
      `/proc/<pid>/stat`, not `now` minus `ps -o etimes`. The old way could
      move by a second between runs and repeat a warning.
    - §7 now enables the timer last, after `status` and a chance to extend.
  - Installed on `gandalf` at 19:26, and proved at 19:32 with a deadline
    written a few minutes out. The timer sent the 5-minute warning, then shut
    `ragnarok` down with ACPI in 2 seconds and cleared its state, and
    `range-extend` refused afterwards. A `wall` reaching a shell inside the VM
    was sent but not seen, because none was open. The run logged every line
    twice, which ADR-0124's script also did, so `say` no longer calls
    `logger` under systemd.
  - Monitoring the host is [#1651](https://github.com/Gerrrt/HomeLab/issues/1651),
    opened the same day. ADR-0017's reason for none, a host that is off by
    design, no longer holds.
  - This corrects the entry below on the timer being built: what it built is
    replaced, not proved.
- **The 2026-11-22 audit's fixes are applied on `gandalf`
  ([#421](https://github.com/Gerrrt/HomeLab/issues/421)).** These are the
  steps the audit entry below wrote into `build-the-playground.md`, each then
  marked *Not yet applied*.
  - **§2** at 19:19: `ip-forward off` and `ip6-forward off` on `vmbr0`, and
    the `vmbr1_host_in` table. A reboot at 19:21 proved them: both forwarding
    flags `0`, the table loaded, `vmbr1` without an address.
  - **§4** at 19:19: the SSH drop-in with both forwardings off, checked with a
    password login refused and a key login accepted. The first password test
    "passed" through this workstation's shared SSH connection, which never
    re-authenticates, so the runbook's tests now carry `-o ControlPath=none`.
  - **§4, *Nothing else on `gandalf`*,** at 19:20: root's shell is bash, the
    1Password and Charm repositories and 14 packages are gone, and so is the
    dotfiles install. The runbook's `rm` missed about a third of it (atuin's
    user unit, Go's and npm's caches, mise, tmux and zsh files), so a second
    `rm` was added. About 5 GB came off the root disk.
  - **§8 check four** at 19:25, from a throwaway clone of `tpl-kali` at `.199`:
    no route, the host unreachable with the `dropped` counter rising, and
    `ragnarok` still reaching the target. The clone had no DHCP stanza, which
    proves #1341 on the template rebuilt that day.
  - The audit's last finding, leftovers with no runbook step, is still open
    for two of them: the `PhoenixIsoCleanup` role, revoked from the token but
    never deleted, and an empty `local-lvm`. The Kali installer ISO the audit
    also listed is not a leftover. `packer/kali.pkr.hcl` builds template 902
    from it (`kali_iso_file`). `/root/.claude/remote` went with the dotfiles.
- **`gandalf`'s power-off timer is built, not installed
  ([#1647](https://github.com/Gerrrt/HomeLab/issues/1647)).** This builds
  ADR-0124 in the repository. `scripts/range-poweroff.sh` holds the deadline
  under `/run`, sends the 30- and 5-minute `wall` warnings, waits while `dpkg`
  holds its lock, and powers off. Linked as `range-extend`, it sets the
  deadline 1 to 12 hours from now. `systemd/range/` runs it every
  minute. `check` and `extend` hold one lock, so a check never acts on a
  deadline an extension has just replaced. Review on the PR caught both: a
  five-minute timer could skip the last warning, and the unlocked version
  could act on a replaced deadline. `build-the-playground.md` §7 gains *The
  power-off timer*, which installs it from Hicks with a `range-extend 6`
  first, so an install on a box already up six hours does not power it off a
  minute later. The read-back checks the timer is enabled and active.
  - The `--self-test` has 21 fixtures, and `self-tests.sh` runs it in CI.
    The two lock interleavings skip where there is no `flock`, as on macOS.
  - Four deliberate breaks each failed at least one fixture: no `dpkg` wait,
    no extension cap, no 5-minute warning, and no lock.
  - It passed under `gandalf`'s own bash, run from standard input without
    installing anything.
  - `systemd-analyze verify` on `gandalf` reported only that the script was
    not installed yet.

  It was installed on `gandalf` the same evening at 17:44, from this
  branch, by §7's commands: `self-test-ok`, a deadline of 23:44, and a run
  by hand ending `Result=success`. The timer read `enabled` and `active`.
  The every-minute timer and the lock were reinstalled the same way after
  review.
  The one-power-off proof in §7 has not been run.

- **`gandalf` will power itself off on a timer
  ([ADR-0124](adr/0124-power-gandalf-off-on-a-timer.md)).** Both audits of
  `gandalf` found it left on for days, `ragnarok` included, against the
  "off between sessions" that ADR-0017's "no monitoring" rests on. The ADR
  chooses a timer on the host over a collector and an "on too long" alert.
  The host powers off at a deadline: six hours after boot by default, or
  what the last `range-extend` set, 1 to 12 hours ahead. It warns 30 and 5
  minutes before.
  It never powers off while `dpkg` holds its lock. ADR-0017 gains a note,
  and `build-the-playground.md` §7 says the timer is decided and not built.
  [#1647](https://github.com/Gerrrt/HomeLab/issues/1647) builds it.

- **A second read-only audit of `gandalf` finds containment holding, and
  writes four fixes into the runbook.** It was run from Hicks after a power-on
  and a full upgrade. Holding:
  - `vmbr1` had no port and no address after a cold boot;
  - the host and `ragnarok` had no NAT, and only `ragnarok` was dual-homed;
  - all three targets had `clean`;
  - the firewall read back as §4 writes it, and `morpheus` saw 22, 8006 and
    the six AMT ports closed;
  - `ragnarok` was started for the read and shut down after. Its
    `range_scope` tables were loaded at boot as `finish-attack-vm.sh` writes
    them, and a send to `1.1.1.1` was refused with `EPERM`.

  Of the 2026-11-13 findings, these were found fixed:
  - keys-only SSH and the NFS services;
  - template 902, rebuilt that day after #1341;
  - the old kernel;
  - the GitHub token, the Claude Code credentials and the HomeLab checkout,
    removed from `root` before this audit. No entry had recorded that.

  New, and written into `build-the-playground.md`:
  - `vmbr0` read IPv4 and IPv6 `forwarding = 1` while the global flag was
    `0`. Nothing in `sysctl.d` sets it, so it is most likely ifupdown2's
    default for an interface that carries an address. §2 adds `ip-forward off` and `ip6-forward off`.
  - Nothing but the host firewall stopped a rooted target from reaching the
    host: Linux answered ARP for `10.0.30.30` on `vmbr1`. §2 adds a netdev
    `ingress` table on `vmbr1`, and §8 check four proves it.
  - `sshd` still allowed X11 and TCP forwarding. §4's drop-in turns both off.
  - `root` carried a dotfiles install, `1password-cli`, `gh`, Go and the
    1Password and Charm apt repositories. §4's new *Nothing else on
    `gandalf`* removes them. `security.md` adds the row.

  §7's read-back checks all four. None is applied on `gandalf` yet.

  The audit also found that the box had not been powered off between
  sessions. `ragnarok` ran from 2026-11-12 to 2026-11-22, and the host was up
  from 2026-11-07, nine days past the audit that reported it. ADR-0017's
  "no monitoring" rests on that discipline, and what replaces it is left to
  its own decision.

- **`vmbr1`'s `post-up` holds across a boot.** This completes the entry below
  that moved the line to `post-up`, which left the proof outstanding. The line
  was applied on `gandalf`, and the box rebooted at 15:53. After the boot,
  `net.ipv6.conf.vmbr1.disable_ipv6` read `1`, `vmbr1` had no address in
  either family, and the networking log had no failed `sysctl`.
  `build-the-playground.md` §2 records it.

- **`vmbr1`'s IPv6 off moves to `post-up`, because `pre-up` failed at boot.**
  The `gandalf` audit follow-up
  rebooted the box into a new kernel. `vmbr1` then had an `fe80::` address and
  `accept_ra` at `1`. Since 2026-11-07, `build-the-playground.md` §2 had
  disabled IPv6 there with a `pre-up sysctl`. At boot that runs before
  `ifupdown2` creates the bridge, so it failed, and the boot log says so. It
  had only been proved with `ifreload -a`, with the bridge already up. Neither
  family had an address on the range from then until this reboot, the first
  since. The line is now `post-up`. §2 records why, and §7's per-session
  read-back checks that `vmbr1` has no address. The Proxmox firewall held
  throughout: no SSH or `8006` over IPv6, and the host had no global IPv6
  address or IPv6 default route. Not yet applied on `gandalf`, and the
  reboot that proves the new line holds has not been run.

- **`finish-attack-vm.sh` tests `ragnarok`'s scope with a send that reports
  its refusal.** Its first run against `ragnarok` stopped with "a send to
  `1.1.1.1` was not refused", but the scope itself held:
  - Both tables were loaded as written, and the raw-frame check passed.
  - Python's sends to `1.1.1.1` (ICMP, raw ICMP and UDP) each raised
    `Operation not permitted`.
  - `eth0` transmitted nothing during the tests.

  The check was the fault. It grepped `ping`'s output for that error, and
  Kali's iputils (20250605) reports a refused send as plain packet loss
  instead. The script and `build-the-playground.md` §8 now make the send
  from Python, which raises the kernel's `EPERM`. This corrects the
  2026-11-13 entry on `ragnarok`'s outbound scope, which said the script
  fails unless `ping` is refused.

- **`gandalf`'s AMT does not answer on the network.** The 2026-11-13 audit
  of `gandalf` found AMT's state unproven. The ME is present (`/dev/mei0`),
  and the OS cannot read whether it is provisioned. `build-the-playground.md`
  §1 now has a per-port TCP probe from `morpheus`. It is framed as a
  reachability check that backs up the firmware's *Intel Manageability:
  Disabled* setting, not as proof of it.
  - The first run put all six ports on one FreeBSD `nc` line, which `nc`
    does not accept, and review on the PR caught it.
  - The per-port rerun timed out on all six: 16992–16995, 623 and 664.
  - `hardware.md` states the result.

- **The Hitron CODA56 is in, and the WAN's receive errors were `em0`'s, not
  the XB7's ([#1594](https://github.com/Gerrrt/HomeLab/issues/1594)).** This
  corrects 2026-11-21's "A tripped breaker set off the WAN's receive errors a
  fourth time, and another of the XB7's ports cleared them", and with it the
  XB7 diagnosis in the 2026-11-19, 2026-11-08 and 2026-11-07 entries. The
  CODA56 bought on 2026-11-20 replaced the XB7 at about 18:00 PST. `em0`,
  whose counter had been flat all afternoon, began counting receive errors
  as soon as it went in: about 10,000 in the first fifteen minutes. Downloads
  fell to 20–48 Mbit/s. `ifconfig em0` read `1000baseT <full-duplex>` and
  `mac_stats` read the old signature: CRC errors (1,152,752) and fragment and
  length errors (1,374,571 each), with alignment, symbol and collision
  errors all zero. A re-plug at `em0` did not stop it, and nor did a
  different cable (1,200 more errors in four minutes after the swap). A
  reboot of `morpheus` did: the counter restarted at 0 and held there, with
  243 Mbit/s down from Hetzner Ashburn and OVH and 940 from the scheduled
  test. So the fault is `em0`, the onboard I219, getting into a state a link
  reset does not always clear. The earlier "fixes" by moving XB7 ports were
  re-plugs that happened to reset it. The factory cable was never at fault.
  `WanReceiveErrors`' description now says to reboot `morpheus`, and
  `network.md`, the rack runbook's §6.1, the roadmap's #923 note and the
  network diagram name the CODA56 and `em0`. Taking the WAN off `em0`, onto
  a VLAN through `neo` to `igc0` or onto a NIC of its own, is the durable
  fix and is not decided. The XB7 goes back to Comcast.

- **The office wall stops counting `info` alerts.** Its verdict took every
  firing alert but Watchdog, so the two `HostBatteryTempNotMeasured` alerts
  (on `oracle` and `prometheus`), which are `info` by design and resolve only
  when a pack with a working thermistor is fitted, held it at "2 alerts
  firing" in amber, and "All quiet" could not show. The alert is right; the
  wall was wrong to treat `info` as something to act on. `wall.js` now counts
  only `critical` and `warning`, as Alertmanager delivers and the Glance
  *Estate* panel already counts, and shows any `info` alerts as one muted
  line under "All quiet". Watchdog, the broken states and Caddy's
  `/api/q/alerts` are unchanged.

## 2026-11-21

- **#404 closed: `trinity`'s last gate, ADR-0023's *Independent* test,
  passed.** The household's credentials live in hosted Bitwarden, ADR-0023's
  recommended route, and this Vaultwarden keeps the operator's. The other
  person in the household opened them from their own device, signed in to
  their own account, without the operator present. It was the one item left in
  the build runbook's §13 and on the roadmap. The second recipient
  (2026-10-03), ADR-0022's record (ADR-0075) and the Immich restore
  rehearsal on the host (2026-09-28 and 09-29) were already done, and
  ADR-0122 had dropped the off-estate copy. The roadmap's *trinity* section and its place in *The
  order* go with it; the milestone has no other issue.

- **`trinity`'s memory limits re-derived from a month of RSS; Home
  Assistant's goes to 1536m.** The stack README asked for it once the host had
  run a month. Peak and median `container_memory_rss` over 2026-10-22 to 11-21,
  the TSDB's whole retention, against each limit: Home Assistant peaked at 816
  MiB of 1024 (median 536), the only service above two-thirds of its limit, so
  it went to 1536m. Immich's server 2046 of 3072, AdGuard 954 of 1536,
  Stirling-PDF 868 and Paperless-ngx 692 of 3072 (their load tests' 1454 and
  1716 still set them), Immich's machine learning 708 of 4096, and everything
  else under 350 MiB. Those stand.

- **A tripped breaker set off the WAN's receive errors a fourth time, and
  another of the XB7's ports cleared them.** A breaker tripped and the XB7 lost
  power; `morpheus` stayed up, since `em0`'s error counter carried on from
  where 2026-11-19 left it rather than resetting. `em0` counted nothing all day
  until about 17:50 PST, then 900 to 124,000 receive errors per fifteen
  minutes, and `WanReceiveErrors` and `InternetDownloadSlow` fired; the last
  scheduled test read 2.3 Mbit/s down. This was the third gigabit port, the one
  2026-11-19 moved to, so the XB7 now had no port that had not failed. The
  factory cable went back to one that had, and the counter held at 2,295,494
  across three readings a minute apart, with 252 and 190 Mbit/s down from
  Hetzner Ashburn and OVH. So a port that fails does not stay failed, and
  this time the fault started soon after the XB7 power-cycled; restarting
  the XB7 did not clear it. The
  Hitron CODA56 bought on 2026-11-20
  ([#1594](https://github.com/Gerrrt/HomeLab/issues/1594)) is still the fix.

- **`trinity` re-checked after its audit, and what the re-check found.**
  Every finding of 2026-11-13 was read again on the host and holds: key-only
  `sshd`, three keys, the UPS client on line, USB boot off, the development
  tooling gone and SMART collected. The re-check found what the fixes had
  missed. `homelab-patch-state` was never installed on `trinity`: only
  `prune-images` was, on 2026-10-07, so `RebootRequired` and the pending-update
  alerts could not see the host. The build runbook's §9 now installs the
  collectors by name, because the bare form would also install the agent
  `smart-state`, which writes the same file as `smart-state-sensitive`.
  [ADR-0123](adr/0123-keep-agent-sessions-on-trinity.md) records that Claude
  Code stays on `trinity` while the development tooling left it, and what that
  costs. `security.md`'s `trinity` login row still said the `sshd` step was
  not applied; it was, on 2026-11-20. The roadmap's #404 list named the second
  age recipient and ADR-0022's record as left, though both were done (on
  2026-10-03 and by ADR-0075); only ADR-0023's *Independent* test is left.
  #132 closes: it stayed open on #455, which ADR-0122 closed, and its restore
  was rehearsed on 2026-09-28. Its roadmap entry leaves.

- **The wall's big type is smaller, so its panels have room.** With the
  context card, the week and the Home row added, the wall had begun to look
  crowded. Nothing was taken off it. The largest type shrank by about a
  third: the clock from 120 to 76 px, the temperature from 84 to 52, the
  internet numbers and the context card's heading from 72 and 56 to 44 and 38,
  and the host tiles' numbers from 40 to 28. The header row went from 140 to
  112 px and the Home row from 84 to 64, and the panels below took the space.
  Body text stays at 28 px, readable from the chair. Checked against the live
  wall's own data before the change shipped, with the date still clear of the
  header's divider.

- **The household copy is dropped, and so is the requirement for it.**
  [ADR-0122](adr/0122-drop-the-household-copy.md) supersedes ADR-0073 and
  amends ADR-0023, ADR-0024 and ADR-0064. The operator said: "I don't want
  it and I want the requirement removed." No household holder was ever
  chosen, so the copy never had a copy of record: the WD Elements drive
  bought for it on 2026-09-22 held one rehearsal, written on 2026-10-01, and
  `household-copy` and `household-proof` sat in `ScheduledJobNeverRan` from
  the day they were declared. Removed: `carry-household-copy.sh`,
  `household-recipients.sh`, `household.recipients`, `household-age.sha256`,
  the two make targets, `carry-the-household-copy.md`,
  `open-the-household-copy.md`, both `SENSITIVE_JOBS` rows,
  `HouseholdCopyStale` and its tests, and `check_sops_rules.py`'s household
  check. The stale-job rules, `ScheduledJobNeverRan` and `ScheduledJobFailed`
  skip both job names, so a `trinity` whose `homelab-jobs.prom` predates this
  stays quiet until `make install-timers PROFILE=sensitive` rewrites it.
  Library sets are now encrypted to the sensitive rule's recipients only, and
  `paperless-documents` leaves `backup-volumes.sh`'s sentinel tables. ADR-0064's
  nightly copy to `oracle` stays and is no longer interim. The photographs,
  documents and budget have no copy outside the house, and a loss of the house
  loses them. The drive is spare. #455's roadmap entry leaves, and #404's
  step 10 gate no longer waits on an off-estate copy.

- **The UPS shutdown sequence is accepted without a live test, and the DNS
  failure test is recorded as done.**
  [ADR-0121](adr/0121-accept-the-ups-shutdown-without-a-live-test.md): the
  operator will not run `shut-down-on-the-ups.md` steps 5 and 6, the forced
  halt with `upsmon -c fsd` and the mains pull that measures the pack. Steps 0
  to 4b are applied, #574 closes on them, and its roadmap entry leaves.
  Separately, the operator confirmed that they stopped AdGuard on purpose and
  `AdGuardNotAnswering` paged. The day was not written down, so the runbook's
  table records it as before 2026-11-21, and the test leaves #404's list.

- **`trinity`'s photo disk passes no SMART through, and the lock-directory
  change is reverted.** The first run of `smart-state-sensitive` read the NVMe
  and the HOUSEHOLD drive and returned nothing for the photo disk. Its Seagate
  enclosure (`0bc2:ab18`, `uas`) failed "Read Device Identity" under
  `-d sat`, `-d sat,12` and `-T permissive`. Dropping the disk off `uas`
  was judged not worth a reboot and slower transfers, so the gap is recorded
  in `hardware.md` and the docs that promised a row for it. Separately,
  #1597 merged with a commit that moved the job's lock into the textfile
  directory, to get around `ProtectSystem=strict` making `/run/lock`
  read-only. That left a lock file beside the metrics. The lock goes back to
  `/run/lock`, and the unit names `/run/lock` in `ReadWritePaths`, which grants
  nothing new because the directory is world-writable. The monitoring host's
  `homelab-smart-state.service`, sandboxed the same way without it, exits 0
  daily, so whether strict blocks `/run/lock` there is not settled.

- **`trinity` reads SMART from its own disks.** It was the one host with a
  checkout and Alloy that collected none, so a failing NVMe under the password
  vault, or a failing photo disk, would have shown first as I/O errors. A new
  sensitive-profile timer, `homelab-smart-state-sensitive`, runs the existing
  collector as root daily at 08:30. It goes through a new make target,
  `smart-state-sensitive`, and not `smart-state`, so the baseline table that
  `SmartDriveBadSectors` joins stays rendered on the monitoring host alone.
  The build runbook's step 4 now installs `smartmontools`. Found by the trinity
  audit of 2026-11-13, which the repo had neither recorded nor decided.

## 2026-11-20

- **`trinity` subscribes to the UPS, and the shutdown window is widened to
  fit `Saruman`'s guests.** ADR-0107's remaining half was applied: the
  runbook's step 4b (two Winterfell rules, the `10.0.99.1` listener, and
  `nut-client` on `trinity` as a third secondary), `HOSTSYNC 600` on
  `morpheus` (§3.7), and the card's low-battery duration from 8 to 16
  minutes (§3.8). `trinity` reads `ups.status` `OL` from `10.0.99.1`, and
  `battery.runtime.low` reads `960`. The sequence is armed and still not
  watched; step 5 ([#574](https://github.com/Gerrrt/HomeLab/issues/574)) is
  the proof. This closes finding 1 of the trinity audit of 2026-11-13.

- **`trinity`'s `sshd` gets a keys-only step, and "no host firewall" is
  written down as a decision.** The trinity audit of 2026-11-13 found `sshd`
  taking passwords, with X11 forwarding on and 17 GitHub-imported keys
  authorized; the build runbook never hardened it.
  [`build-the-sensitive-tier-host.md`](runbooks/build-the-sensitive-tier-host.md)
  §3 now writes `10-trinity.conf`, the same four lines as `alexander`'s and
  `phoenix`'s, keeps `authorized_keys` to `prometheus` and Hicks, and proves
  both halves. A new `security.md` row records why `trinity` does not follow
  `phoenix`'s `ufw` policy (ADR-0117): Docker's rules run ahead of `ufw`'s for
  `443` and `53`, so a policy would cover `22` alone, and the spare firewall is
  better without one. The step is not yet applied on the host. The same audit
  found two prose slips, fixed here: `hardware.md` read ADR-0107's UPS
  subscription as present tense, and `converge-the-host.md` counted ten deploy
  gauges where `converge.sh` writes eleven.

- **A Hitron CODA56 is bought to replace the rented XB7**
  ([#1594](https://github.com/Gerrrt/HomeLab/issues/1594)). Three of the
  XB7's Ethernet ports have sent `em0` corrupted frames in three weeks; see
  the 2026-11-19 entry below. The operator chose it from Xfinity's
  compatible-device list for the house's plan. Every non-voice model there
  lists more upload than the plan's ~300 Mbit/s, and the house has no
  Xfinity phone service, so it needs no voice port. The CODA56 cost about
  half as much as the others. It was decided and bought the same day, so
  it never entered *Everything still to buy*, and README's count stays at
  11. It is in transit, and #1594 tracks it. The XB7 goes back only after
  the CODA56 is in and `em0` counts no errors.
- **The age-key proof has no deadline and no alert.**
  [ADR-0120](adr/0120-drop-the-age-key-proof-deadline.md) amends ADR-0024 part
  3. `SecretsKeyBackupUnproven` and `SecretsKeyRecipientsUnrecorded` are
  removed with their tests, which takes the Prometheus rules from 164 to 162.
  `verify-key-backup` and `verify-key-backup-sensitive` leave `install-timers.sh`'s
  tables, and the Glance maintenance page stops listing them.
  - **Optional.** `make secrets-verify-backup` still checks a copy and records
    which recipient it checked.
  - **Kept.** `recipient-state` still writes `key-recipients.prom` daily, for
    `remove-recipient.sh`.
  - **Old declarations stay quiet.** The stale-job rules,
    `ScheduledJobNeverRan` and `ScheduledJobFailed` skip both names. A host whose `homelab-jobs.prom`
    predates this change is therefore quiet until `make install-timers`
    rewrites the file.
  - **Unchanged.** The CA key, off-site and household deadlines.
  - **#671 closes.** Its remaining step was proving the lab key's second
    recipient. Its section, *Saruman: the domain, then the SOC*, leaves the
    roadmap empty.
  - **This reverses part of the 2026-11-14 entry.** That entry added
    `verify-key-backup-sensitive` (#1501). The row is gone again.

## 2026-11-19

- **`phoenix`'s own way in is closed: `sshd` takes keys only, and `ufw` is
  default-deny inbound.** This applies
  [ADR-0117](adr/0117-give-phoenix-a-key-only-sshd-and-a-default-deny-inbound-policy.md)
  with [`build-the-jumpbox.md`](runbooks/build-the-jumpbox.md) §6a. Before it,
  `sshd -T` read `passwordauthentication yes`, `x11forwarding yes` and
  `permitrootlogin prohibit-password`, with only cloud-init's drop-in, and
  `ufw` was inactive, so `22` answered all of VLAN 30.
  - **Who would have been shut out.** Thirty days of `sshd`'s journal showed
    logins from Hicks only: the MacBook, wired and on Wi-Fi, by key, and
    `desktop-02` by password, 22 times. `desktop-02` got a key and logged in
    with it before passwords were turned off. `authorized_keys` now holds two
    keys.
  - **`sshd`.** `10-phoenix.conf` is in place. `sshd -T` reads `no` for
    password, keyboard-interactive and root login and for X11 forwarding. A
    fresh key login succeeds, and a client offering only a password gets
    `Permission denied (publickey)`.
  - **`ufw`.** The runbook's rules: `22` from `10.0.50.0/24`, `22` in on
    `wg0` from the tunnel's subnet, the tunnel's port, and the one `route`
    rule from `wg0` to `ens18`. The listen port was read from `wg` on the
    host and is not written down here. Nothing else listened, and Alloy only
    connects outward, so default-deny took nothing away.
  - **Checked.** A fresh key login from Hicks succeeds.
    `nc -zv -w 3 10.0.30.70 22` from `alexander` times out, and its three
    SYNs are logged as `UFW BLOCK`. §4's `curl` lists 34 guests.
    `phoenix-metrics` and `phoenix-alloy` stay `up`, with samples under a
    minute old, and the logs keep arriving. One stray ACK on Alloy's
    connection to `alexander` was blocked at the moment `ufw` came up. The
    connection carried on.
  - **Checked from the tunnel,** with the MacBook on a phone's hotspot and
    the route table showing `10.0.30.70` through the tunnel. A key login to
    `phoenix` succeeds and arrives from `172.31.0.2`. `ping 10.0.30.40`
    answers at `ttl=62`, not the 63 the runbooks expected: a capture on
    `phoenix` shows the request forwarded straight to `alexander` and the
    reply coming back from `morpheus`, because `alexander` answers the tunnel
    subnet through its default gateway, as ADR-0042's routed design has it.
    Both runbooks now expect 62. With the client's `AllowedIPs` widened for
    [`open-the-remote-path.md`](runbooks/open-the-remote-path.md) §8,
    ten pings each to Winterfell, Hicks and CasaBonita all failed, while
    `alexander` still answered. `morpheus`'s filterlog shows ten blocks from
    `172.31.0.2` to each and no passes outside the lab. `AllowedIPs` went
    back to the lab alone afterwards.
  - **The tunnel's one peer is the MacBook, not the HP laptop.** This
    corrects the 2026-09-22 entry "#442 The estate has a remote path, and it
    reaches the lab and nothing else", which named the peer `laptop-01`.
    That is the name of the WireGuard app's tunnel profile on the MacBook
    (`laptop-02` in [`network.md`](network.md)), and it collides with the HP
    Pavilion that `network.md` calls `laptop-01`. The MacBook's key is
    already on `phoenix`, so no key was added for the tunnel.

- **`phoenix`, `alexander` and `odin` no longer run the Ubuntu template's
  unused services.** All three were cloned from template 901 before
  `prune.sh` existed, and still carried all eight services that it purges:
  `open-vm-tools`, `modemmanager`, `snapd`, `thermald`, `multipath-tools`,
  `open-iscsi`, `kdump-tools` and `udisks2`. Each kernel held 512 MiB for a
  crash kernel that nothing in this repository collects. This completes two
  entries filed under 2026-11-16. *`eden` no longer runs the Ubuntu
  template's unused services* said a clone needs the same purge until the
  template is rebuilt. *Template 901 purges the services `eden` had removed
  by hand* left the clones made before it as they were.
  - **What was run, in #1582's order, on `phoenix`, `alexander`, then
    `odin`.** `packer/ubuntu/prune.sh` was copied to each guest and run as
    root, and exited 0. `apt-get autoremove --purge` was previewed before it
    ran. It took 51 packages on `phoenix` and `odin`, and 52 on `alexander`,
    all of them pulled in by the eight: `kexec-tools`, `makedumpfile` and
    `crash` for kdump, `libblockdev` and `upower` for udisks2, `libmbim` and
    `libqmi` for ModemManager, and the multipath and iSCSI libraries.
    `alexander`'s extra one was `libgpgme45`, needed only by udisks2's
    `libvolume-key1`. `sudo`, `apparmor` and `unattended-upgrades` stayed
    installed on all three.
  - **Checked after each reboot.** `/sys/kernel/kexec_crash_size` reads 0,
    `/proc/cmdline` has no `crashkernel=`, none of the eight is installed,
    and no unit has failed. `ssh`, the guest agent and unattended upgrades
    are active, and `qm agent` pings for VMIDs 140, 160 and 170 answered on
    `Saruman`. Usable memory is now 3,910 MiB on `phoenix`, 7,935 on
    `alexander` and 15,987 on `odin`.
    - On `alexander`, all six lab containers came back. The five with a
      healthcheck are healthy; `lab-loki` has none. Every target of the
      lab's Prometheus reads `up`.
    - On `odin`, all seven SOC containers are healthy, and the indexer is
      green. All seven Wazuh agents active before the reboot were active
      again after it. `WazuhIndexerUnreachable` went pending during the
      reboot and cleared without firing.
  - **Also recorded here: the 2026-11-18 removal of the `hwctl` snap, and of
    the first user from `lxd`, on all three by hand.** No PR had recorded
    it. On each guest, the `lxd` group is now empty and `snap` is gone with
    `snapd`. `lxd-installer` stays: its socket is `root:lxd 0660`, and no one
    is in that group.
  - Refs [#1582](https://github.com/Gerrrt/HomeLab/issues/1582).

- **The WAN's receive errors came back a third time, and the XB7's third
  gigabit port cleared them.** `em0` counted no input errors for days, then
  started at about 01:05 PST on 2026-11-18 with nobody at the rack, and
  logged no link change. `WanReceiveErrors` fired at 01:06 PST and
  `InternetDownloadSlow` at 02:04. Scheduled tests fell from about 940
  Mbit/s down to 2–40, with two outliers at 818 and 914, while upload held
  at about 298. Pings to `1.1.1.1` and `8.8.8.8` from a Hicks desktop stayed
  at about 11 ms with no loss, idle and under load, and WAN use was about
  5 Mbit/s. `dev.em.0.mac_stats` read 1,003,641 CRC and 1,346,161 length
  errors with zero symbol and alignment errors, the 2026-11-07 shape.
  `dev.em.0.eee_control` was already 1, so Energy-Efficient Ethernet is off
  and was not the cause.
  - **Fixed:** the factory cable moved from the XB7's second gigabit port to
    its third at about 12:31 PST. The `ifInErrors` counter for `em0` held at
    2,009,194 over the three samples after it, through about 200 MB of test
    download, and distant servers ran at 211 and 271 Mbit/s from the Hicks
    desktop. That is minutes of evidence, not a day of it.
  - **This corrects "The WAN's receive errors came back on the XB7's gigabit
    port", filed under 2026-11-08,** which named the patch cable as the next
    thing to replace if this recurred. The link is a factory cable, the same
    one that ran clean on the second port from 2026-11-07 to 2026-11-18, and
    each of three faults was cleared by a different XB7 port. The XB7 is the
    suspect. `WanReceiveErrors`' description now sends you to another XB7
    port first.

- **`eden` reports its patch state again, and the lab's `PatchStateStopped`
  leaves it out while it is off.** Redeploying the lab after #1585 put the
  alert in pending for `eden`: it reported from 2026-11-08 until 23:04 UTC on
  2026-11-12 and not since its rebuild the next morning. The old guest's timer
  had been installed by hand, `build-the-bloodhound-guest.md` had no such
  step, and the `[1d]` window had cleared the alert by 2026-11-14. §6 now
  installs it, and it was installed on `eden`. `eden` is `on-demand` and off
  between sessions, so the rule's vanished-series branch leaves it out while
  none of its node metrics have arrived in an hour: ADR-0079's decision for
  `HypervisorGuestStopped`, brought to the lab, which cannot read `Saruman`'s
  tags and names the guest instead. Two promtool cases: an `eden` that is
  shut down is quiet at 3 d and 10 d, and an `eden` that is running without
  its collector fires.
- **`PatchStateStopped` and `GuestStateStopped` now also fire for a
  collector that stops and leaves its file.** The entry below left this open:
  a stopped timer leaves its `.prom` file in the textfile directory,
  node_exporter re-serves its last values on every scrape, and the series
  never goes absent, so the rules saw nothing. Raised by Copilot in review of
  #1585. Each rule now has a second branch, `or`'d to the first, on
  `node_textfile_mtime_seconds` for its own file, as the lab's
  `PatchStateStopped` has had since #1544: `apt-patch-state.prom` older than
  two days against its daily timer, `guest-state.prom` older than an hour
  against its ten-minute one. The mtime series carries `instance`, which
  Alloy sets to the same hostname the collectors write into `host`, so
  `label_replace` copies one into the other and both branches alert under
  one label set. New promtool cases fire with the series present and the
  file frozen, and stay quiet with the file rewritten and an old file of
  another collector beside it. With the second branch removed the firing
  cases fail; with the regex loosened to `.*state\.prom` the quiet ones do.
- **`PatchStateStopped` and `GuestStateStopped` no longer clear themselves a
  day after a host's series disappears.** Both asked "did this host report in the day
  before the last six hours", so about 30 h after the last sample the left
  side emptied and the alert resolved with nothing recovered. Review of the
  lab's `ApplianceStateStopped` (#1580) found it in that rule, which had
  copied the form. Both now look back fourteen days, inside both
  Prometheuses' retention (30 d on the estate, 15 d in the lab), so they hold
  for two weeks or until the host reports again, and a host that never had
  the collector still stays quiet. A host retired on purpose now fires for
  those two weeks. New promtool cases fire at 3 d and 10 d and are quiet at
  16 d; with `[1d]` put back, the 3 d and 10 d cases fail. This covers a
  series that vanishes, not a timer that stops: a stopped timer leaves its
  `.prom` file, which is re-served on every scrape, so the series stays. The
  lab's `PatchStateStopped` has a second branch on the file's age for that;
  the two estate rules do not yet.
- **`SecurityUpdatesPending` went pending for `alexander`, and it is Ubuntu's
  phasing.** Three security updates appeared at the 08:01 UTC collection:
  `cloud-init`, `cloud-init-base` and `libgstreamer1.0-0`. `apt` lists all
  three, with Docker's and others, as "deferred due to phasing":
  `alexander` is outside the share of machines the rollout has reached, so
  unattended-upgrades leaves them, as it should. Nothing was forced. The rule
  fires only if they are still pending a week later.
- **`fenrir`'s cloud-init `sshd` drop-in is removed.**
  `50-cloud-init.conf`, 27 bytes reading `PasswordAuthentication yes`, had
  been overridden since 2026-11-17 by the `10-homelab.conf` drop-in, which
  `sshd` reads first. It was still what an audit without sudo would see, so
  `build-the-sensor-guest.md` §3 now removes it and checks that only the
  `10-` drop-in is left. cloud-init writes it once per instance; on `fenrir`
  it had kept its install date across four reboots.
- **The wall says when the dogs are due.** The last of the wall's five
  steps.
  - `wall_dogs.yaml` makes `sensor.wall_dogs`: when the dogs were last
    walked and fed, and how many hours each may go. No device knows this, so
    it is recorded by hand: two dashboard buttons, `Dogs walked` and
    `Dogs fed`, or an NFC tag labelled `wall_dog_walk` or `wall_dog_feed`
    and tapped with a phone. The newest of the two counts.
  - The context card *Dogs* shows while either is overdue, after packages
    and before the to-do list, in amber with how long ago each happened.
  - Both intervals start at 0, which means not tracked, so the card stays
    hidden until they are set in the UI. An Alexa routine was in the plan;
    this house does not expose Home Assistant to Alexa, so it is left out.

  Previewed at 1920x1080 against stubbed answers; it has not run against
  the real Home Assistant.

- **The wall shows what is playing, and how the backups stand.** The fourth
  of the wall's five steps.
  - `wall_media.yaml` makes `sensor.wall_media`: the title, artist and app of
    the first playing media player labelled `wall_media`. It is a context
    card, *Now playing*, after the to-do list and before the Hebrew word. No
    player is labelled yet, so it stays hidden.
  - Under "All quiet", the Alerts card now gives two lines from Prometheus
    in place of "Nothing is firing.". The first is the backups, the restore
    test and the off-site copy, each by its most overdue job against the
    allowance `install-timers.sh` gives it (`/api/q/backups`). The second
    is the security updates and reboots waiting (`/api/q/patches`). Both
    read series that already exist.
  - SSH failures and the IDS's findings are left out. They are Loki rules
    whose alerts go to Alertmanager, not to Prometheus's `ALERTS`, so the
    wall has no query that can read them. The same is true of every Loki
    alert: the wall's Alerts card shows Prometheus's alerts only.

  I previewed both at 1920x1080 against stubbed answers; neither has run
  against the real Prometheus or Home Assistant.

## 2026-11-18

- **The wall's context card gets its sources.** The third of the wall's
  five steps. Five new packages, each a `sensor.wall_*` behind its own
  `/api/ha/` handle, fill the card by precedence:
  - `wall_commute.yaml`: the live drive from home to the next event within
    three hours whose location looks like a place, through
    `waze_travel_time.get_travel_times`. It shows from an hour before it is
    time to leave, with five minutes to get out of the door. There is no fixed
    commute, so the calendar is the destination: only calendars labelled
    `wall_commute`, and none until one is. This is the first time the wall
    sends anything out of the house: that one location, to Waze.
  - `wall_shabbat.yaml`: candles, havdalah, parsha and Hebrew date from the
    Jewish Calendar integration, from six hours before candle lighting.
  - `wall_trash.yaml`: the next pickup from three helpers, from 16:00 the
    evening before. It needs no integration.
  - `wall_deliveries.yaml`: 17TRACK packages delivered today, ready for
    pickup or undelivered, by their labels, never their numbers.
  - `wall_todo.yaml`: the open items of the lists labelled `wall_todo`, the
    card's default before the Hebrew word.

  Each stays unavailable, and its card hidden, until its integration or
  helper is set up in the UI; none of them is yet. `docs/security.md` had
  said the wall shows two days of the schedule. It has shown seven since the
  first step, and now says so. I previewed each card at 1920x1080 against
  stubbed answers, alone and all at once. None of them has been run against
  the real Home Assistant.
- **`fenrir`'s leftover tool images are gone, and its runbook installs the
  weekly image prune.** "`fenrir`'s re-check with sudo finds nothing the audit
  could not see", below, left seven lint and validate images, about 928 MB,
  for the prune of 2026-11-23. They were removed today by image ID, after
  checking that no container used them; Docker now holds only the three
  images the sensor runs, with nothing reclaimable. A re-check of the
  runbook against the box found that `homelab-prune-images` was on `fenrir`
  only because a full installer run had once put it there: §4 installed the
  archive prune and patch state by name, and not it. §4 now installs it too,
  and `schedule-maintenance.md` names `fenrir` among the hosts it runs on.
- **`fenrir` checks hourly that it is still an appliance, the last of its
  audit's next steps.** "`fenrir` sheds the last of its audit's leftovers",
  below, left a drift check as the one step open. Now
  `homelab-appliance-state` reads, as root, what `build-the-sensor-guest.md`
  leaves, and writes one 0-or-1 per check, eleven in all, to the lab's
  Prometheus. The lab's `ApplianceCheckFailed` names a check that has failed
  on two hourly runs, and `ApplianceStateStopped` covers a collector that
  stops, for as long as it stays stopped.
  - **Measured first.** The allowlists are what `fenrir` held on the day:
    `sshd` and resolved and chrony on loopback, the sensor's Alloy on
    `127.0.0.1:12345`, `core24` and `snapd`, and Docker's and Ubuntu's apt
    sources. Listeners are exact pairs, loopback included, because the tools
    the audit found would most likely have listened on localhost only. The
    allowed keys' fingerprints stay on the guest, in
    `/etc/homelab/appliance-key-fingerprints`.
  - **A trap found while measuring.** An SSH session to `fenrir` still listed
    `atreus` in `lxd`, though `/etc/group` did not, because a process keeps
    the groups it started with. The groups check reads `id -nG atreus`,
    which asks the database.
  - **Proven.** Installed with `install-agent-collectors --only
    appliance-state`, the first run read 1 for all eleven. A throwaway key
    appended to `authorized_keys` was read at the next hourly run as
    `FAILED: keys`, and `keys` read 0 in the lab's Prometheus; the key was
    then removed. The two rules load on `alexander` at the next
    `make up STACK=lab`.
  - **What it does not do.** Whoever has root on `fenrir` can make every
    check read 1, and the lab's Prometheus pages no one (ADR-0020). It
    catches drift by accident, the kind the audit found. Letting one bit of
    it cross to the estate, as ADR-0088 lets a service's health cross, was
    not decided here.

  With this, every next step of `fenrir`'s audit of 2026-11-13 is done.
- **The wall's Home row reads the thermostat and the Litter-Robot.** The
  second of the wall's five steps. The row gains the hallway thermostat's
  temperature and humidity, and "heating" or "cooling" while it is, read
  from `climate.thermostat` at `/api/ha/thermostat`. The Litter-Robot
  appears in amber only when it wants something: a new `sensor.wall_litter`
  in `wall_house.yaml` says which, by `litter_robot.yaml`'s own thresholds.
  An unreadable Litter-Robot shows as `—`, not as nothing. Doors and windows
  share one item when all are shut, and a row too long for the screen drops
  the office lights, then the thermostat, never an amber item; warnings
  still too wide say how many instead of which. The mockup's front-door lock is left out: the house has no smart
  lock for it to read. Previewed at 1920x1080 against stubbed answers,
  quiet and with two openings and the Litter-Robot at once. Not yet run
  against the real Home Assistant.
- **The wall gets a week, a countdown and a context card.** The first of
  five steps that take the useful ideas from a denser mockup of the office
  wall without shrinking its text below what reads from the chair.
  `wall_calendar.yaml` now asks for seven days: today and tomorrow stay in
  full, the rest of the week shows below them in grey while the box has
  room, and the header counts down to the next timed event on a ring that
  turns amber inside fifteen minutes. A new `wall_weather.yaml` gives the
  header today's high and low, the next rain within six hours and the next
  sunrise or sunset, at `/api/ha/forecast`. The Power card's cell becomes a
  context card that shows one thing at a time by precedence, a Hebrew word
  of the day until its other sources arrive; the UPS's mains or battery,
  charge and runtime moved into `mjolnir`'s tile, which turns red on
  battery. Previewed at 1920x1080 in a browser against stubbed answers,
  including on battery with an alert firing. Not yet run against the real
  Home Assistant.
- **`fenrir` sheds the last of its audit's leftovers.** The audit of
  2026-11-13 listed, as its finding 10, `atreus` in `lxd` with no LXD
  installed, an idle `docker0` and the `hwctl` snap, and called them
  optional. "The sensor stack's memory limits are measured", below, left
  them open. Today `atreus` left `lxd`, and `hwctl` was removed with
  `--purge`; its socket, `snap.hwctl.hwctl-daemon.hwctl-socket`, had been
  listening as root. `snap list` now shows only `core24` and `snapd`.
  `docker0` stays, because the Docker daemon recreates it at every start.
  `build-the-sensor-guest.md` §3 now takes both out, so a rebuilt sensor does
  not carry them. Of the audit's next steps, a drift check for `fenrir` is the
  one left.
- **The sensor stack's memory limits are measured, and Zeek's halves to
  2048m.** The audit of 2026-11-13 asked for the bounds its compose comments
  said to re-derive after a fortnight. The lab's Prometheus keeps only the
  root cgroup for `fenrir`, so Zeek was read on the box.
  - **Alloy:** `process_resident_memory_bytes{job="fenrir-alloy"}` peaked at
    297 MiB over the 12 days of history, median 286. Its 1024m stays, now as
    a measurement.
  - **Zeek:** `VmHWM` was 286 MiB over the 25 h since the reboot of
    2026-11-17, 103 MiB of it anonymous. The days before are hidden in the
    guest's whole-host RSS, which the workstation tooling then on it held at
    about 1 GiB with spikes to 1.4. 2048m is about 7x rather than the estate's
    3.5x, because a day is thin, it held no attack exercise, and an OOM-kill
    only restarts Zeek with nothing alerting on it. The compose comment says
    to tighten it once a fortnight that includes an exercise has been read.

  Of the audit's next steps, this leaves a drift check for `fenrir`, and its
  finding 10's leftovers.
- **`fenrir`'s re-check with sudo finds nothing the audit could not see.**
  The audit of 2026-11-13 left a list "not checked without sudo, so these are
  skipped, not passed", and "`fenrir`'s audit of 2026-11-13 is closed on the
  box", filed under 2026-11-17, re-read only `sshd -T` from it. Read today:
  - **sudoers** is the distribution's own file, and `/etc/sudoers.d` holds
    only its `README`: no `NOPASSWD` rule, so sudo asks for `atreus`'s
    password.
  - **root's `authorized_keys`** is empty, 0 bytes. With `sshd` refusing root,
    root has no key path in.
  - **`/etc/shadow`**: `atreus` is the only account with a usable password,
    and none has an empty one.
  - **The firewall** is as the audit found it: `INPUT` accepts on IPv4 and
    IPv6, and the nft ruleset is Docker's own chains. `security.md`'s row for
    logging in to the sensor already says the source address stays open.
  - **Docker's disk** holds ten images, three in use. The other seven are the
    lint and validate tool images (markdownlint-cli2, OpenTofu, zizmor,
    Packer, editorconfig-checker, actionlint and ShellCheck), about 928 MB.
    They outlived the weekly prune of 2026-11-16 04:01 UTC, so the validation
    suite most likely ran on `fenrir` after it: workstation use the cleanup of
    2026-11-17 did not reach. The next weekly prune, on 2026-11-23, removes
    them.
  - **Without sudo**, the two other checks the audit skipped: `fenrir`'s three
    scrape jobs read `up` in the lab's Prometheus, and
    `scripts/vendor-ja4.sh --check` found the vendored tree byte for byte at
    its upstream commit.

  Still open from the audit: its finding 10's leftovers, `atreus` in `lxd`
  with no LXD installed, an idle `docker0` and the `hwctl` snap, which it
  called optional; and two of its next steps, a drift check or converge for
  `fenrir`, which today has neither, and re-deriving the sensor stack's memory
  bounds, which `stacks/sensor/compose.yaml` still marks as bounds rather than
  measurements.
- **`make up` now restarts Home Assistant, and the wall's alerts can no longer
  crowd out its calendar.**
  - **Home Assistant:** after the wall's house-and-calendar change deployed,
    `sensor.wall_today`, `sensor.wall_alarm` and
    `binary_sensor.wall_office_lights` did not exist until Home Assistant was
    restarted by hand. Its `packages/` directory is mounted whole, so a changed
    file is inside the container at once, and Home Assistant reads it only at
    start. `scripts/reload-config.sh` now restarts it on every `make up` of a
    stack that declares it, on the terms it already restarts Alloy.
  - **The wall's left column:** with 12 alerts firing, the Alerts panel took
    most of the column, its last row was cut in half, and Today showed two
    events. Alerts now take at most half the column and four rows, worst
    first, with "+N more". Both panels keep only the rows that fit. A
    `.more` line height of 1 overhung its box by 3 px, which read as overflow
    and emptied a panel; that is fixed too. Rendered against the pinned Caddy
    with 12, 2 and 0 alerts, Today held at least four events each time.

- **CI now checks that a guarded SOPS value is one render writes.**
  [#1566](https://github.com/Gerrrt/HomeLab/issues/1566) added the
  `${WALL_HA_TOKEN:?}` guard to `stacks/sensitive/compose.yaml` and a
  stand-in to `scripts/seed-validation-env.sh`, and
  [#1563](https://github.com/Gerrrt/HomeLab/issues/1563) added the key to
  `secrets/sensitive.sops.yaml`, but nothing added it to `COMPOSE_VARS` in
  `scripts/render-config.sh`. CI passed, because it validates against the
  seed's stand-ins and never runs render, and `make up STACK=sensitive` on
  `trinity` then stopped on "required variable WALL_HA_TOKEN is missing a
  value". [#1570](https://github.com/Gerrrt/HomeLab/issues/1570) added the
  line; its entry follows.
  - **The check:** `scripts/check_compose_vars.py` reads the guards from every
    `stacks/*/compose.yaml`, the top-level key names from every
    `secrets/*.sops.yaml` (plaintext in the encrypted file, so nothing is
    decrypted), `COMPOSE_VARS` and the seed's stand-ins. It fails on a guarded
    or seeded SOPS key missing from `COMPOSE_VARS`, a guarded SOPS key with no
    stand-in, and a `COMPOSE_VARS` entry that is no SOPS key. It runs in CI,
    `make validate` and `make check-compose-vars`, and its fixtures run in
    `scripts/self-tests.sh`.
  - **Proved on both sides of the fix:** on `main` at #1566 it fails and
    names `WALL_HA_TOKEN`; on #1570's head it passes, with 51 guarded SOPS
    values all rendered and seeded.

- **`make up STACK=sensitive` failed on `trinity` after the wall's house and
  calendar change: `required variable WALL_HA_TOKEN is missing a value`.**
  This corrects "The wall page reads the house and the family calendar from
  Home Assistant", below, which shipped without it. The token was in
  `secrets/sensitive.sops.yaml` (#1563), but `scripts/render-config.sh`
  writes to `.env` only the names in its `COMPOSE_VARS` list, and
  `WALL_HA_TOKEN` was not added there. CI did not catch it, because it
  validates against `seed-validation-env.sh`'s stand-in values rather than a
  render. It is now in the list. Every other `${VAR:?}` guard in a
  `compose.yaml` that names a SOPS key was checked against the list, and none
  is missing.

- **The wall page reads the house and the family calendar from Home
  Assistant.** Its header now shows the weather; a Today panel under the
  alerts lists today's and tomorrow's events; and its bottom row reads the
  Ring Alarm's mode, the four door contacts, the two window contacts and the
  office lights.
  - **How it reads them:** ten fixed `/api/ha/NAME` handles in the
    Caddyfile, each one `GET /api/states/<entity>`, with the token of HA's
    new non-admin `wall` user (`WALL_HA_TOKEN`, added by #1563).
  - **The calendar** is Google Calendar, added to HA through its own
    integration. A new package, `wall_calendar.yaml`, gathers today's and
    tomorrow's events into `sensor.wall_today` every five minutes. It reads
    the calendars labelled `wall_calendar`, or all of them when none is, so no
    calendar is named in the repository. Booted on Home Assistant 2026.11.1
    with its demo calendars: the sensor held both events, and with no
    calendar it read unavailable.
  - **Read-only by narrowing.** HA has no read-only role, so the narrowing
    in Caddy is the read-only part. `security.md` names the residual, which
    now includes the two-day schedule.
  - **No renames.** The alarm's and the office lights' own ids name the city
    and a person, so a second package, `wall_house.yaml`, finds them (the
    one alarm panel; any light whose id contains `office`) and the Caddyfile
    names only its two template entities.

- **`heimdall` drives the office television at 1080p, and the television
  stays on.** This completes the 2026-11-17 `heimdall` entry, which said
  the HDMI output, the kiosk and CEC were not yet verified.
  - **First light:** HDMI-A-1 `connected`, the wall page full-screen, the
    Pi at 49.9 °C with `throttled=0x0`.
  - **The mode came up at 1280 × 720.** The Changhong's EDID is a generic
    one ("DMTF", `CHHWJT*`, serial 1) that prefers 720p and also lists
    1080p. The `video=` boot line sets only the console; labwc takes its
    mode from `kanshi`, whose config was empty. A one-output profile now
    sets 1920 × 1080 at 60 Hz. It is sharp, nothing is cut off, and it
    survived a reboot (`build-heimdall.md` §5).
  - **The set has no HDMI-CEC.** Its manual never mentions it, and the
    Pi's probe allocated no logical address and found no topology. So
    neither path in ADR-0119 decision 5 works on this television:
    - CEC cannot reach it.
    - Turning the Pi's output off would leave it in standby, because the
      set switches itself off without a signal and nothing could wake it.

    It stays on day and night, which needs its Auto Sleep and Sleep timers Off.
    A smart plug or an infrared LED would be a purchase and an ADR of its
    own (`build-heimdall.md` §8).

- **Template `901` is rebuilt without networking in its initramfs, and its
  clones take no lease while they boot.** This completes "`eden` no longer
  asks for an address while it boots", below, which said `901` had not been
  rebuilt. `packer build -force -only='ubuntu.*'` on `phoenix` took 24 min
  31 s. The upgrade's autoremove took out the installer's `7.0.0-30` kernel
  first, so `no-initramfs-network.sh` rebuilt one image, `7.0.0-43`, and its
  `lsinitrd` check passed; the `dracut[E]` line for `dyn-netconf` came as
  expected. `scripts/packer-smoke.sh 901` then passed every check, `no DHCP
  before switch-root` among them. The clone's `.103` came from its own
  cloud-init DHCP after the switch, which the smoke test asks for.
  - **The build user:** the last provisioner's `userdel -f -r packer` printed
    "user packer is currently used by process 1392". With `-f` that is a
    warning, and the mail-spool line after it shows the delete went on, but
    `|| true` would have hidden a failure and nothing checked. The smoke test
    now fails a Linux clone that still has a `packer` user.
  - **Not changed:** guests cloned from the old `901` keep their old image.
    `eden`, the clone today's lease check found, already has its §2 step.
- **`eden` no longer asks for an address while it boots, and template `901`
  stops making guests that do.** `eden` was off when "Every 26.04 lab guest
  asked the lab's DHCP server for an address while it booted", below, was
  written. Read when it next started, its initramfs had leased `.106` from
  the pool on both boots of 2026-11-16 and `.101` at 05:10 UTC today. `eden`
  is not an ISO install but a clone of Packer template `901`, so the cause is
  in the template, and every later clone would have done the same.
  - **The template:** `packer/ubuntu/no-initramfs-network.sh` now runs after
    the upgrade. It writes the drop-in the hand-installed guests carry,
    rebuilds every initramfs, and fails the build if one still has
    networking. `901` has not been rebuilt with it yet.
  - **The smoke test:** `scripts/packer-smoke.sh` now fails a Linux clone whose
    journal shows DHCP before switch-root. Run against `eden` before the fix,
    its check read 2.
  - **`eden` itself:** `build-the-bloodhound-guest.md` §2 carries the step for
    a clone of an older `901`. Applied at 05:15 UTC, the reboot at 05:16
    showed no DHCP or networkd before switch-root, and `eth0` held only `.41`.
    `/srv/bloodhound-data` was mounted, all five BloodHound containers came
    back, and the rollback copy is deleted.
- **`alexander`, `odin` and `phoenix` no longer ask for an address while
  they boot.** This completes "Every 26.04 lab guest asked the lab's DHCP
  server for an address while it booted", below, which said the runbooks'
  step was not yet applied on any of the three. Each got §2's drop-in and a
  rebuilt initramfs, then one reboot. That also cleared a pending `libc6`
  reboot on `alexander`, waiting since 2026-11-13, and on `phoenix`:

  | Guest | Booted | Before switch-root | `ens18` | After |
  | --- | --- | --- | --- | --- |
  | `alexander` | 04:45 UTC | no DHCP, no networkd | `.40` only | the lab stack back, Loki ingesting, no target down |
  | `odin` | 04:51 UTC | no DHCP, no networkd | `.60` only | `/srv/soc-data` mounted, all seven SOC containers healthy |
  | `phoenix` | 04:58 UTC | no DHCP, no networkd | `.70` only | Alloy active, no failed units |

  The initramfs shrank from 63 MB to 36 MB on `alexander` and `odin` and to
  39 MB on `phoenix`. On `phoenix`, the one whose run was read here,
  `update-initramfs` printed a `dracut[E]` line for `dyn-netconf`, a module
  from `cloud-initramfs-dyn-netconf`, which all four 26.04 guests have from
  the ISO, `fenrir` included. It only configures the initramfs
  network, so the error is the omit working; the four runbooks now say so.
  All three rollback copies are deleted. Each guest keeps one older kernel,
  7.0.0-38 on `alexander` and `odin` and 7.0.0-42 on `phoenix`, whose
  initramfs still has networking. It boots only if chosen from GRUB's
  advanced menu, and it goes when that kernel is removed.

- **`fenrir`'s login from `10.0.30.110` was `Saruman`, on the evening it
  moved.** This answers what "`fenrir`'s audit of 2026-11-13 is closed on the
  box", filed under 2026-11-17, left open. `fenrir`'s journal records
  `Accepted publickey for atreus from 10.0.30.110` at 2026-11-08 03:06:31 UTC,
  with key `SHA256:7ai4…`. That is the ED25519 key in `Saruman`'s
  `/root/.ssh`. 03:06 UTC is the evening of 2026-11-07 in local time, the day
  "`Saruman` moved from `10.0.30.110` to `10.0.30.20`" is filed under. Every
  guest rebooted between 03:23 and 03:36 UTC, so `Saruman` still held `.110`
  at the time. The key is not among the two now in `fenrir`'s
  `authorized_keys`, so `Saruman`'s root no longer logs in there.

- **The socket proxy's fix holds on `prometheus` too.** Converge deployed
  #1560 there at 03:30 UTC, at `3da97bd`, and the running proxy carried both
  lines. Before it, Alloy logged `could not transfer logs` a steady 10 times
  an hour; from 03:31 to 04:08 it logged it 0 times. `alertmanager`,
  `prometheus` and `snmp-exporter` wrote nothing after 03:30, so their
  follows outlasted the old ten-minute limit three times over. The 20 errors
  at 03:30 were the restart cutting the old streams. Every
  `loki_write_dropped_entries_total` series read 0. This was the estate host
  the entry below said was not checked.

- **The socket proxy's log-follow fix holds on `fenrir`, and #1552 is
  closed.** This completes "The socket proxy closed quiet log follows every
  ten minutes", filed under 2026-11-17, which said the fix was not yet
  deployed or verified on `fenrir`. `make up STACK=sensor` ran from `main` at
  00:05 UTC, and the running proxy carried both #1560 lines. In the hour
  before, Alloy logged `could not transfer logs` 10 times. From 00:07 to
  00:31 it logged it 0 times, while `sensor-zeek`, silent since 2026-11-17
  22:33, held its follow open past the old ten-minute limit more than twice.
  Every `loki_write_dropped_entries_total` series read 0. The proxy logs
  `missing timeouts for backend 'docker-events'`, which is upstream's own
  `timeout server 0` on that backend, already in the config before #1560. The
  watch was 24 minutes, not the hour #1552 proposed, and no estate host was
  checked.

- **Every 26.04 lab guest asked the lab's DHCP server for an address while it
  booted, and their runbooks now stop it.** This answers the question left
  open by "`fenrir`'s capture NIC speaks while it boots", filed under
  2026-11-17: whether the `ens18` lease `fenrir`'s initramfs took happens on
  every 26.04 guest built from the ISO. It does. Each guest's own journal, read
  for its last four boots:
  - **`alexander`** leased `.100` three times and then `.101` from the
    `.100–.200` pool.
  - **`odin`** leased `.101`, `.101`, `.102` and `.115` from the pool.
  - **`phoenix`** was answered with `.70` every time. That is its own address,
    from the reservation `build-the-jumpbox.md` §3 maps to its MAC, so it took
    no pool address, but it still asked.
  - **`eden`** was off and was not read.

  All three run dracut 110 with no `dracut.conf.d` file, so dracut's
  catch-all `zzzz-dracut-default.network` ran DHCP on `ens18` in the
  initramfs. Each lease lasted until switch-root, about seven seconds; now
  each guest holds only its static address. `build-the-lab-guest.md`,
  `build-the-soc-guest.md` and `build-the-jumpbox.md` §2 each now leave
  networking out of the initramfs, with the drop-in `fenrir` already has. The
  proof is a boot whose journal shows no DHCP before switch-root; the check
  reads 2 on `alexander` today. Not yet applied on any of the three.

## 2026-11-17

- **The wall page is live on `heimdall`.** `morpheus` has the `wall` host
  override and `trinity` serves `wall.matrix.elysium`. `/api/q/alerts`
  answered from Hicks, and the kiosk now opens the wall page instead of
  Glance's Homelab page. The `wall` blackbox probe, committed commented out
  with the page, is enabled.

- **`fenrir`'s audit of 2026-11-13 is closed on the box.** This completes
  three entries of the same day, "`fenrir` is an appliance", "`fenrir`'s
  capture NIC speaks while it boots" and "`fenrir` never reported its patch
  state", each of which said the step was not yet applied there. All of them
  were applied on 2026-11-17:
  - **`sshd`.** `build-the-sensor-guest.md` §3's drop-in, `10-homelab.conf`,
    is in place, and `sshd -T` read `no` for password, keyboard-interactive,
    root login and X11 forwarding, with `allowusers atreus`.
    `authorized_keys` went from 20 lines, 18 of them imported from GitHub, to
    the two keys that had logged in.
  - **The libc6 reboot**, pending since the audit. `reboot-required` is gone.
  - **The silent capture NIC.** The reboot ran under `tcpdump -Q in` on
    `tap190i1` from `Saruman`, which captured nothing. Afterwards `ens19`'s
    `tx_packets` read 0 and its `disable_ipv6` 1.
  - **The collectors** were re-run, and `apt-patch-state.prom` is written. A
    `thin-pool-state` collector installed by mistake in the same run was
    removed; it belongs on `Saruman`.
  - **The workstation tooling** went: the dotfiles, the `gh` login, mise with
    Go and node, atuin, zsh, the 1Password and charm apt sources, and Claude
    Code. A Claude Code session started at the reboot outlived its deleted
    files, still running its npm MCP servers with connections to the
    internet, until it was ended by hand. After that the desktop app's saved
    SSH connection for `fenrir` redeployed its remote server three times in
    seven minutes, until the connection was deleted. The read that evening
    found no user service beyond the distribution's, no TCP connection on
    the host's own sockets but inbound SSH from Hicks (the sensor's Alloy,
    in its container's namespace, still pushes to `alexander` as designed),
    and 180 MB in `$HOME`, down from 4.8 GB, nearly all of it
    the checkout, which is at `main`.

  `security.md`'s two rows for the sensor now read closed. Still open from
  the audit: the source of its login from `10.0.30.110` on 2026-11-08, which
  was not identified; the socket proxy's fix for Alloy re-sending a quiet
  container's last line, entered below, which is not yet deployed or
  verified on `fenrir` ([#1552](https://github.com/Gerrrt/HomeLab/issues/1552)); and
  whether the other 26.04 lab guests take a pool lease at boot, as `fenrir`
  did.

- **The socket proxy closed quiet log follows every ten minutes, and the lab
  now alerts when an agent drops log lines.** `loki.source.docker` follows
  each container's `/logs?follow=1` through docker-socket-proxy, and the
  repository's `haproxy.cfg` inherited upstream's `timeout client 10m` and
  `timeout server 10m`. A container that wrote nothing for ten minutes had its
  follow closed. Alloy reconnected from its saved position, got the last line
  again and shipped it again. On `fenrir` that was `sensor-zeek`'s last line,
  from 2026-11-09 06:26:34. From 2026-11-16 it was seven days old, and Loki
  refused every copy: 1363 entries in
  `loki_write_dropped_entries_total{reason="ingester_error"}`, with no alert,
  because the lab's Prometheus had no rule on that counter
  ([#1552](https://github.com/Gerrrt/HomeLab/issues/1552)).
  - **The fix lifts both timeouts for the log path only.** The pinned image
    runs HAProxy 3.4.2, which has `http-request set-timeout client`, but its
    manual says the value "must be non-null". So the client side gets `24d`,
    just under HAProxy's longest timer, not 0. `set-timeout server` needs a
    section with backend capabilities, and the frontend has none, so the path
    is routed to upstream's `docker-events` backend, whose only difference is
    `timeout server 0`. The routing is a second `homelab` block, and
    `check_socket_proxy.sh`'s drift check now expects two.
  - **`check_socket_proxy.sh` proves it** on a copy of the config with the
    idle timeouts cut to 5 seconds: a follow on a quiet container must still
    be open after 20, and without the two lines the same follow must close.
  - **`LogEntriesDropped` is in `lab.rules.yaml`**, with the estate's
    expression and `for: 1h`, and a firing test of `fenrir`'s shape.

  Not yet deployed or verified on `fenrir`: that needs `make up STACK=sensor`
  and an hour with no recurring `could not transfer logs` for a quiet
  container and a flat dropped counter. Recreating a container clears one
  instance of this; it does not fix the cause.

- **The office wall page is in the sensitive stack**
  ([ADR-0119](adr/0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md)).
  `stacks/sensitive/wall/` holds static HTML, CSS and JS in the Tokyo Night
  look of the operator's mockup, trimmed from about 18 cards to six panels
  and sized for the office television at seven feet.
  - **Behind it:** Caddy serves the page at `wall.matrix.elysium` and answers
    eight fixed Prometheus questions with the reader token added
    server-side. The page picks a name, never a query, and only GET and HEAD
    pass. That was checked against the pinned Caddy and a stand-in upstream:
    `?query=up` ignored, POST 405 before upstream, `/api/v1/query` 404.
  - **When it does not know, it says so:** with Prometheus unreachable or
    Watchdog silent it shows that in red instead of "All quiet", and each
    source's age is in the status bar.
  - **The household half** (calendar, weather, the house) comes through Home
    Assistant in a later change.
  - **Not live yet:** the name needs a host override on `morpheus`, and the
    blackbox probe is committed commented out until it answers.
- **`security.md` and `firewall-claims.yaml` no longer say that #353 owns
  whether IPv6 is carried.** #353 closed on 2026-09-07 with that question
  settled: pfSense carries no IPv6 inside, as `security.md` already records.
  Both now say it was settled. The open v6 question, the eeros' Thread
  advertisements on Hicks, is
  [#1554](https://github.com/Gerrrt/HomeLab/issues/1554).
- **`heimdall`, the office wall dashboard, is on Hicks at `10.0.50.15`**
  ([ADR-0119](adr/0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md),
  [`build-heimdall.md`](runbooks/build-heimdall.md)). A Raspberry Pi 5 drives
  the 40" television mounted in the office on 2026-10-31. It holds no
  credentials and shows pages served by `trinity`: Glance's Homelab page until
  the wall page is built.
  - **Read from the Pi first:** Raspberry Pi OS 13 with its own desktop,
    47.7 °C at idle with no throttling, and −45 dBm on 5 GHz through the
    basement eero.
  - **SSH accepted passwords as shipped.** It is key-only now, with root
    login off, and unattended-upgrades is installed.
  - **A Kea reservation and a second Winterfell pass into Hicks,**
    `10.0.99.20 → 10.0.50.15:9100/tcp`, after ADR-0112's echo pass to the
    eeros. `curl` from `prometheus` read the exporter the same day, and
    `targets/node.yaml` scrapes it as `role: display`.
  - **`InstanceDown` does not page for it.** The rule now excludes
    `role="display"`, with a unit test for the quiet case. A dead screen shows
    itself to anyone in the room.
  - **The name was free.** ADR-0102 gave `heimdall` to a Pi on Skids that
    ADR-0109 dropped and that was never bought.
  - **Not yet verified:** the HDMI output, the kiosk on the screen, and
    whether the television obeys HDMI-CEC. The cable had not arrived.
  - **Seen on the way:** the Pi took an IPv6 address on Hicks from a router
    advertisement. That was the eeros acting as Thread border routers, as the
    entry below records. The decision is
    [#1554](https://github.com/Gerrrt/HomeLab/issues/1554).
- **Hicks hosts were being offered IPv6, by the eeros and not by pfSense.**
  `security.md` said that nothing inside the estate is offered IPv6. The
  measurement behind that ([#353](https://github.com/Gerrrt/HomeLab/issues/353),
  2026-09-07) was of `morpheus` only, and for `morpheus` it still holds. A
  Raspberry Pi 5 on Hicks held a SLAAC address in a ULA /64. `rdisc6` traced it
  to the three eero Pro 6Es on Hicks (OUIs `9c:57:bc`, `fc:3f:a6`), acting as
  Thread border routers. Each advertises the on-link ULA prefix, a
  route-information option for its Thread mesh's ULA prefix, and router
  lifetime 0, so no v6 default route. The Pi ignored the route option (Linux
  default); macOS, iOS and Windows hosts install it. Nothing crosses the
  firewall. `security.md` and `network.md`'s Hicks notes now say so.
  Whether the eeros keep doing it, and whether their Thread mesh is shared
  with Skids, is
  [#1554](https://github.com/Gerrrt/HomeLab/issues/1554).

- **`fenrir`'s capture NIC speaks while it boots, and its runbook now
  silences it.** This corrects "`fenrir`'s 8% capture loss was GRO
  reordering", filed under 2026-10-01. That entry put the nine packets
  `ens19` had sent down to an IPv6 link-local address in the initramfs. A
  capture on `tap190i1` from `Saruman`, across a reboot, found more than that:
  - **In the initramfs**, dracut's catch-all `zzzz-dracut-default.network`
    sent a DHCPv4 Discover from `ens19`, carrying its MAC and the hostname
    `fenrir`, plus IPv6 duplicate-address detection and multicast listener
    reports. The same file took a lease for `ens18`, `10.0.30.116`, from the
    lab pool, before the static `.90` applied.
  - **Just after switch-root**, networkd brought `ens19` up and it gained an
    IPv6 link-local address for a moment, sending three more listener
    reports before netplan's `link-local: []` removed it.

  Nine frames in all, the same count the NIC showed before this reboot. They
  reach nothing, because `vmbr1` has no other port and no address.
  `build-the-sensor-guest.md` §3 now leaves networking out of the initramfs
  and sets `disable_ipv6` on `ens19` through `sysctl.d`, and proves it with
  the same capture and `tx_packets` at 0. Not yet applied on `fenrir`. The
  `ens18` lease probably happens on every 26.04 guest built from the ISO,
  which has not been checked.

- **`fenrir` never reported its patch state, and its runbook now installs
  the collector.** `build-the-sensor-guest.md` §4 installed only the archive
  prune, so `apt-patch-state.prom` was never written there. The lab's
  `RebootRequired` and `SecurityUpdatesPending` therefore could not see the
  sensor, and `PatchStateStopped` fires only for a guest that was reporting.
  A libc6 upgrade has wanted a reboot since 2026-11-13, found by that day's
  audit and by nothing else. §4 now runs `--only patch-state` after the
  prune. The collector is not yet installed on `fenrir`.

- **`fenrir` is an appliance.** The audit of 2026-11-13 found the sensor also
  used as a workstation: dotfiles, a stored Claude Code login with npm MCP
  servers holding internet connections, a `gh` token that no longer worked,
  the 1Password CLI, Go, `build-essential` and about 30 hand-installed tools,
  4.8 GB in `$HOME`. The repository named none of it. The decision is that it
  goes: the guest sees every frame on `Saruman`'s lab bridge, and taking it
  should yield that traffic and nothing more. `build-the-sensor-guest.md` §0
  and `docs/security.md`'s threat model now say so. Removing the tooling from
  `fenrir` has not happened yet; until it has, the threat model's row says the
  running state is the old one.

## 2026-11-16

- **The six domain guests run Wazuh 4.14.10 and Velociraptor 0.77.3,
  matching `odin`'s servers.** This completes the entry below that pinned
  them ([#1545](https://github.com/Gerrrt/HomeLab/pull/1545)), which
  recorded the pins, not the deploy. `ansible-playbook lab-domain.yml --tags
  soc` ran from `phoenix` on a `main` with #1545 merged.
  - **Wazuh.** Afterwards `agent_control -i` on the manager reported
    `Wazuh v4.14.10` for all seven agents: the six and `garuda`.
  - **Velociraptor.** The server's client index then showed 0.77.3 for
    four of the six, and for `garuda`. `bahamut` and `leviathan` still
    showed 0.77.2, although each had the new product code installed, a
    0.77.3 `Velociraptor.exe` and the service running. The index had not caught
    up with the upgrade. Restarting their Velociraptor service brought both
    to 0.77.3, and all seven clients now report it.
  - **A lesson for the next bump.** Read the server's client index after an
    upgrade. Where it lags, check the installed binary before reinstalling.

- **A leftover Velociraptor administrator on `odin` is removed.** The user
  `claude-cleanup`, with the `administrator` role, had been created on
  2026-10-10. Nothing in this repository named it, and no server collection
  had been run by it. It was deleted through the running server with
  `user_delete()`, using a temporary API client that deleted itself in the
  same query. Both ACL files were then removed. Velociraptor now has the
  users `admin` and `gerrrt`, and the server's own identity.

- **The six domain guests' SOC agents are pinned to the servers' versions,
  and `odin` serves the new MSIs ([#1439](https://github.com/Gerrrt/HomeLab/issues/1439)).**
  `roles/soc_agents` moves Wazuh from 4.14.7 to 4.14.10, the manager's
  version. Velociraptor moves from 0.77.2 to 0.77.3, the server's. Each
  version moved with its product code and sha256.
  - **Wazuh.** The MSI from `packages.wazuh.com` matched the vendor's
    published sha512 before its sha256 was pinned.
  - **Velociraptor.** The 0.77.3 server repacked its client with
    *Server.Utils.CreateMSI* (flow `F.DBTN9J4BJ6R3M`). The base MSI it
    downloaded matched the sha256 digest GitHub publishes for the
    `v0.77.3` release, and the repack's own hash is the pin.
  - **ProductCodes.** Each was read with `msiinfo` (msitools). The same read
    of the 0.77.2 MSI gave the code already pinned, which checks the method.
  - **Running CreateMSI without the GUI.** It needed a temporary
    `administrator,api` API client inside `soc-velociraptor`, called over its
    loopback API. That client was then removed with `user_delete()`, and its
    ACL file deleted.
  - **Staging.** `stage-agent-msis.sh` ran as root in a throwaway container
    holding the docker socket, because `barnabas` has no passwordless sudo.
    It passed all four checks. Port 8448 now serves
    `wazuh-agent-4.14.10.msi` and `velociraptor-client-0.77.3.msi` in place
    of the old pair.
  - **Not yet on the six.** They still run the old agents until
    `--tags soc` runs from `phoenix`. The role reads each new product code
    as not installed, and installs the new MSI over the old one.
  - **A stale comment.** `stacks/soc/compose.yaml` said the Velociraptor
    image was 0.77.2. It now names no version.

- **`odin`'s system journal has a gap from 2026-11-14 00:45 to 2026-11-16
  20:58 UTC, and the audit caused it.** During the 2026-11-13 audit of
  `odin`, a full `make validate` pulled every stack's images (about 23 GB) and
  filled the 46 GB root disk to 100% at 00:45 on 2026-11-14. The images were
  pruned within the hour, but journald stopped writing
  `/var/log/journal` at the failed write and did not resume. What it held in
  memory after that was lost at the reboot on 2026-11-16 20:58. rsyslog
  recovered on its own, so `/var/log/syslog` and `/var/log/auth.log` cover the
  window, and Alloy shipped them to Loki. Wazuh's alerts were unaffected: the
  manager logged no write errors. CLAUDE.md has since said to check
  `df -h /` before a full `make validate`, after the same thing happened on
  `eden`. After a disk fills, check `journalctl --header` for an ONLINE
  `system.journal`; `systemctl restart systemd-journald` brings back a journal
  that stopped.
- **The lab now alerts on its guests' patch state.** `odin`'s
  `homelab-patch-state` timer writes `homelab_reboot_required` and
  `homelab_apt_security_upgrades_pending`, and Alloy ships them to `alexander`.
  But `RebootRequired`, `SecurityUpdatesPending` and `PatchStateStopped`
  existed only in `stacks/observability`, whose Prometheus never sees a lab
  guest. So `odin` carried a libc6 reboot from 2026-11-13 with nothing saying
  so, and the audit found it by hand. `lab.rules.yaml` gains the three rules,
  with the estate's names and windows (22 rules now), and
  `lab.test.yaml` gains a firing and a quiet case for each. `PatchStateStopped`
  also fires when `apt-patch-state.prom` has not been rewritten in two days,
  because a dead collector leaves the file and Alloy keeps serving it, so
  the series alone never goes absent (raised in review). The estate's copy
  of the rule in `host.rules.yaml` has the same blind spot. They show in the
  lab's Grafana, as everything there does; nothing pages (ADR-0020). Live on
  `alexander` once it next runs `make up STACK=lab`.

- **#1542 is deployed on `odin`: the indexer runs with 3 GiB of heap.** This
  completes the entry below, *ADR-0118: the Wazuh indexer gets 3 GiB of heap*,
  which records the change, not the deploy. `make up STACK=soc` ran at 19:16
  UTC from a `main` at #1542 and recreated only the indexer; the mounted-config
  and container-health checks passed for all seven services. Afterwards
  `_nodes/stats/jvm` read a heap maximum of 3 GiB at 15% used, and the
  container used 3.44 of its 4.5 GiB. The cluster was green at 40 shards with
  none unassigned, today's alert index took 28 documents in a minute, and all
  seven agents were active in Wazuh and connected to Velociraptor. The new
  alert line of 68 is not live yet: `alexander` evaluates the rules from its
  own checkout, and still fires above 45 until it next runs `make up
  STACK=lab`.
- **`odin`'s SSH keys and Velociraptor datastore tidied.** Finishing the
  2026-11-13 audit, `barnabas`'s `authorized_keys` on `odin` went from 18 lines
  to the 3 keys that had logged in since the build: one used from Hicks and
  `laptop-02`, one from `desktop-02`, and the hypervisor's. Fourteen imported GitHub keys had never been used, and
  one line was a duplicate. `odin`'s own key pair, which nothing used, was
  deleted. In Velociraptor, eight client directories left over from enrolment
  on 2026-09-27 and 2026-10-07, which were in no client index and invisible in
  the GUI, were removed. Seven clients stayed connected.

- **ADR-0118: the Wazuh indexer gets 3 GiB of heap.** The audit of `odin`
  re-derived ADR-0030's shard budget. The non-alert families take about 30
  shards, not 15, so thirty days of alerts need about 60 against a budget of
  about 50 and an alert line of 45. The heap goes from 2 to 3 GiB, which buys
  about 75 shards. The indexer's `mem_limit` goes from 3.5 to 4.5 GiB, and
  `WazuhIndexerShardBudgetNearlySpent` from above 45 to above 68. ADR-0030
  gains a note, and `stacks/scratch` keeps 2 GiB. `promtool test rules` passed
  in the lab's pinned Prometheus image. This records the change, not the
  deploy: `odin`'s indexer still runs with 2 GiB.

- **`stacks/soc` and its runbook agree with `odin` again.** Six things the
  2026-11-13 audit of `odin` found written down wrong are corrected:
  - the stack README said the guest has 8 GiB; it has 16, as
    `build-the-soc-guest.md` §0 decides;
  - the README said nothing here had been deployed;
  - the README counted seven rules; `soc.rules.yaml` holds twelve for Wazuh;
  - the runbook booted the 24.04 ISO; `odin` was installed from 26.04.1;
  - the runbook cloned into `~/HomeLab`; `odin`, like `alexander`, uses
    `~/code/Gerrrt/HomeLab`;
  - `compose.yaml` said `BIND_ADDR` narrows the published ports to `odin`'s
    address, but `.env.example` leaves it at `0.0.0.0`, which on a
    single-homed guest is the same segment.

  §9's indexer commands, and the scratch investigation's copy of one, now
  pass the admin certificate as an array, so they also run in `zsh`. That
  shell had refused them during the 2026-11-16 deploy. And the unused Docker
  network `soc_default`, left over from the first `up` on 2026-09-27, was
  removed from `odin`.

- **#1539 is applied on `odin`: its `sshd` takes keys only.** This completes
  the entry below, *`odin`'s sshd is written down as keys only*, which
  records the change, not the deploy. At 17:57 UTC `build-the-soc-guest.md`
  §2 wrote `/etc/ssh/sshd_config.d/10-homelab.conf`, `sshd -t` passed and
  `ssh` reloaded. `sshd -T` then read `no` for `passwordauthentication`,
  `kbdinteractiveauthentication`, `permitrootlogin` and `x11forwarding`. A
  probe offering no credentials, which before had been answered with
  `publickey,password`, was answered with `publickey` alone. §2's two probes
  were then run from Hicks: at 17:59 the password login was refused with
  `Permission denied (publickey)`, and the key login was accepted.
  `security.md`'s row now reads closed.

- **`odin`'s sshd is written down as keys only.** The 2026-11-13 audit of
  `odin` found `sshd` offering passwords, and `sshd -T` with sudo on
  2026-11-15 read `passwordauthentication yes` and `x11forwarding yes`.
  Both are what the installer's OpenSSH ships, and nothing in this
  repository said otherwise for `odin`. `build-the-soc-guest.md` §2 now
  writes `10-homelab.conf`, as `alexander`'s §2 does, with password,
  keyboard-interactive and root logins off and X11 forwarding off. §10 checks
  it, and `security.md` has a row for it. Every SSH login to `odin` in its
  journal since the build was by key. This records the change, not the
  deploy: the step has not run on `odin`.

- **`eden`'s first collection, and how it was really done.** The rebuilt
  guest held an empty graph (1 node, 0 edges) until a SharpHound run was
  ingested on 2026-11-16: 370 nodes and 3,914 edges — 48 users, 73 groups,
  the 6 domain computers, 14 OUs, 5 GPOs and the domain. `build-the-bloodhound-guest.md`
  §7 now records the three things the run hit, none of which the old three-line
  step mentioned:
  - **Collected from `carbuncle` as `AD\acooper`**, a population user
    (#449) whose password `population-credentials.yml` prints on `phoenix`,
    signed in at the console because a plain user is not in *Remote Desktop
    Users*.
  - **Defender quarantines SharpHound through AMSI**, as the assembly loads,
    so a folder exclusion does not help; a process exclusion or turning
    real-time protection off for the run in the Windows Security UI does. The
    detection was left in place: SharpHound caught on a workstation, logged
    against the user, is the SOC event #266 is built to raise.
  - **The network collectors cannot work here.** `bloodhound-ce-python` and
    `netexec` both authenticate as `acooper`, but the DCs enforce LDAP signing
    and have no LDAPS certificate (the lab runs no AD CS): signing refuses
    plain LDAP and `636` has no cert, so neither collects. SharpHound on a
    domain host is the only path, because the Windows LDAP client signs and
    seals over `389`. The zip was carried to a Hicks workstation to upload,
    since the UI answers Hicks alone.

- **No clone of template 901 puts its user in `lxd`.** A second live
  re-check of `eden` found `garnet` in the `lxd` group, from the default
  user groups in Ubuntu's `/etc/cloud/cloud.cfg`. LXD is not installed on
  any clone, so it granted nothing, but it was not chosen. `garnet` was taken
  out of the group on `eden`, and `eden`'s `cloud.cfg` edited to match. The
  Ubuntu build now removes `lxd` from those groups after its upgrade and
  fails if it is still there. `cloud.cfg` is a conffile, so unattended
  upgrades keep the change; a hand-run `apt full-upgrade` asks before
  replacing it. Not built yet: 901 has it from its next Ubuntu build. The
  same check found 915 MB of linter images, pulled to `eden` by this day's
  `lint.sh` runs through its Docker fallback, and two empty anonymous Postgres
  volumes from the 2026-11-14 `make validate`. Both were removed. Every
  audit finding held on the box after the 09:36 reboot.

- **Template 901 is rebuilt without `autoinstall` on its kernel line.** This
  completes *Template 901 takes `autoinstall` off the kernel line* below,
  which left it not built. The Ubuntu build ran from `phoenix` on main after
  #1534, in 18 min 42 s. `prune.sh` purged the eight services again, and its
  checks for them, for `crashkernel=` and for `autoinstall` in `grub.cfg` all
  passed. Four upgrades were deferred by Ubuntu's phasing and are left to
  each clone's unattended upgrades. `scripts/packer-smoke.sh 901` passed. A
  clone of 901 now needs none of `eden`'s by-hand fixes. `eden` was rebooted
  at 09:36 UTC the same day: `/proc/cmdline` ends in `ro`, with neither
  `autoinstall` nor `crashkernel=`, no unit failed, and all five containers
  came back, `app-db` and `ui-proxy` healthy.

- **`eden` is in OpenTofu's state, and #1443 is done.** The first
  untargeted `tofu -chdir=tofu plan` on `phoenix` since the 2026-11-12
  rebuild refreshed every guest, `eden` (141) and `ragnarok` (130) among
  them, and said *No changes*. So the replace that rebuilt `eden` went through
  the pipeline, and plans no longer need `-target` to step around it.
  `ragnarok`'s half was done on 2026-11-12 under #1464, and proved by
  `finish-attack-vm.sh`. The roadmap entry and the one-time step in
  `deploy-merged-changes.md` leave. `build-the-bloodhound-guest.md` §1 now
  rebuilds `eden` with `-replace` instead of the import, which has been
  done. A rebuild still loses the graph and the key, as ADR-0081 accepts.

- **Correction: `eden`'s admin password was not changed until 08:43 UTC on
  2026-11-16, and is now.** This corrects the entry below, *`eden`'s admin
  password changed, and X11 forwarding turned off by hand*, which said it had
  been changed in the UI. A live check found the `admin` row of
  `auth_secrets` still as created at 03:28 on 2026-11-13, and BloodHound's
  audit log showing no password change and no activity at all after
  05:25 on 2026-11-15. The change was made again and checked in the database:
  `UpdateAuthSecret` succeeded at 08:43:33, and the new secret expires on
  2027-02-14. BloodHound expires a password after 90 days, so the next change
  is due by then. Checking the database, not the UI, is what tells.

- **Template 901 takes `autoinstall` off the kernel line.** Subiquity copies
  what follows `---` in the boot command into `GRUB_CMDLINE_LINUX_DEFAULT`, so
  every clone, `eden` included, booted with `autoinstall`. It does nothing on
  an installed system. `packer/ubuntu/prune.sh` now clears it before
  regenerating GRUB, and fails the build if it is still in `grub.cfg`. On
  `eden` it was cleared by hand the same way; it takes effect at the next
  boot, as does the crash-kernel reservation the purge below dropped, since
  `eden` had not rebooted since 2026-11-12. Not built yet: the 901 rebuilt
  earlier today still carries it.

- **A wiki drift check that cannot run now alerts**
  ([#1531](https://github.com/Gerrrt/HomeLab/issues/1531)). On 2026-11-15
  the run on `oracle` failed at the wiki fetch, exit 128. The checker never
  started, and nothing alerted: `DriftCheckStopped` reads only the timestamp,
  and the collector writes it whatever the run found. The next run, at 06:40
  UTC on 2026-11-16, passed all 16 claims, and the cause is not known.
  `DriftCheckFailing` fires on an exit of 2 or higher, an unreadable claim or
  a checker that did not start. Exit 1 is left out: drift files its own wiki
  issue. It is the 164th Prometheus rule, with three promtool tests.
  - **Four stale current-state lines, from the same audit of `oracle`.**
    `fit-the-ups-battery.md` and `security.md` still had `oracle`'s cell as
    the original at 72 % with its runtime never measured. It was replaced and
    measured on 2026-09-29. `schedule-maintenance.md` said `patch-state` would
    need shipping to `oracle`, which the agent installer already does.
    `deploy-merged-changes.md` §6 ran `oracle`'s agent deploy from the Mac,
    which cannot decrypt its token. It now runs from `prometheus`.
  - **`observability.md` said forty-one rules in `host.rules.yaml`.** There
    were sixty and are now sixty-one. `check_docs.py` checks the totals, not
    that number.

- **Template 901 is rebuilt with both of `eden`'s fixes.** The Ubuntu build
  of `build-the-lab-templates.md` §4 ran from `phoenix` on main after #1525,
  in 19 min 40 s. `prune.sh` purged all eight services, and the
  `ubuntu-server` and `ubuntu-server-minimal` metapackages with them, and its
  own checks passed. The `autoremove` after the upgrade then took only what
  the eight had pulled in, among them `kexec-tools`, `makedumpfile`, `upower`
  and `usbmuxd`, and the installer's 7.0.0-30 kernel. So the template ships
  one kernel, 7.0.0-43. The X11 drop-in was written in the same build.
  `scripts/packer-smoke.sh 901` passed: a full clone took cloud-init's user,
  key and DHCP address, reported it through the agent and accepted
  `phoenix`'s key, and was destroyed. The smoke test reads neither the
  package list nor `sshd -T` on the clone: the purge rests on `prune.sh`'s
  own check, and the X11 drop-in is written by the build but checked by
  nothing yet. `eden` was not re-cloned and keeps its by-hand fixes. This completes
  three entries below that left the rebuild to come: *Template 901 purges
  the services `eden` had removed by hand*, *`eden`'s admin password
  changed, and X11 forwarding turned off by hand*, and *`eden` no longer
  runs the Ubuntu template's unused services*. A new clone of 901 needs
  neither fix by hand.

- **`deploy-agent.sh` says why it could not decrypt a host's token.**
  From a checkout with no `sops` on the path, or with no age key, it used to
  report `no agent token for <host>: add INGEST_TOKEN_<HOST> to
  secrets/observability.sops.yaml`, even when the token was already there.
  That sent the 2026-11-16 redeploy of `oracle`'s agent from a workstation
  looking for a missing token. It now says that `sops` is missing, or that
  the file would not decrypt (below the decrypt error from `secrets-env.sh`),
  and points to the monitoring host's checkout or to exported tokens. The
  "add the token" message is kept for a file that decrypts and has no key
  for that host. `oracle`'s agent was redeployed from `prometheus` the same
  day and is on the version in `stacks/observability/compose.yaml`; Prometheus
  and Loki both had its data after the deploy.

- **Template 901 purges the services `eden` had removed by hand.**
  `packer/ubuntu/prune.sh` runs first in the Ubuntu build and purges
  `open-vm-tools`, `modemmanager`, `snapd`, `thermald`, `multipath-tools`,
  `open-iscsi`, `kdump-tools` and `udisks2`, after marking the
  `ubuntu-server` metapackages' other dependencies manual so a later
  `apt autoremove` cannot take them. It regenerates GRUB without the
  crash-kernel reservation and fails the build if any of the eight, or
  `crashkernel=`, is left. This completes the entry below, *`eden` no longer
  runs the Ubuntu template's unused services*, which left the template as it
  was. Not built yet: 901 has both fixes once `build-the-lab-templates.md`
  §4's Ubuntu build runs from `phoenix`. Tested on `eden`, where it found
  nothing left to purge and passed its own checks.

- **`oracle`'s untracked layer is cleared, and its root volume is grown.**
  These are the host-side follow-ups to the 2026-11-13 audit, run by hand.
  - **The disk.** The root LV went from 100 GB to 250 GB with
    `lvextend -r`, which gives 176 GB free. The audit had found 36 GB free,
    about ten weeks before ADR-0064's 15 GiB guard would stop the library
    copy.
  - **Purged.** Suricata had been enabled since 2026-08-12 but listened on an
    `eth0` the host does not have. Its logrotate postrotate script failed
    every night. dma, with its stored mail credentials, and snapd's leftover
    configuration were purged too. The stale `snap-*` units were removed, as
    was the snap-confine AppArmor profile that failed `apparmor.service` at
    boot. `systemctl --failed` is empty. The snapd purge also removed two
    snaps that nothing recorded, `canonical-livepatch` and a `prometheus`
    (revision 86). Neither had run since snapd was removed in 2025-11, and
    nothing listened on `9090`.
  - **UFW, read for the first time.** It is active, denies inbound by
    default, and allowed `22/tcp`, `80/tcp` and `443` from anywhere. So the
    finding stands: `morpheus`'s rules decide who reaches the wiki. At 01:20
    UTC `22` was narrowed to `10.0.99.20`, `10.0.99.40` and `10.0.50.0/24`,
    the same sources as the key pins. A Hicks login was accepted afterwards,
    and UFW logged no block on `22`.
  - **Hygiene.** ModemManager is disabled. The sleep, suspend and hibernate
    targets are masked. `/opt/wiki/.env` is `0640`, and its stale
    `.env.bak-20261007` is removed.
  - **The key pins held.** The first logins under the `from=` pins of
    2026-11-14, from `prometheus` and from `trinity`, were accepted, and no
    key has been refused since.

- **`eden`'s admin password changed, and X11 forwarding turned off by
  hand.** This completes two items the 2026-11-13 entry *`eden` audited after
  its #1443 rebuild* left open. The `admin` login was still the first-start
  `BLOODHOUND_ADMIN_PASSWORD`; it was changed in the UI on 2026-11-16, and
  `build-the-bloodhound-guest.md` §7 now makes that change part of the
  build, since the SOPS value stays readable in `.env` and the container's
  environment. That entry also said `eden` keeps X11 forwarding until it is
  next cloned from a rebuilt 901. Instead, the template's
  `/etc/ssh/sshd_config.d/10-no-x11.conf` was written on `eden` by hand and
  `sshd` reloaded; `sshd -T` reads `x11forwarding no`. A clone from today's
  901 still needs it until the template is rebuilt.

- **`eden` no longer runs the Ubuntu template's unused services.** The
  2026-11-13 audit found eight packages on `eden` that nothing in this
  repository uses, on a KVM guest with no modem, SAN, laptop or desktop:
  `open-vm-tools`, `modemmanager`, `snapd` and its snaps, `thermald`,
  `multipath-tools`, `open-iscsi`, `kdump-tools` and `udisks2`. They were
  purged on 2026-11-16, with their now-unused dependencies. That also purged
  the `ubuntu-server` metapackages, so the 43 packages they had pulled in
  were first marked as manually installed: `apt autoremove` cannot take
  `sudo`, `unattended-upgrades` or `apparmor` later. The kernel's
  `crashkernel=` reservation, about 512 MB on this guest, goes at the next
  boot. `ssh`, Docker, the guest agent, unattended upgrades and all five
  containers were checked after. Template 901 still installs them; a clone
  needs the same purge until the template is rebuilt.

- **#1507 is deployed on `odin`, and its indexer is green.** This completes
  the 2026-11-14 entry *`odin`'s indexer is set up to return to green*, which
  records the change merged, not deployed. `odin`'s checkout was pulled to
  `main` at 01:13 UTC and the indexer restarted at 01:14. The node then
  reported ISM history off, and §9 of `build-the-soc-guest.md` was run:
  - `wazuh-weekly-30d` was loaded and attached to all 16 `wazuh-monitoring-*`
    and `wazuh-statistics-*` indices.
  - The loop attached `wazuh-alerts-30d` to `wazuh-alerts-4.x-2026.09.27`,
    the one alert index without it. The other twelve already held it.
  - The replicas of `.opendistro-job-scheduler-lock` and of the ten ISM
    history indices were set to zero, and the history indices were then
    deleted.

  Before, the cluster was yellow, with 61 active shards and 11 unassigned.
  After, it was green, with 51 active and 0 unassigned. Every SOC container
  stayed healthy, and today's alert index kept growing (1,140 to 1,147
  documents in 45 seconds). `WazuhIndexerShardBudgetNearlySpent` still
  fires, because 51 is above its 45. Fourteen of the 51 are the
  `wazuh-states-*` indices, so getting under the line takes a decision
  that has not been made. The §9 commands run only under `bash`: in `zsh`,
  `$AUTH` reaches `curl` as one argument and is rejected before anything is
  sent.

- **The sensor was blind for the same eighteen days.** The 2026-11-14
  correction to the #919 entry records `Saruman` powered down for the rack
  move from 2026-10-19 to 2026-11-06, from `odin`'s journal. A read-only audit
  of `fenrir` on 2026-11-13 found the same span from the sensor's side. Its
  boot before last ends at 2026-10-19 00:00:00 with
  `qemu-ga: guest-shutdown called`, which is `Saruman` stopping its guests
  on the way down. The next boot is 2026-11-06 22:24. Zeek captured nothing in
  between, and its archive starts on 2026-11-06. The same audit led to two
  small docs changes:
  - `local.zeek` and `build-the-sensor-guest.md` §4 now say that the
    `Failed to open GeoIP location database` line in `reporter.log` is
    expected: Zeek's stock site policy loads `protocols/ssh/geo-data`, and the
    image ships no GeoLite database;
  - §4 names the checkout path `fenrir` uses, `~/code/Gerrrt/HomeLab`, in
    place of `~/HomeLab`.

- **#1518 is deployed on `eden` and measured there.** This completes the
  2026-11-15 entry *Container logs stop shipping the socket proxy's own
  polls*, which records the change merged, not deployed. `make up
  STACK=bloodhound` ran at 00:17 UTC from a `main` at #1518, and its
  mounted-config check passed for `docker.alloy`. Before, the proxy wrote
  about 58 lines a minute and Alloy shipped all of them. In the first 4½
  minutes after, it wrote 292, all 2xx, and Alloy's
  `loki_process_dropped_lines_total` for `dockerlogs_filter` read 307. That
  counter is shared by the filter's three drop stages, so it was attributed
  from the containers' own logs. In that window no line from any other
  container matched the other two stages (`GET /metrics`, `healthcheck`), so
  all 307 were the proxy's: the 292, and 15 of the 46 2xx GETs it wrote in
  the restart gap, which Alloy read back from its saved position. The 17
  HAProxy stop and start notices in the gap were not 2xx GETs, and were kept.
  The other containers' lines still shipped. Alloy logged errors only in the seconds it and the proxy
  restarted together, and none from 00:18. Two things are not checked yet.
  The `instance` label needs a query on `alexander`'s Loki, which `eden`
  cannot reach. And every other Docker host runs the old filter until its
  next `make up` or `deploy-agent.sh`.

## 2026-11-15

- **Follow-ups to the `oracle` audit of 2026-11-13.**
  - **`pgdata` is gone.** This was
    [#1398](https://github.com/Gerrrt/HomeLab/issues/1398)'s hand step. 2.x's
    volume (73.6 MB, mounted by nothing) was removed with three orphaned
    anonymous volumes from 2026-11-08. The wiki answered `/healthz` 200
    afterwards. The last 2.x set is still kept in `backups/wiki-2x-final/` on
    `prometheus`.
  - **`bootstrap-guard` stops leaving volumes behind.** The postgres image
    declares a VOLUME at its data directory. The guard mounted nothing there,
    so Docker made a fresh anonymous volume on every run, against the
    compose file's own header. A 1 MB tmpfs now covers that path.
  - **The docs name every copy `oracle` holds.** `network.md` and
    `architecture.md` listed the firewall, volume and NAS copies, but left
    out `trinity`'s sensitive-tier sets and ADR-0064's Immich library copy.
  - **Written down: UFW does not guard the wiki.** `oracle`'s UFW is enabled.
    Docker publishes `80` and `443` past it, so ADR-0011 rests on
    `morpheus`'s rules alone.
  - **ADR-0015's size is out of date.** ADR-0015 sized a volume set at
    867 MB. The audit found sets of 2.2 to 3.3 GB, up to 3.6 times that.
    The ADR stands as written. This entry is the correction.

- **Container logs stop shipping the socket proxy's own polls, and gain
  `instance`.** An audit of `eden` (#1443) found three things in
  `alloy/docker.alloy`, which every Docker host runs. First, each stack's
  `docker-socket-proxy` logs one HAProxy line per Docker API call, and the
  callers are the same agent's cAdvisor and discovery. On `eden`, 24 hours
  of `bloodhound-docker-socket-proxy` held 84,309 lines, every one a 200
  GET. The other four containers together had 1,086. `dockerlogs_filter`
  now drops the proxy's 2xx GET and HEAD lines and keeps its 403 refusals,
  its errors and anything else. `homelab.logs=off` was not used, because it
  would also drop the refusals and exempt the proxy from `ContainerGone`.
  Second, container streams had no `instance` label, unlike journal,
  auth.log, /var/log and syslog, so `{instance="eden"}` matched no container
  line. They had `host` all along, from `loki.write`, and every dashboard
  and Loki rule keys on `host`. They now carry `instance` as well, with the
  same value, so no streams are added. Third, a `stage.drop` on the line
  text `container=(grafana|alloy)`, left over from before #88, matched
  nothing in those 24 hours. It is removed rather than made a real drop,
  because Alloy's own logs are small (320 lines in a day) and worth having.
  Each host picks this up at its next `make up` or `deploy-agent.sh`.

- **`alexander`'s `sshd` is key-only now, applied and checked.** This
  corrects the entry below, *`alexander` still takes passwords over SSH*,
  which said the step was not yet applied. The operator applied
  `build-the-lab-guest.md` §2 on `alexander` the same day, with Hicks's key
  and `phoenix`'s in `garnet`'s `authorized_keys`, and §7's `sshd -T` read
  `no` for `passwordauthentication`, `kbdinteractiveauthentication`,
  `permitrootlogin` and `x11forwarding`. `docs/security.md`'s `alexander` row
  now reads *closed at `sshd`*.
- **`alexander` still takes passwords over SSH; the step that stops it now
  installs `phoenix`'s key too.** A read-only audit of `eden` after its
  rebuild ([#1443](https://github.com/Gerrrt/HomeLab/issues/1443)) queried
  `alexander`'s Prometheus and Loki over SSH from `phoenix`, and found two
  things. `sudo sshd -T` on `alexander` reports `passwordauthentication yes`
  (`permitrootlogin prohibit-password`, `pubkeyauthentication yes`), so the
  keys-only drop-in that #1491 added to `build-the-lab-guest.md` §2 on
  2026-11-14 has not been applied there. And `ssh garnet@10.0.30.40` from
  `phoenix` asked for a password, so `phoenix`'s key is not in `garnet`'s
  `authorized_keys`. Applying the drop-in alone would have locked `phoenix`
  out. §2 now puts both keys in place first, Hicks's and `phoenix`'s, as
  `garuda` and `eden` have, and proves the key login from both. `docs/security.md`
  gains an `alexander` row in the *authored, and live only once applied* form
  `fenrir`'s uses. It is not applied yet: the change on `alexander` is the
  operator's to make, by §2, and §7's `sshd -T` is the check. This follows the
  same weakness closed on `golem` by the audit of 2026-11-13.
- **`stacks/lab/README.md`'s rule counts are checked now.** The audit of
  `alexander` on 2026-11-13 found its layout block saying "9 rules" and
  "12 rules" against files holding 19 and 13, and its ingest section naming
  three clients and six tokens when there are six clients and seven tokens.
  Every global count in `check_docs.py` passed throughout, because those are
  totals across all rule files. A fourteenth assertion now reads each stack
  README's per-file count against its rule file.
- **`garuda` is patched by hand, monthly, because nothing else patches it.**
  After the audit of 2026-11-13 closed, a re-check of the box found a gap that
  audit missed. `unattended-upgrades` runs daily on `garuda` and applies
  nothing, because its allowed origins are Debian's and Kali's packages are
  not. Kali Rolling has no security pocket, so `patch-state`'s security count
  is always 0. No rule would see it anyway: `garuda` reports only to the lab's
  Prometheus, which has no apt or reboot rules and no Alertmanager, so neither
  a missed upgrade nor a missed reboot alerts. Left alone, `garuda` would fall
  behind silently. `build-the-analyst-workstation.md`
  gains §15, *Keep it patched*: a monthly `full-upgrade`, the reboot,
  OpenVAS's post-upgrade step before the next scan, and what the pins need.
  `schedule-maintenance.md` says what a 0 means on Kali. The same re-check
  found the analyst stack's Alloy still running without
  `--disable-reporting`: the 2026-11-13 change reached `compose.yaml`, but a
  reboot does not apply it. `make up STACK=analyst` did, on 2026-11-15.

## 2026-11-14

- **`garuda`'s hardening is applied and checked, and the audit of 2026-11-13
  is closed on the box.** This entry follows the 2026-11-13 entry on that
  audit, which said the box would change only when §4 ran on it. On 2026-11-14
  and 15:
  - `build-the-analyst-workstation.md` §4's step ran. `10-garuda.conf` is in
    `sshd_config.d`, and `sudo -n true` says a password is required, so
    cloud-init's grant is gone.
  - §7's credential removal ran. `gh auth status` says not logged in, `~/.ssh`
    holds no private key, and the account's published keys no longer include
    the one that was on `garuda`.
  - §12's upgrade put `wazuh-agent` 4.14.10-1 on it, level with the manager.
    It reconnected to `odin` on 1514, and Velociraptor on 8000.
  - `qm reboot 162` booted the 7.2.15 kernel the audit found pending. Both
    agents came back `active` and both containers `healthy`. The 7.1.5 and
    6.19.14 kernels and the `rc` packages were purged.
  - `analyst` left `lxd`, the five services below were disabled, `~/cases/`
    was made, and the build leftovers in `/root` and `~` were deleted.
  - GVM would not start: Kali had moved `gvmd` to 26.41.0, whose database
    revision is 281, and the database was still at 273. gvmd retried every 90
    s for hours. `scan-the-lab-with-openvas.md` §5's sync, check and
    `gvmd --migrate` fixed it. The `admin` password was then changed in the
    UI, and `/root/gvm-install.log`, which held the generated one, deleted.
  - §3's first checks re-proved the fence after that upgrade: `ospd-openvas`
    was in `gvmscan`, an `arping` to `.40` got no reply (the egress drop
    surfaces to the sender as `No buffer space available`), and `.50`
    answered. The scanner-path check (§3 step 2) was not re-run.

  Checked from Hicks, since `garuda` cannot reach them:
  `up{job="garuda-alloy"}` is 1 in `alexander`'s Prometheus, `golem`'s newest
  backup of 162 is from 2026-11-13 21:47, and the GitHub CLI's authorisation is
  revoked on the account.

  The audit's smaller findings go into the build here:
  - `build-the-analyst-workstation.md` §4 takes `analyst` out of `lxd`, §5
    disables ModemManager, smartmontools, `cups.path`, `stunnel.target` and
    `phpsessionclean.timer`, §7 makes `~/cases/`, and §9 checks all three;
  - `scan-the-lab-with-openvas.md` §4's *Stop* now stops `gvm-scan-netns` as
    §6 does, on its own line, because `gvm-stop` exiting non-zero skipped a
    command joined to it by `&&`.

  `security.md`'s row for `garuda` says closed again, and `architecture.md`
  says what is now true.

- **`trinity`'s age-key deadline is declared, as
  `verify-key-backup-sensitive`, and a sensitive key copy can now be proved.**
  A read-only audit of `trinity` on 2026-11-13 found both recipients in its
  `key-recipients.prom` at `0`, never proved, since 2026-10-03. #1488 already
  holds them to the estate's deadline through a fallback branch; this gives
  `trinity` a declaration of its own. Declaring `verify-key-backup` there was
  tried under promtool first and would have broken `ScheduledJobStale` and
  `ScheduledJobStaleCritical` for the whole estate, because they join
  `on(homelab_job)` and one name on two instances is many-to-many. So
  `trinity`'s row has its own name, the two key-proof rules match either name
  (the fallback stays for a host that declares neither), the stale rules
  exclude it, `make secrets-verify-backup STACK=sensitive` records it, and
  Glance's maintenance page reads it per recipient and shows a declaration
  with no proofs as needing attention. `scripts/verify-key-backup.sh` held
  every stack to the observability file's names (Grafana, Alertmanager,
  SNMP), so a sensitive copy failed after it had decrypted and its proof was
  never recorded; other stacks are now held to their compose guards, as
  `render-config.sh` does. This records the change, not the deploy: the row
  reaches `trinity` with `make install-timers PROFILE=sensitive` there.
- **`oracle`'s sshd now takes keys only.** The audit of 2026-11-13 found it
  offering `publickey,password` on the host that holds every off-host copy
  ([#1500](https://github.com/Gerrrt/HomeLab/issues/1500)). The last
  password login was 2026-09-02, and every login since had used a key. At
  00:28 UTC a drop-in, `/etc/ssh/sshd_config.d/10-oracle-baseline.conf`,
  turned off password and keyboard-interactive logins, root login and X11
  forwarding. `sshd -t` passed. After the reload the server refuses
  everything but `publickey`, on `localhost` and on `10.0.99.30`. The step
  is now in `stacks/wiki/README.md`.
- **`oracle`'s five authorized keys are now limited to where they log in
  from.** In 120 days of the journal, each key had logged in from a single
  host or from Hicks. At 06:44 UTC each line got a `from=` pin: `robo`'s to
  `10.0.99.20`, `trinity`'s backup key to `10.0.99.40` with no pty, and the
  three operator keys to `10.0.50.0/24`. Port, agent and X11 forwarding and
  `~/.ssh/rc` were turned off as well. One operator key had not logged in
  within those 120 days. The 2026-11-15 runs from `prometheus` and `trinity`
  are the first real logins under the pins. `command=` is not set, because
  the pull runs `docker exec` and the copies run shell commands.

- **Correction to the 2026-11-06 entry for
  [#919](https://github.com/Gerrrt/HomeLab/issues/919): `Saruman` was off for
  eighteen days, not one window.** The operator powered it down for the move
  into the 32U rack on 2026-10-19, and `odin`'s journal shows a clean shutdown
  at 00:00:18 that day and its next boot at 2026-11-06 22:24. Every guest on
  `Saruman` was down with it, `alexander` and `odin` included. Nothing paged
  because the alerting was down too. The SOC has no record of the lab for
  that span: no `wazuh-alerts-*` index exists for 2026-10-19 to 2026-11-05.
  Found by an audit of `odin` on 2026-11-13.
- **`odin`'s indexer is set up to return to green and to stop keeping its
  weekly indices for ever.** The same audit found the cluster yellow with 59
  active shards against `WazuhIndexerShardBudgetNearlySpent`'s 45. Three causes
  were found, and this change addresses each:
  - ISM's daily history indices each carried a replica a single node cannot
    place, and they accounted for ten of the eleven unassigned shards.
    `opensearch.yml` now turns them off, and §9 zeroes the replicas of any
    that already exist and then deletes them, since nothing else will.
  - `.opendistro-job-scheduler-lock` carried the eleventh. `build-the-soc-guest.md`
    §9 now zeroes its replica alongside `.opendistro-ism-config`'s.
  - `wazuh-monitoring-*` and `wazuh-statistics-*` had no retention. The new
    `ism-wazuh-weekly.json` deletes them at thirty days.

  The build's first alert index, `wazuh-alerts-4.x-2026.09.27`, predated the
  policy and was never attached to it. §9 now attaches both policies to
  indices that already exist. It was not deployed when this was written.
  Even deployed, the arithmetic does not reach 45: the fourteen `wazuh-states-*` indices alone
  take ADR-0030's allowance of roughly 15 for every family but the alerts.

## 2026-11-13

- **`shiva` re-read over Redfish, from `Saruman`.** This was a read-only audit:
  GET requests only, plus a handshake and a port check. Nothing was installed and
  nothing was set. The 2026-09-09 hardening holds. SSH (`22`) and IPMI-over-LAN
  (`623/udp`) are off on the iLO and closed on the wire. Federation management
  is off. SNMP answers only the `prometheus` v3 user, with SHA and AES and no
  community. Firmware 2.82 is still HPE's last iLO 4 release (2023-03-02), as
  ADR-0033 assumed. Health is clean: fans, both supplies, all eight DIMMs, the
  four drives and the Smart Storage Battery, which reads `Ok` after the
  August–September failures in the IML. What the hardening never recorded:
  - a second local account with every privilege, older than the retained event
    log;
  - the unauthenticated XML reply (`/xmldata`), SSDP with Federation's
    multicast discovery, and HTTP on `80`;
  - a DHCP gateway, so the BMC has the lab's internet egress, which
    `docs/security.md`'s "its one path out of the segment deleted" overstated;
  - no NTP server, so the iLO's clock restarts at 1970 after each power
    removal, and the event log logs only every third failed login.

  All but HTTP were fixed the same day, by hand. On the iLO, the second
  account was deleted; the XML reply, SSDP and Federation's multicast
  discovery were turned off; SNTP was set to `10.0.30.1` with DHCP's time
  settings off; and every failed login is now logged. On `morpheus`, a block
  on `igc0.30` from `10.0.30.10` to anything off the segment sits above
  *Allow internet*. A second Redfish read confirmed the iLO side, and the
  event log holds each change; the `morpheus` rule was not tested from the
  BMC's side. `docs/hardware.md`, `docs/network.md`, `docs/security.md` and
  `SECURITY.md` describe the result.

- **[ADR-0107](adr/0107-subscribe-trinity-to-the-ups-and-bound-saruman-s-guest-stop.md)'s
  `Saruman` half is applied.** It was found missing by a read-only audit of
  `Saruman` the same day. Per
  [`shut-down-on-the-ups.md`](runbooks/shut-down-on-the-ups.md) §3.6, the four
  ordered lab-domain guests (150–153) now read `order=1..4,up=120,down=90`.
  Per §3.7, `upsmon.conf` has `SHUTDOWNEXIT no` (NUT 2.8.1), and a drop-in
  orders `nut-monitor` `Before=pve-guests.service`. All of §3.7's checks
  passed, and `upsc` still reads `OL`. Still not applied: `HOSTSYNC 600` on
  `morpheus`, §3.8's 16-minute threshold on the card, and `trinity`'s
  step 4b. Nothing is proved until step 5
  ([#574](https://github.com/Gerrrt/HomeLab/issues/574)).

- **`gandalf` runs only the services the range uses.** The `gandalf` audit
  found
  `rpcbind` listening on `*:111` and `nfs-blkmap` running on a node with no
  NFS storage. It also found `spiceproxy`, `postfix` and `unattended-upgrades`
  running, and the repository named none of them. The firewall dropped
  everything but 8006 and 22, so nothing was exposed.
  `build-the-playground.md` §4 now has a table of every service on `gandalf`
  and the reason it stays. It disables and masks the NFS client plumbing, and
  it gives the `ss` read-back to expect. It records that `unattended-upgrades`
  is how ADR-0017's "patched like any other host" happens for Debian's
  packages. §7 adds a power-on check for Proxmox's own packages, which that
  service does not cover. Not yet run on `gandalf`.

- **An audit of `garuda` found SSH open to the lab domain, and owner GitHub
  credentials on it.** A read-only audit against this repository found the role
  intact: no Purple SOC daemons, GVM stopped, the fence files identical to
  `stacks/analyst/gvm/`, not a domain member, Wazuh and Velociraptor connected.
  It also found Kali's stock `sshd` taking passwords on every address, with
  cloud-init's passwordless `sudo` for `analyst`, on the segment the domain's
  six share. And it found a `gh` login with the `repo` and `admin:public_key`
  scopes, beside an SSH key for GitHub with no passphrase. This change writes
  the fix into the build:
  - `stacks/analyst/ssh/10-garuda.conf`, installed by
    `build-the-analyst-workstation.md` §4, which makes SSH key-only from Hicks
    and `phoenix` with forwarding off;
  - the same step removes the passwordless `sudo`;
  - §7 reads the dotfiles release tags without a GitHub login, and `garuda`
    holds no GitHub write credential. It also has the steps that revoke and
    remove the two the audit found.

  The box itself changes when §4 is run on it, which this entry does not
  record. Three smaller items rode along:
  - `docs/architecture.md` still described the cgroup fence ADR-0093 replaced;
  - the Linux agent pin in `stacks/soc/linux-agents.yaml` moves from 4.14.8 to
    the manager's 4.14.10, with the hash checked against Wazuh's signed index;
  - every Alloy runs with `--disable-reporting`, as Grafana and Loki already do:
    the six stacks' Compose files, and both paths in `scripts/deploy-agent.sh`.
    `garuda`'s attempts to report were failing at the resolver anyway.

- **`gandalf`'s SSH takes keys only.** A read-only audit of `gandalf` found
  `sshd` taking root's password (`permitrootlogin yes`,
  `passwordauthentication yes`), which is the Proxmox installer's default. Only
  the host firewall kept that off VLAN 30, and on `gandalf` nothing watches the
  firewall. `build-the-playground.md` §4 gains *SSH on `gandalf`: keys only*.
  That step writes `/etc/ssh/sshd_config.d/10-keys-only.conf` and proves from
  Hicks that a password is refused and a key still works. §7's per-session
  read-back now checks it too. Root's password stays set, for `8006` and the
  console. Not yet applied on `gandalf`.

- **`ragnarok`'s outbound scope is a filter on the VM, as ADR-0014 decided.**
  ADR-0014 says the attack VM's "own outbound scope is limited on the VM
  itself, to `10.0.30.0/24` and the target subnet". A read-only audit of
  `gandalf` found nothing doing that: `ragnarok`'s nft ruleset was empty,
  `nftables.service` was disabled, and its default route reached the internet.
  `build-the-playground.md` §5 had narrowed the sentence to "scope the
  tooling", and `finish-attack-vm.sh` checked forwarding and NAT only. The
  script now writes `/etc/nftables.conf` with a `range_scope` output policy
  (drop, except the two subnets, DHCP, link-local multicast and IPv6
  link-local), enables it at boot, and fails unless a ping to `1.1.1.1` is
  refused by the filter while one to `10.0.30.1` is let out. A second table,
  `range_scope_l2`, on `eth0`'s netdev egress hook, holds the same scope for
  raw Ethernet: packet sockets (`nmap --send-eth`, masscan) never cross the
  inet hook, which review on the PR caught. The script proves that half by
  writing a raw frame to `1.1.1.1` and reading the drop counter. §5 says how to
  lift both for a package install, and §8 check three proves it. Not yet run
  against `ragnarok`: the scope holds once `finish-attack-vm.sh` has run
  again from `phoenix`.

- **An audit of `golem`, read-only, found its last verify failed and a
  19-day gap in the lab's backups.** It was read on the box against this
  repository at `2276e75`.
  - **The verify.** The weekly verify of 2026-11-08 ended *verification
    failed*. `garuda`'s (162) backup that night broke with `connection
    error`, and its cleanup failed with `Directory not empty`, NFS's
    renamed open file. That left `vm/162/2026-11-08T05:52:03Z` without a
    manifest, and the verify could not load it. The directory was gone by
    the audit and no snapshot reads as failed. But the job's last state
    stays failed until it next runs, so `PbsJobFailed` has been due since
    2026-11-08. Whether it fired on `alexander` was not read: golem holds
    no reader token. `build-the-backup-guest.md` §11 gains the row.
  - **The gap.** `golem` was powered off 2026-10-18 17:00 PDT and booted
    again 2026-11-06, with `Saruman`, for the 32U move
    ([#919](https://github.com/Gerrrt/HomeLab/issues/919)). It made no
    backup, prune, garbage collection or verify in between, so every guest's
    snapshots jump from 2026-10-18 to 2026-11-07. Planned, and the 2026-11-06
    entry records the move, but not that the lab went without backups for
    nineteen nights.
  - **What matched.** All eight guests in the job had a snapshot from that
    night, every data archive encrypted. Prune 7/4/3 daily, garbage
    collection Saturdays and verify Sundays are as written. The token's
    effective permission is `Datastore.Backup` alone. The share is mounted
    without `noatime`, and the mountpoint is still immutable. The datastore
    is 3.8 % of 17.8 TB.
  - **What did not.** sshd allowed root to log in with a password. `rpcbind`
    listened on every address. `root@pam` had no second factor. §2 now
    closes all three, and none is applied to `golem` yet. Nothing on the box
    filters `8007` or `22`, which is left to a decision of its own. 36
    updates were pending, 15 of them from `trixie-security`.
  - **Corrected here.** `architecture.md`'s `golem` row said the nightly job
    takes `odin` and the domain's six. It takes `garuda` too, as §8 and
    `tofu/guests.tf` already said, and `eden` stays out.

- **An audit of `prometheus` found two alerts that could not fire.** It was
  read-only, against the repository, and ran on 2026-11-13.
  - `SecretsKeyBackupUnproven` joined each recipient's proof to the deadline
    row on the same `instance`. Only `prometheus` declares that row:
    `install-timers.sh` check 8 keeps `verify-key-backup` out of trinity's
    table. So trinity's two `sensitive` recipients have read 0, never proven,
    with nothing firing. A host with no row of its own is now held to the
    estate's ninety days. Evaluated against live data the same day, the new
    expression returns exactly those two recipients, so the alert will fire
    once this deploys, and proving both on trinity is what clears it.
  - `collect-smart-state.sh` inverted the raw column of
    `Percent_Lifetime_Remain` and `SSD_Life_Left`. On `prometheus`'s Apple SSD
    SM256E that raw value is 178, which rendered -78 % used, so
    `SmartDriveWearHigh` could not fire for the monitoring host's only disk. A
    raw value outside 0–100 now falls back to the normalised column, and the
    collector renders nothing when neither column is a percent.
  - `architecture.md`'s row for the host now names `ingest-proxy`.

- **`eden` audited after its #1443 rebuild.** The stack matched
  `stacks/bloodhound/compose.yaml`: five containers, each at its pinned tag
  and digest. `8443` answered `403` to anything outside Hicks, and Postgres was
  not published. No collection zip or graph export lay outside
  `/srv/bloodhound-data`. Patching was current, the leaf runs to 2029, and
  Alloy was shipping with nothing dropped. Five things came of it:
  - Two plaintext copies of `secrets/bloodhound.sops.yaml` were in `/tmp`,
    left by `sops edit` runs that did not exit cleanly. They were deleted.
    After a `make secrets-edit`, look for them.
  - `eden`'s open `sshd` and `garnet`'s `NOPASSWD` sudo are now an accepted
    row in `security.md`.
  - The Ubuntu template turns X11 forwarding off. `eden` keeps it on until
    it is next cloned from a rebuilt 901.
  - `build-the-bloodhound-guest.md` §2 now says Docker's first `up` resets
    the data directories' modes.
  - The admin login is still the first-start `BLOODHOUND_ADMIN_PASSWORD`,
    never changed in the UI. Left as it is for now.

## 2026-11-12

- **#1473 is deployed on `alexander` and verified.** This completes the #1430
  entry further down this date, which records the change merged, not
  deployed. After `make up STACK=lab` on 2026-11-12, the operator ran `stacks/lab/README.md`'s checks
  and all passed: `http://10.0.30.40:9090` and `:3100` answer nothing (`000`),
  the three `401` proofs on `9443` and `13100` still print `401`, and every one
  of the six lab hosts' newest data in the lab's Grafana is minutes old, so no
  agent was left on the plain ports.

- **CVE issues for CI's own tools are labelled `ci`, not `observability`.**
  The linters and scanners CI and the Mac run (gitleaks, trivy, actionlint,
  editorconfig-checker, zizmor, markdownlint, shellcheck, packer and
  opentofu) are pinned in `stacks/observability/compose.yaml`, behind the
  `lint` and `scan` profiles, so Dependabot sees them. Nothing ever runs them on
  `prometheus`. `scripts/scan-images.sh` labelled their CVE issues by
  the file that pins them, so #974, #982, #989, #993, #1001, #1013 and #1118
  said `observability`. It now reads each service's profiles. An image
  profiled `lint` or `scan` and nothing else is reported under the pseudo-stack
  `tooling`, which `scripts/cve_report.py` labels `ci`, and the next weekly
  scan moves those issues. Every other profile runs on its stack's host and
  keeps its stack. That includes `debian`, which is the `backup` profile's
  archiver on `prometheus`: the audit had listed it with the tools, and its
  issue, #1334, stays `observability`. Both scripts gained fixtures, and
  `scan-images.sh --self-test` is new.

- **The tracker brought into line with the roadmap** (the audit's tracker
  pass).
  - **Labels:** three kinds now. Type: `feature`, renamed from `enhancement`,
    then `bug`, `docs` (renamed from `documentation`), `security`, `ci` and
    `dependencies`. Area: the stack labels, plus new `infra` and `pipeline`.
    Status: `blocked`. Nineteen labels were deleted: GitHub's unused
    defaults, `priority/*` (a one-off review in 2026-10),
    `status/authored`, and `seq/1`–`seq/9`. The roadmap holds the order, and
    two places holding it is how it drifts. The scanner-owned labels are
    unchanged, because `cve_report.py` writes them by name.
    `.github/ISSUE_TEMPLATE/change.yml` now labels new changes `feature`.
  - **Milestones:** `automation` is renamed `exercises`, and closes when #449
    does. #1430, #1439 and #1454 joined *Nothing blocks these*, and #1176 and
    #1443 joined *last*. NAS and Tier extras were already closed.
  - **Issues:**
    - [#1228](https://github.com/Gerrrt/HomeLab/issues/1228) closed: its
      three steps were deployed by 2026-10-21, and the optional probe became
      ADR-0112.
    - [#1139](https://github.com/Gerrrt/HomeLab/issues/1139) closed: the
      SOC's UIs are fenced to Hicks (#1429), the lab-side refusal was proved
      on 2026-11-10, and the owner logged in from Hicks.
    - #449 is split into six exercises, #1475–#1480, and now closes on all
      six, not the first five the roadmap said.
    - Sliver is split out of #421 as #1481.
    - #455 is retitled for what is left: ADR-0023's second-person proof.

- **`ragnarok` rebuilt by OpenTofu on `gandalf`, and proved**
  ([#1464](https://github.com/Gerrrt/HomeLab/pull/1464), ADR-0116). The
  script-built VM 130 was destroyed, `/vms/130` was granted to `phoenix@pve`
  again with `PhoenixBuilder` and `PhoenixHostKeys`, and a targeted plan
  added one VM and nothing else. `scripts/finish-attack-vm.sh` then passed
  every check: the config read back; the guest agent reported the VLAN 30
  lease; SSH presented the host key read through the agent, and phoenix's key
  opened it; forwarding is off persistently; there is no NAT; and the one
  default route is via `10.0.30.1` on `eth0`, with `172.30.30.10/24` on
  `eth1`. The new MAC took a new lease, `10.0.30.100`; the build-the-playground
  §5 as-run of 2026-11-09 recorded `.111`, and stays as written.
  - **Before it, the tofu pipeline was brought back on `phoenix`.** The
    identities file #1421 moved out of `guests.tf` was rebuilt, with all 17
    guests, and escrowed in `secrets/tofu.sops.yaml`
    ([#1469](https://github.com/Gerrrt/HomeLab/pull/1469)). The plan that
    checked it found `dot-alpine`'s disk declared smaller than the guest
    ([#1468](https://github.com/Gerrrt/HomeLab/pull/1468)), and `eden`'s
    operator key file missing from `phoenix`, which every plan reads; both
    are in place. `eden` is still outside the state, so every plan and
    apply keeps `-target` until it is brought in (#1443).

- **The lab's ingest proxy answers over TLS alone: its plain `9090` and `3100`
  are closed** ([#1430](https://github.com/Gerrrt/HomeLab/issues/1430)). This
  is the second step of the rollout #1465 began on 2026-11-11, which put TLS
  under the estate CA on `9443` and `13100` beside the plain ports. All six lab
  agents (`odin`, `fenrir`, `eden`, `garuda` from their stacks, `phoenix` and
  `golem` through `deploy-agent.sh`) were on the TLS ports by 2026-11-12, the
  operator reported, and this change deletes the plain sites from
  `stacks/lab/Caddyfile` and their two `ports:` lines. The tokens no longer
  cross VLAN 30 in the clear, so the residual `docs/security.md` recorded is
  closed. The runbooks' port checks (`build-the-jumpbox.md` §5,
  `build-the-playground.md` §4's control probe) and the lab README's `401`
  proofs now name the TLS ports.

- **Immich's two images ran a release apart on `trinity`, and are now bumped
  together.** [#1461](https://github.com/Gerrrt/HomeLab/pull/1461) moved
  `immich-server` to v3.4.1 and left `immich-machine-learning` on v3.3.6,
  because Dependabot opened one PR per image, and the merge deployed within
  the hour. Read on `trinity` the same day: machine learning answered the
  new server ("became healthy") and faces were still detected after the bump,
  so nothing failed. The ML image is now v3.4.1, and `.github/dependabot.yml`
  groups the two so a release arrives as one PR. `immich-app/postgres` is
  left out of the group, because its majors are held.

- **`dot-alpine`'s disk is 16 GiB, and `tofu/guests.tf` now says so.** The
  dotfiles install outgrew the 8 GiB that
  [ADR-0090](adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md)
  sized it at, and the disk was grown to 16 GiB on `Saruman` to finish it.
  Nothing recorded that, so the first `tofu plan` after
  [#1421](https://github.com/Gerrrt/HomeLab/pull/1421)'s identities file
  planned an in-place change, 16 → 8, that Proxmox cannot make: a disk
  does not shrink. The declaration now matches the guest. ADR-0090 is left
  as written; its table is the size it decided on.

- **The wiki's bootstrap guard counted the wrong schema, and refused the live
  database** ([#1435](https://github.com/Gerrrt/HomeLab/issues/1435)). The
  guard [#1436](https://github.com/Gerrrt/HomeLab/pull/1436) added counted
  tables in `public`. Wiki.js 3 keeps them in `wiki`, so on the first deploy
  after it, Wiki.js 3.3.1 on `oracle`, it read the live database as empty and
  `app` did not start. The database was not empty: 57 tables in `wiki`, read
  with `psql` before anything was forced. `app` was then started once with
  `--no-deps`, and came up healthy on 3.3.1. The guard now counts `wiki`.
  CI's hardened boot could not have caught it, because it starts on an empty
  database, where refusing is the right answer.

## 2026-11-11

- **`wearable-01` reserved at `10.0.50.14`, below the Hicks pool.** This
  corrects the `.114` the #1416 entry below recorded, which was the watch's
  lease. The reservation was added in the pfSense UI on 2026-11-11, below the
  `.100–.200` pool, by the estate's convention. `docs/network.md`
  and the diagram say `.14`.

- **Three addresses Lemmiwinks recorded differently, checked: HomeLab was
  right on two and wrong on the third**
  ([#1416](https://github.com/Gerrrt/HomeLab/issues/1416)). The issue's other
  two items, the old shelf switch and the successor handover's rack positions,
  were corrected in [#1418](https://github.com/Gerrrt/HomeLab/pull/1418).
  - **`10.0.40.101` is the Xumo Stream Box**, as `docs/network.md` has it.
    Lemmiwinks' `xione-scb` is stale.
  - **`10.0.50.10` is a household laptop**, as `laptop-01` says. Lemmiwinks'
    desktop is stale.
  - **`wearable-01` is at `10.0.50.114`, not `.112`.** The Kea lease for
    its MAC (`f6:b8:72:xx:xx:xx`, hostname `watch`), read in the pfSense UI
    on 2026-11-11, gives `.114`, so `docs/network.md` and the diagram now
    say `.114`. Nothing answered at `.112` in the ARP table that day, and
    nothing is plugged into MokerLink port 7, where Lemmiwinks placed a
    desktop's second network card on `.112`: that row is stale too.
  - The rows for all three still to correct are in Lemmiwinks.

- **The roadmap brought back to its own rules**
  ([#1431](https://github.com/Gerrrt/HomeLab/issues/1431)). An audit found
  about 25 closed issues still listed as outstanding. Their entries left
  `roadmap.md` as its rules require, and what they recorded is already in
  this file under their own dates.
  - **Left the milestones:** #92, the firewall restore rehearsed on
    `trinity`; #129–#131 and #133–#137, eight of ADR-0008's nine services;
    #533 and #534, the tier's converge timer and its CI re-check; #538,
    #920 and #921 under *Saruman*; #440, #445, #448, #450 and #451, the
    automation chain; #143–#147, every *Tier extras* issue.
  - **Two milestones are met.** *NAS* closed on #523, and *Tier extras* has
    no issue left. Both sections left the order. *Tier extras* keeps an empty
    heading, because ADR-0063 links to it.
  - **#449's close condition is restated.** Every weakness role exists, and
    the loop ran config-only on 2026-10-08. *automation* closes on #449, and
    #449 on the first five exercises, one per weakness, each with a detection
    outcome.
  - **The DNS failure test is owed, not done.** #135 closed on 2026-09-28,
    and no record shows that `AdGuardNotAnswering` was ever made to page. The
    test moved under #404.
  - **#790 and #1196 close.** Their acceptance is recorded above, under
    2026-11-09: 902 was built twice on `gandalf`, and `ragnarok` read
    `running` with 0 accounts at the epoch.

- **Recorded late: seven changes from 2026-10-05 to 2026-10-14 that reached
  `main` without an entry here.** The 2026-11-11 audit found them by
  comparing closed issues against this file. Each one is dated to its merge
  commit. The current state is in the files each one names, and this entry
  changes none of them.
  - **2026-10-05, [#914](https://github.com/Gerrrt/HomeLab/issues/914):
    why the internet is slow.** speedtest-tracker joined the observability
    stack on `prometheus`, testing every 30 minutes. The *Internet*
    dashboard puts them beside WAN utilisation, WAN receive errors,
    round-trip time, latency under load and the uplink's loss.
    `internet.rules.yaml` alerts on three slow tests in a row and on a WAN
    held near its ceiling. On 2026-10-06 the Hicks pass to `prometheus:8443`
    was recorded for its UI (`network.md`'s Hicks notes).
  - **2026-10-07, [#845](https://github.com/Gerrrt/HomeLab/issues/845): the
    lab's services got the estate's hardening.** That covered Wazuh in `soc`
    and `scratch`, and the lab's Prometheus, Loki and Grafana.
    - `check_compose_health.py` now fails a long-running service without
      `no-new-privileges` unless `NNP_EXEMPT` records why.
    - Making the lab's Loki read-only broke its compactor's retention: it
      writes deletion markers into `/tmp`. Both Lokis took a `/tmp` tmpfs
      the same day. The estate's Loki had most likely been failing the same
      way since #186, because #186's boot test never reached data old enough
      to compact.
  - **2026-10-07, [#954](https://github.com/Gerrrt/HomeLab/issues/954): the
    renderer was hardened, and `NNP_EXEMPT` emptied.** The image renders
    with Chromium's own sandbox off, so the container's settings are the
    only ones in force. Before and after the change, measured renders of the
    lab Grafana were byte-identical.
  - **2026-10-07, [#859](https://github.com/Gerrrt/HomeLab/issues/859) and
    [#860](https://github.com/Gerrrt/HomeLab/issues/860): two decisions
    to change nothing yet.**
    - [ADR-0089](adr/0089-keep-the-wiki-on-wikijs-2-until-a-named-trigger-fires.md)
      keeps the wiki on Wiki.js 2.x until one of its named triggers fires.
    - Pocket ID was weighed against
      [ADR-0075](adr/0075-re-accept-the-sso-deferral-once-the-tier-holds-real-data.md)
      and recorded as a note there. It is the first candidate if a reopen
      condition fires, and changes nothing until then.
  - **2026-10-08, [#1095](https://github.com/Gerrrt/HomeLab/issues/1095):
    `NasOomKill`.** None of the estate's OOM rules could see `smaug`, which
    ships no logs and runs no cAdvisor. The new rule reads node_exporter's
    `node_vmstat_oom_kill` for `smaug` alone.
  - **2026-10-14, [#1194](https://github.com/Gerrrt/HomeLab/issues/1194):
    Kali clones stopped booting degraded.** Kali's package scripts leave
    service accounts such as `lightdm` with an account expiry at the epoch.
    systemd starts a user manager for `lightdm`, and its PAM account step
    (`pam_unix(systemd-user:account)`) refused the expired account, so every
    clone of templates 910 and 902 booted degraded. The greeter itself kept
    working. The preseed now clears the expiry on
    exactly those accounts.

- **[ADR-0114](adr/0114-rip-discs-on-smaug-with-makemkv-started-only-to-rip.md):
  MakeMKV joins the media stack, written and not deployed.** The household
  wants its discs in Jellyfin, and the house's two optical drives are
  `smaug`'s DVD-RW and `oracle`'s.
  - **Where it rips.** It rips on `smaug`, behind the compose profile `rip`,
    from a browser on Hicks on `5800`. It writes only into
    `erebor/media/rips`, and a person moves each film into `movies/`.
  - **The drive's sg node was read, not guessed.** `smaug` lists `sg3` as
    `sr0`. The pool's Exos are `sg1` and `sg2` and the boot SSD is `sg4`,
    so a guessed number could have been a pool disk.
  - **Read from the registry, not booted.** No daemon was available where
    it was written. The image's config shows it starts `/init` as root,
    ships `wget`, and declares a `/storage` volume, now masked by a tmpfs.
    The capability set, the memory ceiling and the device groups are
    measured at the first start in `build-the-nas.md` §6.11, which also
    creates `Allow 5800 to smaug`. Neither exists yet.
  - **Blu-ray is not covered.** The DVD-RW cannot read BD, and nobody knows
    yet whether the household owns any Blu-rays.

- **[#1388](https://github.com/Gerrrt/HomeLab/issues/1388): Home Assistant
  reads the switch over `api-ssl`, read-only, in force.** This is the
  deployment the 2026-11-10 entry below left as "nothing is deployed yet".
  - **The pass is in place.** *Allow HA API to LAN Switch* sits directly
    above Winterfell's *Block access to the untagged LAN* in `pfctl -sr`,
    and `trinity` connects to `10.7.7.2:8729`.
  - **The certificate is the estate leaf.** `openssl s_client` from
    `trinity` and the runbook's §5 both verified `neo.matrix.elysium`
    against the estate CA, with the name checked.
  - **Writes are refused.** §5's same-name identity write and a
    `switch.turn_off` on an unused SFP+ port from Home Assistant both
    came back *not enough permissions*.
  - **The integration reads.** CPU, temperature, memory, disk, uptime and
    every port's link state have values. The port switches and the
    Restart, Shutdown and Backup buttons are disabled; the two update
    entities stay. A CRS326 has no PoE, so there is no select.
  - **Three snags, now in the runbook.** The `homeassistant` user already
    existed from an earlier pass at §3, with no password anyone could
    account for, so the runbook says how to check it and set one. RouterOS
    7 renamed the service's `address` to `available-from`. And pasting §5
    in one piece handed its next line to `read` as the password, so the
    prompt is now a block of its own.
  - **`make check-firewall` is clean**, run from `prometheus`: 14 posture
    assertions on 7 interfaces, Winterfell's catch-all still reaching
    nothing. ADR-0111 expected that, because `docs/firewall-claims.yaml`
    tracks only wholesale reach and the pass is one port to one host.

- **[#1398](https://github.com/Gerrrt/HomeLab/issues/1398): Wiki.js 2.x's
  Postgres volume `pgdata` leaves `stacks/wiki/compose.yaml`.** It had been
  mounted by nothing since the move to 3.3.0 on `pgdata-wiki3` on
  2026-11-10, and was kept only as the rollback
  ([ADR-0108](adr/0108-move-the-wiki-to-wikijs-3-by-export-and-import.md)).
  The issue's gates are that the household has written to 3.x, so the
  rollback no longer applies, and that a set taken from 3.x has passed
  `make backup-wiki ARGS=--prove`.
  - **Decided:** the last 2.x set taken before the move is kept, encrypted,
    out of the rotation in `backups/wiki-2x-final/` on `prometheus`.
    Nothing walks or proves it.
  - **`backup-wiki.sh` counts in the schema `wiki` alone.** 2.x's `public`
    leaves the search path, so `--prove` fails on a 2.x set instead of
    counting it.
  - **Left:** `docker volume rm pgdata` on `oracle`, by hand, after the
    merge.

- **[#1339](https://github.com/Gerrrt/HomeLab/issues/1339): the wiki runs
  Wiki.js 3.3.0. The cutover ran on `oracle` on 2026-11-10, by
  [`stacks/wiki/README.md`](../stacks/wiki/README.md) § The move to 3.x.**
  - **The new cluster.** `pgdata-wiki3` was created at 00:12 UTC, and
    `wiki-db` was initialised on it. `wiki-app` was on 3.3.0 from 03:03, and
    the first sync to the `wikijs-3` branch succeeded at 03:05.
  - **After the import:**
    - 108 pages;
    - 976 history rows (762 carried, plus 3.x's own entries for the import
      and the link rewrites);
    - 3 accounts and Guest. The bootstrap administrator was deleted.
  - **Put back by hand, as the rehearsal predicted:**
    - Guests' ALLOW rule for `read:pages`, `read:assets` and `read:comments`.
    - Family's `read:source` and `read:history`.

    The package was removed from `/wiki/data/backup`, and the copied deploy
    key was shredded.
  - **[#1298](https://github.com/Gerrrt/HomeLab/issues/1298) is closed.** The
    `wiki-watch` run dispatched at 03:05 found nothing against 3.3.0.
  - **The mirror.** `Gerrrt/Lemmiwinks#320` merged `wikijs-3` into `main` at
    14:40 UTC. It carried 3.x's renamed tree and the four `diagrams/` pages
    in 3.x's diagram block.
  - **Found: the merge deleted the branch the target still pointed at.**
    - Step 8 moves the target to `main` after the merge. GitHub deleted
      `wikijs-3` on merge, and every sync from 14:40 UTC on failed: *the
      branch "wikijs-3" does not exist on the remote*.
    - It was found on 2026-11-11 and fixed at 03:09 UTC that day: the
      target was moved to `main` in **Sync** mode and force-synced. Its
      state read `healthy`, and the scheduled sync at 03:10 succeeded.
    - No page had been edited in between. That sync published 0 queued
      changes, so nothing went unmirrored.
    - The README's step 8 now moves the target before the merge.
  - **`pgdata`, 2.x's cluster, is kept** as the rollback. Nothing mounts it.

- **[#1228](https://github.com/Gerrrt/HomeLab/issues/1228): the eeros answer
  ping, and the probe is on.** The Winterfell row
  [ADR-0112](adr/0112-probe-the-eeros-by-icmp-from-prometheus.md) decided was
  created in pfSense: the alias `eeros` (the eight reservations) and a pass
  from `10.0.99.20` on ICMP `echoreq`, above the *Block access to …* rows.
  `ping -c3` from `prometheus` got an answer from `10.0.50.11`, `10.0.20.11`
  and `10.0.10.11`. So the open question #1384 left, whether an eero answers
  an echo at all, is settled, and ADR-0112 stands. The eight targets in
  `targets/blackbox-eero.yaml` are uncommented, and `network.md` and
  `security.md` carry the row as in force. Winterfell's *Reaches* cell now
  names the ping. Still to check once `prometheus` converges:
  `probe_success{job="blackbox-eero"}` reads 1 for all eight.

- **[#1226](https://github.com/Gerrrt/HomeLab/issues/1226): the HomePods'
  upstream gate is carried locally.
  [ADR-0113](adr/0113-patch-pyatvs-unicast-scan-locally-until-upstream-ships-a-fix.md)
  adds `pyatv_scan_guard`, a custom component that patches pyatv 0.18.0's
  scan by address with postlund/pyatv#2930's change, and
  [#1393](https://github.com/Gerrrt/HomeLab/issues/1393) tracks its
  removal. Nothing is deployed yet.**
  - **Upstream had not moved.** #2930 had no review since 2026-10-21, pyatv
    had no commit since 0.18.0 on 2026-06-19, and Home Assistant 2026.11.1
    and `dev` pinned `pyatv==0.18.0`.
  - **Measured in the pinned image, from a container on
    `sensitive_sensitive`:** the scan of `10.0.20.21`–`.23` found no HomePod
    in 3 runs unpatched, and `.21` and `.23` in each of 6 runs patched.
    `.22` answered no mDNS query that day, patched or not.
  - **The Apple TV integration scans on every connect, not only when a
    device is added.** An entry that set up before the patch loaded keeps
    retrying, at most five minutes apart, so the component reloads nothing.

- **[#1387](https://github.com/Gerrrt/HomeLab/issues/1387): each switch
  port's VLAN is in Prometheus as `dot1qPvid`, and `SwitchPortVlanChanged`
  fires for an hour after any port's PVID changes.** The drift check used
  to read the MokerLink's `vlan.cgi` page for this, and that page went with
  the swap ([#444](https://github.com/Gerrrt/HomeLab/issues/444)).
  [#482](https://github.com/Gerrrt/HomeLab/issues/482) had asked for it over
  SNMP and was closed because the MokerLink had no Q-BRIDGE-MIB. The CRS326
  has one.
  - **Measured on `neo` over v3 before the module changed:** `dot1qPvid`
    has 24 rows, one per bridge port, and the values match the port map:
    port 1 is 7, `ether17` (`smaug`) is 40, `ether20` is 30. Bridge port N
    is ifIndex N+1, so the series gets the same `ifDescr` port name as the
    IF-MIB ones. `dot1qVlanStaticName` returns no rows, so VLAN names are
    not polled.
  - **The generator needs seven more MIBs** for those two columns, most of
    them an import chain down to TOKEN-RING-RMON-MIB.
    `scripts/snmp-mibs.sh` fetches the four that net-snmp lacks from the
    observium commit already pinned for UPS-MIB.
  - **The regeneration also carries in a change from the v0.31.0
    generator** that #1303 did not pick up (snmp_exporter #1624). Three iLO
    index labels in the `cpqSm2` tables (`cpqSm2CommPort`,
    `cpqSm2NicLocation` and `cpqSm2NicStatsLocation`) now hold the enum
    name instead of the number. No rule or dashboard reads them.

- **[#1377](https://github.com/Gerrrt/HomeLab/issues/1377): Immich's and
  Paperless's databases and Valkeys are off `sensitive`, deployed and
  verified.** #1378 put immich-db and immich-valkey on `immich-backend`,
  and #1379 put paperless-db and paperless-broker on `paperless-backend`.
  Each network is internal and is shared only with its application. Both
  were deployed on `trinity` on 2026-11-10.
  - **The check:** a throwaway container on `sensitive_sensitive` tried
    each of the four. Neither the service names nor the container names
    resolved, and a TCP connect to each backend address timed out.
    miniflux-db, the control, resolved and accepted a connection from the
    same container, so the failures are the isolation and not the probe.
  - **The applications still use them:** no connection errors in either
    log since the restart, Paperless's scheduled mail check succeeding on
    the broker every ten minutes, and live client connections on both
    Valkeys.
  - **miniflux-db stays on `sensitive`.** It requires a SCRAM password,
    and the audit in #1377 put it out of scope with the other listeners
    that require a login.

## 2026-11-10

- **[#421](https://github.com/Gerrrt/HomeLab/issues/421): the range has
  targets.** `build-the-playground.md` §6 ran on `gandalf` after §9 passed.
  - Three targets went onto `vmbr1`, at `172.30.30.100`–`.102`: Metasploitable
    2, Metasploitable 3 (Ubuntu 14.04) and VulnHub's Mr-Robot: 1. Each has a
    static address with no gateway, written into its disk before its first
    boot, and a `clean` snapshot.
  - **SourceForge's Metasploitable 2 download does not match the published
    MD5.** It is a different build from the one VulnHub mirrors and hashes.
    The VulnHub copy is the one in use, and the runbook says to check the
    hash first.
  - Proxmox filters `/dev/zd*` out of LVM, so reaching an image's LVM root
    from the host takes a one-command `--config` override. The runbook
    records it.
  - §8's check four passed over SSH on both Metasploitables. Mr-Robot has no
    login, so it was checked offline.

- **[#421](https://github.com/Gerrrt/HomeLab/issues/421): the range's leak
  reports itself.** `build-the-playground.md` §9 ran on `gandalf` once
  `RangeSubnetLeaked` was deployed, and before any target existed.
  - With forwarding on in `ragnarok` and no NAT, the throwaway guest
    `leaktest` at `172.30.30.199` pinged `1.1.1.1` through it. tcpdump on
    `ragnarok`'s `eth0` saw the requests leave onto VLAN 30.
  - The firewall logged them as a block. Loki returned the
    `172.30.30.199` source, and `RangeSubnetLeaked` fired on the security
    channel. That is ADR-0014's "a leak reports itself", shown by both the
    query and the alert.
  - Teardown: forwarding was turned off, VMID 199 was destroyed, and §8's
    checks one to three passed again. §6, the targets, is next.

- **[#1388](https://github.com/Gerrrt/HomeLab/issues/1388): Home Assistant
  will read the switch over `api-ssl`, read-only.
  [ADR-0111](adr/0111-read-the-switch-from-home-assistant-over-api-ssl.md)
  decides it, and
  [`connect-the-switch-to-home-assistant.md`](runbooks/connect-the-switch-to-home-assistant.md)
  is the procedure. Nothing is deployed yet.**
  - **The integration does not verify the switch's certificate.** In the
    pinned image, 2026.11.1, and on upstream `dev`, the MikroTik
    integration's *Verify SSL certificate* option turns TLS on and sets
    `CERT_NONE` with no hostname check (`coordinator.py`, `get_api`). It
    builds its context without Home Assistant's `util/ssl.py`, so
    `REQUESTS_CA_BUNDLE` is never read. The operator accepted the
    residual. The runbook verifies the certificate once, by hand, from
    inside the container.
  - **No presence.** The integration finds clients in a wireless table or
    a DHCP server's leases, and `neo` has neither. It gives the switch's
    health: CPU, temperature, uptime, port link states and the RouterOS
    update.
  - **Decided:** one pass, `10.0.99.40 → 10.7.7.2:8729/tcp`, above
    *Block access to the untagged LAN*. `api-ssl` on, on the UI's leaf,
    for `10.0.99.40` only, with plain `api` still off. A
    `homeassistant` user in a group with `read,api,test`, so the switch
    refuses the port, PoE, restart, backup and upgrade controls the
    integration creates.
    `network.md` and `security.md` carry it as decided, and
    `swap-the-switch.md` §1.4 points a rebuild at the new runbook.

- **Correction to the #1228 entry below: the eero ping ADR is
  [ADR-0112](adr/0112-probe-the-eeros-by-icmp-from-prometheus.md), not
  ADR-0110.** #1386 and #1384 each merged an ADR numbered 0110 on this date,
  and `check_docs.py` allows one ADR per number. The firebase_messaging
  patch landed first and keeps 0110. The eero ADR moved to 0112, because
  0111 is taken by the switch ADR in #1389, which is still open. The #1228
  entry's text is left as written, still saying ADR-0110, but its link's
  target is changed to the renamed file, because `check_docs.py` fails a
  relative link to a file that does not exist. Every current-state reference
  now names ADR-0112, and README's ADR count, which both PRs had set to 110,
  is 111. The same merges had left
  two diff3 base-marker lines in this file, `||||||| 5f2db11` and
  `||||||| Stash base`, between the entries. They were merge debris, not
  text of any entry, and are removed.

- **Ring events had stopped again, below ADR-0101's patch
  ([ADR-0110](adr/0110-patch-firebase-messagings-header-parsing-locally-until-upstream-ships-a-fix.md),
  [#1383](https://github.com/Gerrrt/HomeLab/issues/1383),
  [#1240](https://github.com/Gerrrt/HomeLab/issues/1240)).**
  - **What was found:** the Ring `event.*` entities on `trinity` had
    recorded no real event in the recorder's ten days, back to 2026-10-31.
    `ring_push_guard`'s parser patch was in place, and there was no
    `KeyError: 'id'`. The log at 00:30 UTC held *Unknown error: Incorrect
    padding, shutting down FcmPushClient*. firebase_messaging 0.4.5 slices
    the `crypto-key` header by position, and some Ring pushes now carry
    `dh=…; p256ecdsa=…` (sdb9696/firebase-messaging#44). The failure comes
    before the push is acknowledged, so FCM resends it and the client dies
    again at every login. So ADR-0101's patch alone did not keep events
    flowing, and #1240's first checkbox is not met.
  - **The change:** `ring_push_guard` gains `fcm_patch.py`, gated to
    firebase_messaging 0.4.5. It reads `dh` and `salt` by name, as upstream
    #43 does. A push it still cannot decrypt is logged and acknowledged
    instead of stopping the client. Tested in the pinned image against the
    library's own code.
  - **Upstream on this date:** ring_doorbell is still 0.9.14, with #540 and
    #556 open, and Home Assistant 2026.11.1 and `dev` both pin it.
    firebase-messaging is still 0.4.5, with #43 and #46 open.

- **[#1248](https://github.com/Gerrrt/HomeLab/issues/1248): the VTech
  monitor stays out of Home Assistant.
  [ADR-0109](adr/0109-leave-the-vtech-monitor-out-of-home-assistant.md)
  supersedes
  [ADR-0102](adr/0102-bridge-the-vtech-monitor-into-home-assistant-from-a-pi-on-skids.md).**
  The bridge's gate was a used phone bought to be rooted for one afternoon,
  and the operator ruled out buying a device solely to make this work. Both
  bridge projects need a rooted phone, for the uprobe capture and for the
  bionic root filesystem. The one way around the phone, the VTech app under
  redroid on an arm64 host, is untested, may be refused by DexGuard, and
  still needs the Pi, so it was set aside. Nothing had been bought or built.
  Both purchases leave *Everything still to buy* (thirteen items to eleven).
  The `heimdall` reservation at `10.0.20.30` and its three planned rows from
  Winterfell leave `network.md` and `security.md`. The removed `security.md`
  passage had named the decision as ADR-0103; ADR-0102 was meant. The
  monitor stays on Skids as an appliance, used through its parent unit and
  the app.

- **[#1178](https://github.com/Gerrrt/HomeLab/issues/1178): every
  `docker run` and `docker create` now states its `--network`, and
  `check_image_pins.py` fails one that does not.**
  - **CI's checkers were the gap.** #1175 had converted only the gitleaks
    steps. The promtool, amtool and `alloy fmt` steps still ran with a network
    and a read-write mount of a fork PR's checkout, and alloy ran as root. They
    now run with `--network none` and a read-only mount, and alloy runs as the
    runner's UID. The dashboard PromQL step had mounted all of the runner's
    `/tmp` read-write to read one file. It now mounts that file read-only.
  - **The convention is now a check.** It had lived in comments in `lint.sh`,
    `validate.sh` and `ci.yml`. The rule is that `none` is expected and
    anything else is allowed if it is spelled out. It has `--self-test`
    fixtures. Read-only mounts are not checked mechanically, because mount
    syntax varies and some runs write by design.
  - **29 of 71 invocations named no network.** 27 of them needed none,
    because each touches only files or volumes or is reached through
    `docker exec`. That includes the throwaway Grafana, Postgres and socket
    proxy that the checks start, and the four helper runs in
    `deploy-agent.sh`. Only Trivy's database download and `lint.sh`'s tofu
    `init` keep a network, and they now say `--network bridge`.

- **[#1228](https://github.com/Gerrrt/HomeLab/issues/1228): the eeros get a
  ping probe, decided in
  [ADR-0110](adr/0112-probe-the-eeros-by-icmp-from-prometheus.md).**
  - **ICMP needs no capability.** `blackbox-latency.yaml` had said an `icmp`
    prober needs CAP_NET_RAW. That was checked against the pinned v0.29.1, with
    every capability dropped, as uid 65534, on a read-only root. `CapEff` read
    0 and `ping_group_range` read `0 2147483647`. Echoes to `10.0.99.1` and
    `10.0.99.20` succeeded over an unprivileged datagram socket. Echoes to two
    eeros timed out, as expected with no pass in place.
  - **Added:** the `icmp_echo` module, the `blackbox-eero` job and its eight
    targets, and `EeroUnreachable`, a warning after five minutes. A route test
    in `validate.sh` keeps it off `urgent`. Home Assistant's lease check stays
    as the household's alert.
  - **Waiting on:** one Winterfell row, `10.0.99.20 → eeros` on ICMP
    `echoreq`. Without it all eight targets read 0, so they merge commented
    out: `prometheus` converges hourly and would otherwise report eight eeros
    down. Winterfell's blocks do not log, so whether an eero answers ping is
    unconfirmed. The row comes first, then a ping from `prometheus`, then the
    targets are uncommented.

- **[#1139](https://github.com/Gerrrt/HomeLab/issues/1139): the lab segment
  is refused at the SOC's web UIs, proved on `odin`.**
  - #1152 put the Wazuh dashboard (`443`) and the Velociraptor GUI (`8889`)
    behind the stack's `caddy`, which answers only Hicks's `10.0.50.0/24`.
    It landed on 2026-10-10 with CI's checks, but the live half of
    [build-the-soc-guest.md](runbooks/build-the-soc-guest.md) §10 was not
    recorded until now.
  - Run from a VLAN 30 host other than `odin`, the runbook's `curl` loop got
    `403` on both `443` and `8889`.
  - This entry records the refusal only. The login from Hicks was not part
    of this run.
  - Nothing changed in the stack.

## 2026-11-09

- **[#1339](https://github.com/Gerrrt/HomeLab/issues/1339): the wiki's move to
  Wiki.js 3.x passed both gates, and
  [ADR-0108](adr/0108-move-the-wiki-to-wikijs-3-by-export-and-import.md)
  decides how it is made.**
  - **The live wiki was on 2.5.316,** though `main` had pinned 2.5.317 since
    #1258. That bump had never been deployed. It was deployed by the
    signed-checkout procedure (`e66cb0c`). The wiki was down for under a
    minute, and git sync initialised cleanly.
  - **Gate 1, read against the 3.3.0 source:** internal-only, Postgres, and a
    `git` storage module all survive.
  - **Gate 2, rehearsed on `oracle` in a scratch project:**
    1. That morning's set, `20261109T044615Z`, was restored and counted:
       108 pages, 806 history rows, 4 users.
    2. A scratch 2.5.317 exported it.
    3. 3.3.0's own importer took it into a fresh 3.3.0 under the stack's
       hardening: 108 pages, the 762 history rows whose page still exists,
       3 accounts and Guest, and the navigation.
  - **What it found:**
    - 3.x stores paths with hyphens, so about 74 URLs change, without
      redirects.
    - The built-in Guests group denies reading.
    - Family loses `read:source` and `read:history`.
    - mermaid renders as code, not as a diagram.
    - `/healthz` is gone.
    - The tables are in the schema `wiki`.
    - The git module does not verify the host key.
  - **What it measured:** uid 1000, a 246 MiB peak, port 3000 only, and it
    boots read-only.
  - **The PR:**
    - pins 3.3.0;
    - moves `db` to `pgdata-wiki3`;
    - maps `/healthz` in Caddy;
    - counts with `search_path` set to `wiki, public`;
    - points `wiki-watch` at 3.x advisories.
  - **Left:** the cutover, and the `Lemmiwinks` PR.
- **[#977](https://github.com/Gerrrt/HomeLab/issues/977): Home Assistant goes
  from 2026.10.4 to 2026.11.1, and the scan drops from 8 critical and 121 high
  to 1 and 42.**
  - **Why by hand:** 2026.11.0 was out on 2026-11-04, and Dependabot's run on
    2026-11-08 did not offer it.
  - **The measurement:** the pinned trivy, with `scan-images.sh`'s flags, on
    both digests. Gone: pillow, bind, curl, zip, pyasn1, go2rtc's Go stdlib
    and `x/net`. Left: Authlib 1.7.2 (the one critical, CVE-2026-96760),
    urllib3 2.7.0, msgpack, oauthlib, setuptools, libexpat, the
    openssh-client packages, and Go stdlib 1.26.5 and `x/crypto` 0.31.0 in
    `/usr/bin/tempio`. The 2026-10-10 reading on the issue found that tempio
    runs only during init and is never on the network. The issue stays open.
  - **The release notes against this install:** the Ring sensors 2026.11
    removes are referenced by no package and no dashboard. `ring-doorbell` is
    still 0.9.14, so `ring_push_guard` still applies (ADR-0101). The change of
    sign for sun offsets affects the new `sun.*` triggers only. The legacy
    `trigger: sun` in `packages/lighting.yaml` still uses its offset as
    written.

- **Caddy refuses compressed request bodies to Actual, as a stopgap for
  [#970](https://github.com/Gerrrt/HomeLab/issues/970).** 26.11.0 ships
  body-parser 2.3.0 (CVE-2026-111181), and Actual parses every body before
  routing and login, with inflation on and no `uncaughtException` handler.
  So one compressed body with trailing bytes, sent by anyone on Hicks,
  crashes the server. This was read from the bundle, not tested.
  `actual.matrix.elysium` now answers 415 to any request with a
  `Content-Encoding` header. Actual's web client never sends one. Upstream
  `master` already has body-parser 2.4.0, but v26.11.0 was cut before it, so
  the rule comes out in the 26.12.0 bump. The same issue's follow-redirects
  row (CVE-2026-116689) traced as unreachable.
- **[#421](https://github.com/Gerrrt/HomeLab/issues/421): `RangeSubnetLeaked`
  is written, and `build-the-playground.md` §8 ran on `gandalf`.**
  - **The rule** is ADR-0014's optional one: any `filterlog` line, block or
    pass, whose source is in `172.30.30.0/24`. It is critical and fires at
    once. That makes 21 Loki rules and 180 in all. §9 will prove it by
    causing a leak, once it is deployed.
  - **§8 ran before §6**, against the roadmap's order, because §9 must run
    before any vulnerable image exists on the machine. Checks one and two
    passed: `vmbr1` holds only `ragnarok`'s tap and has no address, and
    there is no VLAN-aware bridge. Check three passed at `ragnarok`'s make.
  - **Check four failed first,** on a throwaway clone of `tpl-kali` at
    `172.30.30.199`. The template's `interfaces.d/eth0` is a DHCP stanza the
    preseed writes for the Packer build. In a static clone, ifupdown raised
    it beside cloud-init's stanza. dhcpcd fell back to `169.254.x.x` and
    added `default dev eth0 scope link`, so the pings timed out instead of
    being unreachable. Nothing left the bridge. With the stanza gone, the
    check passed. `ragnarok` takes a real lease on `eth0` and is not
    affected. #1341 makes the build remove the stanza. 902 keeps it until
    it is rebuilt.
- **`tpl-kali`'s build now removes its own eth0 DHCP stanza before
  templating.** The preseed writes `/etc/network/interfaces.d/eth0` so the
  build has a network ([#790](https://github.com/Gerrrt/HomeLab/issues/790)),
  and its comment said a clone's cloud-init configured its network on top.
  That was wrong for a static clone. On `gandalf`, a throwaway clone of 902
  at `172.30.30.199` on `vmbr1` raised both that stanza and cloud-init's
  static one. dhcpcd got no lease, fell back to `169.254.x.x`, added
  `default dev eth0 scope link`, and failed `build-the-playground.md` §8
  check four ([#421](https://github.com/Gerrrt/HomeLab/issues/421)).
  `packer/kali.pkr.hcl`'s first provisioner now deletes the file beside
  `cloud-init clean`, for 902 and 910 alike. The installer's `ens18` stanza
  stays, because no `ens18` exists on Kali. `packer-smoke.sh`,
  `make-attack-vm.sh` and `garuda`'s module all set `ipconfig0` to DHCP, so
  their `eth0` still comes up through cloud-init. Neither template has been
  rebuilt with the change yet; until it is, both still carry the stanza.

- **ADR-0089's trigger 3 has fired: Wiki.js 3.x is stable, and the move is
  [#1339](https://github.com/Gerrrt/HomeLab/issues/1339).** `requarks/wiki`
  published `3.0.1`, its first stable 3.x release, on 2026-11-01. Five more
  followed by today, the latest `3.3.0`. `wiki-watch` reported the firing in
  its 2026-11-02 run, in
  [#1298](https://github.com/Gerrrt/HomeLab/issues/1298). The same issue
  lists four advisories published 2026-11-05 that affect the pinned `2.5.317`
  and have no 2.x fix: three stored XSS and one disclosure of unpublished
  pages. Unless a 2.x release patches them, they fire trigger 1 on
  2026-12-05, so the move now has a date. As ADR-0089 requires, the move is
  its own issue. It is gated first on the three things that must survive,
  read against 3.x, the git mirror to `Gerrrt/Lemmiwinks` among them. Then
  comes a restore rehearsal from an ADR-0065 dump. #1298 stays open:
  `wiki_watch.py` keeps it open while a stable 3.x exists, until #1339
  re-aims or retires the watcher.
- **[#574](https://github.com/Gerrrt/HomeLab/issues/574): the current-state
  documents now say the UPS shutdown is armed and not proved.**
  `security.md`'s mains-loss row still said that as of 2026-09-20 nothing
  shuts down on the UPS's signal. That stopped being true on 2026-09-23, when
  steps 0 to 4 of
  [`shut-down-on-the-ups.md`](runbooks/shut-down-on-the-ups.md) put NUT on
  `morpheus` and subscribed `Saruman` and `smaug`. The row now says the
  sequence is armed, `trinity` is not subscribed yet, and the pack is
  unmeasured. `network.md` had never listed the two NUT pass/block pairs
  built that day: `Allow NUT from Saruman` on `igc0.30` and `Allow NUT from
  smaug` on `igc0.40`, each above a `Block NUT to pfSense` for the rest of
  its segment, both to the gateway's own address on `3493`. Both are now in
  their segment's notes. Read over the TrueNAS API the same day: `smaug`
  reports no active alerts, and its UPS reporting graphs hold no data
  points. That is expected for a NUT secondary, which runs no local `upsd`
  for the graphs to read, so it says nothing about whether the subscription
  is up. The rack visit in runbook §5 to §7 still owes the forced-shutdown
  proof and the mains pull.

- **The in-house ntfy topics are renamed so a phone can tell them apart.**
  The iOS ntfy app shows a subscription by its topic name and has no display
  name ([binwiederhier/ntfy#1314](https://github.com/binwiederhier/ntfy/issues/1314)),
  so the three `make gen-secret` names read as three random strings on the
  iPhone. Each name is now its channel's word, a dash, and twelve hex
  characters: `alerts-…`, `urgent-…`, `security-…`, in
  `secrets/sensitive.sops.yaml` and at the end of the three receiver URLs in
  `secrets/observability.sops.yaml`, changed in the same PR. A bare word was
  declined. [#136](https://github.com/Gerrrt/HomeLab/issues/136) asked that
  the names be kept like a credential. And `upstream-base-url` sends ntfy.sh
  the SHA-256 of each topic's URL to wake the iPhone, so `…/urgent` would let
  anyone compute that hash, subscribe to it on ntfy.sh, and see when a page
  is sent. The ntfy.sh pair keep their names, because there the name alone is
  the credential. Android's app gets display names instead
  (`stacks/sensitive/README.md`). The same day, `ScheduledJobNeverRan` for
  `household-copy` and `household-proof` was silenced for ninety days under
  [#455](https://github.com/Gerrrt/HomeLab/issues/455): it is correct while
  no holder is chosen, and it was repeating every twelve hours on the
  in-house channel.

- **[#421](https://github.com/Gerrrt/HomeLab/issues/421),
  [#790](https://github.com/Gerrrt/HomeLab/issues/790): `tpl-kali` (902) is
  built on `gandalf`, and the attack VM `ragnarok` is up,
  `build-the-playground.md` §5.**
  - **Access.** `gandalf` is not clustered, so it has its own `phoenix@pve`
    user and `phoenix@pve!builder` token, made at the build. The grants
    are not quite the entry below's. A second paste, from an older draft
    of the step, ran on `gandalf` the same night, and the token's
    effective privileges after the build still include `PhoenixBuilder`
    on `vmbr1` and `PhoenixIsoCleanup` on `local`. That corrects the entry
    below, which says neither is granted. The `vmbr1` grant is kept, by
    decision: `make-attack-vm.sh` uses it for `ragnarok`'s range NIC, and
    the token already holds `/vms` on a host that is only the range.
    `PhoenixIsoCleanup` buys nothing and was revoked again the same night. The two builds, the two smoke tests
    and the attack VM asked for nothing beyond that set. `phoenix` trusts
    `gandalf`'s own cluster CA and keeps the token in `gandalf.env`, apart
    from `phoenix.env`.
  - **The builds.** The ISO is the 2026.2 installer already pinned for 910,
    fetched onto `gandalf`'s `local` and checked against that hash. The
    first build stopped at validation, because the variables file refuses
    an empty `PKR_VAR_build_password` even for Kali. Sourcing `phoenix.env`
    under `gandalf.env` fixed it, and §5 says so now. The build took
    10 min 33 s and the `-force` rebuild 10 min 41 s. `packer-smoke.sh 902`
    passed after each, which is #790's acceptance. 910's boot-order and 20 s
    fixes were not needed here. `ufw` is inactive on `phoenix`, so no port
    was opened.
  - **The attack VM.** `ragnarok`, VMID 130, is a full clone on `range` with
    4 cores and 8 GiB, made by the new `scripts/make-attack-vm.sh`. `net0` is
    on `vmbr0` by DHCP and took `10.0.30.111`. `net1` is on `vmbr1` at
    `172.30.30.10/24` with no gateway. Both have the firewall flag off. The
    script wrote `99-no-forward.conf` and ran §8's third check: both
    sysctls `0`, no NAT in nft or iptables, and one default route, via
    `10.0.30.1`. That first run took the guest's host key unchecked, and
    its NAT reads would have printed "no NAT" had they failed. Review
    caught both before merge. The script now checks the key against one
    read through the guest agent (ADR-0085's way, with `PhoenixHostKeys`
    granted on `/vms/130` alone) and passes a table only after reading it,
    including legacy `SNAT`. With the grant in place, everything after the
    clone was run against the live `ragnarok` the same night and passed.
    The key read through the agent matched the one the guest reported,
    and an impostor key was refused. That test found a hole of its own:
    `phoenix`'s `ssh_config` multiplexes (`ControlMaster auto`), and a
    reused connection does no key exchange, so an impostor key passed
    until the script set `ControlPath=none`. The clone itself, with the
    preflight, runs at the next make.
  - **#1196's check.** On the fresh clone it read `running`, 0 failed units
    and 0 accounts expiring at the epoch, the check
    [#1196](https://github.com/Gerrrt/HomeLab/issues/1196) owed 902.
  - **What is not done.** Sliver is not installed, there are no targets
    (§6), and §8's first, second and fourth checks and §9 have not run.

- **[#421](https://github.com/Gerrrt/HomeLab/issues/421),
  [#790](https://github.com/Gerrrt/HomeLab/issues/790): `gandalf` is ready
  for `tpl-kali`'s build, `build-the-lab-templates.md` §5 step 2's `gandalf`
  half.** `phoenix@pve` exists on `gandalf` with `PhoenixBuilder` on `/vms`,
  `/storage/range`, `/storage/local` and `vmbr0`, and `PVEAuditor` on
  `/nodes/gandalf`. Nothing is granted on `local-lvm` or `vmbr1`.
  `PhoenixIsoCleanup` was granted on `local` and revoked the same day, from
  review: Kali's build uploads no answer disc, so `Datastore.Allocate` there
  bought nothing. The role omits `Saruman`'s `Pool.*`, which serve
  OpenTofu there. The API certificate was already the node's own and names
  `10.0.30.30`, so nothing was reissued. The Kali 2026.2 installer is on
  `gandalf`'s `local`, checked against the hash in
  `scripts/collect-iso-store-state.sh`, and `kali_iso_file` now defaults to
  it. No token was made: it is made at the build so its secret goes straight
  to `phoenix`. The build, the smoke test and the `-force` rebuild are
  still #790's, from `phoenix`.

- **[#421](https://github.com/Gerrrt/HomeLab/issues/421): `gandalf`'s
  management plane is closed, `build-the-playground.md` §4.** The firewall
  had been off since the install, so ADR-0014's rules did not exist yet and
  the whole of VLAN 30 could reach 8006 and 22. Proxmox's detected
  `local_network` was `10.0.30.0/24`, as it had been on `Saruman`
  ([#566](https://github.com/Gerrrt/HomeLab/issues/566)). `host.fw` now
  carries ADR-0014's three rules and `phoenix`'s 8006 rule. `cluster.fw`
  sets the alias to `10.0.30.30`, which leaves that address alone in the
  `management` set. The firewall was enabled at `policy_in: ACCEPT`, read
  back and then flipped to `DROP`. The session from Hicks stayed up, and §4's
  probe from `morpheus` read `8006 exit=1` and `control exit=0`. The
  flip first stalled on an `overwrite?` prompt, because root's `cp` on
  `gandalf` is `cp -i`, and §4 now says so. There are no guests, so no guest
  NIC needed clearing. There is no collector or alert drill, because
  ADR-0017 gives `gandalf` no agent. §7's read-back at each power-on stands
  in for them.

- **`GuestDiskWillFillIn24h` paged for `garuda`, and the disk goes from 80 to
  120 GB.** `/` went from 51.6 to 57.2 GiB between 21:24 and 21:44 UTC on
  2026-11-08 and was flat afterwards; six hours of window read the one step as
  a climb of 1.2 GiB an hour. Nothing was filling. The step was the OpenVAS
  database (ADR-0093): `/var/lib/postgresql` is 25 GB, all of it the `gvmd`
  database (24 GB) and its 1 GB `pg_wal` floor, on one PostgreSQL 18 cluster.
  Docker held under 1 GB. `apt clean` freed the package cache. With 16 GB free
  after that, the next feed sync or large scan would page again, so
  `tofu/guests.tf` raises `disk_gib`, and `build-the-analyst-workstation.md`
  §14 says how to apply it.

## 2026-11-08

- **[#574](https://github.com/Gerrrt/HomeLab/issues/574): the UPS shutdown
  runbook re-read against the estate before its window, and `trinity`
  decided.** Three things had moved since steps 0 to 4 were built on
  2026-09-23. The rack move put `trinity`, `gandalf`, the console and the KVM
  on the PDU. `Saruman` runs thirteen guests, four in ordered stages, so a
  hung guest per stage could take about 15 minutes against the card's 8. The
  UPS's outlet groups were found, with their shedding settings unread.
  [ADR-0107](adr/0107-subscribe-trinity-to-the-ups-and-bound-saruman-s-guest-stop.md)
  fills the `trinity` row ADR-0049 left open: it becomes a third secondary on
  `10.0.99.1:3493` behind a pass/block pair on `igc0.99`, and the four ordered
  guests get `down=90`, in the rebuild paths too. Review found that raising
  `HOSTSYNC` could never have kept the firewall up while the guests stopped,
  because `Saruman`'s monitor logs out at the start of its halt. So the
  runbook now keeps it logged in (`SHUTDOWNEXIT no` and a `nut-monitor`
  drop-in ordered before `pve-guests`) and sets `HOSTSYNC` to 600. That
  leaves a worst case of about 10½ minutes to the firewall down. The card
  goes to 16 minutes before the window rather than after it, and group 1
  sheds on nothing. Nothing was changed on a host. Step 4b, the 3.6 to 3.8
  changes and the outlet-group read are the first things the window does.

- **A copy run under the wrong `STACK` pruned five observability sets on
  `oracle`, and `backup-volumes.sh` now refuses it.** `ScheduledJobStale`
  fired for `backup-sensitive` and `verify-backups-sensitive` on `trinity`.
  The backup had already recovered: its 04:30 UTC run exited 0. The verify
  had failed since 2026-11-02, because that day's and 2026-11-03's sets were
  written while `oracle` could not be reached and were missing there. The
  04:30 run's copy step caught them up, and the 06:31 verify passed.
  - **The mistake:** while catching up by hand, `make backup
    ARGS=--copy-only` was run on `trinity` without `STACK=sensitive`. The
    systemd units set it and a shell does not, so it ran as `observability`.
    `backups/volumes/` is one directory for every stack on a host, and only
    the far side is per stack. So all seven of `trinity`'s sensitive sets
    were copied into `oracle`'s `backups/volumes/observability`. Retention
    there then kept the newest seven and deleted the five real observability
    sets, `20261004T033010Z` to `20261029T213621Z`. Nothing was exposed:
    the misplaced sets were the same ciphertext as `oracle`'s sensitive
    copies.
  - **Repaired the same morning:** the seven misplaced sets were removed
    after their MANIFESTs were matched against `oracle`'s sensitive copies.
    `make backup ARGS=--copy-only STACK=observability` on `prometheus` put
    the five back from its local sets, each hash-checked on arrival.
    `oracle` again holds all seven observability sets, 2026-10-04 to
    2026-11-08.
  - **The guard:** `copy_offhost` now refuses, before any ssh, every set
    whose MANIFEST names a stack other than the one it copies for. That is
    `STACK`, or `media` for `backup-nas.sh`, which shares the copy step. The
    refusal fails the copy, so the far-side prune never runs. `--self-test`
    plants a set from another stack and checks the refusal, and checks that
    NAS sets still pass. With either half disabled, the test fails.

- **The WAN's receive errors came back on the XB7's gigabit port, and moving
  to its other gigabit port cleared them.** Later on the same day as the
  [#923](https://github.com/Gerrrt/HomeLab/issues/923) move, `em0` flapped
  four times between 20:57 and 20:59 PST on 2026-11-07. `WanReceiveErrors`
  fired at 21:21 and `InternetDownloadSlow` at 22:11, after speed tests that
  had run at about 940 Mbit/s all evening. Scheduled tests then measured
  2–48 Mbit/s down, mostly about 2, while upload held at about 295 and ping
  at about 13 ms. Watched live, `em0` took about 2 input errors per 5 s at
  around 300 packets/s, link `1000baseT <full-duplex>` throughout. A download
  run on `morpheus` itself got about 11 Mbit/s, so the house side and `pf`
  were cleared: no queues and no congestion or limit counters. 200 full-size
  pings to `1.1.1.1` lost none.
  - **Ruled out:** rebooting the XB7 at 09:01 PST did not help, and errors
    were back within half a minute. The Xfinity app found no area outage.
    The gateway's local status page now only points to the app, so DOCSIS
    signal levels were not read; the operator thought a wind advisory was
    in force, but clean pings and the fix that followed point away from the
    coax.
  - **Fixed:** the patch moved to the XB7's other gigabit port, not the
    striped 2.5G one, and `em0` was reseated, at 12:56 PST. Across about
    250,000 packets of real download `em0` counted zero input errors, and
    distant servers ran at about 160 Mbit/s from `morpheus` and 318 from
    `prometheus`.
  - **If it recurs on this port,** the same patch cable is the common
    factor, and it is the next thing to replace.

## 2026-11-07

- **`Saruman` moved from `10.0.30.110` to `10.0.30.20`**
  ([#421](https://github.com/Gerrrt/HomeLab/issues/421),
  [`build-the-playground.md`](runbooks/build-the-playground.md) §3). The
  hypervisor no longer sits inside ImaginationLAN's `.100–.200` DHCP pool, the
  pool the attack VM will lease from. The `.20` rules and export were added
  first and the `.110` ones removed only after every path had been checked
  over `.20`: the Alloy push, NUT, the ISO store's NFS mount, `8006` from
  Hicks (and refused from `morpheus`), and `phoenix`'s API call with TLS
  verified. The same 10 guests stayed running throughout. The new pfSense
  rules kept their copy descriptions, which end in `(.20)`.

  §3 had listed two things that name the address. A grep of the repository
  found six more on the hosts: the NUT pass, the host firewall's
  `local_network` alias, the API certificate's names, `phoenix.env`, the
  Mac's `known_hosts` and its SSH config. If the alias had stayed at `.110`,
  the next DHCP client to lease `.110` would have joined Proxmox's
  `management` set. The cutover also turned up a trap: `ifreload` starts
  with `#!/usr/bin/env python3`, and root's dotfiles put mise's Python first,
  so a plain `ifreload -a` failed with `ModuleNotFoundError` and changed
  nothing. Under `env -i` with the system PATH it worked. Boot was never at
  risk, because `networking.service` runs with systemd's PATH. §3 now
  records all of this, and the twelve ADRs that quote `.110` carry a note.

- **`DiskIoErrors` fired on a healthy disk, and its ATA pattern now needs the
  kernel's prefix.** `oracle` sent it at 22:33 and 23:28 UTC, each time
  clearing 15 minutes later. The disk was fine: no kernel I/O error, SMART
  passing, 0 pending, 0 uncorrectable, reallocated steady at 32. The match
  was `fwupd-refresh`, which runs about twice a day and logs "failed to add
  device /sys/.../ata2/.../sr0: ... No medium found" for the empty DVD drive.
  `ata[0-9]+.*failed` read the sysfs path as an ATA error. The pattern is now
  `ata[0-9]+(\.[0-9]+)?: .*failed`, the form the kernel writes, and
  `security.test.yaml` holds the fwupd line as a case that must not fire and
  a `COMRESET failed` that must.

- **Correction to the 2026-10-07 [#847](https://github.com/Gerrrt/HomeLab/issues/847)
  entry: the wiki's cutover ran that day.** That entry says "Not yet done on
  `oracle`", and `docs/architecture.md` and `docs/network.md` went on saying
  so. The host says otherwise: the leaf went into `/etc/wiki/tls` at 13:38
  UTC, the verified checkout at `/opt/wiki/HomeLab` fetched at 15:26, and
  `wiki-caddy` was created at 15:27, publishing 80 and 443. Port 80 answers
  `308` to https, 443 serves the lab-CA leaf for `lemmiwinks.matrix.elysium`,
  the Site URL is `https://lemmiwinks.matrix.elysium`, and both blackbox
  targets are https. The operator confirms the Hicks pass to `443/tcp`.
  Found on a health check of `oracle`. The two current-state documents now
  say the cutover is done.

- **[#421](https://github.com/Gerrrt/HomeLab/issues/421): the range host is
  installed, and it is `gandalf`.** The ThinkCentre M80q bought on
  2026-10-05 got Proxmox VE 9.2 on its 256 GB NVMe. It never set up the
  Windows it shipped with. The operator named the node `gandalf`, and
  [ADR-0106](adr/0106-name-the-range-host-gandalf-and-leave-ifrit-to-its-disabled-amt.md)
  records why: `ifrit` stands to the M80q as `shiva` stands to the DL360, the
  management plane, and on this box that is Intel AMT. The firmware prompt to
  unconfigure Intel ME was answered Y, AMT was left disabled, and WLAN and
  Bluetooth are off in firmware, so `lspci` lists the I219-LM alone. Read
  from the host rather than the order:
  - **Memory:** 32 GB as a mixed pair, one Samsung and one Crucial 16 GB
    DDR4-2666, running at 2666. It is not the Crucial 3200 kit #421 named.
  - **Range disk:** an Intel SSD DC S3520 960 GB, reported as 894 GiB, not
    the 1 TB the roadmap row said. SMART read Media_Wearout 090, 7,927,198 ×
    32 MiB written (about 254 TiB), 49,071 power-on hours, 8 reallocated
    sectors and none pending. Its self-test log held one short test, at a
    lifetime of 6 hours, so the log was probably cleared before resale. It
    became the single-disk pool `range` (`ashift=12`), after `wipefs`
    cleared an empty DOS partition table, and Proxmox storage `range`.
  - **Setup:** the ARC is capped at 4 GiB, because the installer only caps
    it on a ZFS root. `/etc/network/interfaces` is the runbook's §2 on
    `nic0`, PVE 9's name for the I219, with `tso off gso off` on it.
    `vmbr1` has no port and no IPv4 address. The repositories are
    No-Subscription and the host is upgraded.
  - **Checks:** after one reboot onto the `7.0.14-28-pve` kernel, the
    offloads, the ARC cap and the pool all held. The UI answers on
    `https://10.0.30.30:8006` from Hicks.
  - **The port:** on `neo`, `ether20` read PVID 30, untagged in VLAN 30 and
    in no tagged list, admitting untagged frames only, with BPDU guard on.
    The host's MAC was learned there in VLAN 30. §3 onward, `Saruman` to
    `.20` first, is the next sitting.

  The RAM and the range disk leave the roadmap's buy table, and about
  thirty current-state files now say `gandalf`. The ADRs keep `ifrit`, and
  the five that decide things about the host carry a note.
- **[#923](https://github.com/Gerrrt/HomeLab/issues/923): the WAN cable was
  half the fault, and the XB7's 2.5G port was the other half.** The factory
  Cat6 from the XB7 to `morpheus`'s `em0` went in on 2026-11-01, but speed
  tests stayed poor. On 2026-11-07 a wired Hicks desktop at 1 Gbps measured
  about 20 Mbit/s from Cloudflare, with 11 ms to `1.1.1.1` and no ping loss.
  `em0` negotiated `1000baseT <full-duplex>`, yet `netstat -I em0` showed
  767,696 input errors in 92.6 M packets since boot. Watched live, about 44
  of every ~460 inbound packets were bad per 5 s, about 10 %, at idle.
  `dev.em.0.mac_stats` counted 385,009 CRC errors and 1,017,957 receive
  length errors, with zero symbol and alignment errors: frames that decode
  but arrive mangled. With the patch moved from the XB7's striped 2.5G port
  to a gigabit port, 21 five-second samples showed zero input errors, and
  two 50 MB downloads ran at about 79 MB/s (about 630 Mbit/s, under `em0`'s
  gigabit cap). The cable leaves the buy table, and
  `move-into-the-32u-rack.md` §6.1, which had said to use the 2.5G port,
  now says not to.
- **`prometheus` and `oracle` run Ubuntu 26.04 LTS, and have since
  2026-10-15.** `node_os_info` on both changed from 24.04.5 to 26.04.1 between
  18:46 and 19:46 UTC that day; `hardware.md` and `network.md` still said
  24.04 until `check_versions.py` failed on all four rows on 2026-11-07.
  The 2026-10-08 oomd check in
  `observability.md` stays as written: it was 24.04 that day.
- **[#444](https://github.com/Gerrrt/HomeLab/issues/444): `neo` is the
  CRS326, polled over SNMPv3.** The MikroTik CRS326-24G-2S+RM took over as the
  main switch at about 23:50 UTC on 2026-11-05, under the MokerLink's name and
  address, on RouterOS 7.24.6. The repository still polled `10.7.7.2` as the
  MokerLink, over v2c, so the switch's scrape was down from 23:56 UTC and
  `InstanceDown` paged until it was silenced the next day; the switch answered
  SNMPv3 throughout. The snmp-exporter now has a `crs326` module and an
  `auth_neo` block (v3 authPriv, SHA/AES, user `prometheus`), the MokerLink's
  module, community and key are gone from config, render and the key-backup
  check, and `snmp-verify.sh` fails a GETBULK answer to a junk community again
  instead of warning, since no device needs the MokerLink's exception.
  `snmp-walk.sh` stays, with its defaults now the exporter's. Phase 2's last
  two steps were done on 2026-11-07: the switch's HTTP service is off, and the
  two pfSense passes to `10.7.7.2:80` (from Hicks, and the blackbox probe from
  `prometheus`) are deleted. `pfctl -sr` on `morpheus` then showed exactly two
  rules to the switch: SNMP from `10.0.99.20` and HTTPS from Hicks. **The old
  community is refused:** from `10.0.99.20` the pre-cutover `snmp-verify.sh`
  got no answer to it, while the switch returned a 121-row v3 walk of its
  forwarding table the same minute. That walk is also the port map, read
  rather than assumed: the MokerLink (with `prometheus` and `oracle` behind
  it) on `ether2`, `trinity` on `ether3`, the UPS card on `ether4`, `smaug` on
  `ether17`, `Saruman` and its iLO on `ether18` and `ether19`, and nothing
  learned on `ether20`, which is `ifrit`'s and dark until its build.
- **A correction to the 2026-11-06 entry below**, from the as-built details
  read back at the rack on 2026-11-07. U14 holds the MokerLink, reused as a
  plain switch for the two laptops, not the TP-Link. The KVM was **not**
  cabled as decided on 2026-10-15: `morpheus` is on port 8, `trinity` 7,
  `Saruman` 6, `smaug` 5 and `ifrit` 4. The keyboard drawer has no support
  rails; the U23 shelf, mounted upside down, holds its underside. The UPS
  outlet groups were read: the PDU on group 1, the laptops' chargers on group
  2, the MokerLink on group 3. The MokerLink was factory-reset, with SNMP off,
  before it went back in, so the community that leaked on 2026-08-20 is gone
  from it too; each group's turn-off and turn-on settings are
  still unread. `Saruman`'s iLO reports eight healthy modules trained at
  2400 MHz.
- **The WAN port takes CRC errors.** `morpheus`'s `em0` counted 500,000 to
  790,000 input errors a day from 2026-10-28 to 2026-10-30, none from
  2026-10-31 to 2026-11-02, and about 182,000 on 2026-11-07, all CRC, with no
  symbol or alignment errors. Re-seating the factory lead in the XB7 did not
  stop them. It is the physical layer; the lead's route and the XB7's other
  port are what is left to try.
- **Docker on `prometheus` now waits for `10.0.99.20`, and a container that is
  healthy without its ports now pages**
  ([ADR-0105](adr/0105-hold-docker-until-the-monitoring-hosts-address-exists.md)).
  The move into the 32U rack power-cycled every host. `prometheus` booted
  at 23:46 on 2026-11-05 with no carrier on its USB NIC. The link came
  at 21:02 on 2026-11-06 and the address at 22:28.
  `systemd-networkd-wait-online` had given up at 23:48:26, after its default
  two minutes. `network-online.target` was reached anyway and dockerd
  started the stack. `alloy` and `ingest-proxy` publish on `10.0.99.20`.
  Docker logged "cannot assign requested address" for 6514, 9090 and 3100
  and ran both containers with no networks and no published ports, both
  `Up (healthy)`. `EndpointUnreachable` on `10.0.99.20:9090` and `:3100`,
  and `InstanceDown` on `alloy:12345`, fired from 22:28. `docker restart`
  did not repair them. `docker compose up -d --force-recreate` did, by hand,
  on 2026-11-07. Firewall, Suricata and DHCP logs, and the ingest endpoints,
  were dark for about 25 hours.
  `systemd/host/homelab-wait-address.service` now holds `docker.service`
  until the address is assigned, with no timeout
  (`make install-host-units`). `ContainerNetworkingMissing` reads the new
  15-minute `port-state` job, which compares each container's declared port
  bindings with the ones Docker published. Runbook:
  [`recover-a-container-without-its-ports.md`](runbooks/recover-a-container-without-its-ports.md).

## 2026-11-06

- **[#919](https://github.com/Gerrrt/HomeLab/issues/919): the estate is in
  the 32U rack.** Moved on 2026-11-06 by
  [`move-into-the-32u-rack.md`](runbooks/move-into-the-32u-rack.md), in the
  same window as the switch swap
  ([#444](https://github.com/Gerrrt/HomeLab/issues/444)), and exactly as the
  2026-10-12 layout planned it: the UPS at U1–U2, the DL360 at U3, the PDU at
  U4, `smaug` on its side at U5–U9, the laptops at U10 and U12, the TP-Link at
  U14, `morpheus` and `trinity` at U15 and U16, `ifrit` at U18, the panel,
  cable manager and CRS326 at U19–U21, a vented blank at U22, and the console
  (KVM U23, drawer U24, the N1700W U25–U32), with U11, U13 and U17 left as
  air. The KVM and PDU maps were cabled as decided on 2026-10-15. The 9U
  frame's Rack table in `hardware.md` gave way to the 32U table, which absorbed
  the *Planned: a 32U rack* section, so three links in older entries here
  that named that section and the `planned/` drawing now go to those files as
  they stood before the move, pinned to commit `32f3678`: the targets they
  meant, kept alive rather than redirected to the rack as built; `network.md`'s Location column
  moved with the hosts, `smaug` from the media room to U5–U9 and `trinity`,
  `prometheus` and `oracle` off the shelf; the diagram's rack panel is the 32U
  layout; and `diagrams/planned/rack-32u.svg` moved to `current/` as built.
  `smaug`'s long cord to the media room is retired: it is on PDU outlet 3.
  The six move parts left the roadmap's buy table. **Not done in the window:**
  `Saruman`'s eight RDIMMs were not fitted, so it stays at 128 GB and the
  kit stays on the buy table, and which UPS outlet group feeds the PDU was not
  read. `ifrit` is racked and off until the playground build
  ([#421](https://github.com/Gerrrt/HomeLab/issues/421)).

## 2026-10-28

- **A ninth camera, the eighth's lease, and the Skids pool rows read with
  them**
  ([#1283](https://github.com/Gerrrt/HomeLab/pull/1283),
  [#1284](https://github.com/Gerrrt/HomeLab/pull/1284)).
  The 2026-10-26 entry below left `network.md`'s camera row at seven
  addresses with a note that the eighth was missing. `morpheus`'s lease table
  for Skids was read on 2026-10-27 and matched against Home Assistant's Ring
  device registry, whose eight device ids carry the cameras' MAC prefixes:
  the eight Ring leases were the eight devices, and the new camera's prefix
  was one the row already listed. A third floodlight was connected on
  2026-10-28 and a second read that day showed its lease, one more with a
  prefix the row already had; `network.md`, `security.md`,
  `enable-suricata.md` and the diagram said eight cameras and now say nine,
  and the row is `camera-01…09`. Home Assistant had not reloaded the Ring
  integration when this was written, so it still listed eight. The first
  read also showed that all but two of the pool addresses in the table had
  changed, the base station's with its re-enrolment of 2026-10-25, so the
  alarm hub, the VTech monitors, the Litter-Robot, the white-noise machine
  and four of the five Echos carry their new addresses. The fifth Echo held
  no lease at either read, and the two VTech units, which share a prefix,
  now share a row. One lease at each read was locally administered, matched
  no row, and is not in the table. Nothing reserved moved.

## 2026-10-26

- **The Ring Alarm's sensors and keypads are paired, and ring-mqtt sees them**
  ([ADR-0104](adr/0104-bring-the-ring-alarm-into-home-assistant-through-ring-mqtt.md),
  [#1283](https://github.com/Gerrrt/HomeLab/pull/1283)).
  The 2026-10-22 entry below left every sensor and keypad `waiting-for-join`.
  The base station was re-enrolled on 2026-10-25, both keypads joined it that
  day, and the sensors joined on 2026-10-26 once they had fresh batteries.
  - **ring-mqtt fell over when the hub went.** At 18:50 UTC on 2026-10-25
    Ring listed no base station for the location, ring-mqtt exited on *"No
    assets (alarm hubs or beam bridges) found"*, Docker restarted it, and its
    next pass ended in *"No devices found"*. It then sat with nothing for a
    day: it asks the hub for its device list once, when it connects at start,
    and a broker reconnect or Home Assistant's birth message only republishes
    what it already holds, so the birth message from Home Assistant's 04:30
    restart could not have found the sensors either way.
    `connect-the-ring-alarm.md` now says so.
  - **The stale devices went first.** Home Assistant had kept the six devices
    of 2026-10-22, *unavailable* since the crash and carrying no label or
    area. They were deleted in its UI before the restart, so the new entities
    took plain entity ids.
  - **Fourteen devices in one pass.** The restart's discovery found the alarm
    panel, the base station, two keypads, six contact sensors and four motion
    sensors, every one at `commStatus: ok` and none waiting to join, and Home
    Assistant made 79 entities of them. Two battery sensors carry a `_2`
    suffix because a camera already held the name; the packages read labels,
    not entity ids, so nothing minds. The range extender of 2026-10-22 was
    not re-paired. Which sensor watches which door stays out of this file,
    as the cameras' rooms do.
  - **An eighth camera, through the core integration.** One camera was
    reconnected and one added on 2026-10-25. Home Assistant's nightly restart
    at 04:30 reloaded the Ring integration, which builds its device list once,
    at setup, and it listed eight. `network.md`, `security.md`,
    `enable-suricata.md` and the diagram said seven and now say eight. The
    new camera's lease had not been read when this was written, so
    `network.md`'s camera row still carries seven addresses and a note below
    the table says the eighth is missing; the row itself gains a MAC prefix
    one of the older cameras had all along. Which room the new camera covers
    stays out.
  - **ring-mqtt's memory with the alarm loaded.** 60 MiB two minutes after
    the restart with fourteen devices, against its 256 MiB ceiling, beside
    the 48 MiB idle figure in `compose.yaml`'s comment. The ceiling stands.

## 2026-10-22

- **The Ring Alarm integration is deployed in Home Assistant**
  ([ADR-0104](adr/0104-bring-the-ring-alarm-into-home-assistant-through-ring-mqtt.md),
  [#1256](https://github.com/Gerrrt/HomeLab/pull/1256)). The entry on
  moving Home Assistant's Ring entry, further down this date, left it "not
  yet deployed"; this is that deployment.
  - **Deployed.** `make up STACK=sensitive` started Mosquitto and ring-mqtt
    and recreated Home Assistant on its second network. All 21 services
    with a healthcheck passed; ring-mqtt has none, by design.
  - **ring-mqtt is on its two networks only.** It is on `mqtt` and
    `ring-egress`, not `sensitive`, which the review asked for.
  - **Signed in by the runbook.** `connect-the-ring-alarm.md` signed
    ring-mqtt in to the Ring location owner's account with 2FA, and Ring
    rotated the token on the first connection, as ADR-0104 expects.
  - **Home Assistant's MQTT integration loaded.** It signed in to the broker
    as `homeassistant`.
  - **The device list missed Home Assistant once.** ring-mqtt published it
    three minutes before Home Assistant connected, and the broker keeps
    nothing. ring-mqtt resent it 15 seconds after Home Assistant's birth
    message, and the alarm's entities arrived. Which devices, and what
    state they are in, stays out of this file, as camera coverage does
    (`docs/security.md`).

- **Memos holds its first real notes, ahead of the household copy's holder**
  ([#145](https://github.com/Gerrrt/HomeLab/issues/145),
  [ADR-0059](adr/0059-add-memos-to-the-sensitive-tier-for-notes-and-keep-documentation-in-docs.md);
  refs [#455](https://github.com/Gerrrt/HomeLab/issues/455)). The
  household wanted one place for a plan the two of them had been keeping
  in two assistants, and Memos is that place. ADR-0059 said nothing real
  until ADR-0023's off-estate copy existed with its staleness visible, and
  for Memos that copy is further off than for the rest of the tier: `make
  household-copy` carries Immich's library and a Paperless export and
  nothing else, so even once #455 has its holder, `memos-data` is not on
  the drive. What Memos has is the nightly volume set on `oracle`, age
  ciphertext, off-host and not off-estate. The operator accepted that on
  the day, because the plan also lives in both assistants and Memos is not
  its only copy; carrying `memos-data` in the household copy is now owed
  under #455, and `roadmap.md`, `architecture.md` and the stack README say
  so from this entry on. What changed on the instance,
  all of it settings in the database and none of it in `compose.yaml`:
  public access turned off, so a signed-out visitor on Hicks can no longer
  browse *Public* memos (none existed); the content length limit raised
  from 8192 to 32768 bytes for a long pinned memo; Mekenna's account made
  an instance admin, because in Memos 0.31 only a memo's author or an
  instance admin can edit it and the plan is meant to be edited by both; a
  Space for the plan with both accounts as Space admins (0.31's
  Spaces: a members-only feed, joined by accepting an invitation from the
  inbox); and *Protected* as the default visibility on both accounts, since
  a *Private* memo is invisible to the other account. Checked on `trinity`
  without logging in: `/api/v1/instance/profile` returned
  `"accessMode":"INSTANCE_ACCESS_MODE_PRIVATE"`, `GENERAL` still
  `"disallowUserRegistration":true`, and `MEMO_RELATED`
  `"contentLengthLimit":32768`. The stack README's *Memos* section is
  unchanged: registration is still closed behind the first account, and the
  backup still names the same three things.

- **Home Assistant's Ring entry moved to the Ring location owner's account,
  and the Ring Alarm got a way in**
  ([ADR-0104](adr/0104-bring-the-ring-alarm-into-home-assistant-through-ring-mqtt.md)).
  - **Why the account changed.** Turning the indoor cameras' motion detection
    off for `presence.yaml` failed every time with "Error communicating with
    Ring API". The entry was a shared user, and Ring does not let a shared
    user change device settings.
  - **The upgraded role was worse.** Upgrading that user's access in the Ring
    app made Ring's API return zero locations and zero devices to it, even
    after a fresh sign-in, so every Ring entity went unavailable.
  - **Re-added as the owner.** All seven Ring devices came back, including
    both floodlights and a garage camera Home Assistant had never seen.
    Home Assistant restores removed entities by unique id, so the cameras'
    labels survived, though the indoor cameras' entity ids gained a room
    prefix. Motion detection then switched off as intended.
  - **The alarm still could not come in that way.** The core integration's
    library does not speak Ring's alarm websocket, so the base station's
    sensors and keypads stayed invisible. Mosquitto and ring-mqtt are
    written for that: two hardened services, with the broker on an internal
    network of its own.
  - **Not yet deployed.** The sign-in and the MQTT integration are
    [`connect-the-ring-alarm.md`](runbooks/connect-the-ring-alarm.md), after
    merge.

- **Homepage is gone from `trinity`, and #1250 is closed**
  ([ADR-0103](adr/0103-retire-homepage-and-serve-the-household-page-from-glance.md),
  [#1250](https://github.com/Gerrrt/HomeLab/issues/1250)). `make up` removed
  Homepage and recreated Glance and Caddy, and 20 of 20 services were
  healthy. `home.matrix.elysium/` answered 302 to `/household`, which read
  458 photos, 22 videos and 0 documents, and `/tier-ca.crt` still served.
  Deploying `trinity` first did not avoid a gap: `prometheus` kept probing
  Homepage's old path until its converge timer pulled, and `SiteDown` for
  `homepage` went pending without firing. Once pulled, `household-page` read
  `probe_success` 1. The converge timers had been stopped before that by a
  red `main`, caused by ghcr.io throttling a pull in the gosu-skip check.
  That was re-run green, and #1253 adds a retry.

- **Homepage is retired, and the household's page is Glance's**
  ([ADR-0103](adr/0103-retire-homepage-and-serve-the-household-page-from-glance.md),
  [#1250](https://github.com/Gerrrt/HomeLab/issues/1250)). The operator
  asked whether Homepage was still needed once Glance had grown. Little was
  left that it did alone: the household's directory and two read-only
  numbers. It used 191 MiB to Glance's 31. A Household page in Glance now
  carries both. It was rendered live on `trinity` with the two keys Homepage
  used, renamed in SOPS and not reminted, and read 458 photos, 22 videos and
  0 documents. `home.matrix.elysium` keeps its name and serves it. The
  Homepage service, its config, its trust bundle and its copy of the reader
  token are gone. Not deployed yet.

- **Glance gets a page per subject**
  ([ADR-0100](adr/0100-grow-glance-into-a-homelab-page-and-keep-the-operators-lists-in-sops.md),
  [#1250](https://github.com/Gerrrt/HomeLab/issues/1250)).
  Home had grown into everything at once, so it was cut back to search,
  bookmarks, time, weather and the estate in brief. The rest moved to Read,
  Watch, Sports & Markets, Homelab and Network & Storage. Maintenance is new:
  27 scheduled jobs against their allowed age, the open `security` issues,
  pending updates and reboots, certificates by days left, and releases, all
  from metrics Prometheus already held and GitHub's public API. Rendered live
  on `trinity` before it was written down, at 18 MiB. Its first reading showed
  three jobs whose last run had failed: `converge-sensitive`, `snmp-verify`
  and `check-versions`.

- **ADR-0102 accepted: the VTech RM7764HD monitor comes into Home Assistant
  by a bridge on Skids**
  ([ADR-0102](adr/0102-bridge-the-vtech-monitor-into-home-assistant-from-a-pi-on-skids.md),
  [#1248](https://github.com/Gerrrt/HomeLab/issues/1248)). The camera has no local API, and VTech says so. The
  community bridge for its app family decodes its TUTK stream on the LAN,
  and needs an arm64 host on the camera's segment and a rooted phone once.
  The decision is a Raspberry Pi, `heimdall`, at a reserved address, three
  host-scoped rows from Winterfell, an authenticated restream read on
  demand, and the key extraction as the gate: the Pi is not ordered until
  the keys come out of the phone. The phone and the Pi entered *Everything
  still to buy*.
- **Presence automations** (`presence.yaml`). With a second person's phone
  in the Companion app, `zone.home` counts both adults:
  - Indoor cameras stop motion detection while anyone is home.
  - Ten minutes after everyone leaves, the dimmable lights go off, the
    thermostat goes to away and the TV goes off. A *House is empty* flag,
    kept across restarts, records it. The sunset lights and the 19:00 show
    time skip while it is on.
  - The first one home brings back the thermostat's schedule and, after
    dark, the shared rooms' lights. Both reconcile when Home Assistant
    starts, so a restart mid-wait or an arrival while it was down still
    ends right.

  A *Someone else is home* switch covers a babysitter with the child. The
  Honeywell away is a permanent hold at 61 °F by default, seven degrees
  under the schedule. On a heat pump that recovery leans on backup heat, so
  the away temperature is to be raised in the integration's options.

## 2026-10-21

- **The tier's root is a download.** A household phone with the Home
  Assistant app installed could not sign in: the app refused the tier's
  certificate, because the phone had never seen the tier's root and nothing
  on the estate served it — section 6 of
  [`build-the-tier-ca.md`](runbooks/build-the-tier-ca.md) said *distribute*
  and left the how to the operator. Caddy now serves `certificates/tier-ca.pem`
  at `https://home.matrix.elysium/tier-ca.crt`, the same file it already
  mounted for its ACME client, public by design. The phone fetched it past the
  browser's one-time warning, installed it as a CA certificate, and the app
  signed in. The runbook and the stack README now say so.
- **#1218 closes: the LG TV in Home Assistant**
  ([ADR-0097](adr/0097-reach-the-lg-tv-from-home-assistant-and-wake-it-across-the-vlan.md)).
  Every item is done:
  - the reservation at `10.0.40.40`, with a static ARP entry;
  - the three rules (`3001` passed, `3000` rejected, `9/udp` passed), probed
    from `trinity`;
  - the TV paired over TLS;
  - the request-forgery condition checked;
  - the wake built and shown working from standby;
  - the CasaBonita tripwire at 0.

  The last item, raising `socketPath` host validation upstream, is
  home-assistant-libs/aiowebostv#759. It was opened by the household after
  reading the project's AI policy. It keeps only the TV's path and connects
  on the main connection's origin, and was tested with a stubbed connection.
  ADR-0097's request-forgery residual stands until Home Assistant pins an
  aiowebostv release with it.

- **Evening routines, and a correction to Bedtime**
  (`kid_bedtime.yaml`, `tv_room_evening.yaml`, `bedtime.yaml`). This corrects
  the 2026-10-19 entry *"Home Assistant's first automations are packages in
  git"*, which had `bedtime.yaml` starting the white-noise machine at the
  adults' bedtime. That machine is in the child's room, and the adults' own
  has no connection, so Bedtime no longer touches it. The child's routine now
  runs it. From 19:00 the room's Hue sleep scene dims to 25% and the noise
  rises from 30% to 80% with a green night light. At 19:45 the lights go out
  and the night light turns red. The room is reached through UI labels,
  because the repository does not name a child's room. The TV room's evening
  is show time at 19:00 (TV on, Mood scene, Prime Video open) and a bedtime
  nudge at 21:00 on the living-room Echo, not every Echo.

- **Glance's probe is live, and #1223 is closed**
  ([#1223](https://github.com/Gerrrt/HomeLab/issues/1223)). Prometheus did
  not see the target at first, because the deployment checkout on
  `prometheus` had not pulled #1242: the mounted `targets/blackbox.yaml`
  still carried its 2026-10-07 mtime. Once it pulled, the file reloaded at
  17:51 UTC, and `probe_success{name="glance"}` read 1 with HTTP 200 over the
  verified tier chain. The roadmap entry leaves with this.

- **The start page gets a blackbox probe**
  ([#1223](https://github.com/Gerrrt/HomeLab/issues/1223)). `glance` was
  added beside `homepage` in `prometheus/targets/blackbox.yaml`, probing
  `/api/healthz`. The probe could not be run from `prometheus` itself:
  `trinity` has no route to the exporter's port and no SSH trust for the
  host. So it was run on `trinity` with the same pinned exporter image, the
  same `http_2xx_tier_ca` module, the tier CA, and the name resolved through
  `morpheus`. It reported `probe_success 1`, status 200 and a verified chain,
  the same as Homepage's probe on the same address and port, which
  `prometheus` already probes.

- **Ring's push receiver kept dying, and a local patch keeps it up**
  ([ADR-0101](adr/0101-patch-ring-doorbells-push-parser-locally-until-upstream-ships-a-fix.md),
  [#1240](https://github.com/Gerrrt/HomeLab/issues/1240)). After the first-batch
  deploy, the log showed `KeyError: 'id'` from `ring_doorbell`'s push parser,
  then "Shutting down push receiver due to 3 sequential errors", at 13:12 and
  again seconds after the 14:09 restart (29 errors in 72 hours). Some Ring
  pushes have had no `ding.id` since July. Upstream has open fixes and no
  release since February. So no Ring motion or doorbell event was reaching
  Home Assistant, and the new doorbell alerts could not fire.
  `ring_push_guard` is the tier's first custom integration. It is ours, it is
  read-only and gated to 0.9.14, and it applies the upstream PRs' id
  fallbacks and skips what it cannot parse. Tested in the pinned image: the
  original raised on an id-less push, and the patch passed three id-less
  pushes and a malformed one through the real `_on_notification` without an
  exception.

- **Glance's Homelab page is deployed**
  ([ADR-0100](adr/0100-grow-glance-into-a-homelab-page-and-keep-the-operators-lists-in-sops.md),
  [#1223](https://github.com/Gerrrt/HomeLab/issues/1223)). After the merge,
  `make up STACK=sensitive` reported all 21 services healthy, with each of
  Glance's three config files matching what was mounted. The four lists
  arrived in the container as JSON. Both pages answered 200 over the tier's
  TLS, the icons were served from the container, and no widget showed an
  error. Glance held 8 MiB under its 96 MiB ceiling. YouTube's feeds, which
  had answered 404 earlier the same day, were serving again, and the
  Homelab tab filled.

- **A first batch of everyday automations** (`night_brightness.yaml`,
  `doorbell.yaml`, `movie_mode.yaml`, `litter_robot.yaml`), picked from
  CCOSTAN's and frenck's published configurations for the devices this house
  has:
  - **A late-night brightness cap.** From 20:00 to 06:00, a Hue light a
    person turns on is held to 25%. It watches every Hue light, so no room is
    named.
  - **Doorbell alerts.** The phones, a pop-up on the TV, and the Echos
    outside quiet hours. The doorbell is found through a label, because its
    entity id names the door it covers.
  - **Movie mode.** The TV room drops to its Mood scene when the TV comes on
    after dark, and its lights are restored when the TV goes off.
  - **The Litter-Robot.** Reminders with buttons when the drawer is full or
    the litter low, and cat-health alerts: a weight drop against each cat's
    own baseline, or no visit all day.

  The templates were rendered with Home Assistant's own engine against fake
  states before merge, because `check_config` does not render them.

- **Glance grows a Homelab page**
  ([ADR-0100](adr/0100-grow-glance-into-a-homelab-page-and-keep-the-operators-lists-in-sops.md),
  [#1223](https://github.com/Gerrrt/HomeLab/issues/1223)). It was asked for
  after comparing the first page with a fuller Glance page. Home gained
  tickers, bookmarks, YouTube and Reddit tabs, NBA scores, trending
  repositories and a host panel. Homelab is new: consoles by category,
  uptime badges with 24-hour and 7-day figures, hosts, pools, per-VLAN
  traffic, the UPS, the last speed test, Saruman's VMs and upstream releases.
  Both pages were rendered against the live Prometheus on `trinity` before
  they were written down. That run showed two findings that were already
  true. Saruman had sent nothing since 2026-10-19, so the VM panel says so.
  YouTube's feeds answered 404 to every URL form, which is
  glanceapp/glance#910. The tickers, bookmarks, channels and subreddits went
  into SOPS as one-line JSON. Icons are vendored, not fetched from a CDN.

- **Glance is deployed at `start.matrix.elysium`**
  ([#1223](https://github.com/Gerrrt/HomeLab/issues/1223)). With the `start`
  override on `morpheus` and both keys in SOPS, `make up STACK=sensitive`
  created Glance and recreated Caddy for its alias, and all 21 services came
  up healthy. The page answered 200 over the tier's TLS, Glance held 6.6 MiB,
  and the twelve household checks were green. Its first Estate reading was 7
  alerts firing, 23 of 23 probes up and 48 of 49 targets up. The alerts and
  the one target down (`snmp` on `10.0.30.10`) were already firing before the
  deploy. Following said the `glance` user follows nothing yet, which was
  true.

- **Glance's two keys are in SOPS**
  ([#1223](https://github.com/Gerrrt/HomeLab/issues/1223)). Miniflux's user
  `glance` was created, not an administrator, with Fever on. Its key went
  into `secrets/sensitive.sops.yaml` from Miniflux's own record of it, and
  the reader token from Homepage's copy, neither printed. Fever answered
  `auth: 1` to the key, and the reader proxy answered the token. Since #1224
  merged on 2026-10-20, `make up STACK=sensitive` had needed these two keys
  and would have stopped at render without them; nothing had been deployed
  in between.

- **The HomePod rows exist, with a NAT, and Home Assistant cannot add the
  HomePods yet** ([#1226](https://github.com/Gerrrt/HomeLab/issues/1226)).
  The three rows went in above *Block access to Skids*, and AirPlay answered
  from `trinity`. Discovery did not: the rule passed the queries, and a
  capture showed the HomePods never replied. They ignore mDNS from another
  subnet. An outbound NAT on the Skids interface now sends `trinity`'s
  traffic to them as `10.0.20.1`, and pyatv's scan finds all three
  (`10.0.20.21` HomePod, `.22` and `.23` HomePod mini, Companion on `49153`).
  Home Assistant's config flow still finds none. In its zeroconf mode pyatv
  0.18.0 asks only for `_device-info._tcp`, the one service the HomePods do
  not answer (postlund/pyatv#2929). The #223 tripwires read 0 on every
  segment the same night.

- **Three HomePods are reserved at `10.0.20.21`–`.23`**
  ([#1226](https://github.com/Gerrrt/HomeLab/issues/1226)). The HomePods
  had been removed from Apple Home on 2026-10-20, which resets a HomePod and
  takes it off Wi-Fi. Three were set up again on Skids, and all three were on
  their reservations by 03:25, read from the lease lines in Loki. The fourth
  is not set up again yet, and `.24` is kept for it. ADR-0099's rows are
  still to be created.

- **The eeros have reserved addresses, and Home Assistant watches them**
  ([#1228](https://github.com/Gerrrt/HomeLab/issues/1228),
  `packages/eero.yaml`). All eight units held pool leases, and
  `network.md`'s rows for them were stale. Kea reservations below each pool
  went in on 2026-10-20. Hicks, Skids and Degens get `.11`–`.13`,
  `.11`–`.13` and `.11`–`.12`, and every unit had moved by 00:05, read from
  the lease lines in Loki. Each address was matched to its row by vendor
  prefix, and the household named the floors that the prefix could not tell
  apart. One sensor per unit reads its renewals in the last two hours from
  Loki, and an alert fires when one stops. The alert script that the
  thermostat and eero packages share is renamed `household_alert`.
- **`network.md` uses the house's own floor names.** The house has a main
  floor (kitchen, living and dining rooms, bedrooms, offices) and a basement
  (media room, playroom). The tables said "Upper floor" for the main floor
  and "Lower floor" for the basement, and both are corrected.

## 2026-10-20

- **The Roomba is driven through Alexa, not directly**
  (`packages/roomba.yaml`). The household's Roomba 105 Combo is an x05
  model, which the core `roomba` integration does not support: its
  documentation says so, the robots refuse its local MQTT connection, and
  home-assistant/core#148741 closed without a fix. So no firewall row was
  opened. The robot was linked in Alexa through iRobot's skill, and three
  scripts send the living-room Echo a text command
  (`alexa_devices.send_text_command`). It is one-way and cloud-dependent,
  and status stays in the iRobot app.

- **Thermostat alerts, and no thermostat control**
  (`packages/thermostat.yaml`). Read through Honeywell's API, the thermostat
  runs its own schedule: auto mode, a scheduled 66 °F, and a temporary hold
  at 67 °F ending at 22:00, when its next period begins. A setback from Home
  Assistant would only become a temporary hold the next period overrides, and
  a sudden jump would defeat the heat pump's gradual recovery. So the
  schedule stays on the thermostat, and Home Assistant watches. It alerts on
  the hallway under 60 °F or over 82 °F for half an hour, humidity under 25%
  or over 65% for two hours, emergency heat switching on (reported, never
  switched), and the thermostat unreachable for an hour. Review found two
  gaps before it merged. A restart dropped pending alerts, so each condition
  is a template binary sensor instead, re-evaluated at start. And the
  integration marks the thermostat available whenever Honeywell's API
  answers, never reading the device's `is_alive`. So the gateway is also
  watched on the network: it renews its lease hourly, and two hours without
  a renewal in Loki alerts. The RedLINK radio between gateway and thermostat
  stays unwatched.

- **The thermostat is in Home Assistant**, through Honeywell's cloud and
  with no firewall rule. Its RedLINK internet gateway, a THM6000R, is
  `appliance-03` on Skids, leased at `10.0.20.122` since 15:49 that day. The
  core *Honeywell Total Connect Comfort (US)* integration brought a
  `climate` entity, indoor and outdoor temperature and humidity, and an
  emergency-heat switch. The switch means the system is a heat pump, and no
  automation is to turn emergency heat on.

- **The HomePods get a decision before they get a rule**
  ([ADR-0099](adr/0099-control-the-homepods-from-home-assistant-and-leave-their-audio-out.md),
  [#1226](https://github.com/Gerrrt/HomeLab/issues/1226)). Read in pyatv
  0.18.0, control runs from Home Assistant to the HomePod: unicast discovery
  on `5353`, AirPlay on `7000`, and AirPlay 2 event and data channels on
  ports the HomePod picks. Audio runs the other way. pyatv's stream opens
  timing and control listeners on random ports on Home Assistant's side, and
  the HomePod sends to them. So control is decided, with three outbound rows
  to four reservations, and audio stays out. The HomeKit Bridge entries
  created in the UI the night before are to be removed, because control
  lives in Home Assistant.

- **A *Get attention* button in Home Assistant** (`packages/attention.yaml`).
  One press blinks one room's lights four times and has that room's Echo
  announce a short message, so someone working there knows they are wanted.
  The Echo stays quiet while it is on do not disturb, and the lights still
  blink. The room is an owner's office, so the package targets two labels
  set in the UI, `attention_lights` and `attention_speaker`, and the
  repository never names the room. The blink is Hue's short flash, which
  returns each light to the state it was in.

## 2026-10-19

- **Glance is authored as the operator's start page, beside Homepage**
  ([ADR-0098](adr/0098-add-glance-as-the-operators-start-page-beside-homepage.md),
  [#1223](https://github.com/Gerrrt/HomeLab/issues/1223)). It was asked for in
  Homarr's shape and without Homarr's weight. Glance 0.8.7 was booted on
  `trinity` under the compose options before the service was written:
  read-only with no tmpfs, nothing written outside its mounts, CapEff 0,
  13–14 MiB. Every household health path answered through Caddy, and
  Prometheus and Miniflux each refused a placeholder key over verified TLS.
  Miniflux's REST API turned out to be off by ADR-0057, so the feeds go
  through a Fever key on a user of their own. The panel templates were
  rendered against a mock Prometheus and Fever, and a `<script>` in a feed
  title came out escaped. Trivy found four HIGH denial-of-service findings in
  the image's Go runtime, all weighed in the ADR. Not deployed: the Miniflux
  user, two SOPS keys and the `start` override come first.

- **The TV wakes from Home Assistant**
  ([#1221](https://github.com/Gerrrt/HomeLab/pull/1221),
  [#1218](https://github.com/Gerrrt/HomeLab/issues/1218)). The TV's MAC went
  into SOPS, read from the TV through the paired webOS client and never
  printed. `make up STACK=sensitive` deployed it with the first automations
  from earlier in the day, and all 20 services came up healthy. The TV was
  turned off with the remote and on again from Home Assistant, and a capture
  showed one unicast magic packet per press. *Quick Start+* kept the TV's
  network up throughout, so the static ARP entry was not needed for this
  test, and a wake from deep standby is untested.

- **The TV's rules exist, and the TV is paired**
  ([#1218](https://github.com/Gerrrt/HomeLab/issues/1218)). `mediatv` was
  reserved at `10.0.40.40`, below CasaBonita's pool, and the three rules
  ADR-0097 decided were created. From `trinity`, `3001` answered TLS 1.2 and
  `3000` was refused at once. Before pairing, ADR-0097's condition was
  checked from inside the Home Assistant container: an anonymous websocket
  `GET` to every service it reaches changed nothing. Each API that can act
  answered 401, 403 or 405, or redirected to a login, and the rest only read.
  Home Assistant then paired with the OLED65CX, with every connection on
  `3001`. The static ARP entry for the TV was added on `morpheus` the same
  day. The wake from standby is still to build and prove.

- **The LG TV gets a decision before it gets a rule**
  ([ADR-0097](adr/0097-reach-the-lg-tv-from-home-assistant-and-wake-it-across-the-vlan.md),
  [#1218](https://github.com/Gerrrt/HomeLab/issues/1218)). LG ThinQ was ruled
  out by reading the library the pinned image ships: `thinqconnect` 1.0.14
  has no TV type. The LG webOS integration needs the TV on `3000` or `3001`.
  Its library tries plaintext `3000` first and falls back to TLS only on a
  refusal, so the rule passes `3001`, **rejects** `3000` and passes `9/udp`
  for Wake-on-LAN. A static ARP entry on `morpheus` lets the unicast wake
  reach a sleeping TV, and the TV's full MAC goes into SOPS rather than the
  repository. Review found that the library also connects to whatever
  input-socket URL the TV returns, a blind request forgery from `trinity`.
  It is accepted on a condition #1218 checks before the rules are created,
  that nothing reachable from `trinity` acts on an anonymous `GET`, and the
  fix is to be raised upstream.

- **Home Assistant's first automations are packages in git**
  (`stacks/sensitive/home-assistant/packages/`). `lighting.yaml` turns the
  shared rooms' Hue lights on before sunset and off at sunrise, and
  `bedtime.yaml` adds a bedtime script with an optional timer set from the UI.
  The entity registry showed Ring, Litter-Robot and Tuya already connected
  through their config flows, so there was nothing to connect. A
  UPS-on-battery alert sent to ntfy from Home Assistant would only repeat
  `UpsOnBattery`, which already pages through Alertmanager. So
  `homelab_rack.yaml` gains an on-battery sensor and a runtime-remaining
  sensor for the dashboard, and no notification.

## 2026-10-16

- **A temperature probe for the UPS card and a switched PDU join the table**
  ([#919](https://github.com/Gerrrt/HomeLab/issues/919)). The AP9641 card
  has a sensor port and nothing measures rack ambient, so an APC AP9335T
  probe is to buy; the existing SNMP job polls the card, and a generator
  change follows. The 10-outlet strip gives way to a switched, SNMP-managed
  PDU of the APC AP7900B class, because four hosts have no BMC and a hung
  one needs someone at the rack today. Eight outlets suffice once the
  screen's brick and the KVM move to the UPS's own outlets. The PDU is a
  management-plane device: its segment and hardening are an ADR before it
  is cabled, and the outlet map in `hardware.md` is redrawn then. Ten rows
  become twelve.
  - **Eight accessories join the same day**, one row each so each leaves as
    it arrives: a serial console cable for the CRS326, labels for every
    lead and port, a rack light, a bonding strap for the frame, a cable
    tester for the in-wall runs, power-side cable management, levelling
    feet if the floor needs them, and a tenkeyless keyboard that fits the
    10.8" drawer. None gates the move; the runbook fits whichever have
    arrived. Twelve rows become twenty.

- **`mjolnir` gets 2U four-post rails, and two bought rows leave the table**
  ([#919](https://github.com/Gerrrt/HomeLab/issues/919)). The rails the UPS
  sits on now sag under it; `hardware.md` had already said it needs rear
  support. A 2U four-post pair rated above its weight joins *Everything
  still to buy*, Rack Solutions 2UKIT-109 named for its 10–31.75" range,
  75 lb rating and 18-gauge steel, and the move runbook racks the UPS on
  them and leaves the old rails out. The short patch leads in the VLAN
  colours and the spare M6 cage nuts leave the table: the operator already
  has both. Eleven rows become ten.

- **`ifrit`'s range disk is a SATA SSD in the Tiny's bay, not an NVMe swap**
  ([ADR-0096](adr/0096-fit-ifrits-range-disk-as-a-sata-ssd-in-the-tinys-bay.md),
  [#421](https://github.com/Gerrrt/HomeLab/issues/421)). The move runbook had
  the 1 TB drive replace the 256 GB M.2 because "there is nowhere to fit
  both". Lenovo's PSREF sheet says otherwise: the first-generation M80q takes
  a 2.5" SATA drive as well as one M.2. The operator chose SATA, so the
  256 GB M.2 stays as the boot disk and the 1 TB SSD carries the guests.
  ADR-0017's *Disk* row is superseded and carries the note; its premise,
  flash over spindles, stands. The roadmap row becomes a 2.5" SATA SSD; the
  bay's tray and cable are already in the chassis, checked the same day, so
  no kit joins the table. The runbook's §1.3 fits the drive in the bay
  instead of swapping the M.2.

## 2026-10-15

- **Both front-mounted trays wobble, so they get four-post support rails**
  ([#919](https://github.com/Gerrrt/HomeLab/issues/919)). The keyboard
  drawer at U24 and `ifrit`'s Tiny tray at U18 are mounted and move under
  hand pressure with every ear screw tight. Both are front-only mounts: a
  10.8" sliding tray with no rear support, whose reviewers tied its slider
  rears to their cabinet, and a 6.6" hinged tray. Neither is a bad part; a
  29" four-post frame gives their rears nothing to rest on. The operator
  chose rails for both over a fourth vented shelf for the Tiny. Two pairs
  of adjustable 1U four-post support rails join *Everything still to buy*,
  ten rows to eleven, and the move runbook fits them before each tray and
  fastens the tray's rear to them. The kit was chosen on 2026-10-16: Rack
  Solutions 1UKIT-109, for a stated 10–31.5" range, a 45 lb rating and a
  cabling crossbar the drawer's slider rears can tie to. Both parts are now
  footnoted in [`hardware.md`](https://github.com/Gerrrt/HomeLab/blob/32f367827b5edc32e61b73cd2e7cac7e8487e8f7/docs/hardware.md#planned-a-32u-rack).

- **The KVM goes on a shelf, and the console and power maps are decided**
  ([#919](https://github.com/Gerrrt/HomeLab/issues/919)). The screen, the
  CRS326, `ifrit`'s Tiny mount, `trinity`'s tray and the keyboard drawer are
  mounted. The drawer and the Tiny mount leave *Everything still to buy* by
  its rule, so twelve rows become ten. Both maps are in
  [`hardware.md`](hardware.md#console-and-power-maps).
  - **The KVM's ears leave a gap.** The MT-VIKI 801UK-L is sold as a half-U
    device, so its ears take two adjacent holes of a unit's three. The holes
    are not evenly spaced, so any two adjacent ones put the chassis about
    8 mm off centre. No two-hole ear can centre it. It goes on a third 1U
    vented shelf at U23 instead, which takes all three holes and needs no
    drilling. Drilled full-height ears and a full-1U replacement KVM were
    weighed and declined: a drill for the one, a new switch and eight cable
    sets for a cosmetic offset for the other.
  - **KVM ports count in the power-up order** of the move runbook's §7,
    since the switch selects port 1 at power-on and `morpheus` is the first
    host brought up from the console: `morpheus`, `trinity`, `Saruman`,
    `smaug` if its rear VGA is used, then `ifrit`. `smaug` is new to the
    list: racked, it loses the monitor beside it.
  - **PDU outlets follow the rack from the bottom up**, the external bricks
    together at the far end where they only block each other. The number is
    a label only; the rule is that a cord's outlet tells you its device. Both
    laptops' chargers go on the UPS's own outlets beside the TP-Link, which
    keeps the map the same whether the DL360 has one supply or two. One
    check joins the runbook: which UPS outlet group feeds the PDU, and
    whether that group's switching settings fit ADR-0049 and the power-up
    order. No document records the groups.
  - The switch's ports are not reordered: the captured map stands.

## 2026-10-14

- **`ifrit` arrived, and a VGA card for it was ordered**
  ([#421](https://github.com/Gerrrt/HomeLab/issues/421)). Its rear has DP
  and HDMI only, and the KVM is VGA, so Lenovo FRU `01AJ935`, a VGA card for
  optional port 1, replaces the DisplayPort card in that slot. It is recorded
  in `hardware.md` beside the RAM and NVMe still to buy.

## 2026-10-13

- **The rack move's parts, `ifrit`'s upgrades and `Saruman`'s memory are on
  the buy list** ([#919](https://github.com/Gerrrt/HomeLab/issues/919)). The
  roadmap's *Everything still to buy* had been empty since 2026-09-25.
  The 32U move's parts had been listed only in its runbook. #1179 added
  `smaug`'s shelf there too, against the roadmap's rule that a planned
  purchase goes in the table. Its rack, `Saruman` and cable rows join
  `ifrit`'s two, twelve in all. The VESA mount, `trinity`'s tray and the
  velcro are on hand.
  - **`Saruman` gets eight more 16 GB RDIMMs, for headroom** (the operator,
    today). Its iLO, read today, shows eight 16 GB DDR4 RDIMMs, dual-rank,
    rated 2400 and third-party, one per channel in slots 1, 4, 9 and 12 of
    each CPU. Eight more fill every channel's second slot alike, for 256 GB.
    They go in during the move window, while the DL360 is out of the rack.
  - **The XB7-to-`morpheus` factory cable is its own row, needed now.**
    [#923](https://github.com/Gerrrt/HomeLab/issues/923) says that cable
    should not wait for the rack move, so it is separate from the pack of
    short leads the move needs.

## 2026-10-12

- **The screen fits 8U, and the plan's open questions are closed** ([#919](https://github.com/Gerrrt/HomeLab/issues/919)).
  The N1700W's bare panel measures 13" (about 330 mm) tall, under the 8U
  mount's 355.6 mm. It stays at U25–U32, and the 9U fallback in the entry
  below, which would have moved U17–U24 and re-racked the CRS326, is not
  needed. The entry's other open items are closed the same day: the KVM's
  lead sets reach the DL360 at U3, `trinity`'s USB photo disk goes on
  `trinity`'s own tray, and the rails need no reading beyond fitting at
  29" (the DL360's and the TP-Link's already do; a new shelf's listing must
  say it fits).

- **The 32U rack is built, at 29", and laid out again**
  ([#919](https://github.com/Gerrrt/HomeLab/issues/919)). The frame was
  assembled on 2026-10-11 and is set to 29" post to post, the old 9U frame's
  depth, measured today. No document had recorded a depth until now: the
  runbook only said to copy the old one. The frame wobbled at first because
  its screws were not yet tightened; depth had nothing to do with it.
  - **What changed in the plan.** The console moves to the very top
    (screen U25–U32, keyboard drawer U24, KVM U23), which puts the keyboard
    at about 112 cm rather than 90 cm. `smaug` comes into the rack on its
    side at U5–U9, which retires its long cord to the media room. The spare
    units become single gaps: one over each closed-lid laptop, and one
    between `trinity` and `ifrit`. 29 of 32 units are used, with no headroom
    left.
  - **What was measured.** The TS150 is 15" × 7" × 17" upright and about
    20 lb with its drives. On its side it is 7" tall, exactly 4U, so with a
    shelf it takes 5U. The house's in-wall runs reach the patch panel at
    U19.
  - **What is done.** The CRS326 was racked at U21 today, unpowered and
    uncabled. Its cabling stays in the move window.
  - **Still open.** The screen panel's height: over 355 mm and U17–U24 each
    drop one unit. The adjustment range of every four-post rail and shelf
    against 29". Where `trinity`'s USB photo disk sits. Whether the KVM's lead
    sets reach the DL360 20 units below. The plan is in
    [`hardware.md`](https://github.com/Gerrrt/HomeLab/blob/32f367827b5edc32e61b73cd2e7cac7e8487e8f7/docs/hardware.md#planned-a-32u-rack) and drawn in
    [`diagrams/planned/rack-32u.svg`](https://github.com/Gerrrt/HomeLab/blob/32f367827b5edc32e61b73cd2e7cac7e8487e8f7/docs/diagrams/planned/rack-32u.svg).

## 2026-10-11

- **The SOC's CA is minted offline, by a cert tool pinned by its sha256**
  ([ADR-0094](adr/0094-vendor-the-wazuh-cert-tool-and-mint-the-soc-ca-offline.md),
  [#1008](https://github.com/Gerrrt/HomeLab/issues/1008)).
  - **What was found.** The `wazuh-certs-generator` image's entrypoint
    downloaded `wazuh-certs-tool.sh` with no checksum, fell back silently to
    Wazuh's dev bucket, and sourced it as root over the certificate directory.
    The file at that URL changes in place (last modified 2026-09-23).
  - **The fix.** The tool is vendored byte for byte in
    `stacks/soc/wazuh/certs-tool/`, with its GPLv2 text, by
    `scripts/vendor-wazuh-certs-tool.sh`. `scripts/wazuh-certs-mint.sh` is the
    `certs` profile's entrypoint in `soc` and `scratch`. It refuses unless the
    sha256 matches `VENDORED`, and runs with `network_mode: none`.
    `CERT_TOOL_VERSION` is gone. `validate.sh` checks the pin on every run.
  - **Proved** on the real service definition, writing to a scratch directory:
    the pinned tool minted the same 12 files, modes and owners as the image's
    own entrypoint, and every leaf verifies against the new CA. A tool with
    one byte added was refused, with nothing written. Inside the container,
    `curl` could not resolve Wazuh, and only `lo` exists.
  - **Nothing on `odin` changes** until the next mint. The certificates there
    stay valid; this changes how the next ones are made.

- **The gosu skip becomes a rule, and Immich's Postgres falls under it**
  ([#980](https://github.com/Gerrrt/HomeLab/issues/980), following
  [#995](https://github.com/Gerrrt/HomeLab/issues/995)).
  - **The rule.** [`scripts/gosu-skip.txt`](../scripts/gosu-skip.txt) lists
    the repositories whose `/usr/local/bin/gosu` the scan skips. An entry
    must meet two conditions: the image runs gosu only when started as root,
    and every service runs it as `999:999`. `scan-images.sh` and
    `check_compose_health.py` both read it, where each had matched
    `postgres:*` on its own.
  - **Both halves checked.**
    - `check_compose_health.py` holds every service of a listed repository
      to `999:999`.
    - The new `check_gosu_skip.sh` boots each pinned image of one as
      `999:999` with a stand-in gosu that leaves a marker: a first start on a
      scratch volume, then a restart against the cluster it made. Both must
      come up with no marker. A root-started control must leave it.
    - It runs in CI and in `validate.sh`. Run with the service-user boot
      swapped for root, it fails on all three images and names the gosu
      command line.
  - **Why Immich qualifies.** `immich-docker-entrypoint.sh` sets up its config
    and execs the official `docker-entrypoint.sh` unchanged. Both gosu calls
    keep the `id -u = 0` gate, uid 999 is `postgres` inside it, and
    `immich-db` already runs as `999:999`.
  - **Checked.** The pinned trivy on
    `ghcr.io/immich-app/postgres:17-vectorchord0.4.3`: 20 critical and 122
    high without the skip, 16 and 67 with it. That is exactly the 59 gosu
    rows, four of them critical. The other 16 criticals stay. #980's own
    trace has them unreachable, and the issue stays open on them.

## 2026-10-10

- **`garuda` is enrolled in `odin`'s Wazuh and Velociraptor**
  ([#921](https://github.com/Gerrrt/HomeLab/issues/921) phase 2,
  [ADR-0092](adr/0092-enrol-garuda-in-odins-soc-with-debian-packages-staged-on-odin.md),
  [`build-the-analyst-workstation.md`](runbooks/build-the-analyst-workstation.md)
  §11). It is the first Linux guest in either.
  - **Wazuh.** Agent 4.14.8, enrolled as agent 009, Active. The password went
    in on standard input, and its hash matched `odin`'s.
  - **Velociraptor.** Client 0.77.3, from a `.deb` the server built. It is
    connected, and the server counts 7 client connections.
  - **The lab.** `WazuhAgentsNotConnected` now expects `garuda` and is
    quiet.

- **OpenVAS is set up on `garuda`, and its fence is proved**
  ([#921](https://github.com/Gerrrt/HomeLab/issues/921) phase 3,
  [ADR-0093](adr/0093-run-openvas-on-garuda-on-demand-scoped-to-the-domain-by-nftables.md),
  [`scan-the-lab-with-openvas.md`](runbooks/scan-the-lab-with-openvas.md) §7).
  - **Setup.** Kali's `gvm` packages, every unit disabled at boot. The feed
    import took over an hour after `gvm-setup`.
  - **The fence.** The scanner runs in its own network namespace, `gvmscan`,
    whose only route to the segment is a macvlan, `scan0` at `10.0.30.63`,
    behind an nftables `netdev` egress filter. It drops every frame — IP, ARP
    and raw — to anything but the six, so NASL's `send_frame`/ARP paths are
    caught, which an IP-only cgroup fence (the first try) could not. No second
    NIC and no host forwarding; a veth carries only MQTT to the host broker.
  - **The proof.** From the namespace: `arping` and TCP/ICMP to out-of-scope
    `10.0.30.40` dropped, the in-scope `10.0.30.50:445` connected, the drop
    counter rising. A review drove the move from the cgroup form; a veth-NAT
    form was set aside because garuda's Docker drops forwarding.

- **`WazuhIngestionStalled` could not see a dead filebeat, so
  `WazuhAlertsNotIndexed` now does**
  ([#1011](https://github.com/Gerrrt/HomeLab/issues/1011)).
  - **The gap.** The rule sums index calls across every index. The pinned
    dashboard bulk-writes `wazuh-monitoring` every 900 s and
    `wazuh-statistics` every 5 minutes (the plugin's defaults, read from the
    4.14.8 image), and the manager writes vulnerability state through its own
    indexer connector. With filebeat dead, alerts stop reaching the indexer
    and the sum never reaches zero. The SOC runbook's §10 check had the same
    blind spot.
  - **The fix.** The manager-state collector exports analysisd's
    `alerts_written`, and `opensearch.alloy` turns on per-index stats but
    keeps only the indexing counter for `wazuh-alerts-*`. The new rule fires
    when alerts were written and none indexed. A quiet SIEM writes no alerts,
    so it stays quiet. A missing alerts-index series also fires, so the rule
    can't go blind.
  - **Proved.** promtool covers the gap, a quiet SIEM, healthy traffic, the
    midnight index rollover and a missing series. The relabel ran in the
    pinned Alloy against fixture series: it kept exactly the alerts-index
    counters and the node and cluster series. Who writes what was read from
    the images' code; the lab was not reachable to watch it live.
  - **Not deployed yet.** The collector and Alloy run on `odin`, the rules on
    `alexander`, both on VLAN 30.

- **`garuda` enrols in `odin`'s Wazuh and Velociraptor: authored**
  ([#921](https://github.com/Gerrrt/HomeLab/issues/921) phase 2,
  [ADR-0092](adr/0092-enrol-garuda-in-odins-soc-with-debian-packages-staged-on-odin.md)).
  It is the first Linux guest in either.
  - **Packages.** Two Debian packages, staged on `odin` beside the six's MSIs
    and served on `8448`, which now also answers `.62`:
    - the Wazuh agent 4.14.8, pinned in `stacks/soc/linux-agents.yaml`. Its
      hash agrees with Wazuh's apt index, which is covered by a good
      signature on `InRelease`;
    - a Velociraptor 0.77.3 client `.deb`, built by the server with its
      config inside. A trial build in the server container succeeded.
  - **Alerting.** `WazuhAgentsNotConnected` expects garuda's agent while
    garuda's Alloy is up, with three new promtool cases.
  - **Install.** Garuda's runbook §12 has the steps. The enrolment password
    goes in on standard input only.

- **`make validate` had passed the history secret scan in every worktree
  without reading a commit.** gitleaks is not installed on the monitoring
  host, so `validate.sh` ran it in docker with only the checkout mounted. A
  worktree's `.git` names a directory outside that mount. gitleaks then exits 0
  with "0 commits scanned" and "no leaks found", and validate printed PASS.
  The docker fallback now mounts the common git directory too. The scan moved
  into `scripts/gitleaks-history.sh`, which CI's *Secret scan* job also calls.
  It fails a scan of zero commits. CI's full clone was never affected: its
  last run on `main` scanned 944 commits. This was found while triaging the
  gitleaks image's CVEs
  ([#1013](https://github.com/Gerrrt/HomeLab/issues/1013)).

- **A bigger clone of a Debian-installer template now grows its `/`**
  ([#1128](https://github.com/Gerrrt/HomeLab/issues/1128)).
  - **The fault.** Both preseeds used partman's `atomic` recipe, which puts
    swap after `/`. A clone given a larger disk than its template kept `/` at
    the template's size: `garuda` got 59.7 GB of 80.
  - **The fix.** An expert recipe: the ESP, then `/` to the end of the disk,
    and no swap partition. It is in `packer/kali/preseed.cfg.pkrtpl` (910, and
    902 when `ifrit` builds it) and `packer/debian/preseed.cfg.pkrtpl` (903).
  - **Proved.**
    - 910 and 903 were rebuilt with `-force`, in 25m58s and 8m20s, and both
      passed `packer-smoke.sh`.
    - A clone of each with 16 GB added came up with `/` last and grown, no
      swap, and cloud-init `done`:
      - 910 at 80 GB: `/` 79 GB.
      - 903 at 48 GB: `/` 47 GB.
  - **Existing clones keep their layout.** `garuda` was already fixed in place;
    `dot-debian` is the template's own size, so there is nothing to grow.

- **Kali clones come up with cloud-init again**
  ([#1127](https://github.com/Gerrrt/HomeLab/issues/1127)).
  - **The fault.** On a clone's first boot, cloud-init's generator could be
    cut off before it enabled `cloud-init.target`, so the guest got no user,
    no key and kept the template's hostname. It happened on 2 of 7 first
    boots of template 910: `garuda`, and one of four reproduction clones.
    On `garuda`'s first boot sslh's generator (from `kali-linux-headless`)
    aborted beside it, and did not on its second boot.
  - **The fix.** `packer/kali.pkr.hcl` links `cloud-init.target` into
    `multi-user.target`, so cloud-init no longer depends on its generator. It
    also masks sslh's generator, keeping the package.
  - **Proved.** 910 was rebuilt with the fix, and 12 of 12 first boots of
    disposable clones ran cloud-init. On the last 4, checked properly, sslh's
    generator no longer aborts. An earlier version of the check matched its
    own command in the journal, so it counted an abort on every boot; the
    baseline's sslh figures were void, its cloud-init ones were not.

- **The domain's six had fallen out of `golem-nightly`, and were put back.**
  - **What was found.** The job selected only `odin` (160). Each tofu destroy
    of a domain guest had used the provider's default purge, which removes
    the VMID from every backup job. That covered the #448 rebuild and the
    endpoints' `-replace` (#1092). Nothing said so.
  - **The fix.** The six are back in the job, beside `odin` and `garuda`.
    The guest module now sets `purge_on_destroy = false`.
  - **The check.**
    - Guests golem must hold carry the Proxmox tag `backup`.
    - `collect-guest-state.sh` exports `homelab_guest_backup_expected` and
      `homelab_guest_backup_selected`, the second read from
      `/etc/pve/jobs.cfg`.
    - `GuestNotInBackupJob` fires after an hour.

- **The CVE scan skips one file: gosu in `postgres`**
  ([#995](https://github.com/Gerrrt/HomeLab/issues/995)). This reverses the
  same day's decision on #995 to keep the issue open with no ignore entry.
  - **What it skips.** `scripts/scan-images.sh` passes
    `--skip-files usr/local/bin/gosu` for `postgres:*` references only. gosu in
    any other image is still reported.
  - **Why.** All 25 rows in both pins were Go stdlib in gosu. Upstream won't
    release for scanner-only CVEs, and gosu never runs here: every Postgres
    service starts as `999:999`.
  - **Guarded.** `check_compose_health.py` fails any `postgres:*` service
    that doesn't start as `999:999`, because the skip is honest only while
    gosu can't run.
  - **Checked.** The pinned trivy on `postgres:18.6`: 25 findings without the
    skip, 0 with it. The next scan closes #995.

- **The Docker socket proxies stop serving `archive`, `export`, `top` and
  `changes`**
  ([Tecnativa/docker-socket-proxy#182](https://github.com/Tecnativa/docker-socket-proxy/issues/182)).
  - **What was open:** with `CONTAINERS=1`, the image's template allows the
    whole `/containers` prefix. On `prometheus` all four GETs answered 200
    through the estate's proxy, served by the daemon as root. A HEAD on
    `archive` was enough to show that: it returns a stat header and no file.
  - **What the clients use,** from the proxy's request log since its 10-07
    start: `/containers/json`, `/containers/{id}/json`,
    `/containers/{id}/logs`, `/networks`, `/version`, `/info`, `/_ping` and
    `/events`. Nothing else.
  - **The fix:** the six compose proxies and `deploy-agent.sh`'s
    `alloy-socket-proxy` run
    [`stacks/observability/docker-socket-proxy/haproxy.cfg`](../stacks/observability/docker-socket-proxy/haproxy.cfg).
    It is upstream's v0.5.0 template with the prefix rule replaced by those
    three paths. The image pin is unchanged.
  - **The proof:** `check_socket_proxy.sh` runs it in CI. On upstream's
    template the same check fails: every refused path reaches the daemon,
    `export` streams 43 MB, and `%2Farchive` and `json/../archive` get there
    too, because the daemon decodes and redirects.
  - **Deploying it:** `make up` on each Docker host, and `deploy-agent.sh` for
    `oracle` and `trinity`. `reload-config.sh` now restarts the proxy, so a
    later change to `haproxy.cfg` alone also lands.

- **`garuda` reports to the lab, is backed up, and passed §9 apart from its
  desktop check, which was not run**
  ([#921](https://github.com/Gerrrt/HomeLab/issues/921),
  [`build-the-analyst-workstation.md`](runbooks/build-the-analyst-workstation.md)
  §11).
  - **Its ingest token** was set on `alexander` and `garuda` from stdin, so
    it never appeared as an argument
    ([#1144](https://github.com/Gerrrt/HomeLab/pull/1144)).
  - **`stacks/analyst` is up.**
  - **patch-state** reports 0 pending.
  - **Backup:** `162` is in `golem-nightly`, and a test backup took 9m03s.
  - **§9:**
    - the estate sees it running and not `on-demand`;
    - the lab Prometheus and Loki both have it;
    - only Alloy and its proxy run;
    - `core doctor` exits 0;
    - a reboot brings all of this back unaided.
  - **What is left:** the desktop check from Hicks and the console password
    are Garrett's. Then phases 2 and 3.

- **`garuda` was built, as far as its desktop and dotfiles**
  ([#921](https://github.com/Gerrrt/HomeLab/issues/921),
  [`build-the-analyst-workstation.md`](runbooks/build-the-analyst-workstation.md)
  §11). This corrects the "written, not built" entry below.
  - **Template 910** was built twice and passed `packer-smoke.sh` both times.
  - **The guest** came from a targeted apply: 2 added, 0 changed, 0
    destroyed. It is VMID 162 at `10.0.30.62`.
  - **Its first boot ran no cloud-init**, so there was no user; a reboot fixed
    it ([#1127](https://github.com/Gerrrt/HomeLab/issues/1127)).
  - **`/` is 59.7 GB of 80** ([#1128](https://github.com/Gerrrt/HomeLab/issues/1128)).
  - **Purple's desktop and tools** are in, with Suricata's daemon disabled.
    Kali's `zeek` package cannot be installed (`libc6 (< 2.38)`), so it is
    left out.
  - **dotfiles:** `dotfiles-Debian` v0.1.59, then `dotfiles-Defense` v1.0.132.
    Both bootstraps exited 0, and `core doctor` exited 0 with nothing expected
    missing. Defense's probe lists seven optional forensics tools as missing,
    Zeek among them.
  - **Not yet done:** the lab ingest token and `stacks/analyst`, the backup
    job, patch-state, the console password, and the Wazuh/Velociraptor and
    OpenVAS phases.

- **`garuda` was written, not built**
  ([#921](https://github.com/Gerrrt/HomeLab/issues/921),
  [ADR-0091](adr/0091-put-a-kali-purple-analyst-workstation-on-saruman.md)).
  It is Defense's analyst workstation, Kali Purple without its SOC, and the
  home of `dotfiles-Defense`.
  - **Template 910,** `tpl-kali-saruman`: a second source in
    `packer/kali.pkr.hcl`, so that 902 stays `ifrit`'s. 902's build line is
    now `-only='kali.proxmox-iso.kali'`, since `kali.*` would build both.
  - **The guest,** VMID 162 at `10.0.30.62`, in `tofu/guests.tf`'s new
    `analyst` pool. It is always on, not `on-demand`, and not a domain member.
  - **`stacks/analyst`:** Alloy and its socket proxy, nothing else, with a
    Dependabot entry from the first commit.
  - **The runbook,**
    [`build-the-analyst-workstation.md`](runbooks/build-the-analyst-workstation.md).
    It covers Purple's tools with the sensor daemons off, and Defense on
    `dotfiles-Debian` at release tags.
  - **Left for the build:** the lab token `INGEST_TOKEN_GARUDA`, and
    `garuda`'s key in the `analyst` sops rule, which is a placeholder until
    then. They need `alexander` and `garuda` themselves, as `eden`'s did.
  - **The network diagram** has `garuda` as a planned card at `.62`.

- **`carbuncle` and `siren` were re-cloned from the rebuilt 911**
  ([#1092](https://github.com/Gerrrt/HomeLab/issues/1092)'s fix), so the two
  endpoints no longer park at OOBE's account page.
  - **Before.** Both were backed up to `golem` in stop mode.
  - **The rebuild.** `tofu -replace`, targeted at the two. Their old Wazuh
    agents were removed and the host keys re-pinned. Every
    `lab-domain.yml` tag then ran with `--limit carbuncle,siren`, and a final
    pass reported `changed=0`.
  - **Checks.** `verify.yml` passes on all six. It read `0x41303` until
    `Lab-AuthGenerator`'s first 15-minute run. Wazuh and Velociraptor
    re-enrolled both, and `up{job="windows"}` is 1 for all six.
  - **Activation.** The pinned SMBIOS UUID did **not** carry it, contrary
    to `build-the-lab-domain.md`. Both came up on the generic Pro key, and
    activation returned `0x803F7001`. The two retail keys were installed
    through the guest agent, and both now read *permanently activated*:
    `…DGPKG` on `carbuncle`, `…4GDGT` on `siren`. The runbook now says so.
  - **The keys reached the SOC's logs.** They were installed with
    `slmgr /ipk <key>`, so Sysmon recorded each full key in a process
    command line on its endpoint, and Wazuh raised alerts on `odin` that
    carry them. Step 9 now passes the key on the guest agent's stdin to
    Windows' licensing API, so no command line holds it. That was tested on
    `carbuncle`.

## 2026-10-09

- **AdGuard blocks malware and phishing domains as well as ads**
  ([#135](https://github.com/Gerrrt/HomeLab/issues/135)).
  - **What changed.** HaGeZi's Threat Intelligence Feeds (registry
    `filter_44`, 1.56M rules) is the third blocklist. It stands in for Safe
    Browsing, which stays off because it looks names up remotely at
    AdGuard's service (a hash prefix for each name not in its cache). No
    more ad lists were added; OISD Big already covers that.
  - **Memory.** Measured on the pinned image as cgroup `memory.peak`: a fresh
    boot loading all three lists peaked at ~440 MiB (154 MiB with two); a
    boot on day-old lists followed by the refresh replacing all three, which
    is the daily refresh, peaked at 772 MiB. Production ran ~53 MiB above a
    fresh boot with two lists, so ~830 MiB is the expected worst case.
    `mem_limit` is now 1536m. The first draft of this change said 1g, sized
    from the fresh-boot figure alone; review caught it before merge.
  - **Left off on purpose.** Blocked services and safe search. Every query
    reaches AdGuard from `morpheus`, so either would apply to the whole house;
    `AdGuardHome.yaml` now says so in place of leaving them unexplained.
  - The upstream comment no longer says Unbound keeps Cloudflare and Google
    beside AdGuard; ADR-0055 removed them.

- **`dot-windows` takes Remote Desktop from the Hicks workstations**
  ([#1108](https://github.com/Gerrrt/HomeLab/issues/1108), ADR-0090 NOTE).
  - **Why.** noVNC is slow to every guest on `Saruman`. RDP is faster, and
    it is an interactive sign-in the layer can be run over.
  - **Who it admits.** Network Level Authentication is required, and the
    guest's firewall admits 3389 from `10.0.50.80`, `.90` and `.102` only.
    `Saruman` itself is refused.
  - **Verified.** RDP from the Mac reached the desktop.
  - **The exception.** It is the one lab Windows guest with anything but
    key-only SSH.
  - **Also in the bake.** GlazeWM, the run's one UAC prompt, so a run should
    now ask for nothing.

- **The Windows dotfiles layer passed its first complete run on
  `dot-windows`** ([#1108](https://github.com/Gerrrt/HomeLab/issues/1108)).
  - **Result.** `dotfiles-doctor` at the console reads 28 ok, 1 warn (a
    placeholder git identity) and 0 fail.
  - **One workaround.** This needed one upstream bug worked around by hand
    ([dotgibson/dotfiles-Windows#286](https://github.com/dotgibson/dotfiles-Windows/issues/286)):
    the PSReadLine 2.3.6 pin is older than pwsh 7.6's in-box 2.4.5.
  - **Another finding.** It turned up a harmless cache race
    ([#287](https://github.com/dotgibson/dotfiles-Windows/issues/287)).
  - **UAC.** The baked prerequisites asked for nothing. Only GlazeWM, from
    the optional desktop group, asked.
  - **Test bed's limits, not the layer's.** WSL cannot start without
    virtualization in the guest. noVNC is slow to every guest on `Saruman`.

- **Windows clones no longer keep the build password in plaintext**
  ([#1099](https://github.com/Gerrrt/HomeLab/issues/1099)). Not yet applied
  to the running guests.
  - **What was there.** All seven running Windows guests (the six domain
    guests and dot-windows) had `C:\Windows\Panther\unattend-original.xml`,
    readable by `BUILTIN\Users`. It held two password elements, both
    `<PlainText>true</PlainText>`: the build's Administrator and AutoLogon.
    The check counted elements and printed no value. `Panther\unattend.xml`
    beside it has its password scrubbed by Setup.
  - **Where it came from.** It was created during the template build, half an
    hour before each clone's first boot, so it was baked into 911 and 912 and
    inherited by every clone.
  - **The fix, in three places:**
    - the sysprep task deletes it as its last step before generalising, so a
      rebuilt template no longer carries it;
    - on each clone's first boot, #1103's `SetupComplete.cmd` deletes it and
      `unattend.xml`, and refuses to start the guest agent if either survives;
    - `roles/base` removes it and `unattend-oobe.xml`, which also carries the
      build password, on every run, and `verify.yml` holds every guest to
      having neither.
  - **Checked on carbuncle without touching Panther.** PowerShell's own parser
    reads `sysprep.ps1` with 0 errors, and `verify.yml`'s new check evaluates
    True there.
  - **The running guests were cleaned the same day.** The file was deleted
    through the guest agent on all seven, and confirmed gone on each. 911 and
    912 lose it at their next rebuild.

- **`dot-windows`'s slowness was its display and its first sign-in, not
  Saruman** ([#1108](https://github.com/Gerrrt/HomeLab/issues/1108)).
  - **The display.** It ran on the Basic Display Adapter, because Proxmox's
    default VGA has no Windows driver, so every frame was drawn on the CPU.
    The guest module now takes a `vga` input, and `dot-windows` uses VirtIO
    GPU. Its driver was already in the template.
  - **The first sign-in.** `tester`'s first sign-in ran the CPU at 30–100%
    for 3½–7½ minutes (OneDrive setup, Defender, search indexing). It is now
    done once before `clean`, so a sign-in from `clean` settles in about 2
    minutes.
  - **Not the cause:** Saruman's load, the disk, memory, VBS and Defender
    scans.

- **`dot-windows` now starts a run with the layer's prerequisites in place**
  ([#1108](https://github.com/Gerrrt/HomeLab/issues/1108)). It was re-cloned
  from 911, rebuilt with the OOBE fix (#1093). Its `clean` snapshot now
  includes, machine-wide:
  - PowerShell 7.6.6, Git 2.56.0.2, WSL 3.0.1 and Wireshark 4.6.9, each
    checked against its publisher's SHA-256;
  - Developer Mode;
  - `winget configure`, switched on.

  The layer's `winget configure` finds each package present and skips it, so
  the UAC prompts that stalled the 2026-10-08 console run should not appear.
  The bake is in `test-the-dotfiles-layers.md` §3, for the next re-clone.

- **The replacement rack is bought, at 32U rather than the planned 27U**
  ([#919](https://github.com/Gerrrt/HomeLab/issues/919)). It is due
  2026-10-16. Nothing else about the plan changed. The five extra units are
  spare at the top (U28–U32), and every planned device keeps its unit. The
  runbook is now
  [`move-into-the-32u-rack.md`](runbooks/move-into-the-32u-rack.md).

- **The Alpine and Gentoo cloud-image pins are checked for staleness**
  ([#920](https://github.com/Gerrrt/HomeLab/issues/920), ADR-0090). The weekly
  `tools` job in `digests.yml` now reads the two `url=` lines in
  `scripts/import-cloud-template.sh`, alongside the Packer plugin and Galaxy
  pins.
  - **Alpine** fails on any newer release or image revision in
    `latest-stable/releases/cloud/`.
  - **Gentoo** builds a new image every week, so it fails only when the pin is
    more than 28 days older than the newest build, or when Gentoo has pruned
    the pinned build.
  - Both pins were current on the first run: Alpine 3.24.2-r2, Gentoo
    20261004T164559Z.

- **The dotfiles OS-layer VMs, phase 4: NixOS, and all eight layers have a
  VM** ([#920](https://github.com/Gerrrt/HomeLab/issues/920),
  [ADR-0090](adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md)).
  - **What.**
    - **Template.** 909 `tpl-nixos`, built twice and smoke-tested. Packer
      boots the NixOS 26.05 minimal ISO, types `phoenix`'s key, the fixed
      build address and sshd at its console shell, and runs `nixos-install`
      with a committed `packer/nixos/configuration.nix`.
    - **Not as planned.** ADR-0090 planned `nixos-rebuild build-image` in a
      container, but `phoenix` runs no Docker; a NOTE on the ADR records
      this.
    - **ISO.** NixOS signs no ISOs, so the pin is the SHA-256 that both
      `channels.nixos.org` and `releases.nixos.org` publish.
    - **Guest.** `dot-nixos` (197, `.97`).
  - **What the builds found.** Mounting the new root by label raced udev, and
    the minimal ISO had not loaded ext4, so `mount` tried the partition as
    FAT. The install now mounts by device, with the type named.
  - **First run** (dotfiles v7.14.0).
    - **The README's order works:** `nixos-rebuild switch` with
      `nix/nixos.nix` and the home-manager module, then `./bootstrap.sh`.
      Both exited 0, as did `core doctor`.
    - **Nine tools missing,** because `nix/home.nix` doesn't declare them:
      `viddy gron sd xh doggo op ast-grep uv difft`.
  - **Where #920 stands.** Eight VMs, one per layer, each with a `clean`
    snapshot and a first run. Windows still owes a run at the console.

- **The dotfiles OS-layer VMs, phase 3: Alpine and Gentoo, from their
  projects' cloud images**
  ([#920](https://github.com/Gerrrt/HomeLab/issues/920),
  [ADR-0090](adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md)).
  - **What.**
    - **Import.** `scripts/import-cloud-template.sh` runs as root on
      `Saruman`. It imports each project's signed cloud image, pinned by
      SHA-256, as staging template 917 or 918: Alpine 3.24.2-r2, signed by
      the key alpinelinux.org/cloud names; Gentoo's weekly
      `di-amd64-cloudinit` image, signed by its Automated Weekly Release Key,
      refreshed by WKD because the keyserver copy showed expired.
    - **Templates.** Packer's `proxmox-clone` builder finishes them into 907
      `tpl-alpine` and 908 `tpl-gentoo`, each built twice and smoke-tested.
      The images carry no guest agent, so each build gives its clone the
      fixed address `.99`, and the two builds take turns.
    - **Guests.** `dot-alpine` (195, `.95`) and `dot-gentoo` (196, `.96`),
      both with Secure Boot off.
  - **What the builds found.**
    - **The builder's defaults.** Its `lsi` controller doesn't boot under
      OVMF, and its `ostype other` made the smoke test take 908 for Windows.
    - **First boot.** cloud-init's first-boot package upgrade held the
      package lock.
    - **Alpine.** A static address leaves no `resolv.conf`, and `apk
      upgrade` trips a `limine-efi-updater` trigger on the image, so the
      build doesn't upgrade.
    - **Gentoo.** It ships only a systemd cloud image, so `dot-gentoo` tests
      the layer on systemd, not on its OpenRC default.
  - **First runs** (dotfiles v7.14.0).
    - **Alpine** is the first layer clean end to end: `bootstrap.sh` exit 0,
      and `core doctor` exit 0 with nothing missing.
    - **Gentoo**: exit 0 after two hours of emerge, `core doctor` missing
      only `gum` (left out on purpose by the layer), and `make
      assert-provisioned` OK.

- **The dotfiles OS-layer VMs, phase 2: openSUSE Tumbleweed and Arch**
  ([#920](https://github.com/Gerrrt/HomeLab/issues/920),
  [ADR-0090](adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md)).
  - **What.** Templates 905 `tpl-opensuse-tw` and 906 `tpl-arch`, each built
    twice and smoke-tested:
    - openSUSE: the NET installer, with an AutoYaST profile on an `OEMDRV`
      disc.
    - Arch: the live ISO's own cloud-init lets Packer in, and
      `packer/arch/install.sh` pacstraps the disk.

    Guests `dot-opensuse` (193, `.93`) and `dot-arch` (194, `.94`), each with
    a `clean` snapshot. The guest module gains `secure_boot` (default on);
    `dot-arch` sets it off, because Arch ships no Microsoft-signed shim.
  - **The installers.** Tumbleweed snapshot 20261007's NET ISO, checked
    against the openSUSE Project key `AD48 5664 … 29B7 00A4` as
    build.opensuse.org publishes it, not only as the ISO carries it. Arch
    2026.10.01, checked against the release key `3E80 CA1A … 5444 9A5C` that
    archlinux.org/download publishes. Both read `state="match"`.
  - **What the builds found.**
    - **A schema error that looked like a path error.** YaST reports a
      schema-invalid AutoYaST profile as "a profile for this machine could
      not be found or retrieved", next to a mangled `/dev//by-id/…` path.
      Three builds and two detours (`device://sr0`, then HTTP) chased the
      location, before y2log on the installer's tty2 showed
      `install_recommends` (it is `install_recommended`). The profile is now
      validated against `yast2-schema-default`'s `profile.rng` before a
      build, and the disc route stands; no ADR exception was needed.
    - **No sudo by default.** openSUSE's `cloud.cfg` gives the default user
      no sudo rule, so a clone's user could not sudo at all. The smoke test
      only checks SSH, so it passed regardless.
    - **cloud-init's `disable_root` on Arch.** It wraps root's key in a
      forced command on the live ISO, which hung the first Arch build.
  - **What the first runs found** (dotfiles v7.14.0).
    - **Both layers fail at Flathub over SSH.** The remote is added
      system-wide without the escalator, and polkit refuses it with no
      agent. Filed for Arch as
      [dotgibson/dotfiles-Arch#199](https://github.com/dotgibson/dotfiles-Arch/issues/199).
    - **Arch** is otherwise six AUR tools short, as its layer says.
    - **openSUSE** is otherwise short only `jj` and `difft`.

- **`eden` is on the network diagram**
  ([#1098](https://github.com/Gerrrt/HomeLab/issues/1098)). It was built on
  2026-10-07 and was in `network.md`, but not in `current/network.svg`.
  - Its card sits in VLAN 30's guest row, beside `golem` and the planned
    `diabolos`, so that row now holds three cards like the dot row.
  - Every other host in `network.md` was already drawn, either by name or as
    part of a group.
  - The PNG was re-rendered at 1.5× with cairosvg rather than `rsvg-convert`,
    which is not installed on `Saruman`. Rendering the previous SVG that way
    produced a PNG visually identical to the committed one.

## 2026-10-08

- **`eden` is built, and BloodHound CE is running on it** ([#451](https://github.com/Gerrrt/HomeLab/issues/451),
  [ADR-0081](adr/0081-run-bloodhound-ce-on-a-saruman-guest.md),
  [`build-the-bloodhound-guest.md`](runbooks/build-the-bloodhound-guest.md)).
  The guest closes the automation milestone and the estate's last attack-path
  gap.
  - **Built from the template, not an installer.** VMID 141 is a full clone of
    `901` onto `local-lvm`, 4 vCPU, 8 GiB, `onboot 0`, tag `on-demand`, with a
    32 GiB data disk on `large_data`. `large_data`'s allocation went from 920
    to 952 GiB of 876, the overcommit ADR-0081 accepts; what is written grew by
    megabytes.
  - **§6, the three things reasoned and not booted when the stack was written,
    checked on the first `make up`:**
    - **The graph is in Postgres**, not a Neo4j: BloodHound opened the `pg`
      driver, wrote its graph schema and ran its first analysis. One database
      on the guest, as ADR-0081 decided.
    - **The app runs as root with no capabilities.** It began as `nobody`, and
      that was the one thing the first boot corrected: the image ships
      SharpHound's zip and `.sha256` `0600 root:root`, so `nobody` could not
      serve the collector and logged an error each start ([#1025](https://github.com/Gerrrt/HomeLab/pull/1025)).
      Root keeps `cap_drop: [ALL]`, a read-only root and `no-new-privileges`;
      without `CAP_DAC_OVERRIDE` it reads only what it owns, so the TLS key
      still arrives through `RENDER_GID`.
    - **The metrics scrape is up**, `up{job="bloodhound"}` on `alexander`, over
      TLS verified against the estate CA by the leaf's `bloodhound` SAN.
  - **The UI** on `:8443` verifies against the estate CA, and the first admin
    logs in with no reset pending.
  - **The token path works:** without a token the lab proxy returns 401; with
    `INGEST_TOKEN_EDEN` the push is accepted.
  - **First collection (§7), 2026-10-08.** A SharpHound v2.16.0 run from
    `carbuncle` against `ad.matrix.elysium`, uploaded through the UI, ingested
    and analysed clean (`ad_post_processing:success`). The graph holds the
    baseline domain: **373 nodes, 3,922 edges** — one Domain
    (`AD.MATRIX.ELYSIUM`), 6 Computers, 49 Users, 73 Groups, 14 OUs, 5 GPOs,
    31 nodes tagged Tier Zero. Weaknesses are off (#449), so this is the clean
    baseline; their tags add the interesting paths later. The collector ran on
    `carbuncle` over a temporary RDP enablement (backed out after), because the
    Win11 endpoints' console is parked at OOBE (#1092).
  - **Two fixes the first real ingest forced.** BloodHound wrote its upload
    temp file relative to the container's working directory `/`, which
    `read_only: true` makes unwritable; `working_dir` now points at the
    `/opt/bloodhound/work` volume. And the work subdirectories, created as
    `nobody` on the first boot before #1025 switched the app to root, were
    chowned to root on `eden` so the capability-less root user can write them
    (a fresh build creates them as root and needs no repair).

- **`systemd-oomd` runs on no host that ships its journal, and #903 closes**
  ([#903](https://github.com/Gerrrt/HomeLab/issues/903)). This completes the
  entry below, "`systemd-oomd` runs on none of the eight hosts checked".
  - The operator ran the two `systemctl` lines from Winterfell on
    `prometheus`, `oracle` and `smaug`. All three report `not-found`/`inactive`,
    like the other eight.
  - So there is no `systemd-oomd` kill to show. `UnitOomKilled` (#1050, #1058)
    covers a journal-shipping host that turns it on later, because its kills
    end in the same systemd verdict.
  - **Correction to the entry below:** it says `smaug` ships its journal. It
    does not. The NAS ships no logs and runs no Alloy (`observability.md`), so
    no OOM verdict from it reaches Loki, and `UnitOomKilled` cannot cover it.
    Its check is an inventory fact, not coverage.

- **The dotfiles OS-layer VMs, phase 1: built, and first runs**
  ([#920](https://github.com/Gerrrt/HomeLab/issues/920),
  [ADR-0090](adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md)).
  - **What.** Templates 903 `tpl-debian-13` (preseed over HTTP, as Kali's)
    and 904 `tpl-fedora-server` (kickstart on an `OEMDRV` disc), each built
    twice and smoke-tested. Three on-demand guests in a `dotfiles` pool, on
    their reservations, each with a `clean` snapshot taken stopped:
    `dot-debian` (191), `dot-fedora` (192) and `dot-windows` (198, an
    unactivated clone of 911). The runbook is
    [`test-the-dotfiles-layers.md`](runbooks/test-the-dotfiles-layers.md).
  - **The installers.** Debian 13.7.0 netinst and Fedora Server 44-1.7
    netinst, listed from their publishers' signed hashes. The Debian CD
    signing key `DF9B 9C49 … 6294 BE9B` and Fedora 44's primary key
    `36F6 12DC … 6D9F 90A6` both gave a good signature. Both read
    `state="match"` on the share.
  - **What the builds found.**
    - **Fedora's kickstart.** Anaconda stops on
      `services --enabled=cloud-init`, because there is no such unit since
      cloud-init 24.3. Fedora 44's presets also leave `cloud-init-network`
      off, so the kickstart names it.
    - **Debian's boot command.** Kali's 10s `boot_wait` typed into Debian's
      GRUB before its menu was drawn. 20s works.
    - **The guest user.** The module's default `operator` cannot be
      created: Debian ships a system group of that name and Fedora a system
      user. The dotfiles guests use `tester`.
    - **The Windows `tester` user.** It needs a profile made with
      `CreateProfile`, and its `authorized_keys` must be owned by the user,
      before sshd will take its key.
  - **What the first runs found** (dotfiles v7.14.0).
    - **Debian:** clean.
    - **Fedora:** exits 0 with 14 tools missing. yazi's cargo build fills
      the per-user quota on Fedora's tmpfs `/tmp`, and the downloads after
      it fail.
    - **Windows:** cannot be tested over SSH at all. `winget`, MSIX
      installs, `winget configure` and scoop's junctions each fail in a
      network logon, so its runs are at the console.
  - **Found on the way.** `packer/README.md` still called 911 "first build
    pending" and 912 "needs a rebuild". Both were rebuilt on 2026-10-07 after
    the `SetupComplete.cmd` fix (#1031), at 18:40Z and 17:57Z by their
    templates' descriptions. The table now says so.

- **The Wazuh manager collector installs on odin.** Its requirement in
  `install-agent-collectors.sh` was `/srv/soc-data/manager-queue`. The
  installer checks requirements with `test -x` as the SSH user, and that
  directory is `0750 root:systemd-journal` by design
  ([`build-the-soc-guest.md`](runbooks/build-the-soc-guest.md)), so
  `barnabas` could not enter it. The install refused odin, the one host it was
  for, as "missing". The requirement is now `/srv/soc-data`, which passes on
  odin and fails on fenrir and alexander.

- **`WazuhAgentsNotConnected` joins each running guest to its own agent**
  ([#1038](https://github.com/Gerrrt/HomeLab/issues/1038), from the review of
  #1066).
  - **What was wrong.** It compared the count of domain guests whose
    `windows_exporter` answers with the count of Active agents. That is
    correct with exactly the six enrolled, but any other Active agent filled a
    missing guest's place, and the alert could not say which guest.
  - **The collector.** It now writes
    `homelab_wazuh_agent_active{agent="<name>"}` per agent. Run read-only
    against odin's manager, its six names match the six guests' `instance`
    labels exactly.
  - **The rule.** It fires per guest, naming it, via
    `unless on (instance) label_replace(...)`. Only when no per-agent series
    exist at all does it fall back to the old count: an older collector, or
    a manager with nothing enrolled. So the order the collector and the rule
    deploy in does not matter, and a failed `agent_control`, which writes
    neither, stays `WazuhManagerStateUnreadable`'s alert.
  - **Tests.** Seven cases replace three:
    - a named guest firing, and another agent not masking one;
    - the count fallback firing and staying quiet;
    - guests off, all reporting, and the source unreadable.
    As mutations, dropping the fallback fails the old-collector case, and
    the count alone fails the masking case.

- **`check_mounted_config.py` reads long-form bind mounts too.**
  - **What it missed.** It compared only short-form `./src:/dst` mounts, so a
    mount written in compose's long form, as a mapping with
    `create_host_path: false`, was never checked. On the monitoring host that
    is Alloy's three syslog TLS files from #1049. They are now in its list,
    and every other stack's list is unchanged.
  - **The crash.** Its `--self-test` crashed with `FileNotFoundError` on a
    host with no `docker` binary at all, instead of skipping. It now skips
    the container half there.
  - **New fixtures.** Six run without Docker: both forms read, and named
    volumes, tmpfs and a target-less short form left out.

- **`systemd-oomd` runs on none of the eight hosts checked**
  ([#903](https://github.com/Gerrrt/HomeLab/issues/903)).
  - `UnitOomKilled` (#1050, #1058) would see its kills wherever it ran.
    #903's last item is to record where it runs.
  - Checked from `Saruman` on 2026-10-08: `Saruman`, `golem`, `alexander`,
    `odin`, `fenrir`, `phoenix` and `eden` all report `not-found`/`inactive`,
    as `trinity` did on 2026-10-07.
  - `prometheus`, `oracle` and `smaug` still need checking: they ship
    journals, but `Saruman` can't reach VLANs 99 and 40.

- **Postgres re-pinned again, a day after #966.** Upstream rebuilt
  `postgres:18.6` and `postgres:17.11` a second time on 2026-10-07, so the
  digests #966 pinned already drifted:
  - `18.6` in sensitive (two services) and bloodhound: `fc973eb` to `74935e7`
  - `17.11` in wiki: `ae69c45` to `2d2b899`

  The tags have not moved. Merging this restarts sensitive's two Postgres
  services on the rebuilt image, the same release, so there is no data
  migration.

- **`ZeekConnLogStopped` also fires when the conn.log series disappears**
  ([#1038](https://github.com/Gerrrt/HomeLab/issues/1038), follow-up to
  #1066).
  - **The gap.** In the pinned Alloy (v1.20.1),
    `loki_source_file_read_bytes_total` is a gauge holding the file's read
    offset, and the tailer deletes it when it stops (`tailer.go`,
    `DeleteLabelValues`). If `conn.log` stops existing (Zeek gone around an
    hourly rotation, or its log volume recreated), the series goes away,
    `increase(...) == 0` returns nothing, and the rule could never fire, in
    the very failure it was written for.
  - **The fix.** `or absent_over_time(...[30m])` over the same selector, so
    either way it fires 45 minutes after the last byte. It also fires if
    fenrir's Alloy stops pushing.
  - **Tests.** Two new cases: a series that stops fires, and a gap shorter
    than the window (an Alloy redeploy) does not. The merged rule, run
    against the new tests, fails the first. `make check-rules STACK=lab`
    passes on promtool 3.15.0.

- **What the SOC could not see of #449's weaknesses, written as a fix, not yet applied**
  ([#1077](https://github.com/Gerrrt/HomeLab/issues/1077)).
  - **What #449's config-only loop showed.** Of the six weaknesses switched
    on, DCSync's replication grant left no event at all. Kerberoast's SPN and
    RBCD's attribute never appeared. The rest arrived only as generic "user or
    computer account changed" alerts at levels 5 and 8.
  - **Why, read from the domain:**
    - The DCs don't audit Directory Service Changes, so there is no 5136.
    - The domain head's SACL covers only the domain object itself.
    - Wazuh has no rule for 4662.
    - titan and ramuh audited File Share and nothing else. #414's one-line
      advanced audit GPO had replaced their whole basic policy, logons included.
  - **The fix:**
    - `gpos` gives the member servers the Windows default set plus File Share,
      and adds a DC audit GPO carrying their 17 subcategories plus Directory
      Service Changes.
    - The new `ds_audit` role audits writes to SPNs and the delegation
      attributes on users and computers.
    - `stacks/soc` mounts seven local rules (100100–100106) that name each
      weakness, and takes PowerShell's own `__PSScriptPolicyTest_*.ps1` probe
      file, which every Ansible task tripped at level 15, down to level 0.
    - The DCSync rule (100106) leaves out the two DCs by name, `bahamut$` and
      `leviathan$`, not every machine account. A computer account any user
      can create, once granted replication rights, would otherwise DCSync
      unseen.
    - `verify.yml` checks the effective audit subcategories.
  - **Tested before deploy.** A throwaway manager on `odin`, from the
    production image digest, was fed the #449 events through the real Windows
    decoder. All eight positives raised the new rules. The five negatives (a
    cleared flag, an unchanged field, an SPN on a computer, a DC's own
    replication, and a script that is not the probe file) did not.

- **The rebuilt domain's evaluation clock: about 2027-04-05, and no rearm left.**
  Read on 2026-10-08 from the four servers rebuilt under #448. All four are on
  the `TIMEBASED_EVAL` channel with 179.5 days left, and both rearm counts
  (Windows and SKU) are **0**. The hand build had 1. The clones of the
  2026-10-07 `tpl-ws2025-eval` got a full period, but generalising the image
  spends the rearm, so the next rebuild
  ([#440](https://github.com/Gerrrt/HomeLab/issues/440)'s clock) has to start
  from a freshly built template. `LabWindowsEvaluationExpiring` fires around
  2027-03-06. Recorded in `build-the-lab-domain.md` §11.
- **The Packer build no longer puts the Proxmox token on a command line.**
  The Windows builds' `shell-local` step passed `PROXMOX_TOKEN_SECRET` in
  `environment_vars`, and shell-local writes those inline into its
  `/bin/sh -c` command. So for the whole sysprep wait, the `phoenix@pve!builder`
  secret sat in `/proc/<pid>/cmdline`, readable by any user on `phoenix`. It was
  seen in `ps` during the #448 rebuild's 912 build. `wait-for-sysprep.sh` now
  inherits the secret from Packer's own environment, where the variable's
  default already reads it. A null build on `phoenix` proved both halves: the
  old form put the value on one process's argv, the new one on none, and the
  script still received it. The exposed token is to be rotated.
- **The lab pipeline's agent MSIs have a home on `odin`**
  ([#1068](https://github.com/Gerrrt/HomeLab/issues/1068)). #448's rebuild
  stopped at `--tags soc` because `roles/soc_agents` had no URL for either
  installer, and got past it with a temporary `http.server` on `odin`. The SOC
  stack now runs a `caddy` service (container `soc-agent-msi`), the estate's Caddy at the same digest, read-only
  and as a numeric user. It serves `${SOC_DATA_DIR}/agent-msi` on 8448 to the
  six domain addresses and gives everyone else 403.
  `scripts/stage-agent-msis.sh` stages both files from the role's own pins: the
  Wazuh MSI from the vendor, and the Velociraptor MSI found by its hash in the
  server's datastore. `group_vars/all.yaml` sets both URLs, so `--tags soc`
  needs no `-e`.

## 2026-10-07

- **The lab's secrets open with a second key, kept off Saruman**
  ([#671](https://github.com/Gerrrt/HomeLab/issues/671)). Not yet proved.
  - **Why it stopped being optional.** #671 was filed when
    `secrets/lab.sops.yaml` held only regenerable passwords and tokens. #485
    then put `PBS_ENCRYPTION_KEY` in it, the only key that reads Saruman's
    backups on golem.
    - That file opened with one key, and that key lives only on `alexander`.
    - `alexander` is a guest on Saruman, and its own backup is encrypted with
      that same PBS key.
    - So a dead Saruman took every copy that opens this file. Only the paper
      copy of the PBS key remained.
  - **The re-key.** `scripts/add-recipient.sh` ran on `alexander` with the lab
    key, in a temporary copy of this branch removed afterwards; the key never
    left the guest. It added the ADR-0024 technical second, `age19mkg76…`,
    which the estate and sensitive rules already hold. Its private half is on
    the offline medium. The eight values are unchanged; only the key wrapping
    moved. ADR-0020 is not inverted, since it stops the lab's key opening the
    estate's secrets and not the reverse.
  - **CI now refuses one key here.** `scripts/check_sops_rules.py` lists
    `lab.sops.yaml` among the files that must open with two keys, with the PBS
    key as the reason. The pre-re-key file fails it.
  - **`add-recipient.sh` no longer refuses a file holding the shared
    second** (review on #1065). It found a file's rule from its first
    recipient in sorted order and refused if that key sat in more than one
    rule, and `age19mkg…` sorts first. So the estate, sensitive and now lab
    files could not gain a recipient. It now anchors on the first recipient
    listed in exactly one rule, and still refuses a file whose keys are all
    shared. This was tested on alexander with throwaway keys: the old script
    refuses, and the new one re-keys the lab file to 3, where the new key
    alone decrypts it.
  - **Still owed:** proving the second opens the file with only that key, run
    with the offline copy: `make secrets-verify-backup STACK=lab KEY=…`. Until
    then ADR-0024 counts it as never proved.

- **The syslog receiver also listens over TLS, and requires morpheus's client
  certificate** ([#1049](https://github.com/Gerrrt/HomeLab/issues/1049)). The
  first of #1049's two changes. Nothing sends there yet, and UDP is unchanged.
  - **What it closes.** Any host on VLAN 99 can forge `10.0.99.1` over UDP,
    and #844's sender allowlist reads the forged address as morpheus's. The
    new listener is `6514/tcp`. TCP needs a handshake, so a forged source
    never completes one. TLS with `ca_file` set makes the pinned Alloy
    (v1.20.1, `syslogtarget/transport.go`) set
    `RequireAndVerifyClientCert`, which #1049 had left open as a question.
  - **morpheus's certificate is pinned, not the CA trusted.** `ca_file` is
    morpheus's own leaf. Go accepts a certificate found in its trust pool as a
    chain of one, so no other certificate passes, including another client
    leaf the same CA signs later. Trusting the CA would have let a holder of
    any such leaf who took over `10.0.99.1` through both checks (review on
    #1059). `scripts/gen-certs.sh --client` issues the leaf with
    `clientAuth`, which Go still requires. The allowlist applies on top.
  - **The listener has its own leaf,** `syslog.matrix.elysium`, rather than
    the ingest proxy's key mounted into a second service.
  - **Proved on the pinned binaries** (Alloy v1.20.1, Loki 3.7.8), with
    senders on separate addresses:
    - stored as `host="morpheus"`, `transport="tls"`: morpheus's certificate
      from morpheus's address, and the same with a forged hostname;
    - refused in the handshake: no certificate ("client didn't provide a
      certificate"), and, as "unknown authority", another client leaf from
      the same CA, a serverAuth leaf, and a client certificate from another
      CA;
    - completed, then dropped and counted by the allowlist: morpheus's
      certificate from another address.
    `scripts/check_syslog_senders.sh` now runs all seven in CI.
  - **A `transport` label** (`udp` or `tls`) on every network syslog line, so
    the switch-over can be watched line by line.
  - **Certificates before deploy.** Both new files must exist on the
    monitoring host before converge applies this, or Alloy, which collects
    everything there, does not start. The mounts are long form with
    `create_host_path: false`, so a missing one stops the deploy by name
    rather than becoming a directory. Runbook §7.1.
  - **What morpheus needs.** pfSense's syslogd sends UDP only, so
    [`ship-firewall-logs.md`](runbooks/ship-firewall-logs.md) §7 installs
    syslog-ng to relay over TLS. While it sends both ways, every line is
    stored twice and count-based rules read double, so the runbook keeps that
    overlap short. The UDP listener and its `1514` and `514` publishes come
    out in the second change, once TLS has run for a day.

- **A guest agent that stops answering is resynchronised, not restarted.**
  At 16:34:58 and 16:35:05 UTC, `qm guest exec` timed out on `fenrir` and on
  `alexander`. After that, `qm agent` said both agents were "not running".
  The other six answered.
  - **The agent was alive.** Inside `fenrir`, `qemu-ga` was active and asleep.
    It had logged nothing after its last good request, not even the pings, so
    it had stopped recognising requests rather than hung.
  - **Likely cause.** Both failures fell inside the ISO-store verify on
    `Saruman` (19.5 GB peak, 2 m 43 s of CPU). The likeliest explanation is a
    request that arrived half-written, which left the agent's JSON parser in
    an object that never closes.
  - **The fix.** A `0xFF` byte, then `guest-sync-delimited`, sent on each
    agent's socket. Both answered at once and have worked since. Nothing in
    either guest was restarted.
  - **What is new.** That is now `scripts/qga-resync.py`, run as
    `make qga-resync VMID=…` on `Saruman`. It sends the reset and the sync,
    then proves the channel with a `guest-ping`. Its self-test runs a fake
    agent that is wedged, one that holds a stale reply, one that is dead, and
    one that syncs but never pings. `GuestAgentSilent`'s description now
    names the script before a restart.
  - **odin.** Its agent "hanging under load", recorded in the alert's comment
    and in odin's notes, is probably the same failure.

- **One deploy of a stack at a time.** At 15:41:49 and 15:42:07 UTC two
  sessions deployed the observability stack from the deployment checkout, one
  with `make up` and one with `make converge`. Both recreated alertmanager and
  blackbox-exporter, and the second failed halfway on a container-name conflict
  (`/ee680d332de7_alertmanager is already in use`), before it recorded the
  applied revision. The first finished, so the host was fine, but nothing made
  it so. `scripts/deploy-lock.sh` is now a per-stack `flock` inside the
  checkout's `.git`. `make up` runs under it and waits up to 900s, naming the
  holder. `converge.sh` holds it for its whole run and leaves a held stack for
  the next hour, while its own `make up` passes through. The wrapper passes
  TERM, INT and HUP on to its command and waits for it, so killing the wrapper
  alone cannot free the lock under a running deploy. Fixtures: seventeen in
  `deploy-lock.sh --self-test`, including two concurrent holders, the nested
  case and a TERM to the wrapper, and a converge case that fails if the lock
  is removed.

- **Converge deploys the newest commit that passed CI, not only the tip**
  ([#1026](https://github.com/Gerrrt/HomeLab/issues/1026)). `converge.sh`
  asked CI about `main`'s tip alone and waited while it ran. On a busy `main`
  a new tip usually lands before the last one's CI finishes, so trinity sat on
  `f7afe9c` from 12:29 to past 15:00 today, 23 commits behind, while
  `e4cf127` had already passed. A tip still in CI now starts a walk down the
  first-parent history. It deploys the newest commit that is a fast-forward,
  verifies against the pinned key, and passed CI, skipping red commits along
  the way. A red tip still refuses, as before. The walk looks at most
  `HOMELAB_CONVERGE_WALK` commits (default 10), skipped ones included, because
  the API calls are anonymous. It stops at the first ask that fails, and it
  does not start if the ask about the tip failed. A fallback whose `make up`
  failed is re-applied on the next run. A new gauge,
  `homelab_deploy_ci_fallback`, is `1` on a run that deployed such a commit.
  `DeployBehind` ignores those runs, so it fires on three hours without
  progress rather than on three hours of a busy `main`.

- **Wazuh is configured to read the Sysmon channel, but not yet deployed**
  ([#1035](https://github.com/Gerrrt/HomeLab/issues/1035)).
  - Read on `odin` first. The manager's ruleset already decodes
    `Microsoft-Windows-Sysmon/Operational`, and the `default` group's shared
    `agent.conf` was upstream's empty placeholder. So none of what #450's
    Sysmon records had been reaching the manager.
  - `stacks/soc` now mounts a shared `agent.conf` for that group, which adds
    the channel for Windows agents. `stacks/scratch` mounts the same file. The
    manager's `verify-agent-conf` accepts it.
  - ADR-0080 and the proof comment on #450 had said this belonged to #266.
    #266 was running Wazuh, and it was already closed. ADR-0080 now carries a
    note.
  - Not proven yet. The six were rebuilt from the templates today for #448's
    proof, and the manager had no agents registered when it was read.

- **A Wazuh re-pin took odin's root to 99%, and deploys now remove what they
  supersede** ([#1027](https://github.com/Gerrrt/HomeLab/issues/1027)).
  - **What happened.** `make up STACK=soc` pulled #966's re-pinned Wazuh images
    (new digests, same 4.14.8) and Velociraptor 0.77.3, about 7.4 GB. The four
    images they replaced stayed on disk, and `/` went from 75% to 99%, 492 MB
    free. They were removed by hand. `GuestDiskCritical` needs 15 minutes
    below 10% free, and the disk was cleaned at about 12, so it did not page.
  - **The two problems.** A pull needs the old set and the new one at once,
    because the running containers keep the old images until they are
    recreated: odin had 7.1 GB free against a 7.4 GB pull. And nothing removed
    the superseded set until the weekly prune on Monday.
  - **What changed.** odin's OS disk was grown online from 32 to 48 GB, so `/`
    has 23 GB free, and `build-the-soc-guest.md` says 48. `make up` now runs
    `prune_superseded_images.py` after its health checks. It removes only
    images of the stack's own repositories that no container uses and no stack
    pins, so a profile-only image like the certs generator survives. The
    weekly prune stays as the backstop.

- **Production `alloy` was killed by another session's test, and converge now
  starts a stopped stack service**
  ([ADR-0087](adr/0087-start-a-stopped-stack-service-from-the-converge-timer.md)).
  - **What happened.** At 05:34:23 UTC a scratch test of Alloy configs ended
    with `docker ps -q --filter ancestor=<pinned alloy image> | xargs docker
    kill`. The live `alloy` runs the same image, so it was killed too.
    `unless-stopped` does not restart after a kill. Host metrics, host logs and
    `morpheus`'s syslog stopped, and `InstanceDown`, `RemoteWriteJobStale` and
    `FirewallLogsStopped` paged.
  - **How it ended.** Another session started it at 06:21:53, and #933's deploy
    recreated it at 07:27.
  - **Found by** matching dockerd's "stopping restart-manager" line for the
    container against every session's commands at that second.
  - **What was lost.** `morpheus`'s UDP syslog for the 47 minutes is lost.
    Suricata's own `alerts.log` on the firewall still holds that window.
  - **Why converge did not help.** The 06:26 run was waiting on CI, and at an
    applied tip it never looked at a container.
  - **Now.** Every run, on every path, starts a container of its stack that is
    meant to run (`unless-stopped` or `always`) and has been stopped for more
    than half an hour. It leaves alone one named in
    `.git/homelab-hold-<stack>`, and any while a backup holds its lock.
    `DeployServiceRevived` says when it did. `DeployServicesStopped` says when
    one has been left down for two hours. The fixture suite has nine new cases,
    and each guard fails cases when removed.

- **The four management consoles' certificates have expiry gauges**
  ([#857](https://github.com/Gerrrt/HomeLab/issues/857),
  [ADR-0084](adr/0084-read-management-certificate-expiry-from-inside-each-segment.md)).
  These are the pfSense GUI, the iLO, `Saruman`'s `:8006` and the TrueNAS UI.
  Each answers Hicks only, so no blackbox probe could read them.
  `scripts/collect-cert-expiry.sh` makes the handshake inside each console's
  own segment and writes `homelab_cert_expiry_timestamp_seconds`, and no
  firewall pass was added.
  - **Where each is read.** pfSense's is read on the firewall over the ssh
    `make gateway-state` already makes. Saruman's and the iLO's are read from
    Saruman by a new agent timer, since Saruman shares the iLO's segment.
    smaug's is read by a root cron job.
  - **New rules.** `ManagementCertificateExpiringSoon` warns at 30 days and
    `ManagementCertificateExpiryImminent` pages at 7.
    `ManagementCertificateUnchecked` covers a console that will not answer, and
    `CertExpiryStateStale` covers a collector that stopped.
  - **Measured from the monitoring host on 2026-10-07.** morpheus serves its
    GUI certificate on `127.0.0.1:443`, `notAfter` 2027-04-16 16:37:44 UTC.
    That matches the 2026-09-28 regeneration.
  - **Not yet live: the Saruman and smaug halves.** Each needs someone at a
    console: `make install-agent-collectors` from the Mac for Saruman, and
    [`build-the-nas.md`](runbooks/build-the-nas.md) §6.10 for smaug. #857
    stays open until all four `endpoint` series exist.

- **The Paperless export set on `trinity` is left out of the nightly
  verification, on purpose** ([#942](https://github.com/Gerrrt/HomeLab/issues/942)).
  #856 left `backups/paperless-documents/` as the one kind of set on `trinity`
  that is never re-read. It stays that way, and
  [`carry-the-household-copy.md`](https://github.com/Gerrrt/HomeLab/blob/19f6d4c89a70d7b9ed64f35173fc0265b34e7f14/docs/runbooks/carry-the-household-copy.md) §4
  says why. Each household visit exports Paperless again and prunes the old
  set. A restore reads the drive, not `trinity`. The documents themselves are
  in the volume sets that `verify-backups-sensitive` re-reads nightly.
  - **What #856 found:** this set is not copied to `oracle` either. That is
    intended: the drive is its off-host copy.

- **The ingest ports serve TLS**
  ([#764](https://github.com/Gerrrt/HomeLab/issues/764), second of two;
  [ADR-0086](adr/0086-serve-the-ingest-ports-over-tls-under-the-estate-ca.md)).
  The Caddyfile loads the `prometheus.matrix.elysium` leaf on 9090 and 3100,
  and every client moved to `https://` in the same change: the agents through
  `deploy-agent.sh`, the arrival check with `--cacert`, Homepage's five
  widgets, Home Assistant's rack-power sensor, and the four blackbox probes.
  The health probes moved to `http_2xx_lab_ca`, so `TlsCertificateExpiringSoon`
  now covers the leaf.
  - Measured on the pinned Caddy image, as `ingest-proxy` runs it, with the
    real leaf:
    - health answers 200, verified through the `10.0.99.20` IP SAN;
    - a query with no token, and Loki's delete, get 401 with the realm;
    - the reader token is served;
    - plain http gets 400;
    - a client without the CA, or asking for another name, is refused.
  - `check_caddyfile.sh` mounts a throwaway certificate and key, because
    `tls cert key` is loaded at validation. Without them it fails, which was
    checked.
  - The lab's proxy is unchanged, and so is `deploy-agent.sh` against it.

- **Every client of the ingest ports can verify the estate CA, and none uses
  it yet** ([#764](https://github.com/Gerrrt/HomeLab/issues/764), first of
  two). TLS cannot be phased in by client the way #182's tokens were, because
  an https client gets nothing from an http listener. So this step lands the
  trust, and the next one turns TLS on and moves every URL together.
  - The estate CA's certificate is committed, as
    `stacks/observability/alloy/ingest-ca.pem`. It is the one `.pem` that
    `.gitignore` lets through. `check_ingest_ca.sh` fails on anything but a
    single CA certificate there, and on the monitoring host it also fails on
    one that is not `certificates/ca.pem`.
  - `deploy-agent.sh` ships it to the estate's agents and sets
    `INGEST_CA_FILE`, and both writers in `config.alloy` read it as
    `tls_config { ca_file }`. Measured on the pinned Alloy image:
    - an empty `ca_file` loads, and pushes over http as before;
    - with the file set, an https push succeeds where it failed without it;
    - a `.pem` in `/etc/alloy` is not loaded as config.
  - Homepage's `NODE_EXTRA_CA_CERTS` and Home Assistant's
    `REQUESTS_CA_BUNDLE` are bundles that `render-config.sh` writes on
    trinity. Home Assistant reads the second, and only that, for every client
    context (`homeassistant/util/ssl.py` on 2026.9.4). So its bundle carries
    the host's public roots too, not the estate CA alone.
  - The proxy's leaf, `prometheus.matrix.elysium` with IP SAN `10.0.99.20`,
    was minted on `prometheus` and is mounted into `ingest-proxy`, which joins
    the operator's group to read the 0640 key. The refusal probe's module
    verifies against the lab CA, which does nothing while its targets are
    http.

- **The wiki is served over https and deployed from a verified checkout,
  in the repository** ([#847](https://github.com/Gerrrt/HomeLab/issues/847);
  [ADR-0082](adr/0082-serve-the-wiki-over-tls-and-deploy-it-from-a-verified-checkout.md)).
  - **Two gaps were found by the 2026-10-03 review.** The deploy was a `curl`
    of `compose.yaml` from `main`, with no signature checked. Logins went over
    plain HTTP on `80:3000`, which nothing had accepted.
  - **Authored:**
    - a Caddy in `stacks/wiki` that terminates 443 on a lab-CA leaf and
      answers 80 with a `308` only;
    - Wiki.js unpublished;
    - the README's deploy, against one fetched SHA: fetch from the
      canonical URL, read its CI, require a clean `main`, `verify-commit`,
      compare `%GF` with `converge.sh`'s pin, `--ff-only`, require `HEAD` to
      be that SHA, then `up`;
    - both blackbox targets on `http_2xx_lab_ca`;
    - `check_caddyfile.sh` offering a throwaway `cert.pem` and `key.pem`, so a
      Caddyfile that loads its leaf from files validates in CI.
  - **Measured on the pinned Caddy image.**
    - Its binary carries `cap_net_bind_service` as a file capability. Run as a
      non-root uid under `no-new-privileges`, the exec is refused, so it runs
      as root with only `NET_BIND_SERVICE`, the sensitive tier's shape.
    - A client dialling the address sends no SNI, and was refused the
      handshake until `default_sni` named the leaf.
    - The internal CA it provisions anyway logged a failed trust-store
      install until `auto_https disable_certs` and `skip_install_trust` were
      both set. Neither alone stopped it.
    - Redirect, both names, the address, a `POST` to `/login` on 80 and the
      healthcheck were exercised against a throwaway CA.
  - **Not yet done on `oracle`.** The cutover in `stacks/wiki/README.md` § TLS
    is still to run: the Hicks `443` pass, the checkout, the leaf, the Site
    URL, and the probe.

- **#182's deployment, recorded late**
  ([#182](https://github.com/Gerrrt/HomeLab/issues/182),
  [ADR-0067](adr/0067-authenticate-the-ingest-ports-with-a-token-per-client.md)).
  The 2026-09-30 entry below says "Authored, not yet deployed", and the
  roadmap kept saying so after the issue closed. The ingest proxy was
  deployed 2026-09-30 at 22:27 UTC, and the issue closed at 23:53 with the
  evidence on it.
  - **Published:** Prometheus and Loki on `127.0.0.1`, and `ingest-proxy`
    on `10.0.99.20:9090` and `:3100`.
  - **Refused with no token, asked from `oracle`:** a query, a remote write,
    Loki's delete and an admin snapshot, all with `401`. Loopback still
    answers without a token.
  - **Every client arrived on its own token:**
    - `oracle` and `trinity` passed `deploy-agent.sh`'s arrival check;
    - `Saruman`'s pushes were refused until its token matched SOPS, with no
      refusals since 23:49:53;
    - Homepage and Home Assistant came up healthy under `make up
      STACK=sensitive`, carrying the reader token.
  - **The blackbox probes** for health and refusal all returned
    `probe_success 1`, so `IngestAuthNotEnforced` is armed.
  - **Found on the way:**
    - #766, a dpkg conffile prompt on the native upgrade;
    - the blackbox exporter kept `blackbox.yaml`'s old inode until it was
      force-recreated;
    - #771, which commits the encrypted token keys.

  TLS on these ports is
  [#764](https://github.com/Gerrrt/HomeLab/issues/764).

- **The drifted digests are re-pinned, and `make pin-digests` survives a
  duplicate pin.** The tags have not moved, but upstream rebuilt them. Five
  stacks pinned digests the registry no longer serves under their tag:
  - `postgres:18.6` in sensitive (two services) and in bloodhound
  - `postgres:17.11` in wiki
  - the three `wazuh/*` 4.14.8 images in scratch and in soc

  Re-pinning them exposed a bug in `scripts/pin-digests.sh`. When one file
  pins the same drifted image twice, the first replace rewrote both lines.
  The second then died with "expected to find", and under
  `make pin-digests` that stopped the loop before soc and wiki. The script
  now dedupes the references before resolving them. Merging this is a deploy
  of sensitive's two Postgres services: the same 18.6, on a rebuilt image.

- **`eden` exists, with its key and its ingest token; the stack is not up
  yet** ([#451](https://github.com/Gerrrt/HomeLab/issues/451),
  [ADR-0081](adr/0081-run-bloodhound-ce-on-a-saruman-guest.md)).
  - **Built from the template, not the ISO.** VMID 141 is a full clone of
    `901` onto `local-lvm`, with a 32G data disk on `large_data`: 4 vCPU,
    8 GiB, `onboot 0`, tag `on-demand`, `10.0.30.41`. The SSD pool's
    allocation went from 920 to 952 GiB, as ADR-0081 said it would.
    [`build-the-bloodhound-guest.md`](runbooks/build-the-bloodhound-guest.md)
    §1–§3 now describe the clone, not an installer.
  - **Two things the clone did that the runbook did not say.**
    - Cloud-init's first boot left the guest on a DHCP address. Its netplan
      renames the NIC to `eth0`, and the rename failed with `[busy]` on an
      interface already up. One reboot applied the static address.
    - The sops release's checksums do not cover its `.deb`, so `sops` 3.9.4,
      `alexander`'s version, is the verified release binary in
      `/usr/local/bin`.
  - **The secrets.**
    - `make secrets-init STACK=bloodhound` on `eden` replaced the rule's
      placeholder with `eden`'s own key.
    - Its database, admin and session-signing values were set on the guest
      with `sops set`, so no value was ever displayed.
    - `INGEST_TOKEN_EDEN` was made once and set on both guests from stdin: in
      `secrets/lab.sops.yaml` on `alexander`, and as `INGEST_TOKEN` on `eden`.
      Their hashes match.
    - It goes into the Caddy map, the lab compose, `render-config.sh`, the
      validation env and `lab.example.yaml` in the same pull request as its
      value. `alexander`'s checkout is left at `HEAD` until that merges.
  - **Still to do:**
    - §4, the certificate, which has to come from `prometheus` by way of the
      Mac;
    - `make up STACK=lab` on `alexander`;
    - §6, bringing the stack up;
    - §7, the first collection.

- **`AlloyDown`: one alert that says the agent is down.** At 05:34 UTC the
  production `alloy` on the monitoring host was stopped (exit 137, not OOM).
  `unless-stopped` left it down for 47 minutes, until it was found during
  [#844](https://github.com/Gerrrt/HomeLab/issues/844)'s post-deploy checks.
  A scratch test in another session stopped it. The test ran `docker kill` on
  containers selected by `--filter ancestor=` the pinned Alloy image, which is
  also the image production runs. What paged was `InstanceDown` for
  `alloy:12345`, three `RemoteWriteJobStale` and `FirewallLogsStopped`. None
  of them said the container was exited or how to start it. `ContainerGone`
  names `alloy` but cannot fire for it, because cAdvisor runs inside Alloy.
  `AlloyDown` keys on each host's `<host>-alloy` self-scrape. It fires at 10m,
  and Alertmanager inhibits that host's `RemoteWriteJobStale` while it holds.
  Three promtool cases cover it, and mutations to `for`, `unless` and per-job
  aggregation are each killed. Widening the selector is equivalent under
  `by (instance)`, and the test file says so.

- **`trinity`'s backup sets are re-verified nightly, here and on `oracle`**
  ([#856](https://github.com/Gerrrt/HomeLab/issues/856),
  [ADR-0064](adr/0064-copy-immichs-library-to-oracle-until-the-off-estate-copy-exists.md)).
  - **The gap.** A set on `trinity` was verified the night it was written and
    never again. `make verify-backups` ran only on `prometheus`.
  - **What closes it.** `make verify-backups STACK=sensitive` walks the
    tier's volume sets and Immich's library sets instead of the NAS and wiki
    sets, which `trinity` never holds. `homelab-verify-backups-sensitive` runs
    it at 06:30 through `run-scheduled.sh`, under the `backups` lock, as
    `verify-backups-sensitive` with a two-day threshold.
  - **`oracle`'s copies.** These were already checkable from `trinity`:
    `--verify-only` on both scripts has `oracle` sha256 every archive it holds
    and compares each hash with the MANIFEST here. Nothing had scheduled it.
    ADR-0064 records the answer: verified from `trinity`, with nothing
    decrypted on `oracle`.
  - **First run, by hand, 2026-10-07.** 7 volume sets and 2 library sets
    decrypted on `trinity`, and every copy on `oracle` hashed to its MANIFEST
    entry. It took about three minutes.
  - **The fixture.** `backup-library.sh --self-test` now flips one byte in a
    set and truncates another, and `--verify-only --all` fails on both.

- **Syslog stores only the senders it names.**
  [#844](https://github.com/Gerrrt/HomeLab/issues/844) found that any host
  able to reach 1514/udp or 514/udp could write lines labelled
  `host="morpheus"`, because the message's own hostname overrode the label.
  Those lines include the filterlog and Suricata lines the Loki security rules
  read. The issue proposed a leading `keep` relabel rule. On the pinned Alloy
  v1.20.1 that rule does not drop: `loki.source.syslog` ignores the result of
  its relabel rules, and a spoofed line was stored as
  `{log_type="syslog", source="network"}` without being counted. Now `host`
  comes from the connection address only. A line with no `host` is dropped in
  `loki.process` and counted under
  `reason="syslog_sender_not_allowed"`, and the ports bind to
  `INGEST_BIND_ADDR` instead of `0.0.0.0`.
  `scripts/check_syslog_senders.sh` sends a real line, a spoofed one and a
  forged hostname through a scratch Alloy and Loki. It fails with the drop
  stage removed and with the hostname rule restored. In the seven days before
  the change, every stream on this path was `host="morpheus"`, so nothing that
  was arriving is now refused.

- **The weekly digest-drift check covers every stack, not just one.**
  `digests.yml` ran `scripts/pin-digests.sh` with no `COMPOSE_FILE`, so it
  checked only `stacks/observability`. It now runs
  `make check-digests`, which loops over `scripts/stacks.sh`. That target also
  stopped at the first stack that drifted, because of `-e` in `.SHELLFLAGS`;
  it now checks every stack and then fails, naming the ones that drifted. The
  first full run on 2026-10-07 found drift that had gone unreported in five
  stacks: observability (`debian:13-slim`), scratch and soc (the three
  `wazuh/*` 4.14.8 images), sensitive (`postgres:18.6`, pinned by two
  services), and wiki (`postgres:17.11`). The tags have not moved, but
  upstream rebuilt them. They were re-pinned the same day in their own change
  ([#966](https://github.com/Gerrrt/HomeLab/pull/966)), because a merge to
  sensitive is a deploy.

- **Every pinned image is scanned for CVEs weekly.** Before this, every image
  was pinned by digest and `digests.yml` watched those digests for drift, but
  nothing checked them for known vulnerabilities
  ([#852](https://github.com/Gerrrt/HomeLab/issues/852)).
  [`cve-scan.yml`](../.github/workflows/cve-scan.yml) runs on Mondays, an
  hour after `digests.yml`. It runs `trivy`, pinned in the observability
  compose file behind the `scan` profile beside `gitleaks`, against every
  digest that any stack pins, using `--severity HIGH,CRITICAL
  --ignore-unfixed`. The job summary lists every image, including the clean
  ones. Each image repository with fixable findings has one issue, labelled
  `security` and with its stacks' labels. The issue is keyed on the
  repository rather than the tag, so a Dependabot bump updates it instead of
  opening a twin. It closes when a scan finds the digest clean. A finding does
  not fail the run, and no pull request is gated on one, not even a fixable
  CRITICAL on the sensitive tier: the bump is the fix. An image that could
  not be scanned does fail the run. Run it locally with `make scan-images`.

## 2026-10-06

- **The lab domain's deliberate weaknesses, each behind its own switchable
  tag** ([#449](https://github.com/Gerrrt/HomeLab/issues/449),
  [ADR-0083](adr/0083-give-the-lab-domain-its-deliberate-weaknesses-as-switchable-tags.md)).
  - **Six roles, six tags, all off by default.** `weakness_kerberoast`,
    `weakness_asreproast`, `weakness_dcsync`, `weakness_ucd`, `weakness_cd`
    and `weakness_rbcd` join `lab-domain.yml`, each with a
    `weakness_<name>_state` that defaults to `absent`. The tag selects the
    role; the variable selects the direction; every role is idempotent both
    ways. A plain run leaves all six absent, so the merge changes nothing on
    the live domain.
  - **What each one is.** `kerberoast` makes `svc-sql` with an SPN on a
    crackable account (ADR-0029's named `ramuh` target); `asreproast` makes
    `svc-backup` with Kerberos pre-auth disabled; `dcsync` grants the two
    replication rights on the domain head to a non-DA `svc-sync`; `ucd` sets
    unconstrained delegation on `ramuh`; `cd` lets `svc-web` delegate to
    `titan`'s CIFS (Kerberos only); `rbcd` sets `titan` to trust `svc-rbcd`.
    The dedicated accounts are deleted when their weakness is turned off, so
    the ordinary population is never touched (ADR-0078); the delegation flags
    are cleared on the real computers, which are never created or deleted.
  - **The per-primitive negative test is `verify.yml`.** It now asserts each
    weakness is in the state its toggle names, defaulting to absent — so a plain
    run proves all six primitives are absent, and `verify.yml -e
    weakness_<name>_state=present` proves one that is deliberately on. It does
    not walk the authorization graph, so the graph-level "no path to Domain
    Admin" check #449 names is the BloodHound collector run with the tags off
    (#451), not this. The §0 "do not harden" assertions are untouched.
  - **A sixth secret.** `LAB_WEAK_PASSWORD` in `phoenix.env` is the
    deliberately crackable password the weakness accounts share — the crack
    target for the two roasting weaknesses, and the login the others
    authenticate with. A role refuses to enable a weakness while it is unset.
  - **Not applied yet.** This is code and docs only. Nothing has been run
    against the live domain; the snapshot-first, enable/observe/disable loop
    per weakness (runbook §5a) is the operational work still to do, and the
    SOC-detection half (#266/#267/#437) is the deliverable it feeds.
- **BloodHound CE is authored for `eden`, a guest on `Saruman` that is off
  between sessions, and not yet built**
  ([#451](https://github.com/Gerrrt/HomeLab/issues/451),
  [ADR-0081](adr/0081-run-bloodhound-ce-on-a-saruman-guest.md)).
  - **What is written:**
    - `stacks/bloodhound`: BloodHound 9.7.1 over one Postgres 18 that holds
      both its state and its graph (`bhe_graph_driver: pg`), not upstream's
      default Neo4j, so that Saruman's disks carry one database, not two;
    - its secrets template, and a `.sops.yaml` rule with a placeholder for
      the guest's key;
    - [`build-the-bloodhound-guest.md`](runbooks/build-the-bloodhound-guest.md).
  - **It moves BloodHound off `ifrit`.**
    [ADR-0017](adr/0017-buy-ifrit-for-iops-and-keep-the-range-disposable.md)
    had sized `ifrit` around it. ADR-0017 carries a note pointing to ADR-0081.
  - **Sized against `Saruman` as it was read today:**
    - **RAM:** 75 GiB of 125 free.
    - **`large_data`:** 28.7% written, but its thin volumes are already
      allocated to 920 GiB of an 876 GiB pool.
    - **The disks that follow from that:** the OS disk goes on `local-lvm`, as
      `phoenix`'s did, and only the 32 GiB data disk goes on the SSDs.
  - **The image is distroless and runs as root.** The `bloodhound` service
    therefore has no health check, and it joins `loki` in
    `check_compose_health.py`'s `ABSENT_BINARIES`. It is run as `nobody`, and
    `up{job="bloodhound"}` on `alexander` answers whether it is alive.
  - **Not done here, by design:**
    - **`INGEST_TOKEN_EDEN` on the lab side.** `stacks/lab/compose.yaml`
      requires every token it names, so adding the name before its value is
      in `secrets/lab.sops.yaml` would fail `alexander`'s next render. It goes
      in with the guest's key, in the pull request that writes the guest down
      as built (the runbook's §5).

- **The six domain guests are declared in `tofu/`, ready for #448's rebuild
  proof.** Their VMIDs, templates, sizes, MACs, SMBIOS UUIDs and startup order
  were read from the hand-built guests' `qm config` and written into
  `tofu/guests.tf`. The guest module gained a MAC (ADR-0077 decision 6), the
  UUID and the startup order. It now also states q35, OVMF and the EFI disk on
  every guest, and the TPM on Windows. Every template is UEFI, and the
  provider's default is SeaBIOS.
- **`labadmin` is now in code.** Both endpoints had it, in Administrators,
  and nothing in `ansible/` made it. Windows 11's setup creates it, and a
  clone of 911 would not have had it. `roles/endpoint_admin` creates it when
  it is missing, from `LAB_ENDPOINT_ADMIN_PASSWORD`, and `verify.yml` checks
  it on both endpoints.
- **The rebuild itself has not run yet.** `build-the-lab-domain.md`'s
  "Rebuild from the pipeline" is the procedure: import, destroy, apply,
  configure, verify.
- **Packer is pinned the way tofu is**
  ([#851](https://github.com/Gerrrt/HomeLab/issues/851)). Until today,
  `packer/versions.pkr.hcl` required `>= 1.11.0`, and
  [`build-the-lab-templates.md`](runbooks/build-the-lab-templates.md) §1
  installed whatever HashiCorp's apt repository held, while CI linted with
  `hashicorp/packer:1.16.1`. The requirement is now `~> 1.16.0`, and §1
  installs the 1.16.1 zip after checking it against `SHA256SUMS`. A host that
  had packer from apt removes it along with the repository. phoenix was such a
  host: it held `packer 1.16.1-1` from apt, the right version only because
  nothing newer had shipped yet. §1 was run there the same day. The apt package
  and the repository are gone, the zip's checksum matched, and as `locke`,
  `command -v packer` prints `/usr/local/bin/packer`, `packer version` prints
  `Packer v1.16.1`, and `packer init` accepts the new `~> 1.16.0`.
- **The guest module rejects sizes Proxmox would reject.** `disk_gib` must be
  at least the template's own disk: 32 for Ubuntu, 64 for Kali and Windows.
  `memory_mib` must be at least 1024 for Linux and 2048 for Windows, and
  `cores` at least 1. All three are checked at plan, where before a disk that
  was too small failed only at apply.
- **9182 is named once.** The new `windows_exporter_port` in
  `group_vars/all.yaml` feeds the MSI's `LISTEN_PORT`, the firewall rule and
  `verify.yml`'s two checks.
- **Sysmon and Pktmon are on the lab domain**
  ([#450](https://github.com/Gerrrt/HomeLab/issues/450),
  [ADR-0080](adr/0080-record-the-lab-domain-with-sysmon-and-capture-on-demand-with-pktmon.md)).
  - `roles/sysmon` (`--tags sysmon`) installs Sysmon 15.22, pinned by sha256,
    on all six guests. It runs sysmon-modular's balanced profile, vendored
    from release `configs-082cba578667` by
    `scripts/vendor-sysmon-config.sh`.
  - `verify.yml` now fails on any guest where Sysmon is not running that
    version with that config.
  - `pktmon-start.yml` and `pktmon-stop.yml` capture on one guest and fetch
    the pcapng to `phoenix`.
  - Read from the six first: none had Sysmon, all six have `pktmon`.
  - **Applied from `phoenix` the same evening.** `carbuncle` went first, alone.
    Its config step reported no change straight after the install, which
    confirmed that Sysmon's `ConfigHash` is the sha256 of the file it is
    handed. Then all six were applied with `failed=0`. A second run gave
    `changed=0` on all six, and `verify.yml` passed on all six.
  - **What it records.** A `whoami /all` on `carbuncle` came back as event 1,
    with its full command line, its parent's command line, and the rule name
    `technique_id=T1033`. Within minutes of the install, the channel also held
    image loads (7) and pipe events (17).
  - **Pktmon round trip on `carbuncle`, filtered to 445.**
    - Without `--limit`, and while a capture was running, the start was
      refused.
    - The fetched pcapng held 20 packets, all TCP 445 between `carbuncle` and
      `titan`. Nothing was left on the guest.
    - The first stop failed after it had stopped and converted the capture.
      A `delegate_to: localhost` task had inherited the group's PowerShell
      shell type. The task was removed, and a rerun of the stop now picks up
      a capture left that way. That rerun is the one that fetched the file.
- **JA4+ is live on `fenrir`, and #776 closes**
  ([#776](https://github.com/Gerrrt/HomeLab/issues/776),
  [ADR-0069](adr/0069-vendor-the-ja4-scripts-into-the-sensor-stack-rather-than-build-an-image.md)).
  This corrects the 2026-10-01 entry "JA4+ is vendored into `stacks/sensor`,
  and not yet deployed". The stack deployed from `main`.
  - **Live since 2026-10-04.** The first archived `ssl.log` with a `ja4`
    field is `ssl.2026-10-04-13-33-43.log`. `sensor-zeek` mounts
    `/zeek/site/ja4` read-only, and `ja4ssh.log` and `ja4d.log` are written
    beside the stock logs.
  - **A guest's outbound TLS carries a JA4.** All six domain guests
    (`10.0.30.50`–`.55`) do, for example `10.0.30.54` to `login.live.com` with
    `ja4` `t13d2013h2_2b729b4bf6f3_e24568c0d440`. The other Windows guests'
    calls to `settings-win.data.microsoft.com` share
    `t12d1809h2_4b22cbed5bed_7af1ed941c26`. One client stack gives one
    fingerprint, which is the reason for choosing JA4 over JA3.
  - **The lab's Loki returns them.** `{job="zeek"} | json | ja4 != ""` on
    `alexander` returned lines. Counted over the 24 hours to 2026-10-07 05:30
    UTC, `ssl` lines with a JA4 came from 12 sources:
    - 3,664 from the domain guests;
    - 17,655 from `Saruman`;
    - and the rest from `alexander`, `odin`, `10.0.30.70`, and two hosts on
      `10.0.50.0/24`.
  - **ADR-0069's capture-loss comparison is pending.** The windows are split
    by `capture_loss.log`'s and `stats.log`'s own timestamps, not by archive
    file names:
    - The "before" window is the corrected baseline: from 2026-10-01 05:25
      UTC to deployment. 05:25 is the first 15-minute interval after the GRO
      fix (#782). Intervals before it read 6–10% `percent_lost`, which was the
      reordering artefact, and they are left out.
    - The cut at deployment, 2026-10-04 13:33, is that of the first archived
      `ssl.log` with a JA4. It is approximate to the hour's rotation.

    | Window | gaps / acks | Worst 15-minute `percent_lost` | `pkts_dropped` | Packets |
    | --- | --- | --- | --- | --- |
    | 10-01 05:25 to 10-04 13:33, before | 0.027% | 0.23% | 0 | 444 M |
    | 10-04 13:33 to 10-07 05:27, after | 0.009% | 0.05% | 0 | 111 M |

    Neither window shows a rise. They are not yet comparable: the "after"
    window carries a quarter of the packets, so this is no finding either
    way. The full week after deployment ends around 2026-10-11, and the
    comparison is recorded in its own entry then.
- **Zeek's archive prune is a repository timer, not a cron line.**
  `/etc/cron.d/zeek-archive-prune`, typed by hand from
  [`build-the-sensor-guest.md`](runbooks/build-the-sensor-guest.md), was in no
  repository state and reported nothing. It is now
  `systemd/agent/homelab-zeek-archive-prune.{service,timer}`, shipped to
  `fenrir` by `install-agent-collectors.sh` and run through `run-scheduled.sh`,
  with the retention set once in the unit. The lab's Prometheus gained
  `ScheduledJobFailed`, `ScheduledJobStale` and `ScheduledJobNeverRan` to read
  its outcome ([#850](https://github.com/Gerrrt/HomeLab/issues/850)). Not yet
  installed on `fenrir`.

- **Recorded late: #449's population went onto the domain on 2026-10-03**
  ([#449](https://github.com/Gerrrt/HomeLab/issues/449),
  [ADR-0078](adr/0078-populate-the-lab-domain-from-a-committed-file-and-a-seed.md)).
  It was recorded on the issue that day and not here. This is written on
  2026-10-06, when the roadmap was found still saying "not yet applied".
  - **What was applied from `phoenix`, merged as
    [#832](https://github.com/Gerrrt/HomeLab/pull/832):**
    - **`--tags population`:** 41 accounts from the committed
      `ansible/population/population.yaml`. Forty were drawn by
      `scripts/gen_population.py --count 40 --seed 449`, and `authgen` is the
      forty-first. They sit in six department OUs under `OU=People`, with a
      global group per department and three cross-cutting groups under
      `OU=Groups`.
    - **`--tags authgen`:** runbook §6's generator on `carbuncle` and
      `siren`. `authgen` moved from `CN=Users` into `OU=IT`.
    - **Passwords:** none in git. Each is derived on `phoenix` from
      `LAB_POPULATION_SEED` and the account name.
  - **Proved on `main`'s code.** The rerun was at `00e23e4`, identical under
    `ansible/` to `b136208`. Its first apply made two changes per endpoint:
    the stored password and the first credential fingerprint. The second
    apply was `changed=0` on all six. The generator returned `0` on both
    endpoints, and `verify.yml` passed on all six. `verify.yml` now also
    checks four things:
    - `OU=People` holds exactly the file;
    - every population group exists;
    - the generator runs as `AD\authgen`, compared by SID;
    - its last run succeeded.
  - **Still open on #449:**
    - the rest of
      [`build-the-lab-domain.md`](runbooks/build-the-lab-domain.md) §5: the
      tiers, the SPN account, the Tier 0 GPO and the shares;
    - the deliberate weaknesses, each its own tag on top of the population.

## 2026-10-05

- **The CRS326 is on RouterOS 7, and reset.** Phase 1 of
  [`swap-the-switch.md`](runbooks/swap-the-switch.md) began at the bench
  ([#444](https://github.com/Gerrrt/HomeLab/issues/444)). The MokerLink's
  configuration was exported, and the port map was checked against the wiki;
  port 15 is `smaug`, and no more than 24 copper ports are in use. The CRS326
  arrived on RouterOS 6.48.6, which is end of life and older than the fix for
  CVE-2023-30799. The runbook's commands are written for v7, so it went to
  6.49.22 and then to 7.23.7 long-term before the reset, so the reset ran on
  the version it keeps. [`hardware.md`](hardware.md) has the serial and MAC.
- **Phase 1 is done at the bench, apart from the SNMP proof.**
  - The identity is `neo`.
  - `www-ssl` serves the estate-CA leaf, and a browser at `10.7.7.2` showed
    no warning. That needed `reverse-proxy` disabled, which 7.23 enables on
    the same port.
  - `ftp`, `telnet`, `api` and `api-ssl` are off.
  - SNMP has one v3 user, `prometheus` (SHA1/AES), limited to `10.0.99.20`,
    and the default `public` community is disabled.
  - The bridge follows the wiki's 2026-09-17 port map. Port 1 is the trunk,
    with all six VLANs tagged and management untagged on VLAN 1. Ports 2–24
    accept untagged frames only, each with its VLAN as PVID. VLAN 1 holds only
    the bridge and port 1, so management is not reachable from an access port,
    as it was on the MokerLink. The SFP+ cages are disabled. There is no
    mirroring.
  - `snmp-verify.sh` cannot reach a switch on a desk, so the v3-only proof
    moves to Phase 2.

## 2026-10-04

- **The CRS326's 24HPOW was delivered on 2026-09-26**, the evening of the
  day the 2026-09-26 entry below called it still in transit. The repository
  went on saying so for eight days. Nothing but the bench time gates Phase 1
  of [`swap-the-switch.md`](runbooks/swap-the-switch.md) now, and it has not
  started ([#444](https://github.com/Gerrrt/HomeLab/issues/444)).

- **`deploy-agent.sh` proves the log path with a line it writes itself.**
  Its arrival check asked Loki for any line from the host newer than the
  deploy. golem, an idle backup server, logged nothing in the three minutes,
  so a working agent was reported as broken. Its logs were reaching Loki by
  all three paths, which a hand-sent `logger` line showed. The script now
  sends a unique marker with `logger` on the target once the agent is up,
  then looks for that exact text. It travels the host's own logging, so it
  arrives exactly when the host's logs are shipped. It is found by text, so
  the search runs from ten minutes before the deploy to ten minutes after the
  wait, and tolerates up to ten minutes of clock skew either way. If `logger`
  cannot run, the old check stands in, with a warning, and its failure
  message no longer names a marker that was never sent.

- **#485 closes: what `golem` does is visible, and its first nightly run is
  verified** ([#485](https://github.com/Gerrrt/HomeLab/issues/485),
  [ADR-0053](adr/0053-run-pbs-on-saruman-with-its-datastore-on-smaug-over-nfs.md)).
  - **The first real backups.** The 21:00 job on 2026-10-03 backed up `odin`
    and the domain's six, 21:00 to 22:53, all OK. Sunday's 03:00 verify job
    re-read all seven and passed them, in 41 minutes. Those are the backups
    ADR-0053 was written for, verified, which was half of what kept #485
    open.
  - **The other half.** `scripts/collect-pbs-task-state.py`, on `golem`
    hourly, reads PBS's job-state API as root: each verify, prune and
    garbage-collection job's last outcome and when it ended, and each
    datastore's snapshots by verify state, the unencrypted ones, and the
    newest. Seven lab rules read it: `PbsJobFailed`, `PbsVerifyOverdue`,
    `PbsNoVerifyJob`, `PbsSnapshotVerifyFailed`, `PbsBackupStale`,
    `PbsSnapshotUnencrypted` and `PbsTaskStateStale`, each with a firing
    and a quiet test. "Unencrypted" is read from each archive's crypt mode,
    not from the key fingerprint, which a `sign-only` backup also has
    (review on #904). Its
    fixtures are `golem`'s own answers that morning. Installed on `golem`
    with `install-agent-collectors.sh`; the series reach `alexander`, and
    every rule's expression is quiet against them.
  - **One garbage collection, run early.** The fixture for a garbage
    collection that has run had to be real, so the first one was started by
    hand that morning rather than waiting for Saturday. 11 minutes, nothing
    removed, as a first run must; 575 GB of backups take 115 GB on
    `erebor`.
  - **The label it does not use.** The job's ID is `pbs_job`, not `job`,
    which Prometheus already sets to the scrape job and would have renamed
    the collector's to `exported_job`.
  - **Not deployed yet.** The seven rules reach `alexander` with the next
    `make up STACK=lab`, which cannot render while the lab's secrets lack
    #834's four tokens. Until then the collector's series arrive and nothing
    evaluates them.

- **`ContainerGone` fired 352 times at once, and now watches only the
  deployed stacks** ([#901](https://github.com/Gerrrt/HomeLab/issues/901)).
  - **What happened.** The rule from #838 reached the live stack with the
    day's converges. It watched every container cAdvisor had seen in the
    last seven days and excluded only `homelab.logs=off`. The week's
    throwaways all fired together: 295 on `trinity`, 49 on `prometheus` and
    8 on `oracle`. They were promtool and validation `docker run`s, the
    dashboard round-trip, hardened-boot and compose-health probes, build and
    restore rehearsals, and the old hand-made `db` and `wiki` on `oracle`.
    None of them was a service. Every service that should run was running.
  - **The silence.** Two silences, on the exact names, expire 2026-10-12. The
    first one also covered `trinity`'s real `sensitive-home-assistant` and
    was replaced. `ContainerGone` as a whole was never silenced.
  - **The fix.** The rule now watches the compose projects this repository
    deploys (`observability`, `sensitive`, `wiki`, `lab`, `soc`, `sensor`),
    plus `alloy`, which `deploy-agent.sh` runs outside compose. Against live
    data it fires for none of the 352. It watches the 34 service containers
    running on the three hosts. The promtool test adds a bare `docker run`
    container and an undeployed project (`mfscratch`), and both stay quiet.
    A new stack has to be added to the rule's project list.

- **The alert-path runbook says how to prove the Loki ruler's alerts page**
  ([#837](https://github.com/Gerrrt/HomeLab/issues/837)).
  `verify-the-alert-path.md` had the healthy check only. It now has the
  failure test #837 asks for. A compose override under `/tmp` points the ruler
  at an Alertmanager that is not there. `LokiRulerNotificationsFailing` pages
  in about 12 minutes and `LokiRulerSilent` in about 21, over the path the
  heartbeat proves. The override never touches the deployment checkout, which
  converge needs clean. Step 3 checks that the override took before anyone
  waits on it.

## 2026-10-03

- **`golem` gets its own token at the lab's ingest proxy**
  ([#485](https://github.com/Gerrrt/HomeLab/issues/485),
  [#834](https://github.com/Gerrrt/HomeLab/issues/834)). The first run of
  `deploy-agent.sh` against `golem` stopped before it changed anything,
  correctly: since #834 every client pushes with its own token, and `golem`
  had none. `INGEST_TOKEN_GOLEM` is now in the proxy's map, compose,
  `render-config.sh`'s list, the validation env and `lab.example.yaml`, and
  so is a documented slot for §7's `PBS_ENCRYPTION_KEY`.
  `build-the-backup-guest.md` §10 now says to export the token first.

- **`golem` is built: the lab has a backup, not only revert**
  ([#485](https://github.com/Gerrrt/HomeLab/issues/485),
  [ADR-0053](adr/0053-run-pbs-on-saruman-with-its-datastore-on-smaug-over-nfs.md)).
  #485 stays open.
  - **What exists.** VMID 180 on `Saruman`, Proxmox Backup Server 4.2 from
    an ISO whose SHA-256 matched both Proxmox's `SHA256SUMS` and its
    downloads page, kept on `local` and not on `smaug-iso`. Its datastore
    `erebor` is `smaug`'s `erebor/pbs` over NFSv4, mounted on a mountpoint
    made immutable while empty, and PBS's own access-time check passed when
    the datastore was made. `Allow NFS from golem to smaug` sits directly
    above *Block access to CasaBonita* on `igc0.30`. `Saruman`'s storage
    `golem` encrypts with a key it generated, and the nightly 21:00 job
    takes `odin` and the domain's six, which both exist now, though the
    runbook expected neither.
  - **The proof.** A backup of `phoenix`, 32 GiB in 6 min 43 s over the
    firewall, was marked encrypted and verified with no errors. It restored
    to VMID 979 at 325 MB/s, and the copy booted with its NIC unlinked.
    Then both were deleted.
  - **What the runbook got wrong.** §6 granted `DatastoreBackup` to the
    token alone. A PBS token holds the intersection of its permissions and
    its user's, so it held nothing, and `pvesm add` could not find the
    datastore. The user needs the role too, and §6 now says so. §9's
    deletion of the test snapshot from `Saruman` was refused for the same
    role, correctly: `Saruman` can store a backup and cannot remove one. It
    is deleted on `golem` instead.
  - **Seen in passing.** Making `golem`'s disk took `large_data`'s thin
    volumes to 920 GiB promised against an 894 GiB pool. Use is 34%, and
    LVM's autoextend is off.
  - **The same evening.** The encryption key went into
    `secrets/lab.sops.yaml` and onto paper (§7), and `golem`'s Alloy agent
    was deployed from the Mac (§10): its host metrics, its own and its logs,
    `auth.log` and `syslog` through `rsyslog` included, reach `alexander`.
    It needed a token of its own at the lab's ingest proxy first (#896).
  - **What keeps #485 open.** §10's collector, which puts the verify, prune
    and garbage-collection outcomes where the lab's alerting reads them.
    Then the first nightly backup from §8 verified.

- **Every Loki rule has a behaviour test, and a second dead branch is fixed.**
  - **The gap.** #893 tested the 8 critical rules. The other 11 had syntax
    checks only, and the coverage gate asked only for critical ones.
  - **The fix.** Fixture cases for all 11, and a gate that requires every
    rule. `LokiRulerWatchdog` is excused from needing a quiet case, because
    it is `vector(1)`. Three rules assert an absence over 30m, 2h or 9h, so
    each case now takes a span to itself. The runner checks every rule's own
    range against that spacing rather than trusting it.
  - **What it found.** `NewUserOrGroupCreated` matched
    `(useradd|groupadd|usermod).*new (user|group)`. Alloy's journal source
    forwards `MESSAGE` alone, which carries no program name, so the journal
    branch never matched: a journal-only host could create users unseen.
    `usermod` never logs either phrase. The rule now matches shadow-utils'
    own `new (user|group): name=`. The tests' first complete CI run failed
    on that case alone, 41 of 42, as intended.
  - **Left alone.** `KernelOomKill` skips cgroup OOMs on purpose, and
    `ContainerOomKilled` has those. An OOM in a non-container cgroup, such as a
    systemd service with `MemoryMax`, is seen by neither.

- **The critical Loki rules have behaviour tests, and they found a dead one**
  ([#843](https://github.com/Gerrrt/HomeLab/issues/843)).
  - **The gap.** `check_loki_rules.sh` proves the LogQL parses. Nothing proved
    it matches, so a regex no device line satisfies passed and stayed silent.
  - **The fix.** `scripts/test_loki_rules.py` pushes fixture lines into the
    pinned Loki and runs each rule's own `expr` as an instant query, comparing
    the series returned. There are 21 cases over the 8 critical rules, in each
    source's real line format. Every critical rule needs a case that fires and
    one that does not. It runs in `make check-loki-rules`, `validate.sh` and
    CI.
  - **What it found.** `DiskIoErrors` matched smartd with `SMART.*FAILED`.
    smartd writes `FAILED SMART self-check` and `SMART Failure:`, and the
    match is case-sensitive, so that branch never fired. The tests' first
    complete CI run failed on that case alone, 20 of 21, as intended, and the
    regex now names both lines.
  - **What the runner needed.** The very first run never got that far: the
    fixtures are hours old, so the ingester flushed their chunks at once and
    dropped them from memory before the store could serve them. The test
    config now keeps them (`max_chunk_age`, `chunk_retain_period`).
  - **Not covered.** `for:`, Alloy's labelling, and the 11 warning rules.

- **#440 closes: the lab's templates are built, and a rebuild is one
  command** ([#440](https://github.com/Gerrrt/HomeLab/issues/440),
  [ADR-0074](adr/0074-build-the-lab-templates-with-packer-from-phoenix.md)).
  - **What exists.** 901 Ubuntu 26.04, 911 Windows 11 Pro 26H2 and 912
    Server 2025 evaluation, built on `Saruman` from `phoenix` with installers
    read from `smaug-iso` (ADR-0072). Each was smoke-tested on a fresh full
    clone: an address from the guest agent, its hostname, and `phoenix`'s key
    logging in over SSH, as `smoke` on Linux and as Administrator on
    Windows.
  - **What the issue asked for.** Building the same template twice: 901
    was built again with `-force`, and 912 three times.
    `LabWindowsEvaluationExpiring` now has a command for an answer, about 35
    minutes for 912.
  - **What it took.** The ISO store's daily checksum check (#796), which
    was written before any build read from the store. Then seven fixes,
    each found on a real build or its clone: the boot order (#812); sysprep
    run outside WinRM (#816); `call winrm` (#822); then OpenSSH installed
    elevated, no automatic BitLocker, the RID-500 Administrator enabled,
    and WinRM's clean-up made to run (#829). The entries below have each
    one.
  - **What it does not include.** Kali (902) builds on `ifrit`, which does
    not exist yet, and is
    [#790](https://github.com/Gerrrt/HomeLab/issues/790).

- **Template 911 (Windows 11 26H2) builds. Three Windows 11-only faults
  stood in the way, and one more in 912's clones**
  ([#440](https://github.com/Gerrrt/HomeLab/issues/440)).
  - **OpenSSH would not install.** `Add-WindowsCapability : Access is
    denied`. Windows 11 downloads OpenSSH Server through Windows Update,
    which refuses Packer's WinRM network logon. `openssh.ps1` now runs
    elevated, as a scheduled task. Server ships it installed.
  - **Sysprep never finished.** The build waited 45 minutes for a power-off.
    On the kept disk, `blkid` read the Windows partition as
    `TYPE="BitLocker"`: Windows 11 turns on device encryption by itself
    with a TPM and Secure Boot, and sysprep will not generalise an
    encrypting volume. `PreventDeviceEncryption` is now set in the answer
    file's `specialize` pass. `sysprep.ps1` fails at once, while WinRM can
    say so, if the drive is not `FullyDecrypted`. The next build's sysprep
    took 2m32s.
  - **SSH to the clone was reset at the first auth request.** sshd's debug
    log, switched on through the guest agent, read `LsaLogonUser() failed
    ... Status 0xC000006E SubStatus 0xC0000072`: the built-in Administrator
    was disabled. Client Windows disables it by default and generalising
    restores that, so `SetupComplete.cmd` now enables the RID-500 account
    before starting sshd. Enabling it by hand on the kept clone let
    `phoenix`'s key in.
  - **WinRM's clean-up on a clone had silently done nothing, on 912 as well
    as 911.** WinRM had not started yet when `SetupComplete.cmd` ran, so
    deleting the build's HTTP listener and turning off Basic auth both
    failed "cannot connect". The service was disabled afterwards, but the
    configuration stayed. The script now runs `net start WinRM` first. 912
    needs a rebuild to carry it.
- **The key scripts' verify hints name the stack they acted on.**
  - **The gap.** `add-recipient.sh` closed by telling the operator to run
    `make secrets-verify-backup KEY=…` with no `STACK`, so it defaulted to
    `observability`. The sensitive tier's re-key (#835) hit it. The new key is
    also on the catch-all rule, so following the hint would have passed against
    `observability.sops.yaml` and recorded the proof there.
    `SecretsKeyBackupUnproven` would have kept naming the key for `sensitive`.
  - **The fix.** `add-recipient.sh`, `remove-recipient.sh` and `bootstrap.sh`
    all take a stack, and each now prints `STACK=<that stack>` in its hint.
- **The sensitive tier's secrets open with two keys, its backups will, and CI
  refuses one** ([#835](https://github.com/Gerrrt/HomeLab/issues/835)).
  - **The gap.** `secrets/sensitive.sops.yaml` was created on 2026-09-28
    with trinity's key alone. #294, which added the technical second, had
    closed before this rule existed. The tier's volume backups were encrypted
    to the same single key, Vaultwarden's included.
  - **The fix, on trinity.** `make secrets-add-recipient` added the
    technical second (`age19mkg…`), which re-keyed the file. Re-keying
    changes only future sets: the volume sets already taken still open with
    trinity's key alone. Two steps were still pending when this landed. The
    next `make backup STACK=sensitive` after converge is the first set
    encrypted to both keys. `make secrets-verify-backup STACK=sensitive` against
    the technical second's own copy proves that key opens the file.
  - **The guard.** `check_sops_rules.py` now reads each committed file's own
    recipients. It fails if they differ from the file's rule, or if a file
    whose key guards data has fewer than two. That covers observability,
    sensitive and tofu.
    - soc and lab are left out on purpose: their keys open only credentials a
      rebuild regenerates. The lab is #671's question.
    - The guard's first CI run failed on the real file, as it should have.
- **morpheus's resolver and its disks are watched**
  ([#841](https://github.com/Gerrrt/HomeLab/issues/841)).
  - **Unbound.** The house resolves through Unbound on morpheus, and the only
    check on it was a TCP connect, which passes while every query gets
    SERVFAIL. It is now asked for example.com, the same question AdGuard is
    asked. `UnboundNotAnswering` fires only while AdGuard answers, because a
    dead AdGuard breaks Unbound too and already pages.
    `AdGuardNotAnswering` now selects `name="adguard"`, so it cannot fire for
    an Unbound fault.
  - **Filesystems.** HOST-RESOURCES-MIB `hrStorageTable` is added to the
    `pfsense` SNMP module, and `GatewayFilesystemCritical` mirrors
    `HostDiskCritical` for the firewall that runs no node_exporter. Memory is
    collected but not alerted on, because ZFS's ARC holds memory by design.
    `snmp.yaml` was written to the generator's format without the generator
    (no Docker where it was authored). Regenerate it before relying on it.
  - **What the walk found.** The table on morpheus has 751 rows, not a few
    dozen. 13 are mounts; 735 are FreeBSD kernel allocator zones (`UMA:`,
    `MALLOC:`). Walked whole, that would have been about 120 GETBULKs and
    2,250 series nothing reads. A dynamic filter now walks `hrStorageDescr`
    alone and fetches the other columns only for descriptions starting with
    `/`. bsnmpd's description is `/var, type: zfs, dev: pfSense/var`, not the
    bare mount point. So the rule and the dashboard derive `mountpoint` with
    `label_replace`, and the test fixtures use the real strings.
- **A stopped Loki ruler now pages**
  ([#837](https://github.com/Gerrrt/HomeLab/issues/837)).
  - **The gap.** Every security alert is evaluated by Loki's ruler, and the
    Watchdog proves only Prometheus's path. A ruler that stopped evaluating,
    or could not reach Alertmanager, silenced all of them while the heartbeat
    stayed green. The dashboard charted the ruler's failures, and no rule read
    them.
  - **The fix.** `LokiRulerWatchdog` fires forever in Loki and is routed to
    `null`. Three Prometheus rules read the ruler's own metrics:
    `LokiRuleEvaluationFailures`, `LokiRulerNotificationsFailing`, and
    `LokiRulerSilent`, which fires on a flat sent counter or an absent one.
    The heartbeat already proves the path these three use, so no second
    external check is needed. Tests cover all three, including the absent
    metric.
- **`check_docs.py` now checks the deploy runbook's Rules-page figure.**
  - **The gap.** `deploy-stack.md` step 2 says the page "lists 129: the 127
    alert rules ... plus the two recording rules". That sentence has three
    counts, and only the alert-rule count was checked. Catching up #840's
    branch with main moved the alert-rule count to 132 and left the total at
    129. A deploy following that step would expect five fewer rules than a
    healthy page shows.
  - **The fix.** Two counted claims, not a new assertion, so README's
    assertion count stands. `page lists N` must equal the Prometheus alert
    rules plus the `record:` rules, both counted from the rule files.
    `N recording rules` is checked beside it, because it is the other half of
    the sum.
  - **Proven by mutation.** Three cases each fail with the line named: the
    total left stale, the recording-rule count wrong, and a third recording
    rule added to `ids.rules.yaml` with the prose untouched.
- **The stack's self-monitoring metrics have rules behind them**
  ([#840](https://github.com/Gerrrt/HomeLab/issues/840)). Each of these was
  charted on a dashboard, or exported and read by nothing:
  - `AlertmanagerConfigReloadFailed`, the twin of Prometheus's.
  - `PrometheusNotificationsFailing`, for send errors or dropped alerts on the
    hop to Alertmanager.
  - `PrometheusTsdbFailures`, covering compaction, WAL corruption, block
    reload and head truncation, each named in a `failure` label.
  - `AlloyRemoteWriteFailing`, for an agent whose samples are being refused.
  - `AlloyComponentUnhealthy`, for a pipeline component down while the agent
    stays up.

  The two Alloy rules read each agent's self-scraped copy (`job=~".+-alloy"`),
  so the local agent, which is also scraped directly, alerts once. A test
  holds that, and a version of the rule without the filter fails it.
  Each rule carries a `dashboard` annotation naming the row and panel to
  open. Two panels are new under the Prometheus row: TSDB failures, and the
  alert hand-off to Alertmanager. The TSDB and notification counters are
  scoped to `job="prometheus"`, as the dashboard's are, so another
  component's embedded storage cannot page as this server's.
  Prometheus having no Alertmanager at all is left to the Watchdog heartbeat,
  because no rule could deliver that page.
- **No Alloy on the lab segment holds the Docker socket any more**
  ([#836](https://github.com/Gerrrt/HomeLab/issues/836)). Authored; it
  lands on each guest at its next `make up`.
  - **The gap.** `alexander`, `odin` and `fenrir` each mounted
    `/var/run/docker.sock` into Alloy. `:ro` does not stop
    `POST /containers/create`, so that was root on three VLAN 30 hosts, two
    of them holding age keys. `docs/security.md` named only `oracle`.
  - **The fix.** Each stack gets the estate's `docker-socket-proxy` (#193),
    with the same digest and the same GET-only allowlist, and Alloy reads the
    API through `DOCKER_API`.
  - **The guard.** `check_compose_health.py` fails on any `docker.sock`
    mount outside the proxy image, with ten fixtures.
  - **What review found.** Each Alloy's `/:/rootfs:ro` carried
    `/rootfs/run/docker.sock` past the proxy, because `:ro` does not stop
    `connect()`. That was true of the estate's Alloy since #193. `/rootfs/run`
    is masked in all four now, as is smaug's `/host/run`. The guard also
    covers the `/run/docker.sock` spelling, a mount of `/run` itself, and an
    unmasked `/`.
  - **Still open.** `oracle`'s agent is a single `docker run` from
    `deploy-agent.sh`, not a compose service, so the guard cannot see it.
- **A container that stops and stays stopped now raises an alert**
  ([#838](https://github.com/Gerrrt/HomeLab/issues/838)).
  - **The gap.** The container rules covered restart loops, OOMs, memory and
    CPU. A container that exited and stayed down just lost its cAdvisor
    series, and nothing read that. smaug's media apps had no container metrics
    at all.
  - **Where cAdvisor runs:** `ContainerGone`. A container seen in the last
    seven days and not now, on a host still reporting, alerts. Throwaway
    `homelab.logs=off` containers are excluded. Removing a service on purpose
    means silencing it with the issue that removed it.
  - **smaug:** `scripts/collect-container-state.sh`, as a TrueNAS cron job in
    ADR-0047's shape, feeds `ContainerNotRunning` and `ContainerStateStale`.
    It needs the one-time cron entry in `build-the-nas.md` §6.9.
  - Tests cover all three. Two deliberately broken versions of `ContainerGone`
    were caught by them.
  - trinity's sites from the outside are #855.
- **The ruleset no longer requires a branch to be up to date before it
  merges, or its commits to be signed.** `strict_required_status_checks_policy` is false in
  `.github/rulesets/main.json` and on GitHub.
  - **What happened.** The five required checks still have to pass; only the
    "rebase onto main first" requirement is gone. With it on, every merge
    sent every other open PR back to `BEHIND`, and eleven review PRs touching
    the same rule files could only merge one at a time, each after another
    round of CI.
  - **What a merge queue would have done, and why there is none.** It keeps
    the guarantee and drops the chore, but GitHub offers it only on
    repositories owned by an organization, and this one is owned by a user.
  - **What still covers the gap.** Two PRs that pass alone could break
    together. `main`'s own CI runs after every merge, and `converge.sh` will
    not deploy a tip whose checks are not green (#833).
  - **`required_signatures` is gone too.** This corrects the #833 entry
    below, which says the ruleset requires signed commits. The rule held
    every PR whose branch commits were unsigned, and that was all of them,
    while protecting nothing: merges are squash-only, so every commit that
    lands on `main` is GitHub's own squash, signed with its web-flow key, and
    `converge.sh` checks that signature before deploying.
- **The lab's Prometheus and Loki stop taking orders from VLAN 30**
  ([#834](https://github.com/Gerrrt/HomeLab/issues/834)). Authored, not yet
  deployed. The rollout is ordered, clients first, in `stacks/lab/README.md`.
  - **The gap.** The repository review found both published to the whole of
    the segment built to hold attackers, unauthenticated. Anything there
    could `POST /-/quit`, forge series, and delete log ranges.
  - **The fix is ADR-0067 moved one segment down.** The stores are on
    loopback, and `stacks/lab/Caddyfile` on `10.0.30.40` holds one token each
    for `odin`, `phoenix` and `fenrir`, plus a reader token.
    - The tokens are the lab's own, two copies each: `lab.sops.yaml` for the
      proxy, and each client's own secrets.
    - `fenrir` gets its first secrets file and `.sops.yaml` rule, and moves
      to `make up STACK=sensor`.
    - `deploy-agent.sh` no longer decrypts the estate's tokens for a lab
      target.
  - **Not covered.** Nothing pages if the proxy is bypassed: the lab has no
    Alertmanager (#858).

- **The workflows are pinned and hardened the way the images already were**
  ([#839](https://github.com/Gerrrt/HomeLab/issues/839)).
  - **Pinned.** Every `uses:` is pinned to a commit SHA with its exact
    version beside it: `actions/checkout` v7.0.1 and `actions/cache` v6.1.0.
    These are the commits the major tags already pointed at, so nothing that
    runs changed. Dependabot now checks actions weekly instead of monthly.
  - **Hardened.**
    - `persist-credentials: false` on every checkout. `lint.sh` mounts the
      whole tree, `.git/config` included, into third-party images.
    - A `timeout-minutes` on every job, sized from recent maximums with
      headroom.
    - A queued concurrency group on `digests.yml`, with the re-enable command
      for GitHub's 60-day schedule pause written beside it.
  - **Checked.** zizmor runs in `make lint`, pinned as a `lint`-profile image.
    On `main` it found 16 problems: 9 unpinned actions and 7 credential
    persistences. After this change it finds none.

- **Every Prometheus alert rule has a test, and CI refuses one that does not**
  ([#843](https://github.com/Gerrrt/HomeLab/issues/843)).
  - **Twenty rules gained tests:** nine UPS, seven network, three stack and
    `ContainerOomKilled`. Each gets a firing case and the near-miss that must
    stay quiet. Coverage is 124 of 124.
  - **One of them could never fire.** `SwitchInterfaceDown` required the
    port's hourly maximum `ifOperStatus` to be 1 while the port read 2, and a
    window containing the current 2 has a maximum of at least 2. It has been
    `min_over_time` since. Its first test found that, which is #63's lesson
    again.
  - **The guard.** `scripts/check_rule_tests.py` fails CI, `make check-rules`
    and `validate.sh` on any alert, in any stack, that no promtool test
    selects. It checks per rule; the older per-stack guard only refused a
    stack with no tests at all.
  - `UpsBatteryUnproven`'s seven-day test has a file of its own at a 15m
    evaluation interval, which keeps it to two seconds.
  - **Still open in #843:** behaviour tests for the Loki rules, which need a
    running Loki to push fixture lines into.

- **oracle's Alloy, the last one holding the Docker socket, gives it up.**
  Authored;
  it lands at the next `deploy-agent.sh` run against oracle.
  - **The gap.** #193 and #836 took the socket off every Alloy run from a
    compose file. oracle's is a `docker run` in `deploy-agent.sh`, so the
    compose check never saw it, and it kept the socket mounted.
  - **The fix.** The script's Docker runtime now starts
    `alloy-socket-proxy` beside Alloy on a private `alloy` network, with the
    estate's image and GET-only allowlist. Alloy reads the API through
    `DOCKER_API`, and its `/rootfs/run` is masked, so `/:/rootfs:ro` no longer
    carries the socket past the proxy (the same review finding as #836).
  - **The guard.** `check_image_pins.py` refuses any `docker run` other than
    the proxy's, traced by image, that reaches the socket. That means the
    socket under either spelling, its directory, or an unmasked host `/`.
    Nine fixtures. Its first run found this one site and nothing else.

- **Every critical alert links to a runbook, and CI keeps it that way**
  ([#842](https://github.com/Gerrrt/HomeLab/issues/842)).
  - **The gap.** No rule had a `runbook_url`, and there was no runbook for a
    security alert at all. Many critical pages pointed at nothing:
    `InstanceDown`, `PfNotRunning`, every critical Loki security rule.
  - **Two new runbooks.**
    - `respond-to-a-security-alert.md`: a section per critical security
      alert, with its Loki query and the containment step.
    - `triage-a-critical-alert.md`: the availability, capacity and hardware
      alerts that had no runbook of their own.

    The other 15 critical alerts link to the runbook that already covered
    them, at the section that applies.
  - **The guard.** `check_docs.py` gains an eleventh assertion. Every critical
    rule must have a `runbook_url` naming a file in `docs/runbooks/`, and
    naming a heading in it if the link has an anchor. It computes anchors the
    way GitHub does.
  - **On the phone.** A single-alert ntfy page now ends with a 📖 line
    carrying the `runbook_url`. The ntfy template feeds both the in-house
    ntfy and the ntfy.sh copies.
  - **Also.** `docs/observability.md` no longer claims the switch UI is
    probed: those probes were removed on 2026-09-06.
- **A red merge can no longer reach a host**
  ([#833](https://github.com/Gerrrt/HomeLab/issues/833)).
  - **The gap.** The repository review found that the ruleset on `main`
    required a pull request but no status checks. `converge.sh` checks only
    GitHub's signature, which every merge carries, so a PR with a failing Lint
    would have been merged and deployed within the hour.
  - **The ruleset is now a file.** `.github/rulesets/main.json` requires the
    five CI checks (posted by GitHub Actions) and signed commits.
    - `scripts/check-ruleset.sh` compares it with GitHub, without a login,
      weekly in `digests.yml`.
    - `make apply-ruleset` applies it.
  - **Convergence asks for itself.** `converge.sh` reads the tip's own
    check-runs before deploying.
    - A finished failure is refused, and pages as `DeployTipRed`; `--allow-red`
      overrides it.
    - A check that is running, missing or cancelled waits for the next run.
      So does an API that did not answer. A long wait is `DeployBehind`.
    - 13 fixtures in `converge.sh --self-test`.

- **A pulled cable on `erebor` pages, once**
  ([#744](https://github.com/Gerrrt/HomeLab/issues/744), closed).
  - **The setup, 2026-10-02.** `build-the-nas.md` §6.8 ran at the console.
    The first run against the real `zpool status -j` read 3 leaves, all
    online and named by partuuid. The cron job failed at first: step 2's
    `ls` line was pasted into its Command field. `ZpoolVdevStateStale`
    caught it, and [#820](https://github.com/Gerrrt/HomeLab/pull/820)
    puts each cron command in its own block.
  - **The drill.** `ZVTBS4NL`'s data cable was pulled at 06:08 PDT. The pool
    read DEGRADED with the leaf REMOVED. `ZpoolNotOnline` paged at 06:13,
    and `ZpoolVdevNotOnline` stood down as designed. The cable was reseated and the leaf resilvered at 06:28:21: 392 KiB, the writes it had missed, in under a second with 0 errors. Both leaves are ONLINE with every counter at 0.
  - **The finding.** On the chipset's ports, a pulled cable degrades the
    pool, so it is the pool-level rule's fault. The faulted-under-ONLINE
    reading of 2026-09-19 came through the MegaRAID, which is gone.
    `ZpoolVdevNotOnline` stays armed for that reading.
  - **The leaf rule, live.** A cable pull cannot show `ZpoolVdevNotOnline`
    paging, so a synthetic textfile did: a pool `drill` reading ONLINE with
    one FAULTED leaf, written at 06:43:38. It paged critical at 06:45 and
    was removed at 06:46:08 (§6.8 step 5b). That was the done-when's other
    half.

- **`SmartDriveUnsafeShutdownsGrowing` pages on any tick again; a clean
  shutdown does not tick the S3520**
  ([#746](https://github.com/Gerrrt/HomeLab/issues/746)). This corrects the
  2026-10-01 and 2026-10-02 entries, which subtracted clean stops.
  - **What settled it.** Controlled stops on `smaug`, each read after the
    collector's boot run. A UI Restart read restart 1, unclassified 0. A UI
    Shut Down, off about four minutes and powered on by the button, read
    power-off 2 and an S3520 of **523**. A Restart the day before had also left
    it at 523. That is 0 ticks in 3 clean stops. The 522 -> 523 #746 started
    from was 2026-09-29, when the box was **unplugged** for the memory install
    after its Shut Down. The drive counted the unplug.
  - **Why the subtraction went.** With clean stops subtracted, a planned Shut
    Down that does not tick would cancel a real cut the same day, and nothing
    would page. The expression is #574's again:
    `(homelab_smart_unsafe_shutdowns_total - ... offset 1d) > 0`.
  - **What the clean count does now.** It only adds a line to the page. When
    `homelab_clean_shutdowns_total` moved the same day, the page says a clean
    power-off came first, so the likeliest cause is mains removed afterwards:
    an unplug, or the UPS cutting its output after ADR-0049's halt. A missing
    day-old point reads as zero, so the first power-off after install counts.
    It is a hint, not proof: whether a halt ran, and in time, is read from the
    event.
  - **Tests.** Five new promtool cases: a planned Shut Down is quiet; Shut
    Down then unplug fires with the line, including on install day; a Restart
    day fires without it; and another host's power-off adds nothing. The
    original three still pass. Six mutations were run, including the hint's
    own query, which promtool evaluates.
  - **Not measured.** Whether the TS150 keeps the SATA rail on standby power
    while "off". It is the likeliest reason an unplug ticks the drive and a
    Shut Down does not. Shut Down, unplug 30 s, power on would show it.

- **`ansible/` configures the hand-built domain, a second run changes
  nothing, and `verify.yml` passes on all six**
  ([#448](https://github.com/Gerrrt/HomeLab/issues/448),
  [ADR-0077](adr/0077-configure-the-lab-domain-with-ansible-from-phoenix.md)).
  #448 stays open for the rebuild.
  - **The way in.** Each of the six got key-only `sshd`, admitting
    `phoenix` alone, from its console on 2026-10-02. Each was checked from
    `Saruman`, and then logged into from `phoenix`.
    - On `carbuncle` and `siren`, the key file first held a draft's
      placeholder. `openssh.ps1` now refuses one (#821).
    - Their built-in Administrator was disabled and had no password, so
      `sshd` reset the connection during key exchange. It was enabled, with
      a password set, at each console.
  - **What the first real run changed.** All six moved from Pacific to UTC,
    and gained `C:\ProgramData\lab`. The four servers gained the
    licence-clock task, which wrote its first value. Joins, the forest, the
    forwarder, root hints, the clock and the Administrator password were
    already right, and were left alone.
  - **What the runs found in the playbook, not the guests** (#825, #827):
    - `win_dns_client` treats IPv6 resolvers it was not given as drift, and
      reported a change on both DCs every run. `::1` survived, but the role
      now sets IPv4 resolvers only, through `netsh interface ipv4`.
    - `win_powershell` skips a script in check mode unless it declares
      `SupportsShouldProcess`, so `--check` reported changes on state that
      was already right.
    - In `verify.yml`, `$isDc` overwrote the `[string]` parameter `$IsDc`,
      because PowerShell names ignore case. Every member ran the DC checks.
    - `dcdiag` cannot bind to the partner DC from an SSH key logon. Verify
      now reads the DC's own replication partner metadata. `repadmin` showed
      0 failures out of 5 both ways throughout.
    - In check mode, `exporter` and `licence_clock` failed or would have
      failed on a folder `base` had not made. They now report pending work
      instead.
  - **Proved.** On `main` after #825, `ansible-playbook lab-domain.yml`
    reported `changed=0` and `failed=0` on all six, DCs included.
    `verify.yml` then passed on all six. That covers the do-not-harden
    list, titan's unsigned SMB, replication, the clocks, and 9182 admitting
    `alexander` alone.
  - **What #448 still needs.** The six declared in `tofu/` with pinned MACs,
    which the guest module cannot yet take, and #440's first template build.
    Then `tofu destroy`, a rebuild, `lab-domain.yml` and `verify.yml`.

- **OpenTofu's first apply ran, and both proofs passed against real state.
  This closes #445**
  ([#445](https://github.com/Gerrrt/HomeLab/issues/445),
  [ADR-0076](adr/0076-provision-lab-guests-with-opentofu-and-encrypt-its-state-from-the-first-apply.md)).
  - **Setup.** On `phoenix`, tofu 1.13.1 and sops 3.13.3 were installed and
    checksum-verified, and `phoenix.env` gained the endpoint, the token and
    the state passphrase. `PhoenixBuilder` got `Pool.Allocate` on
    `/pool/proof`.
  - **Escrow.** The passphrase was escrowed to the estate's two recipients
    (#826). On `prometheus`, the hash of what the estate key decrypted
    equalled the one taken on `phoenix`.
  - **The apply.** `-var proof=true` cloned 998 from template 901 into a
    `proof` pool.
    - **Half one:** the proof guest's cloud-init password is not in the
      state, the state is the encrypted wrapper with no gitleaks match, and
      the passphrase is not in it either.
    - **Half two:** `git add` was refused by `.gitignore`, and with `-f`,
      `check-tracked-artefacts.sh` named the file and exited 1.
  - **Teardown.** `-var proof=false` destroyed the guest and the pool.
    Proxmox deleted the `/pool/proof` grant with the pool, which is the
    behaviour #803's review predicted.
  - **Found on the way, and fixed.**
    - `phoenix` had no guest agent, so `Saruman` could not reach it.
    - Its root volume was 15 GiB of a 30 GiB volume group, and full (#824).
    - tofu wrote the state 664 under the shell's umask. The runbook now
      sets `umask 077` and a 700 state directory before any tofu command.

## 2026-10-02

- **A restart no longer counts as a clean stop on `smaug`**
  ([#746](https://github.com/Gerrrt/HomeLab/issues/746)). This corrects the
  2026-10-01 entry's "It runs on the UI's Shut Down and Restart".
  - **What the first live reading showed.** The init scripts were installed
    and `smaug` was restarted from the UI. `homelab_clean_shutdowns_total`
    went to 1, stamped 57 s before the boot. The collector's file was
    rewritten 78 s after the boot, so the drive's reading was current. The
    S3520 stayed at **523**. A warm reboot never takes the drive's power
    away, so the drive counts power-offs, not stops.
  - **Why it mattered.** A restart counted as clean would cancel a real cut on
    the same day, and nothing would page.
  - **The fix.** `mark-clean-shutdown.sh` asks systemd where the stop is
    headed. `poweroff.target` and `halt.target` (the UI's Shut Down, the UPS
    halt) go up `homelab_clean_shutdowns_total`, which the rule subtracts. A
    restart goes up `homelab_clean_restarts_total` and anything else goes up
    `homelab_clean_stops_unclassified_total`; the rule reads neither. The
    rule itself is unchanged. 25 self-test fixtures, seven of them
    classification.
  - **Still to prove.** That the job list shows the target while TrueNAS runs
    a SHUTDOWN script: the next Shut Down should move the clean count, and
    the next Restart the restart count. If the unclassified count moves
    instead, the planned power-off pages, which is the loud failure. The
    restart already counted as clean today leaves the day-long window by
    2026-10-03.

- **tofu's image is multi-arch again, and a single-architecture pin fails CI.**
  - **What happened.** Dependabot's #811 moved the image to
    `opentofu:1.13.1-386`, the 32-bit x86 build. Dependabot reads that
    numeric suffix as a fourth version segment, so `-386` looks newer than
    the multi-arch tag (dependabot-core#15718). It pulled without error and
    CI stayed green, so `check-tofu-state-encryption.sh` was proving
    encryption with a 32-bit binary that `phoenix` will never run.
  - **The fix.** The pin is back to `1.13.1` and its index digest.
    `scripts/check_image_pins.py` now refuses any compose image on a
    `-386`, `-amd64`, `-arm64` or similar tag. The next such Dependabot PR
    goes red; close it rather than merging it.
  - **Not done.** There is no Dependabot `ignore`. With the suffix parsed as
    a version, the only `ignore` that matches is one exact release, which
    would need editing every release.

- **[#414](https://github.com/Gerrrt/HomeLab/issues/414): the lab domain's last
  three sections are done, and the build issue closes.** The six guests were
  built by hand on 2026-09-24 and 25. What was left was
  `build-the-lab-domain.md` §6, §10 and §11.
  - **§6, the authentication generator.** It needed one ordinary domain user,
    and [#449](https://github.com/Gerrrt/HomeLab/issues/449)'s population
    waits on this issue. So one was made by hand: `AD\authgen`, in `CN=Users`,
    a member of `Domain Users` only, with its password kept nowhere. A `Lab-AuthGenerator` task on
    `carbuncle` and `siren` runs §6's block every fifteen minutes. #449 folds
    the user into its population rather than deleting it.
  - **Two things the runbook did not say, both found by running it.**
    - `titan` had *Audit File Share* off, so the 5140 the section promised
      could never appear. A `Lab - Audit File Share` GPO on `OU=Servers` now
      sets it. Its `audit.csv` first went in as one fused line from a console
      paste, and the extension reported success while applying nothing.
    - Windows 11 did not give `authgen` *Log on as a batch job* when the task
      was registered with a password, so every run failed with `0x80070569`.
      The right is now granted locally on both endpoints.
    - The runbook's `\\titan\share` was also wrong: the share is `Public`.
  - **Verified, not assumed.** Both tasks read `LastTaskResult 0`. In the
    twenty minutes after the 08:12 and 08:14 runs, `leviathan` logged 4768,
    4769 and 4624 for `authgen`, and `titan` logged 5140 on `\\*\Public`
    from `10.0.30.54`. All of it was read with `qm guest exec` from `Saruman`.
  - **§10, from a Hicks laptop.** An `nmap -sT` of the six found:
    - the DCs open on the domain ports and `5985`;
    - `titan` open on `135`, `445` and `5985`;
    - `ramuh` open on `5985` only;
    - the endpoints open on `135` only;
    - `3389` and `9182` filtered everywhere.

    The runbook's old list had RDP on all six, which was wrong: it is off as
    Windows ships it. It also left out WinRM. The table in §10 replaces it.
  - **§11.**
    - The rearm count, read with `slmgr /dlv` on 2026-10-01, is **1** on all
      four servers, with 173–174 days left (around 2027-03-23).
    - `network.md` gains the DNS paragraph: no Unbound override, by decision.
    - `security.md` gains the `9182` residual.
    - The roadmap entry leaves.

- **Template 912 builds, and its first clone found a bug in
  `SetupComplete.cmd`** ([#440](https://github.com/Gerrrt/HomeLab/issues/440)).
  - **Sysprep was being killed, not failing.** Two builds of Server 2025
    died at `sysprep.ps1` with `no route to host`. The kept VM had not
    rebooted, had no network adapter, had no `Sysprep_succeeded.tag` and an
    empty `setuperr.log`. Its `setupact.log` stopped mid "Uninstalling all
    existing devices". Generalising removed the NIC, the WinRM session
    running sysprep died, and Windows killed what that session had started.
    Since #816, sysprep runs as a scheduled task with `/shutdown`, and
    `wait-for-sysprep.sh` waits on `phoenix` for the power-off. The third
    build made template 912 in 41m28s.
  - **The first clone never started its guest agent.** It reached the login
    screen. Read from its disk, Windows had logged "executing"
    `SetupComplete.cmd`, yet neither of the files the script deletes was
    gone. Its first line was a bare `winrm …`, and `winrm` is itself a batch
    file (`System32\winrm.cmd`). In `cmd`, running a batch file without
    `call` never returns, so nothing after that line ran, including starting
    `sshd` and the agent. It is `call winrm` now, proved on `cmd.exe`, and
    each step logs to `%WINDIR%\Temp\SetupComplete.log`. 912 needs
    rebuilding to carry the fix.
- **Template 901 is built twice, and the second build is usable**
  ([#440](https://github.com/Gerrrt/HomeLab/issues/440)). This follows the
  2026-10-01 entry *The lab's VM templates are written for Packer, and not
  yet built*.
  - **What blocked the first build, in order.** `Saruman` served a
    hand-made 2025 certificate naming `10.0.0.208`, its address before it
    moved, from `pveproxy-ssl.pem`. It was replaced with the node's own,
    signed by the cluster CA. `phoenix` had never been given that CA, which
    the name error had hidden. The token had no grant on `large_data`, and
    could not delete its answer disc from `local`. That went into a role of
    its own, `PhoenixIsoCleanup`, granted on `local` alone. The runbook's
    password one-liner also hung in zsh.
  - **The first build** reached the VM and then sat at GRUB's menu for its
    whole 45-minute SSH timeout. With no boot order, OVMF tried the `cidata`
    disc and the empty disk first, and GRUB came up after Packer had typed
    its boot command. Typed by hand, the install ran unattended, and the
    reboot came up on the installed disk. 25 minutes.
  - **The second build** used `boot = "order=scsi0;ide2"` from
    `packer/ubuntu.pkr.hcl` and ran unattended in 14m22s. That was
    `packer build -force` over the first, which is #440's acceptance test of
    building the same template twice.
  - **The smoke test** passed every step up to SSH on both builds, then lost
    a race with `pam_nologin`: "System is booting up". It now retries for
    three minutes, bounded by the clock. Against a clone of the second
    build: `template 901 is usable`.
  - **Not yet built:** Server 2025 (912) and Windows 11 (911). They have the
    same boot order, untested.
- **[#533](https://github.com/Gerrrt/HomeLab/issues/533): `trinity` converges
  its own stack, authored to start report-only.** The tier holding the
  household's real data was the one tier deployed by hand: a `git pull` and
  `make up STACK=sensitive` from a shell on `trinity`, and a Dependabot bump
  that merged did not land until someone typed them.
  - **The decision.** The same mechanism as `prometheus`, not a stricter one:
    `scripts/converge.sh` takes `--stack`, and for `sensitive` it converges the
    running user's `~/code/Gerrrt/HomeLab`, under
    `homelab-converge-sensitive` from `install-timers.sh`'s sensitive profile.
    The rollout is the stricter part. It installs with
    `HOMELAB_CONVERGE_APPLY=0`, as the monitoring host's did, and
    `converge-the-host.md` §On trinity has the step that lets it act.
    ADR-0021 carries a note saying a second host now pulls.
  - **SOPS.** No new key. The `sensitive` rule's recipient is already
    `trinity`'s own, so the unit only points `SOPS_AGE_KEY_FILE` at it.
  - **What checks it.** `make validate` on `trinity` now fails unless the
    converge timer is installed beside the backup. `DeployRecordMissing` is
    new: with two hosts writing `homelab-deploy.prom`, `DeployMetricsAbsent`
    could not see one of them go missing. The deploy alerts' descriptions now
    name the host and both units instead of `robo`'s checkout.
  - **Not yet true.** None of this is on `trinity` until the runbook's steps
    run there, and the issue's "lands without a shell" waits for the
    report-only line to come out.

- **[#132](https://github.com/Gerrrt/HomeLab/issues/132): `security.md`
  stops saying the sensitive tier holds no data.** Two present-tense lines
  were false. The threat table said "data, not yet", and the ADR-0023
  paragraph said none of the household recovery path was built. Immich has
  held 615 real photographs since 2026-09-28, and the off-estate copy has
  been built and rehearsed onto the drive since 2026-10-01. Both lines now
  say that, and say that there is no copy of record until a household holder
  exists. Immich's restore was rehearsed on 2026-09-28 and 2026-09-29, so
  #132's last gate is #455's holder and proof.
- **[#404](https://github.com/Gerrrt/HomeLab/issues/404): ADR-0022's decision
  is recorded, and the tracker caught up with the host.** ADR-0022's first
  trigger fired on 2026-09-28 with Immich's first photographs.
  [ADR-0075](adr/0075-re-accept-the-sso-deferral-once-the-tier-holds-real-data.md)
  answers it four days late: the deferral is re-accepted, and no identity
  provider is stood up.
  - **The TOTP floor.** The operator reported TOTP enrolled on Vaultwarden
    and Paperless-ngx on 2026-10-02, and neither enrolment had been recorded
    until now. Home Assistant's owner (2026-09-28) and Stirling-PDF's admin
    (2026-09-29) were already enrolled. That is all four services on the tier
    that can carry a factor.
  - **Triggers 2 and 3, read the same day.** The WireGuard path reaches the
    lab only, and the tier's accounts belong to the same two people.
    The only key for the off-estate copy is the technical second's, and it
    is not a login. ADR-0073's household holder is not chosen yet (#455).
  - **The tracker.** #404's body still had steps 0–8 unticked. The repo had
    recorded each of them by 2026-09-28 (#674, #686–#700), and the issue now
    says so. What keeps it open is §13 items 2, 3 and 5: the second age
    recipient, the copy of record (#455), and ADR-0023's *Independent* proof.
  - **Stale text corrected:** `hardware.md`'s "enters the Compute table when
    #404 builds it", `.sops.yaml`'s "fills the placeholder in", the stack
    README's Mealie row ("not yet deployed"), and `security.md`'s "it is
    unbuilt".

- **[#145](https://github.com/Gerrrt/HomeLab/issues/145): Memos registration
  is closed.** This corrects the 2026-09-29 entry's "Still open for Memos". The
  first account was registered at `https://memos.matrix.elysium` and is the
  admin. As that admin, *disallow user registration* was set in the instance's
  general settings. Checked on `trinity` with the stack README's command:
  `/api/v1/instance/settings/GENERAL` returned
  `"disallowUserRegistration":true`, and `"disallowPasswordAuth":false`, so
  the password login still works. Before the change, the same command returned
  `false`. Memos still holds no real notes until ADR-0023's *Durable*
  condition is met.

## 2026-10-01

- **The lab domain's configuration is written as Ansible, and the templates
  carry the way in**
  ([#448](https://github.com/Gerrrt/HomeLab/issues/448),
  [ADR-0077](adr/0077-configure-the-lab-domain-with-ansible-from-phoenix.md)).
  - **What.** `ansible/` applies `build-the-lab-domain.md` §2–§4 and §7 from
    `phoenix`: names, the DCs' static addresses, resolvers, the forest, the
    forwarder with no root hints, the clock (asserted before anything joins),
    the second DC, the joins, `windows_exporter` and the licence gauge. There
    is one tag per stage. `verify.yml` is the runbook's §9, and it asserts
    by name that each "Do not harden this domain" item is still shipped. The
    tiers, users and weaknesses are left for #449.
  - **The way in.** #448 assumed #440's Autounattend enables OpenSSH, and it
    does not: a clone had no remote access at all. `openssh.ps1` now installs
    `sshd` in both Windows templates, disabled, key-only, with `phoenix`'s
    key and a rule admitting `10.0.30.70` alone. `SetupComplete.cmd` starts
    it on each clone, which generates the clone's own host keys, and
    `packer-smoke.sh` proves it by SSHing in.
  - **Lint.** `scripts/lint.sh` runs `ansible-lint`, including the syntax
    check, from the version pinned in `ansible/requirements-lint.txt`.
    Dependabot's new pip entry for `/ansible` bumps it and `ansible-core`.
  - **Proved so far.** Only that it parses and lints: `ansible-lint` passes
    the `production` profile, and both playbooks pass `--syntax-check`.
    Nothing has run against a guest yet. Next is the runbook's one-time
    `sshd` step on the hand-built six, a run, and a second run that must
    report `changed=0`. #448 closes once the six are declared in `tofu/`, on
    `tofu destroy`, a rebuild, and `verify.yml` passing.

- **OpenTofu is written, and its state is encrypted before anything has been
  applied**
  ([#445](https://github.com/Gerrrt/HomeLab/issues/445),
  [ADR-0076](adr/0076-provision-lab-guests-with-opentofu-and-encrypt-its-state-from-the-first-apply.md)).
  - **Why OpenTofu.** A Terraform state holds every value a provider touched,
    in cleartext. OpenTofu encrypts it. `tofu/encryption.tf` uses a `pbkdf2`
    passphrase from `phoenix.env` and sets `enforced = true` on state and
    plan, so a plaintext write is refused rather than made.
  - **Why a passphrase and not age.** OpenTofu has no age key provider, and
    ADR-0043 keeps age keys off `phoenix`. The passphrase is escrowed in
    `secrets/tofu.sops.yaml` to the estate's two recipients, which `phoenix`
    can write to and not read.
  - **The guards, before the first apply.**
    - `.gitignore` ignores state, plans and `.terraform/`.
    - `check-tracked-artefacts.sh` asserts the same patterns are untracked,
      and gains the `--self-test` it never had.
    - `.gitleaks.toml` gains `tfstate-plaintext`, which matches plaintext
      state by content under any name and is silent on the encrypted wrapper.
    - `docs/security.md` records `phoenix`'s four secrets.
  - **Proved so far, in CI and locally with tofu 1.13.1.**
    `check-tofu-state-encryption.sh --self-test` copies the real
    `encryption.tf` next to a `terraform_data` canary and shows:
    - the canary is absent from the state;
    - the plan is ciphertext;
    - a wrong passphrase cannot read the state;
    - `enforced` refuses an unencrypted method at `init`.

    It also shows that without the file the canary is present and the
    gitleaks rule matches, so the grep can fail. The `.gitignore` refuses the
    state, and `git add -f` turns `check-tracked-artefacts.sh` red.

    Deleting `enforced = true`, the `state` block, or the `.gitignore` lines
    each turns that suite red, and dropping the new patterns turns the other
    one red. That was checked by hand on copies.
  - **Still open.** The first apply waits for template 901's first build
    (#440). It is the proof guest, 998. Its cloud-init password must not occur
    in the real state, the state must be refused by `git add`, and the guest
    and its pool must be destroyed. The record goes in
    `provision-lab-guests.md` §6. The six hand-built domain guests stay out of
    this tree until #448.
- **`SmartDriveUnsafeShutdownsGrowing` subtracts the host's own clean stops**
  ([#746](https://github.com/Gerrrt/HomeLab/issues/746), corrects the premise
  of [#574](https://github.com/Gerrrt/HomeLab/issues/574) and
  [ADR-0049](adr/0049-shut-down-on-the-ups-from-a-nut-server-on-the-firewall.md)).
  - **Why.** The S3520 counts a clean stop as unsafe: 522 before a clean
    *System → Shut Down* on 2026-09-29, 523 after. The rule would have paged
    after every planned reboot of `smaug`, the UPS halt included.
  - **What runs.** `scripts/mark-clean-shutdown.sh`, a TrueNAS SHUTDOWN init
    script, serves `homelab_clean_shutdowns_total{host}`. It runs on the UI's
    Shut Down and Restart and on the UPS halt, and never on a cut. The
    collector also runs as a POSTINIT script, so the drive's tick and the
    clean count move at the same boot (`build-the-nas.md` §6.4 step 7).
  - **The rule.** It takes the day's unsafe shutdowns per drive, minus the
    day's clean stops per host. A host with no clean count reads exactly as
    before. On install day, the missing day-old point counts as zero.
  - **Tests.** Nine new promtool cases: a planned reboot is quiet; a pulled
    plug fires; a reboot and a cut on one day fire once; the
    ten-minute lag is quiet in both orders; a cut on install day fires; and
    another host's clean stop does not forgive `smaug`'s, whether it is
    joined by `host` or would wrongly be by `instance` (morpheus); and a
    clean count that went backwards is clamped to zero, so a reset pages once
    with the drive's real count. Eight mutations of the rule were run against
    them.
  - **Still to do on `smaug`.** Install the two init scripts and prove one
    planned reboot. The live pulled-plug proof waits for
    `shut-down-on-the-ups.md` steps 5–7.

- **ADR-0007's umbrella closes: the domain and the SOC are built
  ([#101](https://github.com/Gerrrt/HomeLab/issues/101)).** The estate is
  not finished, because PBS is still to build. The umbrella's done-when
  was [#266](https://github.com/Gerrrt/HomeLab/issues/266) and
  [#267](https://github.com/Gerrrt/HomeLab/issues/267) closing with the six
  agents reporting in, met 2026-09-27: six Wazuh agents Active, six
  Velociraptor clients enrolled. The link after it,
  [#437](https://github.com/Gerrrt/HomeLab/issues/437) (Zeek on the bridge),
  closed today. What ADR-0007 named and is not finished already has its own
  issue: the domain's §6, §10 and §11
  ([#414](https://github.com/Gerrrt/HomeLab/issues/414)), PBS
  ([#485](https://github.com/Gerrrt/HomeLab/issues/485),
  [ADR-0053](adr/0053-run-pbs-on-saruman-with-its-datastore-on-smaug-over-nfs.md))
  and JA4 ([#776](https://github.com/Gerrrt/HomeLab/issues/776)). The
  umbrella never had a roadmap entry, so none leaves `roadmap.md`.

- **A faulted leaf under an `ONLINE` pool pages**
  ([#744](https://github.com/Gerrrt/HomeLab/issues/744)).
  - **Why.** On 2026-09-19 `ZVTBSDL3` FAULTED while `zpool status` and the
    kstat both read `erebor` as `ONLINE`, so `ZpoolNotOnline` could not see
    it. #558 closed with that box open.
  - **What runs.** `scripts/collect-zpool-state.sh` parses
    `zpool status -j --json-int`, which is OpenZFS 2.3's JSON, not the text
    tree. It writes `homelab_zpool_vdev_state{host, pool, vdev, guid, state}`
    per leaf, the read/write/checksum counters, and the pool's state.
    Leaves are keyed by GUID and named by partuuid. `boot-pool`'s kernel-name
    leaf is resolved through `/dev/disk/by-partuuid`, so a letter move cannot
    move a series. Hot spares are left out. On `smaug` it runs as a root cron
    job every five minutes, beside the SMART job (ADR-0047). It is not running
    yet: `build-the-nas.md` §6.8 is the console procedure.
  - **The rules.** `ZpoolVdevNotOnline` is critical and stands down when the
    pool itself is not ONLINE, which is `ZpoolNotOnline`'s page. That covers
    the leaf the disk runbook offlines on purpose. `ZpoolVdevErrors` warns on
    any non-zero counter until `zpool clear`. `ZpoolVdevStateStale` fires at
    ten minutes, as its own rule, because `SmartStateStale`'s two days is too
    slow for this signal. Each has a firing and a quiet promtool case, and
    each rule's mutations were killed.

- **The ISO store is checked daily, and Packer builds from it**
  ([#440](https://github.com/Gerrrt/HomeLab/issues/440),
  [ADR-0072](adr/0072-put-the-iso-store-on-smaug-over-nfs-to-saruman-alone.md)).
  - **Why daily on `Saruman`.** ADR-0072 asked for each ISO to be verified
    before a build. `phoenix` runs Packer and cannot read the store: it
    reaches `Saruman` on `8006` alone, and the Proxmox API cannot hash a
    stored file. `Saruman` mounts the store, so it does the hashing.
  - **What runs.** `scripts/collect-iso-store-state.sh`, installed by
    `install-agent-collectors.sh` wherever `/mnt/smaug-iso` exists, hashes
    every file against a list kept in the script and writes one
    `homelab_iso_state` series per file: `match`, `mismatch`, `missing` or
    `unlisted`. An unmounted share is not hashed, because its empty guard
    directory would read as every ISO missing.
  - **The rules.** `IsoChecksumMismatch` (critical), `IsoStoreUnexpected`,
    `IsoStoreNotMounted` and `IsoStoreStateStale`, each with a firing and a
    quiet promtool case. The first stale test sampled hourly and never
    fired, because the lookback is 5m, so both stale cases sample every 5m.
  - **Packer.** The Ubuntu, Windows 11, Server 2025 and VirtIO defaults name
    `smaug-iso`. `iso_storage` stays `local`, because the generated Windows
    answer disc carries the build password, and Kali stays `local` because
    `ifrit` cannot mount the store. `phoenix` gets `PVEAuditor` on
    `/storage/smaug-iso`: enough to attach an ISO, and nothing that writes.
  - **The list.** Ubuntu's hash matched its signed `SHA256SUMS`. VirtIO's
    matched Fedora's ISO, downloaded and hashed on another host, because
    Fedora publishes no ISO hash. Server 2025 evaluation is trusted from its
    download, because Microsoft publishes none for evaluation media. The
    March `windows-11.iso` matched nothing Microsoft still publishes, so
    the list carries Microsoft's own hash for 26H2 English 64-bit, and the
    ISO is to be downloaded again as `windows-11-26h2.iso`.
- **The household drive is formatted and rehearsed
  ([#455](https://github.com/Gerrrt/HomeLab/issues/455)).** This closes the
  gap the entry below names. The holder is still not chosen.
  - **The drive.** The WD Elements, serial `WD-WXD2D3684F6U`, was wiped and
    given one GPT partition, exFAT, labelled `HOUSEHOLD`, on `trinity`. It is
    mounted as the operator with `umask=077`. It does not report as removable
    media, so the carry's warning about that is expected.
  - **The deadlines.** `make install-timers PROFILE=sensitive` declared four
    job thresholds on `trinity`, `household-copy` and `household-proof` among
    them. The library set it primed, `20261001T215156Z`, is encrypted to
    `trinity`'s key and the technical second's. It is the first library set
    whose key `trinity` does not hold alone.
  - **The rehearsal.** `make household-copy DEST=/mnt/household
    ARGS=--rehearse` exported Paperless, then copied that library set and a
    Paperless set to the drive, along with the six pinned `age` binaries
    (each `sha256sum -c` OK) and `HOW-TO-OPEN.txt`. `ARGS=--verify-only`
    re-hashed both sets. Nothing was recorded.
  - **Opened, not only hashed.** The drive's own `age-v1.3.2-linux-amd64`
    decrypted the library set with `trinity`'s key, and it holds 615
    originals, the count its MANIFEST records. The Paperless set opened too:
    `manifest.json` and `metadata.json`, with no documents yet.
  - **Still not done.** The drive is marked
    `REHEARSAL-NOT-THE-HOUSEHOLD-COPY.txt`. No holder key, no copy of record,
    no proof. The holder's half has not been rehearsed on a Windows or Mac
    machine yet, which would use `--proof-recipient` and a throwaway key.
- **[#266](https://github.com/Gerrrt/HomeLab/issues/266) and
  [#267](https://github.com/Gerrrt/HomeLab/issues/267): the SOC's roadmap
  entry leaves, four days after the issues closed.** Both closed 2026-09-27,
  and this file had no entry for it, so the record is here:
  - **The build.** `odin` (VMID 160, `10.0.30.60`) was built from
    `build-the-soc-guest.md` §1–§10 that day. Wazuh's indexer, manager and
    dashboard came up healthy, with ADR-0030's four index settings applied.
    Velociraptor's metrics are scraped by the lab's Prometheus (#682). The
    bring-up fixes were #680, #681, #683 and #685.
  - **The close.** §11 ran later that day, by GPO to the Domain
    Controllers, Servers and Workstations OUs. `agent_control -l` showed six
    Wazuh agents Active. Six Velociraptor clients enrolled. The indexer went
    green once #685 zeroed the ISM config index's replica.
  - **What moved.** The milestone's "closes when Wazuh and Velociraptor
    report the six agents in" was met by this, so its line now reads "closes
    when it is empty". [#421](https://github.com/Gerrrt/HomeLab/issues/421)
    lost the last half of its gate, and `roadmap.md` and
    `build-the-playground.md` §0 say so. The SOC was the last of its
    gates to clear; `ifrit` stays the last purchase on the list.
- **[#455](https://github.com/Gerrrt/HomeLab/issues/455): the household's
  copy is built, and waits on its holder**
  ([ADR-0073](adr/0073-carry-the-household-copy-on-a-drive-the-holder-keeps.md)).
  - **The carry.** `make household-copy DEST=…` runs on `trinity`:
    - re-verifies the drive;
    - refuses a library set that some household key cannot open, by name;
    - exports Paperless-ngx and archives it into a standard set encrypted to
      the tier and the household;
    - copies both sets and hashes each copy;
    - leaves the age binaries (v1.3.2, pinned by hash) and the holder's page
      as `HOW-TO-OPEN.txt`.
  - **The deadline.** Each copy of record records `household-copy`. With no
    household key in the recipients file it refuses before the wrapper, and
    `ARGS=--rehearse` writes the same copy without recording it.
  - **The holder's proof.** Each copy of record leaves a twelve-digit code in
    `PROOF/`, encrypted to the household key only. Trinity keeps only the
    code's sha256. `make household-proof CODE=…` records `household-proof`
    when the holder reads the code back. A misheard digit fails before
    anything is recorded.
  - **The alert.** `HouseholdCopyStale` fires at ninety days for the copy and
    a year for the proof. Both are rows in the sensitive profile, and both
    are excluded from `ScheduledJobStale`. Until there is a holder,
    `ScheduledJobNeverRan` reports them, which is the honest state.
  - **Shared, not copied.** `backup-offsite.sh`'s medium refusals and its
    copy, hash and retention moved to `scripts/medium.sh`, which both scripts
    source. The offsite self-test passed its 50 fixtures unedited after the
    move.
  - **Proved end to end with real age**, in a scratch tree with keys made for
    the purpose. The drive's own `age-v1.3.2-linux-amd64` followed the
    holder's page exactly:
    - `PROOF` opened with the household key, and with neither the technical
      second's nor `trinity`'s;
    - the documents and a photograph came back byte-identical;
    - the technical second opened the library as the fallback;
    - the code proved, and a wrong one did not.

    The exporter's layout was read off the running 3.2.1: `manifest.json`
    and `metadata.json`, written as the operator into `export/`.
  - **Not yet done.** The WD Elements has not been formatted or rehearsed on.
    That needs `sudo` and the drive at `trinity`
    ([`carry-the-household-copy.md`](https://github.com/Gerrrt/HomeLab/blob/19f6d4c89a70d7b9ed64f35173fc0265b34e7f14/docs/runbooks/carry-the-household-copy.md)
    §1–2). A holder, and their proof, are still #455's.

- **The lab's VM templates are written for Packer, and not yet built**
  ([#440](https://github.com/Gerrrt/HomeLab/issues/440),
  [ADR-0074](adr/0074-build-the-lab-templates-with-packer-from-phoenix.md)).
  - **What.** A new top-level `packer/` holds four sources. Three are for
    `Saruman`: Ubuntu 26.04 (901), Windows 11 Pro (911) and Server 2025
    evaluation (912). The fourth, Kali (902), is for `ifrit`, which has not been
    bought, and is [#790](https://github.com/Gerrrt/HomeLab/issues/790). `scripts/packer-smoke.sh` clones a template, waits for the guest
    agent's address, checks the name, and destroys the clone, through the API
    alone. The runbook is
    [`build-the-lab-templates.md`](runbooks/build-the-lab-templates.md).
  - **How it changes.** Each Windows build ends in `sysprep /generalize`, so
    every clone gets its own machine SID. The issue proposed rebuilding and
    renaming the template, which would not have done that. Templates are
    rebuilt in place with `packer build -force`, so guests are full clones
    only. The token and the build password stay in `phoenix.env`. That
    settles the encrypted-in-repo question ADR-0043 left open: there isn't
    one, because `phoenix` has no age key.
  - **Proved so far.** `scripts/lint.sh` now runs `packer fmt -check` and
    `packer validate -syntax-only` from a pinned `hashicorp/packer:1.16.1`.
    A full `packer validate` with the pinned plugin, v1.2.4, also passed on a
    workstation. The rendered Autounattend and OOBE files parse as XML and the
    autoinstall seed parses as YAML. Nothing has been built on `Saruman` yet.
  - **Still open, so #440 stays open.** Its acceptance is a build on
    `phoenix`, a clone that comes up, and a second build that is just as
    usable. That is the runbook's §6–§8, and the `PhoenixBuilder` privileges
    it turns up go in its §2.
- **[#455](https://github.com/Gerrrt/HomeLab/issues/455): whose key opens the
  household's copy is decided, and the drive is here**
  ([ADR-0073](adr/0073-carry-the-household-copy-on-a-drive-the-holder-keeps.md)).
  - **The drive.** The WD Elements arrived on 2026-09-29. It cost $236.70,
    against the ~$150 the issue estimated. Both are in `hardware.md`, which
    closes that entry's one gap.
  - **The key.** The copy is encrypted to the household holder's key, with
    ADR-0024's technical second as a fallback. If they turn out to be one
    person, it is one recipient. The technical second's key alone is rejected,
    because then the household could recover only through a technician.
  - **Where the keys live.** In `stacks/sensitive/household.recipients`, with
    a role per key, and not in the sensitive sops rule. That rule would also
    open the tier's passwords. `scripts/household-recipients.sh` reads the
    file. It refuses a malformed line, a wrong Bech32 checksum, and a file with
    no fallback key. One person in both roles is written once as
    `household-and-technical-second`. `check_sops_rules.py` now fails if a
    household key appears in any rule, or if a fallback key there is not the
    catch-all's.
  - **What changes on `trinity`.** `backup-library.sh` encrypts each Immich
    set to the sensitive rule's recipients plus that file's. Today that adds
    the technical second, so the first set made after this reaches `trinity`
    is the first that `trinity`'s key does not hold alone. `oracle`'s copies
    open with the same keys.
  - **What is still open.** The holder is not chosen. The drive is exFAT with
    age archives because nobody knows what device that person uses. The proof
    from their device, without the operator, is condition two and still
    #455's. The carry to the drive and its deadline alert are the next change.
    ADR-0064 stays the stand-in until that proof is run.
- **The ISO store is built, and `Saruman` mounts it**
  ([#446](https://github.com/Gerrrt/HomeLab/issues/446),
  [ADR-0072](adr/0072-put-the-iso-store-on-smaug-over-nfs-to-saruman-alone.md)).
  It follows the earlier entry below, *The ISO store is decided*, which had
  only the dataset.
  - **On `smaug`.** `pippin` (uid `3003`, gid `3002`) owns
    `/mnt/erebor/iso`. The NFS share admits `10.0.30.110` alone and maps
    root to `pippin`. Record size reads `1M`.
  - **The pass.** `Allow NFS from Saruman to smaug`,
    `10.0.30.110 → 10.0.40.30:2049`, printed directly above `igc0.30`'s
    *Block access to CasaBonita* in `pfctl -sr -vv` on `morpheus`. That
    block is now named in `network.md`'s ImaginationLAN notes, as
    `build-the-backup-guest.md` §4 asked.
  - **On `Saruman`.** An `fstab` mount at `/mnt/smaug-iso` shows `500G`,
    which is the quota. The `dir` storage `smaug-iso` is active. A web-UI
    upload of `virtio-win-0.1.302.iso` landed owned by `3003:3002`, not
    root, in about 330 MiB on disk under lz4.
  - **The scope.** `alexander` and the monitoring host are both refused on
    `2049`, and the `igc0.40` tripwire reads **0 packets** after 260,980 evaluations.
  - **Found on the way.** An `alloy` upgrade on `Saruman` had been left
    half-configured, and the step's `apt install` finished it. dpkg asked
    about `/etc/default/alloy`. Keeping the installed file (`N`) was right,
    because it is `scripts/deploy-agent.sh`'s and holds the push endpoints.
    Alloy was `active` afterwards.
- **A PR whose close keywords sit in prose now fails
  ([#672](https://github.com/Gerrrt/HomeLab/issues/672)).**
  - **The gap.** GitHub closes an issue for a close keyword anywhere in a PR
    body or a commit that lands on main. Eight issues were closed by prose
    that said they stayed open, and three sat closed with the work undone
    until the 2026-09-26 pass. A ninth, #776, was named by #780 on 2026-09-30
    as "Refs" and as closing in the same body. Checking
    `closingIssuesReferences` by hand had not been enough.
  - **Now.** `scripts/check_close_keywords.py` runs on every PR from its own
    workflow, `close-keywords.yml`, which re-runs when the body is edited. It
    reads the title, body, commits and `closingIssuesReferences` over GraphQL
    and fails when a close keyword is not the first word of its sentence,
    when its sentence says not, nothing or stays open, or when an issue the
    merge will close is also named with `Refs`. The issues the merge will
    close go to the job summary either way. An intended close is written
    `Closes #N.` as a sentence of its own.
  - **Proved against the record.** Run read-only on the PRs that did it: #319,
    #252, #382, #521, #545, #652, #664, #758 and #780 all fail; #781 and #743
    pass and list what they closed. Each phrase is also a fixture in the
    script's `--self-test`.
  - **Drafts.** `--text FILE` (or `-` for stdin) lints a PR body or commit
    message before it is pushed.

- **`stacks/scratch` authored, a disposable copy of the SOC stack**
  ([#438](https://github.com/Gerrrt/HomeLab/issues/438),
  [ADR-0071](adr/0071-run-disposable-investigations-on-a-guest-that-is-destroyed.md)).
  It is for detonations and one-off questions, so that their noise never spends
  `odin`'s shard budget or enters its record.
  - **Where it runs.** On `diabolos` (`10.0.30.61`, VMID 161), a guest built per
    investigation and destroyed with `qm destroy --purge`
    ([`run-a-scratch-investigation.md`](runbooks/run-a-scratch-investigation.md)).
    The stack is authored and CI-validated ahead of the guest, as `stacks/soc`
    and `stacks/sensor` were.
  - **What it runs.** soc's four services on soc's digests, with soc's
    configuration mounted rather than copied.
  - **What it leaves out.** No ISM policy, Alloy, scrape or backup.
  - **Lifecycle.** `scripts/collect-guest-state.sh` now also reads each guest's
    `qm config` and reports `homelab_guest_disposable`, from the Proxmox tag,
    and `homelab_guest_created_timestamp_seconds`, from `meta: ctime`.
    - A new estate rule, `DisposableGuestOutlived`, fires when a guest tagged
      `disposable` is more than a fortnight old, running or stopped.
    - `HypervisorGuestStopped` no longer fires for such a guest.
    - `GuestConfigUnreadable` fires when a guest's config has been unreadable
      for an hour, from a per-guest `homelab_guest_config_readable`. Without it,
      a failed read would silently blind the age rule.
    - Run read-only on `Saruman` the same day, the collector reported all ten
      guests with a creation time and none disposable, in 14.5 s.
  - **Secrets.** The guest gets its own `.sops.yaml` rule above the catch-all,
    with a placeholder that stays in git. Its encrypted secrets file is
    gitignored and never committed.
- **Convergence reported "converged" over rules it had never deployed.**
  - **The finding.** After #781 merged, the deployment checkout on
    `prometheus` was already at the merge, but Prometheus was serving the
    pre-merge rules: none of #781's four `Guest*` rules were loaded. The timer's
    last run predated the merge, so the checkout had been moved some other way,
    most likely a `git pull` by hand. `make converge` then found HEAD equal to
    `main`, printed `converged`, recorded `behind=0`, and ran no `make up`. It
    would have done the same every hour.
  - **Why nothing fired.** Every deploy alert reads HEAD, and HEAD was right.
    Found by reading the Rules page. Fixed by hand with `make reload`.
  - **A second case, same cause.** A `make up` that failed after a
    fast-forward left HEAD at `main`, so the next hourly run reported
    `converged` and never retried it.
  - **Now.** `make up` ends by recording the revision it applied
    (`scripts/record-applied.sh`). `converge.sh` deploys any checkout whose
    HEAD differs from that record, so a hand pull or a failed deploy clears on
    the next run. `homelab_deploy_unapplied` and `DeployUnapplied` (two hours,
    warning) cover the cases it cannot fix: report-only mode, and `make up`
    failing every time. The first run after this ships has no record and
    redeploys once.
- **The ISO store is decided, and its dataset exists**
  ([#446](https://github.com/Gerrrt/HomeLab/issues/446),
  [ADR-0072](adr/0072-put-the-iso-store-on-smaug-over-nfs-to-saruman-alone.md)).
  `erebor/iso` was created through the TrueNAS API: lz4, atime off, a 500 GiB
  quota, POSIX ACLs, and no snapshot task, because ISOs are replaceable. It
  will be exported over NFSv4 to `10.0.30.110` alone, with root mapped to
  `pippin`, through `Allow NFS from Saruman to smaug` on `2049`. None of
  that exists yet: the user, the share, the pass and `Saruman`'s mount are
  not done.
  [`build-the-nas.md`](runbooks/build-the-nas.md) §5b is the procedure. The
  NFS service on `smaug` was not running on this date, and neither was
  `golem`'s share. Proxmox's NFS storage type checks the portmapper on `111`
  before it probes `2049`, so `Saruman` mounts the share from `fstab` and
  adds it as a `dir` storage instead.

- **JA4+ is vendored into `stacks/sensor`, and not yet deployed**
  ([#776](https://github.com/Gerrrt/HomeLab/issues/776),
  [ADR-0069](adr/0069-vendor-the-ja4-scripts-into-the-sensor-stack-rather-than-build-an-image.md)).
  - **What.** FoxIO's `ja4-zeek-scripts` at
    `8bf9feca52790ae8c926c6a8d79a3547ac19541a`, in `stacks/sensor/zeek/ja4/`.
    Its btest suite and traces are left out. `LICENSE`, `LICENSE-JA4` and a
    NOTICE of our own say what covers what. The directory is mounted read-only
    and `@load`ed from `local.zeek`. No image is built.
  - **How it changes.** `scripts/vendor-ja4.sh <sha>` replaces the tree at a
    full SHA, keeping NOTICE and rewriting VENDORED. `--check` re-fetches that
    commit and diffs byte for byte. It passed.
  - **One EditorConfig exclusion.** Upstream has trailing spaces and missing
    final newlines in 15 files, and editing them would make every re-vendor's
    diff partly ours. With the exclusion, `editorconfig-checker` v4.0.2 (the
    pinned version) passes the tree. Without it, the same files fail with 80
    errors.
  - **Proved on `fenrir`, offline.** On the pinned `zeek/zeek:9.0.0`,
    `zeek -a` parsed `local.zeek` with the package loaded. A replay of a TLS
    session captured from Saruman to Cloudflare wrote `ja4`
    `t13d3013h1_1d37bd780c83_8537cf56674e` and `ja4s` to `ssl.log`, and
    `ja4t`, `ja4ts`, `ja4l` and `ja4ls` to `conn.log`.
  - **Not yet live, so #776 stays open.** Its done-criteria are a JA4 from a
    guest's outbound TLS on `fenrir` and a Loki query returning it. This
    change is only an offline replay, so it refers to #776 rather than closing
    it. The stack deploys from `main`. Until then, the sensor keeps building
    the "before" half of ADR-0069's measurement on the corrected baseline:
    0.0% `percent_lost` since the GRO fix (#782), not the 8.1% first recorded.
    After deployment, the "after" half is `capture_loss.log` and `stats.log`
    for a week.
- **`fenrir`'s 8% capture loss was GRO reordering, not loss, and is fixed**
  ([#437](https://github.com/Gerrrt/HomeLab/issues/437) follow-up;
  [ADR-0069](adr/0069-vendor-the-ja4-scripts-into-the-sensor-stack-rather-than-build-an-image.md)
  recorded it as a baseline).
  - **Where the gaps were.** About 17 of 17.5 MB of `missed_bytes` were on
    flows to Saruman itself: Hicks to `:8006`, and the replies to Saruman's own
    outbound HTTPS. Every gap was in data travelling toward Saruman. Guest
    flows had none: 3 gapped connections in 1,185 inbound to guests.
  - **Nothing was dropped.**
    - The mirred actions showed 0 dropped.
    - `tap190i1` sent 576,935 packets and `ens19` received 577,007, with no
      drops on either side.
    - Zeek's `pkts_dropped` was 0.
    - A capture on `tap190i1` during a 10 MB download to Saruman found every
      segment present and in order. The same flow in Zeek had 69,504 bytes
      missed.
  - **The cause.** GRO on `ens19`, in the guest. It holds a flow's data to
    merge it but passes the opposite direction straight through. Saruman ACKs
    within microseconds, so its ACKs overtook the held data. Guests ACK through
    a VM, too slowly to overtake, which is why only host-bound flows gapped.
  - **The proof.** Measured on the same 10 MB download from the same server:
    - Saruman with GRO on: 50,680 and 69,504 bytes missed, histories with `g`.
    - `alexander` with GRO on: 0.
    - Saruman with `ethtool -K ens19 gro off rx-gro-hw off`: 0, history
      `ShADadtttFf`.
    - After two reboots of `fenrir`: still 0.
  - **Kept by `capture-offloads.service` on `fenrir`.** Its first version was
    wanted by the `ens19` device and did not run on reboot. Ubuntu 26.04's
    dracut initramfs brings `ens19` up before switch-root, so the device unit
    is already active and its `Wants=` is never pulled in. It hangs off
    `multi-user.target` now. The runbook's §3 carries the unit.
  - **Also seen.** In that initramfs window, dracut's catch-all
    `zzzz-dracut-default.network` gives `ens19` an IPv6 link-local address for
    about five seconds until netplan's config takes over. That accounts for the
    nine packets `ens19` had sent despite being set never to speak. They reach
    nothing, because `vmbr1` has no other port and no address.

- **A lab guest's disk now pages ([#778](https://github.com/Gerrrt/HomeLab/issues/778)).**
  This follows on from "odin's root disk was at 98%" below.
  - **The gap.** The lab rules that entry added show in the lab's Grafana and
    page nobody (ADR-0020), so a filling SOC disk was still noticed only by
    someone already looking.
  - **The decision.**
    [ADR-0070](adr/0070-let-guest-disk-capacity-cross-read-through-the-hypervisor.md)
    lets a guest's filesystem capacity cross. `Saruman` reads it through each
    guest's agent with `qm guest cmd <vmid> get-fsinfo`, so no network path is
    added. It amends ADR-0028's table and narrows ADR-0007, with a note on
    each. The agent's answer is treated as hostile input.
  - **Now.**
    - `scripts/collect-guest-disk-state.sh` runs every ten minutes on
      `Saruman`.
    - The estate's `GuestDiskCritical` (below 10% free) and
      `GuestDiskWillFillIn24h` are both critical, so they reach a phone.
    - `GuestAgentSilent` and `GuestDiskStateStale` warn when the reading
      itself stops.
    - The promtool tests use odin's numbers from that morning: 622 MB free of
      30 GB.
  - **Installed on `Saruman` and run once, before the rules deployed.** That run
    read all ten running VMs, and nine agents answered. `phoenix` has no agent,
    so it stays quiet. The run also caught a defect: each Windows guest's two
    ISO drives (`CDFS` and `UDF`) report 0% free, and the collector would have
    turned them into twelve critical pages. The fstype filter now skips both,
    case-insensitively, and the self-test carries `bahamut`'s real answer.
    Install with `make install-agent-collectors AGENT=root@10.0.30.110
    ARGS='--only guest-disk-state'`, because the Mac cannot resolve `Saruman`.
- **The lab domain's six guests are documented as built.** `docs/architecture.md`
  still called `bahamut`, `leviathan`, `titan` and `ramuh` **not built yet**,
  and `carbuncle` and `siren` **built, not joined**. In fact the domain was
  built by hand on 2026-09-24 and 2026-09-25
  ([#414](https://github.com/Gerrrt/HomeLab/issues/414)), and the lab
  Prometheus has scraped all six since 2026-09-26.
  - **Read from each guest on 2026-10-01**, by `qm guest exec` from `Saruman`.
    All six report `PartOfDomain` true for `ad.matrix.elysium`:
    - `bahamut` is the primary domain controller (role 5);
    - `leviathan` is the backup domain controller (role 4);
    - `titan` and `ramuh` are member servers (role 3), on Windows Server 2025
      Standard Evaluation;
    - `carbuncle` and `siren` are member workstations (role 1), on Windows 11
      Pro.

    `carbuncle` had already authenticated to `titan` as `CARBUNCLE$` over
    Kerberos in #437's check the night before.
  - **Changed.** The six architecture rows lose their markers and say when they
    were built. The four servers get rows in `docs/network.md`'s VLAN 30 table,
    and its note on the endpoints says they are joined. #414 itself stays open
    for its §6, §10 and §11.
  - Copilot's review of #774 surfaced it. It read the stale rows as "six still
    planned".

- **odin's root disk was at 98%, and nothing would have said so.**
  - **The finding.** Found by the login banner, read as 92.8% by `df`'s other
    formula. It was 28 GB used of a 30 GB OS disk, with 622 MB free. The data
    disk at `/srv/soc-data` was mounted and 13% used, so the stores the design
    puts there were where they belonged.
  - **What filled it: superseded Docker images.** 15.75 GB, of which
    7.787 GB were five images no container used: the previous digests of the
    indexer, manager, dashboard, Alloy and the certs generator. Wazuh's own
    on-disk alerts were 31 MB, not the cause.
  - **Fixed by hand.** `docker image prune -a -f` brought `/` to 72%, with
    7.9 GB free.
  - **Why it was invisible.** The monitoring host has pruned weekly since
    2026-09-29. No agent host did. And odin's disk was watched by nothing: the
    estate cannot see a lab guest (ADR-0007), and the lab Prometheus had no
    disk rule.
  - **Now.** `prune-images` is a row in `install-agent-collectors.sh`, a
    weekly timer on every Docker agent host. The lab has the estate's
    `HostDiskWillFillIn24h` and `HostDiskCritical`, tested, which show in the
    lab's Grafana and page nobody (ADR-0020).

- **`check_mounted_config.py` could not fail, and Alertmanager had been running
  a stale config for two days.**
  - **The cause.** The check read each container's copy of a single-file mount
    with `docker cp`. For a bind mount, `docker cp` re-resolves the mount's
    source path on the host, so it reads the file git just wrote, not the
    inode the container is pinned to. Measured on a scratch container after a
    rename: `docker exec cat` said `old`, `docker cp` said `new`. Every
    comparison was the new file against itself.
  - **How it showed up.** On 2026-09-30 it reported `blackbox.yaml` as
    matching while the blackbox exporter ran without the module #182 had just
    added.
  - **The fix.** The check now reads through the container's own mount
    namespace: `/proc/1/root/<path>`, from a helper that shares its PID
    namespace, with `SYS_PTRACE` and `DAC_READ_SEARCH`. A `--self-test`
    reproduces the rename. It passes with the new reader, and fails three of
    its five cases with the old one.
  - **What it found at once.** Alertmanager had been running the config from
    before #716, #719 and #761 since it was last recreated on 2026-09-28. The
    one functional difference was #761's inhibit (`TlsAcmeRenewalStalled`
    over `TlsAcmeRenewalLate`), so a stalled ACME renewal would have paged
    twice. Recreated, and verified with the new reader.
  - **The other hosts.** trinity's sensitive stack has 12 single-file mounts,
    and all 12 match. `oracle`'s wiki has none. The lab and SOC hosts were not
    reachable from here and are unchecked.

## 2026-09-30

- **Zeek on `fenrir` is built, and the gauge is proved by a reboot**
  ([#437](https://github.com/Gerrrt/HomeLab/issues/437), closed;
  [ADR-0068](adr/0068-mirror-the-lab-bridge-to-zeek-with-tc-not-open-vswitch.md),
  [`build-the-sensor-guest.md`](runbooks/build-the-sensor-guest.md)). Times
  are Pacific.
  - **§3 and §4, the guest.** Ubuntu 26.04.1 went on the 32 GB disk, and the
    64 GB data disk is mounted at `/srv/sensor-data` with an immutable empty
    mountpoint underneath.
    - The installer had set the capture NIC `ens19` to accept router
      advertisements, and it had an `fe80::` address. `60-capture.yaml` takes
      both away. A reboot proved the mount and the NIC.
    - The SSH that answered during the install was the installer's, with its
      own host key. Before trusting the installed system's key, `Saruman`
      confirmed that `10.0.30.90` is `fenrir`'s MAC, learned on `tap190i0`.
    - Docker comes from Docker's repository, its key checked against the
      published fingerprint. `local.zeek` parsed on the pinned `zeek/zeek:9.0.0`
      image (`zeek -a`), the first time it had been parsed at all.
    - `stacks/sensor` came up. The lab's Loki on `alexander` has 20 Zeek log
      types from it.
  - **§5, the mirror.** The mirror job's first run applied all 11 targets:
    `eno1`, nine guest taps and `vmbr0`'s own egress. The gauge read 1, with 11
    of 11 ports mirrored and 3,116 packets.
    - The installer was run from the checkout on `Saruman`, so it SSHed to
      `root@10.0.30.110` from `10.0.30.110`. That fired the critical
      `SshLoginFromUnexpectedSubnet` (18:32 login, resolved by 18:45). It was
      not a breach. The runbook now says to run the installer from Hicks.
  - **§6, the checks.**
    - **East-west traffic.** `net view \\titan` from `carbuncle` showed up as
      a Kerberos TGS from `carbuncle` to `leviathan` for `cifs/titan`, the AP
      exchange at `titan`, an `IPC$` mapping, and `srvsvc` `NetrShareEnum`.
      None of that crosses a router.
    - **TLS.** Server names were logged.
    - **Loki.** `| json` queries return fields.
    - **VLAN 99.** `fenrir`'s Alloy points only at `alexander`.
    - **The stop test took two tries.** The first was invalid: `fenrir` was
      started again at 18:45:00, 38 seconds before the gauge's first run after
      the stop, so it never read 0. The alert reported then was the SSH one
      above. The second worked:
      - stopped at 18:49:38;
      - the mirror job removed all 11 filters 19 seconds later;
      - the gauge read 0 from 18:50:18;
      - `ZeekMirrorInactive` fired at about 19:02;
      - started at 19:07:12, filters back at 19:08:17, gauge 1 at 19:10:06,
        and the alert resolved.
  - **§7, the reboot proof.** `homelab-zeek-mirror.timer` was disabled at
    19:11:31 and `Saruman` rebooted. It was up at 19:15:46.
    - The gauge read 0 on all eleven runs from 19:20 to 20:05. The guests were
      up, `fenrir`'s tap was up, 0 of 9 ports were mirrored, and the packet
      count stayed flat at 2.
    - `ZeekMirrorInactive` fired, confirmed on the estate's side.
    - The timer was re-enabled at 20:10:26. Its first run covered the 9 ports
      present. The next, at 20:11:27, added `carbuncle`'s and `siren`'s, which
      had just been started. The gauge read 1 at 20:11:31 (11 of 11, 21,461
      packets).
    - The issue's test was that a unit that silently stopped must not leave a
      healthy-looking metric behind. It did not.
  - **Cleaned up.** The temporary passwordless `sudo` for `atreus` on `fenrir`
    is removed. `carbuncle` and `siren` are `onboot=0` by design, so they came
    back only when started by hand.
  - **Still open:** JA4 fingerprints, which need a derived Zeek image.

- **`vmbr1` exists on `Saruman`**, the first host step of #437's build
  ([`build-the-sensor-guest.md`](runbooks/build-the-sensor-guest.md) §1).
  - **Applied with `ifup vmbr1`, not `ifreload -a`,** so `vmbr0` was never
    re-applied. `ifquery --check -a` passed before and after. `vmbr0` kept
    `10.0.30.110/24` and all nine guest taps, and Proxmox lists `vmbr1` as a
    bridge with no ports.
  - **It got an IPv6 link-local address on creation.** That would have made
    the hypervisor reachable from the capture network. `ipv6-addrgen off` was
    added to the stanza and removed the address the same minute. The runbook
    now includes that option.
  - **ifupdown2 crashed under the session's `PATH`**, with
    `No module named 'systemd'`, because mise's Python came first. Run with
    the system `PATH`, it worked. The runbook now says to use it.
  - The original file is kept on the host as
    `/etc/network/interfaces.bak-437-20260930`.

- **`fenrir` is created on `Saruman`**, VMID 190, stopped and not yet
  installed ([`build-the-sensor-guest.md`](runbooks/build-the-sensor-guest.md)
  §2, as written). `net0` is on `vmbr0` and `net1` on `vmbr1`, both
  `firewall=0`. The disks are 32 and 64 GiB on `large_data`, and `onboot` is 1.
  The ISO is `ubuntu-26.04.1-live-server-amd64.iso`, the one on the host,
  which is what the other Linux guests run. The runbook named 24.04, and now
  names 26.04.1.

- **The offline medium carries the wiki's database too**
  ([#251](https://github.com/Gerrrt/HomeLab/issues/251),
  [ADR-0065](adr/0065-pull-the-wikis-database-to-prometheus-as-a-dump.md)).
  `backup-offsite.sh` gains a fourth kind: the newest `backups/wiki/` set
  travels into `backups/wiki/` on the medium. It is held to the same
  recipients check as the NAS set, so a set one key cannot open is not
  copied. A visit without a wiki set records no proof, the way a missing
  NAS set already did. It leaves the house on the medium's next visit.

- **#437's mirror is `tc`, not Open vSwitch, and the repository half is
  authored** ([#437](https://github.com/Gerrrt/HomeLab/issues/437), still open;
  [ADR-0068](adr/0068-mirror-the-lab-bridge-to-zeek-with-tc-not-open-vswitch.md)).
  - **The issue's premise was wrong.** It said port mirroring needs Open
    vSwitch. Read on `Saruman`: `vmbr0` is a Linux bridge on `eno1` with nine
    guest taps, `tc` is installed, and OVS is not. A `clsact` qdisc with a
    `matchall` `mirred` filter on each port's ingress mirrors every frame once.
    `vmbr0` is not converted, and the management plane never moves.
  - **Proved in a network namespace on `Saruman`, not on the bridge.** The
    ensurer applied three ports, and was idempotent on the second run. The
    collector read `active=1` with packets moving and `active=0` when the
    counter was flat. Recreating the capture tap left every filter as
    `Egress Mirror to device *`: `mirrored=0/3`, with no error anywhere. The
    next ensurer run repaired all three, and removing the tap removed all
    three filters. That failure is why the ensurer runs every minute and
    matches the tap by name.
  - **Authored:**
    - `scripts/zeek-mirror.sh` and `scripts/collect-zeek-mirror-state.sh`, with
      `--self-test` fixtures;
    - their units under `systemd/agent/`, and two rows in
      `install-agent-collectors.sh`;
    - `ZeekMirrorInactive` and `ZeekMirrorStateStale`, with promtool tests;
    - `stacks/sensor` (Zeek 9.0.0 and Alloy, logs to `alexander`, no secrets);
    - [`build-the-sensor-guest.md`](runbooks/build-the-sensor-guest.md).
  - **Not built.** `fenrir` does not exist yet, and nothing was applied to
    `vmbr0`. Run from the checkout on `Saruman`, the collector's `--print`
    reports that VM 190 does not exist and publishes nothing. That is
    deliberate: a sensor never built is not a sensor that is down, and
    installing the collector early must not page. #437 closes on the
    runbook's §7 reboot proof, not on this.
  - **JA3/JA4 are not in the stock Zeek image.** Fingerprints need a zkg
    package baked into a derived image, which is a follow-up rather than part
    of this change.

- **The ingest ports want a token**
  ([#182](https://github.com/Gerrrt/HomeLab/issues/182),
  [ADR-0067](adr/0067-authenticate-the-ingest-ports-with-a-token-per-client.md)).
  Authored, not yet deployed.
  - **The proxy.** Prometheus and Loki move to `127.0.0.1`. A Caddy service
    holds `10.0.99.20:9090` and `:3100` in their place. It serves a push to
    one bearer token per agent (`oracle`, `trinity`, `Saruman`) and a query to
    one reader token (Homepage, Home Assistant, the deploy script). It serves
    the admin, lifecycle and delete APIs to nobody.
  - **Measured on the pinned image** with stand-in upstreams, across 26
    requests. Agent tokens pushed and could not read. The reader read and
    could not push. No token, a wrong token, a `Bearer` with no token and a
    lowercase `bearer` were all refused. So were admin, `/-/quit`,
    `/-/reload`, the UI, Loki's delete and the compactor, for every token.
    The access log wrote the header as `REDACTED`.
  - **Two findings from that boot.** First, `cap_drop: [ALL]` alone makes the
    kernel refuse to exec Caddy, which carries `cap_net_bind_service` as a
    file capability, so `NET_BIND_SERVICE` stays in the bounding set. Second,
    Alloy with `INGEST_TOKEN` unset sends no Authorization header at all.
    That was read off a listener, and it is why the in-stack, lab and SOC
    agents needed no change.
  - **Proof the control is on.** `IngestAuthNotEnforced` pages if the
    published address answers a token-less query, or Loki's delete, with
    anything but the proxy's 401.
  - **Proof data is arriving.** `deploy-agent.sh` now requires samples and a
    log line newer than the deploy, and exits non-zero without them, since a
    refused agent stays listed for minutes and looks healthy from its side.

- **The sensitive tier's expiry rules are a pair, in hours**
  ([#426](https://github.com/Gerrrt/HomeLab/issues/426)). #718 had already
  shipped the tier-CA blackbox module, kept `renewal: acme` targets out of the
  30- and 7-day rules and added `TlsAcmeRenewalStalled` (critical, under 36h).
  What the issue still asked for was the warning half and its inhibit.
  `TlsAcmeRenewalLate` warns under 48h, about eight hours after Caddy should
  have renewed at ~56h. Alertmanager inhibits it under the critical rule by
  `name`, the same shape as the days pair, so a stalled renewal pages once.

- **Hicks' pass to `oracle` is narrowed to `80/tcp`**
  ([#251](https://github.com/Gerrrt/HomeLab/issues/251)). It admitted 443
  too, to a port the old wiki container published and nothing answered on;
  `stacks/wiki` publishes 80 alone. Changed in pfSense's UI and exported
  with `make backup-firewall` the same day. The empty anonymous volume the
  old container left is removed, after a set taken from `wiki-db` passed
  `--prove`.

- **The wiki is cut over to `stacks/wiki`**
  ([#251](https://github.com/Gerrrt/HomeLab/issues/251)). A first set was
  taken from the old container and proven by a restore (pages=108 users=4).
  The secret went to `0400`, and the hand-run `wiki` and `db` were replaced
  by the compose stack, which adopted `pgdata`: about a minute of downtime.
  The update companion, the dead node-exporter and `wikinet` are gone. The
  timer's primed run before the cutover was refused, correctly, but it left
  an empty `backups/wiki/` that failed `verify-backups`;
  [#757](https://github.com/Gerrrt/HomeLab/pull/757) takes the lock after
  the preflight so a refused run leaves nothing. The record is in
  `stacks/wiki/README.md`.

- **SMART series are keyed on the port a drive is cabled to, not its letter**
  ([#745](https://github.com/Gerrrt/HomeLab/issues/745),
  [ADR-0066](adr/0066-key-smart-series-on-the-port-not-the-letter.md)).
  - **The collector adds `slot`** to every per-device series. It is the
    drive's `/dev/disk/by-path` name, and the device label where there is
    none.
  - **The baseline is keyed on it.** `smaug`'s row is
    `pci-0000:00:17.0-ata-6`, the S3520's port. `SmartDriveBadSectors` joins
    `on(host, slot)`, and a series from an older collector uses its `device`
    as the slot, so `oracle`'s row still names `/dev/sda`.
  - **A second bug went with it.** `SmartDriveBadSectorsGrowing` matched a
    series to itself a week back by letter, so a drive with 4 sectors landing
    on a letter that had held 0 would have read as growth. It had not fired
    yet.

- **Navidrome is deployed on `smaug`**
  ([#141](https://github.com/Gerrrt/HomeLab/issues/141), closing;
  [`build-the-nas.md`](runbooks/build-the-nas.md) §6.6).
  - **It had run since 2026-09-23.** Its admin, `gerrrt`, was made from the
    web form that evening. The `pending` row pulled `navidrome-data` into
    every NAS set from `20260926T034052Z` on. The Done block records it and
    names the cause: a bare `up -d` starts every service whose directories
    exist.
  - **The 4533 pass is proven from Hicks**, eight days after it was made.
    `/ping` answered a workstation, and a Subsonic app on a phone played a
    track: a generated test tone, because the library holds no music yet.
    The monitoring host is still refused.
  - **One admin.** A second one made from the shell was deleted.
    `POST /auth/createAdmin` with no body answers 422, not 403, so
    `navidrome user list` is the check.
  - **Backed up and required.** The set `20260930T131627Z` holds all three
    media archives and verified on `atropos`. `navidrome-data` is now
    `required` in `backup-nas.sh`.
  - **The `igc0.40` tripwire still reads zero.**
- **`SmartDriveBadSectors` fired for `smaug` on the boot SSD's recorded
  four**, the letter-drift [#745](https://github.com/Gerrrt/HomeLab/issues/745)
  describes. The TrueNAS middleware placed the S3520 on `sdb` and the Exos
  on `sda` and `sdc`, with `erebor` ONLINE and no errors. Rerunning the
  collector by hand wrote `sdb` 4 and both Exos 0. On the monitoring host,
  `make smart-state` rendered the baseline as `/dev/sdb` 4. That matches
  the live count, so the rule does not fire. The alert's `device` label was
  not captured, so which side held the stale letter is probable rather than
  proven.
- **The wiki is in the repository, and its database has a backup**
  ([#251](https://github.com/Gerrrt/HomeLab/issues/251),
  [ADR-0065](adr/0065-pull-the-wikis-database-to-prometheus-as-a-dump.md)).
  Reading `oracle` first changed the size of the problem:
  - The anonymous volume ADR-0015 named was **empty**. `/wiki/data/content`
    has held nothing since the image was built.
  - Everything the wiki knows beyond its pages is in an 18 MB Postgres:
    108 pages, 780 revisions and 4 users.
  - The running images were Wiki.js 2.5.314 and Postgres 17.6, pulled by
    the `2` and `17` tags. Both tags have since moved to other digests.

  `stacks/wiki` pins exactly those digests, hardened. It was rehearsed on
  `oracle` against a scratch restore of the live database: the bootstrap
  of an empty cluster, the restore, a read-only boot and a page render. The
  update companion, which held the Docker socket and recreated the wiki from
  a floating tag, is not carried over. `scripts/backup-wiki.sh` pulls a
  `pg_dump` to `prometheus` nightly, the first dump in the repository. The
  cutover on `oracle` is next, recorded in the stack's README.

- **`backup-library`'s first timed run failed, and the unit is fixed**
  ([#132](https://github.com/Gerrrt/HomeLab/issues/132),
  [ADR-0064](adr/0064-copy-immichs-library-to-oracle-until-the-off-estate-copy-exists.md)).
  The timer was installed at 02:25 UTC, and the primed run exited 2 because
  tar could not `stat` `./thumbs/.immich`: "Function not implemented". The
  cause was `RestrictSUIDSGID=`, copied from `backup-sensitive`'s unit. Its
  seccomp filter returns ENOSYS to the host tar's `stat` of a plain-file
  operand, while directory operands pass. It was confirmed by
  `systemd-run` with each property alone. `backup-sensitive` never met it
  because its tar runs in a container. With the property removed, the script
  wrote a set under the rest of the unit's sandbox. The incomplete set the
  failed run left had no `MANIFEST`, and it was removed by hand.
- **`WAN_DHCP6` is monitored at an address that answers.**
  `GatewayMonitorUnreliable` on `morpheus` stopped at the cause, not at a
  silence. It had fired since 2026-09-07.
  - **The cause.** `dpinger` pinged Comcast's link-local gateway, which
    never answers ICMPv6 echo, so pfSense called a working uplink down.
  - **The fix.** In pfSense, the gateway's Monitor IP was set to
    `2606:4700:4700::1111`, the same anycast address
    `collect-gateway-state.sh` probes v6 with.
  - **The reading.** `make gateway-state` read
    `homelab_gateway_status{gateway="WAN_DHCP6"} 1`, a delay of 0.0144 s,
    and `homelab_gateway_forwarding{family="inet6"} 1`.
  - **The docs.** `security.md` now describes the monitor as fixed.

## 2026-09-29

- **Audiobookshelf is deployed on `smaug`**
  ([#140](https://github.com/Gerrrt/HomeLab/issues/140), closing;
  [ADR-0050](adr/0050-add-audiobookshelf-to-the-media-tier-behind-a-fifth-hicks-pass.md);
  [`build-the-nas.md`](runbooks/build-the-nas.md) §6.5).
  - **Brought up before the 03:00 snapshot**, so
    `erebor/apps@auto-2026-09-29_03-00` was the first to hold
    `audiobookshelf/` and the backup check ran the same day.
  - **The 13378 pass is live**, the seventh to smaug. A Hicks workstation
    read `/status` as `2.36.1`, the pinned tag, with `root` already created.
  - **Progress follows the listener:** a second device, signed in as the
    same user, resumed where the first stopped. That is the property the
    issue was opened for.
  - **Backed up and required.** `frodo` read the directory out of the
    snapshot, the set listed both `jellyfin-config` and
    `audiobookshelf-state`, and `verify-backups` passed. The archive is now
    `required` in `backup-nas.sh`. The set stamp was not recorded.
  - **The `igc0.40` tripwire still reads zero.**
  - **Navidrome answers on 4533 too**, brought up by the same `up`. §6.6
    still records it as not deployed, and its admin step is the one to check
    ([#141](https://github.com/Gerrrt/HomeLab/issues/141)).

- **Immich's library has a copy off its disk: nightly to `oracle`, off-host
  and not off-estate**
  ([#132](https://github.com/Gerrrt/HomeLab/issues/132),
  [ADR-0064](adr/0064-copy-immichs-library-to-oracle-until-the-off-estate-copy-exists.md)).
  This corrects "the USB disk is the only copy of the originals" in the
  rehearsal entry below, and closes nothing in
  [#455](https://github.com/Gerrrt/HomeLab/issues/455).
  - **What was built.** `scripts/backup-library.sh` (`make backup-library`,
    timer `homelab-backup-library`, 05:15) writes one age archive of
    `upload/`, `library/`, `profile/` and Immich's own dumps. It sources
    `backup-volumes.sh` for `verify()` and the copy to `oracle`, as
    `backup-nas.sh` does, and stops nothing. Two sets are kept on each side.
    A `df` preflight refuses a set that would leave oracle's root LV with less
    than 15 GiB, and that refusal is ADR-0064's expiry.
  - **First run.** Set `20260929T232136Z`: 615 originals, 1.5 GB. It was
    written in 68 s and copied and hash-checked on `oracle` in about three
    minutes. `ARGS=--prove` streamed it against the live database and read
    `ok=615 bad=0`.
  - **Restored from `oracle`.** The set was pulled back, checked against its
    `MANIFEST` sha256 and unpacked into a tmpfs. Its own 02:00 dump restored
    into a scratch `immich-db` before the server started, and v3.2.4 came up
    initialised and onboarded with `ok=615 bad=0`. Thumbnails and transcodes
    regenerated from *Jobs* with *All*, not *Missing*.
  - **Found on the way.** A schema-drift warning in the first minute was the
    geodata import mid-flight, and `schema-check` then read clean. 121 of the
    615 assets are in Immich's trash, which the thumbnail job skips.
  - **Not yet:** the timer is not installed (`make install-timers
    PROFILE=sensitive`). Every set is encrypted to `trinity`'s key alone.
    ADR-0023's copy is still #455's.
- **`smaug` has 32 GB**
  ([#599](https://github.com/Gerrrt/HomeLab/issues/599), closing).
  - **The fit.** The three Samsung `M391A1G43EB1-CPB` went into the empty
    slots in a shutdown of their own, after the disk swap's scrub (below).
  - **What it read.** POST reported 32768 MB at 2133 MHz. `dmidecode`
    shows four matched modules, *Single-bit ECC*, all configured at 2133
    MT/s. EDAC reads 0 corrected and 0 uncorrected. The exporter reports
    33,379,954,688 bytes. The pool stayed healthy throughout.
  - **Two findings from the same boot, each with an issue of its own.**
    - **The drive letters moved again with no disk changed**
      ([#745](https://github.com/Gerrrt/HomeLab/issues/745)). The boot SSD
      went from `sdc` to `sdb` and `ZVTBS4NL` from `sdb` to `sdc`. So on
      the chipset a `/dev/sdX` is not a stable name, and the SMART baseline
      row keyed on one goes stale at a reboot. The row moved to `/dev/sdb`
      in the same PR, before the next daily collector run could page on
      it. This also supports, without proving, the reading given below for
      the afternoon's `SmartDriveBadSectors`.
    - **A clean shutdown counts as unsafe on the S3520**
      ([#746](https://github.com/Gerrrt/HomeLab/issues/746)). Its counter went
      522 → 523 across one *System → Shut Down*. So
      `SmartDriveUnsafeShutdownsGrowing`'s premise, that a clean stop does
      not move it, is false for `smaug`'s boot disk. The rule would page on
      every planned reboot, including the clean UPS halt ADR-0049 built.
  - **The Compute table reads 32 GB.** The new disk's extended self-test
    (about 28 hours) starts on the final hardware, after this.

- **`erebor` is a whole mirror again, and the MegaRAID is out**
  ([#558](https://github.com/Gerrrt/HomeLab/issues/558) and
  [#571](https://github.com/Gerrrt/HomeLab/issues/571), both closing;
  [ADR-0052](adr/0052-cable-smaugs-pool-to-the-chipset-and-take-the-megaraid-out.md);
  [`replace-the-nas-disk.md`](runbooks/replace-the-nas-disk.md) steps 5
  and 6).
  - **The replacement is `ZVTLQEZ7`**, the refurbished Exos X20 bought on
    2026-09-24 after the return came back as a refund. It runs firmware
    `SN06`. Seagate's lookup says *contact the place of purchase*, so the
    warranty is eBay's. FARM read **0 power-on, spindle and head-flight
    hours**, with 0 on every error count across all 20 heads, before the
    drive was used.
  - **The chipset move first.** `ZVTBS4NL` went onto a chipset port on a
    new SATA cable, and the card came out with its breakout. The pool
    imported `DEGRADED` exactly as it had been on the card, so the fallback
    was not needed. The Exos are on `ata1` and `ata2` at 6.0 Gbps.
  - **Resilver and scrub.** The Replace (the UI button is *Manage VDEVs*,
    not the *Manage Devices* the runbook said) resilvered 1.99 GiB in 23 s,
    finishing at 13:52 PDT. The scrub repaired 0 B with 0 errors at 13:56.
    The pool holds 1.91 GiB, which is why both took seconds.
  - **Step 6 read true.** The exporter reports the pool online. No silence
    is left. The five NAS backup sets are complete on the monitoring host
    and on `oracle`, and the timer is installed.
  - **One alert the runbook did not predict.** `SmartDriveBadSectors`
    fired for `/dev/sdb` about 30 minutes after the boot, while the live
    `sdb` read 0 on every count. The textfile the exporter served had been
    written by the 08:30 cron under the pre-swap letters. Rewriting it by
    hand cleared the alert, and step 5 now says to do that at every swap.
    Which series in the old file tripped the rule was not captured, so that
    part is probable rather than proven.
  - **The optical drive went back in** on `ata5`, for burning discs.
  - **Still to read:** the new disk's extended self-test, about 28 hours,
    whose result goes in `hardware.md`.

- **Actual is deployed on `trinity`**
  ([#142](https://github.com/Gerrrt/HomeLab/issues/142), closed;
  [ADR-0062](adr/0062-add-actual-to-the-sensitive-tier.md)). This corrects the
  "not deployed" entry below.
  - **Not by `make up`.** It was brought up on its own, and did not touch the
    rest of the stack: first `scripts/seed-actual-password.sh`, then
    `docker compose up -d --no-deps actual`. The running Caddy already had
    the site and the alias, from the Stirling-PDF `make up` earlier the same
    day, so it was not recreated.
  - **It was never reachable unclaimed.** The seed claimed the empty
    `actual-data` volume with `--network none` before the service first
    started, and reported "claimed with the SOPS password before first
    start". After the start, `--check` reported that the SOPS password logs
    in.
  - **Through Caddy**, as a phone on Hicks reaches it:
    `https://actual.matrix.elysium` answers 200, and the leaf verifies against
    the tier root. `/account/needs-bootstrap` reports it claimed, with
    password login only. Caddy's log shows the certificate was obtained.
  - **The `actual` host override on `morpheus`** was added the same day. It
    resolves to `10.0.99.40`.
  - **Not yet:** a nightly set with `actual-data` in it, and a real budget,
    which waits on [#404](https://github.com/Gerrrt/HomeLab/issues/404)
    step 10 like the rest of the tier.
- **linkding and Mealie are deployed on `trinity`**
  ([#144](https://github.com/Gerrrt/HomeLab/issues/144),
  [#146](https://github.com/Gerrrt/HomeLab/issues/146)). This corrects their
  entries below that say they are not yet deployed. Both sessions that
  authored them had ended, so the deploy was run once from the Stirling-PDF
  session, after linkding's sentinel fix
  ([#738](https://github.com/Gerrrt/HomeLab/pull/738)) had merged.
  - **A dry run first.** `docker compose up -d --remove-orphans --dry-run`
    listed only the two containers and their two volumes as new. Nothing
    running was recreated, Caddy included. `make up STACK=sensitive` then
    passed its own checks: `check_container_health.py` reported all twenty
    services with a healthcheck healthy.
  - **Through Caddy.** step-ca issued the leaves for `links.matrix.elysium`
    and `recipes.matrix.elysium`, and both verify against the tier's root.
    linkding answers with the 302 to its login page, and Mealie answers 200.
  - **The backup loads.** `backup-volumes.sh --inventory` lists
    `linkding-data` and `mealie-data` with no sentinel refusal.
  - **Mealie's public default admin was live until it was changed.**
    `changeme@example.com` / `MyPassword` logged in (200) from the moment
    the container started. It was renamed and re-passworded minutes later,
    and the default login then answered 401. Self sign-up refuses a
    well-formed request with 403, *"User Registration is Disabled"*. A
    Mealie deploy should change that login before anything else. The window
    was minutes, and on Hicks only.
  - **linkding's first login** with the SOPS superuser password is the
    operator's, and is not recorded here.

- **The sensitive backup would have stopped before archiving anything,
  from the first run after linkding merged**
  ([#144](https://github.com/Gerrrt/HomeLab/issues/144)).
  - **Cause.** #731 gave `linkding-data` the sentinel `./db.sqlite3`, which is
    `vaultwarden-data`'s, and `load_inventory()` refuses a table where two
    volumes share one. That is the same failure #734 fixed for Miniflux the
    same day.
  - **Why it was not fixed the same way.** Miniflux's fix, a nested cluster
    directory, is not open to linkding: its application lives in
    `/etc/linkding`, so the volume can only be mounted at `data/`.
  - **The fix.** Linkding's sentinel is now `./secretkey.txt`, and
    `./db.sqlite3` moves to its companions: #468's soft-hit rule, as
    `loki-data` and `paperless-data` share `./index`.
  - **Measured on the pinned 1.47.0 image:** `secretkey.txt` exists before
    the first healthy check and was unchanged after a restart and a clean
    stop. No volume on `trinity` has one at its top level.
  - **Proved with `verify()` on synthetic archives:** each archive verifies
    under its own name, and each is refused under the other's.
  - **Timing.** It was caught about twelve hours before the first 04:30 run
    that would have hit it, on the checkout the timer runs from.

- **Miniflux and Memos are deployed on `trinity`**
  ([#147](https://github.com/Gerrrt/HomeLab/issues/147),
  [#145](https://github.com/Gerrrt/HomeLab/issues/145)). This corrects the
  two entries below that say "not yet deployed". One `make up` brought both
  up, and all sixteen containers reported healthy. Both names answer 200
  through Caddy on leaves from the tier's CA.
  - **The first attempt stopped at the backup, not the deploy.** The two
    Postgres volumes, Miniflux's and Paperless's, shared the sentinel
    `./18/docker/PG_VERSION`, and `backup-volumes.sh` refused the whole run.
    [#734](https://github.com/Gerrrt/HomeLab/pull/734) gave Miniflux's
    cluster `PGDATA=.../18/miniflux` before its volume existed, so nothing
    moved.
  - **Memos took ADR-0059, not 0057 or 0058.** Miniflux and HomeBox's decline
    merged first. Parallel Tier extras branches each numbered their ADR from
    the same main.
  - **Both host overrides are in**, and both names resolve to `10.0.99.40`.
    **Still open for Memos:** closing registration at first login. Neither
    service holds real data yet.
- **Stirling-PDF is deployed on `trinity`**
  ([#143](https://github.com/Gerrrt/HomeLab/issues/143),
  [ADR-0063](adr/0063-add-stirling-pdf-to-the-sensitive-tier-and-keep-its-documents-in-memory.md)). Only `stirling-pdf` and `caddy` were brought up
  (`docker compose up -d --no-deps`), after `make render`, so the extras
  authored beside it and not yet deployed stayed down. Caddy was recreated
  for the new alias and site block, which took the tier's HTTPS away for a
  few seconds.
  - **Healthy in 42 s**, both containers. `check_mounted_config.py`,
    `reload-config.sh` and `check_container_health.py` passed for everything
    running. The three failures were Actual, linkding and Mealie, which are
    authored and have never been started.
  - **`stirling-pdf/smoke.sh` passed against the live container.** It
    logged in as the admin seeded from SOPS, inside the container, so the
    password never left it, and merged two pages through pdfium. The log
    showed *"LibreOffice sandbox active (lo-sandbox: landlock ABI 8, seccomp
    active)"* and no `UnsatisfiedLinkError`, and no job file was left in
    `/tmp/stirling-pdf` afterwards.
  - **Through Caddy, with the tier's root:**
    - step-ca issued the leaf for `DNS:pdf.matrix.elysium` over tls-alpn-01
      and it verified;
    - `/api/v1/info/status` answered 200;
    - a tool called without a session answered 401;
    - a 300 MB upload was refused with 413 at the 256 MB cap.
  - **786 MiB** at rest, under the 3 GiB limit.
  - **The `pdf` host override was added on `morpheus` the same day.** Through
    it, `pdf.matrix.elysium` resolves to `10.0.99.40` and answers 200 on a
    leaf that verifies against the tier's root.
  - **TOTP is enrolled on the admin**, at first login from Hicks, before any
    real document. Stirling logged the forced enrolment as satisfied
    (`Set MFA required=false for user admin`). That is ADR-0022's floor, and
    the last step of #143.

- **`oracle`'s cell is replaced, and #531 closes**
  ([#531](https://github.com/Gerrrt/HomeLab/issues/531),
  [`replace-the-laptop-cell.md`](runbooks/replace-the-laptop-cell.md#reusing-this-page-on-oracle)).
  The Dell M5Y1K went in at 16:24 UTC, a latch swap with the machine off for
  two and a half minutes.
  - **The serial proves it.** `SMP-Sanyo2` / `DELL VN3N047` / `1650` became
    `LGC-LGC2.8` / `DELL 7PY0D` / `88`, and the label reads M5Y1K. The old
    pack went for recycling the same day.
  - **The clock survived**, which is the datum
    [#519](https://github.com/Gerrrt/HomeLab/issues/519) was short of. The
    coin cell is separate on this machine, and the new boot opened at the
    true time.
  - **The silence was expired by hand at about 17:00**, half an hour after
    the alert had already stopped. That is late again, as on the two battery
    runbooks before it, and harmless only because the new pack read `1`
    from its first scrape.
  - **The mains pull ran at 17:08.** `HostOnBattery` fired for `oracle`
    alone and reached the phone at 17:11. It drew 0.54 Ah/h, about 5.2 hours
    from full. It ran 35 minutes against a 20-minute bound, because the call
    to plug back in was missed.
  - **Step 2 was skipped on this laptop too**, and `charge_full` reads
    exactly its design figure, not yet a learned one.

- **Actual is decided and authored for the sensitive tier, not deployed**
  ([#142](https://github.com/Gerrrt/HomeLab/issues/142),
  [ADR-0062](adr/0062-add-actual-to-the-sensitive-tier.md)). It is the fifth
  service beyond ADR-0008's nine, after Miniflux, Memos, Mealie and linkding.
  It was chosen over Firefly III because it is one container on SQLite and
  keeps working when the server is down.
  - **The pinned image has no password setting.** A fresh server is claimed
    by whoever sets the first password. `scripts/seed-actual-password.sh`
    claims it from SOPS inside the pinned image with `--network none`, before
    its first start, and `make up` runs it every time. It was proved against a
    throwaway volume: fresh, already claimed, a live check, and a wrong
    password.
  - **Every device shares one session, and a password change does not end
    it.** Measured on 26.9.0, the token issued before a change validated
    after it. The stack README has the sign-out, which was proved the same
    way.
  - **Measured on 26.9.0-alpine:**
    - It runs as the image's own uid 1001, read-only, with no capabilities,
      and writes nothing outside `/data`.
    - It boots with no network.
    - 279 MiB idle and 329 MiB at peak.
    - Five failed logins per client per fifteen minutes.
  - **Booted from `compose.yaml` itself** on `trinity`, on an internal
    network with a spare subnet, because the live stack holds the fixed one:
    healthy, read-only, all capabilities dropped, as 1001. CI's hardened boot
    runs it on the real subnet.
  - **Not done:** the deploy and a restore.

- **linkding is decided and authored for the sensitive tier; it is not
  deployed** ([#144](https://github.com/Gerrrt/HomeLab/issues/144),
  [ADR-0061](adr/0061-add-linkding-to-the-sensitive-tier-behind-one-factor.md)).
  It is the fourth service beyond ADR-0008's nine, after Miniflux, Memos and Mealie. It is behind
  one factor because linkding has no other, and it is named in `security.md`
  with Immich, AdGuard Home, Miniflux, Memos and Mealie.
  - **Hardening needs four capabilities.** Measured on the pinned 1.47.0
    image: the bootstrap needs root with `CHOWN`, `DAC_OVERRIDE`, `SETUID` and
    `SETGID`, and every process that serves runs as uid 33 with no
    capabilities.
  - **The second boot is the one that finds `DAC_OVERRIDE`.** Without it,
    `migrate` failed with "attempt to write a readonly database" and the
    container still reported healthy.
  - **Memory:** 77 MiB idle, and 188 MiB peak importing 3,000 bookmarks.
  - **Background tasks are off**, so no third party is asked for a favicon for
    each bookmarked site.
  - **The `links` host override is on `morpheus`**, added the same day as an
    additional name on `trinity`, ahead of the deploy. It resolves to
    `10.0.99.40`, and the reverse entry is still `trinity`. HTTPS to it fails
    at the handshake until `make up` gives Caddy the site.
- **HomeBox is declined**
  ([#148](https://github.com/Gerrrt/HomeLab/issues/148), closed). Every job
  it was filed for already had a home: serials and warranty dates in
  `hardware.md`, receipts and manuals in Paperless-ngx, licence keys in
  Vaultwarden. The one thing left was a list of household objects, and that
  does not earn a place on Winterfell.
  [ADR-0058](adr/0058-decline-homebox-because-hardware-md-and-paperless-already-hold-its-records.md)
  records the reasoning and what would reopen it.

- **Miniflux is authored for the sensitive tier, the first service beyond
  ADR-0008's nine**
  ([#147](https://github.com/Gerrrt/HomeLab/issues/147),
  [ADR-0057](adr/0057-add-miniflux-to-the-sensitive-tier-with-its-fetcher-kept-off-winterfell.md)).
  It is authored and validated here, and not yet deployed on `trinity`.
  - **Measured on the pinned image first.** It runs as 65534, read-only with
    no tmpfs, at 13 MiB idle.
  - **The fetcher refused `miniflux-db` by name and `localhost`** as private
    addresses, which is the property that makes a URL-fetching service
    tolerable on Winterfell.
  - **The REST API answered 200 to the admin's password over basic auth**, so
    it is off.
  - **There is no TOTP, and its passkeys are not a second step.** Miniflux
    is named beside Immich and AdGuard as single-factor.
- **Mealie is decided and authored for the sensitive tier, as
  `recipes.matrix.elysium`** ([#146](https://github.com/Gerrrt/HomeLab/issues/146),
  [ADR-0060](adr/0060-add-mealie-to-the-sensitive-tier-as-recipes.md)). It is
  another *Tier extra*, beside Miniflux. It was measured on the pinned image
  before the file was written.
  - `/app/data` is root's. `PUID=0` turns the entrypoint's chown and gosu into
    a no-op, so it runs as capless root, read-only, in Vaultwarden's shape.
    Nothing was written outside the volume.
  - SQLite in rollback-journal mode, with its signing secrets generated into
    the volume, so there is no SOPS secret.
  - With sign-up off, `/api/users/register` answers `403`.
  - It uses 224 MiB idle and 396 MiB at the peak of three URL imports, under
    a ceiling of 1024m.
  - There is no second factor in the code. It is named beside Immich and
    AdGuard.
  - The bundled `change_password.py` reset the admin on a running container.
    The old password then answered `401`.
  - **URL import does not fetch inward.** A recipe page served on the same
    network, by name and by address, and `127.0.0.1`, `10.0.99.1`,
    `10.0.99.20:9090` and `169.254.169.254` each failed with
    `InvalidDomainError`, and none of those requests arrived. With the host on
    `HTTP_ALLOW_LIST`, the same page imported. The list is written out empty.

  The issue's "existing 50→99 rule" is, since ADR-0031, the Hicks pass to
  `10.0.99.40:443`. A new name behind it needs no new rule. Not deployed: the
  host override, `make up` and the first login are the build runbook's new
  *Deploy a later service*.
- **Stirling-PDF is decided and authored for the sensitive tier, not yet
  deployed** ([#143](https://github.com/Gerrrt/HomeLab/issues/143),
  [ADR-0063](adr/0063-add-stirling-pdf-to-the-sensitive-tier-and-keep-its-documents-in-memory.md)). It is the sixth service beyond ADR-0008's nine, after Miniflux, Memos, Mealie, linkding and Actual. The
  pinned image (`3.0.0`) was booted on `trinity` beside the live stack, on an
  internal network of its own, read-only, as uid 1001, with every capability
  dropped. It ran OCR, conversion, merge, rotate, split and compress, and three
  things were found by running it:
  - **The entrypoint dies on a read-only root.** It `ln -s`es diagnostics
    shortcuts into `/usr/local/bin` under `set -e`. `/dev/null` mounted over
    the script it links makes it skip that step.
  - **A `noexec` `/tmp` breaks every pdfium tool while the container stays
    healthy.** The PDF engine unpacks its libraries there, and merge answered
    500 with *failed to map segment from shared object*. So that tmpfs is
    `exec`.
  - **The image writes a heap dump to `/configs` on OOM**, and a dump would
    hold the document. It is turned off.

  Memory: 790 MiB idle and 1.4 GiB at peak through a 40-page 300 dpi OCR,
  under a 3 GiB limit that also holds the 1 GiB of document tmpfs.

- **Memos is the second *Tier extras* service decided, and authored**
  ([#145](https://github.com/Gerrrt/HomeLab/issues/145),
  [ADR-0059](adr/0059-add-memos-to-the-sensitive-tier-for-notes-and-keep-documentation-in-docs.md)).
  It is notes, not documentation: `docs/` stays the record, and #124 is not
  answered by it. Measured on the pinned image, read-only with every
  capability dropped: it runs as its own `10001` with no root step, idles at
  15 MiB, and needs no secret. Two things differ from what #145 assumed:
  - **It is not one file.** Attachments are written under `./assets`, and
    while it runs the database's writes sit in `memos_prod.db-wal` (a clean
    stop checkpoints them). The backup names all three.
  - **Sign-up cannot be closed from compose.** It is a setting in the
    database, so the first login has to close it.

  Not yet deployed on `trinity`.

- **`prometheus`'s disk was two to three days from full, and is not now.**
  `HostDiskCritical` had been firing since 27 Sep: 5.3 GiB free on `/`, having
  lost 28.5 GiB since 15 Sep in steps of 1–5 GiB.
  - **Half the SSD was never in use.** `/` was Ubuntu's guided-LVM default,
    a 100 GiB logical volume on a 230.7 GiB volume group. It was grown online
    with `lvextend -r -l +100%FREE`: 226.5 GiB, 128.7 GiB free. The lab guest's
    build runbook already carried this step, and the monitoring host never
    got it.
  - **Images were most of the growth.** 91 images, 47.8 GB, 42.6 GB
    reclaimable, because nothing ever removed a superseded digest and
    `make validate` pulls every stack's pinned images. A weekly
    `prune-images` job now does, Mondays 04:00, under the `backups` lock.
  - **`/home` holds 24 GiB**, not yet broken down. The backup sets are the
    suspect, and are capped at seven.

- **The alert path runs through the in-house ntfy, and has been seen failing
  over** ([#136](https://github.com/Gerrrt/HomeLab/issues/136), closed).
  The cutover in
  [`verify-the-alert-path.md`](runbooks/verify-the-alert-path.md#cutting-over-to-the-in-house-ntfy)
  was run across both hosts with both phones in hand, and its table has the
  times.
  - **Both halves observed.** A synthetic page arrived in-house over Wi-Fi,
    and on the ntfy.sh copy over mobile data. With ntfy stopped on
    `trinity`, `EndpointUnreachable` paged through ntfy.sh at 03:18, six
    minutes after the stop.
  - **Alerts now read as a title and a line** on both copies, with priority
    taken from severity
    ([#716](https://github.com/Gerrrt/HomeLab/pull/716),
    [#719](https://github.com/Gerrrt/HomeLab/pull/719)). Before that, the
    phones got whole paragraphs, or raw JSON from ntfy.sh.
  - **Three things only the cutover could find.**
    - The tier's seven-day leaves tripped the estate's 7-day expiry rule on
      the first probe
      ([#718](https://github.com/Gerrrt/HomeLab/pull/718)).
    - `make secrets-edit` leaves the deployment checkout dirty, and that
      stopped convergence on `prometheus` for about four hours
      ([#717](https://github.com/Gerrrt/HomeLab/pull/717),
      [#720](https://github.com/Gerrrt/HomeLab/pull/720)).
    - A secrets edit reaches Alertmanager only after `make render`.
  - **Not run:** the runbook's lowered-Watchdog check and the
    `category=security` page. They are recorded as open in the runbook.

## 2026-09-28

- **ntfy is authored for the sensitive tier, and Alertmanager is repointed
  at it** ([#136](https://github.com/Gerrrt/HomeLab/issues/136)). It is not
  deployed, and the issue stays open until the cutover in
  [`verify-the-alert-path.md`](runbooks/verify-the-alert-path.md) has been seen
  working on both phones.
  - **The decision #136 asked for.** The in-house topics replace ntfy.sh for
    all three real channels, and `urgent` and `security` send to their ntfy.sh
    topics as well. A phone away from home cannot reach `trinity`: nothing on
    the tier is exposed, and the WireGuard path goes to the lab. So an
    in-house-only page would wait for Wi-Fi. The heartbeat stays on
    healthchecks.io (#408), and `check_alert_channels.py` now fails a heartbeat
    pointed at any `.matrix.elysium` host.
  - **The auth.** ntfy is deny-all, with two users. `alertmanager` may only
    write the three topics, by token; `phone` may only read them. Users, ACLs
    and the token come from `NTFY_AUTH_*` in the environment, built from SOPS.
    Measured on the pinned image (v2.28.0) under the compose file's hardening:
    - Anonymous requests got 403 either way.
    - The token could publish and got 403 on read.
    - `phone` could read and got 403 on publish.
    - A rotated token and a changed hash each turned the old credential into
      a 401 after a restart.

    That last result is why `ntfy-data` is skipped by the backup rather than
    archived.
  - **Only the iPhone's wake-up leaves the house.** `upstream-base-url` sends
    ntfy.sh the SHA-256 of the topic's URL, read off the image's own log, and
    not the alert.
  - **A dead ntfy still pages.** A blackbox probe verifies the tier's root with
    the new `http_2xx_tier_ca` module. It is written out and enabled at
    cutover. `AlertmanagerNotificationsFailing` and `EndpointUnreachable` are
    critical, so they reach `urgent` and its ntfy.sh copy. `validate.sh` now
    pins the `correctness` route alongside `availability`.
  - **One thing the first boot taught.** ntfy exits at start on a malformed
    bcrypt hash or token. `seed-validation-env.sh`'s `validation-only` would
    have failed the new CI boot, so the ntfy seeds are well formed.
    `check_hardened_boot.sh` could not run on `trinity` itself, because the
    live stack owns the subnet. The same boot was run there under a throwaway
    project with the subnet moved, and it came up healthy.
- **Immich's restore is rehearsed on `trinity`, and the first real photos
  came before the gate that was meant to precede them**
  ([#132](https://github.com/Gerrrt/HomeLab/issues/132)). Two accounts
  uploaded 615 assets at 16:59–17:01 UTC. At that point the off-estate copy
  ([#455](https://github.com/Gerrrt/HomeLab/issues/455)), ADR-0022's record
  and ADR-0023's *Independent* test were all still open, so the USB disk is
  the only copy of the originals. That evening the restore was rehearsed
  against copies of that library, by both routes:
  - **Immich's `pg_dump`** went into a fresh `immich-db`, restored before the
    server first started.
  - **The `immich-db` volume** came out of the new set `20260928T203415Z`,
    which the same run copied to `oracle`.
  - **Result:** on both routes the server came up with no drift and no
    onboarding, and all 615 originals hashed to their database checksum.
  - **Upstream's hard rule is soft on v3.2.2:** a same-version dump restored
    cleanly over a database the server had already initialised. The order is
    kept anyway, because the gap serves *create the first admin* on VLAN 99.
    → [runbook](runbooks/restore-the-sensitive-tier.md#restore-immich)
- **Plex declined** ([#139](https://github.com/Gerrrt/HomeLab/issues/139)).
  ADR-0016's test was run: the LG OLED, a console, and the household's phones
  and tablets all play from Jellyfin, and the Xumo box is not used for the
  library. No screen used for media lacks a Jellyfin client, so the deferral
  becomes a decline,
  [ADR-0056](adr/0056-decline-plex-because-every-screen-on-casabonita-plays-jellyfin.md), and
  ADR-0008's list loses Plex. The media tier stays without secrets, and Plex
  Pass leaves the purchase list.
- **The sensitive tier's backup is on a nightly timer**
  ([#404](https://github.com/Gerrrt/HomeLab/issues/404) step 9, the
  acceptance item on [#131](https://github.com/Gerrrt/HomeLab/issues/131)).
  - **What runs.** `homelab-backup-sensitive` runs `make backup STACK=sensitive`
    on `trinity` at 04:30 every night. Each run already copies the set to
    `oracle` ([#535](https://github.com/Gerrrt/HomeLab/issues/535)), so the
    copy off the host was done. What was missing was anything that took a set
    unless someone typed the command.
  - **Why daily.** The estate's backup is weekly. This one is daily because it
    holds the password vault, and a week of lost vault edits is the wrong
    default.
  - **How it is installed.** It is a second profile of `install-timers.sh`,
    with its own table and its own `systemd/sensitive/` directory.
    - The units carry `@DEPLOY_ROOT@` and `@RUN_USER@`, because the build
      runbook writes `trinity`'s operator as `<you>`.
    - `--check` verifies the rendered units everywhere, CI included.
    - `--check` fails if a job name appears in both tables. The alert rules
      join on the name alone, so a name on two hosts would make every join
      many-to-many.
  - **Alerts.** `ScheduledJobStale` now names `{{ $labels.instance }}` rather
    than "the monitoring host". A promtool case pins the two-host join.
  - **What it does not do.** `oracle` is in the same room, so this is still
    not ADR-0023's copy off the estate. That copy is step 10.

- **`trinity` is built, and the sensitive tier runs on it**
  ([#404](https://github.com/Gerrrt/HomeLab/issues/404)). Ubuntu 26.04.1,
  not the planned 24.04, because the installer stick carried it; it was kept
  on purpose.
  - **Disks.** Both are LUKS2, and the root is enrolled in the TPM against
    PCR 7 ([ADR-0054](adr/0054-encrypt-trinitys-disks-and-seal-the-root-key-to-the-tpm.md)).
    26.04's dracut made that `systemd-cryptenroll` rather than Clevis. Two
    reboots with nobody at the console came back unlocked, the photo disk
    mounted.
  - **Stack.** All twelve containers are healthy on overlay2. Every name
    serves a seven-day leaf from the tier's own CA, minted on `prometheus`;
    its root key never travelled.
  - **The I226 card never left.** #686 recorded it back in the drawer. The
    build found it in the second M.2 slot as `enp1s0`, and it stays there,
    unconfigured.
- **The first start found five things the stack could not show on paper.**
  All are fixed in [#689](https://github.com/Gerrrt/HomeLab/pull/689):
  - Caddy's pinned `172.28.99.2` sat inside Docker's range, and Vaultwarden
    took it first.
  - `reload-config.sh` restarted an Alloy this stack does not run.
  - Home Assistant 2026.9 imports its `http:` YAML once, as a pending config,
    and reverts it unless an admin confirms it within five minutes. Every
    proxied request got a 400 until it was promoted by hand.
  - The backup's 512-byte floor refused Paperless's real, still-empty library.
  - The backup stopped AdGuard, which by then was the house's only DNS
    forwarder.
- **The house forwards DNS to AdGuard alone**
  ([ADR-0055](adr/0055-forward-to-adguard-alone.md)). With the public
  resolvers beside it, as ADR-0010 designed, Unbound spread lookups by RTT
  and 38 of 60 blocked names leaked. With AdGuard alone, 60 of 60 were
  blocked. Blocked names answer `SERVFAIL`, because Unbound's DNSSEC
  validation rejects AdGuard's unproven block answers. `AdGuardNotAnswering`
  is now critical at five minutes.
- **The Hue bridge is `bifrost` at `10.0.20.20`**, reserved below Skids's
  pool, with Home Assistant's one pass into Skids in force. ADR-0035 named
  `.104`, but the bridge had drifted to `.113` and another device held `.104`.
  All four #223 tripwires read 0 after pairing.
- **pfSense's GUI certificate was replaced.** A case-insensitive search of
  `config.xml` printed the old *GUI default* private key into a Claude Code
  transcript. `pfSsh.php playback generateguicert` made a new one, and the old
  one was deleted. The new one expires 2027-04-16; the same command renews it.
- **Hicks reaches `trinity` on 443**, the eleventh named pass above *Block
  access to Winterfell*.
- **Caddy passed its acceptance on `trinity`**
  ([#129](https://github.com/Gerrrt/HomeLab/issues/129)). All six names
  returned `Verify return code: 0` from Hicks against
  `certificates/tier-ca.pem`, each with a seven-day leaf from the tier
  intermediate that Caddy holds under step-ca's ACME directory. Nothing is
  mounted from `gen-certs.sh`. Only Caddy's `443/tcp` and AdGuard's
  `10.0.99.40:53` are published. The host's other listeners are `sshd` on 22
  and loopback-only services: systemd-resolved, chrony, and the Alloy agent's
  `127.0.0.1:12345`.
- **step-ca passed its acceptance on `trinity`**
  ([#130](https://github.com/Gerrrt/HomeLab/issues/130)). Caddy logged
  `certificate obtained successfully` six times, once per name, between
  04:32:18 and 04:32:20 UTC, from `step-ca:9000-acme-acme-directory`. The
  lines came from Loki, because the container log did not survive Caddy's
  16:25 restart. Each leaf runs seven days, 2026-09-28 to 2026-10-05, and
  verifies against `certificates/tier-ca.pem`. The provisioner in `ca.json`
  carries ADR-0037's claims: `tls-alpn-01` only, 168 hours default and
  maximum. The `step-ca-data` volume holds both certificates and the
  intermediate's key, and `root_ca_key` is nowhere on the host. The bundle
  was shredded after `--install`. The tier's root is
  `SHA256 4C:C3:06:81:…:56:5E`. The expiry rule for seven-day leaves is still
  [#426](https://github.com/Gerrrt/HomeLab/issues/426).
- **Home Assistant passed its acceptance on `trinity`**
  ([#134](https://github.com/Gerrrt/HomeLab/issues/134)). Container flavour,
  with no USB radio, as ADR-0035 decided. `bifrost`'s reservation, the pass
  and the tripwire read are the `bifrost` bullet above. The leaf and the
  `morpheus` override are the Caddy bullet's: `homeassistant.matrix.elysium`
  is one of its six names. TOTP is enrolled on the one owner account, the only
  account that is not system-generated. No long-lived access token exists, so
  nothing is owed to SOPS. The hardening boot re-runs in CI on every change,
  under #646.
- **Paperless-ngx passed its acceptance on `trinity`**
  ([#133](https://github.com/Gerrrt/HomeLab/issues/133)). The load was
  synthetic, on purpose: five one-page scans and one of 50 pages, all 300 dpi,
  image-only and noised so Tesseract did real work. Each single page took
  about 16 s; the 50 pages took 3 min 54 s. The container's `memory.peak` was
  1716 MiB of its 3072m, with no OOM kill. It used 3.0 cores at the busiest
  minute and was throttled for 0.2 s in all, so `THREADS_PER_WORKER=3` does the
  limiting and `cpus: 4` is only the backstop. Nothing else went unhealthy,
  and Vaultwarden through Caddy never took longer than 19 ms. Both limits
  stand; the one-month `container_memory_rss` re-derivation still applies.
  - **A backup interrupted the first run.** Another session's
    `STACK=sensitive make backup` stopped the tier 90 seconds into the 50
    pages. The file stayed in `consume/` and was consumed from scratch after
    the restart, so the numbers above come from fresh cgroup counters. That
    backup, `20260928T203415Z`, holds the five one-page test documents in its
    `paperless-media` archive.
  - **The test documents were deleted afterwards.** The shell's hard delete
    removed the rows but not the files, so the 18 files under `media/` went
    by hand. The index was rebuilt, and `document_sanity_checker` reports no
    issues.
- **Backup set `20260928T203415Z` was deleted**, correcting the Paperless-ngx
  bullet above that says it holds the five test documents. It is gone from
  `trinity` and from `oracle`. Rewriting its archives would have meant editing
  `paperless-db-data` as well as `paperless-media`, and a backup edited after
  the fact is no longer what was captured. Nothing real went with it:
  `20260928T204939Z` was taken fifteen minutes later, after the cleanup, with
  an empty Paperless library. Before the deletion, its eleven files were
  checked byte-identical on both sides. The three sets left are the same on
  both hosts.

## 2026-09-26

- **Both Windows 11 Pro keys are bought and in use.** They were bought on
  2026-09-25 and activated on `carbuncle` and `siren`. That was the last
  row in the roadmap's buy table, so the table is empty. The one purchase
  left is `ifrit`, later.
  [`architecture.md`](architecture.md) now lists the two endpoints as built
  but not joined. The domain they join is not built yet
  ([#414](https://github.com/Gerrrt/HomeLab/issues/414)).
- **The faulted Exos was refunded, not replaced, so `smaug`'s new drive is a
  purchase.** Return 5329627831 reached the carrier on 2026-09-23. A
  refurbished `ST18000NM003D` from a different seller was bought on
  2026-09-24 for $551.49 all in, and it is in transit
  ([#558](https://github.com/Gerrrt/HomeLab/issues/558)). `erebor` stays one
  disk until it is fitted and resilvered.
- **`smaug`'s memory shipped on 2026-09-25** by FedEx, the same day the
  identity check cleared ([#599](https://github.com/Gerrrt/HomeLab/issues/599)).
- **The off-estate drive is late.** Amazon moved its estimate on 2026-09-22
  and refunded the delivery fee. The delay went to Amazon customer service
  today ([#455](https://github.com/Gerrrt/HomeLab/issues/455)).
- **Unchanged:** `oracle`'s Dell pack (eBay's estimate now reads 2026-09-28)
  and the CRS326's 24HPOW are still in transit.
- **The pfSense installer stick is in hand**, so nothing gates
  [#92](https://github.com/Gerrrt/HomeLab/issues/92)'s rehearsal now.
- **A pass over every issue, open and closed, found three that were closed by
  accident.** Each was closed by a close keyword GitHub matched inside prose
  that said the issue should stay open, and each is reopened:
  [#182](https://github.com/Gerrrt/HomeLab/issues/182) (by #319, "would close
  #182 by accident"), [#251](https://github.com/Gerrrt/HomeLab/issues/251) (by
  #252, "filed rather than fixed: #251") and
  [#571](https://github.com/Gerrrt/HomeLab/issues/571) (by #652, "Closes nothing
  yet… closes #571 with #558"). The ingest ports are still unauthenticated,
  the wiki is still outside the repository, and #571 closes with #558's swap.
  The roadmap had kept #294, #573 and #604 under *Nothing blocks these*
  after they closed on 2026-09-22 and 2026-09-23, and they have been taken
  out. #604 was delivered by #627.

## 2026-09-25

- **The I226 card arrived and is fitted in `trinity`.** It went into the
  second M.2 slot, which was found free on 2026-09-15, so the fit question
  in `hardware.md` is answered. That leaves the installer stick as the only
  thing [#92](https://github.com/Gerrrt/HomeLab/issues/92)'s rehearsal
  waits on. The card's part number and MAC are still unread. Whether the
  card comes up as `igc0` is for the rehearsal to show.
- **`smaug`'s memory has not shipped.** Memory.NET held the 2026-09-22
  order for an identity check. It was answered today, so `hardware.md` no
  longer says the modules are in transit
  ([#599](https://github.com/Gerrrt/HomeLab/issues/599)).

## 2026-09-23

- **[#485](https://github.com/Gerrrt/HomeLab/issues/485): the build runbook
  for `golem`.** `build-the-backup-guest.md` turns ADR-0053 into steps. It
  covers the VM from the PBS ISO; `erebor/pbs` with `atime` on, owned by uid
  34, and an NFSv4 share mapping root to `backup`; the daily snapshot task;
  and the `2049` pass, placed above a VLAN 30 block the repository has never
  named, so §4 reads it off `morpheus` first. Then the mount, guarded by
  `chattr +i` as `odin`'s data disk is; the prune, garbage-collection and
  verify schedules; a token-only PVE user; and encrypted storage on
  `Saruman`, with the key copied into `secrets/lab.sops.yaml` and onto
  paper. The first proof is a one-off backup and restore of `phoenix`,
  because neither guest ADR-0053 protects exists yet. The one missing
  piece, the collector that puts verify results in front of the lab's
  Prometheus, is written as its own change once a real PBS exists, and
  #485 stays open until then.

- **The offsite medium's key could not open two of the three things it
  carried, and the copy proved it green.** Found on the first visit (#573).
  Archives are encrypted to the recipients the secrets file listed when each
  backup ran, and the volume set `20260920T033007Z` predated the medium's
  key, `age19mkg76v0…`. That one was caught and replaced in the sitting. The
  firewall export was worse and was missed: `backup-firewall.sh` passed
  `sops --age` the **first** key of its rule only, and an explicit `--age`
  replaces the rule's list. So every export since the second recipient was
  added on 2026-09-09 opened with `age1yrdu996…` alone. `recipients()` now
  returns every key in the rule, and the script has its first `--self-test`,
  which also asserts the live `.sops.yaml` gives exports more than one key.
  `backup-offsite.sh` now reads who each set and export is encrypted to, from
  the MANIFEST's `recipient` line and the export's own `sops:` block, without
  decrypting anything. It refuses to copy one that any current recipient
  cannot open, names it `NOT held`, and records no proof. `--verify-only`
  fails on such a set on the medium, and a copy run replaces it rather than
  being blocked by it. Seven fixtures cover it. #573's closing comment said
  the export opened with the medium's key. It did not, and that is corrected
  on the issue.

- **[#485](https://github.com/Gerrrt/HomeLab/issues/485): PBS runs on
  `Saruman`, with its datastore on `smaug` over NFS.** ADR-0027's trigger
  had fired, but its sync job needed a second PBS instance, and on TrueNAS
  that means a VM on `smaug`'s 8 GB (#599).
  [ADR-0053](adr/0053-run-pbs-on-saruman-with-its-datastore-on-smaug-over-nfs.md)
  runs one PBS guest, `golem` at `10.0.30.80`. Its only datastore is
  `erebor/pbs` over NFSv4, with `atime` on for garbage collection, and daily
  TrueNAS snapshots kept for fourteen days replace the second instance as
  the copy PBS cannot prune. Backups are encrypted on `Saruman`, and the
  key is kept in `secrets/lab.sops.yaml`. It takes one more CasaBonita
  pass, `10.0.30.80 → 10.0.40.30:2049`. What gets backed up is ADR-0027's
  table, unchanged. ADR-0027 carries a note; the roadmap, `build-the-nas.md`
  and `build-the-soc-guest.md` point at the decision. Nothing is built yet.

- **[#439](https://github.com/Gerrrt/HomeLab/issues/439): Velociraptor gets
  a removal procedure and `odin` gets a data disk, both before `odin`
  exists.** `build-the-soc-guest.md` §13 takes Velociraptor out in the order
  that leaves nothing behind: the clients first, while the server can still
  confirm they stopped checking in, then the server, then the CA's private
  key shredded, so a missed client can never be taken over by a server built
  later. `odin` is now built with a 32 GB OS disk and a 96 GB data disk at
  `/srv/soc-data`, mounted by UUID. The indexer's data and Velociraptor's
  datastore move onto it through bind-backed named volumes in
  `stacks/soc/compose.yaml`. The empty mountpoint is `chattr +i`, so with
  the disk unmounted `make up` fails instead of filling `/`. That failure was
  tried on Docker locally: a bind-backed volume whose directory is missing
  is refused with *no such file or directory*, and nothing is created.

- **[#571](https://github.com/Gerrrt/HomeLab/issues/571): `smaug`'s pool
  moves to the chipset and the MegaRAID comes out, at the swap.** The Exos
  pair has sat behind a 9340-8i in JBOD since the build, and its firmware's
  error path is what `ZVTBSDL3`'s fault ran through. Five of the chipset's
  six SATA ports are free.
  [ADR-0052](adr/0052-cable-smaugs-pool-to-the-chipset-and-take-the-megaraid-out.md)
  decides against IT-mode firmware, which would be a crossflash on the
  pool's only controller with no spare card. The move needs two plain SATA
  cables, since the only tray cable is the card's own mini-SAS breakout.
  `replace-the-nas-disk.md` §5 now moves the surviving drive first, alone,
  with the card and breakout going back in if the pool does not import on
  `ahci`. §6 adds the SMART baseline re-check the new enumeration needs.
  Nothing has moved yet; the pool is still one disk, waiting for a
  replacement.

- **[#574](https://github.com/Gerrrt/HomeLab/issues/574): steps 0 to 4 of
  `shut-down-on-the-ups.md` are built. The shutdown sequence is armed and
  not yet proved.** `morpheus` serves NUT from `mjolnir` over SNMPv3 (`apcc`
  MIB, `OL`, `battery.runtime.low` 480). Four rules narrow the listener to
  `Saruman` and `smaug`, confirmed blocked from `phoenix`. Both subscribers
  are logged in. The tripwires read 0 on every interface. Steps 5 to 7, the
  halt, the pull and the write-up, wait for a window. Running it found six
  errors in the runbook, all corrected there:
  - The card's access list admitted the SNMPv3 user from `10.0.99.20` only,
    so the driver on `10.0.99.1` was ignored until the card got a
    read-only entry for it. That is the new step 1.0, and ADR-0049 has a note.
  - 1.6's readback printed the package's `local-monitor` password: the
    `MONITOR` line carries it without the word "password". Saving the page
    rotated it the same evening, and the command now drops that line.
  - The runbook expected `MODE=netserver`, but pfSense leaves `MODE=none`.
  - `pfctl` prints port 3493 as `nut`, so 2.5 now greps for that.
  - The card already held an 8-minute low-battery duration before step 0.
  - `Saruman` has no `sudo`.

- **[#523](https://github.com/Gerrrt/HomeLab/issues/523): a Hicks
  workstation mounts the media share.** `samwise` exists on `smaug`, and
  `Allow SMB to smaug` (Hicks → `10.0.40.30:445`) was created on `morpheus`.
  A Windows PC on Hicks mounted `\\10.0.40.30\media` as `samwise`. Read
  from `morpheus` afterwards, the pass sits above *Block access to
  CasaBonita* on `igc0.50` and has matched 463 packets. The monitoring host
  is still refused on `445`, and the #223 tripwire on `igc0.40` still reads
  0 packets. Six Hicks and Winterfell passes to `smaug` now exist, so
  Audiobookshelf's `13378` will be the seventh. `network.md`, `security.md`,
  `architecture.md`, `stacks/media/README.md` and `build-the-nas.md` §5 move
  from *specified* to *created*.

- **[#523](https://github.com/Gerrrt/HomeLab/issues/523): workstations
  get the media share, by
  [ADR-0051](adr/0051-let-hicks-workstations-mount-the-media-share-as-a-user-of-their-own.md).**
  Since 2026-09-18 nothing a person sits at could mount `\\10.0.40.30\media`,
  because none of the Hicks passes is `445`. The decision is a Hicks pass,
  `vlan50 net → 10.0.40.30:445`, described `Allow SMB to smaug`, and a second
  SMB user, `samwise`, for workstations. `bilbo` stays the televisions'
  credential, so the two can be revoked separately. A pull from the NAS side
  was rejected, because it would make CasaBonita initiate. Loading over the
  console was rejected because it does not scale. Making `bilbo` read-only
  was deferred as its own ACL change. Only documents changed. The rule and
  the user are `build-the-nas.md` §5's *Workstations* steps, and until those
  are done every document calls the pass specified, not created.

- **[#534](https://github.com/Gerrrt/HomeLab/issues/534): Home Assistant's
  hardened boot is re-proved on every change to it.** It had been proved once,
  on 2026-09-09, against a digest Dependabot has since moved twice. A new CI
  job, `Boot hardened services`, runs `scripts/check_hardened_boot.sh`. The
  script boots the one service from the real `compose.yaml` on a network with
  no route out, waits for its own healthcheck, and reads the hardening back
  from the running container. Removing `read_only` makes it fail, which was
  tried locally on the pinned 2026.9.3 digest; with the hardening in place it
  was healthy in 12 s on a warm image. The proof is cached on the service's
  inputs, as #602 did for `--probe`, so only a change to the service, its
  config or the check pulls the image.

- **Two gaps in #637's sweep of dead copies on the offsite medium.** The
  sweep said it ran under the `backups` lock. The copy does, because the
  Makefile wraps it, but `--prune` runs outside the wrapper and
  `backup-offsite.sh` took no lock of its own. So a prune in a second terminal
  during a copy would have deleted the copy's live `.part` as a leftover.
  `--prune` now takes the same lock file itself.
  The sweep also left one leftover behind: since #612 an export's `.sha256` is
  written before its rename, so a copy that died between the two left a
  sidecar with no export. Retention removes only the sidecars of exports it can
  list, so that file stayed forever. The sweep now removes a sidecar whose
  export is absent. Both have fixtures, and each fixture fails against the
  previous script.

- **[#562](https://github.com/Gerrrt/HomeLab/issues/562): `alexander`'s
  root filesystem now fills its disk, and nobody had grown the disk.** `/`
  was 48 GB on a 100 GiB disk. The installer log from 2026-09-04
  (`curtin-install.log`) shows the disk was already 100 GiB at install, so
  the runbook's `local-lvm:64` was never what ran. Ubuntu's guided LVM layout
  had given `ubuntu-lv` exactly half the volume group. `lvextend -r -l
  +100%FREE` grew it online to 97G. `build-the-lab-guest.md` now records
  100 GiB on `large_data`, gives the `--scsi0` line a rebuild should run, and
  adds an installer step so the next build gets the whole disk.

- **[#529](https://github.com/Gerrrt/HomeLab/issues/529) confirmed on the
  host; this corrects the entry below, which called the attribute-177
  mapping provisional.** With `smart-state` installed on `Saruman`, the
  first `--print` read both SM863a through the P440ar as `/dev/sda:cciss,2`
  and `cciss,3`, and left out the spindles. Both drives report healthy,
  with 0 reallocated and 0 pending sectors, at 30 and 32 °C. Wear is **6 %
  and 4 % used**, taken from `Wear_Leveling_Count`, so the mapping holds and
  `SmartDriveWearHigh` reads these drives. The drives show 66,090 and
  60,443 power-on hours from their previous life. The collector's comment
  and its Smart Array fixture now carry these readings.

- **[#529](https://github.com/Gerrrt/HomeLab/issues/529): `Saruman`'s SSDs
  get wear readings through `hpsa`.** The iLO and the P440ar report no wear
  for the two SM863a drives. `collect-smart-state.sh` now detects a SCSI host
  whose driver is `hpsa`. It probes `smartctl -d cciss,0..15` through the
  first logical drive and keeps only drives reporting no rotation, labelling
  each `/dev/sda:cciss,N`. The spindles stay with the iLO. Samsung's
  `Wear_Leveling_Count` (177) maps to `homelab_smart_percentage_used` from its
  normalised column, so the existing `SmartDriveWearHigh` reads these drives.
  That mapping is provisional until `--print` on `Saruman` shows the
  attribute. Nine new fixtures cover the Smart Array renderer and discovery
  against a fake `/sys`. `schedule-maintenance.md` no longer says `Saruman`
  takes `patch-state` only. Nothing is on the host yet.

- **[#576](https://github.com/Gerrrt/HomeLab/issues/576): the firewall
  collector now reads `policy_in`, and `PveFirewallPolicyAccept` fires on
  it.** #639's collector header named the gap: with `policy_in: ACCEPT` in
  `cluster.fw`, `pve-firewall status` reads `enabled/running`, `host.fw` can
  keep all four rules, and the whole segment still reaches 8006. Nothing
  read that setting. `collect-pve-firewall-state.sh` now writes
  `homelab_pve_firewall_policy_drop` from the `[OPTIONS]` section, treating
  an unset key as Proxmox's default of DROP. The new rule is critical and
  routed to security like `PveFirewallDisabled`. It fires only while the
  firewall is on, so a firewall that is both off and permissive pages once.
  Its ten minutes cover §4's enable-then-flip, so following the runbook does
  not page.

## 2026-09-22

- **[#570](https://github.com/Gerrrt/HomeLab/issues/570): a hung exporter
  on `smaug` is left to `InstanceDown` and a manual restart, and this is now
  written down.** On 2026-09-19, `media-node-exporter` read `healthy` for
  2 h 40 min while `/metrics` never answered. Docker marks health but never
  restarts on it, so a fix that actually recovers the exporter needs a
  sidecar or a root cron on a host ADR-0040 keeps thin. This was accepted
  instead. The healthcheck comment in `stacks/media/compose.yaml` states
  what `healthy` does and does not mean. `replace-the-nas-disk.md` §1 now
  says to restart the container whatever `docker ps` reports. Only comments
  and documents changed; no configuration did.
- **[#612](https://github.com/Gerrrt/HomeLab/issues/612) and
  [#613](https://github.com/Gerrrt/HomeLab/issues/613): a copy that dies
  no longer poisons the medium for later visits.** `backup-offsite.sh`'s
  `copy_export` now writes the `.sha256` sidecar before the `sync`, where it
  used to write it after. This is the order `copy_set` already used, so a
  medium pulled early can no longer hold an export with no proof beside it.
  That export would have failed the next visit's verify and stopped all
  three kinds. `sets_in` no longer counts a `<stamp>.part` holding a
  `MANIFEST` as a set. Before, such a leftover made `verify_medium` refuse
  its name, and every visit after it was refused until someone deleted it by
  hand. Every copy run and `--prune` now removes `.part` leftovers of any
  stamp, before the room check, so dead bytes stop counting against the next
  copy. There are four new self-test fixtures, and all four fail against the
  previous script. The runbook's error table gains a row for `refusing to
  check a set with an unexpected name`.
- **[#616](https://github.com/Gerrrt/HomeLab/issues/616) `check-versions`
  stops failing on a NAS that runs exactly what the documents say.** TrueNAS
  SCALE's `node_os_info` is its Debian base, so `TrueNAS 25.10` was compared
  against `Debian GNU/Linux 12` every week, and `ScheduledJobFailed` fired
  for three days over it. The fix follows #311's pattern for `Saruman`, in
  two halves. First, `check_versions.py` now has a table of appliance
  products (Proxmox VE and TrueNAS) whose only source is `node_os_info`, and
  skips such a host with the remedy named. The job goes green on merge, and
  the skip clears itself. Second, `scripts/collect-truenas-version.sh` reads
  `/etc/version` (`25.10.7`, read off the host) and writes
  `truenas_version_info` from a root cron job in TrueNAS's UI, the way
  ADR-0047 runs SMART there. It is not pulled over `frodo`'s SSH, which is
  the backup's alone. `build-the-nas.md` §6.7 turns it on. Tested against
  the host as it is: a `--print` run on `smaug` read the real file, and a
  mocked series for 25.10 passed both documents while a mocked 26.04 failed
  both.

- **[#141](https://github.com/Gerrrt/HomeLab/issues/141) Navidrome is
  authored into `stacks/media`, and the issue was wrong twice.** It said no
  new firewall rule would be needed; the `50 → 40` it leaned on is two
  port-scoped passes, `443` and `8096`, and the phones Navidrome serves are on
  Hicks — so another pass, `50 → 10.0.40.30:4533`, is written into
  `build-the-nas.md` §0.5. It said nothing about backup; playlists and play
  counts are music's watch history, so `navidrome-data` joins the archive
  table #140 gave `backup-nas.sh` below, `pending` beside Audiobookshelf's.
  This was written in parallel with #140 and merged after it: both had
  rewritten the pull for more than one archive, and #140's table — with its
  `pending` state, which this one lacked — is the one kept.

  **The pinned image decided three lines.** It has no `/cache`, and a named
  volume mounted there as root kills the process a second after it reports
  ready, so the cache is a `65534`-owned tmpfs. Plugins are off, which keeps
  a `0700` directory out of what the backup user reads. And an admin made
  with `navidrome user create --admin` from the TrueNAS shell closes the web
  form that would otherwise hand the admin to the first visitor — so the
  stack still has no secrets file (#528). Not deployed: the mirror is one
  disk until [#558](https://github.com/Gerrrt/HomeLab/issues/558). The 4533
  pass was created the same day, ahead of it and of Audiobookshelf's 13378,
  so it is the fifth that exists and 13378 will be the sixth; it was read in
  position from `morpheus` with the `igc0.40` tripwire still at zero.

- **[#266](https://github.com/Gerrrt/HomeLab/issues/266) `odin` goes on
  `large_data`, before anyone runs its runbook.** `build-the-soc-guest.md`
  was written before [#527](https://github.com/Gerrrt/HomeLab/issues/527)
  and still created the guest on `local-lvm` — "the same spindles as
  everything else" — while the heaviest writer ADR-0007 names would have been
  the only guest left on them. §1 now creates it on the SSD pool with
  `ssd=1`, rewritten in place because the page has never been run, and
  installs `qemu-guest-agent`, which `alexander`'s build found missing on
  2026-09-20. ADR-0030 gets a dated note: its `refresh_interval` row was
  priced on ~90 IOPS, the pool measured 7,952, and `30s` stays on the
  segment-churn half of the argument. Nothing in `stacks/soc` changes. #266
  still closes on the six agents, behind
  [#414](https://github.com/Gerrrt/HomeLab/issues/414).

- **[#140](https://github.com/Gerrrt/HomeLab/issues/140) Audiobookshelf is
  authored for `stacks/media`, and the issue's one-line firewall claim was
  wrong.** It said no rule beyond #138's 50→40 would be needed; there is no
  such rule, only `443` and `8096` passes, one per port, and the phones are on
  Hicks. So the service brings a fifth pass, `Allow 13378 to smaug`, created
  when it is deployed rather than now.
  [ADR-0050](adr/0050-add-audiobookshelf-to-the-media-tier-behind-a-fifth-hicks-pass.md)
  records that, and records audiobooks only, with podcasts deferred behind a
  read-only library mount. It also records that `scripts/backup-nas.sh`
  pulls a table of archives, not one path, all from one snapshot. Without
  that, the database holding every listener's position would have been
  snapshotted nightly and never left the NAS.

  **Measured on the pinned image before a line was written.** It binds port
  80 by default, which a capability-less non-root process cannot. `/config`
  and `/metadata` don't exist in the image. Its entrypoint is `tini`. The
  database is in rollback-journal mode, not WAL. Idle RSS is 91 MiB. The
  admin reset was proved on a scratch boot rather than described from
  upstream: clear `root`'s hash, sign in blank, and the old password is
  refused.

  **The pull learned to wait for a deploy.** The mirror is degraded (#558),
  and the deploy waits on it. A pull that demanded Audiobookshelf's directory
  would therefore have failed every Saturday's Jellyfin set until then. The
  row is `pending`: skipped by name while its directory is absent, pulled
  strictly once it is present, and flipped to `required` by §6.5's Done
  commit. Verification now reads each set against its own MANIFEST, so the
  two retained Jellyfin-only sets still verify. Both were re-verified with
  the new script, and a bench pull against a fake snapshot tree on `oracle`
  covered all three branches: skipped, refused for a missing sentinel with no
  MANIFEST, and two archives verified.

- **[#455](https://github.com/Gerrrt/HomeLab/issues/455) The off-estate drive
  is bought, and buying it settles less than the row implied.** A WD Elements
  Portable 5 TB, `WDBU6Y0050BBK-WESN`, bus-powered USB 3.2 Gen 1. The second
  row leaves the buy table the same day as the first; README's count goes to
  one. 5 TB against a 2 TB source — Immich's originals plus Paperless's
  documents — so capacity is answered outright rather than sized to today.

  **It was chosen for what it does not have.** ADR-0023 requires the copy be
  encrypted with a key that is *not* the one only the operator holds, and a
  drive's own password is a single-holder secret behind a vendor utility —
  the estate's failure mode moved one shelf away, which is the thing that ADR
  was written about. So vendor encryption was a reason to reject a drive here,
  not to pay for one, and this drive has none.

  **What the purchase does not close.** Both of ADR-0023's conditions are
  open and no drive satisfies either: whose key opens the copy — ADR-0024's
  second recipient or a separate one — and the path being opened once from
  the other person's device, signed into their own account, without the
  operator present. The roadmap entry for #455 is rewritten to say so, because
  "buy the off-estate drive" stopped being what that issue is about the moment
  the drive was bought.

  **Three things the fit checks rather than assumes**, all recorded in
  [`hardware.md`](hardware.md): the drive ships formatted for Windows and the
  filesystem has to suit whoever must read it without the operator; its cable
  is USB 3.0 Micro-B at the drive end, so the cable travels with the drive or
  the drive is a brick at the other address; and a 5 TB 2.5" drive of this
  class is shingled, fine for an archive written in one pass and not fine as a
  live target. **The price is not recorded**, which is the entry's one gap and
  named there rather than left to be noticed.

- **[#442](https://github.com/Gerrrt/HomeLab/issues/442) The estate has a
  remote path, and it reaches the lab and nothing else.** WireGuard terminating
  on `phoenix`, designed by
  [ADR-0042](adr/0042-terminate-the-remote-path-on-the-lab-and-route-it.md) and
  given an endpoint by
  [ADR-0044](adr/0044-answer-the-endpoint-with-dynamic-dns-from-morpheus.md):
  one UDP `rdr` on `morpheus`, the first inbound pass that WAN has ever
  carried, answering at a dynamic DNS record created 2026-09-21. One peer,
  `laptop-01`, pinned to `172.31.0.2/32`. Routed rather than masqueraded, so a
  peer keeps its own address across the jumpbox and a `filterlog` line names
  which device tried — measured, not asserted: 264 packets to Winterfell, 26 to
  CasaBonita and 17 to Hicks were blocked and attributed to `172.31.0.2`, with
  **zero** passed toward the house. `alexander` answered at `ttl=63`, the
  decrement that proves the jumpbox forwarded rather than answered. Sequenced
  behind [#566](https://github.com/Gerrrt/HomeLab/issues/566) deliberately,
  because until `Saruman`'s own firewall was on a peer would have reached the
  hypervisor's login page. ADR-0022's second trigger was spent recording this
  in advance rather than discovering it afterwards, and ADR-0042's two
  residuals still stand: a peer is a credential with no revocation mechanism,
  and the one externally reachable host reports to the store no house alert
  reads. → [runbook](runbooks/open-the-remote-path.md)
- **ADR-0042's forwarding mechanism does not work on Ubuntu 26.04, and it fails
  reporting success.** The ADR scopes forwarding to the tunnel's lifetime by
  putting `sysctl` in wg-quick's `PostUp`/`PostDown`, deliberately rather than
  in `/etc/sysctl.d`. The distribution ships an AppArmor profile whose
  `wg-quick//sysctl` child denies writing `/proc/sys/net/ipv4/ip_forward`, and
  which also denies executing `bash`, so a shell workaround fails too. `sysctl`
  prints the value it did not set and `systemctl` reports the unit started
  cleanly; only `dmesg` carries `apparmor="DENIED"`. **The resulting tunnel
  looks entirely healthy**: the handshake succeeds and the jumpbox itself
  answers, because packets addressed to it need no forwarding — while every
  other lab host is unreachable and not one firewall rule can be exercised. The
  toggle moved to a systemd drop-in, which runs outside that profile and keeps
  the ADR's property intact; the decision is unamended and carries a note.
  Found by the §8 verification failing in a way that looked like success.
- **Four defects in `open-the-remote-path.md` §8, all found by building it.**
  Its positive check pinged `10.0.30.1`, which a peer can never reach because no
  rule passes a `172.31` source to the firewall's own lab address — and because
  that check always failed, it masked the forwarding bug above for an
  afternoon. Its negative checks and leak drill cannot fire at all while the
  client is correctly scoped, since those destinations are not in `AllowedIPs`
  and the packets never enter the tunnel; the drill needs the client
  temporarily widened, which ADR-0042 anticipated when it said the firewall is
  the lock this verification credits. Its `ping -W3` means milliseconds on
  macOS, so every negative check passed instantly without testing anything.
  And `-c1` cannot survive WireGuard re-handshaking after a server restart, so
  a single packet lost inside the client reads as a firewall block. The section
  now proves location from the route table rather than from intention, checks
  counters rather than pings, and says which flags differ per platform.

- **[#599](https://github.com/Gerrrt/HomeLab/issues/599) `smaug`'s memory is
  bought, to 32 GB across all four slots rather than to 32 GB with two spare.**
  Three Samsung `M391A1G43EB1-CPB` — the same 8 GB DDR4-2133 ECC UDIMM the
  machine already carries — $44 each, $147.30 with FedEx 2Day, new from
  Memory.NET with a lifetime warranty on the modules. The row entered the buy
  table on 2026-09-21 and left it on 2026-09-22 by that section's own rule: a
  part in transit is its issue's to track, and the money being spent is what
  moves it to [`hardware.md`](hardware.md).
  README's count goes back to two.

  **The row said "two slots left free" and the purchase did not honour it**,
  which is worth writing down as a decision rather than letting the record
  quietly disagree with the machine. Two 16 GB ECC unbuffered modules were
  $134 to $140 each new — more than three of these — and the 2133 module
  already fitted clocks the set either way, so the matched-set answer was
  cheaper and the speed argument was a wash. What it costs is the upgrade
  path: with four slots occupied, the board's 64 GB ceiling is a replacement
  of all four modules rather than an addition. That trade was named on the
  issue before the money was spent and is named in `hardware.md` now, because
  the second half of that ceiling was never costed and 32 GB is the number
  ADR-0040's workload was sized against.

  Bought the day after the installed module's label was photographed, which is
  what fixed the part number: `PC4-2133P-EE1-11` read off the module, `EE` for
  ECC unbuffered, against this listing's `PC4-17000P-E` for the same thing.
  Nothing in the Compute table changes yet — it reads 8 GB until the modules
  are in the slots, and the arrival checks the thing no listing can answer:
  that three strangers and the incumbent train together at 2133, and that the
  board posts with every slot filled.

## 2026-09-21

- **[#575](https://github.com/Gerrrt/HomeLab/issues/575) Silences have hygiene:
  both carry an owner, and an expiry now warns before it lapses.** Deployed and
  verified via [#587](https://github.com/Gerrrt/HomeLab/pulls/587).
  `SilenceExpiresSoon` and `SilenceWithoutIssue` are loaded and quiet, and
  `make silence-state` renders the collector's series — the remaining silence
  sits 16.96 days out, so the rule should go pending on 2026-10-01. The
  unowned one was re-posted with `amtool silence update`, which keeps the UUID,
  so the three mentions of that id in
  [`replace-the-laptop-cell.md`](runbooks/replace-the-laptop-cell.md) stayed
  true. The parser anchors the issue reference to the start of the comment, and
  a mutation test proves why: both silences cited a closed issue mid-prose, and
  a lenient parser would have called them owned. **An expired silence is
  deliberately not emitted** — Alertmanager holds one for 120 hours and
  Prometheus keeps the series for thirty days, so the history already answers
  "did a page return to a silence that ended", and emitting them would make the
  expiry rule count backwards from every lapsed one. **One step is outstanding
  and was left knowingly:** `sudo make install-timers` needs a password and has
  not run, so the collector has only ever run by hand and its staleness gauge is
  absent rather than stale, which means no `ScheduledJob` rule can fire for it.
- **[#599](https://github.com/Gerrrt/HomeLab/issues/599) Opened: memory for
  `smaug` enters the buy table, and the entry that said nothing was
  outstanding for that box is corrected.** The TS150 was bought on 2026-09-09
  as a bare NAS and read off the board on 2026-09-15 as **8192 MB in one of
  four slots** — one Samsung `M391A1G43EB1-CPBQ`, 8 GB 2Rx8 PC4-2133P, ECC
  unbuffered. Since then it has taken the mirror `erebor` (2026-09-18) and
  Jellyfin with Quick Sync (2026-09-19), and neither was weighed against that
  DIMM when the box was specced. The board holds 64 GB across four DDR4
  UDIMMs at 2133 or 2400 ([Lenovo Press LP0625](https://lenovopress.lenovo.com/lp0625-ts150-intel-xeon-e3-1200-v5-v6-core-i3-pentium-celeron-g-series)),
  so this is an add and not a replace, and the part has to be ECC
  **unbuffered** — `hardware.md` recorded that constraint on the day it read
  the stick, which is the reason this purchase needed no research to specify.
  What is decided is the type, 32 GB, and two slots left free; the vendor and
  whether the 2133 stick stays fitted are chosen on cost and recorded in
  [`hardware.md`](hardware.md) then. **It is an upgrade and says so** — not
  the consumable exception, and not inside `roadmap.md`'s prohibition, which
  names `prometheus`, `oracle` and Wazuh and does not name this machine.
  README's count moves to three, which `check_buy_list` asserts against the
  table rather than against this sentence.

- **[#85](https://github.com/Gerrrt/HomeLab/issues/85) Closed: both devices
  ADR-0036 names are on SNMPv3 authPriv, and neither answers a community.**
  SNMPv1 went off on the UPS card the same day its poll moved, and
  `snmp-verify.sh --old` reported its former community `rejected` — the
  check that proves it, because that probe is v2c whatever the device speaks
  now. The confirming verify afterwards is green, as is the whole fleet.
  The estate is mixed on purpose and the documents say which is which: the
  firewall stays on v2c because bsnmpd is the only daemon that serves the pf
  MIB, the switch until [#444](https://github.com/Gerrrt/HomeLab/issues/444)
  replaces it, and both of those polls ride on Winterfell.

  **What v3 costs, measured on the card rather than assumed** — the walk is
  58 varbinds, so one engine-discovery round trip is the whole difference:
  0.038 s over the ten minutes after the switchover against 0.031 s over the
  24 hours before it. Two transients, both explained rather than left in the
  average: the first v3 scrape took 0.188 s, and one scrape took 10.0 s at
  the moment SNMPv1 was switched off, which is the NMC restarting its network
  interface on save exactly as the runbook warns. The next scrape was 0.041 s
  and `up` never dropped. On the iLO the same measurement was 12.09 s against
  12.05 s.

- **[#85](https://github.com/Gerrrt/HomeLab/issues/85) `mjolnir` is polled
  over SNMPv3 too, and the UPS shutdown runbook was waiting on a key name
  that never existed.** The card's profile was created on 2026-09-20 beside
  the iLO's — `prometheus`, SHA, AES, an access-control entry for
  `10.0.99.20` and nothing else — and `auth_apc` became the v3 block today,
  verified against the live card before the exporter switched. Both devices
  ADR-0036 names are now encrypted; the firewall and the switch stay on v2c
  for the reasons it gives, and both of those polls ride on Winterfell. The
  card's SNMPv1 is still enabled, so §4.5 is what is left and the issue is
  still open.

  Moving it found two things. The
  [shutdown runbook](runbooks/shut-down-on-the-ups.md), written while the
  card was still on v2c, named the v3 keys `SNMP_AUTHPASS_MJOLNIR` /
  `SNMP_PRIVPASS_MJOLNIR` — names that have never existed, because every
  tool derives them from the auth label, `auth_apc`, and not from the device.
  Someone building the NUT server would have searched SOPS for a key that is
  not there. And §4.5 gained the check
  [ADR-0049](adr/0049-shut-down-on-the-ups-from-a-nut-server-on-the-firewall.md)
  asked it for: anything else holding the device's community moves before v1
  goes off, because a consumer left on v2c is what keeps v2c enabled, and it
  fails silently — the exporter stays green throughout. That consumer does
  not exist yet here, so there was nothing to move.
  → [runbook §4](runbooks/rotate-snmp-community.md#4-move-a-device-to-snmpv3)

## 2026-09-20

- **[#566](https://github.com/Gerrrt/HomeLab/issues/566) `Saruman`'s Proxmox
  firewall is on, and ADR-0014's rule is true for the first time.** The rule
  existed only in a runbook. Enabling it found a second thing: Proxmox had been
  admitting the whole segment through a `management` set derived from the
  node's own subnet, so narrowing `local_network` is what makes the ADR true
  rather than the switch alone.
  [#576](https://github.com/Gerrrt/HomeLab/issues/576) is the gauge and the
  rule that keep it on.
- **[#483](https://github.com/Gerrrt/HomeLab/issues/483) `smaug`'s SMART
  arrives, and its patch state is declined on the record.**
  [ADR-0047](adr/0047-collect-smaug-smart-through-a-root-cron-and-the-textfile-collector.md)
  puts SMART under the scrape by a root cron job on the host and the textfile
  collector; patch state is declined for an appliance rather than left as a
  silent gap. The boot disk's reallocated count is a confirmed baseline. So the
  cost ADR-0016's scrape-don't-push reversal carried is now the logs alone
  ([#255](https://github.com/Gerrrt/HomeLab/issues/255)), not SMART and patch
  state with them.
- **[#574](https://github.com/Gerrrt/HomeLab/issues/574) Decided: the estate
  shuts down on `mjolnir`'s signal from a NUT server on the firewall.**
  [ADR-0049](adr/0049-shut-down-on-the-ups-from-a-nut-server-on-the-firewall.md),
  not built. The issue found that nothing subscribed to the card for the one
  thing a UPS is for, and that no document said what powers `smaug` — read at
  the rack, it is the PDU by a long cord to the media room, so it is on the UPS
  with `morpheus`, `Saruman` and `neo`, and `hardware.md` now carries a
  *Powered by* column. It costs no purchase and no new path: the pfSense NUT
  package has been installed since 2026-08-20 and never configured, the
  firewall reaches the card with no rule, and both subscribers already reach
  their gateway on 3493 under the catch-all — the two pass/block pairs
  *narrow* that to one host per segment. The S3520's unsafe-shutdown counter
  measures any cut the sequence misses, and
  `SmartDriveUnsafeShutdownsGrowing` reads it over ADR-0047's cron job.
- **[#573](https://github.com/Gerrrt/HomeLab/issues/573) Decided: the backup
  sets ride with the second age recipient.**
  [ADR-0048](adr/0048-carry-the-estates-backup-sets-with-the-second-recipient.md).
  The newest set of each kind goes on the medium holding the second recipient,
  carried by `make backup-offsite` on the ninety-day visit that medium already
  owes, re-verified and hashed there, and nagged by `OffsiteCopyStale` past
  ninety days. Everything that can be built is; the one thing that cannot is
  the visit, so `ScheduledJobNeverRan` names the job, which is the honest
  state. This retires the "off-host is not offsite" residual that #92 and the
  volume sets had carried since 2026-09-19: it is owned now rather than
  accepted.
- **[#85](https://github.com/Gerrrt/HomeLab/issues/85) `shiva` is polled over
  SNMPv3.** The user exists on the iLO, `auth_ilo` is the v3 block,
  *SNMPv1 Request* is off, and the iLO refuses its own former community over
  v2c — the whole of §4 including §4.5, proved with `--old` and recorded on
  the issue. The v3 discovery round trip cost nothing measurable: 12.09 s
  averaged over the hour after the move against 12.05 s over the day before
  it. `mjolnir` is next, same procedure, device first. The MokerLink's UI is not
  checked for a v3 user page after all: it stays on v2c until
  [#444](https://github.com/Gerrrt/HomeLab/issues/444) replaces it, and
  [ADR-0041](adr/0041-run-the-crs326-on-routeros-and-keep-neo-and-its-switch-lan.md)
  commissions the CRS326 with an authPriv user by the same runbook.
  → [runbook §4](runbooks/rotate-snmp-community.md#4-move-a-device-to-snmpv3)

**2026-09-20: the SSD pair is measured and carrying `alexander`.** What the
paragraph above called not finished is: logical drive 2 on 2026-09-19,
`ssacli` on the host that evening, both arrays measured at 4 KiB queue depth
1 — the 7.2K mirror 741 IOPS, the SSD mirror 7,952 — and the lab guest moved
across and rebooted from flash on 2026-09-20.
[#527](https://github.com/Gerrrt/HomeLab/issues/527) closed on it; the
numbers are in [`hardware.md`](hardware.md) and the reasoning that used the
old number carries dated notes. Nothing here was bought.

- **[#95](https://github.com/Gerrrt/HomeLab/issues/95) Plan and build the NAS on
  VLAN 40.** [ADR-0016](adr/0016-open-casabonita-inward-and-keep-it-terminal-outward.md)
  answers the four questions #95 raised. **The box is bought**, 2026-09-09,
  tracked under [#413](https://github.com/Gerrrt/HomeLab/issues/413) since #95
  closed on the decision: a Lenovo ThinkServer TS150 — Xeon E3-1225 v6, 8 GB
  ECC, four 3.5" bays, no drives, no OS. Not the "quiet N100-class" chassis the
  ADRs pictured, and the difference is worth stating rather than smoothing: a
  73 W desktop Xeon in a tower against a 6 W part in a shoebox, so it draws and
  makes more, and it will not rack. What it has that an N100 box does not is
  ECC memory under a ZFS mirror, four real bays, and a Kaby Lake iGPU whose
  Quick Sync is what #138's transcoding needs. The drives were bought on
  2026-09-11 — two Seagate Exos X20 18 TB, chosen on cost per terabyte per
  the ADR — and the boot disk with them, an Intel DC S3520 240 GB, with the
  bracket and the tape that carry it in the optical bay bought the same day.
  This paragraph said a bracket was the only thing left to buy, which had not
  been true since 2026-09-11. **The box landed 2026-09-15**, and the boot disk,
  the bracket and the tape with it. The
  OS is decided, and **it is TrueNAS, not Ubuntu Server** — this line said the
  opposite until 2026-09-15, when the operator said aloud what was about to be
  installed and it turned out ADR-0016 had decided against the only OS ever
  intended for this box
  ([ADR-0040](adr/0040-run-truenas-on-smaug-and-keep-the-media-stack-in-this-repository.md)).
  The media stack stays in this repository either way, as a compose file
  TrueNAS launches rather than catalogue apps, so Dependabot and the image-pin
  check keep reaching it; what leaves CI's reach is the pool and share layout.
  **The host is built and the pool is not** — this paragraph said "nothing is
  configured" until 2026-09-16, and on that day
  [`build-the-nas.md`](runbooks/build-the-nas.md) §0 was completed end to end:
  the BIOS flashed, AMT found on Intel's factory-default credential and
  unprovisioned, the optical drive swapped for the boot SSD and its SMART read
  **before** the install, TrueNAS 25.10 installed, the static and the Kea
  reservation both set, and the inbound rules created and verified. **The
  drives landed 2026-09-18**, both at zero hours by the FARM log and not only
  by SMART, and the rest followed: the mirror `erebor`, its two datasets, the
  household share `media`, and the stack running under TrueNAS's Docker with
  the scrape live on 2026-09-19. **ADR-0040's reopen condition is closed**:
  the render node reaches the container, the process carries the render
  group, and a forced transcode ran through VAAPI and `h264_qsv` at about
  five times real time the same day. The stack stays on this host.
  Reading the enforced ruleset first changed two of the answers, and both were
  borne out when the rules were created. **50→40 is not simply a rule to add**:
  Hicks and Winterfell each carry an explicit *Block access to
  CasaBonita* above their catch-all, so the pass has to be ordered in front of a
  deny, and one appended where new rules naturally land would match nothing —
  the same fault ADR-0013 found in *Allow Hicks access to ImaginationLAN*. That
  is why position was verified from `morpheus` with `pfctl` rather than from
  the web UI, where an appended rule looks present while matching nothing. And
  **one rule is not enough**: every other host in the estate is monitored and
  backed up by pushing, so a NAS built like the others would have its Alloy
  agent initiating 40→99, the first upward path in the estate and the end of the
  property ADR-0008 claims to keep. The ADR reverses the direction instead —
  scraped rather than Alloy pushing, the metadata backup pulled
  by `prometheus` rather than sent — which costs the NAS its logs, because Loki
  has no pull and its ingest is unauthenticated, and costs it its SMART and its
  patch state for the same reason
  ([#255](https://github.com/Gerrrt/HomeLab/issues/255),
  [#483](https://github.com/Gerrrt/HomeLab/issues/483)). ADR-0016 wrote down
  three rules, all inbound, all host- and port-scoped, and deliberately did not
  create them: a `pass` to an address with nothing behind it is a rule nobody
  can test. **Four exist since 2026-09-16**, because the Hicks pass is split
  into two rather than carrying a port list, and Hicks reaches `443` and not
  the `22` that ADR-0016's table names — that port assumed a box administered
  over SSH, which was an operating-system decision inside a firewall table, and
  ADR-0040 carries the correction against its own text. Port 22 survives on the
  Winterfell rule and was **inert** until 2026-09-19, when
  [`build-the-nas.md`](runbooks/build-the-nas.md) §6.2 switched SSH on for
  the backup pull — decided by
  [ADR-0045](adr/0045-pull-jellyfins-state-from-a-snapshot-over-ssh.md),
  built under [#484](https://github.com/Gerrrt/HomeLab/issues/484), and
  deployed by hand on `smaug`, where nothing pulls from `main`; the first set
  landed on 2026-09-20. The scrape target is
  **`node_exporter` on `9100`**, settled by
  [#256](https://github.com/Gerrrt/HomeLab/issues/256) on 2026-09-17 — the pass
  that exists and a dashboard built entirely on `node_*` series, against an
  alternative the repository had never measured and which would have cost a
  fifth rule. The job and the target file are written, and the target has been
  live since 2026-09-19 (#522); #256 closed on it the same day. Terminal survives
  in the direction that carries it — CasaBonita stopped being terminal inbound
  on 2026-09-16 and stays terminal outbound, with #223's tripwire untouched and
  reading zero packets. Capacity buys a
  four-bay chassis with two bays filled, because the bay count is the half that
  cannot be changed later and the library's size is a number nobody has; the
  two filled trays have held the Exos pair since 2026-09-19, and `erebor` is
  their mirror. **One of them faulted on 2026-09-19**, a day in, with the
  exporter hung ahead of it and nothing yet pulling `erebor/apps` off the
  box; [#558](https://github.com/Gerrrt/HomeLab/issues/558) carries the
  swap, the return, and the rule that now reads pool state.
  → [runbook](runbooks/replace-the-nas-disk.md)

- **[#101](https://github.com/Gerrrt/HomeLab/issues/101) Build ADR-0007's
  defended estate on `Saruman`** — a Windows domain, Wazuh, Velociraptor, PBS
  and a second observability stack. The umbrella. The observability half is
  built and the security half is decided but not yet racked; the work is split
  seven ways, which is what moved it out of *Decided but not built* below.
  [ADR-0020](adr/0020-run-the-lab-stack-in-a-guest-with-its-own-prometheus.md)
  answered the two questions ADR-0007 left open, and both of them blocked the
  first line of work. `stacks/lab/` runs in a **guest**, not on the hypervisor:
  `Saruman` is the one host in the estate that must not run Docker, because
  ADR-0014 leans on its own firewall and Docker rewrites iptables — which is
  why #88 deployed the native `.deb` there rather than a container. And the
  stack carries its own **Prometheus**: ADR-0007 named three services while
  saying in the same sentence that `config.alloy` is reused with only the two
  `*_URL` variables changed, and that file has two sinks, so a lab without a
  Prometheus points the second one at `10.0.99.20` and inverts the isolation
  the ADR exists for.
  [#264](https://github.com/Gerrrt/HomeLab/issues/264) is built **and
  running**: `stacks/lab/` is deployed on `alexander`
  ([#262](https://github.com/Gerrrt/HomeLab/issues/262), 2026-09-05), the guest
  on `Saruman` that ADR-0020 called for. Four services, its own age key, its own
  leaf from the estate's CA, and three Loki log sources confirmed on the host —
  the check the Ubuntu-over-Debian decision exists for.
  → [runbook](runbooks/build-the-lab-guest.md) Building it made the tooling stack-aware
  (`render-config.sh` derives its required keys per stack rather than demanding
  the estate's ten, `reload-config.sh` skips services a stack does not declare,
  `bootstrap.sh` refuses to give one age key both stacks) and gave `.sops.yaml`
  the lab rule ADR-0020 asked for. [#263](https://github.com/Gerrrt/HomeLab/issues/263)
  followed it: `scripts/stacks.sh` is now the single definition of what a stack
  is, and `validate.sh`, `ci.yml`, `pin-digests.sh` and the Python checkers all
  read it instead of carrying `stacks/observability`. Both stacks are checked,
  each line says which, and a directory under `stacks/` with no compose.yaml
  fails rather than being skipped — a stack nothing checks being the defect the
  list exists to prevent. Two guards got stronger on the way: rules without
  `promtool` unit tests are now a failure rather than an absence nobody
  measured (#63), and the reload/ABSENT_BINARIES cross-checks gained a
  cross-stack mode, because "not in this compose file" stopped meaning "in no
  stack at all" the moment there were two.
  [#265](https://github.com/Gerrrt/HomeLab/issues/265) decided the domain and
  closed on the decision; [#414](https://github.com/Gerrrt/HomeLab/issues/414)
  is the build, and it is what everything else is pointed at — **not built**
  as of 2026-09-09: six VMs, the runbook's eleven sections, evenings at
  `Saruman` from a Hicks workstation, nothing to buy until the endpoints. It is
  sized by
  [ADR-0029](adr/0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md)
  rather than by taste: six guests on the `.50` decade, because NTLM relay needs
  a destination that is not the origin and, since Windows 11 24H2 requires
  inbound SMB signing where Server 2025 does not, the only relayable host in a
  DC-plus-workstations domain is the DC itself. The servers run continuously and
  the endpoints per session, because a 7.2K mirror serves about ninety random
  write IOPS and six idle Windows guests would be most of them — the number
  #418's SSDs were bought against, and the one their *fit* re-derived on
  2026-09-20: the mirror does **741** random write IOPS at queue depth 1, not
  ninety, because the controller cache the derivation assumed absent is
  present, and the SSD pair does **7,952** — so the six guests go on
  `large_data`, and continuous-versus-per-session is a choice this build
  makes for its own reasons, not one the array makes for it. ADR-0029's
  duty cycle stands as written under a dated note; what it costs #266 to
  run the endpoints continuously is now a question, not a constraint.
  Three things
  that ADR left explicit because they fail quietly: the DC takes its clock from
  the gateway, not `time.windows.com` — ADR-0014 named that failure and did not
  fix it, and the alert reads the *sync source* rather than the offset, because
  the offset reads zero for exactly the case where w32time has fallen back to
  the CMOS clock; the domain answers its own names inward only, with no
  delegation on Unbound, which is the one documented exception to ADR-0010's
  "clients receive the gateway as their only resolver"; and the domain is
  **scraped, not published**, reversing four comments in `stacks/lab` that
  expected the `ports:` block to open here — an unauthenticated remote-write
  receiver on the segment that exists to hold attackers hands a delete-series
  API to the thing it is meant to be recording.
  [#266](https://github.com/Gerrrt/HomeLab/issues/266) Wazuh and
  [#267](https://github.com/Gerrrt/HomeLab/issues/267) Velociraptor are one
  decision, and
  [ADR-0030](adr/0030-give-the-security-tooling-its-own-guest-and-its-own-stack.md)
  makes it: both in `stacks/soc/` on `odin`, a second guest, because
  `alexander` is 8 GiB and Wazuh's stated minimums are six before the dashboard
  — and because a second host means a second directory under `stacks/`, which is
  what ADR-0004 says rather than something it forbids. It also corrects #266's
  own premise. Six agents make about 21 GB of alerts a quarter, which the disks
  do not notice; what runs out is heap-per-shard, at OpenSearch's
  twenty-five-shards-per-GiB against one daily index each, so retention is
  thirty days because that is what a 2 GiB heap buys. `stacks/soc/` was
  authored and CI-validated in #434 on 2026-09-10, ahead of `odin` the way
  `stacks/lab` was ahead of `alexander`; what it cannot do
  before #414 is say anything, because an agentless Wazuh has nothing to
  report.
  [#268](https://github.com/Gerrrt/HomeLab/issues/268) PBS was **decided and
  deferred** by
  [ADR-0027](adr/0027-defer-proxmox-backup-server-until-there-is-somewhere-to-send-it.md):
  a hypervisor backing up its own guests to itself is not a backup, `smaug`
  did not exist, and PVE already does the snapshots the local-only answer needs
  — so PBS would add a service for a capability that exists. That deferral
  named its own trigger — *"PBS follows the NAS answering on `10.0.40.30`, not
  the box arriving"* — and **the trigger has fired**: `smaug` has held that
  address since 2026-09-16. This paragraph said the trigger had moved from a
  purchase to a build, which was right, and then the build happened.
  The blocker cleared on 2026-09-19 as well: `erebor` is ONLINE, so there is
  somewhere to send it. What is left is that ADR-0027's sync job was designed against
  a Linux host rather than TrueNAS — on TrueNAS it is PBS in a VM or a change
  to an NFS/SMB datastore, which are not the same answer.
  [#485](https://github.com/Gerrrt/HomeLab/issues/485) carries the re-read,
  because a fired trigger whose tracker closed on the decision is how an
  accepted ADR quietly becomes a rejected one. The lab has **revert and not
  backup** until it lands, and the ADR names what gets backed up when it does —
  which is also why ADR-0029 gives PBS no disk on this pool: there is nothing
  to give it yet, and that stops being true on the day this is built. Liveness
  stays where it already was, with
  [#257](https://github.com/Gerrrt/HomeLab/issues/257): ADR-0020 decides only
  that no Alertmanager goes *inside* the stack, and the lab is otherwise being
  built to go quiet.

- **[#418](https://github.com/Gerrrt/HomeLab/issues/418) Fit the two SSDs in
  `Saruman`, and [#527](https://github.com/Gerrrt/HomeLab/issues/527) do
  everything the fit left.** Two Samsung SM863a 960 GB SATA enterprise
  drives, bought 2026-09-09, delivered 2026-09-11, fitted 2026-09-18, and
  **since 2026-09-19 logical drive 2 with the thin pool `large_data` on it,
  measured and carrying `alexander` since 2026-09-20**. #418 closed at the
  bays; #527 carried steps 5–11 of the runbook and closed on the numbers.
  ADR-0007's constraint — "the
  fleet is sized against spindles, not RAM" — became a number in ADR-0029,
  about ninety random write IOPS for the whole machine, and that number sized
  the lab domain's duty cycle and #266's indexer. The SSDs raise the ceiling.

  **Two of the three questions the issue left to the fit are now answered, and
  the one that matters is not.** The layout is decided: the SSDs become a
  *second* logical drive on the P440ar, RAID 1, Smart Array managed, with the
  7.2K mirror keeping Proxmox, the ISOs and the backups. That is the smaller
  change, it keeps a spindle for the things that do not need IOPS, and it
  leaves `IloDrivePredictiveFailure`, `IloDriveSmartUnreadable` and the
  `replaceDriveSSDWearOut(4)` state reading `cpqida.mib` exactly as they do
  today — so #351's decision to skip `smart-state` on this host stays right
  rather than needing re-checking. #76's cache is **read and handed over, not
  changed**: `modify cacheratio=` is controller-wide and would land on the
  array holding every guest, so the runbook takes the `ssacli` reading nobody
  has ever taken on this machine and #76 owns what to do about it.

  **The trays blocked it for a day, the fit stopped at the bays, and the
  array came the day after.** A Gen9 bay holds a drive only in a SmartDrive
  carrier; two `651687-001` were bought 2026-09-11, had not arrived on the
  morning of 2026-09-17, and were in the chassis with a drive in each by
  20:11 UTC on 2026-09-18 — both drives present, `Bay 3` and `Bay 4`,
  different serials, solid-state, SMART `ok`, `notConfigured`, and nothing
  alerted. Three predictions were wrong on the day and are corrected in the
  runbook — the iLO names the drive `SAMSUNG` and not by part number, the
  walk did not get slower, and the serials were read back through the iLO
  rather than off the labels first; the label check was then not done, and
  the window for it closed with the array. On 2026-09-19 the drives became
  **logical drive 2** — RAID 1, `915683` MB, index `2` as predicted, `ok`
  from the first scrape with no sync the iLO ever showed — made through the
  offline Smart Storage Administrator, the runbook's path 3, because `ssacli`
  is still not on the host and neither way of getting it there was tried.
  The thin pool on it is **`large_data`**, made that afternoon; the runbook's
  `ssd` is renamed throughout. Two things that path cost: the controller has
  still never been read from the host, so the cache reading #76 has waited on
  since 2026-09-02 is still owed and needs `ssacli` or a second SSA session;
  and the session was a fourteen-and-a-half-hour power-off rather than the
  twenty-minute reboot the runbook priced, so `RemoteWriteJobStale`,
  `GuestStateStopped` and `PatchStateStopped` all fired with nothing silenced,
  which the runbook now says how to avoid. One reading is worse than hoped
  and is now confirmed: the wear and endurance columns are blank on both SSDs
  **with the drives configured**, as they are on the HDDs, so wear monitoring
  on the newest drives in the estate needs `smartctl` through the `hpsa`
  path — [#529](https://github.com/Gerrrt/HomeLab/issues/529), filed against
  exactly that condition, is no longer gated on anything. A thin pool is also
  not a filesystem, so `HostDiskCritical` cannot see `large_data` fill;
  [#538](https://github.com/Gerrrt/HomeLab/issues/538) is that blind spot,
  opened while the pool was still empty.

  **The rest ran on the evening of 2026-09-19 and the small hours of
  2026-09-20, and the number the purchase was for is measured.** `ssacli`
  went on through path 1 after all — HPE publishes a `trixie` suite, which
  the runbook had said it did not — and read the controller for the first
  time from the host: `Cache Ratio: 10% Read / 90% Write`, battery-backed,
  LD 1 `Caching: Enabled`. That is #76's answer, and it is **(a)**: the iLO's
  cache columns are not populated on this hardware, the ratio was set all
  along, and the change #76 would have owned does not exist. The spinners
  are SATA, not SAS, which `hardware.md` now says. The SSD array is on Smart
  Path, which excludes the controller cache and is the controller's design
  point for it. Then fio at 4 KiB, queue depth 1, on a thin volume in each
  pool: **the 7.2K mirror does 741 IOPS** idle and 734 with the guest live —
  nine times ADR-0029's derived 83, because the derivation assumed no write
  cache and there is one — and 712 at queue depth 32, so ~700 is the array's
  sustained rate; **the SSD mirror does 7,952** at queue depth 1 and 51,600
  at queue depth 32. `alexander`'s 100 GiB disk mirrored across online in
  7 min 28 s, `ssd=1` went on, and the guest rebooted from flash at about
  02:58 UTC. No silence was created or needed for any of it. Two things the
  run cost are in the runbook: a capitalised pool name that had fio
  benchmark RAM for a block, and a guest built with `--agent enabled=1` and
  no agent installed. ADR-0029, ADR-0007 and ADR-0017 carry dated notes
  rather than edits — ADR-0001 makes them immutable — and the #414 paragraph
  above says what the number now is.
  → [runbook](runbooks/fit-the-saruman-ssds.md)

- **[#436](https://github.com/Gerrrt/HomeLab/issues/436) Build a deployment
  jumpbox on ImaginationLAN, and decide where the CA lives.** Decided by
  [ADR-0043](adr/0043-keep-the-ca-on-prometheus-and-build-phoenix-as-the-deployment-host.md);
  the guest was built 2026-09-20. The host is `phoenix`, `10.0.30.70`, a guest on
  `Saruman` that holds the estate's first Proxmox API credential and the SSH
  key the toolchain will inject into what it builds — the prerequisite for
  the Packer, OpenTofu and Ansible issues, which today have nowhere to run
  from. The CA question the issue carried was answered by reading the root
  first: the issue's premise — that the tier's step-ca already sits beneath
  the estate's CA — is the sentence ADR-0037 retracted, and the estate's
  root is `pathlen:0`, so the only question was where one key file sits. It
  stays on `prometheus`, because the host that holds credentials for every
  other host must not also hold the key every other host trusts, and
  because VLAN 30 is the segment ADR-0014 built to hold attackers. Two things
  the issue did not count: the Proxmox firewall on `Saruman` admits `8006`
  from Hicks only, so the build widens ADR-0014's rule by one address on one
  port, recorded as a marked amendment there and on ADR-0039; and
  `certificates/ca-key.pem` has no backup or custody story at all, unlike
  the age key and the tier's root — found, named in the ADR with what the
  answer is not, and carried by
  [#496](https://github.com/Gerrrt/HomeLab/issues/496) — delivered on
  2026-09-19 as a proved offline copy and `CaKeyBackupUnproven`
  (→ [runbook](runbooks/back-up-the-ca-key.md)). The same host is
  where [ADR-0042](adr/0042-terminate-the-remote-path-on-the-lab-and-route-it.md)
  terminates the remote path; that ADR left the `8006` question to this issue,
  and it is taken here.
  → [runbook](runbooks/build-the-jumpbox.md)

- **[#527](https://github.com/Gerrrt/HomeLab/issues/527) `Saruman`'s
      SSDs measured, cached-or-not settled, and `alexander` moved onto them.**
      2026-09-20. Steps 2, 3, 6, 8, 9, 10 and 11 of the fit runbook, run from
      the Mac between 22:50 UTC on 2026-09-19 and 03:03 UTC on 2026-09-20.
      `ssacli 6.60` installed from HPE's `trixie` suite in one `apt-get`
      (path 1; the runbook had believed no such suite existed). The
      controller, read from the host for the first time: `Cache Ratio: 10%
      Read / 90% Write`, `1.8` GB battery-backed, LD 1 `Caching: Enabled`, LD 2
      on Smart Path with caching refused for that reason — so #76's reading
      is branch (a), the iLO's cache columns are blind on this hardware, and
      no rule may be written on them. Both spinners `Interface Type: SATA`.
      fio, 4 KiB random write at queue depth 1 on a thin volume per pool: HDD
      mirror **741** IOPS idle (734 loaded; 712 at queue depth 32), SSD mirror
      **7,952** (51,600 at queue depth 32). `alexander`'s 100 GiB disk moved
      online in 7 min 28 s, `unused0` removed after the guest answered,
      `ssd=1`, rebooted: `ROTA 0`. No silence created; none needed. Two
      costs: `Large_data` for `large_data` had fio write 8 GB into devtmpfs
      and report RAM's numbers for a block, and `qemu-guest-agent` was never
      installed in the guest, so `qm reboot` needed it first. `hardware.md`
      carries the numbers and loses the word SAS; ADR-0029, ADR-0007 and
      ADR-0017 carry dated notes; the #414 paragraph says what the number is
      now. → [runbook](runbooks/fit-the-saruman-ssds.md)

## 2026-09-19

**2026-09-18: the cell is fitted, and the issue stayed open.** The A1437 went
into `prometheus` the day it was delivered; the host was down from 14:53 to
about 18:12 UTC. The new pack reads `charge_full` 6.889 Ah of 6.8 Ah design at
one cycle, and both of its design figures differ from the old pack's — an
aftermarket cell reports its own, which is the only proof of a changed part on
a machine that exports no serial number. **The buy table does not move**: the
cell left it on 2026-09-13, and fitting is not buying. What was still owed was
the mains pull on the charged pack and the runtime it measures; that ran on
2026-09-19 — 2.72 Ah/h, about 2.5 hours from full — and
[#454](https://github.com/Gerrrt/HomeLab/issues/454) closed on it, with its
*Done* entry below.

**2026-09-19: the second cell is identified and enters the list.** `oracle`'s
pack is a Dell M5Y1K — 14.8 V, 40 Wh, four cells, the latched pack the
Inspiron 15-3565 takes — read off the machine's own `model_name` rather than
off a listing, and recorded in [`hardware.md`](hardware.md) before any money
is spent, which is the order
[#531](https://github.com/Gerrrt/HomeLab/issues/531) asks for. The table goes
from two rows to three, and the row is the same consumable exception the
A1437 was: this cell reads 72 % of design, `HostBatteryHealthLow` has fired
for it since 2026-09-14, and it sits under a silence that expires 2026-10-08 —
the date that makes it *now* rather than *later*. Second in line stays
second: `prometheus`'s was bought first because that host dying is the estate
going blind. What closes #531 is not the cell landing but the fit and the
test after it, as with #454, and the silence deleted rather than left to
expire.

**2026-09-19, later the same day: the second cell is bought.** The M5Y1K for
`oracle`, from the listing recorded in [`hardware.md`](hardware.md), sold as
genuine Dell and recorded as the listing's claim until the pack is in hand.
The row leaves the table the day it joined it — three rows back to two, and
neither of them a part again: two licences and a drive kept at another
address. What closes [#531](https://github.com/Gerrrt/HomeLab/issues/531) is
unchanged: the fit, step 8's mains pull, and the silence deleted.

**The one exception, and it narrows this line rather than reversing it:** a
**consumable whose failure is a safety or availability event** is not an
upgrade. `prometheus`'s battery is the worked example
([#454](https://github.com/Gerrrt/HomeLab/issues/454)) — the estate's
mains-cut path depends on it, `host.rules.yaml` has measured it since
2026-09-12 — 94 % of design after 108 cycles, on the cell that was there then —
and the failure mode of a thirteen-year-old cell is a fire on a shelf. **That
cell was bought 2026-09-13 and fitted 2026-09-18**, so this is the exception
being exercised rather than restated; the new pack reads 101 % of its design
capacity at one cycle, and the runtime it was bought for was measured on 2026-09-19: about 2.5 hours from full at the stack's load. `oracle` has the same kind of cell and it measures
worse, 72 %, so `HostBatteryHealthLow` fires for it first; it stays second in
line only because `prometheus` is the host whose death is the estate going
blind. The cell for `prometheus` was bought on 2026-09-13, and `oracle`'s on
2026-09-19, the day it was identified
([#531](https://github.com/Gerrrt/HomeLab/issues/531)); nothing else about
either machine is.

- **[#67](https://github.com/Gerrrt/HomeLab/issues/67)** No dead man's switch on
  the notification path — a 200 into a dead topic is a successful notification.
  The awkward half of it — the watcher has to be somewhere other than this
  host — is answered: [ADR-0015](adr/0015-give-oracle-the-off-host-jobs.md)
  puts it on `oracle`. What that buys is bounded, and the ADR says so: it
  catches a silently dead notification path, and it cannot report a mains cut,
  because the switch between the two laptops has no battery (#110).

  **That last clause has been stale since 2026-09-08 and is corrected rather
  than swapped.** The switch was racked in U4 on UPS power by
  [#110](https://github.com/Gerrrt/HomeLab/issues/110), and each laptop rides a
  cut on its own cell — measured since 2026-09-12 and, on `prometheus`, replaced
  on 2026-09-18 ([#454](https://github.com/Gerrrt/HomeLab/issues/454)). So the
  off-host check *can* report a mains cut, for exactly as long as `prometheus`
  stays up on its cell — about 2.5 hours from full, measured on 2026-09-19
  ([#454](https://github.com/Gerrrt/HomeLab/issues/454)).

- **[#92](https://github.com/Gerrrt/HomeLab/issues/92) Rehearse the firewall
  restore on `trinity`.** Retitled 2026-09-19 — it used to read *Get the
  firewall backup off `prometheus`, and buy a spare ProDesk*; the copy is done
  and the buy was withdrawn by ADR-0034. Half done. Since 2026-09-03
  `make backup-firewall` copies every export to `oracle` — ciphertext only, the
  key stays here — and exits non-zero if it cannot, so the nightly job's metric
  says "stopped leaving this host" rather than "fine". Off-host, not offsite:
  both laptops share a shelf and a roof, and nothing copies anywhere a fire
  would not reach. The copy needs a one-time key exchange between the two
  laptops before its first run can succeed, and fails on purpose until then.
  That copy shipped defaulting to the wrong account — `robo@10.0.99.30`, where
  the login is `atropos` — so every nightly run would have failed on
  `Permission denied` from the first one, the local export written and verified
  and the copy step dead. It was invisible for a day only because the checkout
  the timer runs from was behind the commit that added it, which is its own
  lesson: a default nobody has executed is a guess. Retention landed with the
  fix, because until then both sides kept every export ever taken, nightly,
  forever; `FW_KEEP` (default thirty, and deliberately not `KEEP`, which
  `make backup` already owns in the shared environment file) bounds each side,
  never evicts the newest, never touches a file the script did not write, and
  clears the `.part` fragments a died copy leaves on `oracle`. Both sides
  converge in one run from any divergence. The far side's login shell is zsh,
  where an unmatched glob is fatal rather than literal, so the prune deletes by
  explicit basename and sends no pattern over the wire at all.
  What remains is the rehearsal, which is what turns
  [`restore-the-firewall.md`](runbooks/restore-the-firewall.md) from a
  hypothesis into a runbook; it now carries the bench procedure to follow and
  what to record. **The box to rehearse on is bought**, 2026-09-08 — the same
  ProDesk 600 G4 model, i5-8500T, 32 GB — and [ADR-0034](adr/0034-run-the-sensitive-tier-on-the-prodesk-and-make-it-the-spare-hardware.md)
  decides it is not a cold spare on a shelf: it is rehearsed on first, then
  wiped and built as the sensitive tier's host ([#404](https://github.com/Gerrrt/HomeLab/issues/404)), and it is the
  firewall's spare hardware in a disaster at the cost of the tier being down
  until a replacement arrives. The powered-off shelf spare is deferred to the
  day that cost is unacceptable. **The box is in hand, and proving it has a
  deadline the rehearsal does not**: it was sold refurbished with a one-year
  warranty and a thirty-day return, and that return closes **2026-10-08**. The
  spec, the serial and the NIC count are still the listing's word rather than
  the machine's, and the step that would settle them — installing pfSense over
  the Windows 11 Pro it arrived with — is also the step that ends the return.
  So the machine gets proved before 2026-10-08 whether or not the card has
  landed by then, which is the one part of this issue that is not waiting on a
  package. Writing that procedure found the runbook's own decrypt
  command had never been run: it passed `--input-type binary`, which sops
  rejects on the first byte of a real export, so a restore following the
  runbook would have stopped at step one. Fixed, and it is the kind of thing
  the rehearsal exists to find. Preparing for it found two more on 2026-09-09,
  by reading `morpheus` rather than the documents: the runbook said the spare
  needs a USB NIC, and the shopping list had one on it, but the box has none —
  its second interface is an Intel I226-V on an M.2 adapter, `igc0`, carrying
  the management LAN and every VLAN, and a USB adapter would have come up
  under another name and put the restore into the interface-assignment
  dialogue the same-model rule exists to avoid. And the version the verify
  prints is the config schema (`24.6`), not the release (pfSense CE 2.9.0);
  the runbook told the reader to match it to an installer, which cannot be
  done. Both fixed, the release recorded in `hardware.md`, and the shopping
  list names the card. The volume sets `make backup` writes left the host they
  protect on 2026-09-19: [#535](https://github.com/Gerrrt/HomeLab/issues/535)
  built the copying that [ADR-0015](adr/0015-give-oracle-the-off-host-jobs.md)
  decided — every weekly run copies the set to `oracle` beside the firewall
  exports and fails if it cannot, the daily verify hashes the far side, and the
  restore runbook starts from that copy. Unlike the firewall, the sets have been
  restored — the whole stack was brought up on a restored set on 2026-08-29 and
  verified — but not yet from the copy on `oracle`. What remains for the sets is
  what remains for the export: off-host is not offsite.

- **[#454](https://github.com/Gerrrt/HomeLab/issues/454) Replaced
      `prometheus`'s battery, watched it, and proved the mains-cut path on it.**
      2026-09-19. Opened for a thirteen-year-old cell that nothing monitored and
      no document named as a dependency. The collector it proposed was never
      needed — Alloy exported `node_power_supply_*` all along, and the family is
      `charge_*`, not the `energy_*` the issue wrote — so #461 wrote three rules
      against what existed. The A1437 was bought 2026-09-13 as the one exception
      the *Never* line above names, fitted 2026-09-18, and on 2026-09-19 the
      brick was pulled on the full pack: the host stayed up, `HostOnBattery`
      fired for it alone inside three minutes, and the draw measured 2.72 Ah/h —
      about 2.5 hours from full, the first runtime figure the estate has had.
      Left behind as issues of their own: the RTC reset the disconnect caused
      (#519), `oracle`'s cell at 72 % (#531), and continuous watching of
      runtime and cell temperature (#532).

- **[#94](https://github.com/Gerrrt/HomeLab/issues/94) Decide what `oracle`
      is for.** 2026-09-03,
      [ADR-0015](adr/0015-give-oracle-the-off-host-jobs.md). The issue's four
      options were answered by first checking the machine, which made one of
      them impossible: `oracle` has run the Lemmiwinks wiki and its Postgres
      since 2025-11-12, ADR-0011 depends on it, and blackbox has been probing
      it twice on `host: oracle` all along. Three places in the repository said
      it had no role at the same time — the host table in `architecture.md`,
      the VLAN 99 notes in `network.md`, and `backup-firewall.sh`'s header
      ("It has no role (#94)"). `check_docs.py` reads that architecture row for
      the word "Alloy" and for a `stacks/` path and never for what it claims
      the host does, which is how the wrong sentence sat next to a checked one.

      **Decided:** it stays powered, and its role is the small off-host jobs —
      work whose value is that it is not on the monitoring host. The wiki and
      the firewall export copy it already has; the volume backup sets (#535,
      built 2026-09-19) and the dead man's switch watcher (#67) are added,
      decided here and built under their own issues. **Rejected:** a second age recipient *on `oracle`*,
      because a private key there would put the backups and the means to open
      them on one disk and retire the property the off-host copy exists to
      have — narrowed by
      [ADR-0024](adr/0024-hold-a-second-age-recipient-and-prove-each-one-separately.md),
      which keeps that rejection and makes a second recipient held *off* the
      estate the design (#106); its holder was decided on 2026-09-08 under
      [#294](https://github.com/Gerrrt/HomeLab/issues/294). Also rejected: the ADR-0007 stack, the
      ADR-0008 tier, bringing `wlp22s0` up to give the watcher an independent
      path — that dual-homes a VLAN 99 host onto an untrusted segment — and
      switching the machine off, which was never really on offer: the wiki had
      been running there for nine months when the issue was filed.

      Measured rather than quoted, 2026-09-03: 3785 MiB of RAM with 2549
      available under the wiki, its database and Alloy; a 465.8 GB 5400 rpm
      disk carrying one 100 GB LV with 67 GB free and 362 GB unallocated; and a
      NIC that advertises 10/100 only, so the link is 100 Mb/s and no cable
      will change that. A 867 MB backup set is 75 seconds of wire time there;
      seven of them are 6.1 GB, and they are already `age` ciphertext before
      they leave this host.

## 2026-09-18

**2026-09-13, later the same day: the battery is bought.** An A1437 cell for
`prometheus`, new, recorded in [`hardware.md`](hardware.md) — the consumable
the exception to *Never* below was written for, and the one row on this list
whose case was safety before availability
([#454](https://github.com/Gerrrt/HomeLab/issues/454)). The table goes from
three rows to two, and neither of them is a part: two licences and a drive
kept at another address. What closes #454 is not the cell landing but the fit
and the test after it — `charge_full` at or near design, a low cycle count,
and mains pulled with the host staying up — which
[`replace-the-laptop-cell.md`](runbooks/replace-the-laptop-cell.md) names.
This paragraph pointed at
[`fit-the-ups-battery.md`](runbooks/fit-the-ups-battery.md) until 2026-09-18 —
the rack pack in `mjolnir`, not this cell — which is the same wrong pointer
[#506](https://github.com/Gerrrt/HomeLab/pull/506) corrected in the alert's own
description. `oracle`'s cell, the one that measures worse, stays unbought and
second in line, as that issue ranked it.

**Already paid for and still moving**: the I226 card on its M.2 adapter that a
restore onto `trinity` needs
([#404](https://github.com/Gerrrt/HomeLab/issues/404)) and the pfSense
installer stick — between them, the whole of what the rehearsal now waits on;
the two Exos X20 18 TB drives for `smaug`'s mirror
([#413](https://github.com/Gerrrt/HomeLab/issues/413)); the CRS326 that
replaces `neo` ([#444](https://github.com/Gerrrt/HomeLab/issues/444)). The
A1437 cell for `prometheus` was on this list until 2026-09-18 and is on neither
now: it is fitted ([#454](https://github.com/Gerrrt/HomeLab/issues/454)). The
two SFF drive trays for `Saruman` left it the same day, and took the SM863a
pair off the paragraph above with them — see the 2026-09-18 note below. These
two paragraphs track money that has not yet become a working part, and that
has.

**2026-09-18: the trays arrived and both SSDs are in the bays.** Confirmed at
the bays, as the paragraph above asked: the iLO reports two new drives at
`Port 1I Box 1 Bay 3` and `Bay 4` from 20:11 UTC, with different serials, so
the pair was a pair. Fitted is not finished — the drives are in no logical
drive, nothing has moved to them, and the measurement the purchase exists for
has not been taken; [#418](https://github.com/Gerrrt/HomeLab/issues/418)
carries that. Neither the SSDs nor the trays appear in either paragraph above
now: they are parts, and [`hardware.md`](hardware.md) has them.

- **[#286](https://github.com/Gerrrt/HomeLab/issues/286) Alloy tails the backup
  archiver's tar stream into Loki.** Done 2026-09-04. Found while sizing #114,
  and it is the reason `loki`'s ceiling is 1536M rather than about 512M:
  `backup-volumes.sh` writes each volume's gzip stream to a container's stdout
  and `discovery.docker` tails every container on the socket, so one
  `make backup` put 765 MB of binary through the log pipeline in three minutes
  — roughly three days of the estate's real logs, into a `loki-data` volume
  that is not encrypted where the archives deliberately are.

  **The fix this entry proposed would have broken log collection.** Filtering
  on `__meta_docker_container_label_com_docker_compose_project` and dropping
  what does not carry it reads as the tidy answer, but that label is empty for
  every container on `oracle` — `wiki`, `db` and the agent itself are all plain
  `docker run` — so it would have silently stopped collecting logs for the one
  service in this estate anybody uses. Checked against `container_last_seen`
  across both hosts before writing any of it. What landed instead is
  `--log-driver none` on the archiver runs, so Docker discards the stream at
  source, plus an opt-out label (`homelab.logs=off`) that Alloy drops on before
  opening a stream at all.

  Opt-out is a weaker guarantee than the allow-list this entry wanted, and the
  gap is named rather than papered over: a future throwaway container that sets
  neither flag is still tailed. Bounding *that* is a per-stream ingestion limit
  in Loki, which trades a flood for silently dropped lines and is its own
  decision. `loki`'s `mem_limit` is unchanged until a fortnight without the
  flood exists to re-derive from — 2026-09-18.

## 2026-09-17

**Already paid for and on hand**, as of 2026-09-17: the ProDesk 600 G4 —
`trinity`, the tier's host and the firewall's spare hardware
([#404](https://github.com/Gerrrt/HomeLab/issues/404)); the TS150 NAS and its
boot SSD with the bracket and tape that mount it in the optical bay
([#413](https://github.com/Gerrrt/HomeLab/issues/413)); the 2 TB USB drive
that becomes the photo library's disk on `trinity`; two SM863a SSDs for
`Saruman` ([#418](https://github.com/Gerrrt/HomeLab/issues/418)); and the
removable medium the second age recipient lives on.

**2026-09-17: the trays were bought on 2026-09-11 and are only now written
down.** They were paid for in the same sitting as the I226 card, the Exos pair
and the boot disk's bracket, and unlike every one of those they got no entry in
[`hardware.md`](hardware.md) and no line here. This section's rule is that a
purchase is recorded when the money is spent; six days of silence is that rule
failing, and it was caught by reading a delivery notice for a different issue
rather than by anything this repository does. Nothing here checks the list
against what was actually bought, which is the gap the omission found.

**2026-09-17: the two SM863a SSDs are on hand.** They were delivered
2026-09-11 and carried above as still moving for six days. Delivery is recorded
against the order, which was one order for the pair; that both drives were in
it is not separately proved and is
[#418](https://github.com/Gerrrt/HomeLab/issues/418)'s to confirm at the bays.

- **[#421](https://github.com/Gerrrt/HomeLab/issues/421) Buy `ifrit` and build
  the range** — only after the main network is finished. This entry was keyed to
  [#96](https://github.com/Gerrrt/HomeLab/issues/96) until 2026-09-17, and #96
  closed on the decision and the runbook on 2026-09-04: the purchase it ended
  by naming had no tracker at all for five days, and this file
  went on pointing at the closed issue for another eight after #421 was opened —
  the same shape as #102 → #404 and #95 → #413. The isolation mechanism ADR-0007
  deferred is settled by ADR-0014: `ifrit` is single-homed on ImaginationLAN,
  the targets sit on a bridge with no physical port on a subnet the firewall
  does not route, the attack VM does not forward, and the hypervisor management
  planes close at the host. ADR-0017 settles the rest — buy for IOPS and quiet
  rather than for threads, because the range's whole operation is
  snapshot-and-revert and `Saruman`'s complaint is already spindles; socketed
  RAM, because `prometheus`'s is soldered; `172.30.30.0/24` on the isolated
  bridge with no gateway anywhere on it; and no backups, no monitoring and no
  patching for the guests, so the least important part of the lab joins none of
  the estate's loops. "After the main network is finished" named three issues
  when that sentence was written, and **two of them have closed since**:
  [#234](https://github.com/Gerrrt/HomeLab/issues/234)'s tripwire was armed and
  verified on 2026-09-08, and
  [#235](https://github.com/Gerrrt/HomeLab/issues/235) was decided the same day
  — the iLO stays, [ADR-0033](adr/0033-keep-the-ilo-on-the-lab-segment.md) —
  with the hardening that decision owed done on 2026-09-09. Both are recorded in
  full under *Done* below, which is why this paragraph does not restate them.
  What is left of the gate is
  [#101](https://github.com/Gerrrt/HomeLab/issues/101), and it is an umbrella
  rather than a thing anyone builds: what it means here is the domain
  ([#414](https://github.com/Gerrrt/HomeLab/issues/414)) and the SOC stack
  ([#266](https://github.com/Gerrrt/HomeLab/issues/266) Wazuh and
  [#267](https://github.com/Gerrrt/HomeLab/issues/267) Velociraptor), because an
  attack VM pointed at an uninstrumented estate teaches nothing. This paragraph
  ended "what is left is the purchase itself and the build" until 2026-09-17,
  which read as though the money were the next thing to spend. **The purchase is
  gated on #414 being built, and it is the last purchase on the estate's list,
  not the next** — which is what *Everything still to buy* at the top of this
  file has said since #421 was opened, and what this entry now agrees with
  rather than contradicts.
  → [runbook](runbooks/build-the-playground.md)

- **[#441](https://github.com/Gerrrt/HomeLab/issues/441) Alerted on a sensor
      that stops logging, and closed the Zeek half by deciding it elsewhere.**
      2026-09-17. `SuricataLogsStopped` landed on 2026-09-12 in
      `loki/rules/security.rules.yaml`: `absent_over_time({app="suricata"}[9h])`,
      aggregate across both interfaces, `for: 0s` like the two absence rules it
      copies. The window was read rather than picked — 22 days of the stream, in
      which the longest silence across both interfaces was 75 minutes — which is
      what the issue asked for, because the thirty minutes it opened with would
      have paged about twice a day.

      **Re-measured on 2026-09-17 over 27.7 days and it holds.** Worst aggregate
      silence 80 minutes, six gaps past an hour, none past two, so nine hours
      keeps nearly seven times the headroom `DhcpLeaseLogsStopped` settled on.
      The aggregate design earned its keep in the interval: `igc0.10` alone went
      quiet for more than nine hours **seven times**, worst 47.5 hours, so a
      per-interface rule would have paged seven times in a fortnight. The
      short-gap counts are not comparable between the two measurements — 135
      over thirty minutes here against 54 on 2026-09-12, a difference in method,
      not in Suricata — and the rule's comment says so rather than presenting
      one series.

      **The Zeek half was not built, and will not be as the issue described it.**
      `ZeekLogsStopped` was to be the same shape against the lab's Loki once
      [#437](https://github.com/Gerrrt/HomeLab/issues/437) existed. Three things
      make that the wrong instrument. #437 puts Zeek's logs on `alexander` and
      never on `10.0.99.20`, which ADR-0007 requires;
      [ADR-0020](adr/0020-run-the-lab-stack-in-a-guest-with-its-own-prometheus.md)
      gives that stack no Alertmanager on purpose, and `stacks/lab/loki/` ships
      no ruler and no `rules/` because *"a ruler with nowhere to deliver
      evaluates rules and discards the result, which reads as coverage and is
      not"*; and
      [ADR-0028](adr/0028-let-guest-liveness-cross-but-not-guest-telemetry.md)
      revisited that exact boundary and kept it. #437 already carries the right
      mechanism — a `homelab_zeek_mirror_active` textfile gauge read on the
      hypervisor, crossing as guest state under ADR-0028 — so Zeek's liveness is
      a metric question answered where Zeek is built, and this issue closes
      rather than holding a slot behind a Wave 2 dependency that itself waits on
      [#414](https://github.com/Gerrrt/HomeLab/issues/414).

      What this proves and what it does not, unchanged from the merge: Loki
      rules still have no unit-test harness, so `check_loki_rules.sh` shows the
      rule parses and the ruler evaluates it, not that it fires. The live ruler
      reports it `health=ok` and `state=inactive`, which is the good state and
      not evidence of detection.

## 2026-09-16

**What those boxes actually are was read off them** on 2026-09-15 and
2026-09-16, which this paragraph listed as still owed: the TS150's machine
type-model, serial, CPU and the single DIMM in four slots; the boot SSD's model
and serial and its `smartctl -a` taken **before** the install rather than
after; and `trinity`'s 512 GB SSD, which is an **M.2 stick**, so there is no
2.5" drive carrier and the second M.2 slot is free for the I226 card that was
the thing this sentence was worried about
([#404](https://github.com/Gerrrt/HomeLab/issues/404)).
[`hardware.md`](hardware.md) carries each of them as a reading now rather than
as a debt.

## 2026-09-15

Four things crossed from the second paragraph to the first: the TS150, the
ProDesk, the boot SSD, and the bracket and tape that mount it. All four were
recorded here as **2026-09-15**; the ProDesk's is now **2026-09-14**, from the
carrier's own notice, and the other three are unaudited. They were written in
the same commit, that evening, and dated by UTC after it had turned over — so
the same day may be out by one for each of them. Checking is
[#413](https://github.com/Gerrrt/HomeLab/issues/413)'s, not this section's, and
nothing here depends on which day it was.

**No row on the table above moves** — arriving is not buying, and this section
tracks money. Nothing was racked, fitted or built by it either. What it changed
is one sentence: the two builds stopped waiting on a van for their machines,
and wait only for the parts named above.

## 2026-09-14

- **[#470](https://github.com/Gerrrt/HomeLab/issues/470) The wiki's drift
      check is watched.** 2026-09-14. `Gerrrt/Lemmiwinks/.claude/tools/drift-check`
      reads the wiki's machine-checkable claims against the machine and files a
      wiki issue when they disagree; since the morning of 2026-09-14 it ran
      from `atropos`'s crontab on `oracle` with no metric, which is #400's
      shape — a check that stops looks like a wiki with nothing wrong. Shipped
      as the fifth agent collector: `scripts/collect-drift-check.sh` runs the
      checker as the wiki maintainer's user from a root unit that exists to
      write the textfile directory, records when it ran, how it exited and the
      four claim counts, and `DriftCheckStopped` fires on a timestamp more
      than a day old. The checker stays in the wiki's repository, because its
      claims are that wiki's sentences; this repository watches that it runs.

- **[#468](https://github.com/Gerrrt/HomeLab/issues/468) The backup verifier
      mistook every Loki archive for a Paperless one.** 2026-09-14. Both
      `backup-volumes` and `verify-backups` exited 2 from 2026-09-13, and
      every `loki-data` archive on the host — five sets that had verified clean
      the day before — failed the same line: *this archive carries the
      sentinel of paperless-data*. #133 gave `paperless-data` the sentinel
      `./index`; a Loki data volume has a top-level `./index` of its own, listed
      as a `loki-data` companion two tables down in the same script, and the
      change reached the host with the 2026-09-12 revision. The archives were
      intact; no manifest was written after 2026-09-06 and nothing was pruned.

      Found from the wiki side, by reading the units' journal out of Loki
      (`Gerrrt/Lemmiwinks#279`). The fix keeps `./index` — it is the measured
      marker — and makes `verify()` treat a foreign sentinel that is one of the
      volume's own companions as evidence only when the volume's own sentinel
      is also missing, in `--hot` as well; a Paperless archive mislabelled
      `loki-data` still fails on both counts. `load_inventory()` now refuses a
      table in which two volumes share a sentinel outright, the case
      `verify()` cannot recover from. Applied by hand on the host after merge,
      since converge is report-only; the next Sunday set is the proof.

## 2026-09-13

**2026-09-13: the switch is bought.** A used MikroTik CRS326-24G-2S+RM,
recorded in [`hardware.md`](hardware.md) — bought for the TLS management
interface, which is the one argument the correction on
[#444](https://github.com/Gerrrt/HomeLab/issues/444) left standing, with
[#84](https://github.com/Gerrrt/HomeLab/issues/84) riding along. The table
goes from four rows to three, and nothing on it now touches the rack: two
licences, a drive kept at another address and a battery. What closes #84 and
ADR-0018's residual is a cabling window, not money — `neo` carries every VLAN,
so the swap waits for a rack visit it can share.

Two things left this list because the decision got taken: the **MokerLink
replacement**, now [#444](https://github.com/Gerrrt/HomeLab/issues/444), and
**off-estate storage**, now [#455](https://github.com/Gerrrt/HomeLab/issues/455).
Both moved into the first table above; the switch has since left it by being
bought, on 2026-09-13, and the drive is still there. Neither is deleted from
the record — moving up is what taking the decision looks like, and leaving is
what buying looks like.

- **[#84](https://github.com/Gerrrt/HomeLab/issues/84) Retire the MokerLink
  switch's previous SNMP community.** The rows were overwritten and the
  switch rebooted on 2026-09-12, and the measurement that followed changed the
  issue: `neo` serves GETBULK to *any* community of sixteen characters or
  fewer without checking the table, which is what every earlier sighting of
  the stock `public` and `private` answering had been — and every `STILL
  ACCEPTED` for the old one. Over GET, which it does check, both stock
  strings and a junk string are refused; the previous community's row is
  unverified rather than retired, because the string was not to hand in the
  window and is not recoverable — it was the shared value purged from history.
  So this closes by the hardware leaving, not by a measurement. `snmp-verify.sh`
  probes with GET since that date and sends junk strings over both PDUs weekly,
  `WARN` for the switch. Accepted residual, larger than before and recorded in
  `SECURITY.md`; what closes it is the replacement switch — bought 2026-09-13,
  delivery estimated 2026-09-23 — and the window that racks it, not another
  window on this one. Nothing further is owed on the MokerLink: the overwrite
  §2.5 prescribes was done on 2026-09-12 and persisted. →
  [runbook](runbooks/rotate-snmp-community.md#the-mokerlink-switch-overwrite-the-row)

## 2026-09-11

**2026-09-11 emptied the hardware half of this list.** The two NAS drives, the
boot SSD, the bracket and the double-sided tape that carry it in the TS150's
5.25" optical bay, and the I226 card the firewall rehearsal needs were all
bought that day — the table goes from seven rows to four. Nothing left on it is
a part for a machine: two licences, a switch, a drive kept at another address
and a battery. So **neither [#413](https://github.com/Gerrrt/HomeLab/issues/413)
nor the rehearsal in [#404](https://github.com/Gerrrt/HomeLab/issues/404) is
blocked on money any more** — each is waiting on parts landing and a
build. The tape was never a
row and does not get one now; it is part of the bracket purchase, recorded in
[`hardware.md`](hardware.md) with it, because the rule is that a purchase edits
this section and not that only listed purchases do.

## 2026-09-10

Revised 2026-09-10 against a costed shopping list, which is what the rule above
is for: it found four things this section had wrong or missing — `smaug`'s boot
disk was never listed, two deferred items had been decided, ADR-0017's 32 GB is
not what the candidate machines ship with, and the *Never* line forbade a
battery it was never written about.

**32 GB is a spec the candidate machines do not meet as shipped**, which was
found by pricing them rather than by reading the ADR. The SFF boxes in the
class ADR-0017 describes — ThinkCentre Tiny, EliteDesk Mini and their
relatives — ship with 16 GB in two slots at this price. So a SO-DIMM kit is
**part of that purchase and not a later contingency**, and the bullet below
that used to say otherwise has been corrected. The model, the CPU and the disk
capacity are still chosen at the till and recorded in
[`hardware.md`](hardware.md) afterwards, per the ADR — nothing is named here
before it is bought.

The switch's row was narrower than the bullet it replaced, and deliberately.
That bullet named #84, the switch half of #85 and ADR-0018's residual as three
things one purchase would close;
[ADR-0036](adr/0036-poll-the-ilo-and-the-ups-card-over-snmpv3-and-keep-the-firewall-on-bsnmpd.md)
has since removed the middle one — the switch answers v3 on the wire and was
never the blocker. **A purchase justified by three residuals when one of them
has gone is the shape this section exists to prevent**, so it was bought for
the TLS management interface, and #84 rides along.

## 2026-09-09

The one list. It exists because purchases kept appearing one at a time in
issues, ADRs and runbooks, and the person paying for them found out about each
by surprise — the sensitive tier's host had no line anywhere until one box had
been bought for two jobs ([ADR-0034](adr/0034-run-the-sensitive-tier-on-the-prodesk-and-make-it-the-spare-hardware.md)).
Compiled on 2026-09-09 from every ADR, runbook, open issue and document in
this repository. **The rule from here: nothing enters the first list without a
decision the operator made, and a PR that implies a purchase edits this section
in the same commit.**

- **[#85](https://github.com/Gerrrt/HomeLab/issues/85) Move to SNMPv3 authPriv
  where the hardware supports it.** Decided by
  [ADR-0036](adr/0036-poll-the-ilo-and-the-ups-card-over-snmpv3-and-keep-the-firewall-on-bsnmpd.md):
  per poll, by where the poll travels, and mixed on purpose. The iLO first —
  its poll is delivered into the lab segment, layer-2 adjacent to the attack
  VM, so its community is the one an adversary is meant to be able to try for
  — then the UPS card on the same procedure. The firewall stays on v2c
  because bsnmpd is the only daemon that serves the pf MIB and pfSense writes
  no v3 user for it; that was the issue's "three can", checked on the box on
  2026-09-09, and the switch was never what blocked it. The switch stays on
  v2c and its UI gets checked once for a v3 user page — its agent answers v3
  on the wire, which ADR-0018 did not know. The tooling is done: a device's
  version and key names come from its auth block in `generator.yaml`, and
  `snmp-verify.sh` speaks v3. What is left is the device side, one at a time,
  device first — [runbook §4](runbooks/rotate-snmp-community.md#4-move-a-device-to-snmpv3).

- **[#102](https://github.com/Gerrrt/HomeLab/issues/102) Build ADR-0008's
  sensitive tier on VLAN 99.** One box running Vaultwarden, Immich,
  Paperless-ngx and Home Assistant behind Caddy and step-ca, with AdGuard Home,
  ntfy and Homepage alongside. **The box is bought and nothing is built.** It
  is the ProDesk 600 G4 of 2026-09-08, by [ADR-0034](adr/0034-run-the-sensitive-tier-on-the-prodesk-and-make-it-the-spare-hardware.md)
  — the one purchase this tier needed, made under #92's name because the
  tier's host had no issue and no place in the shopping sentence after this
  issue split; [#404](https://github.com/Gerrrt/HomeLab/issues/404) is the tracker it lost. The placement is not the
  outstanding part — ADR-0008 settled it, and
  [ADR-0010](adr/0010-keep-the-resolver-on-the-gateway.md) has since been
  decided on top of it. What is outstanding is the build under #404, the rest
  of a stack, and four firewall rules the ADR counted as two. `stacks/sensitive/`
  exists since 2026-09-09 with its foundation — Caddy as the only published
  port, step-ca as a certificate authority of the tier's own issuing to Caddy
  over ACME — authored ahead of the hardware the way `stacks/lab` was, and
  checked by everything `make validate` runs, `caddy validate` included. The
  foundation first claimed step-ca would be an intermediate beneath the lab
  CA; that root carries `pathlen:0` and cannot have one, which
  [ADR-0037](adr/0037-give-the-sensitive-tier-its-own-root-and-issue-beneath-it-over-acme.md)
  measured before deciding, along with where the root key lives (the
  monitoring host, never `trinity`) and why the leaves are seven days. The
  ACME path was proved on the monitoring host under a throwaway project;
  what remains for [#130](https://github.com/Gerrrt/HomeLab/issues/130) is
  the mint and install on the real host, under #404, and a TLS-expiry rule
  sized for seven-day leaves ([#426](https://github.com/Gerrrt/HomeLab/issues/426)).
  AdGuard Home joined it the same day
  ([#135](https://github.com/Gerrrt/HomeLab/issues/135)), in the shape
  ADR-0010 decided and not the one the service assumes: the blocklist set is
  a tracked file copied in on every start, the admin hash is in SOPS, port 53
  is published on the host's own address and answered for the firewall and
  the blackbox prober only, and the default 20 qps per-client rate limit —
  which would have throttled the whole house through its one client — is
  off. The half on `morpheus` waits for the host:
  [`forward-dns-to-adguard.md`](runbooks/forward-dns-to-adguard.md) is the
  forwarding-mode change below, its verification, and the deliberate-failure
  test ADR-0010 asks for. So did Vaultwarden
  ([#131](https://github.com/Gerrrt/HomeLab/issues/131)) — the service whose
  restore path mattered more than its deployment: `make backup` and
  `make restore` learned the tier's volumes and now encrypt to the stack's own
  recipients rather than the first key in `.sops.yaml`, which is the pair of
  defects [#428](https://github.com/Gerrrt/HomeLab/issues/428) names, and the
  round trip was rehearsed on the monitoring host with a seeded vault before
  the host exists
  ([`restore-the-sensitive-tier.md`](runbooks/restore-the-sensitive-tier.md)).
  Immich followed the same day as well
  ([#132](https://github.com/Gerrrt/HomeLab/issues/132)): four containers
  behind Caddy, pinned by digest, each under a memory limit, booted once on
  the monitoring host to find where the images write. What that landing
  turned up is that the off-estate copy ADR-0023 makes the precondition on
  the first real photo still has no destination — #132 stays open for it.
  Paperless-ngx followed ([#133](https://github.com/Gerrrt/HomeLab/issues/133)):
  the document archive behind Caddy, with a Postgres and a Valkey of its own,
  running as the operator with every capability dropped and a CPU ceiling —
  the estate's first — and its volumes in `backup-volumes.sh`'s sentinel
  table, alongside entries for the foundation's, Home Assistant's, AdGuard's
  and Immich's, which had none; #428's recipient half landed with Vaultwarden
  the same day. Booted from the pinned images before the file was written, on
  the monitoring host, since the tier's is not built; the limits are stated as
  unmeasured on the hardware they are for.

  **ADR-0010 costs more to implement than it reads, measured 2026-09-04.**
  Unbound on `morpheus` is recursive and DNSSEC-validating with zero
  `forward-zone` blocks, so "put AdGuard first in the forwarder list" is a
  resolution-mode change rather than an edit to a list that already exists — and
  it hands a query stream that currently reaches no third party to AdGuard,
  Cloudflare and Google. Worth accepting deliberately when this build happens,
  not by ticking *Enable Forwarding Mode*. The ADR carries the detail.

  **All four are insertions above a deny, and none of them is an addition.**
  ADR-0008 named 50→40 and 99→20 and said the estate's count "rises from three
  to five"; [ADR-0013](adr/0013-segment-access-as-implemented.md) retired the
  count precisely because a number cannot say *where in the order* a rule goes,
  and when these land they belong in that ADR's list rather than in a new total.
  ADR-0016 then read the ruleset and turned 50→40 into three — one on the Hicks
  tab and two on Winterfell's, each above a *Block access to CasaBonita* — and
  #95 carries those with the hardware, because a `pass` to an address with no
  NAS behind it is a rule nobody can test.

  **99→20 was the row nobody had read. It is read now.** `pfctl -sr` on
  `morpheus`, 2026-09-04: Winterfell blocks every other VLAN explicitly above
  its egress pass, *Block access to Skids* (`10.0.99.0/24 → 10.0.20.0/24`)
  among them, so Home Assistant's rule is the fourth insertion and not an
  append. It goes beside the two SNMP passes that already sit above that stack.
  Skids as a source is untouched — it blocks all five other VLANs, carries
  #223's tripwire, then egresses — and the return traffic for a session Home
  Assistant opens is carried by state and never reaches the ruleset. So **Skids
  stops being terminal inbound and stays terminal outbound**, the same trade
  ADR-0016 made for CasaBonita and with the same test: the tripwire's counter,
  zero today, must not move.

  **What the firewall cannot tell you is how wide the rule should be.** The
  other three are host- and port-scoped. This one has a source that does not
  exist yet, and a destination that is a whole segment unless the IoT devices
  are given statics — which would be a segment-wide grant of the kind #228
  exists to close, this time out of Winterfell and into the VLAN whose stated
  assumption is that everything on it is already compromised. Worth settling in
  the same sitting: Home Assistant discovers devices over mDNS, which is
  link-local and does not cross a VLAN boundary, so nothing on 20 appears by
  itself however the pass is written.

  **Settled 2026-09-09, and narrower than the row read.**
  [ADR-0035](adr/0035-scope-the-99-to-20-rule-to-the-hue-bridge.md) read the
  Skids inventory for what Home Assistant would actually open a connection to
  and found one device: the Hue bridge. Ring, the Echos, the HomePods, the
  litter robot and the white-noise machine are all reached through a vendor's
  cloud or not at all. So the pass is `10.0.99.40 → 10.0.20.104:80,443/tcp` —
  the two ports the `aiohue` code uses, 80 once at pairing and 443 after —
  above *Block access to Skids*, and it waits on two things: `trinity`, and a
  Kea reservation for the bridge, because Skids has none and its pool holds
  every address on the segment. **Home Assistant itself is authored**
  ([#134](https://github.com/Gerrrt/HomeLab/issues/134)): the Container
  flavour, no Supervisor and no add-ons, as an ordinary member of the tier's
  network behind Caddy — not `network_mode: host`, which exists for discovery
  that cannot cross a VLAN anyway — booted read-only with every capability
  dropped against the pinned image before it was committed. Its credentials
  are the one place the tier steps outside SOPS, and the ADR says why. No
  USB radio, so where the box sits is not this service's concern.

  **Two of the three things said to be waiting on this tier are not waiting on
  it.** [#67](https://github.com/Gerrrt/HomeLab/issues/67)'s watcher went to
  `oracle` under ADR-0015 and needs no self-hosted ntfy;
  [#97](https://github.com/Gerrrt/HomeLab/issues/97)'s host override was never
  downstream of AdGuard, which ADR-0018 says outright and ADR-0010 is the reason
  for. [#98](https://github.com/Gerrrt/HomeLab/issues/98) is the one that
  stands — there is no eero integration until there is a Home Assistant. What
  moving ntfy in-house *does* change is the alert path: the heartbeat's whole
  value is that it leaves the house, and an endpoint on a network with no
  external exposure cannot reach a phone that is not on it. Whether the
  in-house ntfy replaces the external topics or sits beside them is a decision
  this build makes, not a detail of it.

  **One of the four services arrives with monitoring already written for it.**
  [#126](https://github.com/Gerrrt/HomeLab/issues/126) shipped the DNS probes
  and rules that catch a silently-dead AdGuard, with the two targets disabled in
  `stacks/observability/prometheus/targets/blackbox-dns.yaml` because there is
  nothing to probe yet. Uncommenting them is part of this build, not a separate
  task: the file carries the address assumption to correct — `10.0.99.40`, the
  next free reservation — and the two commands to verify the probes against the
  running exporter, including the negative one, since a filtering probe that
  cannot go red is measuring nothing. Blocking mode has to be Default/Null IP,
  which the module pins deliberately.

  **Two purchases where the plan assumed zero, and this is the first.** `oracle`
  cannot host it — ADR-0015 measured 2549 MiB available behind a 5400 rpm disk
  and a 100 Mb/s NIC — and ADR-0007 keeps household services off the lab
  hypervisor. The SSO this box deliberately does not get is
  [#103](https://github.com/Gerrrt/HomeLab/issues/103), and as of
  [ADR-0022](adr/0022-expire-the-sso-deferral-when-the-tier-holds-real-data.md)
  it does not get it *until this box holds real data* rather than indefinitely —
  which puts two things on this build: TOTP enrolled on the three services that
  can carry it, and a disk encryption decision made here rather than inherited.

## 2026-09-08

- **[#110](https://github.com/Gerrrt/HomeLab/issues/110) Racked the shelf
      switch in U4, on UPS power.** 2026-09-08. The 1U vented shelf, the
      TP-Link that `prometheus` and `oracle` hang off moved onto it with its
      uplink back on port 3 of `neo`, and its power onto a UPS-fed outlet —
      the step that actually closes the gap, since a relocated switch on a
      wall socket is tidier and no better protected. The two laptops now keep
      their network on a mains cut as well as their batteries, which is what
      #93's pack was always half of. Bought with that pack on 2026-08-27 and
      closed the same day by a commit message that quoted "closes #110" —
      twice, the second time by the commit documenting the first — while every
      document said the shelf was on hand and not racked; reopened 2026-09-08
      and done the same afternoon.

- **[#234](https://github.com/Gerrrt/HomeLab/issues/234) Armed the lab
      tripwire on ImaginationLAN.** 2026-09-08. The firewall rule arrived on
      2026-09-06 with the untagged-LAN blocks, pointed at `Internal_Segments` —
      which names the lab's own subnet — and logged 1,239 DNS queries to the
      lab gateway in three days and nothing else. Moved to a `House_Segments`
      alias (every segment but 30) on 2026-09-08: sixteen minutes later the
      rule showed 26 evaluations and 0 packets, the lookups still reaching it
      and no longer matching. `LabSegmentReachedInternalNetwork` reads VLAN 30
      as a source and excludes it as a destination, so it was right through
      the noisy days and fired on none of them; the restore runbook expects
      four tripwires and checks the lab's alias by name; the security dashboard
      charts the lab boundary beside the terminal one. Loki rules still have no
      unit-test harness, so the rule is proven to parse and evaluate, not to
      fire — the 1,239 lines were, accidentally, the proof for its source half.

- **[#235](https://github.com/Gerrrt/HomeLab/issues/235) Decided: the iLO
      stays on the lab segment.** 2026-09-08.
      [ADR-0033](adr/0033-keep-the-ilo-on-the-lab-segment.md). `shiva` is the
      BMC of the box being attacked, and a BMC compromise in the lab costs the
      lab; that is accepted and recorded in `SECURITY.md`. Two facts the issue
      predated settled it: since ADR-0031 a workstation reaches Winterfell on a
      named list, so a BMC there would need three more Hicks passes for its web
      UI and console — the issue's "console access unchanged" no longer held —
      and the management segment should not accumulate a device whose firmware
      line has ended. What follows is hardening on the iLO itself, by hand, and
      one firewall follow-up: the `10.0.30.10 → 10.0.99.20/udp` "return path"
      rule is redundant with pf state and is the BMC's only path to Alloy's
      syslog listener, so it goes. Both done 2026-09-09: the rule deleted with
      the scrape watched through it — one failed scrape at the reload, clean
      since, zero packets ever matched — and the BMC hardened.

- **[#228](https://github.com/Gerrrt/HomeLab/issues/228) Decided: Hicks
      reaches management on a named list, and reaches the lab entire.**
      2026-09-08. [ADR-0031](adr/0031-narrow-hicks-to-a-named-list-on-winterfell-and-leave-the-lab-open.md).
      Option 3 with the enumeration done: ten host- and port-scoped passes into
      Winterfell — SSH, the pfSense UI, DNS, NTP, ping, the wiki, Grafana, the
      UPS card — above a logged *Block access to Winterfell*, applied on
      `morpheus` 2026-09-02 and read back for the ADR on 2026-09-08 (28 packets
      dropped by the block, about two million passed by SSH alone). `50 → 30`
      stays wholesale by a rule on the Hicks interface, because ADR-0014
      consumes it and the list that would narrow it does not exist until the
      lab does. Two deviations recorded rather than tidied: the lab pass is
      TCP-only, and the DNS/NTP passes to `10.0.99.1` carry nothing. The
      Winterfell half had been on the firewall for six days before any
      document called it a decision — `architecture.md` still described the
      catch-all — which is the gap this entry closes.

## 2026-09-06

- **[#153](https://github.com/Gerrrt/HomeLab/issues/153) Decided: the
      documents stay hand-written, and are checked where the truth is.**
      2026-09-06. [ADR-0026](adr/0026-check-the-documents-where-the-truth-is.md).

      **The answer was already built and never recorded.** #153 offered three
      ways to close — adopt a tool, write a CI cross-check, or accept
      hand-maintenance and say why — and `check_docs.py` landed on 2026-08-26,
      the same day the issue was filed, following the pattern
      `snmp-targets.sh --check` set on 2026-08-17. It now carries seven
      assertions. So the middle option won by default and nothing said so, which
      is the state #153 warned about in its own last line: *"leaving it
      undecided is what produced the list at the top."*

      No discovery tool. NetBox is, as the issue says itself, "a source of truth
      you maintain, not a discovery tool" — it moves the hand-maintenance rather
      than removing it, and brings a Postgres-backed Django app for four SNMP
      devices. Scanopy is closer to the want and worse for this estate: a
      discovery tool that can see every VLAN is by construction a device that
      violates the segmentation model.

      **The residual is prose about the firewall, and this session produced two
      instances of it in one day** — ADR-0013's stale claim
      ([#344](https://github.com/Gerrrt/HomeLab/issues/344)) and the correction
      for it asserting something that had been false for four days
      ([#229](https://github.com/Gerrrt/HomeLab/issues/229)). Both passed
      `check_docs.py` correctly: it has nothing to compare them against, because
      `config.xml` carries rule bodies, the WAN address and password hashes, and
      `backup-firewall.sh` explains at length why that stays out of the
      repository. Committing it so CI could read it would trade a documentation
      defect for *"one age-key compromise hands over the complete blueprint"*.

      So the firewall wants a deploy-time check rather than a CI one, in the
      family this estate already has — `check_loki_coverage.py`,
      `check_alert_channels.py --live`, `check_versions.py`,
      `check_mounted_config.py`. Tracked as
      [#363](https://github.com/Gerrrt/HomeLab/issues/363).

- **[#229](https://github.com/Gerrrt/HomeLab/issues/229) The switch LAN's
      default-allow was replaced four days before anyone wrote it down.**
      2026-09-06. Read off `pfctl -sr` rather than taken from the issue: the
      interface carries six logged blocks — one per VLAN — above an egress rule
      renamed *Allow internet*, with DNS and NTP to the gateway the only passes
      above them. Exactly the shape #229 proposed, done on **2026-09-02**,
      datable because pfSense rule identifiers are creation timestamps.

      **This corrects a claim I introduced an hour earlier.** ADR-0025 and three
      places in `network.md` said the switch LAN "still reaches every segment
      outbound". That was ADR-0013's claim carried forward without being checked,
      restated with a "still" that turned a quotation into a fresh assertion —
      which is the exact failure mode ADR-0025 exists to fix, committed while
      fixing it. `security.md` said the same. All four corrected, and ADR-0025
      carries the correction rather than a quiet edit, per ADR-0001.

      **One residual, latent rather than live.** The stock *Default allow LAN
      IPv6 to any* rule is still there with no IPv6 blocks above it, while every
      other interface carries paired `inet`/`inet6` blocks — the 2026-09-02 work
      was IPv4 only. `igc0` has only a link-local address, which does not route,
      so nothing can use it today. Worth closing when IPv6 is decided
      ([#353](https://github.com/Gerrrt/HomeLab/issues/353)).

- **[#152](https://github.com/Gerrrt/HomeLab/issues/152) The estate knows how
      far behind its own packages are — on one host.** 2026-09-06. Images are
      tagged, digest-pinned, CI-enforced and Dependabot-bumped; the kernel
      underneath was patched when somebody remembered.

      **Cheapest thing that closes the gap, which is what the issue asked for:**
      *"the point of the issue is the gap, not the tool. A four-host estate
      probably wants the exporter, not another web UI."* No new service, no new
      image, and **no root** — `/usr/lib/update-notifier/apt-check` runs
      unprivileged, `/var/run/reboot-required` is a world-readable flag, and the
      textfile directory is already owned by the user the timers run as. That
      matters because every richer option wanted privilege the job table does not
      have (#339, #351).

      Two rules. `SecurityUpdatesPending` is **security** updates only, not all
      pending upgrades — a host three ordinary packages behind is not a finding
      and alerting on it is how this becomes noise. Its `for: 7d` is load-bearing
      rather than cautious: unattended-upgrades applies security updates on its
      own, so anything still pending after a week is held, phased or waiting on a
      reboot. `RebootRequired` waits three days, because rebooting this host
      blinds the estate and the alert is a reminder rather than an instruction.

      **A test fixture taught me something about the rules I had just written.**
      The first firing case used samples an hour apart and failed with `got:[]`
      against a correct rule: an instant vector only looks back 5 minutes, so an
      hourly fixture is stale for 55 minutes of every hour and the `for` clock
      resets each time. Production is unaffected — the collector writes daily but
      the textfile is scraped every 60s — and the fixture has to imitate the
      SCRAPE interval, not the collection interval.

      **It covers this host alone, and that is written down rather than implied.**
      `oracle` is Ubuntu and would need it shipped by `deploy-agent.sh`;
      `Saruman` is Proxmox and the same; `morpheus` is FreeBSD with no apt at
      all. Tracked in [#360](https://github.com/Gerrrt/HomeLab/issues/360).

- **[#193](https://github.com/Gerrrt/HomeLab/issues/193) Alloy reaches the
      Docker API through a read-only proxy.** 2026-09-06. The socket is no longer
      mounted into Alloy at all.

      `:ro` on a socket mount is close to decorative — it applies to the socket
      FILE, not the API behind it, and anything that can talk to that API can
      `POST /containers/create` with `/` bound read-write, which is root on this
      host and the age key with it. #188 took Alloy's capabilities and closed the
      direct read off `/rootfs`; this closes the larger half.

      **Proven, not assumed.** Through the proxy,
      `POST /containers/create` returns `403 Forbidden` and
      `GET /containers/json` works.

      **The allowlist was wrong on the first attempt, and only measurement found
      it.** `discovery.docker` calls `/networks` to compute the network labels it
      puts on every target, so with `NETWORKS: 0` the component failed with a
      403, container log collection stopped entirely, and *the agent stayed
      healthy while cAdvisor carried on unaffected* —
      `loki_source_docker_target_entries_total` sat at 0 and nothing else looked
      wrong. That is exactly the #62/#63 shape #193 predicted for a too-narrow
      allowlist and the reason it insisted on before/after numbers. With
      `NETWORKS: 1` the flow resumed: 864 entries streamed, 450 lines in two
      minutes.

      Before and after on this host, cAdvisor unaffected throughout:
      `container_last_seen` 10 → 11 (the proxy is a container),
      `cadvisor_version_info` 1 → 1, and the named set unchanged apart from the
      proxy arriving and two of my own throwaway test containers leaving.

      **One container is deliberately not `read_only`,** which is the exception
      #186 asked to have recorded rather than skipped. The image generates
      `haproxy.cfg` from its environment at every start, and a tmpfs over that
      directory shadows the template it ships — both observed by running it, not
      predicted. It still drops every capability, takes `no-new-privileges`,
      holds no secret, and publishes nothing.

      Said plainly in `SECURITY.md` and `docs/security.md`: this **moves** the
      trust boundary rather than removing it. The proxy holds the socket now.
      What it buys is that Alloy — network listener, rootfs mount, largest
      surface in the stack — has no path to POST.

      `oracle` still mounts the socket directly. `docker.alloy` reads
      `DOCKER_API` and falls back to the socket when unset, so one config file
      still deploys to every host and that one keeps working until it gets a
      proxy of its own.

- **[#344](https://github.com/Gerrrt/HomeLab/issues/344) ADR-0013's title
      became half false; ADR-0025 supersedes it.** 2026-09-06.
      `Gerrrt/Lemmiwinks#177` added a logged block from Winterfell to
      `10.7.7.0/24`, so default deny now holds there with SNMP as the one pass
      above it — the exact thing ADR-0013 said the switch LAN lacked.

      **The issue declined to fix it because "superseding versus amending is a
      call for whoever owns the decision record". ADR-0001 already makes that
      call:** *"ADRs are immutable once accepted. A decision that changes gets a
      new ADR that supersedes the old one, and the old one is marked Superseded
      rather than edited."* ADR-0002 → ADR-0013 is the precedent, and its
      Superseded note is careful to say which claim fell — ADR-0013's now does
      the same.

      A note would have been the wrong instrument. ADR-0013 already carries one
      for a table row added later, which is right for a table gaining an entry;
      a *title* that has become false is not that.

      Read off the firewall rather than taken from the issue: `pfctl -sr` shows
      the block as rule 174 with the interface catch-all at 175, and the SNMP
      pass above at 159.

      **That reading also found a hole the issue only suspected.** The
      `10.0.99.20 → 10.7.7.2:80/tcp` pass, added to keep the `switch-ui` blackbox
      probes alive while the block landed, is still on the firewall — and those
      probes were removed in
      [#343](https://github.com/Gerrrt/HomeLab/pull/343). Verified there is no
      consumer: nothing probes `10.7.7.2`, and `targets/blackbox.yaml` names it
      zero times. Removing it is a firewall change on the Lemmiwinks side and is
      recorded in ADR-0025's consequences rather than silently left.

- **[#355](https://github.com/Gerrrt/HomeLab/issues/355) A deploy no longer
      reports success over a stale config.** 2026-09-06. Found the same day, when
      #166 deployed clean — `make converge` fine, `make up` fine,
      `reload-config.sh` reporting `reloaded prometheus`,
      `check_container_health.py` reporting prometheus healthy — and its three
      latency targets never appeared. Prometheus was running the previous config.

      `compose.yaml` bind-mounts four config files individually, and a
      single-file bind mount is pinned to the inode. `git merge` writes a
      temporary file and renames it over the target, so the container keeps the
      old inode and `POST /-/reload` returns 200 having faithfully re-read the
      pre-merge bytes. `docker compose up -d` recreates a container only when its
      service definition changes, so a config-only commit recreates nothing and
      the stale mount survives — which is most changes here. It went unnoticed
      until #166 only because the deploys before it happened to change
      `compose.yaml` too (#187, #330, #186) and recreated everything.

      `reload-config.sh` already knew this shape: it records that
      `render-config.sh` truncates with `>` to keep the inode, and that
      write-temp-then-mv "would leave the mount pointing at the old inode". That
      covers the files this repository writes. It never covered the files git
      rewrites, which is every committed config.

      **Bytes, not inodes**, which is a change from what the issue first
      proposed. Comparing inodes detects this one mechanism and cries wolf on
      another: a file rewritten with identical content has a new inode and
      nothing wrong with it. Verified — after restoring the original bytes
      through a fresh inode, the content check correctly reported a match where
      an inode check would have reported staleness. Comparing bytes also works
      on `loki`, whose distroless image has no shell at all, because `docker cp`
      needs neither a shell nor `/proc`.

      `make up` runs it with `--fix`, before the reload rather than after,
      because the reload is not what is broken. It recreates only the services
      that actually diverged and then asserts the recreate worked, so a
      force-recreate that rebound nothing cannot report success.

      Reproduced end to end rather than reasoned about: `blackbox.yaml` rewritten
      the way git does it, the check failing and naming the service, `--fix`
      recreating it, and the new bytes confirmed inside the container. The live
      stack was restored afterwards and its eleven probes re-verified.

- **[#166](https://github.com/Gerrrt/HomeLab/issues/166) Measure latency, and
      say where it is.** 2026-09-06. Three targets, a `blackbox-latency` job and
      two rules, so the estate can answer the question #166 opened over — *"is
      the internet bad right now, and is it us or the ISP?"*

      **`tcp_connect`, not ICMP.** #166 called `NET_RAW` "the one wrinkle". Since
      it was written, blackbox-exporter gained `cap_drop: [ALL]`, uid 65534 and a
      read-only root filesystem (#187, #330, #186) — so an `icmp` module would
      hand exactly one container back a capability the rest of the stack just
      gave up. A TCP connect is also the better measurement, not merely the
      cheaper one: ISPs routinely deprioritise ICMP, so a ping time is not what a
      game or a call experiences.

      **Thresholds measured, not chosen.** Twelve samples each from `10.0.99.20`:

      | target | min | median | max |
      | --- | --- | --- | --- |
      | `10.0.99.1:53` | 0.40 | 0.52 | 0.66 ms |
      | `1.1.1.1:443` | 8.01 | 13.66 | 16.13 ms |
      | `8.8.8.8:53` | 7.72 | 13.71 | 28.72 ms |

      10 ms for the gateway is twenty times its median; 100 ms for the anchors is
      seven times theirs and well clear of that 28.72 outlier — which is exactly
      what an instantaneous threshold would have fired on. Both rules average
      over ten minutes and then wait ten more, because #166 asked for precisely
      that: *"a probe that alarms on one bad RTT will alarm constantly and be
      muted within a week"*. A unit test holds a single 500 ms sample and
      requires silence.

      Two anchors on different networks, and two rules rather than one, because
      the diagnosis is the point: gateway slow means the house, anchors slow with
      the gateway fine means beyond it, one anchor slow means that provider.

      **A separate job**, like `blackbox-dns` and for a related reason:
      `EndpointUnreachable` is critical and routes to `urgent`, and an ISP blip
      reaching `1.1.1.1` is not a 2 a.m. page.

      **The second half of #166 is answered rather than built.** It asked whether
      pfSense's own `dpinger` was absent from Loki because monitoring was off,
      logging was off, or the syslog selector excluded it. Asked the firewall
      directly: `dpinger` is running, `WAN_DHCP` reports 12.486 ms / 0.0% loss to
      `1.1.1.1` — which independently corroborates the 13.66 ms baseline measured
      from this host — and it logs to syslog only on a state change, so a stable
      gateway writes nothing. Nothing was broken; there was nothing to ship.

      That same command found `WAN_DHCP6` **down at 100% loss**, which nothing in
      the estate knew. Filed as
      [#353](https://github.com/Gerrrt/HomeLab/issues/353), deliberately without
      a fix: nothing in the documents mentions IPv6 at all, so whether it is
      wanted has to be decided before it is repaired.

- **[#151](https://github.com/Gerrrt/HomeLab/issues/151) SMART on the drives
      that matter, with no new collection.** 2026-09-06. The issue asked to
      choose between Scrutiny and `smartctl_exporter`. Working it turned up that
      **the disks it said mattered most were already being scraped.**

      `Saruman`'s two SAS drives sit behind an HPE Smart Array, and the `ilo`
      module already walks `1.3.6.1.4.1.232.2`. `cpqDaPhyDrvSmartStatus` was
      there all along, reading `ok(2)` for both. It had no rule.

      The distinction is the whole issue. `IloHardwareDegraded` already reads
      `cpqDaPhyDrvCondition > 2` — the drive's CURRENT condition, which moves
      once redundancy is spent. `cpqDaPhyDrvSmartStatus` is SMART's PREDICTION,
      and it moves while the array still says everything is fine. On a RAID 1
      mirror that gap is exactly what #151 was worried about: the mirror keeps
      serving reads through a dying disk, and the failure only becomes visible
      when the second one goes.

      Enumeration read out of `cpqida.mib` rather than assumed, in HPE's own
      words: `replaceDrive(3)` is *"a S.M.A.R.T predictive failure error"*,
      `replaceDriveSSDWearOut(4)` is approaching the write limit, and `other(1)`
      is the agent being unable to determine anything.

      Two rules, because "replace this drive" and "I can no longer tell" want
      different actions. `IloDrivePredictiveFailure` is `> 2` and **warning, not
      critical** — `IloHardwareDegraded` is critical because redundancy is
      already spent, this fires before that, and paging at the same level for
      both would make the critical one mean less. `IloDriveSmartUnreadable` is
      `== 1` with `for: 1h`, so a controller initialising does not page, and so
      the predictive check cannot go blind quietly — the #63 shape.

      Five test cases, including `ok(2)` staying quiet (both drives read 2
      today, so without it the rule would pass its test while firing for a
      healthy array) and `other(1)` staying quiet for the predictive rule, which
      is what stops someone widening it to `!= 2`.

      **The rest of the estate is still unwatched and that is
      [#351](https://github.com/Gerrrt/HomeLab/issues/351).** Neither option
      #151 proposed fits any more: Scrutiny is a service with its own datastore,
      which ADR-0004 argues against, and `smartctl_exporter` as a container needs
      raw device access — it would be the one container reversing `cap_drop`,
      non-root and `read_only` all at once, to read something the host reads for
      free. The fit is node_exporter's textfile collector, and the catch is that
      it needs root while every timer in the `JOBS` table runs as `robo`.

- **[#214](https://github.com/Gerrrt/HomeLab/issues/214) Catch a broken
      notification path without using it.** 2026-09-06.
      `scripts/check_alert_channels.py`, in three parts, because the question has
      three different homes.

      The failure it exists for: 471 of 493 notifications failed over ten and a
      half hours on 2026-08-31, every receiver at once, because all four read
      their URL from the same directory and it was unreadable inside the
      container. `AlertmanagerNotificationsFailing` fired correctly and could not
      be delivered — the alert about the broken delivery path travelled the
      broken delivery path. `IloBatteryCondition` was firing and undeliverable
      through the whole window.

      **The static half now runs in CI**, which is the part that was missing.
      `render-config.sh` already asserted that every `url_file` has a matching
      `AM_CHANNELS` entry, but only at render time on the monitoring host — so
      "added a receiver, forgot the renderer" failed a deploy rather than a pull
      request. That half needs no secret and no host, so it is pure text and it
      gates a PR. It checks both directions: a `url_file` nothing renders is the
      #214 failure waiting to happen, and a rendered file nothing reads is a
      secret written for no reason.

      `--files` adds **non-empty**, which the existing assertion did not. A SOPS
      key that is present but blank renders zero bytes, passes an `-f` test, and
      makes Alertmanager POST to the empty string.

      `--live` is the one that would actually have caught #214, and it is the
      reason this is a check rather than an alert: it asks what the CONTAINER
      can open, because there the files were present on this host and absent
      inside the container. `make up` runs it after every deploy.

      Deliberately does not ask Alertmanager whether it is healthy, and
      deliberately sends no test notification. A check that depends on the
      delivery path inherits the blind spot that made this last ten hours. Every
      assertion reads a file. The dead man's switch is the other half of the
      answer; it was armed and then tripped on purpose on 2026-09-09 — #288.

      All three failure paths were exercised rather than assumed: a `url_file`
      with no renderer, a rendered-but-empty file, and a container that cannot
      see one. The `wc -c` probe returns 1 on a missing file, so the checker
      reports it rather than crashing on empty output — checked, because that
      branch is the one that runs on the bad day.

- **[#341](https://github.com/Gerrrt/HomeLab/issues/341) Loki is not losing
      log data.** 2026-09-06. The issue — which I filed — said Loki was
      discarding ~185,000 entries a week. Both halves of that were wrong.

      **The arithmetic.** It summed `max_over_time` of a *cumulative* counter
      over 7 days, which includes everything accumulated before the window.
      113,630 of the 146,867 predated it. The true in-window increase was 33,237,
      in a single event.

      **The conclusion.** Every discard was an Alloy restart replaying history,
      in three flavours of one event: `greater_than_max_sample_age` is the docker
      source re-reading a container's log from the start — oracle's `db` has been
      up nine months, so the replay carried an entry stamped 2026-08-11 against a
      168h limit; `too_far_behind` is the journal source replaying its 24h
      `max_age` against a stream already current; `rate_limited` is the same
      replay arriving faster than Loki's default ingestion limit.

      The timings settle it. oracle's agent started 02:37:07 on 09-04 and Loki
      logged its rejection at 02:38:21; this host's started 02:54:07 and its
      rejection landed at 02:54:15. The replayed entries are duplicates already
      in the store, so nothing was lost — Loki refusing them is the system
      working. Nothing has moved since: `greater_than_max_sample_age` flat for
      two days, `rate_limited` zero over 15m, 1h and 3h.

      `LogEntriesDropped` is reshaped around **duration rather than reason**. It
      previously excluded `too_far_behind` by name, which was the wrong axis: it
      silenced one flavour of a benign event, left the other two to page after
      every deploy, and would have hidden a genuine persistently-behind stream.
      A restart burst keeps `rate()` positive for the drain plus fifteen minutes;
      `for: 1h` cannot be satisfied by that and is satisfied by loss that keeps
      happening, so every reason stays in scope.

      The regression test took two attempts to be worth anything. A single-step
      fixture passes under both forms — the rate from one step is positive for
      exactly the window length, one minute short of `for: 15m`. The committed
      fixture climbs over six minutes, which is what a real replay does, and it
      fails at `for: 15m` and passes at `for: 1h`.

- **[#249](https://github.com/Gerrrt/HomeLab/issues/249) Watch the UPS
      self-test schedule.** 2026-09-06. `#93` set `mjolnir` to test itself every
      fortnight and nothing in the stack could see that setting, so the control
      keeping `upsTestResultsSummary` meaningful was itself unmonitored.

      **The vendor MIB turned out not to be the cost the issue expected.** #249
      framed adding PowerNet as "a pinning decision, not a URL" — Schneider
      distribute it as a versioned download rather than a git ref, so the
      options looked like vendoring 2.2 MB into the tree or trusting a moving
      vendor path. Neither was needed: the observium commit this repository
      **already pins** for UPS-MIB carries `mibs/apc/PowerNet-MIB` too. The line
      added is a path against an existing pin, inheriting its argument unchanged.

      One subtree, `1.3.6.1.4.1.318.1.1.1.7.2`, never the enterprise root — the
      `pfTablesAddrTable` lesson one vendor along. Measured against the live
      card: 7 rows, 2 GETBULKs, 0.07s to walk, and end to end the scrape goes
      from 3 packets / 51 PDUs / 56 series to 4 / 58 / 63.

      Two rules, and they are a pair on purpose. `UpsSelfTestScheduleOff` is the
      fast signal, true the moment the card reads `never(5)`;
      `UpsSelfTestStale` is the backstop for a card that says it is scheduled
      and is not. Either alone leaves half the failure.

      The enumeration was read out of the MIB rather than assumed, because an
      older PowerNet enumeration stopping at `twelveWeeks(7)` is in circulation
      and would read this card's `8` as out of range — the real definition runs
      to `fiftytwoWeeks(12)`. A unit test pins `8` as quiet for exactly that
      reason: a rule that fired for the estate's correct setting would be worse
      than no rule.

      `UpsSelfTestStale` counts distinct series over 21 days rather than using
      `for:`, because `upsAdvTestLastDiagnosticsDate` is a DisplayString and
      snmp_exporter renders it as a value-1 gauge carrying the date as a label —
      so "the date changed" is "a second series appeared", and no date parsing
      is needed. It is gated on `up{job="snmp"}` because a dead exporter
      produces no new series either and would otherwise read as a card that
      stopped testing.

      **`tests/ups.test.yaml` did not exist**; nine rules were syntax-only,
      which is the standing #63 objected to. It does now, with seven cases
      covering both new rules — including the dead-exporter trap and the
      long-schedule case that stops someone tidying the expression into
      `<= 5 or >= 10`.

      **A false positive shipped with it and was caught on the live stack twenty
      minutes later.** `UpsSelfTestStale` fired immediately on deploy: a metric
      that has just appeared has exactly one distinct value by construction, so
      "one date in 21 days" was true with one sample in the window. The rule is
      now also gated on `present_over_time(...[1d] offset 20d)`, so the count
      only means what it claims once there are twenty days of history, with a
      regression test. The cost is stated: it says nothing for the first twenty
      days after the metric appears or after a Prometheus wipe, which is correct
      because before then there is genuinely no evidence.

      Still outstanding and not a monitoring question: the proof the schedule
      *runs* rather than merely being set is the date advancing with nobody at
      the card, due around 2026-09-11. As of 2026-09-06 it still reads
      `08/28/2026`. `UpsSelfTestStale` is now what will say so if it does not.

- **[#194](https://github.com/Gerrrt/HomeLab/issues/194) The journal is not
      under-delivered; the measurement was.** 2026-09-06. The issue reported
      Alloy shipping ~1.5% of the host journal. It ships all of it.

      The 1.5% came from `{job="/var/log/journal"}`, and the stream carries
      `job="loki.source.journal.journal"` — Alloy overrides `job` with its own
      component name, so the configured value survives only on `component`. The
      query counted one label set and missed the other. #194's own last "worth
      checking" bullet asked whether the count compared like with like; it did
      not.

      Compared like with like — `journalctl --output=json` entries against Loki
      entries over identical windows — delivery is **100%** (6/6 over 10m, 59/59
      over 1h, 2581/2581 over 6h) and was **98.8%** on 2026-08-31, the day the
      issue measured 1.5%: 28,801 of 29,154 entries. An hourly reconstruction of
      that day matches the host almost exactly once the `count_over_time[1h]`
      one-hour stamp offset is accounted for.

      **What the search did find**, and the reason the issue was worth working
      rather than closing: Loki had been discarding around 185,000 entries a
      week and nothing said so —
      `greater_than_max_sample_age` 146,867, `too_far_behind` 26,398,
      `rate_limited` 11,704. Tracked as
      [#341](https://github.com/Gerrrt/HomeLab/issues/341); the root cause wants
      splitting by source before any limit is changed.

      #194's second acceptance box — "if the journal is genuinely
      under-collected, something detects it" — is closed by two rules in
      `stack.rules.yaml`, both with paired firing and quiet unit tests.
      `LogEntriesDropped` fires on any rejection, with no tolerance band,
      because a dropped line is evidence that no longer exists — except
      `too_far_behind`, which is excluded and which is the difference between a
      usable alert and one that fires on every deploy. An Alloy with no position
      file replays up to 24h of journal on start and Loki rejects nearly all of
      it against a stream that is already current: +19,490 discards from one
      agent start, measured while testing #186. Those entries are duplicates the
      previous agent already delivered. The cost of the exclusion, stated: a
      stream persistently behind rather than briefly replaying is real and this
      will not see it — that is the other half of #341.
      `JournalSourceStopped` asserts `== 0` rather than a tuned threshold, and
      that is only honest because the quietest host was measured: `Saruman`
      reads 3.1 entries an hour at its slowest over 24h, against 37.6 here and
      70.2 on `oracle`. The quiet test fixture is deliberately as slow as
      `Saruman` really is, so a rule written as `< 5/hour` would fail it.

- **[#309](https://github.com/Gerrrt/HomeLab/issues/309) Check shiva's iLO
      firmware against the documents.** 2026-09-06. `check_versions.py` grows an
      `OUT_OF_BAND` table for devices that have a checkable version but are not
      hosts, and `shiva` is its only entry.

      A table rather than a third bespoke comparison, which is what #309 asked
      for and the reason is arithmetic: `morpheus` already needs its own
      extraction because pfSense packs two versions into one string, this is the
      second, and a fourth is how a script ends up unreadable.

      The generic parser genuinely cannot do it. `os_key()` takes the first word
      as the family and the first number as the version, so
      `'Integrated Lights-Out 4 2.82 Feb 06 2023'` becomes `('integrated', '4')`
      against the document's `('ilo', '2.82')` — both halves disagree, and the
      running side is wrong in the way that matters, because the `4` is the iLO
      generation and `2.82` is the firmware.

      Proved it can fail, not just pass: with `network.md` edited to `iLO 2.79`
      it exits 1 with *"says shiva runs 'iLO 2.79'; sysDescr reports 2.82"*, and
      with an unreadable cell it says so rather than passing quietly.

      `neo` stays out, and the reason changed underneath the issue: #309 said the
      switch answers no `sysDescr`, and #310 gave it one. The answer is the
      literal string `"Switch"` — no version — so there is still nothing to
      compare, and a row would produce a permanent SKIP.

- **[#339](https://github.com/Gerrrt/HomeLab/issues/339) Fail when a
      declared timer is not actually installed.** 2026-09-06. `make
      check-timers` now asks `systemctl is-enabled` for every job in the `JOBS`
      table and fails naming the ones that are not.

      Found while landing #335, and the finding was not the new job:
      **`check-versions` had been declared since #292, had a correct unit file,
      and had never been installed.** The weekly documented-versions check
      simply never ran, for two weeks, and nothing said so.

      Nothing *could* say so. `ScheduledJobNeverRan` is exactly the rule for
      "declared but never ran" — `max_age unless on(homelab_job) last_success` —
      and `max_age` is written by `--install`. A job added to the table and
      never installed has NEITHER series, both sides of the `unless` are empty,
      and there is nothing to alert on. The alerting was keyed on the installed
      state while the table is what a pull request reviews, so a row merged
      green and the job did not exist. Checks 1-5 compare the table against the
      `.timer` files, which were present and correct throughout.

      Read-only — `systemctl is-enabled` queries and changes nothing — so it is
      safe inside `make validate`. It can only mean something on the deployment
      checkout, so elsewhere it goes through `skip_offhost()` for the same
      reason check 5 does: a CI runner failing because it has not installed the
      monitoring host's timers would be nonsense. The header comment claiming
      "there is exactly one" such skip was corrected in the same commit.

- **[#335](https://github.com/Gerrrt/HomeLab/issues/335) Run the Loki
      coverage check on a schedule.** 2026-09-06.
      `homelab-loki-coverage.{service,timer}`, daily at 07:45, plus a row in the
      `JOBS` table in `install-timers.sh`. No alert rule was edited: the
      staleness rules join against `homelab_job_max_age_seconds`, so a timer is
      a row in that table and nothing else — the property #99 tested and this
      confirms a second time.

      **Daily, not the weekly the issue proposed, and the window went 7d -> 24h.**
      #335 worried that a 7-day window against a weekly interval barely overlaps,
      so a gap opening and closing inside a week could be missed. That framing
      was wrong twice. The window is not a sensitivity dial — both sides of the
      comparison use it, so a host that goes quiet leaves the denominator as well
      as the numerator and the check goes vacuous rather than wrong. What it
      actually sets is DETECTION LAG: `reach` counts lines over the window, so a
      selector blinded an hour ago still looks reached until the last
      pre-breakage line ages out, and 7d hides a new gap for a week. And the
      overlap worry does not apply to the defect class at all — a rule going
      blind is configuration, it persists until somebody fixes it, so tiling 24h
      windows daily is enough.

      24h is as short as the estate allows, measured rather than picked. Lines
      per host: `Saruman` 15/hour and 186/day against `morpheus` 89,340/day, so
      the quietest host is comfortably present. The cost, stated rather than
      glossed: a host whose *subject* lines are rare — `Saruman` produced two SSH
      accepts in seven days — has none inside 24h, so a real gap there reports as
      a latent WARN instead of a live FAIL. Checked both ways against the
      pre-#261 rules, where 24h still exits 1 on `morpheus`.

      Verified end to end through the wrapper the timer actually calls:
      `run-scheduled.sh --job loki-coverage` exits 0 in 2s and writes the four
      `homelab_job_*` series, and a forced failure advances `last_run` while
      leaving `last_success` behind — which is what lets the staleness rule fire
      on repeated failures rather than only on a stopped timer.

- **[#327](https://github.com/Gerrrt/HomeLab/issues/327) Fail when a Loki
      rule is blind to a host.** 2026-09-06.
      `scripts/check_loki_coverage.py`, against the live Loki, outside `make
      validate` — `check_loki_rules.sh` boots the pinned image against a
      throwaway config with no data and asks whether the rules parse, which is
      the right question for CI and a different question from this one.

      **No expectation table**, which #327 called the hard part and it is: a
      table of which rule should see which host drifts, and a drifting table is
      the defect this exists to catch. Two derived questions instead. Do the
      rule's own stream selectors, unioned across its `or` branches, reach every
      host shipping logs? And for a host they miss, do lines matching what the
      rule *hunts* exist there anyway? The second grades the first — blind to a
      host producing those lines is a live hole, blind to a quiet one is latent
      — and it makes `useradd` never matching on FreeBSD `morpheus` answer
      itself rather than need a row.

      The subject query keeps the rule's positive filters (`|~`, `|=`) and drops
      its negative ones (`!=`, `!~`), and that is load-bearing rather than
      tidy. The negatives are policy — `SshLoginFromUnexpectedSubnet` excludes
      `10.0.50.` and `10.0.99.` — and with them the rule matches nothing
      anywhere, which is indistinguishable from being blind. Keeping them made
      an earlier draft pass over #261.

      Verified both ways against the live store. Against the rules as they stood
      before #261 was fixed it exits 1 on `SshLoginFromUnexpectedSubnet`,
      naming `Saruman` (journal, 2 lines) and `morpheus` (syslog, 46) and
      warning that the four sibling rules cannot reach those hosts either.
      Against the rules as they are now, all eight host-scoped rules reach all
      four hosts.

      The candidate selector is `{log_type=~".+", log_type!="docker"}` and
      #327's trap is why. Loki logs its own query text, so `{host=~".+"}` makes
      a rule match the string of its own line filter: 43,913 lines for
      `SudoFailure`'s pattern over seven days against 2 real ones, 30,365 of the
      difference being `service_name="loki"`. The label is required to be
      *present* rather than only non-docker because 11,721 more are container
      logs from before a labelling change that carry no `log_type` at all, and
      `!=` matches a stream where the label is absent.

- **[#310](https://github.com/Gerrrt/HomeLab/issues/310) Ask the switch what
      it is.** 2026-09-06. `sysDescr` joins the `mokerlink` module; `ifType` was
      walked and deliberately left out. The issue proposed both and named its own
      failure condition for the second — *"26 identical values would answer
      nothing"* — which is exactly what came back: `.1.3.6.1.2.1.2.2.1.3.N = 117`
      on all 26 ports, IANAifType `gigabitEthernet`, uplinks included. It does
      not distinguish the SFP cages, so it costs 26 varbinds a scrape and carries
      no information, and on this switch scrape volume is a safety property.
      Recorded in `generator.yaml` so nobody walks it a third time; the question
      it was for is answered by looking at the rack.

      `sysDescr` went in, and the honest note is that it says nothing either:
      `.1.3.6.1.2.1.1.1.0` is the literal string `"Switch"` with a trailing NUL.
      No model, no firmware, no hardware revision. It is there because the
      switch was the only SNMP target reporting no `sysDescr` at all, and
      because it lights up on its own if a firmware bump ever populates it.

      Measured rather than argued, twice. `snmp-walk.sh` first at the module's
      request shape, per the note that file carries — 1 row, 2 requests, 0.53s,
      the overshoot being `sysObjectID` answering `.1.3.6.1.4.1.27282` rather
      than the zero-length OBJECT IDENTIFIER that makes this switch's
      `ifSpecific` poison a whole response. Then end to end, because a walk
      probe is not a scrape: the pinned exporter run against the live switch
      with the regenerated config, beside a control container on the committed
      one, three interleaved rounds each and identical every time — 31 packets,
      131 PDUs, 1.46s and 136 series with it, against 30, 130, 1.45s and 135
      without.

## 2026-09-04

- **[#103](https://github.com/Gerrrt/HomeLab/issues/103) Give ADR-0008's SSO
  deferral an expiry.** Answered by
  [ADR-0022](adr/0022-expire-the-sso-deferral-when-the-tier-holds-real-data.md):
  the deferral ends on a state rather than a date — the first real secret, photo
  or document in the sensitive tier, any reachability from outside the house, or
  a third account holder, whichever comes first. At the first of those a
  decision gets recorded. Re-accepting is allowed; arriving at the same place by
  never looking is what the expiry removes.

  **Writing it turned up that ADR-0008's substitute for SSO does not exist for
  half the tier.** Per-application TOTP is available on Vaultwarden,
  Paperless-ngx and Home Assistant, and on none of Grafana, Immich or AdGuard
  Home — Grafana OSS has no MFA in any edition, Immich's upstream has declined
  it and points at OAuth, and AdGuard has one password-only admin. Grafana is
  the only one of the six deployed, so the thing ADR-0008 offered *in place of*
  SSO has never been available here, and for those three an identity provider is
  the only route to a second factor rather than a heavier alternative to one.
  What is outstanding belongs to #102: TOTP enrolled at first login on the three
  that can carry it, and the mini PC's disk encryption decided at build time
  rather than inherited from `prometheus` — a vault behind one factor on an
  unencrypted disk is not the bet `SECURITY.md` accepted for a metrics
  dashboard.

- **[#122](https://github.com/Gerrrt/HomeLab/issues/122) Settle who reaches the
  family's credentials, photos and documents when the estate is down.** Answered
  by [ADR-0023](adr/0023-keep-the-household-recovery-path-outside-the-estate.md),
  and the answer is that **no sensitive-tier service has to stay reachable** —
  one mini PC cannot be made highly available, and every way of pretending
  otherwise adds components that can take it down. The constraint is on the path
  instead: nothing the household needs in an emergency may have the estate on its
  only route. Four classes, falling due on ADR-0022's triggers — the household's
  own credentials recoverable without Vaultwarden and opened once from the other
  person's device; an encrypted off-estate copy of Immich and Paperless-ngx whose
  staleness is visible; nothing on the break-glass card depending on a
  certificate this estate issues; and nothing physical operable only through Home
  Assistant.

  **Writing it turned up that off-host is not off-estate.** `oracle` holds the
  firewall export precisely so it is not on the machine it protects (ADR-0015,
  #92) — and it is on the same VLAN, rack, power feed and room as the mini PC
  would be, so every failure this issue is about reaches both in one event. Two
  smaller findings went the other way: ADR-0010 already keeps name resolution
  alive when the mini PC dies, which is a dependency of every out-of-estate path
  and is met by accident of a decision made for other reasons; and ADR-0011's
  break-glass card already says "where credentials are", a sentence that goes
  false the day Vaultwarden holds anything real. Nothing here is built — the
  preconditions land on #131, #132, #133 and #134.

- **[#114](https://github.com/Gerrrt/HomeLab/issues/114) Set memory limits on
  the six services.** Done 2026-09-04, on seven — `blackbox-exporter` joined the
  stack after the issue was written. The gate this entry named was explaining
  the 2026-08-29 hour in which `loki` and `alloy` both peaked, and that is what
  unblocked it: Loki's RSS tracks the ingest rate through it minute for minute
  — ~100 MiB at 3 lines/s until 06:15, 461 MiB the minute 5,501 lines/s
  arrived, 1,015 MiB at 06:29, and back to 107 MiB nine minutes after the flow
  stopped. The source is [#286](https://github.com/Gerrrt/HomeLab/issues/286):
  `make backup` pipes each volume's gzip stream to a container's stdout, and
  Alloy tails every container on the socket, so the archives come back through
  the log pipeline. The compactor cycling and the 400s in the logs are a Loki
  shedding load, not the cause — which is the reading that has to be got right,
  because it is the difference between a ceiling sized for a self-healing blip
  and one sized for a recurring bug. It recurs: 577 MiB on 09-04.
  The other half was the method. `3x every peak` did not fit the machine because
  it was being read off the working set, which includes reclaimable page cache:
  `alloy`'s 512 MiB peak is 221 MiB of anonymous memory and the rest cache from
  walking `/rootfs`, and `mem_limit` bounds a cgroup the kernel reclaims cache
  from before it kills anything. Sized from `container_memory_rss` instead, with
  the multiplier chosen per service rather than flat, the seven limits sum to
  5120 MiB against 7816 MiB of RAM. `loki` gets the loosest ratio and the
  largest number for the reason above; the issue had listed it among the
  low-risk services to start with, on a 152 MiB peak from a six-hour window.
  `memswap_limit` equals `mem_limit` everywhere, so the stack cannot page into
  the unencrypted `/swap.img` — left unset it defaults to twice `mem_limit`,
  which would have made that exposure worse rather than better.
  Enforcement and detection stay uncoupled, which is the whole reason
  [#63](https://github.com/Gerrrt/HomeLab/issues/63) is a separate issue:
  `ContainerHighMemory` still measures against `machine_memory_bytes`, and the
  limit-relative `ContainerNearMemoryLimit` is a complement with its own
  `promtool test rules` cases — including one that fails if the numerator is
  ever "simplified" from RSS to working set, and one that fails if the
  divide-by-zero guard is dropped.
  [#71](https://github.com/Gerrrt/HomeLab/issues/71) had already taken the half
  that was sizeable without any of this: `pids_limit`, because tens of threads
  against a 10,000-thread abort is two orders of magnitude of daylight, and a
  byte ceiling on the TSDB, which is at a measurable steady state at day 28
  of 30.

- **[#102](https://github.com/Gerrrt/HomeLab/issues/102) Turn on the AdGuard
  probe once the machine exists.** The failure
  [ADR-0010](adr/0010-keep-the-resolver-on-the-gateway.md) chose on purpose:
  filtering fails open, so losing it costs advertisements rather than
  connectivity and nobody in the house reports it. That is
  [#90](https://github.com/Gerrrt/HomeLab/issues/90)'s shape one service over —
  a filter that is dead and one that is merely quiet look identical from
  outside — and the mechanism is the blackbox exporter that now exists.

  **The detection is written, and it is the target that is blocked, not the
  work.** [#126](https://github.com/Gerrrt/HomeLab/issues/126) — the same
  failure, filed twice — landed the two `dns` modules, `AdGuardNotAnswering`,
  `AdGuardNotFiltering` and their unit tests on 2026-09-04, with all four states
  measured against a real AdGuard Home first. The entry above was right that a
  probe cannot go through `morpheus`, right that "answering" and "filtering" are
  two questions, and wrong about only one thing: what could not be written today
  was the *target*, not the rules. It sits commented out in
  [`targets/blackbox-dns.yaml`](../stacks/observability/prometheus/targets/blackbox-dns.yaml)
  under its own scrape job, because
  [#102](https://github.com/Gerrrt/HomeLab/issues/102) has not bought the
  machine and Unbound is not forwarding to it — a target written before then is
  red from the moment the file loads, which is the check
  [`targets/blackbox.yaml`](../stacks/observability/prometheus/targets/blackbox.yaml)
  has already agreed not to ship. Uncommenting it is two lines and a verify,
  and it belongs to #102.

  **This entry was headed #123 until 2026-09-04**, and is re-headed rather than
  deleted because the work outlived the issue. #123 asked whether moving DNS off
  the gateway adds a quiet way to lose the internet; ADR-0010 and the
  verification appended to it answered that, and #123 closed. #126 was the same
  detection filed separately and closed with it. What survived both is the
  paragraph above, which is #102's to land — so it is filed under #102 here
  rather than left pointing at a closed issue, which is the failure this file
  keeps finding in itself.

  What is left outside this repository: one line for the family runbook in
  `Gerrrt/Lemmiwinks` covering *filtering is down and the internet is fine*,
  which presents as advertisements returning rather than as an outage. Held
  until the machine exists, for the same reason the target is — today there is
  no filtering to lose, so it would describe a symptom that cannot occur. Two
  edits there come due in the same sitting: the "there isn't a Pi-hole" bullet
  in `runbooks/dns_is_broken` stops being true as written, and that page's
  source note deserves a line saying this was the one thing that did need
  writing. A note to whoever maintains those pages, not a tenth step in the walk.

- **[#309](https://github.com/Gerrrt/HomeLab/issues/309) Check `shiva`'s iLO
  firmware version too.** [#292](https://github.com/Gerrrt/HomeLab/issues/292)
  scoped `check_versions.py` to the Compute table in `hardware.md`, which is the
  list of hosts rather than of devices. `shiva` is not in it — correctly, being
  the BMC on the same physical box as `Saruman` — but since #292 it is the only
  device outside that table with both halves of a checkable claim: `network.md`
  gives it `iLO 2.82`, and its `sysDescr` is already scraped, answering
  `Integrated Lights-Out 4 2.82 Feb 06 2023`. So the only thing keeping it
  unchecked is a scoping line. **It is not a one-line change**, because the
  generic parser misreads both sides — `os_key` takes the first word and the
  first number, giving `('integrated', '4')` against the documented
  `('ilo', '2.82')`, and that `4` is the iLO *generation*, not the firmware. It
  needs a per-device extraction rule, the way `morpheus` already has one. Worth
  doing because a BMC that can power-cycle the hypervisor and mount virtual
  media, on the segment ADR-0014 exists to contain, is the first thing anyone
  checks against an advisory.

- **[#311](https://github.com/Gerrrt/HomeLab/issues/311) Collect the Proxmox VE
  version from `Saruman`.** The other host #292 left uncovered, and a different
  problem from #309: that one is parsing, this one is collection. Nothing on the
  wire carries the number `hardware.md` claims. `node_os_info` reports `Debian
  GNU/Linux 13 (trixie)` — the base PVE 9 is built on, unrelated numbering — and
  `node_uname_info` reports `7.0.14-12-pve`, which confirms Proxmox and gives
  the *kernel* version. So `Proxmox VE 9` is currently unfalsifiable, which is
  the condition #292 existed to remove. The documents are not wrong: recording
  `Debian 13` would not tell a reader what the box is. **The collection is the
  easy half** — the textfile collector is already enabled in `config.alloy` and
  `deploy-agent.sh` already creates its directory on agent hosts, so a `.prom`
  file reaches Prometheus through the agent already there. The awkward half is
  where the thing that writes it lives: the monitoring host cannot reach VLAN 30
  — TCP/22 to `10.0.30.110` does not open — so this cannot be another entry in
  the `JOBS` table, and wants a local timer on a host this repository can only
  reach through a person.

- **[#98](https://github.com/Gerrrt/HomeLab/issues/98) Device joins as events.**
  Answered by
  [ADR-0019](adr/0019-read-device-joins-from-the-dhcp-server.md), which keeps
  the issue's landing site and changes its source. The events belong in Loki
  and in `security.rules.yaml` — that part was right. But "the eero API" is a
  cloud API: there is no local one, the integration everyone means is a HACS
  component polling `api-user.e2ro.com` every 120 seconds, and it cannot log in
  with an Amazon-linked account. Routing a question about this network's own
  wire through Amazon makes the answer late and makes it disappear whenever the
  WAN does. **`morpheus` already knows.** The eeros are bridged, Kea serves
  every segment, and 1,200 lease lines a day are one pfSense checkbox from the
  1514 listener that already carries filterlog. Three rules land in the `dhcp`
  group: first lease on Hicks in seven days (warning), the same on Winterfell
  (critical, and zero in 13 days of logs), and `DhcpLeaseLogsStopped`, because
  the other two fail silently. Measured cost on Hicks: about one alert every
  three days, and every one of the five in the sample was worth a look — two of
  them an OUI the inventory places on Skids. **No longer blocked behind
  ADR-0008's sensitive tier**, and leaves are dropped rather than deferred: 9
  releases against 4,732 allocations in four days, and a departure is not a
  security event. What is left is ticking **DHCP Events** on `morpheus` —
  before the rules deploy, or `DhcpLeaseLogsStopped` fires truthfully — and
  reading the first week, which is one alert per device and therefore an
  inventory check.
  → [runbook](runbooks/ship-firewall-logs.md)

- **[#292](https://github.com/Gerrrt/HomeLab/issues/292) Detect pfSense
      version drift from the box.** 2026-09-04. `sysDescr` joins the `pfsense`
      SNMP module and `scripts/check_versions.py` compares what the documents
      claim against what the hosts report, weekly. The drift that prompted it —
      `morpheus` recorded as pfSense CE 2.8.1 on FreeBSD 15 in eleven places
      while running 2.9.0-RELEASE on FreeBSD 16.0-CURRENT — was corrected by
      hand in [#283](https://github.com/Gerrrt/HomeLab/pull/283) after a human
      noticed, which is the standing this file says is not good enough.

      **pfSense sets `sysDescr` explicitly**, so one string carries both
      versions: `pfSense morpheus.matrix.elysium 2.9.0-RELEASE FreeBSD
      16.0-CURRENT amd64`. It was absent only because the OID was not in the
      module. Probed with `snmp-walk.sh` first, per the mokerlink note — 1 row,
      1 request, 0.47s — and the generator resolves it to a GET of `.0`, so no
      GETBULK is issued at scrape time. Regeneration added exactly one metric.

      The check is deliberately out of `check_docs.py` and out of `make
      validate`: that script compares documents to repo files and runs in CI,
      which has no route to the stack. It compares release lines rather than
      full strings, because the tables record `Ubuntu 24.04 LTS` where the hosts
      report `24.04.4` and a check that fires the day after every update is one
      that gets switched off. It also covers the single live version claim in
      prose — `enable-suricata.md`'s "morpheus now runs 2.9.0-RELEASE" — which
      #283 introduced while fixing this very drift.

      **Deploying it found a bug that no stub could have.** `sysDescr` is not
      `morpheus`-only: the `ilo` module walks it too, so the query returns two
      series and `shiva` sorts first. The runbook check took the first series
      carrying a three-part version, which is correct only because the iLO
      firmware is `2.82` — two parts. An iLO numbered `2.82.1` and it would have
      reported the BMC's firmware under the firewall's name: a confident,
      specific, wrong finding, which is worse than no check.
      [#306](https://github.com/Gerrrt/HomeLab/pull/306) selects by device
      instead. Verified against the running stack after convergence: `morpheus`
      moved from SKIP to PASS on both table rows and the prose claim.

      What it does not cover is tracked rather than assumed:
      [#309](https://github.com/Gerrrt/HomeLab/issues/309) for `shiva` and
      [#311](https://github.com/Gerrrt/HomeLab/issues/311) for `Saruman`.

- **[#105](https://github.com/Gerrrt/HomeLab/issues/105) Confirm the
      unconfigured Snort package actually went.** 2026-09-04. It did.
      `pkg info` on `morpheus` lists `pfSense-pkg-suricata` and `suricata` and
      no Snort of any kind, so ADR-0006's line 49 was describing a fact and the
      runbook prerequisite asking for the removal was describing a job already
      done. The prerequisite is gone from
      [`enable-suricata.md`](runbooks/enable-suricata.md) §0; the ADR stands as
      written.

      **What "removed" left behind is worth knowing before the next package is
      uninstalled.** pfSense removed the package but honoured
      `forcekeepsettings`, so `config.xml` kept a `<snortglobal>` stanza — and
      inside it `snort_alerts:col2:open`, a widget record pointing at a
      `snort_alerts` widget no longer on disk; only `suricata_alerts.widget.php`
      is there. `/var/log/snort/` also survived, holding one 111-byte
      rules-update log from 2025-10-30. The `snort`-named keys under
      `<suricata>` — `snortcommunityrules`, `enable_snort_custom_url` — are not
      residue at all: they are Suricata's own names for the Snort Community
      ruleset options, both `off`, and were left alone.

      **Both are now cleared.** `config_del_path()` and `write_config()` over
      SSH for the stanza, `rm -rf` for the log directory, with an encrypted
      off-host export taken either side. Not because the residue was dangerous
      — nothing ran, updated or listened, and the live dashboard reads
      `<widgets><sequence>`, which never referenced `snort_alerts`, so nothing
      was even visibly broken. It went because of the one line in the stanza
      that was not inert: `<forcekeepsettings>on</forcekeepsettings>` is what a
      future `pkg install pfSense-pkg-snort` would have read its settings back
      out of, so leaving it meant a reinstall resurrecting a half-configured
      Snort rather than starting clean — the 1am mistake this issue was opened
      about, deferred rather than closed.

      Verified after the write: 88 user-defined rules, the same count the
      pre-change export recorded; `<widgets><sequence>` byte-identical;
      Suricata still on `igc0.20` and `igc0.10` under the same PIDs, never
      restarted; web UI answering 200. `write_config()` leaves its own audit
      line in the config revision log, so the word `snortglobal` still appears
      once in `config.xml` — as the description of the change that removed it.

- **[#97](https://github.com/Gerrrt/HomeLab/issues/97) Work out DNS for the
      MokerLink management UI** so it is not reached by IP. 2026-09-04. Answered
      by [ADR-0018](adr/0018-name-the-switch-and-leave-its-ui-on-plain-http.md),
      which splits the issue in two and grants one half. The name is a host
      override like any other — `neo` → `10.7.7.2` — and was never blocked
      behind ADR-0008, because ADR-0010 keeps the overrides on Unbound whatever
      AdGuard does. **The certificate half is closed as unavailable rather than
      pending:** the switch has no TLS listener and no way to import one,
      checked against the device on 2026-09-04. That is its third firmware limit
      after #84 and #85, and the argument for replacing it — where TLS
      management belongs in the selection criteria next to SNMPv3.

      Both halves were already settled when this file still listed the granted
      one as outstanding. Confirmed while verifying
      [#123](https://github.com/Gerrrt/HomeLab/issues/123): `neo` → `10.7.7.2`
      is one of six host overrides read off `morpheus` on 2026-09-04, and the
      `via: dns` twin probes green from the running exporter (`probe_success 1`,
      `probe_http_status_code 200`, lookup 0.9 ms). The entry outlived the work
      by a day, which is the failure this section exists to prevent.

- **[#100](https://github.com/Gerrrt/HomeLab/issues/100) Automate the Grafana
      dashboard export step.** 2026-09-04. `make dashboards-export` pulls every
      dashboard back by uid and writes it over the file, so the loop is edit →
      one command → `git diff` rather than a hand copy out of the JSON Model
      panel — manual, and therefore skipped under pressure, which is what this
      file said about it.

      **The issue's design could not work as written, and finding out why is
      most of what this was.** The plan was to pull each dashboard from the API
      and write it back. But `allowUiUpdates` was `false`, and that does not
      mean what the issue assumed it meant: Grafana does not discard a UI edit
      at the next restart, it refuses to *store* one at all —
      `POST /api/dashboards/db` answers `400 Cannot save provisioned
      dashboard`. So the API could only ever return the file it was provisioned
      from. Every export would have been a clean no-op over the very edit it
      existed to capture, exiting zero and writing nothing while `git diff`
      reported no change to something plainly different on the screen. Measured
      against the running stack before anything was built: the API's copy of
      `homelab-docker` was identical to the committed file in every field but
      `id` and `version`.

      So `allowUiUpdates` is now `true`. The JSON stays the source of truth —
      a file change re-provisions over Grafana's copy — but an edit now survives
      long enough to be exported. What `false` bought for free was that the
      running dashboard and the committed one could not disagree, and that is
      bought back rather than dropped: `ARGS=--check` writes nothing and exits
      non-zero when Grafana holds an edit git does not, and the daily
      `dashboards-drift` timer runs it, so forgetting to export ages into a
      stale job with an alert behind it. The rules in `backup.rules.yaml` join
      against the `JOBS` table rather than naming jobs, so it needed no rule.

      Two things found on the way, both of which would have made the diffs
      unreadable. Grafana serialises keys **alphabetically** at every level,
      while these files put `uid`, `title` and `description` first — a naive
      write-back would have reordered every key in all seven and buried the one
      line that changed, so the committed order is preserved and only new keys
      are appended. And Grafana persists whatever the browser was showing at
      save time, so the time picker's range and each variable's selection are
      read back out of the file rather than taken from the API: without that,
      one person's afternoon of debugging silently becomes everyone's default
      time range. Those fields are the one thing the round trip will not write,
      and the dashboards README says so.

      The round-trip check the issue asked for boots the pinned Grafana image,
      provisions the committed JSON into it and reads it back, which is what
      keeps an export from arriving as noise. It also asserts that a save to a
      provisioned dashboard is still accepted — the condition the whole feature
      depends on and the one it cannot detect for itself, since flipping the
      flag back breaks the export silently. Verified in both directions: with
      `allowUiUpdates: false` the check fails and names the setting.
      → [`grafana/dashboards/README.md`](../stacks/observability/grafana/dashboards/README.md)

- **[#126](https://github.com/Gerrrt/HomeLab/issues/126) Notice when the
      house stops filtering DNS.** 2026-09-04. Also the monitoring half of
      [#123](https://github.com/Gerrrt/HomeLab/issues/123), which describes the
      same failure and whose entry under Monitoring has been corrected: the
      rules were writable today, only the target was not.
      [ADR-0010](adr/0010-keep-the-resolver-on-the-gateway.md) left the public
      upstreams in Unbound's forwarder list so that a dead AdGuard costs
      filtering rather than connectivity, and that trade converts a loud
      failure into a silent one: the only symptom is advertisements
      reappearing, which nobody reports. Two `dns` modules in
      `blackbox/blackbox.yaml` and two rules in a new `dns.rules.yaml`.
      `AdGuardNotAnswering` asks whether it answers at all; `AdGuardNotFiltering`
      asks whether it is still *blocking*, which is the quieter failure — a
      blocklist that silently stopped updating leaves a perfectly healthy
      service filtering nothing. Both `warning`, so they route to `default`
      rather than `urgent`: nothing is down and nobody is blocked.

      **The whole design is in where the probe is aimed.** A query through the
      normal resolver path always passes, because the fallback is doing its
      job, so both probes go straight at port 53 on the filter under their own
      scrape job — separate from `blackbox` because `EndpointUnreachable` is
      critical and routes to `urgent`, and because `EndpointNameNotResolving`
      joins on `name` in a way that means nothing when the target is itself a
      resolver. `AdGuardNotFiltering` carries an `and on (name)` join so a
      stopped AdGuard raises one alert and not two, and `tests/dns.test.yaml`
      asserts that silence — the #63 hazard, since a join that stops matching
      passes `promtool check rules`.

      All four states were measured against a real AdGuard Home running the
      default filter before either rule was written: healthy, blocklists not
      loaded, blocking mode changed, and stopped — plus the trap itself,
      Unbound at `10.0.99.1`, which answers the liveness probe and fails the
      filtering one. The canary is `doubleclick.net`, a real blocklist entry
      rather than a rule of our own, because a custom rule would keep working
      while every downloaded list failed to load.

      **The targets are written out and disabled**, the same call #91 made for
      the iLO and pfSense UIs: AdGuard does not exist until #102 buys the mini
      PC, and a probe enabled today would report a service down from the moment
      the file loaded. The scrape job ships anyway, so turning them on is a
      file_sd append with no restart. Enabling them belongs to #102.

## 2026-09-03

- **[#249](https://github.com/Gerrrt/HomeLab/issues/249) Scrape the UPS
  self-test schedule.** [#93](https://github.com/Gerrrt/HomeLab/issues/93) left
  `mjolnir` testing itself every fortnight and nothing able to see that it does.
  The schedule, the last-test date and the last result are all PowerNet OIDs and
  the `apc_ups` module walks the standard UPS-MIB only, so a card that reverts
  to `never(5)` produces no alert and no changed metric — `upsTestResultsSummary`
  holds `1` (donePass) forever. The missing pack was visible in a MIB already
  walked; the missing schedule is not, which is the same failure one level up.
  The real cost is not the two rules but a pinning decision for APC's MIB in
  `scripts/snmp-mibs.sh`, which has no first-party git ref to point at.
  → [runbook](runbooks/fit-the-ups-battery.md)

- **[#251](https://github.com/Gerrrt/HomeLab/issues/251) Put the wiki on
  `oracle` into the repository, and back up its database.** ADR-0015 ratified a
  host whose main service is not described anywhere here: `wiki` and its
  Postgres were created by hand in November, the content volume is anonymous,
  nothing copies either volume anywhere, and `/etc/wiki/.db-secret` is mode
  664. The pages survive a disk failure because Wiki.js syncs from the
  Lemmiwinks repository; the accounts, history and configuration do not.

- **[#93](https://github.com/Gerrrt/HomeLab/issues/93) Replace the UPS
      battery, delete the silence, put the card under scheduled test.**
      2026-09-03. The first two steps were done on 2026-08-28: an APCRBC115 into
      `mjolnir`, `upsTestResultsSummary` `4` (aborted) → `1` (donePass) at
      22:45 UTC, and the `UpsSelfTestFailed` silence
      `54f1715c-e57b-4322-8a6d-5435bc8e1bd8` deleted at 23:14 rather than left
      to lapse on 2026-09-20 — nine minutes after the proving reading instead
      of before it, which is the inversion the runbook exists to prevent and
      which cost nothing only because the test passed.

      The third step turned out to need checking rather than doing. The card
      reads `upsAdvTestDiagnosticSchedule` `8` (biweeklySinceLastTest), with
      `upsAdvTestDiagnosticsResults` `1` (ok) and
      `upsAdvTestLastDiagnosticsDate` `08/28/2026`. Six files had been asserting
      the opposite since the fit; they now say what the device says. Whether the
      schedule was set at the rack or has been the default all along, the NMC
      will not say after the fact.

      **Nothing watches it.** All three are PowerNet OIDs and the `apc_ups`
      module walks the standard UPS-MIB only, so a card that reverts to
      `never(5)` produces no alert and no changed metric — `upsTestResultsSummary`
      would simply hold `1` forever. Closing that means adding APC's MIB to
      `scripts/snmp-mibs.sh`, which is a new vendor source with its own pinning
      decision; it is filed as
      [#249](https://github.com/Gerrrt/HomeLab/issues/249) rather than done
      here. Until it is, the check is
      `scripts/snmp-walk.sh --device mjolnir 1.3.6.1.4.1.318.1.1.1.7.2`, and
      what proves the schedule *runs* rather than merely being set is that date
      advancing unattended, due around 2026-09-11.

      Two smaller findings. `upsBasicBatteryLastReplaceDate` still reads
      `08/15/2026` for a pack fitted on the 28th, so the card's battery-age
      accounting is keyed to a date on which its own self-test was still
      aborting over an empty bay. And runtime is a poor proof of a real pack on
      this UPS: since the fit it has sat on exactly `63` — the fabricated
      value — for 744 of 764 samples. Voltage moving across `540`-`549` is the
      comparison that actually discriminates.
      → [runbook](runbooks/fit-the-ups-battery.md)

- **[#91](https://github.com/Gerrrt/HomeLab/issues/91) Probe the services
      this was filed for, and probe TLS expiry.** 2026-09-03. Seven named, five
      probed, plus the one the sentence about "four devices" implied: Grafana
      by name and by address through a new `http_2xx_lab_ca` module that
      verifies the chain against `certificates/ca.pem` (now mounted into
      blackbox-exporter, CA only); Prometheus and Loki at the address the
      agents push to, so a mis-set `BIND_ADDR` fails the probe while every `up`
      stays green; Alertmanager on the compose network, the only network it is
      on; the switch UI, which is plain http and drops 443; and the APC card,
      https-only with a self-signed certificate, through `http_2xx_self_signed`.
      `TlsCertificateExpiringSoon` at 30 days and `TlsCertificateExpiryImminent`
      at 7 read `probe_ssl_earliest_cert_expiry` off the handshake, aggregated
      per certificate so Grafana's two URLs raise one alert, the critical
      inhibiting the warning. Every enabled target was probed through the new
      modules from a throwaway exporter on the compose network before landing,
      and the lab-CA module was checked to *refuse* the APC card's certificate.

      Two of the seven are written into `targets/blackbox.yaml` and disabled.
      From `10.0.99.20` the iLO and the pfSense UI both time out, and neither
      is a fault: VLAN 99 → 30 passes SNMP and nothing else, and "Block HTTPS to
      pfSense" on igc0.99 is an explicit rule. Each needs one pass on the
      Winterfell interface, written out beside the target, and each is a
      segmentation decision to record in ADR-0013's table when made — the
      pfSense one hands a host with two unauthenticated push ports a path to
      the firewall's login page. #235 kept the iLO on the lab segment
      (ADR-0033), so the iLO probe still needs its `99 → 30:443` pass.

- **[#90](https://github.com/Gerrrt/HomeLab/issues/90) Detect Suricata
      being dead.** 2026-09-03. The roadmap line said the SNMP module does not
      expose a heartbeat; the firewall's agent already did. `bsnmpd` on
      `morpheus` loads `snmp_hostres.so`, so HOST-RESOURCES-MIB `hrSWRunTable`
      is served — 94 rows, 0.04s for a full walk — with one `suricata` row per
      interface and the interface in `hrSWRunParameters` (`-i igc0.20 …`),
      indexed by pid+1 and renewed on every rule update. The `pfsense` module
      now fetches those rows and nothing else from the table, through a
      dynamic filter on `hrSWRunName`, with a `DisplayString` override because
      both string columns are `InternationalDisplayString` and would otherwise
      arrive as hex. `SuricataStopped` in `prometheus/rules/ids.rules.yaml` is
      "declared but not running" per interface, gated on the scrape being up,
      unit-tested against the rows as morpheus read them. It proves the process
      is alive, not that it detects; the runbook's test alert still owns that.

      Proved live the same day. The Degens instance was stopped at 04:49:59
      UTC; `SuricataStopped` for `igc0.10` alone went firing at 05:00:49
      (10m50s) and reached the `security` receiver, Skids stayed quiet. Started
      again at 05:01:12, resolved at 05:03:00 with the row back under index
      `90324` for pid `90323`. A full package restart at 05:03:23 — the shape
      of the daily rule update — never reached firing. Scrape cost for the
      module went from nothing measurable to 0.26s.

## 2026-09-02

- **[#89](https://github.com/Gerrrt/HomeLab/issues/89) Extend Suricata to
      Degens (VLAN 10).** 2026-09-02. Second interface, twelve days after the
      first, alert-only on both. Its alerts are told apart from Skids' by the
      syslog facility — the one per-interface setting pfSense puts on the wire
      — which `syslog.alloy` maps to `interface`; both Loki rules and the
      dashboard split on it. Proven per interface with the §4 test rules: the
      first real alert arrived two seconds after the engine started, labelled,
      and was the same stream-timestamp signature that is 79% of Skids.

      Two things the pipeline test found on the way. *Restart* on the
      interface left the process stopped until started by hand, and loading
      the ruleset then took 35 seconds — a test visited in that window fires
      nothing and looks like a broken pipeline. And a guest iPhone with
      iCloud Private Relay produced no plaintext DNS or HTTP at all, so neither
      test rule could fire from it; the engine's own `alerts.log` on the box is
      what separates "never fired" from "fired and lost". Both are in the
      runbook now. The fortnight comparison of that shared signature is dated
      2026-09-16 there. → [runbook](runbooks/enable-suricata.md)

- **[#76](https://github.com/Gerrrt/HomeLab/issues/76) Replace `shiva`'s
      Smart Storage Battery.** 2026-09-02. Spare `815983-001` fitted;
      `Saruman` was off 22:30–22:58 UTC. The first scrape after it came back
      read chassis 0 battery 1 at `cpqHeSysBatteryCondition` `2` (ok) and
      `cpqHeSysBatteryStatus` `1` (noError), down from `4` and `13`, with serial
      `6EZBN0FB2431YM` where the failed pack was `6EZBN0CB29N3YZ` — a different
      part being read, not the old one reading differently. The Smart Array
      re-enabled its cache on the same scrape: `cpqDaAccelStatus` `5` → `3`
      (enabled), `cpqDaAccelBackupPowerSource` `1` → `4` (smartbattery),
      `cpqDaAccelBattery` `6` → `2`, and the three controller rollups that had
      read `3` (degraded) since 2026-08-18 back to `2`. `cpqDaAccelBadData`
      stayed `2`: nothing dirty was lost at either end.

      The silence `bfdfff66-d9c3-4df4-9495-f1f38ebf93c1` was deleted at 23:11
      UTC rather than left to expire on 2026-10-01, so `IloBatteryCondition`
      and `IloWriteCacheDisabled` are live again over the new part. Deleted
      nine minutes *after* the proving reading, not before — the UPS
      inversion again. It cost nothing because both rules carry a `for:`
      longer than nine minutes, which is the rule shape being kind, not the
      procedure working.

      **Two readings did not move, and neither is alerted on.**
      `cpqDaAccelWriteCachePercent` / `ReadCachePercent` still read `0` / `0`
      ten minutes in, where a P440ar normally reports a ratio; the controller
      says the cache is enabled and reports no split. And
      `cpqDaAccelFailedBatteries` still reads `1`, unchanged from the failed
      pack. Both are named in the runbook with the `ssacli` check on `Saruman`
      that resolves the first; the metrics before 2026-09-02 show the failed
      pack and a write-through array, which any range crossing that date will
      include.

      **The `ssacli` check ran on 2026-09-19, seventeen days later, and the
      first reading is a blind spot, not a fault.** `Cache Ratio: 10% Read /
      90% Write`, `Battery Backed Cache Size: 1.8`, LD 1 `Caching: Enabled` —
      while `cpqDaAccelWriteCachePercent` and its three siblings still read
      `0`. The iLO does not populate those columns on this hardware; the
      ratio was set and the cache was absorbing writes all along, which the
      fit's fio then showed as a 7.2K mirror completing 4 KiB writes in 1.3
      ms. No `modify cacheratio=` was ever needed. `cpqDaAccelFailedBatteries`
      `1` is still unexplained and still not alerted on. Recorded by #527;
      this issue stays closed.
      → [runbook](runbooks/replace-the-smart-storage-battery.md)

- **[#88](https://github.com/Gerrrt/HomeLab/issues/88) Deploy Alloy to
      `Saruman` and `oracle`.** 2026-09-02. One script,
      `scripts/deploy-agent.sh`, for both: the compose service written out as
      `docker run` for a Docker host, and the `.deb` matching the compose tag
      for a host that should not run Docker, which a Proxmox hypervisor is. The
      agent config became a directory of three files so the native package
      loads no Docker components and opens no syslog port on the hypervisor's
      real interface.

      `oracle` turned out to have been the actual gap. It was deployed by hand
      on 2026-08-30 and by 2026-09-01 was running a version behind compose, as
      `--privileged`, with the config it was copied with — no self-scrape, so
      `oracle-alloy` never existed and nothing said so — and no volume for its
      WAL. The runbook's verification could not fail: Alloy logs to stderr and
      the grep read stdout. Redeployed with the script; three jobs now.

      `Saruman` needed a decision, not a deploy: ADR-0007 said it does not
      remote-write to Winterfell and ADR-0012 assumed it does. Resolved for the
      hypervisor's own telemetry only, over one unlogged pass above the
      ADR-0014 tripwire; both ADRs carry a note. The rule and the run are the
      operator's, from Hicks, since 99 → 30 is closed.

      Two more things found on the way, neither fixed here. Since #188 every
      Docker-host agent logs cAdvisor's `rootDiskErr` every few minutes —
      root without `DAC_READ_SEARCH` cannot always size overlay layers —
      partial, nothing charted depends on it, and nobody wrote it down; the
      deploy gate ignores exactly that line. And a throwaway `alloy run` on the monitoring host resolves
      `prometheus` through the host's DNS and pushes into the live stores:
      four `instance="smoke"` series and a silenced `RemoteWriteJobStale`,
      because there is no admin API to delete them.

## 2026-09-01

- **[#229](https://github.com/Gerrrt/HomeLab/issues/229) The switch LAN still
  carries pfSense's stock *Default allow LAN to any*.** `10.7.7.0/24` reaches
  every VLAN; `network.md` said "Nothing". Bounded by that segment holding only
  the switch — which is also the device whose SNMP agent serves GETBULK to any
  short community (#84) and stays on v2c until #444 replaces it — ADR-0036
  moved #85 to the iLO and the UPS card, and the switch is no longer in that
  issue. Lower risk than #228: getting it wrong
  costs SNMP polling of `neo`, which is monitored.

- **[#87](https://github.com/Gerrrt/HomeLab/issues/87) Add `ifXTable` (64-bit
      counters) to the `mokerlink` module.** Swapped in rather than added: the
      64-bit `ifHCInOctets`/`ifHCOutOctets` replaced the 32-bit pair, so the walk
      stayed at five columns and the load on a switch that has wedged under
      polling stayed where it was. Each column was fetched first with the new
      `scripts/snmp-walk.sh`, at the exporter's own request shape, and the low
      32 bits matched the live counters on every busy port.

      Two things found on the way went with it. `SwitchCounterWrapSuspected`
      could never fire — `rate()` never goes negative — so it was deleted, not
      re-pointed. And no switch metric had ever carried an `ifDescr` label: the
      generator comment said "label lookup" but no lookup existed, so every
      port name in the dashboard and the `SwitchInterfaceDown` summary rendered
      blank. One `lookups` stanza fixed both.

- **[#86](https://github.com/Gerrrt/HomeLab/issues/86) Decide whether the
      lab VLAN needs egress filtering.** No. ADR-0014. The question and #96's
      deferred isolation mechanism were one decision, and the fact that
      decided it is that the techniques the estate exists to detect are layer
      2 — poisoning, spoofing, rogue DHCP — and do not cross a router. So the
      attacker shares the segment with the Windows domain, and the vulnerable
      targets get no route at all: a bridge inside `ifrit` with no physical
      port, on a subnet the firewall does not know. A port allowlist would
      have passed C2 on 443 and broken Kerberos by blocking NTP; a range VLAN
      would have routed every scan through the box that runs the house and
      hidden the layer-2 techniques from the estate.

      Two things it found and did not decide: the iLO of the defended estate
      is now on the attackers' segment (#235), and the segment gets a log-only
      tripwire like the three terminal ones (#234).

- **[#104](https://github.com/Gerrrt/HomeLab/issues/104) A superseding ADR
      for 0002's rule count.** ADR-0013. The issue asked for the third rule and
      the current total; reading the enforced ruleset instead of recounting the
      prose showed the total was the wrong thing to ask for.

      Default deny holds for 99, 30, 40, 20 and 10. It does not hold for Hicks,
      which blocks 40/20/10 and then passes to `any` — so it reaches all of
      Winterfell and all of ImaginationLAN, wholesale, which no rule grants and
      no rule denies. Nor for the switch LAN, which still carries pfSense's stock
      *Default allow LAN to any* and reaches every segment while `network.md`
      said "Nothing". One explicit rule — *Allow Hicks access to ImaginationLAN*
      — sits on the ImaginationLAN interface, where Hicks traffic never arrives,
      and matches nothing.

      Four documents held four different counts. They now hold a list.
      `network.md` had Hicks right the whole time.

- **[#223](https://github.com/Gerrrt/HomeLab/issues/223)
      `TerminalSegmentReachedInternalNetwork` could not fire.** The firewall
      logged blocks only, and the rule matches `action="pass"`, so the alert
      the segmentation design depends on could not fire for any input — the
      #63 shape, found while building #82's dashboard.

      Armed with three tripwire rules rather than by logging passes broadly.
      The obvious fix does not work: every inter-VLAN pass rule is sourced from
      an internal segment, so none can carry a terminal-VLAN packet. Logging
      the terminal `→ any` egress rules does work and costs ~12.6M lines a day,
      about 142× current volume. The tripwires — `pass` + `log` for
      `<terminal net> → Internal_Segments` on `igc0.10/20/40`, below the blocks
      and above `→ any` — cost nothing while segmentation holds and match only
      if the blocks are removed or reordered.

      The logging path was proven rather than assumed: 49 of 49 pass lines put
      the source where the alert's regex reads it, and the destination half
      already matched 2058 block lines.

- **[#82](https://github.com/Gerrrt/HomeLab/issues/82) A dashboard for the
      Suricata and firewall-log labels.** `homelab-security`, 21 panels, all
      from labels `config.alloy` was already extracting and five Loki rules were
      already firing on. It charts blocks per second by `interface` and
      `direction`, top blocked sources — parsed out of the line at query time,
      because ADR-0003 keeps addresses out of the index — Suricata by
      `classification` and `priority`, and terminal-segment violations, which
      is the rule the segmentation design exists to enforce and which had no
      view but the alert.

      It also closed a gap it walked into: dashboard PromQL had been parsed by
      promtool since #78, and dashboard LogQL had been parsed by nothing, so a
      typo in a Loki panel rendered an empty panel and read as quiet traffic.
      `check_dashboards.py --emit-logql` now feeds every panel query to the
      Loki that `check_loki_rules.sh` already boots — 28 expressions, including
      the eleven in `homelab-logs` that had been unchecked since it landed.

      Not captured by `make screenshots`, and never will be, for the reason
      `homelab-logs` is not: three of its panels exist to show real addresses.

## 2026-08-31

- **[#182](https://github.com/Gerrrt/HomeLab/issues/182) Authenticate the
  Prometheus and Loki ingest ports.** Both are published and unauthenticated, so
  anything that can route to `10.0.99.20` can read every metric and log line,
  inject metrics and delete log ranges. They stay published because `oracle`'s
  agent pushes to them and has no other path, which is why #70 could close
  Alertmanager and not these. Firewall default-deny is the whole control.
  Accepted residual, recorded in `SECURITY.md`.

- **[#81](https://github.com/Gerrrt/HomeLab/issues/81) A dashboard for the
      observability stack itself.** `homelab-stack`, 33 panels, all from metrics
      already collected. The argument in the issue was that two of the three
      faults found while verifying #12 would have been visible on it
      immediately, and the panels that would have shown them are the two the
      dashboard is really built around: *Samples returned per scrape*, where
      cAdvisor collapsing from hundreds of series to one is a step change while
      `up` stays 1, and the Alloy remote-write lag, where a stale address shows
      as a climbing line rather than as nothing at all.
      Three things came with it because the dashboard could not be honest
      without them. The five rules watching the stack's own components were
      carrying `component: containers` and so were filed under *Container
      alerts* on the Docker dashboard; they are now `stack.rules.yaml` on
      `component: stack`, a relabel with the expressions untouched. Each Alloy
      agent now scrapes itself and remote-writes the result, because
      `prometheus.yaml` could only ever reach the agent on this host —
      `oracle` publishes Alloy's port on loopback and there is no address to
      point at. And `check_docs.py` was matching spelled counts in lowercase
      only, so "Five dashboards are provisioned" was unguarded while "There are
      five dashboards" two files away was checked; both were stale together.
      One thing the dashboard made obvious was that **`up` is not a liveness
      signal for the jobs that arrive by remote_write**: a pushing agent that
      dies stops pushing, so its series ages out rather than falling to 0, and
      `InstanceDown` is `up == 0`. `RemoteWriteJobStale` closes that, and is
      worth reading for how it is written rather than what it covers. The
      obvious form, a threshold on the staleness the dashboard graphs, is
      unfireable for the same reason #63 was — an instant selector stops
      returning a sample after the lookback delta, so the difference never
      reaches the threshold. Both that form and the version with the guard
      dropped were run against the tests and both fail them. What ships asks
      which jobs were reporting in the last 24 hours and are not reporting now.
      It was then watched working rather than argued: the agent on the
      monitoring host was stopped for six minutes with the rule silenced, and
      the alert went pending at t+282s having returned nothing at all for the
      four and a half minutes before that — the lookback delta, and the real
      blind window on any remote-written target.
      The residual is in the 24-hour window: an agent away longer than a day
      resolves the alert falsely, having notified at least twice first. That is the price
      of matching on the job-name convention instead of a list, and the list is
      what would silently miss `Saruman` when it arrives (#88).
      Two panels were added afterwards, which is what closed the issue. The
      Alloy row charted throughput, lag, component health and forwarded lines
      but not the WAL, which the issue had asked for by name — *WAL size and
      append rate* and *WAL replay and corruption* now do, and the replay one
      earns its place by dating an agent restart to the minute, the context
      that is missing when the lag panel jumps and nothing says why.
      Adding them also found that the screenshot this dashboard has been
      waiting for could never have worked. `homelab-stack` renders 4582px tall
      against a `BROWSER_MAX_HEIGHT` of 3000, so a capture would have come back
      cropped at the Alertmanager row — with the Alloy panels, the reason to
      shoot it at all, off the bottom — and reported success. The ceiling is
      raised in `compose.yaml` and in the script together, and the dashboard is
      in `DASHBOARDS`; it is still unshot, because the window wants a clean day
      behind it rather than the hour after a deploy.

- **[#77](https://github.com/Gerrrt/HomeLab/issues/77) Schedule something.**
      Four systemd timers *are written* to run `make backup` weekly,
      `make backup ARGS='--verify-only --all'` and `make backup-firewall` nightly,
      and `make snmp-verify` weekly; `make check-digests` runs weekly in GitHub
      Actions, which is the only one of the five that is genuinely off-host.
      **Installing them on the monitoring host is a separate step
      (`make install-timers`) and it was missed** — for the first days of this
      entry's life the sentence above was in the present tense and simply untrue,
      no unit was installed, and no scheduled job had ever run
      ([#215](https://github.com/Gerrrt/HomeLab/issues/215)). `make validate`
      passed throughout, because the check it ran compared two copies of the
      schedule that both live in git. It now also asks the host.
      Every run records its outcome as a metric, so five rules in
      `backup.rules.yaml` alert on a job having *stopped being run* rather than
      only on one that failed — which was the actual ask.
      `make secrets-verify-backup` deliberately has no timer: it needs a human to
      mount removable media, so it gets a ninety-day deadline and an alert
      instead. What this does **not** solve is that the host still verifies its
      own backups — #535 sends the sets to `oracle` and hashes them there, but
      the judge is still this host; that is #99, still open.
      → [runbook](runbooks/schedule-maintenance.md)

## 2026-08-21

- **[#12](https://github.com/Gerrrt/HomeLab/issues/12) Capture dashboard
  screenshots.** `make screenshots` does five of the seven; the Logs and
  Security dashboards are deliberately excluded.
  → [`images/README.md`](images/README.md)

Two collection faults of the same kind were fixed in
[#62](https://github.com/Gerrrt/HomeLab/pull/62): the agent was answering to the
name of the server, and cAdvisor could only see its own cgroup. Both ran healthy
and produced nothing.

[#63](https://github.com/Gerrrt/HomeLab/issues/63) was the same fault one layer
up. `ContainerHighMemory` divided by a memory limit no service sets and guarded
on it being non-zero, so it could not fire for any input while showing as loaded
and healthy. It now measures against the host total instead. `promtool check
rules` had passed it the entire time — it parses PromQL and never asks whether
an expression can be true — so the fix came with the first `promtool test rules`
unit tests in the repo, which fail if the rule stops being able to fire. They
cover that one rule. The other 33 are still syntax-checked only, so the same
class of fault could be sitting in any of them and would look just as healthy.

It was, in the rule directly above it.
[#305](https://github.com/Gerrrt/HomeLab/issues/305) is `ContainerRestartLoop`,
which counted `changes()` of `container_start_time_seconds` — a metric that
reports the container's *creation* time and therefore does not move when Docker
restarts one in place, which is what `restart: unless-stopped` does to every
service here. Where a start time would genuinely differ, a recreate, it is a new
container id and so a new series carrying a different constant, and `changes()`
is per-series. Measured against a deliberately crash-looping container: 38
restarts, and the expression returned six series every one of which was `0`,
against a threshold of `3`. Nothing else cAdvisor exports moves either — the
cgroup scope is reused across restarts, so the CPU counter does not reset. What
moves is the series identity, because cAdvisor synthesises a `restartcount`
label and emits it only while non-zero, so the fix counts generations rather
than changes. Found while measuring for #114 rather than by looking, which is
the uncomfortable part: two of the four rules in that file could not fire, and
both were found by accident.
Setting the memory limits themselves is
[#114](https://github.com/Gerrrt/HomeLab/issues/114), deliberately separate: a
limit enforces, a rule detects, and making the second depend on the first is
what left this one unfireable for months.

- **[#99](https://github.com/Gerrrt/HomeLab/issues/99) Move deployment from
  `make up` over SSH to something pull-based**, so the host converges on the repo
  rather than being pushed to. Answered by
  [ADR-0021](adr/0021-converge-on-a-timer-instead-of-deploying-over-ssh.md): an
  hourly timer running `scripts/converge.sh`, on #77's existing wrapper and
  alert machinery. The issue's stated blocker — an age key on a host that pulls
  from a public repository — turned out not to be one, because the key was
  already on that host and *public* means readable. The real question was
  unattended execution, and the answer is a pinned signing fingerprint plus a
  record of every revision deployed. What is deliberately left out: `oracle` and
  `saruman` are still pushed to with `deploy-agent.sh`, and nothing tracks
  unifying that.

- **Enable Suricata on `morpheus`.** Running on Skids (VLAN 20) alert-only
      since 2026-08-21; alerts reach Loki with classification and priority parsed
      into labels, verified against real traffic. First tuning decision made from
      measurement rather than prediction: sid 2200121 "Ethertype unknown" was
      100% of alerts and turned out to be LLDP from `neo`, suppressed by
      signature rather than by disabling the whole `decoder-events` category.
      → [runbook](runbooks/enable-suricata.md) · ADR-0006

- **Turn on remote logging on `morpheus`.** The firewall now ships filterlog
      to Loki, so `TerminalSegmentReachedInternalNetwork` and
      `IoTAttemptedLateralMovement` have input for the first time. pfSense saved
      the settings without restarting `syslogd` and sent nothing until the page
      was saved a second time — the runbook now says so, and says to confirm on
      the wire with tcpdump before believing an empty query.
      → [runbook](runbooks/ship-firewall-logs.md)

- Add alerting (34 rules) and Alertmanager routing

## 2026-08-20

- Settle the `10.0.30.10` question. It is the iLO BMC on its dedicated port;
      the Proxmox host is `Saruman` at `10.0.30.110`. The SNMP target's
      `hypervisor-bmc` role label was correct all along — the inventory was not

## 2026-08-19

- Replace the CA and leaf certificates that leaked, and add tooling so
      issuing one is a command rather than a research project

- Serve Grafana over TLS with that CA, verified end to end — Prometheus
      scrapes it with `ca_file` and `server_name` rather than
      `insecure_skip_verify`

- Point Alertmanager at a real receiver. The webhook was the
      `ntfy.example.invalid` placeholder for the entire life of the stack, so
      no alert had ever been delivered

- Surface firing alerts on the dashboards. Forty rules and one routing tree
      existed with nothing showing them; four dashboards now carry a table of
      their own component's alerts

- Stop the UPS dashboard reporting a battery that is not there — the
      management card fabricates charge, runtime and status

- Purge the shared SNMP community, the inline Grafana password and the
      TLS private keys under `certificates/` from git history, and delete the
      `.gitleaksignore` that acknowledged them

- Give every SNMP device its own community and rotate all four on the
      hardware, confirming pfSense, the APC NMC and iLO each refuse the old
      shared string. The switch accepts its new one but also still holds its
      previous community — an accepted residual, recorded in `SECURITY.md`

## 2026-08-02

- Bridge mode on the ISP gateway

- Lock down guest VLAN firewall rules

- Move IoT devices onto their own SSID and VLAN

- Stand up Prometheus, Grafana, Loki, snmp-exporter and Alloy

- Consolidate five broken compose files into one working stack

- Provision Grafana datasources and dashboards from files

- Move secrets to SOPS + age

- Add CI: lint, config validation, secret scanning

- Pin every image by digest, not just tag, with drift detection in CI

- Add SECURITY.md with a disclosure policy and known-exposure summary

- Loki alerting rules (13) for auth, SSH brute force and disk/OOM events,
      validated in CI by booting the pinned Loki image against them
