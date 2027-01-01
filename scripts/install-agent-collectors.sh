#!/usr/bin/env bash
#
# Put the textfile collectors on an agent host.
#
# WHAT #360 IS. #152 closed the patch-visibility gap on the monitoring host and
# only there. `oracle` is Ubuntu 24.04 with `apt-check` present and a textfile
# collector Alloy is already reading, and nothing was collecting from it: on
# 2026-09-06 it had been running kernel 6.8.0-138 for two days with 6.8.0-139
# installed and a reboot flag set since 2026-09-04. The estate could not see it.
#
# WHY A SEPARATE SCRIPT FROM deploy-agent.sh. That script goes out of its way to
# need no privilege on the target — its header says so, and it runs Alloy under
# Docker specifically because "the docker group needs no sudo". Folding a
# systemd unit install into it would give the whole agent deployment a sudo
# requirement it does not otherwise have, on every run, to install something
# that changes about once. So this is its own step, run once per host, and
# deploy-agent.sh keeps its property.
#
# IT NEEDS ROOT ON THE TARGET, WHICH IS NOT THE SAME AS NEEDING sudo. The estate
# has both shapes and the script picks per host: an unprivileged login uses sudo
# and prompts; a root login runs the block directly. Saruman is the second kind
# and has no sudo installed at all, so assuming it failed with "command not
# found: sudo" while already holding the only privilege it needed.
#
# WHERE sudo IS USED, it cannot be avoided:
# /var/lib/node_exporter/textfile_collector on an agent host is created by the
# Alloy deployment and owned by root, /usr/local/bin and /etc/systemd/system are
# root-owned everywhere, and enabling a timer is a privileged operation. It is
# the same one-off `sudo` that install-timers.sh asks for on the monitoring
# host. A TTY is allocated so the sudo password prompt works; it therefore does
# NOT use BatchMode, and it is meant to be run by hand rather than by a timer.
#
# RUN-SCHEDULED.SH, FOR TWO ROWS. An agent host has no checkout of this
# repository and no Makefile, and the estate's ScheduledJob* rules key on a
# declaration install-timers.sh writes on the monitoring host, so the collectors here emit no
# homelab_job_* outcome metrics — the unit headers say so at length.
# `PatchStateStopped` covers that gap from the data side instead, alerting when a
# host that WAS reporting stops.
#
# backup-retention (ADR-0204, oracle only: its requirement is the gate that
# scripts/install-backup-gate.sh installs) runs through run-scheduled.sh, as
# zeek-archive-prune does (below), and its
# homelab_job_last_exit_code reaches ScheduledJobFailed through oracle's Alloy.
#
# zeek-archive-prune (#850) was the first such row, because it can be watched where
# the others cannot: fenrir's Alloy writes to the lab's Prometheus, and
# lab.rules.yaml carries its own ScheduledJob* rules for it. Its row's script is
# run-scheduled.sh itself, installed as /usr/local/bin/homelab-run-scheduled
# (bin_for below), and its unit runs `find` through it. It replaced a hand-typed
# /etc/cron.d line that reported nothing and was in no repository state.
#
# WHAT IT INSTALLS. One row per collector in COLLECTORS below — patch-state
# (#360), smart-state (#351), pve-version (#311), guest-state (#257),
# thin-pool-state (#538), guest-disk-state (#778), guest-service-state (#858),
# wazuh-manager-state (#1038, odin only: its requirement is odin's data disk,
# /srv/soc-data, which no other host has. Not the manager-queue directory
# under it, as first written: requirements are checked with `test -x` as the
# SSH user, and manager-queue is 0750 root:systemd-journal, so the check
# failed on the one host it was meant for),
# wazuh-posture-state (odin only, for the same reason),
# pve-firewall-state (#576),
# iso-store-state (#440), zeek-mirror-state (#437), pbs-task-state (#485) and
# drift-check (#470), appliance-state (#1577, fenrir only, for the same
# reason as zeek-archive-prune below: its requirement is /srv/sensor-data),
# hardening-state (Saruman only: its requirement is the nut-monitor drop-in
# directory that ADR-0107 adds there and on no other host. pveversion would put
# it on gandalf too, whose guests and sources are not harden-saruman.md's),
# container-state (oracle only: its requirement is the wiki's checkout,
# /opt/wiki/HomeLab, and its unit runs it --no-running for the wiki stack's
# health and deploy times; smaug runs the same script from a TrueNAS cron job),
# cert-expiry (the hypervisor's web UI and the iLO), lab-cert-expiry and range-state
# (below), backup-retention (above), pi-throttle and wifi-signal (heimdall), plus
# two rows that collect nothing (below) and zeek-archive-prune (#850), a
# scheduled job rather than a collector (above). Its requirement is the archive
# directory, so like iso-store-state's it exists on exactly one host: fenrir.
#
# iso-store-state's requirement is a directory, not a binary: /mnt/smaug-iso,
# the ISO store's mountpoint, which exists on the one host that mounts it
# (build-the-nas.md §5b). Every other host reports it cannot run this one.
# Adding one is a row plus a unit under systemd/agent/, not a new script: the
# first version of this was install-agent-patch-state.sh and hardcoded one job,
# which lasted exactly as long as it took for the second collector to need
# shipping.
#
# A REQUIREMENT MUST BE SOMETHING ONLY THE INTENDED HOSTS HAVE, not merely
# something the collector calls. thin-pool-state calls lvs and range-state
# calls nft, and both were first gated on them. An Ubuntu guest installed
# from the ISO has both: the installer's LVM layout brings lvm2, and nftables
# comes with ubuntu-standard and with iptables, which Docker depends on. So a
# full run against `alexander` would have put Saruman's pool collector and
# gandalf's range collector on a lab guest (found re-checking the alexander
# audit on 2026-11-25). thin-pool-state now requires pveversion, as
# pve-version does, so it lands on the hypervisors only. range-state requires a marker directory,
# /etc/homelab/range-host, which build-the-playground.md §7 makes on gandalf
# and nowhere else. It required the attack VM's stop helper until ADR-0209
# retired it. Each unit's ConditionPathExists names the same path.
#
# SARUMAN'S ROWS. gandalf is a Proxmox VE host too (network.md), so pveproxy
# and qm are on both hypervisors, and a full run against gandalf would have put
# Saruman's iLO probe (cert-expiry's unit names shiva), its guest disk and
# service collectors and the Zeek mirror there. cert-expiry, guest-disk-state,
# guest-service-state, zeek-mirror and zeek-mirror-state therefore require
# /etc/systemd/system/nut-monitor.service.d, the drop-in directory ADR-0107
# adds on Saruman and no other host, as hardening-state does. Their units keep
# their own conditions: only the installer decides where a row lands.
#
# wifi-signal's requirement is vcgencmd, as pi-throttle's is: the collector
# reads only /proc/net/wireless, which any host with a wireless card has, and
# it was gated on nmcli, which any NetworkManager host has. heimdall is the
# Raspberry Pi with the Wi-Fi link this reports on, and the only host with
# vcgencmd.
#
# lab-cert-expiry is cert-expiry's script under a second name, for alexander:
# the lab's leaf, read off its own handshakes, with the lab's rules reading the
# result. Its requirement is a marker directory, /etc/homelab/lab-guest, made
# by build-the-lab-guest.md §6, because nothing unique to alexander is visible
# to an unprivileged `test -x`: its Docker volumes are under /var/lib/docker,
# 0710 root, and a checkout's paths exist on any host with a checkout.
#
# drift-check's requirement is not a binary but the wiki checkout's own guard
# script, which exists on exactly the host that holds the wiki — oracle — and
# nowhere else. That is the per-collector check doing its job: every other host
# reports "cannot run this collector" and gets the rest.
#
# TWO ROWS ARE NOT COLLECTORS. zeek-mirror (#437) builds the tc mirror that
# zeek-mirror-state reports on, and writes no .prom — its .prom column is `-`.
# It is in this table rather than a second installer because it ships the same
# way, to the same host, as a script and a unit pair; what differs is where the
# script lands (/usr/local/bin/homelab-zeek-mirror, not homelab-collect-*, since
# it collects nothing) and what verifying it means (the service's last run
# succeeded, not a file exists). Both zeek rows require Saruman's marker
# (below), so they land on that hypervisor and nowhere else even though tc is
# everywhere.
#
# prune-images is the other one. It removes Docker images no container uses,
# weekly, because nothing did on an agent host and odin's root reached 98% on
# superseded images (2026-10-01). It requires /usr/bin/docker, so it lands on
# the Docker hosts and Saruman reports it as one it cannot run.
#
# NOT EVERY COLLECTOR SUITS EVERY HOST, and the check is per collector rather
# than per host. patch-state needs apt; smart-state needs smartmontools. A host
# missing one still gets the other, and the one it cannot have is reported rather
# than skipped silently.
#
# patch-state requires apt-get and NOT apt-check. It preferred apt-check until
# Saruman: Proxmox VE 9 is Debian 13, where update-notifier-common no longer
# exists and apt-check with it. Requiring apt-check excluded every modern Debian
# host from a collector that can serve them perfectly well from `apt-get -s
# upgrade`. The collector picks the better method itself and publishes which one
# it used.
#
# Usage: scripts/install-agent-collectors.sh [user@]host [...]
#        scripts/install-agent-collectors.sh --check [user@]host [...]
#        scripts/install-agent-collectors.sh --only NAME [user@]host [...]
#
#   --check verifies an existing install and changes nothing.
#   --only  installs or checks one collector by name.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UNIT_DIR="${REPO}/systemd/agent"

