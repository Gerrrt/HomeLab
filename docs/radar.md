# Tech radar

What this estate uses, is trying, would consider, and has turned down, each
placed by the decision that put it there
([ADR-0198](adr/0198-keep-a-quarterly-tech-radar-written-from-the-decisions.md)).
It is a map of the ADRs, not a second place to decide: a blip moves when a
decision does.

- **Adopt:** in use and proven. It has run, and something would fail if it
  stopped.
- **Trial:** in use and decided, but not yet proven over a quarter.
- **Assess:** worth deciding about. Not in use.
- **Hold:** declined, or retired. Do not reach for it without a new reason,
  which means a new ADR.

The rows are written from [`radar.yaml`](radar.yaml) by `make docs`. Edit
there, never in the tables. Once a quarter a person reads every row against
the repository and moves the `reviewed` date
([runbook](runbooks/review-the-tech-radar.md)); the weekly End-of-life watch
opens an issue when that is more than a quarter old.

## The rings

<!-- BEGIN GENERATED radar (make docs; edit docs/radar.yaml, not this block) -->
Last reviewed 2026-12-08. 74 blips.

### Adopt: in use and proven

| Blip | Quadrant | Decided by |
| --- | --- | --- |
| Docker Compose, one stack per host | platforms | [ADR-0004](adr/0004-one-compose-stack-per-host.md) |
| Glance | platforms | [ADR-0098](adr/0098-add-glance-as-the-operators-start-page-beside-homepage.md), [ADR-0103](adr/0103-retire-homepage-and-serve-the-household-page-from-glance.md) |
| Home Assistant | platforms | [ADR-0097](adr/0097-reach-the-lg-tv-from-home-assistant-and-wake-it-across-the-vlan.md), [ADR-0104](adr/0104-bring-the-ring-alarm-into-home-assistant-through-ring-mqtt.md) |
| pfSense | platforms | [ADR-0006](adr/0006-detect-at-the-chokepoint.md), [ADR-0010](adr/0010-keep-the-resolver-on-the-gateway.md), [ADR-0129](adr/0129-close-the-firewalls-own-addresses-and-take-passwords-off-its-ssh.md) |
| Proxmox Backup Server | platforms | [ADR-0053](adr/0053-run-pbs-on-saruman-with-its-datastore-on-smaug-over-nfs.md) |
| Proxmox VE | platforms | [ADR-0020](adr/0020-run-the-lab-stack-in-a-guest-with-its-own-prometheus.md), [ADR-0053](adr/0053-run-pbs-on-saruman-with-its-datastore-on-smaug-over-nfs.md), [ADR-0076](adr/0076-provision-lab-guests-with-opentofu-and-encrypt-its-state-from-the-first-apply.md) |
| Raspberry Pi 5 wall kiosk | platforms | [ADR-0119](adr/0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md) |
| RouterOS on the CRS326 | platforms | [ADR-0041](adr/0041-run-the-crs326-on-routeros-and-keep-neo-and-its-switch-lan.md) |
| TrueNAS | platforms | [ADR-0040](adr/0040-run-truenas-on-smaug-and-keep-the-media-stack-in-this-repository.md), [ADR-0133](adr/0133-turn-truenas-connect-off-on-smaug.md) |
| Wiki.js | platforms | [ADR-0089](adr/0089-keep-the-wiki-on-wikijs-2-until-a-named-trigger-fires.md), [ADR-0108](adr/0108-move-the-wiki-to-wikijs-3-by-export-and-import.md) |
| Ansible | tools | [ADR-0077](adr/0077-configure-the-lab-domain-with-ansible-from-phoenix.md) |
| Atomic Red Team | tools | [ADR-0189](adr/0189-run-pinned-atomic-red-team-tests-and-assert-what-the-soc-raised.md), [ADR-0195](adr/0195-let-an-atomic-test-run-its-prerequisite-check-but-never-the-fetch.md), [ADR-0227](adr/0227-extend-the-atomic-suite-to-new-tactics-a-server-and-a-dc.md) |
| BloodHound CE | tools | [ADR-0081](adr/0081-run-bloodhound-ce-on-a-saruman-guest.md), [ADR-0191](adr/0191-diff-bloodhound-snapshots-against-the-weakness-tags.md) |
| cosign signer verification | tools | [ADR-0161](adr/0161-verify-the-signer-of-every-signed-image-in-ci.md) |
| coverage.py | tools | [ADR-0179](adr/0179-hold-python-test-coverage-to-a-floor-that-only-rises.md) |
| OpenTofu | tools | [ADR-0076](adr/0076-provision-lab-guests-with-opentofu-and-encrypt-its-state-from-the-first-apply.md) |
| OpenVAS, on demand only | tools | [ADR-0093](adr/0093-run-openvas-on-garuda-on-demand-scoped-to-the-domain-by-nftables.md) |
| Packer | tools | [ADR-0074](adr/0074-build-the-lab-templates-with-packer-from-phoenix.md) |
| PingCastle | tools | [ADR-0193](adr/0193-rate-the-lab-domain-with-pingcastle-against-the-weakness-tags.md) |
| Playwright | tools | [ADR-0163](adr/0163-prove-household-logins-with-a-browser-probe.md) |
| Prometheus, Loki and Alloy | tools | [ADR-0003](adr/0003-observability-stack-selection.md) |
| Sliver | tools | [ADR-0095](adr/0095-run-sliver-as-the-range-c2-on-the-attack-vm.md) |
| SOPS and age | tools | [ADR-0005](adr/0005-secrets-with-sops-and-age.md), [ADR-0024](adr/0024-hold-a-second-age-recipient-and-prove-each-one-separately.md), [ADR-0173](adr/0173-hold-sops-keys-to-an-age-from-their-own-history.md) |
| Velociraptor | tools | [ADR-0030](adr/0030-give-the-security-tooling-its-own-guest-and-its-own-stack.md), [ADR-0183](adr/0183-verify-the-velociraptor-gui-against-its-own-ca.md) |
| Wazuh | tools | [ADR-0030](adr/0030-give-the-security-tooling-its-own-guest-and-its-own-stack.md), [ADR-0094](adr/0094-vendor-the-wazuh-cert-tool-and-mint-the-soc-ca-offline.md), [ADR-0219](adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md) |
| Zeek | tools | [ADR-0068](adr/0068-mirror-the-lab-bridge-to-zeek-with-tc-not-open-vswitch.md), [ADR-0155](adr/0155-prove-detections-by-replay.md) |
| Architecture decision records | techniques | [ADR-0001](adr/0001-record-architecture-decisions.md), [ADR-0115](adr/0115-mark-partial-supersession-with-a-note-and-check-the-back-links.md) |
| Changelog fragments | techniques | [ADR-0169](adr/0169-write-each-changelog-entry-as-its-own-file.md) |
| Controls catalogue with freshness | techniques | [ADR-0154](adr/0154-keep-a-controls-catalogue-joined-to-existing-evidence.md), [ADR-0180](adr/0180-show-the-controls-heat-map-on-the-wall.md) |
| Converge on a timer | techniques | [ADR-0021](adr/0021-converge-on-a-timer-instead-of-deploying-over-ssh.md), [ADR-0159](adr/0159-kick-converge-from-a-ci-green-ping.md), [ADR-0164](adr/0164-freeze-a-stack-after-a-failed-deploy.md) |
| Coverage ratchet | techniques | [ADR-0179](adr/0179-hold-python-test-coverage-to-a-floor-that-only-rises.md) |
| Detection replay in CI | techniques | [ADR-0155](adr/0155-prove-detections-by-replay.md) |
| Honey credentials | techniques | [ADR-0188](adr/0188-plant-a-honey-account-in-the-lab-domain.md) |
| Human-read label on risky paths | techniques | [ADR-0175](adr/0175-hold-risky-pull-requests-for-the-owners-human-read-label.md) |
| Monthly restore drill | techniques | [ADR-0176](adr/0176-drill-a-restore-of-the-newest-set-every-month.md) |
| Patch rings | techniques | [ADR-0160](adr/0160-patch-the-estates-linux-hosts-on-three-rings.md) |
| Segmentation proof by packet | techniques | [ADR-0192](adr/0192-prove-segmentation-with-packets-from-each-segment.md), [ADR-0196](adr/0196-sweep-two-ports-per-canary-so-the-segment-proof-trips-its-alert.md) |
| Service-level objectives from probes | techniques | [ADR-0162](adr/0162-hold-household-services-to-objectives-from-their-probes.md) |
| VEX statements | techniques | [ADR-0186](adr/0186-answer-cve-findings-that-do-not-apply-with-vex.md) |
| VLAN segmentation by trust | techniques | [ADR-0002](adr/0002-vlan-segmentation-strategy.md), [ADR-0008](adr/0008-place-services-by-data-trust.md), [ADR-0192](adr/0192-prove-segmentation-with-packets-from-each-segment.md) |
| Workflow action lockfile | techniques | [ADR-0170](adr/0170-lock-every-workflows-actions-in-actions-lock.md) |
| Bash with shellcheck | languages and frameworks | [ADR-0026](adr/0026-check-the-documents-where-the-truth-is.md) |
| HCL for Packer and OpenTofu | languages and frameworks | [ADR-0074](adr/0074-build-the-lab-templates-with-packer-from-phoenix.md), [ADR-0076](adr/0076-provision-lab-guests-with-opentofu-and-encrypt-its-state-from-the-first-apply.md) |
| LogQL alert rules | languages and frameworks | [ADR-0003](adr/0003-observability-stack-selection.md), [ADR-0155](adr/0155-prove-detections-by-replay.md) |
| Python standard library checkers with embedded fixtures | languages and frameworks | [ADR-0026](adr/0026-check-the-documents-where-the-truth-is.md), [ADR-0179](adr/0179-hold-python-test-coverage-to-a-floor-that-only-rises.md) |

