SHELL := /bin/bash
# Every recipe runs strict (#849). A failing $(cmd) in a `for` list is still ignored: capture it first.
.SHELLFLAGS := -eu -o pipefail -c
.DEFAULT_GOAL := help

STACK       ?= observability
# A second host's copy of a stack, with its own secrets and tunables (ADR-0213).
INSTANCE    ?=
export INSTANCE
SECRETS_NAME = $(or $(INSTANCE),$(STACK))
# The first python3 on PATH that can import yaml, else /usr/bin/python3 (#1067).
FIND_PYTHON = IFS=:; for d in $$PATH; do [ -x "$$d/python3" ] && "$$d/python3" -c 'import yaml' >/dev/null 2>&1 && { echo "$$d/python3"; exit 0; }; done; [ -x /usr/bin/python3 ] && echo /usr/bin/python3 || echo python3
ifeq ($(origin PYTHON),undefined)
PYTHON := $(shell $(FIND_PYTHON))
endif
# Exported so that `up`'s sub-make inherits this choice (#1067).
export PYTHON
# The scripts call `python3` themselves, so a shim for $(PYTHON) goes first on PATH (#1067).
ifneq ($(filter /%,$(PYTHON)),)
PYTHON_SHIM := $(HOME)/.cache/homelab-make/$(shell printf '%s' '$(PYTHON)' | cksum | cut -d' ' -f1)
$(shell mkdir -p '$(PYTHON_SHIM)' && printf '#!/bin/sh\nexec %s "$$@"\n' '$(PYTHON)' > '$(PYTHON_SHIM)/python3' && chmod 0755 '$(PYTHON_SHIM)/python3')
ifeq ($(findstring $(PYTHON_SHIM),$(PATH)),)
export PATH := $(PYTHON_SHIM):$(PATH)
endif
endif
# 24h: the window is the detection lag, and Saruman's ~15 lines an hour allow no shorter one (#335).
WINDOW      ?= 24h
# The firewall, for the jobs that read it over SSH, through the gate only (ADR-0150).
FW_HOST     ?= 10.0.99.1
FW_USER     ?= root
STACK_DIR   := stacks/$(STACK)
COMPOSE     := docker compose -f $(STACK_DIR)/compose.yaml
SECRETS     := secrets/$(SECRETS_NAME).sops.yaml

# $(call require,VAR,suffix,'hint' ...): stop with status 2 when VAR is empty, before run-scheduled.sh can record a typo as a failed job.
comma := ,
define require
@[[ -n "$($(1))" ]] || { \
	printf '\033[0;31merror:\033[0m %s\n' '$(1) is required$(2)' >&2; \
	printf '%s\n' $(3) >&2; \
	exit 2; \
}
endef

.PHONY: help
help: ## Show this help
	@printf '\033[1mHomeLab\033[0m — make <target> [STACK=observability]\n\n'
	@grep -hE '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) \
		| awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2}'
	@printf '\n'

# --- Lifecycle ---

# One deploy of a stack at a time, under its lock: scripts/deploy-lock.sh.
.PHONY: up
up: ## Render config and start the stack
	@./scripts/deploy-lock.sh $(STACK) -- $(MAKE) --no-print-directory _up STACK=$(STACK)

# The deploy itself, in order: scripts/up.sh. Not for calling directly: `make up` holds the lock.
.PHONY: _up
_up: render
	@./scripts/up.sh $(STACK)

.PHONY: down
down: ## Stop the stack (volumes are preserved)
	$(COMPOSE) down --remove-orphans

.PHONY: restart
restart: down up ## Restart the stack

# What the hourly timer runs, from the deployment checkout only (ADR-0021): scripts/converge.sh.
.PHONY: converge
converge: ## Fetch main, verify it, fast-forward and deploy (ARGS=--dry-run)
	./scripts/converge.sh --stack $(STACK) $(ARGS)

# Run it once the cause is fixed on main; a second failure freezes again (ADR-0164).
.PHONY: converge-unfreeze
converge-unfreeze: ## Clear a failed deploy's freeze, then converge once (STACK=)
	./scripts/converge.sh --stack $(STACK) --unfreeze $(ARGS)

# Releases what main holds as fetched now; anything merged later waits its own hold (ADR-0207).
.PHONY: converge-release
converge-release: ## Release code held by the 4h hold now, then converge (STACK=)
	./scripts/converge.sh --stack $(STACK) --release $(ARGS)

# For a merge on main that is not yours: the freeze a failed deploy writes (ADR-0207).
.PHONY: converge-freeze
converge-freeze: ## Stop this host applying anything until converge-unfreeze (STACK= REASON=)
	@test -n "$(REASON)" || { echo "make converge-freeze needs REASON='why'" >&2; exit 2; }
	./scripts/converge.sh --stack $(STACK) --freeze "$(REASON)" $(ARGS)

