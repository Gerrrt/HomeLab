#!/usr/bin/env bash
#
# The schedule: what runs, how often, and how stale each proof may get (#77).
#
# WHY THE TABLE IS HERE AND NOT IN THE ALERT RULES
#
# JOBS below is the only place a cadence or a threshold is written down.
# --install writes it out as homelab_job_max_age_seconds, one sample per job,
# into the same textfile directory run-scheduled.sh writes outcomes to. The
# alert rules then JOIN against that series instead of naming jobs themselves,
# which is what lets stacks/observability/prometheus/rules/backup.rules.yaml
# cover every job in the tables below with a few rules, and cover a new one
# with no edit at all.
#
# It is also what replaces absent(). "Declared but never ran" is
# `max_age unless on(homelab_job) last_success` — a statement about the table,
# not about a hardcoded list of names that would silently stop growing.
#
# WHY --require-all EXISTS
#
# A local run may honestly skip a check it cannot reach. CI may not: a check
# skipped there is one nobody will ever run. Same contract, same flag name and
# the same reasoning as scripts/lint.sh, which is where this came from.
#
# Two skips deliberately survive it, and both are the same shape: a check that
# only means anything on the deployment host. `systemd-analyze verify` resolves
# ExecStart= against the real filesystem, so from a runner or a worktree every
# unit reports a missing wrapper; and the installed-timer check asks systemd
# what is enabled, which off that host is correctly nothing. Escalating either
# would fail CI for being CI. Both go through skip_offhost() and every other
# skip goes through skip().
#
# WHY --check EXISTS AND WHAT IT ASSERTS
#
# The table and the .timer files are two copies of the same schedule, and this
# repository has been bitten before by two copies of one fact (#68, the amtool
# route assertions). --check derives each timer's real period from
# `systemd-analyze calendar` and asserts the declared max_age is at least twice
# it, so a cadence changed in one place and not the other fails `make validate`
# rather than quietly alerting every week.
#
# There is a THIRD copy, and it is the one that actually bit: what systemd has
# enabled. `check-versions` sat in the table with a correct unit file from #292
# and was never installed, so it simply never ran and no alert could say so —
# max_age is written by --install, so the rule for "declared but never ran" had
# no series to fire on either. Check 6 compares the table against
# `systemctl is-enabled` on the deployment host (#339), and the other way
# round: a homelab-*.timer installed there that no row names any more fails,
# with the commands that remove it. --install never removes one itself.
#
# It also asserts that every ExecStart= goes through run-scheduled.sh. That is
# what guarantees a scheduled job records its outcome — and it is the mitigation
# for a real gap: scripts/check_image_pins.py scans the Makefile, scripts/*.sh,
# the workflows and Markdown fences, but NOT systemd units, so an
# `ExecStart=/usr/bin/docker run alpine ...` would sail past every check in this
# repository. Extending that checker is the wrong fix, because its parser is
# bash-shaped and a unit file is not bash. Forbidding units from invoking
# anything but the wrapper closes the same hole from the other side.
#
# Known limit, stated rather than engineered away: a unit could still reach
# docker THROUGH the wrapper by naming a make target that does. Every such
# target already resolves its image via scripts/image-for.sh, which
# check_image_pins.py does enforce.
#
# WHY THERE ARE TWO PROFILES
#
# `estate` is the monitoring host's schedule: systemd/*, robo's checkout, the
# JOBS table. `sensitive` is trinity's (#404 step 9): systemd/sensitive/*, the
# checkout of whoever built that host, the SENSITIVE_JOBS table. Two hosts, two
# textfile directories, two declaration files — and one set of alert rules,
# because every rule joins on(homelab_job) and a job name appears in exactly
# one table. --check always checks both, so neither table can drift from its
# units unnoticed; --install, --uninstall and --list act on the one named.
#
# Usage:
#   scripts/install-timers.sh --check [--skips-file <path>]   assert the schedule is coherent (offline, no privilege)
#   scripts/install-timers.sh --check --require-all           the same, with a skip counted as a failure (CI)
#   scripts/install-timers.sh --install [--no-run]            install and enable the timers (needs root)
#   scripts/install-timers.sh --uninstall                     stop, disable and remove them (needs root)
#   scripts/install-timers.sh --list                          print the table
#   scripts/install-timers.sh --self-test                     run the orphan check on fixtures (no systemd)
#   --profile estate|sensitive                                which host's schedule (default estate)

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UNIT_DIR="${REPO_ROOT}/systemd"
SYSTEMD_DIR="${SYSTEMD_DIR:-/etc/systemd/system}"
TEXTFILE_DIR="${TEXTFILE_DIR:-/var/lib/node_exporter/textfile_collector}"

# The path the committed units carry. --install refuses to run anywhere else,
# because the units hardcode absolute paths and installing from a throwaway
# checkout would point every timer at a directory that gets deleted.
DEPLOY_ROOT="/home/robo/code/Gerrrt/HomeLab"

