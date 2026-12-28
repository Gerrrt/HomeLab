#!/usr/bin/env bash
#
# The part of CI that runs locally. It is not all of CI: CI also boots the
# hardened services, runs the close-keyword check and the
# re-fetch of the vendored JA4, Sysmon and Atomic content, and runs lint with
# --require-all, where a local run counts an unavailable tool as a skip.
#
# Image versions come from compose.yaml via scripts/image-for.sh, so the
# containers used here are the ones actually deployed. A locally installed
# binary is preferred when present for speed — if yours is a different version
# from the pin, CI is the authority.
#
# Usage: scripts/validate.sh

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${REPO_ROOT}" || exit 1

# Every stack, from the one place that defines what a stack is. This was
# `STACK="stacks/observability"`, which is why `stacks/lab` landed as a stack
# CI had never seen — its compose was not `config`-checked, its rules were not
# promtool-tested, its images were pinned by nothing (#263).
#
# A failure here is fatal rather than an empty loop: stacks.sh exits non-zero
# on a directory under stacks/ with no compose.yaml, and silently validating
# zero stacks is the precise defect this is fixing.
# Command substitution and not `mapfile < <(...)`: a process substitution's
# exit status is not mapfile's, so `if ! mapfile ...` succeeds even when
# stacks.sh has just refused — which would turn "a stack nothing checks" into
# "no stacks checked at all", reported as a pass.
if ! STACK_LIST="$(./scripts/stacks.sh)"; then
  printf '\033[0;31merror:\033[0m could not list the stacks — see above\n' >&2
  exit 1
fi
mapfile -t STACKS <<< "${STACK_LIST}"
# Resolved from compose.yaml so Dependabot's bumps reach the checks. Hardcoding
# these meant CI validated Prometheus v3.1.0 configs while the stack ran v3.13.2.
PROM_IMAGE="$(./scripts/image-for.sh prometheus)"
AM_IMAGE="$(./scripts/image-for.sh alertmanager)"
ALLOY_IMAGE="$(./scripts/image-for.sh alloy)"
GITLEAKS_IMAGE="$(./scripts/image-for.sh gitleaks)"

FAILED=0
SKIPPED=0
pass() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
fail() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; FAILED=1; }
# Skips are counted, and the count is printed in the summary. A run that ends
# `all checks passed` while five checks never executed is making a claim it has
# not earned — the same shape of lie as a UPS reporting a battery it does not
# have, which this repository has been bitten by. See the summary at the bottom.
skip() { printf '\033[0;33m  SKIP\033[0m %s\n' "$*"; SKIPPED=$((SKIPPED + 1)); }
head_() { printf '\n\033[1m%s\033[0m\n' "$*"; }

have() { command -v "$1" >/dev/null 2>&1; }
have_docker() { have docker && docker info >/dev/null 2>&1; }