REMOTE_UNITS=/etc/systemd/system
# The textfile directory is a collector's, not a host's: the one its unit
# names in Environment=TEXTFILE_DIR=, or the Alloy agents' (deploy-agent.sh
# creates it) when the unit names none. heimdall's pi-throttle names Debian's
# prometheus-node-exporter directory, since heimdall runs that package and no
# Alloy. The same path is the one checked for, and the one verified.
DEFAULT_TEXTFILE_DIR=/var/lib/node_exporter/textfile_collector

# name         local script                     .prom it writes        requirement
COLLECTORS=(
  "patch-state scripts/collect-patch-state.sh   apt-patch-state.prom   /usr/bin/apt-get"
  "smart-state scripts/collect-smart-state.sh   smart-state-HOST.prom  /usr/sbin/smartctl"
  "pve-version scripts/collect-pve-version.sh   pve-version.prom       /usr/bin/pveversion"
  "cert-expiry scripts/collect-cert-expiry.sh   cert-expiry-HOST.prom  /etc/systemd/system/nut-monitor.service.d"
  "lab-cert-expiry scripts/collect-cert-expiry.sh cert-expiry-HOST.prom /etc/homelab/lab-guest"
  "guest-state scripts/collect-guest-state.sh   guest-state.prom       /usr/sbin/qm"
  "thin-pool-state scripts/collect-thin-pool-state.sh thin-pool-state.prom /usr/bin/pveversion"
  "guest-disk-state scripts/collect-guest-disk-state.sh guest-disk-state.prom /etc/systemd/system/nut-monitor.service.d"
  "guest-service-state scripts/collect-guest-service-state.sh guest-service-state.prom /etc/systemd/system/nut-monitor.service.d"
  "wazuh-manager-state scripts/collect-wazuh-manager-state.sh wazuh-manager-state.prom /srv/soc-data"
  "wazuh-posture-state scripts/collect-wazuh-posture-state.sh wazuh-posture-state.prom /srv/soc-data"
  "pve-firewall-state scripts/collect-pve-firewall-state.sh pve-firewall-state.prom /usr/sbin/pve-firewall"
  "range-state scripts/collect-range-state.sh range-state.prom /etc/homelab/range-host"
  "iso-store-state scripts/collect-iso-store-state.sh iso-store-state.prom /mnt/smaug-iso"
  "zeek-mirror scripts/zeek-mirror.sh           -                      /etc/systemd/system/nut-monitor.service.d"
  "zeek-mirror-state scripts/collect-zeek-mirror-state.sh zeek-mirror-state.prom /etc/systemd/system/nut-monitor.service.d"
  "pbs-task-state scripts/collect-pbs-task-state.py pbs-task-state.prom /usr/sbin/proxmox-backup-debug"
  "drift-check scripts/collect-drift-check.sh   wiki-drift-check.prom  /home/atropos/code/Gerrrt/Lemmiwinks/.claude/tools/safe-post"
  "prune-images scripts/prune-images.sh         -                      /usr/bin/docker"
  "zeek-archive-prune scripts/run-scheduled.sh zeek-archive-prune.prom /srv/sensor-data/zeek/archive"
  "backup-retention scripts/run-scheduled.sh backup-retention.prom /usr/local/bin/homelab-backup-gate"
  "appliance-state scripts/collect-appliance-state.sh appliance-state.prom /srv/sensor-data"
  "hardening-state scripts/collect-hardening-state.sh hardening-state.prom /etc/systemd/system/nut-monitor.service.d"
  "container-state scripts/collect-container-state.sh homelab-containers-wiki.prom /opt/wiki/HomeLab"
  "pi-throttle scripts/collect-pi-throttle.sh pi-throttle.prom /usr/bin/vcgencmd"
  "wifi-signal scripts/collect-wifi-signal.sh wifi-signal.prom /usr/bin/vcgencmd"
)