# ---------------------------------------------------------------------------
# The schedule
# ---------------------------------------------------------------------------
#
# max_age is how stale a job's last success may get before it is a finding. It
# is at least twice the period, never once: a threshold equal to
# the period fires on every run that slips past its jitter window, whereas twice
# tolerates one missed run and not two. That is the smallest window that
# distinguishes unlucky from broken.
#
# A row whose unit is "-" is a deadline declared for a human, with no timer:
# a timer for a job that needs someone to mount removable media would be a lie.
#
# verify-ca-key-backup is one (#496): a human proof of the estate CA's private
# key against an offline copy, ninety days, and CaKeyBackupUnproven reading it.
# ca-key-state is the daily writer that makes its series exist at all.
#
# The age-key proof is not one any more. verify-key-backup and
# verify-key-backup-sensitive were rows here until ADR-0120 dropped the
# deadline; `make secrets-verify-backup` still works when someone wants to
# check a copy, but nothing waits for it and nothing nags.
#
# offsite-copy is the other of that shape, and it is not a key (ADR-0048): the
# newest set of each kind is carried onto the medium that holds the second age
# recipient, ninety days. backup-offsite.sh refuses a destination on this
# host's own filesystem, on RAM, or under /tmp and its neighbours — for the
# reason the CA proof refuses the live key — and
# OffsiteCopyStale reads its job series directly — one copy of record, so one
# series is the honest count.
#
# recipient-state writes key-recipients.prom daily (#400): which age recipients
# can open the secrets, and when each was last proved, carrying every existing
# proof forward and setting none. No alert reads it since ADR-0120; it stays
# because remove-recipient.sh and the runbooks read the recipient list from it.
#
# Not every row is exactly two. verify-backups, backup-firewall and
# backup-switch are daily at three times their period, the four 15-minute
# collectors (gateway-state, pf-hygiene, silence-state, port-state) at six, and
# the two hourly rows, converge and converge-sensitive, at three. converge's
# reason is this: it shares the `backups` lock with the
# backup jobs, so a run that collides with the weekly archive can legitimately
# spend its whole 900s lock wait and then be an hour late; twice the period
# would alert on that, and being late for a reason is not the finding.
#
# restore-drill has had no timer since ADR-0206: it decrypts, and the key that
# opens the sets is the operator's, so it runs with the operator there. Its row
# is a human job's, like offsite-copy's: nothing to install, seventy days kept
# as its max_age. RestoreDrillMissed (backup.rules.yaml) reads the drill's own
# textfile and fires at 36 days, which is the monthly promise ADR-0176 makes,
# and is the reminder now that no timer is.
#
# phoenix-drill is the fourth (ADR-0156): the quarterly rebuild of the lab
# domain from the repository, run by a person on phoenix and recorded here by
# `make phoenix-drill-record` once its As-run row is on main. A hundred days,
# a quarter and a little more, so a skipped quarter raises ScheduledJobStale.
#
#     job                unit prefix                max_age  make target
JOBS=(
  "converge          homelab-converge             10800  converge"
  "backup-volumes    homelab-backup-volumes     1209600  backup"
  "backup-nas        homelab-backup-nas         1209600  backup-nas"
  "backup-wiki       homelab-backup-wiki         172800  backup-wiki"
  "verify-backups    homelab-verify-backups      259200  verify-backups"
  "backup-firewall   homelab-backup-firewall     259200  backup-firewall"
  "backup-switch     homelab-backup-switch       259200  backup-switch"
  "snmp-verify       homelab-snmp-verify        1209600  snmp-verify"
  "check-versions    homelab-check-versions     1209600  check-versions"
  "dashboards-drift  homelab-dashboards-drift    172800  dashboards-export"
  "loki-coverage     homelab-loki-coverage       172800  check-loki-coverage"
  "patch-state       homelab-patch-state         172800  patch-state"
  "firewall-claims   homelab-firewall-claims     172800  check-firewall"
  "network-inventory homelab-network-inventory   172800  check-network-inventory"
  "smart-state       homelab-smart-state         172800  smart-state"
  "smart-state-remote homelab-smart-state-remote 172800  smart-state-remote"
  "pkg-state         homelab-pkg-state           172800  pkg-state"
  "recipient-state   homelab-recipient-state     172800  recipient-state"
  "ca-key-state      homelab-ca-key-state        172800  ca-key-state"
  "gateway-state     homelab-gateway-state         5400  gateway-state"
  "pf-hygiene        homelab-pf-hygiene            5400  pf-hygiene-state"
  "silence-state     homelab-silence-state         5400  silence-state"
  "port-state        homelab-port-state            5400  port-state"
  "prune-images      homelab-prune-images       1209600  prune-images"
  "workflow-state    homelab-workflow-state      172800  workflow-state"
  "restore-drill     -                          6048000  restore-drill"
  "verify-ca-key-backup -                       7776000  certs-verify-backup"
  "offsite-copy      -                          7776000  backup-offsite"
  "phoenix-drill     -                          8640000  phoenix-drill-record"
)

# trinity's schedule (#404 step 9). Two backup rows: the nightly backup of the
# sensitive tier's volumes, which also copies each set to oracle (#535), and
# the nightly copy of Immich's library, which no volume set can hold
# (ADR-0064). Two days each, twice the daily period, for the same reason as
# every row above. And the hourly convergence of the tier onto main (#533),
# three hours for the reason the estate's converge row gives.
# converge-sensitive, not converge: the job name is what keeps the alert joins
# one-to-one across hosts, so it must not reuse a name from JOBS — check 8
# below asserts that. And the nightly re-verification
# of both kinds of set, here and on oracle (#856): verify-backups-sensitive,
# two days for the same reason as the backups it re-reads. And the daily SMART
# read of trinity's own disks, smart-state-sensitive, two days like the
# estate's smart-state; its unit says why it is not `make smart-state`. There
# is no age-key proof row here either (ADR-0120), and no household-copy or
# household-proof row since ADR-0122 dropped the household copy.
#
# The units under systemd/sensitive/ carry @DEPLOY_ROOT@, @RUN_USER@,
# @RUN_GROUP@ and @RUN_HOME@ rather than a name, because the build runbook
# writes trinity's operator as <you>. render_unit() fills them in.
SENSITIVE_UNIT_DIR="${REPO_ROOT}/systemd/sensitive"
SENSITIVE_PLACEHOLDER="@DEPLOY_ROOT@"
SENSITIVE_JOBS=(
  "backup-sensitive  homelab-backup-sensitive    172800  backup"
  "backup-library    homelab-backup-library      172800  backup-library"
  "converge-sensitive homelab-converge-sensitive 10800  converge"
  "verify-backups-sensitive homelab-verify-backups-sensitive 172800 verify-backups"
  "smart-state-sensitive homelab-smart-state-sensitive 172800 smart-state-sensitive"
)

