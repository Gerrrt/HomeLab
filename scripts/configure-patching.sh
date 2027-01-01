#!/usr/bin/env bash
#
# Put a Debian-family host on its patch ring: unattended security updates on a
# schedule, and an automatic reboot only where the ring allows one.
#
#   sudo scripts/configure-patching.sh --install [--ring N]   write the config on this host
#   scripts/configure-patching.sh --check [--ring N]          does this host match its ring?
#   scripts/configure-patching.sh --print [--ring N]          the five files, on stdout
#   scripts/configure-patching.sh --self-test                 the fixtures below
#
# WHY THIS EXISTS
#
# SecurityUpdatesPending (a week) and RebootRequired (three days) already say
# when a host has fallen behind. What nothing said was how each host is meant
# to keep up. The Packer template, heimdall and golem each enable
# unattended-upgrades in their own runbooks, and the rest were whatever their
# installer left, so "should this host reboot itself tonight?" had no written
# answer. This writes one, per ring:
#
#   ring 0  canaries (odin, phoenix): security updates daily at 03:30, reboot
#           at 04:00 if one asked. They take a bad update first.
#   ring 1  the rest of the estate's Linux hosts: Thursday 03:30, reboot at
#           04:15.
#   ring 2  family-critical (trinity): Sunday 04:00, and NO automatic reboot.
#           RebootRequired says when one is due; a person picks the window.
#
# Each time is the host's own zone. trinity keeps America/Los_Angeles
# (ADR-0167), so ring 2's 04:00 is house time. golem is on house time too, so
# its ring 1 03:30 is Pacific.
#
# These are staggered windows, not a gate. The canaries usually meet an update
# first, but nothing holds ring 1 until they have run it for a set time: an
# update published on a Wednesday night reaches both on Thursday morning.
#
# WHY THE RUN REFRESHES THE LISTS ITSELF
#
# unattended-upgrade installs from whatever package lists the host already has.
# apt-daily.timer refreshes those at 06:00 and 18:00 plus up to twelve random
# hours, and only when a day has passed, so on a weekly ring the lists can be a
# day old at the slot and the week's updates wait for the next one. prometheus
# did that on 2026-12-03: refreshed 2026-12-02 03:19, ran 03:30 the next day and
# found nothing, refreshed again at 05:39. So the service runs `apt-get update`
# first. A failed or slow refresh is ignored (the "-", and the timeout) and the
# run goes ahead on the old lists: a broken third-party repository must not stop
# security updates. Error-Mode=any makes a failed fetch show in the journal.
#
# WHY NOT ANSIBLE
#
# ansible/ configures the lab domain from phoenix, on VLAN 30, and VLAN 30
# never reaches the trusted segments. Giving it a path into the house to push
# apt settings would trade a written schedule for a new way in. So this runs on
# each host, by hand, like install-agent-collectors.sh.
#
# WHAT IT REFUSES
#
#   - a Proxmox host. Saruman's updates go through its runbook, after a backup,
#     because a bad hypervisor update takes every guest with it.
#   - a host with no ring and no --ring. Guessing is how a family host ends up
#     rebooting itself.
#
# Docker Engine, containerd and the compose plugin are left out of unattended
# runs: an engine upgrade restarts every container on the host. They are
# upgraded by hand in the monthly window, and a plain `apt upgrade` still
# takes them, because this is an unattended-upgrades blacklist, not a hold.
set -euo pipefail

ROOT="${PATCH_ROOT:-}"   # the self-test's stand-in for /
UU_CONF=/etc/apt/apt.conf.d/52homelab-unattended
TIMER_DROPIN=/etc/systemd/system/apt-daily-upgrade.timer.d/homelab-ring.conf
SERVICE_DROPIN=/etc/systemd/system/apt-daily-upgrade.service.d/homelab-ring.conf
NEEDRESTART_CONF=/etc/needrestart/conf.d/50-homelab.conf
RING_RECORD=/usr/local/sbin/homelab-ring-record