GREEN=$'\033[0;32m'; RED=$'\033[0;31m'; YELLOW=$'\033[0;33m'
BLUE=$'\033[0;34m'; RESET=$'\033[0m'

pass() { printf '%s  PASS%s %s\n' "$GREEN" "$RESET" "$*"; }
fail() { printf '%s  FAIL%s %s\n' "$RED" "$RESET" "$*"; FAILED=1; }
warn() { printf '%s  WARN%s %s\n' "$YELLOW" "$RESET" "$*"; }
step() { printf '\n%s--%s %s\n' "$BLUE" "$RESET" "$*"; }
die()  { printf '%serror:%s %s\n' "$RED" "$RESET" "$*" >&2; exit 1; }

CHECK_ONLY=0
ONLY=""
TARGETS=()
while (($#)); do
  case "$1" in
    --check) CHECK_ONLY=1; shift ;;
    # Checked before the shift: under -uo with no -e, a `shift 2` with one
    # argument left shifts nothing and this loop never ended.
    --only)  [[ -n "${2:-}" ]] || die "--only needs a collector name"
             ONLY="$2"; shift 2 ;;
    -h|--help) sed -n '/^# Usage:/,/^#   --only/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) die "unknown option $1" ;;
    *) TARGETS+=("$1"); shift ;;
  esac
