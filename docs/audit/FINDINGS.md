| id | status | severity | area | first-seen | last-seen | issue | summary |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 9bb36ce344 | fixed | low | stacks observability | 2026-12-22 | 2026-12-22 | — | observability.md routing section said nothing sets continue; alertmanager.yaml sets it on the heartbeat Watchdog route |
| fb0c534cde | fixed | low | stacks observability | 2026-12-22 | 2026-12-22 | — | observability README layout omitted alloy/alloy-deb.sha256, the Alloy package checksums deploy-agent.sh reads |
| 2e757587bd | fixed | low | scripts-systemd-github | 2026-12-14 | 2026-12-22 | — | .github/OVERVIEW.md says Boot hardened services starts twelve services; ci.yml boots thirteen, Wealthfolio among them |
| 4bea17a9ad | fixed | low | scripts-systemd-github | 2026-12-14 | 2026-12-22 | — | .github/OVERVIEW.md says five checks must pass; rulesets/main.json requires six, with Human read |
| 17c145b3f2 | fixed | low | scripts-systemd-github | 2026-12-14 | 2026-12-22 | — | .github/OVERVIEW.md ci.yml row omits the Mutation score job |
| d619c8f830 | fixed | low | scripts-systemd-github | 2026-12-14 | 2026-12-22 | — | .github/OVERVIEW.md close-keywords.yml row omits the Human read job and its labeled and unlabeled triggers |
| 7f71083e2d | fixed | low | scripts-systemd-github | 2026-12-14 | 2026-12-14 | — | systemd/README.md host row and scripts/README.md install-host-units row omitted homelab-host-firewall (ADR-0203) |
| 4026170308 | fixed | low | stacks observability | 2026-12-07 | 2026-12-07 | — | observability README did not name the opencanary service and counted eleven services; compose.yaml runs twelve in the default profile |
| b56a7724ab | fixed | low | stacks lab | 2026-12-07 | 2026-12-07 | — | root README said the lab stack has six services; compose.yaml and the stack README have seven |
| 508692279c | fixed | low | stacks observability | 2026-12-07 | 2026-12-07 | — | observability README rule-file lists omitted slo and display, and the alloy layout omitted logs.alloy |
| 6387699fb0 | fixed | low | stacks observability | 2026-12-07 | 2026-12-08 | #2152 | stacks/observability/compose.yaml comments say docker compose ps shows eleven services; the stack runs twelve |
| 6df00c06c5 | fixed | low | scripts-systemd-github | 2026-12-04 | 2026-12-04 | — | scripts/README.md said validate.sh runs every row of its validate table but the last seven; it also skips check_close_keywords.py, check_hardened_boot.sh and require-no-skip.sh, and runs two of the seven through lint.sh |
| bf313bf382 | fixed | low | scripts-systemd-github | 2026-12-04 | 2026-12-08 | #2044 | .github/OVERVIEW.md Dependabot section omits the Dockerfile entries for stacks/media/cdrip and stacks/observability/probe and the npm entry for the probe |
| f8172a7b90 | fixed | low | scripts-systemd-github | 2026-12-04 | 2026-12-08 | #2045 | .github/OVERVIEW.md says each workflow starts from contents: read; deploy-ping.yml and scorecard.yml start from permissions: {} |
| 674fa6fee9 | fixed | low | stacks observability | 2026-12-04 | 2026-12-04 | — | observability.md said thirty-seven rules carry category: security; the rule files carry forty-seven |
| 592e7b0dd7 | fixed | low | secrets tofu packer | 2026-12-04 | 2026-12-08 | #2047 | secrets/README.md "How they reach the containers" lists the Grafana pair for .env and four alertmanager files; render-config.sh writes more compose values, seven files and the probe's credentials.json |
| ebef7121fa | fixed | low | secrets tofu packer | 2026-12-04 | 2026-12-04 | — | build-the-sensitive-tier-host.md key table omitted HA_PROMETHEUS_AUTHORIZATION, WALL_HA_TOKEN and HA_MEDIATV_MAC, which sensitive.example.yaml and compose require |
| 2daf47029f | fixed | low | adr | 2026-11-30 | 2026-11-30 | — | deploy-merged-changes.md said a merge deploys itself on two hosts only; smaug converges hourly since ADR-0148, and architecture.md still said oracle's deploy was "like smaug's" |
| 006c93b921 | fixed | low | adr | 2026-11-30 | 2026-12-08 | #1882 | ADR-0100 decision 1 says two Glance pages; stacks/sensitive/glance/pages has ten |
| db03eeecf1 | fixed | low | adr | 2026-11-30 | 2026-12-08 | #1883 | ADR-0098 decision 1 says a 64 MiB ceiling for Glance; compose.yaml sets 256m |
| 1c073c1d6d | fixed | low | ansible readme | 2026-11-29 | 2026-11-29 | — | ansible/README.md roles list omitted weakness_unsigned_ldap, weakness_maq and weakness_spooler, which lab-domain.yml runs |
| b488a8bd4a | fixed | low | ansible readme | 2026-11-29 | 2026-11-29 | — | ansible/README.md groups list omitted lab_domain, the parent of all six hosts in hosts.yaml |
| 1d32bf19cb | fixed | low | ansible runbook | 2026-11-29 | 2026-11-29 | — | build-the-lab-domain.md tag table omitted the unsigned_ldap, maq, spooler and sysmon tags, and called six of the weakness tags the last; there are nine |
| 03dd06a283 | fixed | low | secrets tofu packer | 2026-11-29 | 2026-11-29 | — | packer/README.md did not name ubuntu/prune.sh and ubuntu/no-initramfs-network.sh, which the Ubuntu build runs |
| bcdd53ccbd | fixed | low | stacks observability | 2026-11-29 | 2026-11-29 | — | observability.md said eleven rules carry category: security; the rule files carry thirty-seven |
| 0d226bf220 | fixed | low | stacks media | 2026-11-29 | 2026-11-29 | — | root README layout comment for stacks/media omitted MakeMKV |
| a3cf65add6 | fixed | low | images | 2026-11-29 | 2026-11-29 | #1826 | docs/images/README.md and README.md date the screenshots 2026-10-10; the six PNGs were re-shot and merged 2026-11-28 (#1803) |
| e62c719da3 | fixed | low | stacks observability | 2026-11-29 | 2026-11-29 | — | observability README did not name the archiver, gitleaks, trivy and seven lint-profile services in compose.yaml |
| 3128f7442f | fixed | low | stacks media | 2026-11-29 | 2026-11-29 | — | media README and architecture.md said MakeMKV not yet deployed and its 5800 pass not yet created; changelog and network.md record both on 2026-11-28 |
| 65a5df621c | fixed | low | adr | 2026-11-29 | 2026-11-29 | — | build-the-nas.md step on rips/ said builtin_users Modify lets samwise move rips; ADR-0134 replaced that entry with one for samwise |
| 965778131d | fixed | low | scripts-systemd-github | 2026-11-28 | 2026-11-28 | #1807 | .github/OVERVIEW.md Dependabot section says one entry per stack and one Alloy PR per stack; dependabot.yml shares one entry across eight stacks and groups Alloy |
| bc4669b371 | fixed | medium | secrets tofu packer | 2026-11-28 | 2026-11-28 | #1810 | secrets/observability.example.yaml lacks INGEST_TOKEN_GANDALF, which render-config.sh and compose require |
| 539596a23f | fixed | low | secrets tofu packer | 2026-11-28 | 2026-11-28 | #1809 | secrets/README.md says tofu.example.yaml documents one key; it documents two |
| 6ce6eec68d | private | high | cross-repo wiki contract | 2026-11-28 | 2026-11-28 | Lemmiwinks#419 | security finding in cross-repo wiki contract; operator review |
| b64e73144b | fixed | low | stacks observability | 2026-11-28 | 2026-11-28 | #1805 | observability compose.yaml comment says docker compose ps shows nine services; the stack runs ten |
| 830b648391 | fixed | low | stacks media | 2026-11-28 | 2026-11-28 | — | media README said stacks/sensitive puts seventeen services behind Caddy; compose has twenty-three |
| 4fd953fdfd | fixed | low | stacks observability | 2026-11-28 | 2026-11-28 | — | renderer service (capture profile) in compose.yaml not named in the observability README |
| f0f7777d3a | fixed | low | scripts-systemd-github | 2026-11-28 | 2026-11-28 | #1799 | .github/OVERVIEW.md digests.yml row omits the cloud image pins its tool-versions job checks |
| e8db150ef8 | fixed | low | scripts-systemd-github | 2026-11-28 | 2026-11-28 | — | scripts/README.md check_tool_versions.py row omitted the cloud image pins it checks |
| e3f55c9e3e | fixed | low | scripts-systemd-github | 2026-11-27 | 2026-11-28 | #1795 | .github/OVERVIEW.md has no rows for cve-scan.yml and wiki-watch.yml |
| 77fd409354 | fixed | low | scripts-systemd-github | 2026-11-27 | 2026-11-27 | — | 14 scripts had no row or mention in scripts/README.md |
| fb041b8be3 | fixed | low | scripts-systemd-github | 2026-11-27 | 2026-11-27 | — | agent/homelab-range-state had no row in systemd/README.md |
| 1a7bc73c1d | private | high | cross-repo wiki contract | 2026-11-26 | 2026-11-26 | Lemmiwinks#420 | security finding in cross-repo wiki contract; operator review |
| 969fb57d63 | fixed | low | ansible readme | 2026-11-27 | 2026-11-27 | — | endpoint_admin role, tag and LAB_ENDPOINT_ADMIN_PASSWORD missing from ansible/README.md |
| a6ad0e024f | fixed | low | stacks observability | 2026-11-27 | 2026-11-27 | — | observability.md said all eight deploy rules tested; there are ten |
| 0eb8a2c9e0 | fixed | low | stacks observability | 2026-11-27 | 2026-11-27 | — | observability.md said all sixty-one host rules tested; there are sixty-seven |
