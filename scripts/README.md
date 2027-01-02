# scripts

[![Bash](https://img.shields.io/badge/Bash-4EAA25?style=plastic&logo=gnubash&logoColor=white)](https://www.gnu.org/software/bash/)
[![Python](https://img.shields.io/badge/Python-3776AB?style=plastic&logo=python&logoColor=white)](https://www.python.org)
[![ShellCheck](https://img.shields.io/badge/ShellCheck-clean-4EAA25?style=plastic)](lint.sh)
[![entry point](https://img.shields.io/badge/entry%20point-make%20help-30363d?style=plastic)](../Makefile)

Everything the repository *does*, as opposed to what it describes. Almost
nothing here is meant to be run directly: the [`Makefile`](../Makefile) is the
interface (`make help` lists it), and the systemd units under
[`systemd/`](../systemd/README.md) run the scheduled half through
`run-scheduled.sh`. Each script's header says why it exists and what it
deliberately does not do, and that header is the documentation. This page is
the map.

Three conventions hold across all of them:

- **Images come from `compose.yaml`, by way of `image-for.sh`.** A `docker run`
  that names its image anywhere else fails `check_image_pins.py`, so a script
  can only run an image that Dependabot can see and that has a pinned digest.
- **Python's one third-party module is PyYAML, and it is pinned.** Every
  script that needs it takes it from `_deps.py`: the host's `python3-yaml`, or
  on a CI runner the hash-pinned `requirements.txt`. A host never installs it
  from PyPI. Three exceptions: `compose-guards.sh` installs nothing, and uses
  PyYAML only if it is already importable, approximating without it;
  `alert_guide.py` and `segment_proof.py` import it directly.
- **A check that cannot run says SKIP, not PASS.** `validate.sh` counts the
  skips and prints them at the end, because a skipped check proves nothing.

## Validate: what CI runs

`validate.sh` runs every row here but fifteen. `require-no-skip.sh` is CI's
wrapper for the docker-backed checks in its *Validate configs* job, and
`check_hardened_boot.sh` is CI's *Boot hardened services* job.
`check_close_keywords.py`, `check_tool_versions.py`, `scan-images.sh`,
`wiki_watch.py` and `eol_watch.py` run in workflows of their own, and
`check_human_read.py` in CI's *Human read* job. `check_coverage.py` is a
CI step of its own and a `make` target, and `check_mutation.py` a weekly
workflow and a `make` target.
`check-audit-patch.sh`, `prepare-audit-scan.sh` and `seal-audit-evidence.sh` run
in the weekly audit.
`check-tofu-state-encryption.sh` and `rotate-tofu-passphrase.sh` run on
`phoenix`, and only their fixtures run in CI, through `self-tests.sh`. The two rows marked *via `lint`* run inside
`lint.sh`, which `validate.sh` runs.

| Script | `make` | Checks |
| --- | --- | --- |
| `validate.sh` | `validate` | Everything in this table that does not need a live host, in CI's order |
| `lint.sh` | `lint` | yamllint, markdownlint, shellcheck, ruff, actionlint, zizmor, editorconfig-checker, ansible-lint, `tofu fmt` and `packer fmt`, and checks for merge-conflict markers, a tracked image that carries metadata and a checker with no fixture suite — the one list all three callers share; `pipx` pins for yamllint and ruff are in `requirements-lint.txt` |
| `check_docs.py` | `check-docs` | The prose against the configs: counted claims, inventories, ports, ADR numbering, the buy list ([ADR-0026](../docs/adr/0026-check-the-documents-where-the-truth-is.md)) |
| `gen_docs.py` | `docs`, `docs-check` | Writes the inventory tables between `GENERATED` markers from the files they describe (the systemd units' schedules and descriptions), the wall's alert guide (`alert_guide.py`) and Glance's maintenance facts (`maintenance_facts.py`), or with `--check` fails when one is stale; prose outside the markers stays hand-written. `--check` also fails a script, timer or workflow that its README's hand-written table never names |
| `check_controls.py` | via `up` | `controls/controls.yaml` against the repository: every control's evidence exists (a timer job, a scheduled workflow, a required check or a metric), and every job and scheduled workflow backs a control or says why not; writes `docs/controls.md`, and on `make up` the evidence metric ([ADR-0154](../docs/adr/0154-keep-a-controls-catalogue-joined-to-existing-evidence.md)); also writes the controls table in `TRUST.md` |
| `check_slos.py` | via `up` | `slo/slos.yaml` against the repository: every `tier: household` probe has an SLO and every SLO a probe, the window fits retention, and each RPO is no shorter than its backup job; writes `docs/slos.md`, and on `make up` the objectives `slo.rules.yaml` reads ([ADR-0162](../docs/adr/0162-hold-household-services-to-objectives-from-their-probes.md)) |
| `test_zeek_replay.py` | `test-zeek-replay` | Replays a built capture through the pinned Zeek with the production policy, and checks `ssl.log`'s JA4 against one computed independently here ([ADR-0155](../docs/adr/0155-prove-detections-by-replay.md)) |
| `check_services.py` | `check-services` | `stacks/sensitive/services.yaml`, the tier's readiness ledger, against `compose.yaml`: a row per service, each `state` agreeing with its named volumes and `backup-volumes.sh`'s `DISPOSABLE`, the backup controls named and in the catalogue, a healthcheck or a reason, a runbook that exists, dates not in the future, and every row's `holds` and `egress`, with egress only from a service that has a route off its host (ADR-0199) |
| `check_credentials.py` | `check-credentials` | `controls/credentials.yaml`, the credential inventory: every key of every `secrets/*.example.yaml` and committed `*.sops.yaml`, and every Actions secret a workflow reads is in exactly one row, each row says what it grants and its rotation policy, every cited source exists, and the access review is dated; an overdue review is a warning ([ADR-0172](../docs/adr/0172-keep-an-inventory-of-every-credential.md)) |
| `check_secret_age.py` | `secret-age` (report); via `up` | When each key of each committed `secrets/*.sops.yaml` last changed, read by `git blame` off its ciphertext line, against its credential's `max_age_days` in `controls/credentials.yaml`; fails a limit on a row with no SOPS key or a `never`/`bootstrap-only` policy, warns on a key past its limit, and on `make up` writes the series `SecretPastMaxAge` reads ([ADR-0173](../docs/adr/0173-hold-sops-keys-to-an-age-from-their-own-history.md)) |
| `check_human_read.py` | CI (*Human read*, from the base commit) | A pull request that changes a risky path (workflows, the ruleset, `.claude/`, `CLAUDE.md`, `secrets/`, `.sops.yaml`, `ansible/`, `tofu/`, the gates' own scripts) carries the owner's `human-read` label, which a push removes and Claude never applies ([ADR-0175](../docs/adr/0175-hold-risky-pull-requests-for-the-owners-human-read-label.md)) |
| `check-audit-patch.sh` | (weekly audit) | What the weekly audit may edit in each of its six areas, and whether its patch stayed there: no path that needs `human-read`, only comments in `stacks/`, `systemd/` and `packer/`, at most 10 files, and more lines removed than added ([ADR-0231](../docs/adr/0231-let-the-weekly-audit-prune-one-area-in-place-of-a-ledger.md)) |
| `prepare-audit-scan.sh` | (weekly audit) | Decodes the weekly audit's execution transcript into plain text beside the patch and `pr-body.md`, with SOPS ciphertext emptied, for the gitleaks scan that gates everything the job publishes; `--canary` plants one token so the job can prove the scan sees it ([ADR-0174](../docs/adr/0174-scan-the-audits-transcript-before-it-publishes.md)) |
| `seal-audit-evidence.sh` | (weekly audit) | Seals each private finding's evidence in `.audit-private/<id>.md` with age to the recipient in `.github/audit-evidence-recipient`, refusing a file with no `private` ledger row, and deletes every plain-text file, so only Gerrrt/audit-sync can open it ([ADR-0185](../docs/adr/0185-seal-private-audit-evidence-with-age.md)) |
| `check_radar.py` | `make docs` (through `gen_docs.py`); weekly (*End-of-life watch*) | `docs/radar.yaml`, the tech radar: every blip has a name, one of four rings and four quadrants, and cites ADRs that exist (a blip in adopt or trial must cite one; one in assess or hold may give a `why` instead); renders `docs/radar.md`'s tables for `gen_docs.py`; `--sync-issue` keeps one issue open while the last review is more than a quarter old ([ADR-0198](../docs/adr/0198-keep-a-quarterly-tech-radar-written-from-the-decisions.md)) |
| `maintenance_facts.py` | `make docs` (through `gen_docs.py`) | Writes `stacks/sensitive/wall/maintenance.json` for Glance's Maintenance page: each host's patch ring from `configure-patching.sh`, each VEX statement's lapse date (`check_vex.py`'s `MAX_AGE_DAYS` after its timestamp), and the game days run and when the next is due |
| `alert_guide.py` | `make docs` (through `gen_docs.py`) | Writes `stacks/sensitive/wall/alert-guide.json` from the alert rules and `stacks/observability/alert-words.yaml`: each warning and critical rule's plain sentence, `first_step`, `runbook_url` and its runbook's title, each scrape address's host name, each scheduled job's description and each control's claim, for the wall and Glance, which read `ALERTS` and so never see annotations; refuses a rule with no sentence, first step or runbook, or a runbook anchor with no heading |
| `check_coverage.py` | `coverage`, `coverage-floor` | Runs every Python `--self-test` suite with coverage.py watching, children included (in CI, their only run), and holds each file under `scripts/`, and the total, to its floor in `coverage-floors.json`: under it fails, three points or more over it (a floor that could rise by two) fails as a stale floor, and a file without a floor fails; `--update` writes each floor one point under the measure. coverage.py is pinned with hashes in `requirements-coverage.txt` ([ADR-0179](../docs/adr/0179-hold-python-test-coverage-to-a-floor-that-only-rises.md)) |
| `check_mutation.py` | `mutation`, `mutation-floor`; weekly (*Mutation score*) | Mutates each Python `--self-test` suite with mutmut, through a pytest shim that calls its `self_test()` in-process, in a scratch copy of the tree, and holds each suite's score (killed over killed, survived and untested) to its floor in `mutation-floors.json`: under it fails, three points or more over it (a floor that could rise by two) fails as a stale floor, and a suite without a floor fails. `--all` mutates every suite, and `--shard I/N` one part of them, split by the seconds in `mutation-seconds.json` ([ADR-0232](../docs/adr/0232-split-the-mutation-run-by-measured-time.md)), as the weekly run does with `--report-stale`, which prints a stale floor without failing it; `--base REF` mutates only the suites changed since REF. mutmut and pytest are pinned with hashes in `requirements-mutation.txt` ([ADR-0197](../docs/adr/0197-hold-the-python-suites-to-a-mutation-score-that-only-rises.md), [ADR-0225](../docs/adr/0225-measure-the-mutation-score-weekly-not-on-each-pull-request.md)) |
| `check_private_findings.py` | `check-private-findings` | `docs/audit/FINDINGS.md`: every `private` row names its issue in the private repository as `Lemmiwinks#N` and carries only the placeholder summary; `Lemmiwinks#pending`, which the weekly audit writes because its tokens cannot reach Lemmiwinks, is a warning ([ADR-0165](../docs/adr/0165-track-private-audit-findings-in-lemmiwinks.md)) |
| `check_wall_css.py` | `check-wall-css` | `stacks/sensitive/wall/wall.css` at the distance it is read from: every font size in px and at least 20px, and every text colour at least 4.5:1 on each of the four surfaces ([ADR-0119](../docs/adr/0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md)) |
| `verify_image_signatures.py` | `verify-image-signatures` | Every pinned image whose publisher signs keylessly, against the release workflow, caller repository and release ref `stacks/image-signers.yaml` names; then a foreign caller, which must be refused ([ADR-0161](../docs/adr/0161-verify-the-signer-of-every-signed-image-in-ci.md)) |
| `test_probe_trust.sh` | — | Builds the login probe and proves its Chromium trusts the mounted tier CA and nothing else: a test CA's leaf accepted, another CA's refused with `ERR_CERT_AUTHORITY_INVALID` ([ADR-0163](../docs/adr/0163-prove-household-logins-with-a-browser-probe.md)) |
| `check_dashboards.py` | `check-dashboards` | Dashboard JSON, datasource references, every panel's PromQL |
| `check_rule_tests.py` | `check-rules` | Every Prometheus alert has a promtool test that names it |
| `check_loki_rules.sh` | `check-loki-rules` | The LogQL rules and dashboard queries, against a real Loki boot |
| `test_loki_rules.py`, `loki_scratch_config.py` | `check-loki-rules` | Each Loki rule's own `expr` against fixture lines pushed to a pinned Loki, so a rule that matches nothing fails ([#843](https://github.com/Gerrrt/HomeLab/issues/843)); the second prints the scratch copy of the Loki config both scripts boot |
| `check_decoy_redaction.sh` | `check-decoy-redaction` | What a visitor types into the decoy reaches Loki blanked: one event per secret-carrying OpenCanary field goes through `docker.alloy`'s opencanary block on the pinned Alloy (ADR-0187) |
| `check_syslog_senders.sh` | `check-syslog-senders` | The syslog listener stores only the senders `syslog.alloy` names, and a message cannot choose its own `host` (#844) |
| `check_gosu_skip.sh` | `check-gosu-skip` | Every image whose gosu the CVE scan skips (`gosu-skip.txt`) never runs gosu when started as `999:999`, with a root control proving the stand-in is on its path (#995, #980) |
| `check_socket_proxy.sh` | `check-socket-proxy` | The Docker socket proxies allow what Alloy reads and refuse `archive`, `export` and `top`, and upstream's template is unchanged under the committed config (Tecnativa/docker-socket-proxy#182) |
| `check_compose_health.py` | `check-compose-health` | One `STACK`'s `depends_on: service_healthy` can all be satisfied; `validate.sh` and CI loop every stack and add `--cross-stack` |
| `check_caddyfile.sh` | — | Every stack's Caddyfile, validated by the pinned Caddy |
| `check_glance_config.sh` | — | `stacks/sensitive/glance/glance.yml`, validated by the pinned Glance |
| `check_wall_proxy.sh` | — | The office wall's proxy, in the pinned Caddy against an echoing stand-in: each `/api/q/` question asks exactly the query its comment states, each `/api/ha/` name reads only its entity, POST and DELETE never reach upstream, nothing else under `/api/` answers, wall.js asks exactly the handles, and the kingdom's folder it draws the map from only serves files ([ADR-0119](../docs/adr/0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md)). The kingdom map's proxy is held to the same ([ADR-0235](../docs/adr/0235-draw-the-lab-as-a-read-only-map-on-a-name-of-its-own.md)) |
| `test_kingdom.mjs` | — | What the kingdom map says in each kind of outage, on made-up answers, and that `map.json` and the drawings agree. Run by `check_wall_proxy.sh` |
| `check_glance_templates.sh` | — | Glance's custom-api templates, run in the pinned Glance against the recorded answers in `stacks/sensitive/glance/tests/templates.test.yaml`, each card read back for what it must and must not say |
| `check_detection_config.sh` | — | Wazuh 5.0's ruleset holds to what its rule engine runs and the honey rules watch the account Ansible makes, `agent.conf` parses, the atomics catalogue agrees with its vendored tests and replay cases, and the ATT&CK map is current; in their pinned images, the ruleset's cases replay as expected on a throwaway 5.0 indexer (`check_wazuh5_replay.sh`) and `zeek --parse-only` accepts the configs |
| `check_wazuh5_replay.sh` | — | Boots `stacks/soc`'s pinned Wazuh 5.0 indexer alone, with no network and certificates minted for it, loads `stacks/soc/wazuh/ruleset/` with `wazuh5_ruleset.py load` and fails unless every replay case passes; skips where the host lacks about 5.5 GiB of free memory; run by `check_detection_config.sh` ([ADR-0219](../docs/adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md)) |
| `check_image_pins.py` | `check-image-pins` | Every image the repository runs comes from a `compose.yaml`, and an image that mounts another stack's config runs that stack's exact pin. No SOC agent pin is newer than its server |
| `check_shared_blocks.py` | — | Every copy of a `# shared-block:` (code copied because a collector installs as one file, and the socket-proxy and Alloy settings in six `compose.yaml` files) matches the others, so a fix cannot land in one copy only |
| `check_ingest_bind.py` | — | `INGEST_BIND_ADDR` is one specific address in every stack that publishes on it, never a wildcard ([ADR-0105](../docs/adr/0105-hold-docker-until-the-monitoring-hosts-address-exists.md)) |
| `check_ingest_ca.sh` | — | The one committed `.pem`, `stacks/observability/alloy/ingest-ca.pem`, is a single CA certificate and the estate's (#764) |
| `check_compose_vars.py` | `check-compose-vars` | Every SOPS value a `compose.yaml` guards with `${VAR:?}` is in `render-config.sh`'s `COMPOSE_VARS` and has a stand-in in `seed-validation-env.sh`, and every `COMPOSE_VARS` entry is a SOPS key (#1570) |
| `check_sops_rules.py`, `check-sops-encrypted.sh` | — | `.sops.yaml` matches its files, and every committed SOPS file is ciphertext, now and (`--history`) in every past revision |
| `check-tracked-artefacts.sh` | — | Nothing rendered, decrypted or secret-bearing is tracked |
| `gitleaks-history.sh` | `scan` | The full-history secret scan CI, `validate.sh` and `make scan` all run, which fails a scan of zero commits because gitleaks exits 0 when git cannot read the repository; its fixtures run in `self-tests.sh` |
| `check_dashboard_roundtrip.sh` | `check-dashboard-roundtrip` | `make dashboards-export` still round-trips, without a live stack |
| `self-tests.sh` | — | Every fixture suite embedded in the scripts above; `--shell-only` leaves out the Python ones, which CI runs under `check_coverage.py` |
| `volume-selftest-fixture.sh` | — | Sourced, not run: the throwaway repository, volumes and age keys that `backup-volumes.sh`, `restore-volumes.sh` and `restore-drill.sh` round-trip in their fixtures |
| `seed-validation-env.sh` | — | A throwaway `.env` that satisfies `${VAR:?}` guards, so `docker compose config` can run |
| `require-no-skip.sh` | — | CI's wrapper for the docker-backed checks above: runs one with a skips file and fails if it skipped, because a skip in CI is a check nobody runs |
| `check_hardened_boot.sh` | `check-hardened-boot` | Boots a service under its real hardening and waits for healthy — CI's *Boot hardened services* job |
| `check_close_keywords.py` | — | No close keyword sits in prose that says the issue stays open — the *Close keywords* workflow; `--text FILE` lints a draft |
| `check_image_metadata.py` | via `lint` | No tracked PNG or JPEG carries metadata: only the chunks a renderer needs, nothing after IEND, no EXIF, XMP, IPTC or comment; `--strip` removes them |
| `check_negative_fixtures.sh` | via `lint` | Every `check_*` and `check-*` has a `--self-test` suite or a line in `negative-fixtures-exempt.txt` saying why not; that list only shrinks |
| `check_tool_versions.py` | — | The pins Dependabot cannot read: the Packer plugin, Galaxy collections, Alpine and Gentoo cloud images, windows_exporter, Sysmon and sops against upstream's newest release, `ci.yml`'s Go against the supported releases and its age against Ubuntu 26.04's package, and the SOC agents against the servers in `stacks/soc/compose.yaml` — weekly in the *Digest drift* workflow |
| `scan-images.sh`, `cve_report.py` | `scan-images` | Every pinned image for fixable HIGH and CRITICAL CVEs, and the job summary and the one issue (ADR-0242) from the reports — weekly in the *CVE scan* workflow (#852); a finding a VEX statement covers is listed as not affected, with its reason |
| `check_vex.py` | `check-vex` | The OpenVEX statements in `vex/`: each is `not_affected` with an OpenVEX justification and an impact statement, and names one image digest and the package; one on a digest no longer pinned, or older than 180 days, warns and is left out of what `--emit` gives the scan ([ADR-0186](../docs/adr/0186-answer-cve-findings-that-do-not-apply-with-vex.md)) |
| `attack_layer.py` | `docs` | Writes `docs/attack/`'s ATT&CK coverage table and Navigator layer from the Wazuh 5.0 rules' ATT&CK tags, the Loki rules' `attack` annotations, the replayed tests in `atomics/catalogue.yaml` and the exercises index, scoring each technique by its evidence; `--check` (in `check_detection_config.sh`) fails on a stale map or a technique not current in ATT&CK; `--refresh` rewrites the technique list from MITRE ([ADR-0190](../docs/adr/0190-write-the-attack-coverage-map-from-the-rules.md)) |
| `wazuh_rule_cases.py` | — | The replay-case format and `event_xml`, the XML a Windows agent sends for a Security or Sysmon event, which `wazuh5_ruleset.py` replays. Its 4.14 `wazuh-analysisd` runner went in phase 6 of ADR-0219 ([ADR-0188](../docs/adr/0188-plant-a-honey-account-in-the-lab-domain.md), [ADR-0189](../docs/adr/0189-run-pinned-atomic-red-team-tests-and-assert-what-the-soc-raised.md)) |
| `wazuh5_ruleset.py` | — | The lab's detections for Wazuh 5.0, `stacks/soc/wazuh/ruleset/`: `check` (in `check_detection_config.sh`) holds each Sigma rule to what the 5.0 rule engine runs as written and to the honey account; `load` puts the ruleset into a 5.0 indexer through its Content Manager, replays every case in `tests/` and promotes nothing to the custom space unless all pass; `replay` runs the cases alone ([ADR-0219](../docs/adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md)) |
| `wiki_watch.py` | — | Wiki.js advisories against the pin, and ADR-0089's triggers (2 and 3 spent since ADR-0108), read off the project's advisories and releases — weekly in the *Wiki.js watch* workflow |
| `eol_watch.py` | — | Every release line in `docs/network.md`'s OS column against its end of life on endoflife.date, keeping one issue open while a line is past or near it — weekly in the *End-of-life watch* workflow ([ADR-0158](../docs/adr/0158-read-every-documented-release-line-against-its-end-of-life.md)) |
| `check-tofu-state-encryption.sh` | — | `tofu/`'s state is encrypted, proved rather than assumed — run on `phoenix`; its fixtures run in `self-tests.sh` |
| `rotate-tofu-passphrase.sh` | — | Changes `tofu/`'s state passphrase on `phoenix`, rewriting the state through OpenTofu's fallback, and writes the new escrow to the backup rule's keys ([`provision-lab-guests.md`](../docs/runbooks/provision-lab-guests.md#rotate-the-state-passphrase)); its fixtures rotate a canary state in `self-tests.sh` |

## Deploy and converge

| Script | `make` | Does |
| --- | --- | --- |
| `render-config.sh` | `render` | Decrypts a stack's secrets and renders the config files that cannot take environment variables |
| `secrets-env.sh` | — | Sourced, not run: a stack's SOPS file as shell variables |
| `converge.sh` | `converge` | Fetches `main`, refuses it unless GitHub signed it and CI passed, fast-forwards and runs `make up` ([ADR-0021](../docs/adr/0021-converge-on-a-timer-instead-of-deploying-over-ssh.md)) |
| `record-applied.sh` | via `up` | Records the revision `make up` applied, so converge can tell a hand edit from a deploy |
| `up.sh` | via `up` | The deploy itself, after the render and under the lock: first-start seeds, `docker compose up`, the post-deploy checks, the image prune and the applied record, in that order |
| `deploy-lock.sh` | via `up`, `converge` | One deploy of a stack at a time per checkout: `make up` waits for the holder, and converge leaves a held stack for its next run |
| `reload-config.sh` | `reload` | Reloads Prometheus, Alertmanager and the exporters; restarts Alloy, the ingest relay, the socket proxy and Home Assistant |
| `check_mounted_config.py`, `check_container_health.py`, `check_alert_channels.py` | via `up`; also `check-alert-channels` | After a deploy: each container runs the repo's config, its healthcheck passes, and Alertmanager can read every receiver URL |
| `seed-ha-http.sh`, `seed-actual-password.sh` | via `up` | First-start state for Home Assistant and Actual, written before anything can reach them |
| `deploy-agent.sh` | `deploy-agent` | Deploys the Alloy agent on a monitored host, with no privilege on the target |
| `deploy-listen.sh`, `install-deploy-kick.sh` | — | The deploy-ping listener and its installer: the listener holds the ntfy.sh subscription and touches a file per green SHA, as a dynamic user; the installer puts `systemd/kick/` and a copy of the listener on `prometheus` or `trinity`, and `--check`s that the units agree ([ADR-0159](../docs/adr/0159-kick-converge-from-a-ci-green-ping.md)) |
| `smaug-converge.sh` | — | `smaug`'s hourly converge, as TrueNAS's cron runs it: the environment, the job declaration and `converge.sh --stack media` under `run-scheduled.sh` ([ADR-0148](../docs/adr/0148-converge-smaug-from-a-root-owned-checkout-on-the-pool.md)) |
| `smaug-up.sh` | — | `make up` on `smaug`, which has no `make`: the stack's `.env` from `.env.example`, the `cdrip` build, `docker compose up -d` and the applied record, under the deploy lock |
| `smaug-fetch.sh` | — | The fallback for a `smaug` with no converge checkout: prints the block that fetches files onto it from one reviewed commit, each verified by sha256 against your checkout, and with `--verify` the command that checks what it has; its fixtures run in `self-tests.sh` |
| `install-timers.sh` | `install-timers`, `check-timers` | The schedule, and the staleness each job's alert allows — see [`systemd/`](../systemd/README.md) |
| `configure-patching.sh` | — | Puts a Debian-family host on its patch ring: unattended security updates on the ring's schedule, package lists refreshed before each run, an automatic reboot only where the ring allows one, Docker left to the monthly window; `--check` compares the host with its ring. Run on the host, by hand ([ADR-0160](../docs/adr/0160-patch-the-estates-linux-hosts-on-three-rings.md), [`patch-the-hosts.md`](../docs/runbooks/patch-the-hosts.md)) |
| `install-agent-collectors.sh` | `install-agent-collectors` | The textfile collectors on an agent host. Run by hand, once per host, with a TTY for its sudo prompt |
| `run-scheduled.sh` | — | Runs a job under a lock and records its outcome as `homelab_job_*` metrics |
| `stacks.sh`, `compose-guards.sh`, `image-for.sh` | — | The list of stacks, a stack's required variables, and a service's pinned image — each defined once |
| `pin-digests.sh` | `pin-digests`, `check-digests` | Re-resolves every image digest, or checks they still match the registry |
| `prune-images.sh` | — | Removes Docker images no container uses, weekly on the agent hosts, where `install-agent-collectors.sh` installs it as `/usr/local/bin/homelab-prune-images`; `make prune-images` does the same on the monitoring host inline |
| `prune_superseded_images.py` | via `up` | Removes the images a deploy just superseded, once the new ones pass their health checks ([#1027](https://github.com/Gerrrt/HomeLab/issues/1027)) |
| `ensure-textfile-dir.sh` | via `up` | Makes sure the node exporter's textfile directory exists on a host whose Alloy reads it, before the stack starts |
| `render-trust-bundles.sh` | via `render` | Writes the sensitive tier's trust bundles, the estate CA appended to what Glance and Home Assistant already trust; called by `render-config.sh` (#764, [ADR-0098](../docs/adr/0098-add-glance-as-the-operators-start-page-beside-homepage.md)) |
| `install-host-units.sh` | `install-host-units` | The host units in [`systemd/host/`](../systemd/host): on the monitoring host, Docker waits for `10.0.99.20` ([ADR-0105](../docs/adr/0105-hold-docker-until-the-monitoring-hosts-address-exists.md)); there and on `trinity` (`PROFILE=sensitive`), `DOCKER-USER` drops conntrack-INVALID packets ([ADR-0153](../docs/adr/0153-drop-conntrack-invalid-packets-in-docker-user.md)) and on those two and `oracle` (`PROFILE=wiki`) no container may swap, which `--prove-swap` demonstrates without root; on the monitoring host alone it also installs, without starting, `homelab-host-firewall` ([ADR-0203](../docs/adr/0203-fence-prometheus-with-an-nftables-table-of-its-own.md)) |
| `install-host-audit.sh` | by hand | Kernel audit rules on `prometheus`, `trinity` and `oracle`, shipped to Loki through the journal ([ADR-0208](../docs/adr/0208-audit-the-key-hosts-into-loki.md)); `--check` proves it with a canary read, `--target` reaches a host with no checkout |

## Secrets, keys and certificates

| Script | `make` | Does |
| --- | --- | --- |
| `bootstrap.sh` | `secrets-init` | A new host's age keypair, its `.sops.yaml` rule, and the encrypted file |
| `secrets-edit.sh` | `secrets-edit` | Edits secrets without the editor leaving a plaintext copy behind |
| `add-recipient.sh`, `remove-recipient.sh` | `secrets-add-recipient`, `secrets-remove-recipient` | A second age recipient in, or out, and a re-key ([ADR-0024](../docs/adr/0024-hold-a-second-age-recipient-and-prove-each-one-separately.md)) |
| `key-recipients.sh` | `recipient-state` | Who can open each stack's secrets, and when each was last proved |
| `verify-key-backup.sh` | `secrets-verify-backup` | Proves a backup age key decrypts the secrets |
| `gen-certs.sh` | `certs` | The estate's internal CA and the leaves it signs |
| `tier-ca.sh` | `tier-ca` | The sensitive tier's own CA ([ADR-0037](../docs/adr/0037-give-the-sensitive-tier-its-own-root-and-issue-beneath-it-over-acme.md)) |
| `ca-key-state.sh`, `verify-ca-key-backup.sh` | `ca-key-state`, `certs-verify-backup` | Which key the CA signs with, and proof an offline copy is that key |
| `gen-secret.sh` | `gen-secret` | Random secrets, one per SNMP device with `--snmp` |
| `purge-history.sh` | `purge-history-dry-run` | Removes committed secrets from the entire history ([runbook](../docs/runbooks/purge-git-history.md)) |

## Backups and copies that leave the house

| Script | `make` | Does |
| --- | --- | --- |
| `backup-volumes.sh` | `backup` | Quiesces a stack (`STACK=`, observability or sensitive), archives, encrypts and verifies its volumes, and copies them to `oracle` |
| `restore-volumes.sh` | `restore` | Puts a backup set back |
| `restore-drill.sh` | `restore-drill` | The monthly restore drill, run by the operator with `make restore-drill KEY=…` (no timer since [ADR-0206](../docs/adr/0206-encrypt-the-backups-to-keys-no-host-holds.md)): the newest volume set is restored into scratch `restore-drill_*` volumes, checked offline for data that predates its stamp, removed, and the result written to `restore-drill-checks.prom`; never touches the live stack ([ADR-0176](../docs/adr/0176-drill-a-restore-of-the-newest-set-every-month.md)) |
| `backup-firewall.sh` | `backup-firewall`, `backup-switch` | `morpheus`'s pfSense config, and `neo`'s RouterOS export with `BACKUP_DEVICE=switch`, each encrypted at rest and copied off-host |
| `backup-nas.sh` | `backup-nas` | The media tier's state, pulled from `smaug`'s newest snapshot ([ADR-0045](../docs/adr/0045-pull-jellyfins-state-from-a-snapshot-over-ssh.md)) |
| `backup-wiki.sh` | `backup-wiki` | A dump of the wiki's database, pulled off `oracle` ([ADR-0065](../docs/adr/0065-pull-the-wikis-database-to-prometheus-as-a-dump.md)) |
| `backup-library.sh` | `backup-library` | Immich's library, archived on `trinity` and copied to `oracle` ([ADR-0064](../docs/adr/0064-copy-immichs-library-to-oracle-until-the-off-estate-copy-exists.md)) |
| `backup-offsite.sh` | `backup-offsite` | The newest set of each kind onto the medium that leaves the estate ([ADR-0048](../docs/adr/0048-carry-the-estates-backup-sets-with-the-second-recipient.md)) |
| `medium.sh` | — | Sourced by `backup-offsite.sh`: the refusals that stop a "medium" being this host in disguise |
| `backup-gate.sh` | — | Installed on `oracle` as `homelab-backup-gate`, the forced command of the backup keys: lists, reads and adds sets but never deletes or overwrites one; with `--retention`, run by its own timer on `oracle`, it is the only thing that deletes there ([ADR-0204](../docs/adr/0204-let-the-backup-keys-add-to-oracle-and-never-delete.md)) |
| `install-backup-gate.sh` | — | Copies the gate onto `oracle` with a TTY for its sudo prompt; `--check` proves the installed copy matches the repository and refuses an unpinned call; `--keys` prints the `authorized_keys` options |

## Collectors: state as metrics

Each writes a `.prom` file for the node exporter's textfile collector, so a
fact becomes something an alert can watch. Some run on the monitoring host
from a `make` target, and reach `morpheus` over SSH where that is the host
they describe. The rest are installed on the host they describe by
`install-agent-collectors.sh`, which knows which host can run which.

| Script | Reports |
| --- | --- |
| `collect-patch-state.sh`, `collect-pkg-state.sh` | How far behind packages are — a Linux host's apt, and `morpheus`'s pkg |
| `collect-smart-state.sh`, `render-smart-baselines.sh` | SMART health for disks the iLO cannot see, and the known reallocated-sector baselines ([ADR-0046](../docs/adr/0046-record-a-known-static-smart-count-as-a-baseline-not-a-silence.md)) |
| `collect-zpool-state.sh`, `collect-truenas-version.sh` | `smaug`'s pool leaves and TrueNAS version |
| `collect-gateway-state.sh` | The firewall's view of its uplinks and its DDNS record |
| `collect-nut-state.sh` | Whether NUT on the firewall can read the UPS, asked with `upsc` the way a secondary does |
| `collect-cert-expiry.sh` | When the management consoles' certificates expire, read off a handshake inside each console's segment ([ADR-0084](../docs/adr/0084-read-management-certificate-expiry-from-inside-each-segment.md)); and the syslog TLS leaves, the client one from its pinned file with `--file`; and, as `homelab-collect-lab-cert-expiry` on `alexander`, the lab's leaf |
| `collect_silences.py` | Alertmanager's silences, one series each, so a silence is watched rather than remembered |
| `collect-pi-throttle.sh` | The Raspberry Pi's under-voltage and throttle flags from `vcgencmd get_throttled`, on `heimdall` |
| `collect-wifi-signal.sh` | A Wi-Fi host's signal level and link quality from `/proc/net/wireless`, on `heimdall` |
| `collect-container-state.sh` | Whether each container of a compose project is running and healthy, and when it was created |
| `collect-guest-state.sh`, `collect-guest-disk-state.sh`, `collect-thin-pool-state.sh` | The hypervisors' guests: whether they are running (`Saruman` and `gandalf`), how full they are (`Saruman` alone), and how full the thin pools are (both, though `gandalf` has none) |
| `collect-wazuh-manager-state.sh` | The Wazuh manager's agent counts, analysisd queues and dropped events, for the lab's Prometheus ([#1038](https://github.com/Gerrrt/HomeLab/issues/1038)) |
| `collect-wazuh-posture-state.sh` | Each Wazuh agent's SCA score and open vulnerabilities by severity, for the lab's Prometheus; counts only, the findings stay in the SOC |
| `collect-guest-service-state.sh` | Whether the lab Prometheus, Zeek, the Wazuh manager and Velociraptor are healthy, and whether a lab alert has fired for six hours ([ADR-0151](../docs/adr/0151-let-whether-a-lab-alert-has-gone-unattended-cross.md)), read through the guest agent ([ADR-0088](../docs/adr/0088-let-a-named-lab-services-health-cross-read-through-the-guest-agent.md)) |
| `collect-workflow-state.py` | Whether GitHub still fires each scheduled workflow, from the newest completed scheduled run whatever its conclusion, and how long the weekly audit's Claude token has left; run on the monitoring host by `homelab-workflow-state` |
| `collect-port-state.py` | Whether each running container holds the ports and networks it was created with, so a container Docker started without them stops reading healthy ([ADR-0105](../docs/adr/0105-hold-docker-until-the-monitoring-hosts-address-exists.md)); `make port-state` |
| `collect-pve-version.sh`, `collect-pve-firewall-state.sh` | The Proxmox version, and whether its firewall is on |
| `collect-range-state.sh` | `gandalf`'s own range controls: the `vmbr1_host_in` ingress barrier, and `vmbr0` and `sshd` forwarding ([ADR-0126](../docs/adr/0126-monitor-gandalf-now-that-it-stays-on.md)) |
| `collect-iso-store-state.sh` | Whether the ISOs on the NFS store are the ones the repository expects |
| `collect-zeek-mirror-state.sh`, `zeek-mirror.sh` | The `tc` mirror to the Zeek sensor: build it, and whether it carries packets ([ADR-0068](../docs/adr/0068-mirror-the-lab-bridge-to-zeek-with-tc-not-open-vswitch.md)) |
| `collect-pbs-task-state.py` | What `golem`'s Proxmox Backup Server last did: verify, prune and garbage-collection outcomes, its snapshots by verify state and encryption, and when a disk image was last restored ([ADR-0053](../docs/adr/0053-run-pbs-on-saruman-with-its-datastore-on-smaug-over-nfs.md)) |
| `collect-drift-check.sh` | The wiki's drift check and what it found |
| `collect-appliance-state.sh` | Whether `fenrir` is still the appliance its runbook leaves, one pass-or-fail per check ([#1577](https://github.com/Gerrrt/HomeLab/issues/1577)) |
| `collect-hardening-state.sh` | Whether `Saruman` is still as `harden-saruman.md` and ADR-0107 leave it, one pass-or-fail per check |
| `mark-clean-shutdown.sh` | Clean stops by kind, so a disk-fault page can tell a power cut from a shutdown |

## Live-host checks

They need the running estate, so CI cannot run them. Timers do.

| Script | `make` | Checks |
| --- | --- | --- |
| `install-jobs-key.sh` | `jobs-key` | Gives `prometheus`'s jobs a key of their own, on no account and authorised only on their five logins; `ARGS=--check` proves each ([ADR-0152](../docs/adr/0152-give-prometheuss-jobs-a-key-of-their-own.md)) |
| `firewall-gate.sh`, `install-firewall-gate.sh` | `firewall-gate` | The forced command `prometheus`'s job key runs on `morpheus`: a fixed list of read verbs, nothing typed. Installed from a Hicks workstation; `ARGS=--check` compares it from `prometheus` ([ADR-0150](../docs/adr/0150-hold-the-job-key-to-a-forced-command-on-the-firewall-and-off-trinity.md)) |
| `check_pf_hygiene.py` | `pf-hygiene`, `pf-hygiene-state` | `morpheus`'s ruleset as `pfctl -a '*' -vsr` prints it, through the job key's gate (verb `pf-counters`): every user rule an earlier `quick` rule makes unreachable, and each user rule's packets since the filter last loaded, by interface and description only; every 15 minutes as `homelab-pf-hygiene`, for `PfRuleShadowed` and `PfRuleUnused` ([ADR-0181](../docs/adr/0181-find-shadowed-and-unused-firewall-rules.md)) |
| `check_network_inventory.py` | `check-network-inventory` | `docs/network.md`'s hosts against `morpheus`'s ARP table and DHCP pools, read through the job key's gate; daily as `homelab-network-inventory` ([ADR-0157](../docs/adr/0157-diff-the-firewalls-neighbours-against-network-md.md)) |
| `check_firewall_claims.py` | `check-firewall` | [`docs/firewall-claims.yaml`](../docs/firewall-claims.yaml) against the live pfSense ruleset: what each segment's catch-all reaches, and which of the firewall's own addresses it reaches on ssh, http and https and on any other port |
| `segment_proof.py` | — | By hand, from a host on each segment: tries one listener per segment and the firewall's own addresses, then judges the set of runs against [`docs/firewall-claims.yaml`](../docs/firewall-claims.yaml) and the passes [`docs/segment-proof.json`](../docs/segment-proof.json) names ([ADR-0192](../docs/adr/0192-prove-segmentation-with-packets-from-each-segment.md), [runbook](../docs/runbooks/prove-the-segmentation.md)) |
| `check_loki_coverage.py` | `check-loki-coverage` | No Loki rule is blind to a host whose logs it would match |
| `check_versions.py` | `check-versions` | The OS versions the documents claim against what the hosts report |
| `capacity_report.py` | `capacity-report` | Reads, not checks: the rack's and Saruman's energy over 28 days (and its cost, with a rate), the rack inlet temperature, and the date each filling filesystem fills, as one markdown report from Prometheus. Rack watts are an estimate from the UPS load and `capacity/energy.yaml`'s rating |
| `qga-resync.py` | `qga-resync` | Resets a guest agent's parser and proves it with a ping, when `qm agent` says it is not running but the guest is fine — on `Saruman`, as root |
| `check-ruleset.sh` | `check-ruleset`, `apply-ruleset` | The ruleset on `main` against [`.github/rulesets/main.json`](../.github/OVERVIEW.md); its fixtures run in `self-tests.sh` |
| `snmp-verify.sh`, `snmp-walk.sh` | `snmp-verify`, `snmp-walk` | Each SNMP device answers its current credential; walk one subtree the way the exporter would |
| `snmp-targets.sh`, `snmp-auth.sh`, `snmp-mibs.sh`, `snmp-generate.sh` | `snmp-generate`, `snmp-mibs` | The SNMP inventory and auth blocks, read once; the vendor MIBs `generator.yaml` needs; and the regeneration of `snmp.yaml` from them |

## Dashboards and the lab

| Script | `make` | Does |
| --- | --- | --- |
| `export-dashboards.sh`, `export_dashboards.py` | `dashboards-export` | Folds UI edits in the running Grafana back over the committed JSON |
| `capture-screenshots.sh` | `screenshots` | Renders the dashboards into [`docs/images/`](../docs/images/README.md) |
| `phoenix-drill.sh` | — | The Phoenix drill's stopwatch: start, mark each phase, finish, and print the As-run row; it changes nothing in the lab ([ADR-0156](../docs/adr/0156-time-a-repository-only-rebuild-of-the-lab-domain-each-quarter.md), [`run-the-phoenix-drill.md`](../docs/runbooks/run-the-phoenix-drill.md)) |
| `packer-smoke.sh` | — | Clones a Packer template, boots it, checks it and destroys it ([`packer/`](../packer/README.md)) |
| `finish-attack-vm.sh` | — | Finishes the range's attack VM, `ragnarok`, after `tofu/` makes it on `gandalf` from 902 ([ADR-0116](../docs/adr/0116-build-the-range-attack-vm-with-opentofu-and-prove-it-with-a-script.md)): writes `99-no-forward.conf` and ADR-0014's outbound scope as an nftables policy, at the IP stack and at `eth0`'s egress for raw Ethernet, widened by [ADR-0209](../docs/adr/0209-keep-ragnarok-on-as-a-desktop-that-reaches-hackthebox.md) to 80/443, HackTheBox's VPN and `tun0`, with RDP from Hicks only and SSH on keys, installs `bh_autoingest.py` as `kali`'s user service ([ADR-0213](../docs/adr/0213-give-the-range-its-own-bloodhound-guest-and-ship-zips-to-it.md)), and proves it neither forwards, NATs nor reaches past those, over SSH checked against a host key read through the guest agent ([`build-the-playground.md`](../docs/runbooks/build-the-playground.md) §5) |
| `stage-web-target.sh` | — | On `phoenix`: pushes Docker, OWASP crAPI and Juice Shop onto `nidhogg`, the range target with no route out, through `ragnarok`'s SSH and by pinned digest, then starts them and prints their memory ([`build-nidhogg.md`](../docs/runbooks/build-nidhogg.md)) |
| `prepare-bloodhound-guest.sh` | — | Prepares a BloodHound guest cloned from 901: the data disk at `/srv/bloodhound-data`, Docker, `age`, `sops` and the checkout. Run on the guest with `sudo`; re-runnable ([`build-fimbulwinter.md`](../docs/runbooks/build-fimbulwinter.md) §4) |
| `stage-agent-msis.sh` | — | Stages the Wazuh and Velociraptor MSIs the lab pipeline installs, and the two Debian packages `garuda` installs, into `${SOC_DATA_DIR}/agent-msi` on `odin`, which the SOC stack's Caddy serves. The vendor packages are checked against their pins; the Velociraptor `.deb` is built by the server and its hash printed ([#1068](https://github.com/Gerrrt/HomeLab/issues/1068), [ADR-0092](../docs/adr/0092-enrol-garuda-in-odins-soc-with-debian-packages-staged-on-odin.md)) |
| `stage-sqlexpress.sh` | — | Stages the offline SQL Server Express installer the `weakness_mssql` tag installs into `${SOC_DATA_DIR}/agent-msi` on `odin`, beside the SOC MSIs, and prints its sha256 for the `group_vars` pin ([ADR-0228](../docs/adr/0228-give-a-roasted-credential-a-next-hop.md)) |
| `import-cloud-template.sh` | — | Imports Alpine's or Gentoo's own signed cloud image onto `Saruman` as a staging template, for Packer's `proxmox-clone` builder to finish ([ADR-0090](../docs/adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md), [`build-the-lab-templates.md`](../docs/runbooks/build-the-lab-templates.md)) |
| `lab-known-hosts.sh` | — | Reads the lab domain's SSH host keys through the guest agent into `ansible/.known_hosts`, after any rebuild; guest names as arguments read only those ([ADR-0085](../docs/adr/0085-check-the-lab-domains-host-keys-against-keys-read-through-the-guest-agent.md)) |
| `gen_population.py` | — | The lab domain's users, into `ansible/population/` |
| `pingcastle_report.py` | — | On `phoenix`: summarises a PingCastle health check of the lab domain, diffs two, and asserts one against the weakness tags in [`ansible/pingcastle.json`](../ansible/pingcastle.json) ([ADR-0193](../docs/adr/0193-rate-the-lab-domain-with-pingcastle-against-the-weakness-tags.md)) |
| `vendor-wazuh-certs-tool.sh` | — | Vendors Wazuh's cert tool at one sha256 into soc's or (with `DEST`) scratch's copy, both 5.0, `--check`s it offline (in `validate.sh` and CI), or reports whether `--upstream` has moved ([ADR-0094](../docs/adr/0094-vendor-the-wazuh-cert-tool-and-mint-the-soc-ca-offline.md)) |
| `wazuh5-certs-mint.sh` | — | The `wazuh.certs` entrypoint in soc and scratch: mints the CA and the leafs Wazuh 5.0 needs (indexer, manager, `-remoted`, `-apid`, dashboard, admin) with the stack's vendored 5.0 tool, offline, owned `root:101` `0640`; refuses an unpinned tool or a CA key in the certs dir; its fixtures run in `self-tests.sh` ([ADR-0219](../docs/adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md), [ADR-0233](../docs/adr/0233-cut-odin-over-to-wazuh-5.md)) |
| `bh_autoingest.py` | — | Runs on `ragnarok` as `kali`'s systemd user service, installed by `finish-attack-vm.sh`: watches `~/labs` and `~/engagements` with `inotifywait` and uploads each BloodHound zip written under a box's `loot/bloodhound/` to `fimbulwinter` through BloodHound CE's file-upload API, clearing the graph first when the zip is from another box ([ADR-0213](../docs/adr/0213-give-the-range-its-own-bloodhound-guest-and-ship-zips-to-it.md)) |
| `bloodhound_paths.py` | — | From a Hicks workstation: snapshots BloodHound CE's answers to `stacks/bloodhound/paths.json`'s questions by name, diffs two snapshots, and asserts one against the weakness tags that were on ([ADR-0191](../docs/adr/0191-diff-bloodhound-snapshots-against-the-weakness-tags.md)) |
| `vendor-ja4.sh` | — | Vendors the JA4+ Zeek scripts at one commit ([ADR-0069](../docs/adr/0069-vendor-the-ja4-scripts-into-the-sensor-stack-rather-than-build-an-image.md)) |
| `vendor-sysmon-config.sh` | — | Vendors sysmon-modular's Sysmon config from one release, or `--check`s it ([ADR-0080](../docs/adr/0080-record-the-lab-domain-with-sysmon-and-capture-on-demand-with-pktmon.md)) |
| `vendor-atomics.sh` | — | Vendors the Atomic Red Team technique files `atomics/catalogue.yaml` names, from one commit, or `--check`s them against it ([ADR-0189](../docs/adr/0189-run-pinned-atomic-red-team-tests-and-assert-what-the-soc-raised.md)) |
| `atomic_plan.py` | — | Turns `atomics/catalogue.yaml` and the vendored tests into the command lines `ansible/atomics.yml` runs; `--check` (in `check_detection_config.sh`) holds the files to `VENDORED`'s sha256s, refuses tests with prerequisites or another executor, and wants a replay case for every expected rule ([ADR-0189](../docs/adr/0189-run-pinned-atomic-red-team-tests-and-assert-what-the-soc-raised.md)) |
| `assert_atomics.py` | — | On `odin`, after `ansible/atomics.yml`: reads the run's timeline and the Wazuh 5.0 indexer's findings, and prints, per test, the expected rules against those raised from that host inside its window, as a table for the exercise record; `--save-replay` also writes the run for the kingdom map's watch room ([ADR-0237](../docs/adr/0237-play-finished-attack-runs-back-on-the-kingdom-map.md)) ([ADR-0189](../docs/adr/0189-run-pinned-atomic-red-team-tests-and-assert-what-the-soc-raised.md)) |
| `gameday.py` | — | Checks `gamedays/catalogue.yaml` against the rules (each expected alert exists, each budget exceeds its rule's `for:`, each `runbook_url` resolves to a file and heading) when `make docs` writes the scenario table into `docs/runbooks/run-a-game-day.md`; `report RECORD` scores one game day's timed page and recovery for the exercise record ([ADR-0200](../docs/adr/0200-run-a-quarterly-game-day-against-the-pages-and-their-runbooks.md)) |
| `state_of_elysian.py` | — | The quarterly State of Elysian report: counts a quarter from git (ADRs and exercises added, changelog entries, standing figures at both ends) and GitHub's search API (PRs merged, issues opened and closed) into `docs/state/<quarter>.md`, with no AI; `state-report.yml` runs it each quarter ([ADR-0201](../docs/adr/0201-write-a-quarterly-state-of-elysian-report-by-counting.md)) |

## Cloud sessions

| Script | `make` | Does |
| --- | --- | --- |
| `cloud-setup.sh` | — | Provisions a Claude Code cloud VM for this repository, as root, from the cloud environment's setup script: the pinned tools and the `lint` profile's images. `--banner` prints the SessionStart banner and, in a cloud session, pulls missing lint images in the background; `--setup-sum` prints the snapshot checksum; `--self-test` checks its parsers and the banner ([`verify-the-cloud-environment.md`](../docs/runbooks/verify-the-cloud-environment.md)) |

## The changelog

| Script | `make` | Does |
| --- | --- | --- |
| `fold_changelog.py` | `changelog-fold`, `changelog-check` | Folds the entry files in `docs/changelog.d/` into `docs/changelog.md`, verbatim and newest first, rewriting only their relative links; `--check`, which CI and `validate.sh` run, fails a file that would not fold. The weekly `changelog-fold.yml` runs it and opens the pull request ([ADR-0169](../docs/adr/0169-write-each-changelog-entry-as-its-own-file.md)) |

## The docs site

| Script | `make` | Does |
| --- | --- | --- |
| `build_site.py` | `site` | Builds the user guide served at homelab.g3rt.com from `site/pages/`, in `site/nav.txt`'s order, then fails if any file of the output carries an IP or MAC address, a host or segment name read from `docs/network.md`, `docs/hardware.md` and `tofu/guests.tf`, or anything shaped like a credential; `--check DIR` checks a built tree and nothing else. Needs markdown-it-py from `requirements-site.txt`. `pages.yml` runs it on pull requests and deploys it from `main` ([ADR-0221](../docs/adr/0221-publish-a-curated-user-guide-on-github-pages.md)) |

## Adding a script

- **Give it a `make` target** with a `##` comment, so `make help` lists it.
- **Write the header first:** what it does, why it is a script rather than a
  step somewhere else, and what it refuses to do.
- **It passes `make lint`.** That means shellcheck for shell, and
  editorconfig for everything.
- **If it runs on a schedule, it goes through `run-scheduled.sh`.** It also
  needs a row in `install-timers.sh` and a unit pair under `systemd/`;
  `make check-timers` fails until all three agree.
- **If it is a check, give it fixtures** that `self-tests.sh` runs, so the
  check is itself checked. A `check_*` or `check-*` with neither a suite nor a line in
  `negative-fixtures-exempt.txt` fails `check_negative_fixtures.sh`.