done
((${#TARGETS[@]})) || die "no target host given.

Usage: scripts/install-agent-collectors.sh [user@]host [...]
This needs sudo ON THE TARGET and will prompt for a password."

# Everything the table names must exist before a single host is touched. A
# half-installed agent is worse than an uninstalled one.
selected=0
# Whether any selected row writes a .prom. Only those need the textfile
# directory, so a run of `--only prune-images` (no .prom) must not demand it:
# odin's Alloy is stacks/soc's container, not deploy-agent.sh's, so the
# directory does not exist there and the run failed on it (2026-10-01).
NEEDS_TEXTFILE=0
for row in "${COLLECTORS[@]}"; do
  read -r name script prom _need <<<"$row"
  [[ -n "$ONLY" && "$ONLY" != "$name" ]] && continue
  selected=1
  [[ "$prom" != - ]] && NEEDS_TEXTFILE=1
  [[ -f "${REPO}/${script}" ]] || die "no collector at ${REPO}/${script}"
  for unit in "homelab-${name}.service" "homelab-${name}.timer"; do
    [[ -f "${UNIT_DIR}/${unit}" ]] || die "no ${unit} under ${UNIT_DIR}"
  done
done
((selected)) || die "--only ${ONLY@Q} matches no collector. Known: $(
  for row in "${COLLECTORS[@]}"; do read -r n _ _ _ <<<"$row"; printf '%s ' "$n"; done)"

FAILED=0
# Every homelab_ metric name verify_one found in a .prom, for the closing message.
SERIES=()

# -t for the sudo prompt. Two of them, because the outer ssh needs a TTY to
# forward the password prompt and ssh only allocates one for a command when
# asked twice.
ssh_tty() { ssh -tt -o ConnectTimeout=10 "$1" "${@:2}"; }

# ssh_q closes stdin so a call inside a loop cannot swallow the loop's input,
# which is the standard hazard with ssh in shell loops.
ssh_q()   { ssh -o BatchMode=yes -o ConnectTimeout=10 "$1" "${@:2}" </dev/null; }

# ssh_in is the same WITHOUT that redirect, for the calls that pipe a file in.
# Using ssh_q to stage is how every unit arrived on oracle as ZERO BYTES: the
# function's own `</dev/null` overrides the caller's `< file`, so `cat >` on the
# far end read nothing. systemd reports a zero-length unit as `masked`, so the
# install failed with "Unit file ... is masked" and pointed nowhere near stdin.
#
# Worth knowing if this is ever tested by hand: under bash the last redirect
# wins, which is the bug. Under zsh, MULTIOS concatenates them instead and the
# content arrives — so the same command tested interactively in zsh works and in
# the script does not.
ssh_in()  { ssh -o BatchMode=yes -o ConnectTimeout=10 "$1" "${@:2}"; }

# The .prom a collector writes. smart-state names its file after the host, so the
# SSH mode on the monitoring host cannot overwrite the local mode's output; the
# table carries the placeholder and it is resolved per target.
# A local sha256, on Linux (sha256sum) or macOS (shasum), where this is run by
# hand from.
sha256_local() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi \
    | cut -d' ' -f1
}

dir_for() {
  local dir
  dir="$(sed -n 's/^Environment=TEXTFILE_DIR=//p' "${UNIT_DIR}/homelab-$1.service" | head -1)"
  printf '%s' "${dir:-${DEFAULT_TEXTFILE_DIR}}"
}

prom_for() {
  local pattern="$1" hostname="$2"
  printf '%s' "${pattern/HOST/$hostname}"
}

# Where a row's script is installed. A row whose script is run-scheduled.sh
# installs the wrapper under the one name every such unit's ExecStart uses; the
# .prom is the wrapper's outcome file, named for the job. `-` in the .prom
# column marks a row that is not a collector (see the header).
bin_for() {
  local name="$1" prom_pattern="$2" script="$3"
  if [[ "$script" == scripts/run-scheduled.sh ]]; then
    printf '/usr/local/bin/homelab-run-scheduled'
  elif [[ "$prom_pattern" == - ]]; then
    printf '/usr/local/bin/homelab-%s' "$name"
  else
    printf '/usr/local/bin/homelab-collect-%s' "$name"
  fi
}

verify_one() {
  local target="$1" name="$2" prom_pattern="$3" need="$4" remote_hostname="$5" script="$6"

  # Per collector, not per host: a host without apt still gets SMART, and a host
  # without smartmontools still gets patch state. Reporting the one it cannot
  # have beats installing a unit that can only fail.
  if ! ssh_q "$target" "test -x ${need}"; then
    fail "${target}/${name}: ${need} is missing — this host cannot run this collector."
    return
  fi
  pass "${target}/${name}: ${need} present"

  # THE INSTALLED COPIES ARE THE COMMITTED ONES. The installer copies the
  # script and both units, so a fix merged here reached the host only when
  # someone ran it again, and every check below still passed on the old copy
  # (#1422). One SSH call: a hash per file, in order, or `-` for one that is
  # not there, read by position rather than by the path sha256sum prints.
  local bin stale=() i line
  local -a src dst got
  bin="$(bin_for "$name" "$prom_pattern" "$script")"
  src=("${REPO}/${script}" "${UNIT_DIR}/homelab-${name}.service" "${UNIT_DIR}/homelab-${name}.timer")
  dst=("${bin}" "${REMOTE_UNITS}/homelab-${name}.service" "${REMOTE_UNITS}/homelab-${name}.timer")
  # A read loop, not mapfile: --check runs from a Mac too, whose /bin/bash is 3.2.
  got=()
  while IFS= read -r line; do got+=("$line"); done \
    < <(ssh_q "$target" "for f in ${dst[*]}; do if [ -r \"\$f\" ]; then sha256sum < \"\$f\" | cut -d' ' -f1; else echo -; fi; done" | tr -d '\r')
  for i in 0 1 2; do
    [[ "${got[i]:-}" == "$(sha256_local "${src[i]}")" ]] || stale+=("${dst[i]}")
  done
  if ((${#stale[@]} == 0)); then
    pass "${target}/${name}: installed script and units match the repository"
  else
    fail "${target}/${name}: not as committed (missing or changed): ${stale[*]}
       Re-run this installer for this host to bring them up to date."
  fi

  local state
  state="$(ssh_q "$target" "systemctl is-enabled homelab-${name}.timer 2>&1" | tr -d '\r')"
  case "$state" in
    enabled*) pass "${target}/${name}: timer enabled" ;;
    masked*)
      # Almost always a zero-length unit file rather than a deliberate mask:
      # systemd reports both the same way, and an empty file is what a broken
      # transfer leaves behind. Say which to check, since the words differ.
      fail "${target}/${name}: homelab-${name}.timer is MASKED. If it was not masked
       deliberately, the unit file is empty — check
       'wc -c /etc/systemd/system/homelab-${name}.timer' on the host. Re-running
       this installer overwrites it and daemon-reload picks it up." ;;
    *) fail "${target}/${name}: homelab-${name}.timer is ${state:-unknown}, not enabled" ;;
  esac

  # A row that writes no .prom is verified by its last run instead. `success`
  # is also what a unit that has not run yet reports, so the installer's own
  # start just before this is what makes it mean something.
  if [[ "$prom_pattern" == - ]]; then
    local result
    result="$(ssh_q "$target" "systemctl show -p Result --value homelab-${name}.service" | tr -d '\r')"
    if [[ "$result" == success ]]; then
      pass "${target}/${name}: last run succeeded"
    else
      fail "${target}/${name}: last run ${result:-unknown} — journalctl -u homelab-${name}"
    fi
    return
  fi

  # The file, and its mode. A 0600 .prom is invisible to the collector and the
  # metric silently never appears — the failure run-scheduled.sh records having
  # measured, and worth asserting rather than trusting.
  local prom mode
  prom="$(dir_for "$name")/$(prom_for "$prom_pattern" "$remote_hostname")"
  mode="$(ssh_q "$target" "stat -c %a ${prom} 2>/dev/null" | tr -d '\r')"
  if [[ -z "$mode" ]]; then
    fail "${target}/${name}: ${prom} does not exist — the timer has not run yet"
  elif [[ "$mode" != 644 ]]; then
    fail "${target}/${name}: ${prom} is mode ${mode}, not 644 — Alloy cannot read it"
  else
    local samples
    # Every line that is not a # comment or blank: a collector's metrics are
    # not all homelab_ (pve-version writes pve_version_info), and counting only
    # those read a working file as empty.
    samples="$(ssh_q "$target" "grep -cv -e '^#' -e '^\$' ${prom}" | tr -d '\r')"
    pass "${target}/${name}: ${prom##*/} written, mode 644, ${samples} sample(s)"
    # The closing message names these, read from the file rather than written
    # into it: a fixed list named apt and SMART after every run, --only
    # wifi-signal included.
    while IFS= read -r line; do SERIES+=("$line"); done \
      < <(ssh_q "$target" "grep -o '^homelab_[A-Za-z0-9_]*' ${prom} | sort -u" | tr -d '\r')
  fi
}

install_one() {
  local target="$1" name="$2" script="$3" need="$4" stage="$5"

  if ! ssh_q "$target" "test -x ${need}"; then
    fail "${target}/${name}: ${need} is missing — not installing a unit that can only fail"
    return 1
  fi

  # Staged into the invoking user's home first and moved into place by a single
  # privileged block, so the sudo password is asked for once per host rather than
  # once per file.
  local src dst
  for pair in \
      "${REPO}/${script}:${stage}/.homelab-${name}.sh" \
      "${UNIT_DIR}/homelab-${name}.service:${stage}/.homelab-${name}.service" \
      "${UNIT_DIR}/homelab-${name}.timer:${stage}/.homelab-${name}.timer"; do
    src="${pair%%:*}"; dst="${pair#*:}"
    if ! ssh_in "$target" "cat > ${dst}" < "$src"; then
      fail "${target}/${name}: could not copy ${src##*/}"
      return 1
    fi
    # ASSERT THE BYTES ARRIVED. A transfer that silently moved nothing is what
    # put four zero-length unit files on oracle and had systemd call them
    # masked; "staged" must mean the file is there AND has the size it should.
    local want got
    want="$(wc -c < "$src" | tr -d ' ')"
    got="$(ssh_q "$target" "wc -c < ${dst} 2>/dev/null" | tr -d ' \r')"
    if [[ "$got" != "$want" ]]; then
      fail "${target}/${name}: ${dst##*/} arrived as ${got:-0} bytes, expected ${want}"
      return 1
    fi
  done
  pass "${target}/${name}: staged, byte counts match"
  return 0
}

for target in "${TARGETS[@]}"; do
  printf '\n%s=== %s ===%s\n' "$BLUE" "$target" "$RESET"
  if ! ssh_q "$target" true; then
    fail "${target}: unreachable over SSH from this host"
    continue
  fi

  # The remote hostname, for the collectors whose filename carries it. Read once
  # rather than assumed from the SSH target, which is often an address.
  remote_hostname="$(ssh_q "$target" hostname | tr -d '\r')"
  [[ -n "$remote_hostname" ]] || { fail "${target}: could not read its hostname"; continue; }

  # The staging directory, ABSOLUTE, and this is not a detail. Files are staged
  # as the login user and installed by `sudo sh -c`, and sudo sets HOME=/root —
  # so a `~` inside that command expands to /root while the files are in
  # /home/atropos. The first real run failed with
  #     install: cannot stat '/root/.homelab-patch-state.sh'
  # having staged both collectors correctly. Resolved once, here, and passed in.
  #
  # NOT /tmp, deliberately: these files are installed as root-owned executables,
  # and staging them anywhere world-writable would let another local user swap
  # one between the copy and the install.
  # shellcheck disable=SC2016  # $HOME must expand on the REMOTE host, not here
  remote_home="$(ssh_q "$target" 'printf %s "$HOME"' | tr -d '\r')"
  [[ -n "$remote_home" && "$remote_home" == /* ]] \
    || { fail "${target}: could not resolve the login user's home directory"; continue; }

  # WHETHER sudo IS NEEDED AT ALL, which is not the same question as whether it
  # is available. The estate has both shapes:
  #
  #   oracle    login atropos, uid 1000, sudo present   -> sudo, with a prompt
  #   Saruman   login root,    uid 0,    sudo ABSENT    -> no sudo, run directly
  #   morpheus  login root,    uid 0,    sudo absent    -> same
  #
  # Assuming sudo failed on Saruman with "zsh:1: command not found: sudo" while
  # already running as root — the one privilege it needed, it already had.
  # Proxmox and pfSense are both minimal installs where sudo is simply not there.
  remote_uid="$(ssh_q "$target" 'id -u' | tr -d '\r')"
  [[ "$remote_uid" =~ ^[0-9]+$ ]] \
    || { fail "${target}: could not read the login user's uid"; continue; }
  if [[ "$remote_uid" == 0 ]]; then
    privileged=(sh -c)
    priv_note="already root"
  elif ssh_q "$target" "command -v sudo >/dev/null 2>&1"; then
    privileged=(sudo sh -c)
    priv_note="via sudo — expect a password prompt"
  else
    fail "${target}: login user is uid ${remote_uid} and there is no sudo on this host.
       Installing units and writing /usr/local/bin needs root. Either log in as
       root (AGENT=root@host) or install sudo there."
    continue
  fi

  if ((NEEDS_TEXTFILE)); then
    # Only for the collectors this host can run: the textfile directory is a
    # collector's, and heimdall's two name a directory no Alloy host has. Checked
    # for every selected row, a run without --only was refused on every host,
    # the Alloy ones for heimdall's directory and heimdall for Alloy's. A row
    # whose requirement is missing is skipped here and reported as one this host
    # cannot run by install_one and verify_one below.
    missing_dirs=""
    for row in "${COLLECTORS[@]}"; do
      read -r name _ prom need <<<"$row"
      [[ -n "$ONLY" && "$ONLY" != "$name" ]] && continue
      [[ "$prom" == - ]] && continue
      ssh_q "$target" "test -x ${need}" || continue
      d="$(dir_for "$name")"
      ssh_q "$target" "test -d ${d}" || missing_dirs+=" ${name}:${d}"
    done
    if [[ -n "$missing_dirs" ]]; then
      fail "${target}: no textfile directory for${missing_dirs} — deploy Alloy to
       this host first (scripts/deploy-agent.sh), which creates
       ${DEFAULT_TEXTFILE_DIR}; a unit that names another directory needs the
       package that creates it (prometheus-node-exporter on heimdall)"
      continue
    fi
    pass "${target}: the textfile directory of each collector it can run exists, hostname ${remote_hostname}"
  else
    pass "${target}: hostname ${remote_hostname}; no selected row writes a .prom, so no textfile directory needed"
  fi

  # THREE AGENT UNITS SHARE A NAME WITH THE ESTATE'S: homelab-patch-state,
  # homelab-smart-state and homelab-prune-images are in systemd/ for the
  # monitoring host and in systemd/agent/ for agent hosts, and both installers
  # write /etc/systemd/system/<name>.service. Run against the monitoring host,
  # this script would replace the estate's unit, which reports through
  # run-scheduled.sh, with the agent's, which does not, and the job's
  # ScheduledJob* alerts would go stale with nothing broken to find. The
  # estate's units are recognisable by `run-scheduled.sh --job`; the agent's
  # run-scheduled units (zeek-archive-prune, backup-retention) call
  # /usr/local/bin/homelab-run-scheduled instead.
  # So a host that already holds an estate unit of a selected name is refused.
  names=()
  for row in "${COLLECTORS[@]}"; do
    read -r name _ <<<"$row"
    [[ -n "$ONLY" && "$ONLY" != "$name" ]] && continue
    names+=("${REMOTE_UNITS}/homelab-${name}.service")
  done
  # An absent unit is the normal case and grep's no-match (1) is an answer;
  # anything else (an unreadable unit, a failed login) is not, and an empty
  # answer from a failed inspection must not read as "no estate units". The
  # remote loop exits 3 on a real error, and so does a dropped connection
  # (ssh's 255), so either refuses the host.
  # shellcheck disable=SC2016  # $@ and $f expand in the REMOTE sh, not here
  probe='for f in "$@"; do [ -e "$f" ] || continue; grep -l "run-scheduled.sh --job" "$f"; rc=$?; [ "$rc" -le 1 ] || exit 3; done; exit 0'
  estate_rc=0
  estate="$(ssh_q "$target" sh -c "'${probe}'" _ "${names[@]}" | tr -d '\r')" || estate_rc=$?
  if ((estate_rc != 0)); then
    fail "${target}: could not read its existing units to check for the estate's (exit ${estate_rc});
       nothing was installed"
    continue
  fi
  if [[ -n "$estate" ]]; then
    fail "${target}: holds the estate's own unit of the same name, installed by
       install-timers.sh: $(printf '%s' "${estate}" | tr '\n' ' ')
       That is the monitoring host's schedule, and an agent unit would replace
       it. Agent collectors do not go on the monitoring host."
    continue
  fi

  staged=()
  if ((! CHECK_ONLY)); then
    step "${target}: shipping collectors"
    declare -A bin_of=()
    for row in "${COLLECTORS[@]}"; do
      read -r name script prom need <<<"$row"
      [[ -n "$ONLY" && "$ONLY" != "$name" ]] && continue
      bin_of[$name]="$(bin_for "$name" "$prom" "$script")"
      install_one "$target" "$name" "$script" "$need" "$remote_home" && staged+=("$name")
    done

    if ((${#staged[@]})); then
      step "${target}: installing (${priv_note})"
      # `install` rather than mv, so the mode is set in the same operation that
      # puts the file there and is never briefly wrong. Each service is started
      # once immediately: a timer enabled but never run leaves the host with no
      # series until tomorrow, which is indistinguishable from a broken install
      # for a day.
      cmds=""
      for name in "${staged[@]}"; do
        cmds+="install -m 0755 -o root -g root ${remote_home}/.homelab-${name}.sh ${bin_of[$name]} && "
        cmds+="install -m 0644 -o root -g root ${remote_home}/.homelab-${name}.service ${REMOTE_UNITS}/homelab-${name}.service && "
        cmds+="install -m 0644 -o root -g root ${remote_home}/.homelab-${name}.timer ${REMOTE_UNITS}/homelab-${name}.timer && "
      done
      cmds+="systemctl daemon-reload"
      for name in "${staged[@]}"; do
        cmds+=" && systemctl enable --now homelab-${name}.timer && systemctl start homelab-${name}.service"
      done
      # A TTY is allocated ONLY when sudo may prompt. Asking for one when running
      # as root adds carriage returns to everything the remote prints for no
      # reason, and `ssh -tt` to a host with no controlling terminal is a
      # needless failure mode.
      if [[ "$priv_note" == "already root" ]]; then
        ok=0; ssh_q "$target" "${privileged[*]} '${cmds}'" || ok=$?
      else
        ok=0; ssh_tty "$target" "${privileged[*]} '${cmds}'" || ok=$?
      fi
      if ((ok == 0)); then
        pass "${target}: installed and started ${staged[*]}"
      else
        fail "${target}: install failed"
      fi
      ssh_q "$target" "rm -f ${remote_home}/.homelab-*.sh ${remote_home}/.homelab-*.service ${remote_home}/.homelab-*.timer"
    fi
  fi

  step "${target}: verifying"
  for row in "${COLLECTORS[@]}"; do
    read -r name script prom need <<<"$row"
    [[ -n "$ONLY" && "$ONLY" != "$name" ]] && continue
    verify_one "$target" "$name" "$prom" "$need" "$remote_hostname" "$script"
  done
done

printf '\n'
if ((FAILED)); then
  printf '%sone or more collectors are not running on one or more hosts%s\n' "$RED" "$RESET" >&2
  exit 1
fi
printf 'collectors running on %d host(s).\n' "${#TARGETS[@]}"
# NEEDS_TEXTFILE, not an empty SERIES, says whether these collectors write a
# .prom: a file can hold no homelab_ sample, and the read of it can fail.
if ((!NEEDS_TEXTFILE)); then
  printf 'None of them writes a .prom; each is checked by its last run.\n'
elif ((${#SERIES[@]})); then
  printf 'Their series reach Prometheus within one scrape of the host:\n'
  printf '%s\n' "${SERIES[@]}" | sort -u | sed 's/^/  /'
else
  warn "no homelab_ series could be read from the .prom files checked above."
fi