# hostname -> ring. A host not here needs --ring, said out loud.
declare -A HOST_RING=(
  [odin]=0 [phoenix]=0
  [prometheus]=1 [oracle]=1 [fenrir]=1 [eden]=1 [golem]=1 [alexander]=1
  [fimbulwinter]=1
  [trinity]=2
)

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

ring_calendar() {
  case "$1" in
    0) printf '*-*-* 03:30' ;;
    1) printf 'Thu *-*-* 03:30' ;;
    2) printf 'Sun *-*-* 04:00' ;;
    *) return 1 ;;
  esac
}
ring_period() {  # seconds between two runs of the ring
  case "$1" in
    0) printf '86400' ;;
    1|2) printf '604800' ;;
    *) return 1 ;;
  esac
}
ring_reboot() {  # "true HH:MM" or "false"
  case "$1" in
    0) printf 'true 04:00' ;;
    1) printf 'true 04:15' ;;
    2) printf 'false' ;;
    *) return 1 ;;
  esac
}

render_uu() {
  local reboot time
  read -r reboot time <<<"$(ring_reboot "$1")"
  cat <<EOF
// Written by scripts/configure-patching.sh for ring $1. Edit the script, not this.
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
// apt appends to a list set in an earlier file, so the packaged origins are
// cleared first. Without this, Debian's default "Debian" origin (point
// releases, not security fixes) would still be installed unattended.
#clear Unattended-Upgrade::Allowed-Origins;
#clear Unattended-Upgrade::Origins-Pattern;
Unattended-Upgrade::Origins-Pattern {
  "origin=\${distro_id},archive=\${distro_codename}-security";
  "origin=\${distro_id}ESMApps,archive=\${distro_codename}-apps-security";
  "origin=\${distro_id}ESM,archive=\${distro_codename}-infra-security";
  "origin=Debian,codename=\${distro_codename}-security,label=Debian-Security";
};
Unattended-Upgrade::Package-Blacklist {
  "docker-ce";
  "docker-ce-cli";
  "containerd.io";
  "docker-compose-plugin";
};
Unattended-Upgrade::Remove-Unused-Kernel-Packages "true";
Unattended-Upgrade::SyslogEnable "true";
Unattended-Upgrade::Automatic-Reboot "${reboot}";
EOF
  if [[ "${reboot}" == true ]]; then
    printf 'Unattended-Upgrade::Automatic-Reboot-WithUsers "true";\n'
    printf 'Unattended-Upgrade::Automatic-Reboot-Time "%s";\n' "${time}"
  fi
}

render_timer() {
  printf '# Written by scripts/configure-patching.sh for ring %s.\n[Timer]\nOnCalendar=\nOnCalendar=%s\nRandomizedDelaySec=0\n' \
    "$1" "$(ring_calendar "$1")"
}

render_service() {
  cat <<EOF
# Written by scripts/configure-patching.sh for ring $1. Refresh the package
# lists before the run, and carry on with the old ones if that fails. After a
# run that finished, record which security updates it left behind.
[Service]
ExecStartPre=-/usr/bin/timeout 10m /usr/bin/apt-get -qq -o APT::Update::Error-Mode=any update
ExecStartPost=-${RING_RECORD}
EOF
}