# The agent units trinity also runs, from systemd/agent/. They are not rows
# above: install-agent-collectors.sh installs them, one by one with --only
# (docs/runbooks/build-the-sensitive-tier-host.md section 9), and they do not run
# through run-scheduled.sh. Listed so the orphan check knows them; without it,
# --check told the operator to delete two timers trinity needs. Named, rather
# than everything in systemd/agent/, because the agent homelab-smart-state must
# still be reported here: it and smart-state-sensitive write the same .prom.
SENSITIVE_AGENT_UNITS=(
  homelab-patch-state
  homelab-prune-images
)

die()  { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
info() { printf '\033[0;34m--\033[0m %s\n' "$*"; }
warn() { printf '\033[0;33mwarning:\033[0m %s\n' "$*" >&2; }
green(){ printf '\033[0;32m%s\033[0m\n' "$*"; }

FAILED=0
pass() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
fail() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; FAILED=1; }
skip() {
  printf '\033[0;33m  SKIP\033[0m %s\n' "$*"
  [[ -n "${SKIPS_FILE}" ]] && printf '%s\n' "$*" >> "${SKIPS_FILE}"
  # Under --require-all a skip is a failure, because a check skipped in CI is
  # one nobody will ever run. Same contract as scripts/lint.sh.
  ((REQUIRE_ALL)) && { printf '\033[0;31m  FAIL\033[0m %s (skipped under --require-all)\n' "$*"; FAILED=1; }
  return 0
}
# A skip that is CORRECT everywhere except the deployment host, and so must not
# become a failure under --require-all.
#
# There are two, both checks that can only mean something on the deployment
# host. systemd-analyze verify resolves ExecStart against the real filesystem,
# so from a CI runner or a worktree every unit reports a missing wrapper. And
# check 6 asks systemd which timers are enabled, which anywhere but that host is
# correctly none — a CI runner failing because it has not installed the
# monitoring host's timers would be nonsense. Escalating either would make CI
# fail for being CI. Every other skip here means a tool was unreachable, which
# in CI is a check nobody runs.
skip_offhost() {
  printf '\033[0;33m  SKIP\033[0m %s\n' "$*"
  [[ -n "${SKIPS_FILE}" ]] && printf '%s\n' "$*" >> "${SKIPS_FILE}"
  return 0
}

usage() { sed -n '/^# Usage:/,/^$/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

MODE=""
SKIPS_FILE=""
RUN_ONCE=1
REQUIRE_ALL=0
PROFILE=estate
while (($#)); do
  case "$1" in
    --profile)    PROFILE="${2:-}"; shift ;;
    --check)      MODE=check ;;
    --install)    MODE=install ;;
    --uninstall)  MODE=uninstall ;;
    --list)       MODE=list ;;
    --self-test)  MODE=self-test ;;
    --no-run)     RUN_ONCE=0 ;;
    --skips-file) SKIPS_FILE="${2:-}"; shift ;;
    --require-all) REQUIRE_ALL=1 ;;
    -h|--help)    usage; exit 0 ;;
    *) usage >&2; die "unknown argument: $1" ;;
  esac
  shift
done
[[ -n "${MODE}" ]] || { usage >&2; die "pick a mode"; }
[[ "${PROFILE}" == estate || "${PROFILE}" == sensitive ]] \
  || die "--profile must be estate or sensitive, not '${PROFILE}'"

# Fields of one JOBS row, by name, so callers never index into the string.
job_name()   { awk '{print $1}' <<<"$1"; }
job_unit()   { awk '{print $2}' <<<"$1"; }
job_maxage() { awk '{print $3}' <<<"$1"; }
job_target() { awk '{print $4}' <<<"$1"; }

# Point UNIT_DIR, DEPLOY_ROOT and JOBS at one profile. The estate's values are
# kept aside first so --check can switch back and forth.
ESTATE_UNIT_DIR="${UNIT_DIR}"
ESTATE_DEPLOY_ROOT="${DEPLOY_ROOT}"
ESTATE_JOBS=("${JOBS[@]}")
use_profile() {
  case "$1" in
    estate)
      UNIT_DIR="${ESTATE_UNIT_DIR}"; DEPLOY_ROOT="${ESTATE_DEPLOY_ROOT}"
      JOBS=("${ESTATE_JOBS[@]}") ;;
    sensitive)
      UNIT_DIR="${SENSITIVE_UNIT_DIR}"; DEPLOY_ROOT="${SENSITIVE_PLACEHOLDER}"
      JOBS=("${SENSITIVE_JOBS[@]}") ;;
  esac
}

# Fill a sensitive-profile unit's @...@ tokens. The one place they are named.
render_unit() {
  local src="$1" dst="$2" root="$3" user="$4" group="$5" home="$6"
  sed -e "s|@DEPLOY_ROOT@|${root}|g" -e "s|@RUN_USER@|${user}|g" \
      -e "s|@RUN_GROUP@|${group}|g" -e "s|@RUN_HOME@|${home}|g" "${src}" > "${dst}"
}