# Whether ANY stack is up on this machine. Used to decide whether this is a
# deployment host, which was previously "is the observability stack running".
# The lab stack runs on its own guest, and a host running only that one is
# still a deployment host with timers to install.
# The checkout the committed units point at.
#
# Every ExecStart in systemd/*.service is an absolute path into the deployment
# checkout, and install-timers.sh asserts they all agree with its DEPLOY_ROOT —
# so the path baked into the units IS the definition of "the host these timers
# belong to", and it can be read rather than restated as a third literal.
#
# This gate was missing, and the check below therefore fired on `alexander` the
# first time the lab stack came up: stack_running() asks whether ANY stack runs
# here, which #263 widened it to do, and the timers are the ESTATE's — converge
# runs `make up` (STACK=observability), snmp-verify polls devices the lab does
# not have, backup-firewall ships to a host 30 -> 99 cannot reach. So a
# perfectly healthy lab guest was told to run `make install-timers`, which
# install-timers.sh then refuses because the units name a checkout that is not
# there. A failure whose advice is refused by the next command is a dead end,
# and it was pointing at work that should never happen on that host.
unit_deploy_root() {
  sed -n 's|^ExecStart=\(.*\)/scripts/run-scheduled\.sh .*|\1|p' \
    "${REPO_ROOT}"/systemd/*.service | head -1
}

stack_running() {
  local stack
  for stack in "${STACKS[@]}"; do
    # Not `docker compose ps -q | grep -q`: grep -q exits at the first match,
    # compose takes SIGPIPE, and pipefail turns a found pattern into exit 141.
    if grep -q . <<<"$(docker compose -f "stacks/${stack}/compose.yaml" ps --status running -q 2>/dev/null)"; then
      return 0
    fi
  done
  return 1
}

# One trap for every temporary file this script owns. A second `trap ... EXIT`
# replaces the first rather than adding to it, so they are registered together
# here instead of next to the code that creates them.
TMP_ENV=""
SELFTEST_SKIPS=""
LINT_SKIPS=""
LOKI_SKIPS=""
TIMER_SKIPS=""
ROUNDTRIP_SKIPS=""
DASH_EXPRS=""
PROBE_SKIPS=""
SYSLOG_SKIPS=""
DECOY_SKIPS=""
PROXY_SKIPS=""
GOSU_SKIPS=""
CADDY_SKIPS=""
GLANCE_SKIPS=""
WALL_SKIPS=""
DETECTION_SKIPS=""
cleanup() {
  [[ -n "${TMP_ENV}" ]] && rm -f "${TMP_ENV}"
  [[ -n "${SELFTEST_SKIPS}" ]] && rm -f "${SELFTEST_SKIPS}"
  [[ -n "${LINT_SKIPS}" ]] && rm -f "${LINT_SKIPS}"
  [[ -n "${LOKI_SKIPS}" ]] && rm -f "${LOKI_SKIPS}"
  [[ -n "${TIMER_SKIPS}" ]] && rm -f "${TIMER_SKIPS}"
  [[ -n "${ROUNDTRIP_SKIPS}" ]] && rm -f "${ROUNDTRIP_SKIPS}"
  [[ -n "${DASH_EXPRS}" ]] && rm -f "${DASH_EXPRS}"
  [[ -n "${PROBE_SKIPS}" ]] && rm -f "${PROBE_SKIPS}"
  [[ -n "${SYSLOG_SKIPS}" ]] && rm -f "${SYSLOG_SKIPS}"
  [[ -n "${DECOY_SKIPS}" ]] && rm -f "${DECOY_SKIPS}"
  [[ -n "${PROXY_SKIPS}" ]] && rm -f "${PROXY_SKIPS}"
  [[ -n "${GOSU_SKIPS}" ]] && rm -f "${GOSU_SKIPS}"
  [[ -n "${CADDY_SKIPS}" ]] && rm -f "${CADDY_SKIPS}"
  [[ -n "${GLANCE_SKIPS}" ]] && rm -f "${GLANCE_SKIPS}"
  [[ -n "${WALL_SKIPS}" ]] && rm -f "${WALL_SKIPS}"
  [[ -n "${DETECTION_SKIPS}" ]] && rm -f "${DETECTION_SKIPS}"
  return 0
}
trap cleanup EXIT

# ---------------------------------------------------------------------------
head_ "Compose"
# ---------------------------------------------------------------------------
if have docker; then
  # A .env is required for the ${VAR:?} guards; seeded by the same script CI
  # uses, so a variable added there cannot pass locally and fail in CI. Written
  # to a temp file rather than ${sd}/.env so a local run never leaves an .env
  # sitting next to a real one.
  #
  # Seeded PER STACK, because the guard list is derived from that stack's own
  # compose.yaml. Seeding every stack from the estate's guards would prove
  # nothing about the file being validated.
  TMP_ENV="$(mktemp)"
  for stack in "${STACKS[@]}"; do
    sd="stacks/${stack}"
    if ! ./scripts/seed-validation-env.sh "${TMP_ENV}" "${stack}"; then
      fail "${stack}: seed a validation-only .env"
    elif docker compose --env-file "${TMP_ENV}" -f "${sd}/compose.yaml" config -q 2>/dev/null; then
      pass "${stack}: docker compose config"
    else
      docker compose --env-file "${TMP_ENV}" -f "${sd}/compose.yaml" config -q
      fail "${stack}: docker compose config"
    fi
  done
else
  skip "docker not installed"
fi

# ---------------------------------------------------------------------------
head_ "Prometheus"
# ---------------------------------------------------------------------------
# The docker fallbacks below (promtool, amtool, alloy, gitleaks) run with
# --network none, as lint.sh's linters do: each one reads files from the mount
# and needs nothing else, and on a fork PR those files are the author's. For
# the same reason the mount is read-only and alloy and gitleaks, whose images
# run as root, run as the caller: a tool those files subvert must not be able
# to rewrite scripts/ that this script then runs on the host, such as
# gitleaks-history.sh straight after the working-tree scan.
# scripts/check_image_pins.py enforces the --network half of this: a docker
# run that does not state its --network fails it (#1178). The read-only mount
# and --user are not checked mechanically, so they stay a review point.
if have promtool; then
  PROMTOOL=(promtool)
elif have_docker; then
  PROMTOOL=(docker run --rm --network none --entrypoint promtool -v "${REPO_ROOT}:/repo:ro" -w /repo "${PROM_IMAGE}")
else
  PROMTOOL=()
fi

if ((${#PROMTOOL[@]})); then
  for stack in "${STACKS[@]}"; do
    sd="stacks/${stack}"
    # A stack need not run Prometheus at all. Absence is reported and moved
    # past rather than skipped: a skip means "could not check", and this ran
    # and found nothing to check. Inflating SKIPPED with by-design absences is
    # how the count stops being read (#68).
    if [[ ! -f "${sd}/prometheus/prometheus.yaml" ]]; then
      pass "${stack}: no prometheus.yaml — nothing to check"
      continue
    fi

    # Not `promtool | grep -q`: grep -q exits at the first match, promtool
    # takes SIGPIPE, and pipefail turns a found pattern into exit 141. Its own
    # status still counts: it prints SUCCESS for the config, then fails on a rule file.
    if prom_out="$("${PROMTOOL[@]}" check config "${sd}/prometheus/prometheus.yaml" 2>&1)" \
       && grep -qE '^\s*SUCCESS' <<<"${prom_out}"; then
      pass "${stack}: promtool check config"
    else
      "${PROMTOOL[@]}" check config "${sd}/prometheus/prometheus.yaml"
      fail "${stack}: promtool check config"
    fi

    # nullglob so an absent rules/ or tests/ directory does not hand promtool
    # the literal glob, which it reports as a missing file — a failure that
    # reads as a broken rule rather than as a stack that has none.
    shopt -s nullglob
    rule_files=("${sd}"/prometheus/rules/*.rules.yaml)
    test_files=("${sd}"/prometheus/tests/*.test.yaml)
    shopt -u nullglob

    if ((${#rule_files[@]} == 0)); then
      pass "${stack}: no alert rules — nothing to check"
    elif "${PROMTOOL[@]}" check rules "${rule_files[@]}" >/dev/null 2>&1; then
      pass "${stack}: promtool check rules (${#rule_files[@]} file(s))"
    else
      "${PROMTOOL[@]}" check rules "${rule_files[@]}"
      fail "${stack}: promtool check rules"
    fi

    # `check rules` only parses PromQL; it cannot tell whether an expression can
    # ever be true. ContainerHighMemory passed it for months while being
    # unfireable (#63). The unit tests are what actually assert the rules fire.
    #
    # Rules with no tests is a FAIL and not a pass-with-a-note, and that is the
    # one place this loop is stricter than the old single-stack version. A new
    # stack arriving with rules and no tests is #63 waiting to happen, and the
    # moment to say so is when the rules land.
    if ((${#rule_files[@]} == 0)); then
      :
    elif ((${#test_files[@]} == 0)); then
      fail "${stack}: ${#rule_files[@]} rule file(s) and no promtool tests — a rule that cannot fire passes 'check rules' (#63)"
    elif "${PROMTOOL[@]}" test rules "${test_files[@]}" >/dev/null 2>&1; then
      pass "${stack}: promtool test rules (${#test_files[@]} file(s))"
    else
      "${PROMTOOL[@]}" test rules "${test_files[@]}"
      fail "${stack}: promtool test rules"
    fi
  done
else
  skip "no promtool and no docker daemon"
fi

# Every alert rule named by some test, per rule rather than per stack (#843).
# Pure Python over the files, so it runs whether or not promtool does.
if python3 scripts/check_rule_tests.py >/dev/null 2>&1; then
  pass "every alert rule is selected by a promtool test"
else
  python3 scripts/check_rule_tests.py
  fail "an alert rule has no promtool test (scripts/check_rule_tests.py)"
fi

# The controls catalogue against the jobs, workflows and required checks it
# names, and docs/controls.md against the catalogue (ADR-0154).
if python3 scripts/check_controls.py >/dev/null 2>&1; then
  pass "every control names evidence that exists, and every job backs a control"
else
  python3 scripts/check_controls.py
  fail "the controls catalogue disagrees with the repository (scripts/check_controls.py)"
fi

# The household SLOs against their probes and backup jobs, and docs/slos.md
# against slo/slos.yaml (ADR-0162).
if python3 scripts/check_slos.py >/dev/null 2>&1; then
  pass "every household probe has an SLO, and every SLO a probe and a backup"
else
  python3 scripts/check_slos.py
  fail "the household SLOs disagree with the repository (scripts/check_slos.py)"
fi

# The sensitive tier's readiness ledger against compose.yaml, the backup
# script's DISPOSABLE table and the catalogue's control ids.
if python3 scripts/check_services.py >/dev/null 2>&1; then
  pass "every sensitive service has a ledger row that agrees with the stack"
else
  python3 scripts/check_services.py
  fail "stacks/sensitive/services.yaml disagrees with the stack (scripts/check_services.py)"
fi

# Every secrets template key and workflow secret has one row in the credential
# inventory (ADR-0172). An overdue review only warns.
if cred_out=$(python3 scripts/check_credentials.py 2>&1); then
  pass "every credential is in the inventory, with its policy"
  grep '^warning: ' <<<"$cred_out" || true
else
  printf '%s\n' "$cred_out"
  fail "controls/credentials.yaml disagrees with the repository (scripts/check_credentials.py)"
fi

# The inventory's max_age_days, and any SOPS key already past one (ADR-0173).
# A key past its limit only warns: the alert is what chases it.
if age_out=$(python3 scripts/check_secret_age.py 2>&1); then
  pass "every secret age limit is well formed"
  grep '^warning: ' <<<"$age_out" || true
else
  printf '%s\n' "$age_out"
  fail "a max_age_days in controls/credentials.yaml is wrong (scripts/check_secret_age.py)"
fi

# The VEX statements in vex/ (ADR-0186). An expired or stale one only warns:
# the scan stops applying it.
if vex_out=$(python3 scripts/check_vex.py 2>&1); then
  pass "every VEX statement is well formed"
  grep '^warning: ' <<<"$vex_out" || true
else
  printf '%s\n' "$vex_out"
  fail "a VEX statement in vex/ is malformed (scripts/check_vex.py)"
fi

# Every private row of the audit ledger names its Lemmiwinks issue and shows
# nothing more than the placeholder summary (ADR-0165). Lemmiwinks#pending
# only warns.
if private_out=$(python3 scripts/check_private_findings.py 2>&1); then
  pass "every private audit finding has a tracked home in Lemmiwinks"
  # A pending row passes but still needs the operator: keep its reminder.
  grep '^warning: ' <<<"$private_out" || true
else
  printf '%s\n' "$private_out"
  fail "a private row in docs/audit/FINDINGS.md has no Lemmiwinks issue (scripts/check_private_findings.py)"
fi

# The office wall's stylesheet: every size at least 20px, every text colour
# at least 4.5:1 on each surface it can sit on (ADR-0119).
if python3 scripts/check_wall_css.py >/dev/null 2>&1; then
  pass "the wall's sizes and text contrast hold"
else
  python3 scripts/check_wall_css.py
  fail "stacks/sensitive/wall/wall.css is too small or too dim somewhere (scripts/check_wall_css.py)"
fi

# The login probe's runner fixtures (ADR-0163). Needs node, which CI has; a
# host without it records a skip.
if command -v node >/dev/null 2>&1; then
  if node stacks/observability/probe/runner.mjs --self-test >/dev/null 2>&1; then
    pass "the probe runner's textfile and credential rule"
  else
    node stacks/observability/probe/runner.mjs --self-test
    fail "the probe runner's fixtures failed, listed above"
  fi
else
  skip "no node: the probe runner's fixtures not run"
fi
# And its trust: a leaf from the mounted tier CA accepted, another refused.
PROBE_SKIPS="$(mktemp)"
if ! ./scripts/test_probe_trust.sh --skips-file "${PROBE_SKIPS}"; then
  FAILED=1
fi
SKIPPED=$((SKIPPED + $(wc -l < "${PROBE_SKIPS}")))

# ---------------------------------------------------------------------------
head_ "Alertmanager"
# ---------------------------------------------------------------------------
if have amtool; then
  AMTOOL=(amtool)
elif have_docker; then
  AMTOOL=(docker run --rm --network none --entrypoint amtool \
          -v "${REPO_ROOT}:/repo:ro" -w /repo "${AM_IMAGE}")
else
  AMTOOL=()
fi

# The receiver URL comes from url_file, which Alertmanager reads at notify time
# rather than at load time — so this validates without any secret present.
# Which stacks have an Alertmanager at all. `stacks/lab` has none by decision
# (ADR-0020), so there is no config to parse and no routing tree to assert
# against — the ROUTES table below describes the estate's tree specifically.
am_stacks=()
for stack in "${STACKS[@]}"; do
  [[ -f "stacks/${stack}/alertmanager/alertmanager.yaml" ]] && am_stacks+=("${stack}")
done

if ((${#am_stacks[@]} == 0)); then
  pass "no stack runs an Alertmanager — nothing to check"
elif ((${#AMTOOL[@]})); then
 for stack in "${am_stacks[@]}"; do
  STACK="stacks/${stack}"
  if "${AMTOOL[@]}" check-config "${STACK}/alertmanager/alertmanager.yaml" >/dev/null 2>&1; then
    pass "${stack}: amtool check-config"
  else
    "${AMTOOL[@]}" check-config "${STACK}/alertmanager/alertmanager.yaml"
    fail "${stack}: amtool check-config"
  fi

  # check-config proves the tree parses and that every route names a receiver
  # that exists. It says nothing about WHICH receiver an alert reaches, and the
  # routing tree is first-match-wins with no `continue` anywhere — so moving a
  # category route below the bare `severity` routes stops it matching while
  # check-config still passes. That is the #66 failure shape exactly: a config
  # that loads, validates, and delivers to the wrong place.
  #
  # Each line below is one row of the table in alertmanager.yaml.
  # --verify.receivers exits non-zero when the resolved receiver differs.
  #
  # The Watchdog row expects TWO receivers because its first route sets
  # `continue: true` — the one place in the tree that does. That row is also
  # what catches a `severity` slip on the watchdog rule: with `info` it would
  # resolve to "null" and the dead man's switch would be silently disarmed.
  #
  # The `correctness` row is AlertmanagerNotificationsFailing, and the
  # `availability` row is EndpointUnreachable — which covers the probe of the
  # in-house ntfy. Since #136 both must reach `urgent`, the one receiver with
  # an ntfy.sh copy, or a dead in-house ntfy is reported only to itself.
  routes_ok=1
  while read -r expected labels; do
    [[ -n "${expected}" ]] || continue
    # shellcheck disable=SC2086  # labels is a deliberate word-split list
    if ! "${AMTOOL[@]}" config routes test \
         --config.file="${STACK}/alertmanager/alertmanager.yaml" \
         --verify.receivers="${expected}" ${labels} >/dev/null 2>&1; then
      printf 'expected %s for %s, got: ' "${expected}" "${labels}" >&2
      "${AMTOOL[@]}" config routes test \
        --config.file="${STACK}/alertmanager/alertmanager.yaml" ${labels} >&2
      routes_ok=0
    fi
  done <<'ROUTES'
heartbeat,default alertname=Watchdog severity=none category=monitoring
null      alertname=LokiRulerWatchdog severity=none category=monitoring
urgent    severity=critical category=power
security  severity=critical category=security
security  severity=warning category=security
urgent    severity=critical category=availability
urgent    severity=critical category=correctness
default   severity=warning category=capacity
default   severity=warning category=hardware
default   severity=warning category=monitoring
default   alertname=EeroUnreachable severity=warning category=availability
null      severity=info category=correctness
ROUTES

  if ((routes_ok)); then
    pass "${stack}: amtool config routes test (12 assertions)"
  else
    fail "${stack}: amtool config routes test"
  fi
 done
else
  skip "no amtool and no docker daemon"
fi

# ---------------------------------------------------------------------------
head_ "Alloy"
# ---------------------------------------------------------------------------
if have alloy; then
  ALLOY=(alloy)
elif have_docker; then
  ALLOY=(docker run --rm --network none --user "$(id -u):$(id -g)" -e HOME=/tmp \
         -v "${REPO_ROOT}:/repo:ro" -w /repo --entrypoint alloy "${ALLOY_IMAGE}")
else
  ALLOY=()
fi

# `fmt --test` fails on a syntax error and on non-canonical formatting. It does
# not check component configuration — Alloy has no `validate` subcommand.
#
# Every file in the directory, because that is what the agent loads: the
# monitoring host mounts all of them, and deploy-agent.sh ships a subset. One
# unformatted file used to be impossible to have; now it is one `fmt -w` away
# from being missed, and this is the check that misses nothing.
# Every *.alloy in the repository, found rather than assumed to live under one
# stack. `stacks/lab` has no alloy/ directory — it mounts config.alloy and
# docker.alloy straight out of stacks/observability/alloy/ (ADR-0007's "reused
# unchanged"), so those files are checked once here and are the same bytes both
# stacks run. A stack that grows its own agent config is picked up with no
# change to this block. By name, not by an alloy/ directory: the ingest
# relay's config is in stacks/observability/ingest-relay/, kept out of alloy/
# because the host agent loads that whole directory (ADR-0149).
shopt -s nullglob globstar
alloy_files=(stacks/**/*.alloy)
shopt -u nullglob globstar