# WHY A RUN RECORDS WHAT IT MISSED
#
# SecurityUpdatesPending was "security updates pending > 0 for a week". On a
# weekly ring that count never reaches 0: updates published after Thursday's
# run wait for the next one, and new ones land every few days. alexander's
# count went 21, 25, 4, 12, 41, 14, 2, 7, 9, 20 over 2026-12-03..12, never 0,
# so the alert fired on 2026-12-12 although every run had installed what it
# found. The question the alert means to ask is "did a run leave a security
# update behind": held, phased, broken, or blacklisted by mistake. So the run
# answers it. This script runs after unattended-upgrade, on the lists it just
# used, and writes the ring, its period, the time, and each security update
# still upgradable. collect-patch-state.sh turns that into
# homelab_apt_security_missed (the recorded packages still pending now) and
# homelab_apt_ring_last_run_timestamp_seconds, for SecurityUpdatesMissed and
# PatchRingRunOverdue. Written by this script rather than run from a
# checkout, because a lab guest has no checkout to run it from.
render_record() {
  cat <<EOF
#!/bin/sh
# Written by scripts/configure-patching.sh for ring $1. Edit the script, not this.
# Runs after each ring run (ExecStartPost of apt-daily-upgrade.service).
set -u
dir="\${PATCH_RING_DIR:-/var/lib/homelab}"
mkdir -p "\$dir" || exit 1
tmp="\$(mktemp "\$dir/.patch-ring.XXXXXX")" || exit 1
{
  printf 'ring %s\\nperiod %s\\nran %s\\n' $1 $(ring_period "$1") "\$(date +%s)"
  apt list --upgradable 2>/dev/null | awk -F'[/ ]' '\$2 ~ /-security/ { print "missed " \$1 }'
} > "\$tmp" || { rm -f "\$tmp"; exit 1; }
chmod 0644 "\$tmp"
mv -f "\$tmp" "\$dir/patch-ring.state"
EOF
}

render_needrestart() {
  cat <<'EOF'
# Written by scripts/configure-patching.sh. Restart services without asking,
# and never dockerd or containerd: that would stop every container.
$nrconf{restart} = 'a';
$nrconf{override_rc}{qr(^docker)} = 0;
$nrconf{override_rc}{qr(^containerd)} = 0;
EOF
}

resolve_ring() {  # <--ring value or empty> -> ring on stdout
  local given="$1" host
  host="$(hostname -s 2>/dev/null || hostname)"
  if [[ -n "${given}" ]]; then
    ring_calendar "${given}" >/dev/null || die "--ring takes 0, 1 or 2, not '${given}'"
    printf '%s' "${given}"
  elif [[ -n "${HOST_RING[${host}]:-}" ]]; then
    printf '%s' "${HOST_RING[${host}]}"
  else
    die "${host} has no ring in HOST_RING. Pass --ring 0, 1 or 2, and add it to the table in a PR"
  fi
}

refuse_hypervisor() {
  [[ -x "${ROOT}/usr/bin/pveversion" ]] \
    && die "this is a Proxmox host: its updates go through docs/runbooks/schedule-maintenance.md, after a backup"
  return 0
}

files_for() {  # <ring> -> "path<TAB>renderer" lines
  printf '%s\trender_uu\n%s\trender_timer\n%s\trender_service\n%s\trender_needrestart\n%s\trender_record\n' \
    "${UU_CONF}" "${TIMER_DROPIN}" "${SERVICE_DROPIN}" "${NEEDRESTART_CONF}" "${RING_RECORD}"
}

check() {
  local ring="$1" path fn bad=0
  ring_calendar "${ring}" >/dev/null || die "no ring '${ring}'"
  while IFS=$'\t' read -r path fn; do
    if [[ ! -f "${ROOT}${path}" ]]; then
      printf '  MISSING %s\n' "${path}"; bad=1
    elif ! diff -q <("${fn}" "${ring}") "${ROOT}${path}" >/dev/null; then
      printf '  DIFFERS %s (run --install to rewrite it)\n' "${path}"; bad=1
    else
      printf '  OK      %s\n' "${path}"
    fi
  done < <(files_for "${ring}")
  return "${bad}"
}

install_ring() {
  local ring="$1" path fn mode
  ring_calendar "${ring}" >/dev/null || die "no ring '${ring}': nothing written"
  [[ -n "${ROOT}" ]] || ((EUID == 0)) || die "--install needs root"
  refuse_hypervisor
  while IFS=$'\t' read -r path fn; do
    install -d "${ROOT}${path%/*}"
    "${fn}" "${ring}" > "${ROOT}${path}.tmp"
    if [[ "${path}" == "${RING_RECORD}" ]]; then mode=0755; else mode=0644; fi
    chmod "${mode}" "${ROOT}${path}.tmp"
    mv -f "${ROOT}${path}.tmp" "${ROOT}${path}"
  done < <(files_for "${ring}")
  [[ -n "${ROOT}" ]] && return 0
  if ! command -v unattended-upgrade >/dev/null 2>&1 || ! command -v needrestart >/dev/null 2>&1; then
    apt-get install -y unattended-upgrades needrestart
  fi
  systemctl daemon-reload
  # Not `apt-config dump | grep -q`: grep -q exits at the first match, apt-config
  # takes SIGPIPE, and pipefail turns a found pattern into exit 141.
  grep -q 'Unattended-Upgrade::Origins-Pattern' <<<"$(apt-config dump)" \
    || die "apt-config does not show the origins; check ${UU_CONF}"
  printf 'ring %s: security updates %s; reboot: %s\n' "${ring}" "$(ring_calendar "${ring}")" "$(ring_reboot "${ring}")"
  systemctl list-timers apt-daily-upgrade.timer --no-pager | sed -n '1,2p'
}

