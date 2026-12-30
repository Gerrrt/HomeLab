#!/usr/bin/env bash
#
# Host units that are not on a timer: the monitoring host's boot ordering
# (ADR-0105) and its own firewall (ADR-0203), the DOCKER-USER rule (ADR-0153)
# there and on trinity, and the no-swap drop-in (#114) on those two and oracle.
#
#   scripts/install-host-units.sh --check     assert the units are coherent (offline, no privilege)
#   scripts/install-host-units.sh --install   install them and reload systemd (needs root)
#   scripts/install-host-units.sh --install --profile sensitive   on trinity: the DOCKER-USER rule and the no-swap drop-in
#   scripts/install-host-units.sh --install --profile wiki        on oracle: the no-swap drop-in alone
#   scripts/install-host-units.sh --status    show what systemd has loaded, docker's ordering included
#   scripts/install-host-units.sh --prove-ordering   prove the waiter holds docker back, in the caller's
#                                                    user manager (by hand only: no test or CI step runs it)
#   scripts/install-host-units.sh --prove-swap       prove a reload drops runc's swap cap and the drop-in
#                                                    restores it, the same way and by hand only
#
# WHY A SEPARATE INSTALLER
#
# install-timers.sh is the schedule: every unit it owns is a .service and
# .timer pair with a row in its JOBS table, run through run-scheduled.sh, and
# its --check fails a unit that has none of those. What lives in
# systemd/host/ is the opposite shape — a oneshot in the boot and a drop-in on
# a unit this repository does not own — so it gets its own short installer
# rather than an exception in that one.
#
# WHAT --check ASSERTS
#
#   1. The waiter's address is INGEST_BIND_ADDR's default in the observability
#      stack's compose.yaml. They are two copies of one fact, and the waiter
#      waiting for an address the stack does not bind is the same silent
#      outage this exists to prevent.
#   2. The drop-in orders docker.service After= the waiter and Wants= it.
#   3. `systemd-analyze verify` accepts the waiter, where systemd-analyze exists.
#   4. That .github/workflows/ci.yml runs this check.
#   5. On the host that runs the stack: the installed copies match these, and
#      docker.service as systemd has loaded it carries the ordering. A unit
#      edited here and never installed is the drift #339 found in the timers.
#   6. The DOCKER-USER unit starts after docker, with docker and again when
#      docker restarts, and its check, insert and delete name one rule. On
#      `trinity`, where the sensitive stack runs, the installed copy matches.
#   7. The host firewall's ruleset names every port the observability stack
#      publishes on the host's address, so a port added to compose.yaml is
#      never dropped in silence once the firewall enforces. Its unit loads the
#      installed copy and takes log or enforce only. On the host, an installed
#      copy matches.
#   8. The no-swap drop-in sets MemorySwapMax=0 for every docker-<id>.scope. On
#      all three hosts the installed copy matches, and every running container reads
#      0 in systemd and in its cgroup. The cgroup alone is not enough: it reads
#      0 after a container starts and until the next daemon-reload.
#
# --install installs the firewall's unit and ruleset but does not enable or
# start it: a wrong address there shuts the operator out of the monitoring
# host, so restore-the-stack.md §Fence the host starts it by hand, in log mode
# first, with a timer that takes it down again if the proof is not finished.
#
# --install does not restart docker. The drop-in takes effect at the next
# start of docker.service, which is the next boot; restarting docker to prove
# it would stop the stack for nothing. --status proves the ordering from what
# systemd has loaded instead. The DOCKER-USER unit is started at once, because
# docker is already up and the rule needs nothing else. The no-swap drop-in
# reaches the running containers at the daemon-reload, and --install checks it.
#
# --profile sensitive is `trinity`. It gets the DOCKER-USER unit and the
# no-swap drop-in, with no address waiter, although the sensitive stack does
# publish on a specific address: AdGuard's port 53 on DNS_BIND_ADDR
# (10.0.99.40). ADR-0105 names that as the same exposure and leaves extending
# the waiter to it as a follow-up.
#
# --profile wiki is `oracle`. It gets the no-swap drop-in and nothing else.

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${REPO_ROOT}/systemd/host"
SYSTEMD_DIR="${SYSTEMD_DIR:-/etc/systemd/system}"
COMPOSE="${REPO_ROOT}/stacks/observability/compose.yaml"
UNIT=homelab-wait-address.service
DROPIN_DIR=docker.service.d
DROPIN=10-homelab-wait-address.conf
INVALID_UNIT=homelab-docker-drop-invalid.service
INVALID_RULE='-m conntrack --ctstate INVALID -j DROP'
SWAP_DIR=docker-.scope.d
SWAP_DROPIN=10-homelab-no-swap.conf
FW_UNIT=homelab-host-firewall.service
FW_RULES=homelab-host-firewall.nft
FW_RULES_DIR="${FW_RULES_DIR:-/etc/homelab}"
FW_INSTALLED=host-firewall.nft
PROFILE=estate