.PHONY: pull
pull: ## Pull the pinned images
	$(COMPOSE) pull

.PHONY: ps
ps: ## Show container status
	$(COMPOSE) ps

.PHONY: logs
logs: ## Tail logs (SERVICE=grafana to narrow)
	$(COMPOSE) logs -f --tail=100 $(SERVICE)

# For a config-only change, after `make render`; `make up` runs it too: scripts/reload-config.sh.
.PHONY: reload
reload: ## Reload Prometheus, Alertmanager and the exporters; restart Alloy, the relay, the socket proxy and Home Assistant
	./scripts/reload-config.sh $(STACK)

.PHONY: nuke
nuke: ## Stop the stack AND delete its volumes (destroys all metrics and logs)
	@printf '\033[0;33mThis deletes every metric and log stored by the stack.\033[0m\n'
	@read -p "Type 'nuke' to continue: " c; [ "$$c" = "nuke" ] || exit 1
	$(COMPOSE) down --volumes --remove-orphans

# --- Secrets ---

.PHONY: secrets-init
secrets-init: ## Generate an age keypair and create the encrypted secrets file
	./scripts/bootstrap.sh $(SECRETS_NAME)

# Never a bare `sops`: an editor's undo file keeps the plaintext. See scripts/secrets-edit.sh.
.PHONY: secrets-edit
secrets-edit: ## Edit the encrypted secrets in $EDITOR
	./scripts/secrets-edit.sh $(SECRETS_NAME)

# Rewrites .sops.yaml and the secrets file; commit both. The PUBLIC half only (ADR-0024): scripts/add-recipient.sh.
.PHONY: secrets-add-recipient
secrets-add-recipient: ## Add a second age recipient and re-key (PUBKEY=age1...)
	$(call require,PUBKEY,,'Generate the keypair where it will LIVE$(comma) then bring back its public half:' '  make secrets-add-recipient PUBKEY=age1...' 'See docs/runbooks/back-up-the-age-key.md')
	./scripts/add-recipient.sh "$(PUBKEY)" $(SECRETS_NAME)

# Rewrites the same two files, and does not reach git history: scripts/remove-recipient.sh.
.PHONY: secrets-remove-recipient
secrets-remove-recipient: ## Remove an age recipient and re-key (PUBKEY=age1...)
	$(call require,PUBKEY,,'  make secrets-remove-recipient PUBKEY=age1...' 'See docs/runbooks/back-up-the-age-key.md')
	./scripts/remove-recipient.sh "$(PUBKEY)" $(SECRETS_NAME)

.PHONY: secrets-show
secrets-show: ## Print the decrypted secrets to stdout (careful)
	sops --decrypt $(SECRETS)

# NAME goes through the environment, never into the shell source, and is checked first (#1456).
.PHONY: secrets-get
secrets-get: export NAME := $(value NAME)
secrets-get: ## Print one decrypted value (NAME=KEY_NAME), not the whole file
	@[[ "$${NAME:-}" =~ ^[A-Z][A-Z0-9_]*$$ ]] || { \
		printf '\033[0;31merror:\033[0m NAME=KEY_NAME is required, in capitals\n' >&2; \
		printf '  make secrets-get STACK=lab NAME=INGEST_TOKEN_ODIN\n' >&2; \
		exit 2; \
	}
	@sops --decrypt --extract "[\"$${NAME}\"]" $(SECRETS); echo

.PHONY: render
render: ## Decrypt secrets and render runtime config
	./scripts/render-config.sh $(STACK)

# --- Validation ---

.PHONY: validate
validate: ## Run the local validation suite (not all of CI: see CLAUDE.md)
	./scripts/validate.sh

.PHONY: lint
lint: ## Lint YAML, Markdown, shell, workflows and EditorConfig
	./scripts/lint.sh

.PHONY: check-docs
check-docs: ## Verify the documents agree with the configs
	$(PYTHON) scripts/check_docs.py

.PHONY: check-wall-css
check-wall-css: ## Verify the wall's stylesheet: sizes in px, at least 20px, text at 4.5:1
	$(PYTHON) scripts/check_wall_css.py

.PHONY: check-services
check-services: ## Verify stacks/sensitive/services.yaml agrees with the stack
	$(PYTHON) scripts/check_services.py

.PHONY: check-credentials
check-credentials: ## Verify controls/credentials.yaml names every secret key and workflow secret
	$(PYTHON) scripts/check_credentials.py

.PHONY: secret-age
secret-age: ## Print when each SOPS key last changed, against its credential's limit
	$(PYTHON) scripts/check_secret_age.py --report