self_test() {
  local T out fail=0
  T="$(mktemp -d)"
  # shellcheck disable=SC2064  # T is fixed now
  trap "rm -rf '${T}'" RETURN
  ok()  { printf '  PASS %s\n' "$1"; }
  bad() { printf '  FAIL %s\n' "$1"; fail=1; }
  hostname() { printf '%s\n' "${FAKE_HOST}"; }

  out="$(render_uu 0)"
  if [[ "${out}" == *'Automatic-Reboot "true"'* && "${out}" == *'Reboot-Time "04:00"'* ]]; then
    ok "ring 0 reboots itself at 04:00"; else bad "ring 0 reboots itself at 04:00"; fi
  out="$(render_uu 2)"
  if [[ "${out}" == *'Automatic-Reboot "false"'* && "${out}" != *Reboot-Time* ]]; then
    ok "ring 2 never reboots itself"; else bad "ring 2 never reboots itself"; fi
  if [[ "${out}" == *'"docker-ce";'* && "${out}" == *'"containerd.io";'* ]]; then
    ok "docker is left to the monthly window"; else bad "docker is left to the monthly window"; fi
  # shellcheck disable=SC2016  # the literal apt variable is the point
  if [[ "${out}" == *'archive=${distro_codename}-security'* ]]; then
    ok "the apt variables reach apt, unexpanded"; else bad "the apt variables reach apt, unexpanded"; fi
  out="$(render_timer 1)"
  if [[ "${out}" == *$'OnCalendar=\nOnCalendar=Thu *-*-* 03:30'* ]]; then
    ok "ring 1 runs Thursdays, and clears the packaged schedule first"; else bad "ring 1 runs Thursdays"; fi
  out="$(render_service 1)"
  if [[ "${out}" == *$'[Service]\nExecStartPre=-/usr/bin/timeout 10m /usr/bin/apt-get '*$' update\n'* ]]; then
    ok "the run refreshes the lists first, and a failed refresh does not stop it"
  else bad "the run refreshes the lists first"; fi
  if [[ "${out}" != *$'\nExecStart='* ]]; then ok "  and keeps the packaged ExecStart"; else bad "  and keeps the packaged ExecStart"; fi
  if ring_calendar 3 >/dev/null; then bad "ring 3 does not exist"; else ok "ring 3 does not exist"; fi
  if (FAKE_HOST=kitchen-pi resolve_ring "") >/dev/null 2>&1; then
    bad "an unknown host with no --ring is refused"; else ok "an unknown host with no --ring is refused"; fi
  if [[ "$(FAKE_HOST=trinity resolve_ring "")" == 2 ]]; then ok "trinity is ring 2"; else bad "trinity is ring 2"; fi
  if [[ "$(FAKE_HOST=trinity resolve_ring 0)" == 0 ]]; then ok "--ring overrides the table"; else bad "--ring overrides the table"; fi
  out="$(render_uu 1)"
  if [[ "${out}" == *'#clear Unattended-Upgrade::Allowed-Origins;'* && "${out}" == *'#clear Unattended-Upgrade::Origins-Pattern;'* ]]; then
    ok "the packaged origins are cleared, so only security ones remain"; else bad "the packaged origins are cleared"; fi

  ROOT="${T}"
  if (install_ring "") 2>/dev/null; then bad "an empty ring writes nothing"; else ok "an empty ring writes nothing"; fi
  if [[ ! -e "${T}${UU_CONF}" ]]; then ok "  and no file appeared"; else bad "  and no file appeared"; fi
  if check 1 >/dev/null; then bad "check fails before install"; else ok "check fails before install"; fi
  install_ring 1
  if [[ -f "${T}${UU_CONF}" && -f "${T}${TIMER_DROPIN}" && -f "${T}${SERVICE_DROPIN}" && -f "${T}${NEEDRESTART_CONF}" && -x "${T}${RING_RECORD}" ]]; then
    ok "install writes all five, the recorder executable"; else bad "install writes all five, the recorder executable"; fi
  if [[ "$(render_service 1)" == *$'\nExecStartPost=-/usr/local/sbin/homelab-ring-record'* ]]; then
    ok "a finished run records what it left behind"; else bad "a finished run records what it left behind"; fi
  # The recorder, run against a stand-in apt: only the security pockets are
  # recorded, including one listed among several suites.
  mkdir -p "${T}/bin" "${T}/state"
  cat > "${T}/bin/apt" <<'APT'
#!/bin/sh
cat <<'OUT'
Listing...
jq/resolute-security 1.7.1-3ubuntu0.1 amd64 [upgradable from: 1.7.1-3]
gnupg/resolute-updates 2.4.8-2ubuntu2.1 all [upgradable from: 2.4.8-2ubuntu2]
tar/resolute-updates,resolute-security 1.35+dfsg-3.1ubuntu0.1 amd64 [upgradable from: 1.35+dfsg-3.1]
security-misc/resolute 3:24.1 all [upgradable from: 3:24.0]
OUT
APT
  chmod +x "${T}/bin/apt"
  PATH="${T}/bin:${PATH}" PATCH_RING_DIR="${T}/state" sh "${T}${RING_RECORD}"
  out="$(cat "${T}/state/patch-ring.state" 2>/dev/null)"
  if [[ "${out}" == $'ring 1\nperiod 604800\nran '[0-9]*$'\nmissed jq\nmissed tar' ]]; then
    ok "the recorder keeps the ring, its period, the time and only the security updates"
  else bad "the recorder keeps the ring, its period, the time and only the security updates (got ${out@Q})"; fi
  if [[ "$(render_record 0)" == *"period %s"*" 0 86400 "* ]]; then
    ok "ring 0's period is a day"; else bad "ring 0's period is a day"; fi
  if check 1 >/dev/null; then ok "check passes after it"; else bad "check passes after it"; fi
  rm "${T}${SERVICE_DROPIN}"
  if check 1 >/dev/null; then bad "check fails on a host installed before the refresh"
  else ok "check fails on a host installed before the refresh"; fi
  install_ring 1
  if check 2 >/dev/null; then bad "check fails for another ring"; else ok "check fails for another ring"; fi
  mkdir -p "${T}/usr/bin"
  : > "${T}/usr/bin/pveversion"
  chmod +x "${T}/usr/bin/pveversion"
  if (install_ring 1) 2>/dev/null; then bad "a Proxmox host is refused"; else ok "a Proxmox host is refused"; fi
  ROOT=""
  unset -f hostname
  return "${fail}"
}

ACTION="${1:-}"
shift || true
RING_ARG=""
if [[ "${1:-}" == --ring ]]; then RING_ARG="${2:-}"; fi
case "${ACTION}" in
  --self-test) self_test ;;
  # The ring is resolved in an assignment of its own: a failure inside "$(…)"
  # passed as an argument does not stop the call, and an empty ring would
  # write empty settings.
  --print)     r="$(resolve_ring "${RING_ARG}")" || exit 1
               while IFS=$'\t' read -r p f; do printf '==> %s\n' "${p}"; "${f}" "${r}"; done < <(files_for "${r}") ;;
  --check)     r="$(resolve_ring "${RING_ARG}")" || exit 1; check "${r}" ;;
  --install)   r="$(resolve_ring "${RING_ARG}")" || exit 1; install_ring "${r}" ;;
  *)           sed -n '6,9p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