if ((${#alloy_files[@]} == 0)); then
  fail "no *.alloy anywhere under stacks/ — the agent config has gone missing"
elif ((${#ALLOY[@]})); then
  for alloy_file in "${alloy_files[@]}"; do
    if "${ALLOY[@]}" fmt --test "${alloy_file}" >/dev/null 2>&1; then
      pass "alloy fmt --test ${alloy_file#stacks/}"
    else
      "${ALLOY[@]}" fmt --test "${alloy_file}"
      fail "alloy fmt --test ${alloy_file#stacks/}"
    fi
  done
else
  skip "no alloy binary and no docker daemon"
fi

# ---------------------------------------------------------------------------
head_ "Compose health dependencies"
# ---------------------------------------------------------------------------
# The static half needs python3 and nothing else, which is why this block is not
# docker-gated as a whole. --probe is the half that needs a daemon: it execs each
# healthcheck's binary inside that service's pinned image, which is the only way
# to know an image has not moved to a distroless base under a Dependabot bump
# (#79). Without it the static half still runs — it just proves less, and the
# SKIP below is what says so. CI always passes --probe and may not skip it.
# The retry this pull pass depends on has fixtures of its own (#602). They ran
# here, ahead of the pass, until scripts/self-tests.sh started discovering every
# suite in the repository — check_compose_health.py's dispatch is one of the
# shapes it matches, so it is run there with every other suite and the count comes
# from the suite rather than from a number typed here. The "Fixture suites"
# section below is where it reports now.
if have python3; then
  HEALTH=(python3 scripts/check_compose_health.py)
  if have_docker; then
    HEALTH+=(--probe)
  else
    skip "no docker daemon — healthcheck binaries not probed inside their images"
  fi
  for stack in "${STACKS[@]}"; do
    if "${HEALTH[@]}" "stacks/${stack}/compose.yaml"; then
      pass "${stack}: compose health dependencies"
    else
      fail "${stack}: compose health dependencies"
    fi
  done

  # The half no single file can answer: a SERVICES entry, or an
  # ABSENT_BINARIES claim, naming a service that exists in NO stack. Both
  # checks had to stop treating "absent from this compose file" as a defect
  # once a second stack existed, and this is where that catch went.
  if python3 scripts/check_compose_health.py --cross-stack; then
    pass "reloaded and claimed services all exist in some stack"
  else
    fail "reloaded and claimed services all exist in some stack"
  fi
else
  skip "python3 not installed"
fi

# ---------------------------------------------------------------------------
head_ "Image pins"
# ---------------------------------------------------------------------------
# Every docker run/pull/create in this repository must take its image from
# compose.yaml via scripts/image-for.sh. `make backup` ran a bare `alpine` past
# all three of CI's pattern-based image checks (#65), because the defect was a
# pin that was absent rather than wrong. Kept in step with ci.yml — this pair
# has drifted before (#68).
if have python3; then
  if python3 scripts/check_image_pins.py; then
    pass "every docker image comes from compose.yaml"
  else
    fail "a docker image does not come from compose.yaml"
  fi
else
  skip "python3 not installed"
fi

# ---------------------------------------------------------------------------
head_ "Loki rules and dashboard LogQL"
# ---------------------------------------------------------------------------
# The skips file is why this is not a bare call: check_loki_rules.sh prints its
# own SKIP and exits 0 when there is no docker (it no longer falls back to an
# unpinned loki binary), which read as a pass here and left SKIPPED untouched —
# so this script could sign off with an unqualified "all checks passed" over
# rules it never validated (#68).
LOKI_SKIPS="$(mktemp)"
for stack in "${STACKS[@]}"; do
  if ./scripts/check_loki_rules.sh --stack "${stack}" --skips-file "${LOKI_SKIPS}"; then
    :
  else
    FAILED=1
  fi
  # Parsing is not matching: a regex no device line satisfies passes the check
  # above. The behaviour tests push fixture lines and assert what fires (#843).
  # Same skips contract — no loki and no docker is a recorded skip, not a pass.
  if python3 scripts/test_loki_rules.py --stack "${stack}" --skips-file "${LOKI_SKIPS}"; then
    :
  else
    FAILED=1
  fi
done
# The same question for Zeek: a capture replayed through the pinned image with
# the production site policy, and ssl.log's ja4 checked against a JA4 computed
# independently (ADR-0155). Same skips contract.
if ! python3 scripts/test_zeek_replay.py --skips-file "${LOKI_SKIPS}"; then
  FAILED=1
fi
# The signer of every pinned image whose publisher signs (ADR-0161). Needs
# cosign and the network; without cosign it is a recorded skip.
if ! python3 scripts/verify_image_signatures.py --check; then
  FAILED=1
elif ! python3 scripts/verify_image_signatures.py --skips-file "${LOKI_SKIPS}"; then
  FAILED=1
fi
SKIPPED=$((SKIPPED + $(wc -l < "${LOKI_SKIPS}")))

# ---------------------------------------------------------------------------
head_ "Syslog senders"
# ---------------------------------------------------------------------------
# A spoofed line from an unlisted address must not reach Loki, and a message
# must not choose its own `host` (#844). Same skips contract as the Loki checks
# above: no docker is a recorded skip, never a pass.
SYSLOG_SKIPS="$(mktemp)"
if ! ./scripts/check_syslog_senders.sh --skips-file "${SYSLOG_SKIPS}"; then
  FAILED=1
fi
SKIPPED=$((SKIPPED + $(wc -l < "${SYSLOG_SKIPS}")))
rm -f "${SYSLOG_SKIPS}"

# ---------------------------------------------------------------------------
head_ "Decoy redaction"
# ---------------------------------------------------------------------------
# What a visitor types into the decoy must not reach Loki: each field that
# carries a secret (MSSQL's Password and VNC's response among them) is fed
# through docker.alloy's opencanary block on the pinned Alloy (ADR-0187).
# Same skips contract.
DECOY_SKIPS="$(mktemp)"
if ! ./scripts/check_decoy_redaction.sh --skips-file "${DECOY_SKIPS}"; then
  FAILED=1
fi
SKIPPED=$((SKIPPED + $(wc -l < "${DECOY_SKIPS}")))
rm -f "${DECOY_SKIPS}"
# The decoy image is built, not pulled (ADR-0187): it must build from its
# hash-pinned requirements, and pip must find what it installed consistent.
# CI's "The decoy image builds and its packages agree" runs the same two
# commands (F1008).
if have_docker; then
  # Through compose, so the image is compose.yaml's (check_image_pins.py); a
  # seeded env file, as above, so a checkout without a .env still interpolates.
  DECOY_ENV="$(mktemp)"
  if ./scripts/seed-validation-env.sh "${DECOY_ENV}" observability \
      && docker compose --env-file "${DECOY_ENV}" -f stacks/observability/compose.yaml \
        build -q opencanary >/dev/null \
      && docker compose --env-file "${DECOY_ENV}" -f stacks/observability/compose.yaml \
        run --rm --no-deps --entrypoint pip opencanary check >/dev/null; then
    pass "the decoy image builds, and pip check passes in it"
  else
    fail "the decoy image did not build, or pip check failed in it"
  fi
  rm -f "${DECOY_ENV}"
else
  skip "no docker: the decoy image not built"
fi

# ---------------------------------------------------------------------------
head_ "Docker socket proxy"
# ---------------------------------------------------------------------------
# CONTAINERS=1 must allow what Alloy reads and not archive, export or top,
# which copy files out of any container as root (Tecnativa/docker-socket-proxy
# #182). Boots the pinned proxy on its committed config. Same skips contract.
PROXY_SKIPS="$(mktemp)"
if ! ./scripts/check_socket_proxy.sh --skips-file "${PROXY_SKIPS}"; then
  FAILED=1
fi
SKIPPED=$((SKIPPED + $(wc -l < "${PROXY_SKIPS}")))
rm -f "${PROXY_SKIPS}"

# ---------------------------------------------------------------------------
head_ "gosu skip"
# ---------------------------------------------------------------------------
# scan-images.sh skips gosu in the repositories scripts/gosu-skip.txt lists,
# on the claim that their entrypoints call it only as root. Boots each pinned
# one as 999:999 with a stand-in gosu, plus a root control (#995, #980).
GOSU_SKIPS="$(mktemp)"
if ! ./scripts/check_gosu_skip.sh --skips-file "${GOSU_SKIPS}"; then
  FAILED=1
fi
SKIPPED=$((SKIPPED + $(wc -l < "${GOSU_SKIPS}")))
rm -f "${GOSU_SKIPS}"

# ---------------------------------------------------------------------------
head_ "Caddyfiles"
# ---------------------------------------------------------------------------
# A stack that fronts its services with Caddy carries a Caddyfile, and a
# Caddyfile with a typo fails at container start behind a healthcheck that
# never goes green — not at `docker compose config`, which never reads it.
# check_caddyfile.sh runs `caddy validate` and `caddy fmt --diff` in the
# stack's pinned image, the way promtool checks the rules (#129). Stacks
# without a Caddyfile pass through; a run without docker is a recorded skip.
CADDY_SKIPS="$(mktemp)"
for stack in "${STACKS[@]}"; do
  if ./scripts/check_caddyfile.sh --stack "${stack}" --skips-file "${CADDY_SKIPS}"; then
    :
  else
    FAILED=1
  fi
done
SKIPPED=$((SKIPPED + $(wc -l < "${CADDY_SKIPS}")))

# ---------------------------------------------------------------------------
head_ "Glance"
# ---------------------------------------------------------------------------
# glance/glance.yml through the pinned image's own `config:validate`, for the
# Caddyfile's reason: Glance refuses a bad config at start, behind a
# healthcheck that never goes green (ADR-0098).
GLANCE_SKIPS="$(mktemp)"
./scripts/check_glance_config.sh --skips-file "${GLANCE_SKIPS}" || FAILED=1
# And its custom-api templates, which config:validate parses but never runs,
# rendered against recorded answers (stacks/sensitive/glance/tests/).
./scripts/check_glance_templates.sh --skips-file "${GLANCE_SKIPS}" || FAILED=1
SKIPPED=$((SKIPPED + $(wc -l < "${GLANCE_SKIPS}")))
rm -f "${GLANCE_SKIPS}"

# The office wall's proxy in the pinned Caddy, against an echoing stand-in:
# each fixed question and entity forwarded as written, and nothing else
# (ADR-0119). The allowlist is the only thing narrowing the wall's HA token.
WALL_SKIPS="$(mktemp)"
./scripts/check_wall_proxy.sh --skips-file "${WALL_SKIPS}" || FAILED=1
SKIPPED=$((SKIPPED + $(wc -l < "${WALL_SKIPS}")))
rm -f "${WALL_SKIPS}"

# The detection and sensor configs: Wazuh 5.0's ruleset and agent.conf, the
# atomics catalogue, Zeek's local.zeek and ja4. Static everywhere; the
# ruleset replayed on a throwaway 5.0 indexer and Zeek's own parser, in their
# pinned images, when docker is up (#1426).
DETECTION_SKIPS="$(mktemp)"
./scripts/check_detection_config.sh --skips-file "${DETECTION_SKIPS}" || FAILED=1
SKIPPED=$((SKIPPED + $(wc -l < "${DETECTION_SKIPS}")))
rm -f "${DETECTION_SKIPS}"

# ---------------------------------------------------------------------------
head_ "Grafana dashboards"
# ---------------------------------------------------------------------------
if have python3; then
  for stack in "${STACKS[@]}"; do
    if python3 scripts/check_dashboards.py --stack "${stack}"; then
      pass "${stack}: dashboard JSON and datasource references"
    else
      fail "${stack}: dashboard JSON and datasource references"
    fi
  done
  # The screenshots render each dashboard at a height derived from its JSON,
  # under a ceiling the renderer silently clamps to. A dashboard that outgrows
  # it would be cropped on the monitoring host while the capture reports
  # success, so the PR that grows it fails here instead (#954).
  if heights_out="$(./scripts/capture-screenshots.sh --check 2>&1)"; then
    pass "screenshot heights fit under the renderer's BROWSER_MAX_HEIGHT"
  else
    printf '%s\n' "${heights_out}"
    fail "screenshot heights: a captured dashboard outgrew the renderer, or MAX_HEIGHT and BROWSER_MAX_HEIGHT disagree"
  fi

  # A panel query that does not parse shows as an empty panel, not an error, so
  # nothing about a broken dashboard is loud. This was CI-only until #175.
  #
  # --emit-promql deliberately fails on a stack with no dashboards: its output
  # is the proof the queries parse, so emitting an empty file would pass
  # promtool over nothing (#68). "This stack ships none" is knowable here, so
  # the guard is here, and it is reported rather than skipped — a skip means
  # "could not check", and this checked and found nothing to check.
  if ((${#PROMTOOL[@]})); then
    for stack in "${STACKS[@]}"; do
      if ! compgen -G "stacks/${stack}/grafana/dashboards/*.json" >/dev/null; then
        pass "${stack}: no dashboards — no panel queries to parse"
        continue
      fi
      # Inside the repository, not /tmp: PROMTOOL may be a docker run that
      # bind-mounts REPO_ROOT and nothing else, so a path outside it does not
      # exist on the other side of the container boundary.
      DASH_EXPRS="$(mktemp "${REPO_ROOT}/.dashboard-exprs-XXXXXX.yaml")"
      # mktemp makes it 0600. When PROMTOOL is the docker fallback the reader
      # is the image's own unprivileged user, not this one, and an unreadable
      # file fails as "permission denied" — which looks exactly like a broken
      # query and is not one.
      chmod 0644 "${DASH_EXPRS}"
      if python3 scripts/check_dashboards.py --stack "${stack}" --emit-promql > "${DASH_EXPRS}" \
         && "${PROMTOOL[@]}" check rules "${DASH_EXPRS#"${REPO_ROOT}/"}" >/dev/null 2>&1; then
        pass "${stack}: dashboard panel queries parse as PromQL"
      else
        "${PROMTOOL[@]}" check rules "${DASH_EXPRS#"${REPO_ROOT}/"}" || true
        fail "${stack}: dashboard panel queries parse as PromQL"
      fi
      rm -f "${DASH_EXPRS}"; DASH_EXPRS=""
    done
  else
    skip "no promtool binary and no docker daemon — panel queries not parsed"
  fi
else
  skip "python3 not installed"
fi

# check_dashboards.py reads the JSON; this boots the pinned Grafana and makes it
# serve the JSON back. They answer different questions and neither covers the
# other: the first says the dashboards are internally coherent, the second says
# the committed form is the form Grafana produces — and that a UI edit can still
# be saved at all, which is the one condition `make dashboards-export` cannot
# work without and cannot detect for itself (#100).
#
# Owns its own skips file for the same reason check_loki_rules.sh does: it
# prints its own SKIP and exits 0 with no docker, which would read as a pass
# here and leave SKIPPED untouched (#68).
ROUNDTRIP_SKIPS="$(mktemp)"
./scripts/check_dashboard_roundtrip.sh --skips-file "${ROUNDTRIP_SKIPS}" || FAILED=1
SKIPPED=$((SKIPPED + $(wc -l < "${ROUNDTRIP_SKIPS}")))

# ---------------------------------------------------------------------------
head_ "Fixture suites"
# ---------------------------------------------------------------------------
# The list of fixture suites lives in scripts/self-tests.sh and nowhere else —
# in fact it lives nowhere at all, because that script discovers them. CI runs
# the same script with --require-all, so a suite added here cannot be absent
# there, and a fixture that skips here cannot pass silently there (#68, #614).
# It prints its own PASS/FAIL/SKIP lines, the way lint.sh does.
#
# "Collector parsers" was the old name and had stopped being true: two of the
# suites are not collectors and not parsers. The reason they are together is
# that none of them can be tested any other way — see that script's header.
#
# --skips-file follows lint.sh's contract: this caller owns the path and its
# lifetime, and folds the skips into SKIPPED so the summary below stays true.
SELFTEST_SKIPS="$(mktemp)"
./scripts/self-tests.sh --skips-file "${SELFTEST_SKIPS}" || FAILED=1
SKIPPED=$((SKIPPED + $(wc -l < "${SELFTEST_SKIPS}")))

head_ "Documentation"
# ---------------------------------------------------------------------------
# Asserts the prose still agrees with the configs it describes: rule and panel
# counts, the SNMP inventory against docs/network.md, the host/stack and ports
# tables against compose.yaml, and image versions quoted in Markdown. Doc drift
# is the one defect class here that had no check — see #72, #73 and #104.
if have python3; then
  if python3 scripts/check_docs.py; then
    pass "documents agree with the configs"
  else
    fail "documents disagree with the configs"
  fi
else
  skip "python3 not installed"
fi

# The inventory tables between GENERATED markers are written by gen_docs.py
# from the files they describe; this fails when a source changed and
# `make docs` was not run, or a block was edited by hand.
if have python3; then
  if python3 scripts/gen_docs.py --check; then
    pass "GENERATED blocks are current"
  else
    fail "GENERATED blocks are stale: run make docs"
  fi
else
  skip "python3 not installed"
fi

# Changelog entries are files in docs/changelog.d/, folded weekly (ADR-0169).
# One that would not fold fails here, in its own pull request.
if have python3; then
  if python3 scripts/fold_changelog.py --check; then
    pass "changelog entry files would fold"
  else
    fail "a changelog entry file would not fold: see docs/changelog.d/README.md"
  fi
else
  skip "python3 not installed"
fi

# Every url_file alertmanager.yaml reads must be one render-config.sh writes,
# and the reverse. #214 is the failure: all four receiver URLs were unreadable
# for ten and a half hours, and the alert about it travelled the broken path.
# This half needs no secret and no host, so it belongs here rather than only at
# deploy time — "added a receiver, forgot AM_CHANNELS" should fail a pull
# request, not a deploy.
if have python3; then
  if python3 scripts/check_alert_channels.py; then
    pass "alertmanager receivers and rendered URL files agree"
  else
    fail "alertmanager receivers and rendered URL files disagree"
  fi
else
  skip "python3 not installed"
fi

# ---------------------------------------------------------------------------
head_ "Lint"
# ---------------------------------------------------------------------------
# The list of linters lives in scripts/lint.sh and nowhere else. CI runs the
# same script with --require-all, so a linter added here cannot be absent there,
# and a yamllint warning cannot pass here and fail there (#68). lint.sh prints
# its own PASS/FAIL/SKIP lines, the way check_loki_rules.sh does.
#
# --skips-file follows seed-validation-env.sh's contract: this caller owns the
# path and its lifetime. The file exists only so the SKIPPED count below stays
# true — without it an unreachable markdownlint would print SKIP and this script
# would still sign off with an unqualified "all checks passed".
LINT_SKIPS="$(mktemp)"
./scripts/lint.sh --skips-file "${LINT_SKIPS}" || FAILED=1
SKIPPED=$((SKIPPED + $(wc -l < "${LINT_SKIPS}")))

# ---------------------------------------------------------------------------
head_ "SNMP inventory"
# ---------------------------------------------------------------------------
# The device list is spread across prometheus/targets/snmp.yaml, generator.yaml,
# render-config.sh's REQUIRED array and secrets/observability.example.yaml. Drift
# between them is invisible until a poll goes out with an empty community — and
# the generator path fails *open*, so nothing downstream catches it. This is
# offline: no decryption, no network.
if ./scripts/snmp-targets.sh --check >/dev/null 2>&1; then
  pass "snmp inventory consistent across targets, generator, render and example"
else
  ./scripts/snmp-targets.sh --check
  fail "snmp inventory is inconsistent"
fi

# ---------------------------------------------------------------------------
head_ "Ingest bind address"
# ---------------------------------------------------------------------------
# The ingest proxies publish on INGEST_BIND_ADDR and must answer on one
# specific address. A port clash with the stores' loopback binds used to
# refuse a wildcard at `make up`; since #1430 closed the lab's plain ports
# nothing did, so this does (check_ingest_bind.py says why).
if have python3; then
  if python3 scripts/check_ingest_bind.py; then
    pass "INGEST_BIND_ADDR is one specific address in every stack"
  else
    fail "INGEST_BIND_ADDR is a wildcard, missing or inconsistent"
  fi
else
  skip "python3 not installed"
fi

# ---------------------------------------------------------------------------
head_ "Shared blocks"
# ---------------------------------------------------------------------------
# Code copied on purpose, because a collector installs as one file, is marked
# `# shared-block: <name>` in every copy, and each copy must match the others.
# A fix that lands in one copy fails here until it lands in all of them.
if have python3; then
  if python3 scripts/check_shared_blocks.py; then
    pass "every marked shared block agrees with its other copies"
  else
    fail "a shared block differs between its copies"
  fi
else
  skip "python3 not installed"
fi

# ---------------------------------------------------------------------------
head_ "Scheduled jobs"
# ---------------------------------------------------------------------------
# The cadence lives in systemd/*.timer and the staleness threshold lives in the
# JOBS table in install-timers.sh, and an alert that fires a week after every
# normal run is the failure mode when they disagree. --check derives each
# timer's real period from `systemd-analyze calendar` and asserts the threshold
# is at least twice it, so the two cannot drift the way the amtool route
# assertions did (#68).
#
# It also asserts every ExecStart= goes through run-scheduled.sh. That is the
# one guard standing between a unit file and an unpinned `docker run`:
# check_image_pins.py scans the Makefile, scripts, workflows and Markdown, but
# not systemd units.
#
# Offline and unprivileged, which is why it is here and not under Maintenance
# with `make install-timers`. It owns its own skips file so a host without
# systemd-analyze does not silently claim the schedule was checked.
TIMER_SKIPS="$(mktemp)"
if ./scripts/install-timers.sh --check --skips-file "${TIMER_SKIPS}"; then
  pass "scheduled job cadences, thresholds and units agree"
else
  fail "the schedule and its thresholds disagree"
fi
if [[ -s "${TIMER_SKIPS}" ]]; then
  SKIPPED=$((SKIPPED + $(wc -l < "${TIMER_SKIPS}")))
fi

# The boot ordering beside the schedule (ADR-0105): docker waits for
# 10.0.99.20. Not a timer, so not install-timers.sh's. --check asserts the
# waiter's address is the one the stack publishes on and, where the stack
# runs, that the installed copies match. Its skips are counted from its output.
host_units_out="$(./scripts/install-host-units.sh --check 2>&1)"; host_units_rc=$?
printf '%s\n' "${host_units_out}" | sed 's/^  /    /'
SKIPPED=$((SKIPPED + $(printf '%s\n' "${host_units_out}" | grep -c 'SKIP' || true)))
if ((host_units_rc == 0)); then
  pass "the boot ordering in systemd/host/ is coherent"
else
  fail "the boot ordering in systemd/host/ is not coherent or not installed — see above"
fi

# ...and whether any of it reached this host.
#
# --check above compares two copies of the schedule that both live in git: the
# cadence in systemd/*.timer against the threshold in install-timers.sh. It is
# a good check and it is entirely repo-internal, which is why it passed every
# run while this host had no homelab units installed at all, no textfile
# directory, and had therefore never taken a scheduled backup (#215). The
# repository agreed with itself and nothing ran.
#
# So this asks the other question. It is deliberately conditional on the stack
# running here, because that is what distinguishes the deployment host from a
# checkout: a laptop with the repository on it owes nothing, and a host serving
# the stack while running none of its maintenance is exactly the condition #215
# was. That is also why this is a fail and not a warning — the four rules in
# backup.rules.yaml that would notice a missed job all join against a series
# install-timers.sh writes, so none of them can fire until it has been run.
if ! have systemctl; then
  skip "systemctl absent — cannot tell whether the schedule is installed"
elif ! have_docker; then
  skip "docker unavailable — cannot tell whether this is the deployment host"
elif docker ps -q --filter "label=com.docker.compose.project.working_dir=${REPO_ROOT}/stacks/sensitive" \
    | grep . >/dev/null; then
  # trinity: the sensitive tier is served from this checkout, and its schedule
  # is install-timers.sh's sensitive profile, not the estate's (#404 step 9).
  # The convergence timer is named beside the backup since #533: a tier that
  # serves here and does not converge is deployed by hand again, which is the
  # state that issue ended, so its absence fails rather than skips.
  sensitive_missing=()
  for unit in homelab-backup-sensitive homelab-converge-sensitive; do
    systemctl list-unit-files "${unit}.timer" --no-legend 2>/dev/null | grep . >/dev/null \
      || sensitive_missing+=("${unit}.timer")
  done
  if ((${#sensitive_missing[@]} == 0)); then
    pass "the sensitive tier's schedule is installed on this host, convergence included"
  else
    fail "the sensitive tier runs here but ${sensitive_missing[*]} is not installed — run 'make install-timers PROFILE=sensitive'"
  fi
elif [[ "${REPO_ROOT}" != "$(unit_deploy_root)" ]]; then
  skip "the homelab-* units name $(unit_deploy_root), not this checkout — their jobs are not this host's"
elif ! stack_running; then
  skip "no stack is running here — this is not a deployment host"
# Not `systemctl list-unit-files | grep -q`: grep -q exits at the first match,
# systemctl takes SIGPIPE, and pipefail turns a found pattern into exit 141.
elif grep -q . <<<"$(systemctl list-unit-files 'homelab-*' --no-legend 2>/dev/null)"; then
  pass "the schedule is installed on this host"
else
  fail "the stack runs here but no homelab-* units are installed — run 'make install-timers' (#215)"
fi

# ---------------------------------------------------------------------------
head_ "Secrets"
# ---------------------------------------------------------------------------
# Which age recipient each encrypted file actually resolves to. ADR-0020 gives
# stacks/lab its own rule above the catch-all so the lab guest's key cannot also
# decrypt the estate's — and that rule shipped with a path_regex matching
# nothing, so sops fell through and encrypted the lab's secrets to the estate's
# key while reporting success. sops does not warn about a dead rule. This does.
if have python3; then
  if python3 scripts/check_sops_rules.py; then
    pass "every .sops.yaml rule matches the file it was written for"
  else
    fail "a .sops.yaml rule matches nothing — the recipient separation is not in effect"
  fi
else
  skip "python3 not installed"
fi

# A guarded SOPS value missing from render-config.sh's COMPOSE_VARS passes every
# compose validation here, which uses seed-validation-env.sh's stand-ins, and
# fails only at `make up` on the host (#1566, #1570).
if have python3; then
  if python3 scripts/check_compose_vars.py; then
    pass "every guarded SOPS value is in COMPOSE_VARS and seeded"
  else
    fail "a guarded SOPS value is missing from COMPOSE_VARS or the seed — see above"
  fi
else
  skip "python3 not installed"
fi

# Both scans, matching CI exactly. Running only the working-tree scan locally
# would let `make validate` pass while CI fails on history, or vice versa.
# The docker fallback is the same shape promtool, amtool and alloy have above,
# and its absence here meant both scans skipped on a host with docker running
# and the pinned image one `docker run` away — while CI ran them every push.
# Silently, because a skip was all it printed (#68).
#
# In a git worktree, .git is a file naming a directory under the main
# checkout's .git, outside REPO_ROOT. Mounting REPO_ROOT alone left git in the
# container with nothing to read, and gitleaks exits 0 when git fails: it logs
# the error, reports "0 commits scanned" and "no leaks found". So the common
# git directory is mounted at its own absolute path, which is where the .git
# file points. In the main checkout that mount goes unused.
if have gitleaks; then
  GITLEAKS=(gitleaks)
elif have_docker; then
  GIT_COMMON="$(git -C "${REPO_ROOT}" rev-parse --path-format=absolute --git-common-dir)"
  # Read-only and as the caller: see the note at the top of the Prometheus section.
  GITLEAKS=(docker run --rm --network none --user "$(id -u):$(id -g)" -e HOME=/tmp \
            -v "${REPO_ROOT}:/repo:ro" -v "${GIT_COMMON}:${GIT_COMMON}:ro" -w /repo "${GITLEAKS_IMAGE}")
else
  GITLEAKS=()
fi

if ((${#GITLEAKS[@]})); then
  if "${GITLEAKS[@]}" detect --no-git --no-banner --redact -c .gitleaks-worktree.toml >/dev/null 2>&1; then
    pass "gitleaks (working tree)"
  else
    "${GITLEAKS[@]}" detect --no-git --no-banner --redact -c .gitleaks-worktree.toml
    fail "gitleaks (working tree)"
  fi

  # The same script CI runs, which also refuses a scan of zero commits.
  if HISTORY_OUT="$(./scripts/gitleaks-history.sh "${GITLEAKS[@]}")"; then
    pass "gitleaks (full history): ${HISTORY_OUT##*$'\n'}"
  else
    printf '%s\n' "${HISTORY_OUT}"
    fail "gitleaks (full history)"
  fi
else
  skip "no gitleaks binary and no docker daemon"
fi

# Both of these were CI-only until #175, and CI is the one place you cannot
# consult before pushing. The SOPS assert is the sharper of the two: a file that
# is not encrypted is a committed plaintext secret, and a plaintext secret that
# reaches the remote has to be purged from history rather than reverted.
#
# One implementation each, shared with the workflow. The tracked-artefact check
# used to be written out twice — here and in ci.yml — and the two had already
# drifted, this copy missing a second stack's .env, a nested .rendered/ and a
# certificates/ anywhere but the repository root.
if ./scripts/check-sops-encrypted.sh; then
  pass "every SOPS file is encrypted"
else
  fail "every SOPS file is encrypted"
fi

# Every past revision too, which the gitleaks history scan cannot see: it
# path-allowlists secrets/*.sops.yaml. A shallow clone has history it cannot
# read, so that is a skip here; CI's secret-scan job has the full history.
if [[ "$(git rev-parse --is-shallow-repository 2>/dev/null)" != "false" ]]; then
  skip "shallow clone — SOPS history unchecked (git fetch --unshallow)"
elif SOPS_HISTORY="$(./scripts/check-sops-encrypted.sh --history 2>&1)"; then
  pass "every SOPS blob in history is encrypted: ${SOPS_HISTORY##*$'\n'}"
else
  printf '%s\n' "${SOPS_HISTORY}"
  fail "every SOPS blob in history is encrypted"
fi

if ./scripts/check-tracked-artefacts.sh >/dev/null; then
  pass "no rendered, decrypted, purge-secrets, certificate or backup files tracked"
else
  ./scripts/check-tracked-artefacts.sh || true
  fail "no rendered, decrypted, purge-secrets, certificate or backup files tracked"
fi

# The Wazuh cert tool the certs profile mints with is vendored and pinned by its
# sha256 (ADR-0094). scripts/wazuh5-certs-mint.sh refuses a mismatch at mint
# time, which is the rare, urgent day. This says so on every validate instead.
if ./scripts/vendor-wazuh-certs-tool.sh --check >/dev/null; then
  pass "the vendored Wazuh cert tool is the one VENDORED pins"
else
  ./scripts/vendor-wazuh-certs-tool.sh --check || true
  fail "the vendored Wazuh cert tool is the one VENDORED pins"
fi
# scratch's copy (ADR-0219): the same 5.0 tool, its own VENDORED.
if DEST=stacks/scratch/wazuh/certs-tool ./scripts/vendor-wazuh-certs-tool.sh --check >/dev/null; then
  pass "scratch's vendored Wazuh 5.0 cert tool is the one its VENDORED pins"
else
  DEST=stacks/scratch/wazuh/certs-tool ./scripts/vendor-wazuh-certs-tool.sh --check || true
  fail "scratch's vendored Wazuh 5.0 cert tool is the one its VENDORED pins"
fi

# The one .pem .gitignore lets through (#764): it must be the estate CA's
# certificate and nothing else, and on the monitoring host the same one as
# certificates/ca.pem. The self-test first, because a check that has never
# been seen to fail proves nothing — the tracked-artefact check's lesson.
if ./scripts/check_ingest_ca.sh --self-test >/dev/null && ./scripts/check_ingest_ca.sh >/dev/null; then
  pass "the committed ingest CA is one CA certificate, the estate's"
else
  ./scripts/check_ingest_ca.sh --self-test | grep FAIL || true
  ./scripts/check_ingest_ca.sh || true
  fail "the committed ingest CA is one CA certificate, the estate's"
fi

printf '\n'
if ((FAILED)); then
  printf '\033[0;31mvalidation failed\033[0m\n'; exit 1
fi
if ((SKIPPED)); then
  printf '\033[0;32mall checks passed\033[0m \033[0;33m(%d skipped — NOT run, not verified)\033[0m\n' "${SKIPPED}"
  printf 'Skipped checks prove nothing. CI runs the full set; a clean run here is\n'
  printf 'weaker evidence than it looks.\n'
else
  printf '\033[0;32mall checks passed\033[0m\n'
fi