### Trial: in use, not yet proven over a quarter

| Blip | Quadrant | Decided by |
| --- | --- | --- |
| OpenCanary | tools | [ADR-0187](adr/0187-put-an-opencanary-decoy-on-the-management-segment.md) |
| A curated user guide on GitHub Pages | techniques | [ADR-0221](adr/0221-publish-a-curated-user-guide-on-github-pages.md) |
| Game days | techniques | [ADR-0200](adr/0200-run-a-quarterly-game-day-against-the-pages-and-their-runbooks.md) |
| Household data map | techniques | [ADR-0199](adr/0199-keep-a-household-data-map-written-from-the-ledger.md) |
| Mutation testing | techniques | [ADR-0197](adr/0197-hold-the-python-suites-to-a-mutation-score-that-only-rises.md), [ADR-0225](adr/0225-measure-the-mutation-score-weekly-not-on-each-pull-request.md) |
| Repository-only rebuild drill | techniques | [ADR-0156](adr/0156-time-a-repository-only-rebuild-of-the-lab-domain-each-quarter.md) |
| Sigma rules in the Wazuh 5 indexer | techniques | [ADR-0219](adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md) |

### Assess: worth deciding about, not in use

| Blip | Quadrant | Decided by |
| --- | --- | --- |
| Single sign-on for the sensitive tier | platforms | [ADR-0022](adr/0022-expire-the-sso-deferral-when-the-tier-holds-real-data.md), [ADR-0075](adr/0075-re-accept-the-sso-deferral-once-the-tier-holds-real-data.md) |
| kcov | tools | [ADR-0179](adr/0179-hold-python-test-coverage-to-a-floor-that-only-rises.md) |