.PHONY: coverage
coverage: ## Measure the Python self-tests' line coverage against scripts/coverage-floors.json
	$(PYTHON) scripts/check_coverage.py

.PHONY: coverage-floor
coverage-floor: ## Rewrite scripts/coverage-floors.json from a fresh measure (raises, or records a file added or removed)
	$(PYTHON) scripts/check_coverage.py --update

.PHONY: mutation
mutation: ## Mutate every Python self-test suite and hold each score to scripts/mutation-floors.json (about an hour)
	$(PYTHON) scripts/check_mutation.py --all

.PHONY: mutation-floor
mutation-floor: ## Mutate every Python suite and raise scripts/mutation-floors.json (never lowers a floor)
	$(PYTHON) scripts/check_mutation.py --all --update

.PHONY: check-vex
check-vex: ## Verify the VEX statements in vex/ (not_affected, one digest, a reason, 180 days)
	$(PYTHON) scripts/check_vex.py

.PHONY: check-private-findings
check-private-findings: ## Verify every private audit finding names its Lemmiwinks issue
	$(PYTHON) scripts/check_private_findings.py

.PHONY: docs
docs: ## Rewrite every GENERATED block in the READMEs, and docs/attack/, from their sources
	$(PYTHON) scripts/gen_docs.py
	$(PYTHON) scripts/attack_layer.py

.PHONY: docs-check
docs-check: ## Fail if a GENERATED block in a README, or docs/attack/, is stale
	$(PYTHON) scripts/gen_docs.py --check
	$(PYTHON) scripts/attack_layer.py --check

.PHONY: changelog-check
changelog-check: ## Fail on a docs/changelog.d/ entry file that would not fold
	$(PYTHON) scripts/fold_changelog.py --check

.PHONY: site
site: ## Build the docs site into _site/, refusing any page that names a host, address or credential (ADR-0221)
	$(PYTHON) scripts/build_site.py --out _site

.PHONY: changelog-fold
changelog-fold: ## Fold docs/changelog.d/ entry files into docs/changelog.md (the weekly workflow does this)
	$(PYTHON) scripts/fold_changelog.py

.PHONY: check-dashboards
check-dashboards: ## Validate dashboard JSON and datasource references
	$(PYTHON) scripts/check_dashboards.py --stack $(STACK)