# Whether this checkout is the one serving the sensitive tier: a container is
# running whose compose working directory is this checkout's stacks/sensitive.
# A path test alone cannot tell, because robo's checkout on the monitoring host
# is also ~/code/Gerrrt/HomeLab — and a laptop's may be too. `docker compose ps`
# cannot either: a worktree shares the project name, and without rendered
# secrets it will not parse the file at all.
sensitive_served_here() {
  command -v docker >/dev/null 2>&1 || return 1
  docker ps -q \
    --filter "label=com.docker.compose.project.working_dir=${REPO_ROOT}/stacks/sensitive" 2>/dev/null \
    | grep . >/dev/null
}

# The homelab-*.timer units installed in SYSTEMD_DIR that the given profile does
# not expect, one per line: no row of its table names them and, on trinity,
# neither does SENSITIVE_AGENT_UNITS. --install and --uninstall walk the table, so a row
# that leaves it leaves its installed units behind, still enabled:
# homelab-restore-drill.timer was installed, then dropped with its row's unit
# by ADR-0206, and nothing disabled it. Checks 6 and 6b report these rather than
# --install removing them, since a unit the table does not know about is not
# one this script can be sure it put there.
orphan_timers() {
  local expected=() f unit row name known
  case "$1" in
    estate)    for row in "${ESTATE_JOBS[@]}"; do expected+=("$(job_unit "${row}")"); done ;;
    sensitive) for row in "${SENSITIVE_JOBS[@]}"; do expected+=("$(job_unit "${row}")"); done
               expected+=("${SENSITIVE_AGENT_UNITS[@]}") ;;
    *) die "orphan_timers: no such profile '$1'" ;;
  esac
  for f in "${SYSTEMD_DIR}"/homelab-*.timer; do
    [[ -e "${f}" ]] || continue
    unit="$(basename "${f}" .timer)"
    known=0
    for name in "${expected[@]}"; do
      [[ "${name}" == "${unit}" ]] && { known=1; break; }
    done
    ((known)) || printf '%s\n' "${unit}"
  done
}