### Hold: declined or retired

| Blip | Quadrant | Decided by |
| --- | --- | --- |
| Frigate | platforms | [ADR-0032](adr/0032-decline-frigate-while-the-cameras-are-ring.md) |
| GitHub Actions self-hosted runners | platforms | [ADR-0021](adr/0021-converge-on-a-timer-instead-of-deploying-over-ssh.md) |
| Homebox | platforms | [ADR-0058](adr/0058-decline-homebox-because-hardware-md-and-paperless-already-hold-its-records.md) |
| Homepage | platforms | [ADR-0103](adr/0103-retire-homepage-and-serve-the-household-page-from-glance.md) |
| Plex | platforms | [ADR-0056](adr/0056-decline-plex-because-every-screen-on-casabonita-plays-jellyfin.md) |
| Proxmox clustering | platforms | [ADR-0039](adr/0039-decline-proxmox-clustering-while-ifrit-is-the-range.md) |
| Caldera | tools | [ADR-0189](adr/0189-run-pinned-atomic-red-team-tests-and-assert-what-the-soc-raised.md) |
| KICS and Checkov | tools | Declined in the 2026-11-30 audit plan: the bespoke checkers and lint.sh cover the same ground. |
| Molecule | tools | [ADR-0156](adr/0156-time-a-repository-only-rebuild-of-the-lab-domain-each-quarter.md) |
| Nuclei | tools | Declined in the 2026-11-30 audit plan. |
| Open vSwitch | tools | [ADR-0068](adr/0068-mirror-the-lab-bridge-to-zeek-with-tc-not-open-vswitch.md) |
| OpenSCAP and Lynis | tools | Declined in the 2026-11-30 audit plan: Wazuh SCA already scores host configuration. |
| Renovate | tools | Declined in the 2026-11-30 audit plan: Dependabot already bumps every pin. |
| Sloth and Pyrra | tools | [ADR-0162](adr/0162-hold-household-services-to-objectives-from-their-probes.md) |
| Uptime Kuma | tools | Declined in the 2026-11-30 audit plan: blackbox probes and the SLOs already watch uptime. |
| OSCAL | techniques | [ADR-0154](adr/0154-keep-a-controls-catalogue-joined-to-existing-evidence.md) |
| Per-PR LLM review | techniques | Declined in the 2026-11-30 audit plan: the weekly audit is the one scheduled Claude review. |
| Pre-commit hooks | techniques | Declined in the 2026-11-30 audit plan: CI and the session hooks are the gate. |
| Publishing docs/ whole as a site | techniques | [ADR-0221](adr/0221-publish-a-curated-user-guide-on-github-pages.md) |
| Sigma converted to LogQL | techniques | [ADR-0155](adr/0155-prove-detections-by-replay.md) |
<!-- END GENERATED radar -->