.PHONY: check-rules
check-rules: ## Validate and unit-test Prometheus rules and config
	promtool check config $(STACK_DIR)/prometheus/prometheus.yaml
	promtool check rules $(STACK_DIR)/prometheus/rules/*.rules.yaml
	promtool test rules $(STACK_DIR)/prometheus/tests/*.test.yaml
	$(PYTHON) scripts/check_rule_tests.py

# One stack, and it needs docker; validate.sh and CI loop every stack: scripts/check_compose_health.py.
.PHONY: check-compose-health
check-compose-health: ## Verify one STACK's health deps are satisfiable, probe its images (needs docker)
	$(PYTHON) scripts/check_compose_health.py --probe $(STACK_DIR)/compose.yaml

# The application, not only its healthcheck binary (#534): scripts/check_hardened_boot.sh.
.PHONY: check-hardened-boot
check-hardened-boot: ## Boot Home Assistant under its hardening and throw it away (needs docker)
	./scripts/check_hardened_boot.sh --stack sensitive --service home-assistant

# Asks a running stack, so never in `make validate` (#205): scripts/check_container_health.py.
.PHONY: check-container-health
check-container-health: ## Ask the RUNNING stack whether its healthchecks pass (deploy-time)
	$(PYTHON) scripts/check_container_health.py $(STACK)

.PHONY: check-loki-rules
check-loki-rules: ## Validate Loki (LogQL) rules and panel queries, and behaviour-test the rules
	./scripts/check_loki_rules.sh --stack $(STACK)
	$(PYTHON) scripts/test_loki_rules.py --stack $(STACK)

.PHONY: verify-image-signatures
verify-image-signatures: ## Verify the Sigstore signer of every pinned image whose publisher signs (needs cosign)
	$(PYTHON) scripts/verify_image_signatures.py

.PHONY: test-zeek-replay
test-zeek-replay: ## Replay a built capture through the pinned Zeek and check ssl.log's ja4 and conn.log
	$(PYTHON) scripts/test_zeek_replay.py

.PHONY: check-syslog-senders
check-syslog-senders: ## Send spoofed and real syslog through a scratch Alloy and Loki; only named senders are stored
	./scripts/check_syslog_senders.sh

.PHONY: check-decoy-redaction
check-decoy-redaction: ## Feed the decoy's secret-carrying events through the pinned Alloy; every secret is blanked
	./scripts/check_decoy_redaction.sh

.PHONY: check-socket-proxy
check-socket-proxy: ## Boot the pinned socket proxy on its config; Alloy's paths answer, archive/export/top are refused
	./scripts/check_socket_proxy.sh

.PHONY: check-gosu-skip
check-gosu-skip: ## Boot each image whose gosu the scan skips as 999:999; gosu must never run
	./scripts/check_gosu_skip.sh

# Needs no root; --print writes to stdout instead: scripts/collect-patch-state.sh.
.PHONY: patch-state
patch-state: ## Collect this host's package patch state into the textfile dir
	./scripts/collect-patch-state.sh

# By hand, once per host; ARGS=--check changes nothing (#351, #360): scripts/install-agent-collectors.sh.
.PHONY: install-agent-collectors
install-agent-collectors: ## Put the textfile collectors on an agent host (needs sudo THERE)
	@test -n "$(AGENT)" || { echo "set AGENT=user@host (e.g. AGENT=atropos@10.0.99.30)"; exit 1; }
	./scripts/install-agent-collectors.sh $(ARGS) $(AGENT)

# Baselines first, for every host (#572); the disks need root, and a skip says why (#351).
.PHONY: smart-state
smart-state: ## Collect SMART health from THIS host's disks (needs root) and render the recorded baselines
	./scripts/render-smart-baselines.sh
	@if ! command -v smartctl >/dev/null 2>&1; then \
		printf '\033[0;33m  SKIP\033[0m local disks: smartctl is not installed — %s\n' 'sudo apt install smartmontools'; \
	elif [ "$$(id -u)" != 0 ]; then \
		printf '\033[0;33m  SKIP\033[0m local disks: smartctl needs root for raw device access, running as %s\n' "$$(id -un)"; \
		printf '       homelab-smart-state.service runs as root; by hand use %s\n' 'sudo ./scripts/collect-smart-state.sh'; \
	else \
		./scripts/collect-smart-state.sh; \
	fi

# No baselines, which would break the join, and no skip: a missing smartctl must page (#572).
.PHONY: smart-state-sensitive
smart-state-sensitive: ## Collect SMART health from trinity's own disks (needs root), without the baselines
	./scripts/collect-smart-state.sh

# Uplinks and DDNS (#604), certificate expiry (#857, #1049), then NUT and the UPS: each script's header.
.PHONY: gateway-state
gateway-state: ## Collect the firewall's view of its uplinks, DDNS record and GUI certificate (#353, #604, #857)
	./scripts/collect-gateway-state.sh --ssh $(FW_USER)@$(FW_HOST) --host morpheus
	./scripts/collect-cert-expiry.sh --ssh $(FW_USER)@$(FW_HOST) --host morpheus \
		--probe pfsense-ui=morpheus=127.0.0.1:443
	./scripts/collect-cert-expiry.sh --host syslog-tls \
		--probe syslog-listener=prometheus=10.0.99.20:6514 \
		--file syslog-client=morpheus=certificates/morpheus.matrix.elysium.pem
	./scripts/collect-nut-state.sh --ssh $(FW_USER)@$(FW_HOST) --host morpheus

# One series per active silence, with its owning issue (#575): scripts/collect_silences.py.
.PHONY: silence-state
silence-state: ## Collect Alertmanager's silences as metrics (#575)
	$(PYTHON) scripts/collect_silences.py

# A container with no published ports still reports healthy (ADR-0105): scripts/collect-port-state.py.
.PHONY: port-state
port-state: ## Collect whether each container holds the ports and networks it was created with (ADR-0105)
	$(PYTHON) scripts/collect-port-state.py

# The filter is explicit because a prune below API 1.42 takes named volumes too (#1683).
.PHONY: prune-images
prune-images: ## Remove Docker images and anonymous volumes no container uses (weekly on the monitoring host)
	@docker system df --format '{{.Type}}: {{.Size}} ({{.Reclaimable}} reclaimable)' | grep -E '^(Images|Local Volumes)'
	docker image prune -a -f
	docker volume prune -f --filter label=com.docker.volume.anonymous
	@docker system df --format '{{.Type}}: {{.Size}} ({{.Reclaimable}} reclaimable)' | grep -E '^(Images|Local Volumes)'

# morpheus is FreeBSD, so patch-state cannot cover it (#378): scripts/collect-pkg-state.sh.
.PHONY: pkg-state
pkg-state: ## Collect package state from morpheus over SSH (FreeBSD, runs as robo)
	./scripts/collect-pkg-state.sh --ssh $(FW_USER)@$(FW_HOST) --host morpheus

# Carries proofs forward and sets none; needs no key (#400, ADR-0120): scripts/key-recipients.sh.
.PHONY: recipient-state
recipient-state: ## Record which age recipients can open the secrets, and when each was proved (#400)
	./scripts/key-recipients.sh --record --stack $(SECRETS_NAME)

# Asks GitHub anonymously; ARGS=--stdout prints instead: scripts/collect-workflow-state.py.
.PHONY: workflow-state
workflow-state: ## Record whether GitHub still runs the scheduled workflows, and the audit token's expiry
	./scripts/collect-workflow-state.py $(ARGS)

# Reads the public certificate only and sets no proof (#496): scripts/ca-key-state.sh.
.PHONY: ca-key-state
ca-key-state: ## Record the estate CA key's fingerprint and when a copy of it was last proved (#496)
	./scripts/ca-key-state.sh --record

# Not root: the key that reaches the firewall is robo's (#351): scripts/collect-smart-state.sh.
.PHONY: smart-state-remote
smart-state-remote: ## Collect SMART health from morpheus over SSH (runs as robo)
	./scripts/collect-smart-state.sh --ssh $(FW_USER)@$(FW_HOST) --host morpheus --device nvme:/dev/nvme0

# Read-only without --fix, and compares bytes (#355): scripts/check_mounted_config.py.
.PHONY: check-mounted-config
check-mounted-config: ## Verify each container runs the config the repo has (deploy-time)
	$(PYTHON) scripts/check_mounted_config.py $(STACK)

# CI runs the static half; --files and --live need this host (#214): scripts/check_alert_channels.py.
.PHONY: check-alert-channels
check-alert-channels: ## Verify Alertmanager can read every receiver URL (deploy-time)
	$(PYTHON) scripts/check_alert_channels.py --files --live $(STACK)

# Needs a Loki holding real logs, so never in CI (#327): scripts/check_loki_coverage.py.
.PHONY: check-loki-coverage
check-loki-coverage: ## Ask the LIVE Loki whether any rule is blind to a host (deploy-time)
	$(PYTHON) scripts/check_loki_coverage.py $(STACK) --window $(WINDOW)

# Reads the live firewall, whose ruleset is never published (ADR-0026): scripts/check_firewall_claims.py.
.PHONY: check-firewall
check-firewall: ## Diff docs/firewall-claims.yaml against the LIVE pfSense ruleset (deploy-time)
	$(PYTHON) scripts/check_firewall_claims.py

# Reads the firewall through the job key's gate (ADR-0181): scripts/check_pf_hygiene.py.
.PHONY: pf-hygiene
pf-hygiene: ## List shadowed firewall rules and rules with no packets since the filter loaded; fails on a shadowed one (LIVE)
	$(PYTHON) scripts/check_pf_hygiene.py

.PHONY: pf-hygiene-state
pf-hygiene-state: ## Write each user rule's packet count and the shadowed rules for PfRuleShadowed and PfRuleUnused (timer)
	$(PYTHON) scripts/check_pf_hygiene.py --write-prom

# Reads the live firewall through the job key's gate (ADR-0157): scripts/check_network_inventory.py.
.PHONY: check-network-inventory
check-network-inventory: ## Diff docs/network.md's hosts against the LIVE firewall's ARP table and DHCP pools (deploy-time)
	$(PYTHON) scripts/check_network_inventory.py

# The jobs never use robo's default key (ADR-0152): scripts/install-jobs-key.sh.
.PHONY: jobs-key
jobs-key: ## Point prometheus's jobs at their own SSH key, made if missing (ARGS=--check proves every login)
	./scripts/install-jobs-key.sh $(ARGS)

# The job key cannot replace its own gate, so this needs an operator's key (ADR-0150): scripts/install-firewall-gate.sh.
.PHONY: firewall-gate
firewall-gate: ## Install the forced command the job key runs on morpheus, from a Hicks workstation (ARGS=--check from prometheus)
	./scripts/install-firewall-gate.sh $(ARGS)

# The gate converge.sh relies on is a GitHub setting (#833): scripts/check-ruleset.sh.
.PHONY: check-ruleset
check-ruleset: ## Diff .github/rulesets/main.json against the LIVE ruleset on main
	./scripts/check-ruleset.sh

.PHONY: apply-ruleset
apply-ruleset: ## Make the ruleset on main match .github/rulesets/main.json (needs gh as admin)
	./scripts/check-ruleset.sh --apply

# A throwaway Grafana, so no secret and no live stack (#100): scripts/check_dashboard_roundtrip.sh.
.PHONY: check-dashboard-roundtrip
check-dashboard-roundtrip: ## Boot the pinned Grafana and verify the dashboards round-trip
	./scripts/check_dashboard_roundtrip.sh

.PHONY: check-image-pins
check-image-pins: ## Verify every docker image comes from compose.yaml
	$(PYTHON) scripts/check_image_pins.py

.PHONY: check-compose-vars
check-compose-vars: ## Verify every guarded SOPS value is rendered into .env
	$(PYTHON) scripts/check_compose_vars.py

# Reads files only, so it is safe for CI: scripts/install-timers.sh.
.PHONY: check-timers
check-timers: ## Verify the schedule and its staleness thresholds agree
	./scripts/install-timers.sh --check

# Every stack, from the one list: scripts/stacks.sh.
.PHONY: pin-digests
pin-digests: ## Re-resolve image digests in every stack's compose.yaml (--write applies)
	@paths="$$(./scripts/stacks.sh --paths)"; for sd in $$paths; do \
		printf '\033[0;34m--\033[0m %s\n' "$$sd"; \
		COMPOSE_FILE="$$sd/compose.yaml" ./scripts/pin-digests.sh --write; \
	done

# Checks every stack before it fails; digests.yml runs this weekly (#944).
.PHONY: check-digests
check-digests: ## Verify pinned digests still match the registry
	@paths="$$(./scripts/stacks.sh --paths)"; failed=""; for sd in $$paths; do \
		printf '\033[0;34m--\033[0m %s\n' "$$sd"; \
		COMPOSE_FILE="$$sd/compose.yaml" ./scripts/pin-digests.sh || failed="$$failed $${sd#stacks/}"; \
	done; \
	if [[ -n "$$failed" ]]; then \
		printf '\n\033[0;31mdigest drift or resolve failure in:\033[0m%s\n' "$$failed"; exit 1; \
	fi

# The summary prints even when a scan failed, and the failure is still the exit status (#935).
.PHONY: scan-images
scan-images: ## Scan every pinned image for fixable HIGH/CRITICAL CVEs (reports in .scan/)
	@rc=0; ./scripts/scan-images.sh --out .scan $(ARGS) || rc=$$?; \
	if [[ -f .scan/images.tsv ]]; then $(PYTHON) scripts/cve_report.py --dir .scan; fi; \
	exit $$rc

# The two scans CI runs, with the pinned gitleaks first (#1407): scripts/gitleaks-history.sh.
.PHONY: scan
scan: ## Scan the working tree and history for secrets
	@if docker info >/dev/null 2>&1; then \
		git_common="$$(git rev-parse --path-format=absolute --git-common-dir)"; \
		gl=(docker run --rm --network none --user "$$(id -u):$$(id -g)" -e HOME=/tmp \
			-v "$$PWD:/repo:ro" -v "$$git_common:$$git_common:ro" -w /repo \
			"$$(./scripts/image-for.sh gitleaks)"); \
	elif command -v gitleaks >/dev/null 2>&1; then \
		printf 'note: no docker daemon; using the local %s, not the pinned image\n' "$$(gitleaks version)"; \
		gl=(gitleaks); \
	else \
		printf 'error: no docker daemon and no gitleaks binary; nothing was scanned\n' >&2; exit 1; \
	fi; \
	"$${gl[@]}" detect --no-git --no-banner --redact -c .gitleaks-worktree.toml; \
	./scripts/gitleaks-history.sh "$${gl[@]}"

# --- Maintenance: may need a host, a secret or a live stack, so never reachable from `make validate` ---

.PHONY: snmp-mibs
snmp-mibs: ## Download the vendor MIBs snmp-generate needs (gitignored)
	./scripts/snmp-mibs.sh $(ARGS)

.PHONY: snmp-generate
snmp-generate: ## Regenerate snmp.yaml from generator.yaml (needs make snmp-mibs)
	STACK=$(STACK) ./scripts/snmp-generate.sh

# Reads the live Prometheus, so never in `make validate` (#292): scripts/check_versions.py.
.PHONY: check-versions
check-versions: ## Check the documented OS versions against what the hosts report
	./scripts/check_versions.py $(ARGS)

# Reads the live Prometheus and changes nothing: scripts/capacity_report.py.
.PHONY: capacity-report
capacity-report: ## Energy (kWh, and cost with ARGS="--rate 0.15"), rack inlet, and when each disk fills
	$(PYTHON) scripts/capacity_report.py $(ARGS)

# Needs the age key and sends packets to real devices: scripts/snmp-verify.sh.
.PHONY: snmp-verify
snmp-verify: ## Check each SNMP device answers to its community (ARGS=--old)
	./scripts/snmp-verify.sh $(ARGS)

# On the hypervisor, as root; it restarts nothing: scripts/qga-resync.py.
.PHONY: qga-resync
qga-resync: ## Resync a guest agent that stopped answering, on Saruman as root (VMID="140 190")
	@test -n "$(VMID)" || { echo 'usage: make qga-resync VMID="<vmid> ..."' >&2; exit 2; }
	./scripts/qga-resync.py $(VMID)

# Read a new column off a device before it goes in generator.yaml: scripts/snmp-walk.sh.
.PHONY: snmp-walk
snmp-walk: ## Walk one OID subtree on one SNMP device, exporter-shaped (ARGS="--device neo <oid>")
	./scripts/snmp-walk.sh $(ARGS)

# Optional since ADR-0120, and recorded when run: scripts/verify-key-backup.sh.
.PHONY: secrets-verify-backup
secrets-verify-backup: ## Check a backup age key decrypts the secrets (KEY=/path/to/keys.txt)
	$(call require,KEY,,'Mount the offline copy$(comma) then:  make secrets-verify-backup KEY=/path/to/keys.txt' 'See docs/runbooks/back-up-the-age-key.md')
	./scripts/run-scheduled.sh --job verify-key-backup$(if $(filter sensitive,$(STACK)),-sensitive) --lock keys \
		-- ./scripts/verify-key-backup.sh "$(KEY)" $(STACK)

# Due every ninety days, or CaKeyBackupUnproven fires (ADR-0043): scripts/verify-ca-key-backup.sh.
.PHONY: certs-verify-backup
certs-verify-backup: ## Check an offline copy of the CA key is this CA's key (KEY=/path/to/ca-key.pem)
	$(call require,KEY,,'Mount the offline copy$(comma) then:  make certs-verify-backup KEY=/path/to/ca-key.pem' 'See docs/runbooks/back-up-the-ca-key.md')
	./scripts/run-scheduled.sh --job verify-ca-key-backup --lock keys \
		-- ./scripts/verify-ca-key-backup.sh "$(KEY)"

# Required before the first deploy; render-config.sh refuses without them (#69): scripts/gen-certs.sh.
.PHONY: certs
certs: ## Create the internal CA / issue a leaf (ARGS="--host x.matrix.elysium --ip 10.0.0.1")
	./scripts/gen-certs.sh $(ARGS)

# Not the estate's CA, and deliberately not beneath it (ADR-0037): scripts/tier-ca.sh.
.PHONY: tier-ca
tier-ca: ## The sensitive tier's own CA — mint it here, install it on trinity (ARGS="--mint" | "--install FILE" | "--list")
	./scripts/tier-ca.sh $(ARGS)

.PHONY: gen-secret
gen-secret: ## Generate a random secret (ARGS=--snmp for one per SNMP device)
	./scripts/gen-secret.sh $(ARGS)

# The password is never an argument: -t only with a terminal, else one line on stdin (docs/runbooks/build-the-sensitive-tier-host.md).
.PHONY: hash-password
hash-password: ## Bcrypt a password for AdGuard's admin or ntfy's users (prompted, never an argument)
	@tty=""; [ -t 0 ] && tty="-t"; \
	img="$$(COMPOSE_FILE=stacks/sensitive/compose.yaml ./scripts/image-for.sh caddy)"; \
	docker run --network none --rm -i $$tty "$$img" caddy hash-password

# Needs the Grafana password; review every image before committing (docs/images/README.md).
.PHONY: screenshots
screenshots: ## Render the dashboards to docs/images/ (stack must be up)
	./scripts/capture-screenshots.sh $(STACK)

# ARGS=--check writes nothing and is what the drift timer runs (#100): scripts/export-dashboards.sh.
.PHONY: dashboards-export
dashboards-export: ## Pull the dashboards out of the running Grafana into git (ARGS=--check)
	./scripts/export-dashboards.sh $(ARGS) $(STACK)

# The copy to oracle and retention are part of the run: scripts/backup-firewall.sh.
.PHONY: backup-firewall
backup-firewall: ## Pull morpheus's pfSense config, encrypt it to ./backups/, copy it to oracle
	./scripts/backup-firewall.sh $(ARGS)

# The same script; its knobs are SW_*, never FW_*: scripts/backup-firewall.sh.
.PHONY: backup-switch
backup-switch: ## Pull neo's RouterOS /export, encrypt it to ./backups/switch/, copy it to oracle
	BACKUP_DEVICE=switch ./scripts/backup-firewall.sh $(ARGS)

# The volumes come from compose.yaml (#64), and the copy to oracle is part of the run (#535): scripts/backup-volumes.sh.
.PHONY: backup
backup: ## Quiesce the stack, archive its volumes to ./backups/, verify, copy to oracle
	STACK=$(STACK) ./scripts/backup-volumes.sh $(ARGS)

# Pulled, because smaug may initiate nothing upward (ADR-0045, ADR-0050): scripts/backup-nas.sh.
.PHONY: backup-nas
backup-nas: ## Pull the media tier's state off smaug from its newest ZFS snapshot, encrypt and verify
	./scripts/backup-nas.sh $(ARGS)

# A dump, pulled because oracle holds no age identity (ADR-0065): scripts/backup-wiki.sh.
.PHONY: backup-wiki
backup-wiki: ## Pull a pg_dump of the wiki's database off oracle, encrypt and verify
	./scripts/backup-wiki.sh $(ARGS)

# A bind mount, so no volume set holds it (ADR-0064, ADR-0122): scripts/backup-library.sh.
.PHONY: backup-library
backup-library: ## On trinity: archive Immich's library off its USB disk, encrypt, verify, copy to oracle
	./scripts/backup-library.sh $(ARGS)

# Every half runs even when one fails (#484); STACK=sensitive is trinity's half (#856).
.PHONY: verify-backups
verify-backups: ## Re-verify every retained set of every kind: volume, NAS and wiki sets; on trinity (STACK=sensitive) volume and library sets
	@rc=0; \
	STACK=$(STACK) ./scripts/backup-volumes.sh --verify-only --all || rc=1; \
	if [ "$(STACK)" = sensitive ]; then \
		./scripts/backup-library.sh --verify-only --all || rc=1; \
	else \
		./scripts/backup-nas.sh --verify-only --all || rc=1; \
		if [ -d backups/wiki ]; then ./scripts/backup-wiki.sh --verify-only --all || rc=1; fi; \
	fi; \
	exit $$rc

# Due every ninety days, by hand (ADR-0048); a run with ARGS is not the copy of record: scripts/backup-offsite.sh.
.PHONY: backup-offsite
backup-offsite: ## Copy the newest set of each kind to the offline medium and prove it (DEST=/path/to/the/medium)
	$(call require,DEST,,'Mount the medium$(comma) then:  make backup-offsite DEST=/path/to/the/medium' 'See docs/runbooks/copy-the-backups-offsite.md')
	@if [[ -n "$(ARGS)" ]]; then \
		STACK=$(STACK) ./scripts/backup-offsite.sh "$(DEST)" $(ARGS); \
	else \
		STACK=$(STACK) ./scripts/run-scheduled.sh --job offsite-copy --lock backups \
			-- ./scripts/backup-offsite.sh "$(DEST)"; \
	fi

# By hand, monthly (ADR-0176, ADR-0206); a run with ARGS records nothing: scripts/restore-drill.sh.
.PHONY: restore-drill
restore-drill: ## Restore the newest volume set into scratch volumes with the operator's key, check it, remove them (KEY=<age key file>, ARGS="--set <stamp>")
	$(call require,KEY,: the age key that opens the sets,'See docs/runbooks/restore-the-stack.md$(comma) The monthly restore drill')
	@if [[ -n "$(ARGS)" ]]; then \
		SOPS_AGE_KEY_FILE="$(KEY)" STACK=$(STACK) ./scripts/restore-drill.sh $(ARGS); \
	else \
		SOPS_AGE_KEY_FILE="$(KEY)" STACK=$(STACK) ./scripts/run-scheduled.sh --job restore-drill --lock backups --lock-wait 1800 \
			-- ./scripts/restore-drill.sh; \
	fi

# Records a drill a person has done (ADR-0156): scripts/phoenix-drill.sh.
.PHONY: phoenix-drill-record
phoenix-drill-record: ## Record the quarterly Phoenix drill once its As-run row is on main (ARGS="--within DAYS")
	./scripts/run-scheduled.sh --job phoenix-drill -- ./scripts/phoenix-drill.sh recorded $(ARGS)

# A separate script from `backup` on purpose: scripts/restore-volumes.sh.
.PHONY: restore
restore: ## Restore the stack's volumes from a backup set (ARGS="--from <stamp>")
	STACK=$(STACK) ./scripts/restore-volumes.sh $(ARGS)

# From the deployment checkout only; PROFILE=sensitive on trinity: scripts/install-timers.sh.
.PHONY: install-timers
install-timers: ## Install and enable the systemd timers on this host (needs sudo)
	sudo ./scripts/install-timers.sh --install $(if $(PROFILE),--profile $(PROFILE))

# From any checkout; it does not restart docker (ADR-0105, ADR-0153): scripts/install-host-units.sh.
.PHONY: install-host-units
install-host-units: ## Install the host units: docker waits for 10.0.99.20, drops INVALID in DOCKER-USER, no container may swap, and the host firewall's files, not started (PROFILE=sensitive on trinity, PROFILE=wiki on oracle; needs sudo)
	sudo ./scripts/install-host-units.sh --install $(if $(PROFILE),--profile $(PROFILE))

# From any checkout: it ships that checkout's config and image pin: scripts/deploy-agent.sh.
.PHONY: deploy-agent
deploy-agent: ## Deploy or redeploy the Alloy agent on a host (ARGS="[--runtime native] user@host")
	./scripts/deploy-agent.sh $(ARGS)

.PHONY: purge-history-dry-run
purge-history-dry-run: ## Preview the git-history secret purge (safe)
	./scripts/purge-history.sh --dry-run