# Fail for each of them, with the commands that take one away by hand.
report_orphans() {
  local table="$1" unit
  local orphans=()
  while IFS= read -r unit; do orphans+=("${unit}"); done < <(orphan_timers "${table}")
  if ((${#orphans[@]} == 0)); then
    pass "no installed homelab timer is missing from the ${table} table"
    return
  fi
  fail "installed here but in no row of the ${table} table: ${orphans[*]/%/.timer}"
  printf '        The table no longer schedules them, so nothing re-installs or\n'
  printf '        watches them, but systemd still runs them. If the row was removed\n'
  printf '        on purpose, take each away by hand:\n'
  for unit in "${orphans[@]}"; do
    printf '          sudo systemctl disable --now %s.timer\n' "${unit}"
    printf '          sudo rm -f %s/%s.timer %s/%s.service\n' \
      "${SYSTEMD_DIR}" "${unit}" "${SYSTEMD_DIR}" "${unit}"
  done
  printf '          sudo systemctl daemon-reload\n'
}

# ---------------------------------------------------------------------------
# self-test
# ---------------------------------------------------------------------------
#
# Only the orphan check. Checks 6 and 6b reach it on a deployment host alone, so
# CI and a worktree skip it, and nothing else would see it go wrong.
if [[ "${MODE}" == self-test ]]; then
  SYSTEMD_DIR="$(mktemp -d)" || die "mktemp failed"
  trap 'rm -rf "${SYSTEMD_DIR}"' EXIT

  # expect_orphans <what> <profile> <want, space separated> <installed unit>...
  expect_orphans() {
    local what="$1" profile="$2" want="$3" got u
    shift 3
    rm -f "${SYSTEMD_DIR}"/*.timer
    for u in "$@"; do : > "${SYSTEMD_DIR}/${u}.timer"; done
    got="$(orphan_timers "${profile}" | paste -sd' ' -)"
    if [[ "${got}" == "${want}" ]]; then
      pass "${what}"
    else
      fail "${what}: wanted '${want}', got '${got}'"
    fi
  }

  sensitive_units=()
  for row in "${SENSITIVE_JOBS[@]}"; do sensitive_units+=("$(job_unit "${row}")"); done

  expect_orphans "trinity as its runbook builds it has no orphan" sensitive "" \
    "${sensitive_units[@]}" homelab-patch-state homelab-prune-images
  expect_orphans "the agent smart-state on trinity is an orphan" sensitive \
    "homelab-smart-state" homelab-smart-state homelab-smart-state-sensitive
  expect_orphans "a timer whose row was dropped is an orphan on trinity" sensitive \
    "homelab-household-copy" homelab-household-copy homelab-patch-state
  expect_orphans "a timer whose row was dropped is an orphan on the estate" estate \
    "homelab-restore-drill" homelab-restore-drill homelab-patch-state homelab-prune-images
  expect_orphans "an agent-only timer is an orphan on the estate" estate \
    "homelab-zeek-mirror" homelab-zeek-mirror homelab-converge
  expect_orphans "a host with no timers has no orphan" sensitive ""
  exit "${FAILED}"
fi

# ---------------------------------------------------------------------------
# list
# ---------------------------------------------------------------------------
if [[ "${MODE}" == list ]]; then
  use_profile "${PROFILE}"
  printf '%-18s %-26s %10s  %s\n' job unit max_age target
  for row in "${JOBS[@]}"; do
    printf '%-18s %-26s %10s  %s\n' \
      "$(job_name "${row}")" "$(job_unit "${row}")" "$(job_maxage "${row}")" "$(job_target "${row}")"
  done
  exit 0
fi

# ---------------------------------------------------------------------------
# check
# ---------------------------------------------------------------------------
if [[ "${MODE}" == check ]]; then
  # Checks 1-4 are about the repository alone, so they run for both
  # profiles everywhere: a sensitive unit that drifts from its row fails CI
  # exactly as an estate one does.
  for check_profile in estate sensitive; do
    use_profile "${check_profile}"
    # 1. Every unit named in the table exists, as a pair.
    for row in "${JOBS[@]}"; do
      unit="$(job_unit "${row}")"
      [[ "${unit}" == "-" ]] && continue
      for kind in service timer; do
        [[ -f "${UNIT_DIR}/${unit}.${kind}" ]] \
          || fail "${unit}.${kind} is named in the ${check_profile} table but missing from ${UNIT_DIR#"${REPO_ROOT}"/}/"
      done
    done

    # 2. Every unit file on disk is named in the table. Catches the reverse
    #    drift: a unit added to systemd/ with no threshold declared for it would
    #    run on a timer with nothing watching whether it stopped.
    for f in "${UNIT_DIR}"/*.service "${UNIT_DIR}"/*.timer; do
      [[ -e "${f}" ]] || continue
      base="$(basename "${f}")"; base="${base%.*}"
      grep -qE "(^| )${base}( |$)" <<<"${JOBS[*]}" \
        || fail "$(basename "${f}") is not in the ${check_profile} table in $(basename "${BASH_SOURCE[0]}")"
    done

    # 3. Every ExecStart goes through the wrapper, names its job correctly, and
    #    calls a make target that exists.
    for row in "${JOBS[@]}"; do
      unit="$(job_unit "${row}")"; name="$(job_name "${row}")"; target="$(job_target "${row}")"
      if [[ "${unit}" != "-" ]]; then
        svc="${UNIT_DIR}/${unit}.service"
        [[ -f "${svc}" ]] || continue
        exec_line="$(grep -m1 '^ExecStart=' "${svc}" || true)"
        [[ "${exec_line}" == "ExecStart=${DEPLOY_ROOT}/scripts/run-scheduled.sh "* ]] \
          || fail "${unit}.service ExecStart does not start with ${DEPLOY_ROOT}/scripts/run-scheduled.sh"
        [[ "${exec_line}" == *"--job ${name} "* ]] \
          || fail "${unit}.service does not pass --job ${name}"
        grep -q "^WorkingDirectory=${DEPLOY_ROOT}\$" "${svc}" \
          || fail "${unit}.service WorkingDirectory is not ${DEPLOY_ROOT}"
      fi
      grep -qE "^${target}:" "${REPO_ROOT}/Makefile" \
        || fail "${name} names make target '${target}', which is not in the Makefile"
    done

    # 4. The declared threshold is at least twice the timer's real period.
    #
    #    Derived from the calendar expression rather than from a second copy of
    #    the cadence: the two consecutive elapses systemd itself computes ARE the
    #    period, so a schedule edited in the .timer and not here cannot pass.
    if command -v systemd-analyze >/dev/null 2>&1; then
      for row in "${JOBS[@]}"; do
        unit="$(job_unit "${row}")"; name="$(job_name "${row}")"; maxage="$(job_maxage "${row}")"
        if [[ "${unit}" == "-" ]]; then
          pass "${name}: no timer, ${maxage}s deadline declared for the human"
          continue
        fi
        timer="${UNIT_DIR}/${unit}.timer"
        [[ -f "${timer}" ]] || continue
        cal="$(grep -m1 '^OnCalendar=' "${timer}" | cut -d= -f2-)"
        readarray -t elapses < <(
          systemd-analyze calendar --iterations=2 "${cal}" 2>/dev/null \
            | sed -n 's/^ *\(Next elapse\|Iteration #2\): *//p'
        )
        if ((${#elapses[@]} < 2)); then
          skip "${name}: could not derive a period from '${cal}'"
          continue
        fi
        first="$(date -d "${elapses[0]}" +%s 2>/dev/null || true)"
        second="$(date -d "${elapses[1]}" +%s 2>/dev/null || true)"
        if [[ -z "${first}" || -z "${second}" ]]; then
          skip "${name}: could not parse the elapse times for '${cal}'"
          continue
        fi
        period=$((second - first))
        if ((maxage >= 2 * period)); then
          pass "${name}: ${cal} every ${period}s, alerts at ${maxage}s"
        else
          fail "${name}: max_age ${maxage}s is less than twice the ${period}s period of '${cal}' — one late run would alert"
        fi
      done
    else
      skip "systemd-analyze not installed — cadence vs threshold unchecked"
    fi
  done
  use_profile estate

  # 4b. Every agent unit the orphan check lets by on trinity is still one
  #     install-agent-collectors.sh could have put there.
  for unit in "${SENSITIVE_AGENT_UNITS[@]}"; do
    for kind in service timer; do
      [[ -f "${REPO_ROOT}/systemd/agent/${unit}.${kind}" ]] \
        || fail "${unit}.${kind} is in SENSITIVE_AGENT_UNITS but missing from systemd/agent/"
    done
  done

  # 5. Unit syntax. systemd-analyze verify resolves ExecStart against the real
  #    filesystem, so it only means anything from the deployment checkout; from
  #    a worktree or a CI runner every unit would report a missing wrapper.
  if ! command -v systemd-analyze >/dev/null 2>&1; then
    skip "systemd-analyze not installed — unit syntax unchecked"
  elif [[ "${REPO_ROOT}" != "${DEPLOY_ROOT}" ]]; then
    skip_offhost "not the deployment checkout — unit syntax unchecked (ExecStart would not resolve)"
  elif systemd-analyze verify "${UNIT_DIR}"/*.service "${UNIT_DIR}"/*.timer 2>&1; then
    pass "systemd-analyze verify"
  else
    fail "systemd-analyze verify"
  fi

  # 5b. The sensitive units, rendered against THIS checkout and user. They name
  #     no fixed path, so unlike the estate's they can be verified anywhere —
  #     including CI, which is the point: the only copy that reaches trinity is
  #     the rendered one.
  if command -v systemd-analyze >/dev/null 2>&1; then
    render_dir="$(mktemp -d)"
    for f in "${SENSITIVE_UNIT_DIR}"/*.service "${SENSITIVE_UNIT_DIR}"/*.timer; do
      [[ -e "${f}" ]] || continue
      render_unit "${f}" "${render_dir}/$(basename "${f}")" \
        "${REPO_ROOT}" "$(id -un)" "$(id -gn)" "${HOME}"
    done
    if grep -q '@[A-Z_]*@' "${render_dir}"/* 2>/dev/null; then
      fail "a sensitive unit carries a token render_unit() does not fill: $(grep -ho '@[A-Z_]*@' "${render_dir}"/* | sort -u | tr '\n' ' ')"
    elif systemd-analyze verify "${render_dir}"/*.service "${render_dir}"/*.timer 2>&1 \
        | grep -v '^/usr/lib/systemd/\|^/etc/systemd/'; (( PIPESTATUS[0] == 0 )); then
      pass "systemd-analyze verify (sensitive, rendered)"
    else
      fail "systemd-analyze verify (sensitive, rendered)"
    fi
    rm -rf "${render_dir}"
  fi

  # 6. That every declared timer is actually ENABLED on this host.
  #
  #    Checks 1-5 compare the table against the .timer FILES, which is two
  #    copies of one fact. This is the third copy, and it is the one nobody was
  #    comparing: what systemd actually has. `check-versions` sat in the table
  #    with a correct unit file from #292 until 2026-09-06 and was never
  #    installed, so the weekly documented-versions check had simply never run
  #    (#339).
  #
  #    Nothing else could see that state. ScheduledJobNeverRan is exactly the
  #    rule for "declared but never ran" —
  #
  #      homelab_job_max_age_seconds
  #        unless on(homelab_job) homelab_job_last_success_timestamp_seconds
  #
  #    — and it cannot fire here, because max_age is written by --install. A job
  #    added to the table and never installed has NEITHER series, both sides of
  #    the `unless` are empty, and there is nothing to alert on. The alerting is
  #    keyed on the installed state while the table is what a pull request
  #    reviews, so a row merges green and the job does not exist.
  #
  #    Read-only: `systemctl is-enabled` queries and changes nothing, so this
  #    stays safe inside `make validate`. It can only mean something on the
  #    deployment checkout — anywhere else the units are not installed and are
  #    not supposed to be — so elsewhere it goes through skip_offhost() for the
  #    same reason check 5 does. On the monitoring host it turns "somebody
  #    forgot to run install-timers" from invisible into a failed validate,
  #    which is where that failure belongs.
  if ! command -v systemctl >/dev/null 2>&1; then
    skip "systemctl not found — installed timers unchecked"
  elif [[ "${REPO_ROOT}" != "${DEPLOY_ROOT}" ]]; then
    skip_offhost "not the deployment checkout — installed timers unchecked (they are not installed here, and should not be)"
  else
    missing=()
    stale=()
    for row in "${JOBS[@]}"; do
      unit="$(job_unit "${row}")"
      # A "-" unit is a deadline declared for a human (verify-ca-key-backup,
      # offsite-copy, restore-drill). Nothing to install, nothing to check.
      [[ "${unit}" == "-" ]] && continue
      state="$(systemctl is-enabled "${unit}.timer" 2>/dev/null || true)"
      case "${state}" in
        enabled | enabled-runtime | static | indirect | generated) ;;
        *) missing+=("$(job_name "${row}") (${unit}.timer: ${state:-not installed})") ;;
      esac
      # Enabled is not the same as current. --install COPIES the units, so a
      # merged change to an OnCalendar= or an ExecStart= reached this host
      # only when someone ran it again, and nothing said it had not (#1422).
      for kind in service timer; do
        cmp -s "${UNIT_DIR}/${unit}.${kind}" "${SYSTEMD_DIR}/${unit}.${kind}" \
          || stale+=("${unit}.${kind}")
      done
    done
    if ((${#missing[@]} == 0)); then
      pass "every declared timer is enabled on this host"
    else
      fail "declared in the table but not enabled here: ${missing[*]}"
      printf '        These jobs do not run and nothing alerts on them — max_age is\n'
      printf '        written by --install, so ScheduledJobNeverRan has no series to\n'
      printf '        fire on either. Fix with: sudo %s --install\n' "$0"
    fi
    if ((${#stale[@]} == 0)); then
      pass "every installed unit matches systemd/"
    else
      fail "installed but not as committed: ${stale[*]}"
      printf '        systemd is running an older copy. Fix with: sudo %s --install\n' "$0"
    fi
    report_orphans estate
  fi

  # 6b. The same question on trinity. "The deployment checkout" there is the
  #     one the sensitive stack is running from, since the path is <you>'s.
  if ! command -v systemctl >/dev/null 2>&1; then
    skip "systemctl not found — installed sensitive timers unchecked"
  elif ! sensitive_served_here; then
    skip_offhost "the sensitive stack is not served from this checkout — its timers are not this host's"
  else
    missing=()
    stale=()
    # What --install would write, rendered the way it renders: this checkout,
    # and the user who owns it, which is who runs this check on trinity.
    want_dir="$(mktemp -d)"
    run_user="$(id -un)"
    run_home="$(getent passwd "${run_user}" | cut -d: -f6)"
    for row in "${SENSITIVE_JOBS[@]}"; do
      unit="$(job_unit "${row}")"
      # A "-" unit is a deadline declared for a human, as on the estate's
      # side: no timer to be enabled. trinity has none since ADR-0122.
      [[ "${unit}" == "-" ]] && continue
      state="$(systemctl is-enabled "${unit}.timer" 2>/dev/null || true)"
      case "${state}" in
        enabled | enabled-runtime | static | indirect | generated) ;;
        *) missing+=("$(job_name "${row}") (${unit}.timer: ${state:-not installed})") ;;
      esac
      for kind in service timer; do
        render_unit "${SENSITIVE_UNIT_DIR}/${unit}.${kind}" "${want_dir}/${unit}.${kind}" \
          "${REPO_ROOT}" "${run_user}" "$(id -gn "${run_user}")" "${run_home}"
        cmp -s "${want_dir}/${unit}.${kind}" "${SYSTEMD_DIR}/${unit}.${kind}" \
          || stale+=("${unit}.${kind}")
      done
    done
    rm -rf "${want_dir}"
    if ((${#missing[@]} == 0)); then
      pass "every sensitive timer is enabled on this host"
    else
      fail "the sensitive stack runs here but these are not enabled: ${missing[*]}"
      printf '        Fix with: make install-timers PROFILE=sensitive\n'
    fi
    if ((${#stale[@]} == 0)); then
      pass "every installed sensitive unit matches systemd/sensitive/, as rendered here"
    else
      fail "installed but not as committed and rendered: ${stale[*]}"
      printf '        Fix with: make install-timers PROFILE=sensitive\n'
    fi
    report_orphans sensitive
  fi

  # 8. No job name in both tables. The alert rules join on(homelab_job) alone,
  #    so a name declared on two hosts would make every join many-to-many and
  #    the rules would error rather than fire.
  dupes="$(for row in "${ESTATE_JOBS[@]}" "${SENSITIVE_JOBS[@]}"; do job_name "${row}"; done \
    | sort | uniq -d | tr '\n' ' ')"
  if [[ -z "${dupes}" ]]; then
    pass "no job name is declared by both profiles"
  else
    fail "declared by both profiles: ${dupes}"
  fi

  # 7. That CI calls this at all.
  #
  #    Everything above ran in scripts/validate.sh and in no CI job, so it
  #    guarded a `make validate` a contributor might not run and guarded the
  #    pull request not at all. That is the #68 asymmetry, and #68 is the reason
  #    this check knows to look for two copies of one fact — it simply had a
  #    third copy nobody was comparing.
  #
  #    scripts/lint.sh asserts its own caller for the same reason and in the
  #    same direction: the check names the job that must run it, so deleting
  #    the step fails the check rather than silently narrowing coverage.
  #    From REPO_ROOT, like every other path here: relative, it was resolved
  #    against the caller's directory, and --check run from anywhere else
  #    reported that nothing ran it in CI.
  WORKFLOW="${REPO_ROOT}/.github/workflows/ci.yml"
  if [[ ! -f "${WORKFLOW}" ]]; then
    fail "no ${WORKFLOW#"${REPO_ROOT}"/} — nothing is running this in CI"
  elif grep -qE '^[[:space:]]*run:[[:space:]]*\./scripts/install-timers\.sh --check --require-all[[:space:]]*$' "${WORKFLOW}"; then
    pass "ci.yml runs this check too"
  else
    fail "${WORKFLOW#"${REPO_ROOT}"/} does not run './scripts/install-timers.sh --check --require-all'"
    printf '        Without it the schedule is guarded by make validate only,\n'
    printf '        which is the asymmetry #68 was about.\n'
  fi

  ((FAILED)) && exit 1
  exit 0
fi

# ---------------------------------------------------------------------------
# install / uninstall
# ---------------------------------------------------------------------------
[[ "$(id -u)" == 0 ]] || die "--${MODE} needs root: sudo $0 --${MODE}"
command -v systemctl >/dev/null 2>&1 || die "systemctl not found — this host does not run systemd"
use_profile "${PROFILE}"

if [[ "${MODE}" == uninstall ]]; then
  for row in "${JOBS[@]}"; do
    unit="$(job_unit "${row}")"
    [[ "${unit}" == "-" ]] && continue
    systemctl disable --now "${unit}.timer" 2>/dev/null || true
    rm -f "${SYSTEMD_DIR}/${unit}.timer" "${SYSTEMD_DIR}/${unit}.service"
    info "removed ${unit}"
  done
  systemctl daemon-reload
  # The .prom files are deliberately left in place. Removing them would make
  # every job look like it had never run rather than like it had stopped being
  # scheduled, and those are different things.
  green "timers removed — ${TEXTFILE_DIR} left alone on purpose"
  exit 0
fi

# The units carry absolute paths. Installing from this session's worktree, or
# from any clone that is not the deployment checkout, would point every timer at
# a directory that disappears — and the failure would look like the jobs simply
# never running, which is the exact condition this whole change exists to make
# visible.
#
# The sensitive profile's units name no path, so the same refusal is made
# against the one they are about to be rendered with: the build runbook's
# ~<you>/code/Gerrrt/HomeLab, where <you> is whoever ran sudo.
if [[ "${PROFILE}" == sensitive ]]; then
  RUN_USER="${SUDO_USER:-}"
  [[ -n "${RUN_USER}" && "${RUN_USER}" != root ]] \
    || die "run this through sudo as the user who owns the checkout: make install-timers PROFILE=sensitive"
  RUN_HOME="$(getent passwd "${RUN_USER}" | cut -d: -f6)"
  DEPLOY_ROOT="${RUN_HOME}/code/Gerrrt/HomeLab"
  [[ "${REPO_ROOT}" == "${DEPLOY_ROOT}" ]] \
    || die "refusing to install from ${REPO_ROOT}
The sensitive units are rendered with ${DEPLOY_ROOT}. Install from that checkout."
else
  [[ "${REPO_ROOT}" == "${DEPLOY_ROOT}" ]] \
    || die "refusing to install from ${REPO_ROOT}
The committed units hardcode ${DEPLOY_ROOT}. Install from that checkout."
  RUN_USER="$(sed -n 's/^User=//p' "${UNIT_DIR}/homelab-backup-volumes.service" | head -1)"
  [[ -n "${RUN_USER}" ]] || die "no User= in homelab-backup-volumes.service"
fi
id "${RUN_USER}" >/dev/null 2>&1 || die "user ${RUN_USER} does not exist on this host"

# 0755 and 0644, not 0700. Alloy reads this directory as root with cap_drop:
# [ALL], so it has no DAC_OVERRIDE and obeys the mode like anyone else. The
# contents are four numeric gauges per job — timestamps and exit codes, nothing
# secret — and the write bit stays with ${RUN_USER} alone.
install -d -m 0755 -o "${RUN_USER}" -g "$(id -gn "${RUN_USER}")" "${TEXTFILE_DIR}"
info "textfile directory: ${TEXTFILE_DIR}"

for row in "${JOBS[@]}"; do
  unit="$(job_unit "${row}")"
  [[ "${unit}" == "-" ]] && continue
  for kind in service timer; do
    if [[ "${PROFILE}" == sensitive ]]; then
      render_unit "${UNIT_DIR}/${unit}.${kind}" "${SYSTEMD_DIR}/${unit}.${kind}" \
        "${DEPLOY_ROOT}" "${RUN_USER}" "$(id -gn "${RUN_USER}")" "${RUN_HOME}"
      chmod 0644 "${SYSTEMD_DIR}/${unit}.${kind}"
    else
      install -m 0644 "${UNIT_DIR}/${unit}.${kind}" "${SYSTEMD_DIR}/${unit}.${kind}"
    fi
  done
done
systemctl daemon-reload

# The declaration file: what the schedule PROMISES, written from the table
# above. Every alert rule joins against this, so a job missing from here is a
# job nothing is watching.
tmp="${TEXTFILE_DIR}/homelab-jobs.prom.$$"
{
  printf '# HELP homelab_job_max_age_seconds How stale this job'"'"'s last success may get before it is a finding.\n'
  printf '# TYPE homelab_job_max_age_seconds gauge\n'
  for row in "${JOBS[@]}"; do
    printf 'homelab_job_max_age_seconds{homelab_job="%s"} %s\n' \
      "$(job_name "${row}")" "$(job_maxage "${row}")"
  done
} > "${tmp}"
chmod 0644 "${tmp}"
chown "${RUN_USER}:$(id -gn "${RUN_USER}")" "${tmp}"
mv -f "${tmp}" "${TEXTFILE_DIR}/homelab-jobs.prom"
info "declared $(( ${#JOBS[@]} )) job thresholds in ${TEXTFILE_DIR}/homelab-jobs.prom"

for row in "${JOBS[@]}"; do
  unit="$(job_unit "${row}")"
  [[ "${unit}" == "-" ]] && continue
  systemctl enable --now "${unit}.timer"
done

# Run each job once so the timers do not spend their first night looking like
# jobs that have never run — and so the plumbing is proven now rather than
# at 03:30. A backup is excluded — backup-volumes and backup-sensitive both
# quiesce a stack, and that is not something to do as a side effect of an
# install.
if ((RUN_ONCE)); then
  for row in "${JOBS[@]}"; do
    unit="$(job_unit "${row}")"; name="$(job_name "${row}")"
    [[ "${unit}" == "-" || "$(job_target "${row}")" == "backup" ]] && continue
    info "priming ${name}"
    systemctl start "${unit}.service" || warn "${name} failed on its first run — journalctl -u ${unit}.service"
  done
fi

printf '\n'
green "installed — systemctl list-timers 'homelab-*'"
if [[ "${PROFILE}" == sensitive ]]; then
  info "backup-library was primed: it stops nothing, and oracle now holds a set"
  info "converge-sensitive was primed: it applied nothing if HOMELAB_CONVERGE_APPLY=0 was set first"
  info "verify-backups-sensitive was primed: it re-read every set here and asked oracle to hash its copies"
  info "smart-state-sensitive was primed: smart-state-trinity.prom holds this host's disks"
  info "backup-sensitive was NOT primed: it stops the tier. Run it when you can watch:"
  info "  sudo systemctl start homelab-backup-sensitive.service"
  exit 0
fi
info "backup-volumes was NOT primed: it stops the stack. Run it when you can watch:"
info "  sudo systemctl start homelab-backup-volumes.service"
info "recipient-state was primed: key-recipients.prom lists who can open the secrets (#400)"
info "verify-ca-key-backup has no timer — docs/runbooks/back-up-the-ca-key.md"
info "offsite-copy has no timer either — docs/runbooks/copy-the-backups-offsite.md"
info "restore-drill has no timer since ADR-0206: it needs the operator's key — docs/runbooks/restore-the-stack.md"
info "ca-key-state was primed, so CaKeyBackupUnproven has the CA key's fingerprint to read (#496)"