FAILED=0
pass() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
fail() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; FAILED=1; }
skip() { printf '\033[0;33m  SKIP\033[0m %s\n' "$*"; }
die()  { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

unit_address() {
  sed -n 's/^Environment=HOMELAB_WAIT_ADDRESS=\([0-9.]*\)$/\1/p' "${SRC}/${UNIT}"
}

compose_address() {
  # shellcheck disable=SC2016  # a literal ${INGEST_BIND_ADDR:-...} in compose.yaml
  sed -n 's/.*\${INGEST_BIND_ADDR:-\([0-9.]*\)}.*/\1/p' "${COMPOSE}" | sort -u
}

# The stack runs here: the one place the installed copies can be compared.
stack_here() {
  command -v docker >/dev/null 2>&1 \
    && docker ps --filter name='^ingest-proxy$' --format '{{.Names}}' 2>/dev/null | grep . >/dev/null
}

# The sensitive tier runs here: trinity, which gets --profile sensitive.
sensitive_here() {
  command -v docker >/dev/null 2>&1 \
    && docker ps --filter name='^sensitive-home-assistant$' --format '{{.Names}}' 2>/dev/null | grep . >/dev/null
}

# The wiki runs here: oracle, which gets --profile wiki.
wiki_here() {
  command -v docker >/dev/null 2>&1 \
    && docker ps --filter name='^wiki-app$' --format '{{.Names}}' 2>/dev/null | grep . >/dev/null
}

verify_unit() {
  local unit="$1" out
  if command -v systemd-analyze >/dev/null 2>&1; then
    # Only lines about this unit: verify also reports unrelated units it
    # loads on the way, which are the host's business, not this check's.
    out="$(systemd-analyze verify "${SRC}/${unit}" 2>&1 | grep -F "${unit}" || true)"
    if [[ -z "${out}" ]]; then
      pass "systemd-analyze verify accepts ${unit}"
    else
      fail "systemd-analyze verify rejects ${unit}: ${out}"
    fi
  else
    skip "systemd-analyze not installed; ${unit} not verified"
  fi
}

check_invalid_unit() {
  local f="${SRC}/${INVALID_UNIT}" want missing=()
  for want in After=docker.service PartOf=docker.service WantedBy=docker.service RemainAfterExit=yes; do
    grep -qx "${want}" "${f}" || missing+=("${want}")
  done
  if ((${#missing[@]} == 0)); then
    pass "${INVALID_UNIT} starts after docker, with docker, and restarts with it"
  else
    fail "${INVALID_UNIT} lacks ${missing[*]}"
  fi
  # The rule it checks for (-C), inserts (-I) and deletes (-D) must be one
  # rule. If they drift apart, a start stacks a second copy or a stop leaves
  # one behind.
  local op ok=1
  for op in "-C DOCKER-USER ${INVALID_RULE}" "-I DOCKER-USER 1 ${INVALID_RULE}" "-D DOCKER-USER ${INVALID_RULE}"; do
    grep -qF -- "/usr/sbin/iptables -w ${op}" "${f}" || ok=0
  done
  if ((ok)) && [[ "$(grep -oE 'iptables -w -[A-Z]' "${f}" | wc -l)" -eq 3 ]]; then
    pass "${INVALID_UNIT} checks, inserts and deletes the one rule '${INVALID_RULE}'"
  else
    fail "${INVALID_UNIT} must -C, -I and -D exactly the rule '${INVALID_RULE}' in DOCKER-USER"
  fi
  verify_unit "${INVALID_UNIT}"
}

check_swap_dropin() {
  # The settings alone, comments and blank lines dropped: exactly these two.
  if [[ "$(grep -vE '^[[:space:]]*(#|$)' "${SRC}/${SWAP_DIR}/${SWAP_DROPIN}" 2>/dev/null)" == $'[Scope]\nMemorySwapMax=0' ]]; then
    pass "${SWAP_DIR}/${SWAP_DROPIN} denies swap to every Docker container"
  else
    fail "${SWAP_DIR}/${SWAP_DROPIN} must hold [Scope] and MemorySwapMax=0, and nothing else"
  fi
}

# Every running container, as systemd holds it and as the kernel enforces it.
check_swap_live() {
  local scope group held enforced n=0 bad=()
  while read -r scope; do
    group="$(systemctl show "${scope}" -p ControlGroup --value 2>/dev/null)"
    held="$(systemctl show "${scope}" -p MemorySwapMax --value 2>/dev/null)"
    # A container that stopped since the listing has no cgroup left to read.
    [[ -n "${group}" ]] || continue
    enforced="$(cat "/sys/fs/cgroup${group}/memory.swap.max" 2>/dev/null)" || continue
    n=$((n + 1))
    [[ "${held}" == 0 && "${enforced}" == 0 ]] || bad+=("${scope:7:12}")
  done < <(systemctl list-units --type=scope --state=running --plain --no-legend 'docker-*.scope' 2>/dev/null | awk '{print $1}')
  if ((n == 0)) && ! docker ps -q 2>/dev/null | grep . >/dev/null; then
    skip "no container runs here yet; run --check again once the stack is up"
  elif ((n == 0)); then
    fail "containers run here but systemd lists no docker-*.scope, so nothing proves they cannot swap"
  elif ((${#bad[@]} == 0)); then
    pass "none of the ${n} running containers may swap, in systemd and in the kernel"
  else
    fail "${#bad[@]} of ${n} running containers may swap, or will after a daemon-reload: ${bad[*]}"
  fi
}

# The host ports the observability stack publishes on an address of the host
# (not loopback), with each ${VAR:-N} resolved to its default.
published_ports() {
  grep -E '^[[:space:]]*- "\$\{(INGEST_)?BIND_ADDR:-[^}]*\}:' "${COMPOSE}" \
    | sed -E 's/^[^"]*"\$\{[A-Z_]+:-[^}]*\}:(\$\{[A-Z_]+:-([0-9]+)\}|([0-9]+)):.*/\2\3/' \
    | sort -un
}

check_firewall() {
  local f="${SRC}/${FW_RULES}" u="${SRC}/${FW_UNIT}" port missing=() named
  [[ -f "${f}" && -f "${u}" ]] || { fail "systemd/host/ lacks ${FW_RULES} or ${FW_UNIT}"; return; }
  # Every port the forward chain or a set of ports names, as one list. Address
  # sets are left out: 10.0.50.80 must not count as port 80.
  named="$(grep -E 'proto-dst|elements = \{' "${f}" | grep -v '[0-9]\.[0-9]' \
    | sed -E 's/@[a-z]+//g' | grep -oE '\b[0-9]{2,5}\b' | sort -un)"
  while read -r port; do
    [[ -n "${port}" ]] || continue
    grep -qx "${port}" <<<"${named}" || missing+=("${port}")
  done < <(published_ports)
  if [[ -z "$(published_ports)" ]]; then
    fail "found no published ports in ${COMPOSE#"${REPO_ROOT}/"}; the parser no longer matches it"
  elif ((${#missing[@]} == 0)); then
    pass "${FW_RULES} names every port the observability stack publishes ($(published_ports | paste -sd, -))"
  else
    fail "${FW_RULES} does not name published port(s) ${missing[*]}: enforce mode would drop them"
  fi
  if [[ "$(grep -c '^[[:space:]]*@VERDICT@$' "${f}")" -eq 2 ]] && grep -q '^destroy table inet homelab_host$' "${f}"; then
    pass "${FW_RULES} replaces its own table and ends both chains in @VERDICT@"
  else
    fail "${FW_RULES} must start with 'destroy table inet homelab_host' and end input and forward in @VERDICT@"
  fi
  if grep -qF "/etc/homelab/${FW_INSTALLED}" "${u}" && grep -qF 'log) v=accept ;; enforce) v=drop ;;' "${u}" \
     && grep -qx 'Environment=MODE=log' "${u}"; then
    pass "${FW_UNIT} loads /etc/homelab/${FW_INSTALLED}, defaults to log, and takes log or enforce only"
  else
    fail "${FW_UNIT} must load /etc/homelab/${FW_INSTALLED}, default MODE=log and map log/enforce to accept/drop"
  fi
  verify_unit "${FW_UNIT}"
}

check() {
  local ua ca
  ua="$(unit_address)"
  ca="$(compose_address)"
  if [[ -z "${ua}" ]]; then
    fail "${UNIT} sets no HOMELAB_WAIT_ADDRESS"
  elif [[ "$(wc -l <<<"${ca}")" -ne 1 || -z "${ca}" ]]; then
    fail "${COMPOSE#"${REPO_ROOT}/"} should give INGEST_BIND_ADDR exactly one default (found: ${ca:-none})"
  elif [[ "${ua}" == "${ca}" ]]; then
    pass "${UNIT} waits for ${ua}, the address the stack publishes on"
  else
    fail "${UNIT} waits for ${ua} but the stack publishes on ${ca}"
  fi

  if grep -qx "After=${UNIT}" "${SRC}/${DROPIN_DIR}/${DROPIN}" \
     && grep -qx "Wants=${UNIT}" "${SRC}/${DROPIN_DIR}/${DROPIN}"; then
    pass "${DROPIN_DIR}/${DROPIN} orders docker after ${UNIT} and pulls it in"
  else
    fail "${DROPIN_DIR}/${DROPIN} must carry both After=${UNIT} and Wants=${UNIT}"
  fi

  verify_unit "${UNIT}"
  check_invalid_unit
  check_swap_dropin
  check_firewall

  # That CI runs this check, so the waiter's address and the drop-in are
  # guarded on a pull request and not only by a local make validate. Same
  # self-assertion, for the same reason, as install-timers.sh's check 7.
  if grep -qE '^[[:space:]]*run:[[:space:]]*\./scripts/install-host-units\.sh --check[[:space:]]*$' \
       "${REPO_ROOT}/.github/workflows/ci.yml" 2>/dev/null; then
    pass "ci.yml runs this check too"
  else
    fail ".github/workflows/ci.yml does not run './scripts/install-host-units.sh --check'"
  fi

  if stack_here; then
    if cmp -s "${SRC}/${UNIT}" "${SYSTEMD_DIR}/${UNIT}" \
       && cmp -s "${SRC}/${DROPIN_DIR}/${DROPIN}" "${SYSTEMD_DIR}/${DROPIN_DIR}/${DROPIN}" \
       && cmp -s "${SRC}/${INVALID_UNIT}" "${SYSTEMD_DIR}/${INVALID_UNIT}"; then
      pass "the installed copies match systemd/host/"
    else
      fail "the stack runs here and systemd/host/ is not installed as committed — run 'make install-host-units'"
    fi
    if [[ ! -e "${FW_RULES_DIR}/${FW_INSTALLED}" ]]; then
      skip "the host firewall is not installed here yet (restore-the-stack.md §Fence the host)"
    elif cmp -s "${SRC}/${FW_RULES}" "${FW_RULES_DIR}/${FW_INSTALLED}" \
         && cmp -s "${SRC}/${FW_UNIT}" "${SYSTEMD_DIR}/${FW_UNIT}"; then
      pass "the installed host firewall matches systemd/host/ ($(systemctl is-active "${FW_UNIT}" 2>/dev/null))"
    else
      fail "the host firewall is installed and differs from systemd/host/ — run 'make install-host-units', then 'sudo systemctl restart ${FW_UNIT}'"
    fi
    if systemctl show docker.service -p After --value 2>/dev/null | tr ' ' '\n' | grep -x "${UNIT}" >/dev/null; then
      pass "docker.service as loaded is ordered after ${UNIT}"
    else
      fail "docker.service as loaded is not ordered after ${UNIT} — 'sudo systemctl daemon-reload'?"
    fi
  elif sensitive_here; then
    if cmp -s "${SRC}/${INVALID_UNIT}" "${SYSTEMD_DIR}/${INVALID_UNIT}"; then
      pass "the installed ${INVALID_UNIT} matches systemd/host/"
    else
      fail "the sensitive stack runs here and ${INVALID_UNIT} is not installed as committed — run 'make install-host-units PROFILE=sensitive'"
    fi
  elif ! wiki_here; then
    skip "none of the observability, sensitive and wiki stacks runs here; installed copies not compared"
  fi
  # The fix names the profile for the host it runs on: without it, trinity or
  # oracle would get the monitoring host's waiter, and docker would wait for an
  # address that host never holds.
  local fix=''
  if stack_here; then
    fix="make install-host-units"
  elif sensitive_here; then
    fix="make install-host-units PROFILE=sensitive"
  elif wiki_here; then
    fix="sudo scripts/install-host-units.sh --install --profile wiki"
  fi
  if [[ -n "${fix}" ]]; then
    if wiki_here; then
      : # oracle does not get the DOCKER-USER unit
    elif [[ "$(systemctl is-enabled "${INVALID_UNIT}" 2>/dev/null)" == enabled ]]; then
      pass "${INVALID_UNIT} is enabled, so docker starts it"
    else
      fail "${INVALID_UNIT} is not enabled — run '${fix}'"
    fi
    if cmp -s "${SRC}/${SWAP_DIR}/${SWAP_DROPIN}" "${SYSTEMD_DIR}/${SWAP_DIR}/${SWAP_DROPIN}"; then
      pass "the installed ${SWAP_DIR}/${SWAP_DROPIN} matches systemd/host/"
    else
      fail "${SWAP_DIR}/${SWAP_DROPIN} is not installed as committed — run '${fix}'"
    fi
    check_swap_live
  fi
}

install_units() {
  ((EUID == 0)) || die "--install needs root: sudo $0 --install"
  # Each step is checked: the script runs without -e, and a success line after
  # a failed copy or reload would claim a boot guard that is not there.
  install -D -m 0644 "${SRC}/${SWAP_DIR}/${SWAP_DROPIN}" "${SYSTEMD_DIR}/${SWAP_DIR}/${SWAP_DROPIN}" \
    || die "could not install ${SYSTEMD_DIR}/${SWAP_DIR}/${SWAP_DROPIN}"
  if [[ "${PROFILE}" == wiki ]]; then
    systemctl daemon-reload || die "systemctl daemon-reload failed"
    confirm_swap
    return
  fi
  install -D -m 0644 "${SRC}/${INVALID_UNIT}" "${SYSTEMD_DIR}/${INVALID_UNIT}" \
    || die "could not install ${SYSTEMD_DIR}/${INVALID_UNIT}"
  if [[ "${PROFILE}" == sensitive ]]; then
    systemctl daemon-reload || die "systemctl daemon-reload failed"
    install_invalid_rule
    confirm_swap
    return
  fi
  install -D -m 0644 "${SRC}/${UNIT}" "${SYSTEMD_DIR}/${UNIT}" \
    || die "could not install ${SYSTEMD_DIR}/${UNIT}"
  install -D -m 0644 "${SRC}/${DROPIN_DIR}/${DROPIN}" "${SYSTEMD_DIR}/${DROPIN_DIR}/${DROPIN}" \
    || die "could not install ${SYSTEMD_DIR}/${DROPIN_DIR}/${DROPIN}"
  # The firewall: files only. Enabling and starting it is the runbook's.
  install -D -m 0644 "${SRC}/${FW_RULES}" "${FW_RULES_DIR}/${FW_INSTALLED}" \
    || die "could not install ${FW_RULES_DIR}/${FW_INSTALLED}"
  install -D -m 0644 "${SRC}/${FW_UNIT}" "${SYSTEMD_DIR}/${FW_UNIT}" \
    || die "could not install ${SYSTEMD_DIR}/${FW_UNIT}"
  systemctl daemon-reload || die "systemctl daemon-reload failed"
  systemctl enable "${UNIT}" || die "systemctl enable ${UNIT} failed"
  # Start it now so its state is `active` before the next boot needs it. With
  # the address already held this returns at once; without it, it would wait,
  # so --no-block keeps an install on a host with no link from hanging.
  systemctl start --no-block "${UNIT}" || die "systemctl start ${UNIT} failed"
  printf 'installed %s and %s/%s; docker picks the ordering up at its next start\n' \
    "${UNIT}" "${DROPIN_DIR}" "${DROPIN}"
  printf 'installed %s and %s/%s (%s); not started here\n' \
    "${FW_UNIT}" "${FW_RULES_DIR}" "${FW_INSTALLED}" "$(systemctl is-active "${FW_UNIT}" 2>/dev/null)"
  install_invalid_rule
  confirm_swap
}

# The daemon-reload above has already applied the drop-in to what is running.
confirm_swap() {
  printf 'installed %s/%s:\n' "${SWAP_DIR}" "${SWAP_DROPIN}"
  check_swap_live
  ((FAILED == 0)) || die "${SWAP_DIR}/${SWAP_DROPIN} is installed but did not take effect"
}

# Enable the DOCKER-USER unit, start it now, and show the rule in place. Docker
# is already running, so unlike the waiter this takes effect at once.
install_invalid_rule() {
  systemctl enable "${INVALID_UNIT}" || die "systemctl enable ${INVALID_UNIT} failed"
  systemctl restart "${INVALID_UNIT}" || die "systemctl restart ${INVALID_UNIT} failed"
  # shellcheck disable=SC2086  # INVALID_RULE is several arguments on purpose
  iptables -w -C DOCKER-USER ${INVALID_RULE} \
    || die "${INVALID_UNIT} ran, but DOCKER-USER does not hold the INVALID rule"
  printf 'installed %s; DOCKER-USER now reads:\n' "${INVALID_UNIT}"
  iptables -w -S DOCKER-USER | sed 's/^/    /'
}

status() {
  if [[ "${PROFILE}" == wiki ]]; then
    printf 'swap, for every running container:\n'
    check_swap_live
    return
  fi
  systemctl --no-pager status "${INVALID_UNIT}" | head -5
  if ((EUID == 0)); then
    printf '\nDOCKER-USER, with packet counts:\n'
    iptables -w -L DOCKER-USER -v -n | sed 's/^/    /'
  fi
  printf '\nswap, for every running container:\n'
  check_swap_live
  [[ "${PROFILE}" == sensitive ]] && return
  printf '\n'
  systemctl --no-pager status "${FW_UNIT}" 2>/dev/null | head -5
  if ((EUID == 0)) && nft list table inet homelab_host >/dev/null 2>&1; then
    printf '\nhomelab_host, with its verdicts:\n'
    nft list table inet homelab_host | grep -E 'chain|log prefix|^[[:space:]]*(accept|drop)$' | sed 's/^/    /'
  fi
  printf '\n'
  systemctl --no-pager status "${UNIT}" | head -5
  printf '\ndocker.service, as loaded:\n'
  systemctl show docker.service -p DropInPaths -p After -p Wants \
    | sed 's/ /\n    /g' | grep -E "^(DropInPaths|After|Wants)=|${UNIT}|${DROPIN}"
  printf '\nthe chain docker waits on at boot:\n'
  systemd-analyze critical-chain docker.service --no-pager 2>/dev/null | sed -n '1,12p'
}

# Prove the ordering with systemd itself, without root and without touching
# the real docker. The committed waiter and drop-in are loaded into the
# caller's user manager under test names, in front of a stand-in docker unit,
# and started twice: once waiting for an address this host does not hold, when
# the stand-in's start job must sit `waiting` behind the waiter's `running`
# one, and once for the address it does hold, when both must finish.
# Everything is removed afterwards. Not a --self-test, because a CI runner has
# no user manager to ask.
prove_ordering() {
  local udir="${XDG_CONFIG_HOME:-${HOME}/.config}/systemd/user" held absent rc=0
  held="$(unit_address)"
  absent="192.0.2.1"   # TEST-NET-1: never assigned to a real interface
  [[ "$(systemctl --user is-system-running 2>/dev/null)" =~ ^(running|degraded)$ ]] \
    || die "no user systemd manager to prove the ordering in"
  [[ -e "${udir}/hl-proof-docker.service" ]] && die "${udir}/hl-proof-docker.service exists; remove the last proof first"
  mkdir -p "${udir}/hl-proof-docker.service.d"
  # shellcheck disable=SC2329  # invoked by the RETURN trap below
  cleanup_proof() {
    systemctl --user stop hl-proof-docker.service hl-proof-wait.service >/dev/null 2>&1
    command rm -f "${udir}/hl-proof-wait.service" "${udir}/hl-proof-docker.service" \
      "${udir}/hl-proof-docker.service.d/${DROPIN}"
    rmdir "${udir}/hl-proof-docker.service.d" 2>/dev/null
    systemctl --user daemon-reload
  }
  trap cleanup_proof RETURN
  # The stand-in docker: records when it ran.
  printf '[Service]\nType=oneshot\nRemainAfterExit=yes\nExecStart=/bin/true\n' \
    > "${udir}/hl-proof-docker.service"
  sed "s/${UNIT}/hl-proof-wait.service/g" "${SRC}/${DROPIN_DIR}/${DROPIN}" \
    > "${udir}/hl-proof-docker.service.d/${DROPIN}"

  local addr
  for addr in "${absent}" "${held}"; do
    systemctl --user stop hl-proof-docker.service hl-proof-wait.service >/dev/null 2>&1
    # The system-manager orderings (networkd, the real docker) mean nothing in
    # a user manager, so they are dropped; the ExecStart and the drop-in, which
    # are what is being proved, are the committed ones.
    sed -e "s/^Environment=HOMELAB_WAIT_ADDRESS=.*/Environment=HOMELAB_WAIT_ADDRESS=${addr}/" \
        -e '/^\(DefaultDependencies\|After\|Before\|Wants\)=/d' \
        "${SRC}/${UNIT}" > "${udir}/hl-proof-wait.service"
    systemctl --user daemon-reload
    systemctl --user start --no-block hl-proof-docker.service
    sleep 4
    printf '\n-- waiting for %s:\n' "${addr}"
    systemctl --user list-jobs --no-legend 2>/dev/null | grep hl-proof | sed 's/^/   job: /'
    local d w
    d="$(systemctl --user show hl-proof-docker.service -p ActiveState --value)"
    w="$(systemctl --user show hl-proof-wait.service -p ActiveState --value)"
    printf '   stand-in docker: %s, waiter: %s\n' "${d}" "${w}"
    if [[ "${addr}" == "${absent}" ]]; then
      if [[ "${d}" == inactive && "${w}" == activating ]]; then
        pass "with ${addr} absent, docker's start job is held behind the waiter"
      else
        fail "with ${addr} absent, docker is ${d} and the waiter ${w}"; rc=1
      fi
    else
      if [[ "${d}" == active && "${w}" == active ]]; then
        pass "with ${addr} held, the waiter finishes and docker starts"
      else
        fail "with ${addr} held, docker is ${d} and the waiter ${w}"; rc=1
      fi
    fi
  done
  printf '\n-- the stand-in docker as systemd loaded it:\n'
  systemctl --user show hl-proof-docker.service -p After -p Wants -p DropInPaths \
    | sed "s|${HOME}|~|g; s/^/   /"
  return "${rc}"
}

# Prove the swap cap with systemd itself, without root and without touching a
# container. A throwaway scope in the caller's user manager gets a 0 written
# straight into its cgroup, as runc does. A reload must lose it, which is the
# fault, and with the committed drop-in a reload must bring it back. Everything
# is removed afterwards. Not a --self-test, for prove_ordering's reason.
prove_swap() {
  local udir="${XDG_CONFIG_HOME:-${HOME}/.config}/systemd/user/hl-proof-.scope.d"
  local scope=hl-proof-swap.scope group file got rc=0
  [[ "$(systemctl --user is-system-running 2>/dev/null)" =~ ^(running|degraded)$ ]] \
    || die "no user systemd manager to prove the swap cap in"
  [[ -e "${udir}" ]] && die "${udir} exists; remove the last proof first"
  # shellcheck disable=SC2329  # invoked by the RETURN trap below
  cleanup_swap_proof() {
    systemctl --user stop "${scope}" >/dev/null 2>&1
    command rm -f "${udir}/${SWAP_DROPIN}"
    rmdir "${udir}" 2>/dev/null
    systemctl --user daemon-reload
  }
  trap cleanup_swap_proof RETURN
  systemd-run --user --scope --quiet --unit="${scope}" -p MemoryMax=64M -p Delegate=yes \
    sleep 60 >/dev/null 2>&1 &
  sleep 2
  group="$(systemctl --user show "${scope}" -p ControlGroup --value)"
  file="/sys/fs/cgroup${group}/memory.swap.max"
  if [[ -z "${group}" || ! -w "${file}" ]]; then
    fail "the throwaway scope did not start, or its memory.swap.max cannot be written"
    return 1
  fi

  echo 0 > "${file}"
  systemctl --user daemon-reload
  got="$(cat "${file}")"
  if [[ "${got}" == max ]]; then
    pass "without the drop-in, a reload turns runc's 0 into max"
  else
    fail "without the drop-in, a reload left ${got}, not max: systemd or runc may have fixed this"; rc=1
  fi

  install -D -m 0644 "${SRC}/${SWAP_DIR}/${SWAP_DROPIN}" "${udir}/${SWAP_DROPIN}"
  systemctl --user daemon-reload
  got="$(cat "${file}")"
  if [[ "${got}" == 0 ]]; then
    pass "with the drop-in, a reload sets it back to 0"
  else
    fail "with the drop-in, a reload left ${got}, not 0"; rc=1
  fi
  return "${rc}"
}

ACTION="${1:-}"
shift || true
case "${1:-}" in
  --profile)
    [[ "${2:-}" == sensitive || "${2:-}" == wiki ]] || die "--profile takes sensitive or wiki"
    PROFILE="$2" ;;
  '') ;;
  *) die "unknown argument: $1" ;;
esac

case "${ACTION}" in
  --check)   check; exit "${FAILED}" ;;
  --prove-ordering) prove_ordering; exit $? ;;
  --prove-swap) prove_swap; exit $? ;;
  --install) install_units ;;
  --status)  status ;;
  *) sed -n '/^#   scripts/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,3\}//'; exit 2 ;;
esac
