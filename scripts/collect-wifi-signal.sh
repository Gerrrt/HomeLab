#!/usr/bin/env bash
#
# A Wi-Fi host's link quality and signal level, as metrics.
#
# Usage: scripts/collect-wifi-signal.sh [--print]
#        scripts/collect-wifi-signal.sh --self-test
#
# WHY. heimdall reaches trinity over Hicks's Wi-Fi, and the wall goes stale
# whenever that link does. build-heimdall.md reads the signal once, by hand,
# at the build (-45 dBm on 2026-11-17), and the 2026-11-23 audit found gaps of
# up to ten minutes; nothing watched the link between the two. node_exporter
# already counts the link going down and up (node_network_carrier_changes_total,
# from its default netclass collector), but its wifi collector is off by
# default and Raspberry Pi OS ships no `iw`, so the signal itself is
# nowhere. The kernel's /proc/net/wireless has it.
#
# WHAT IT WRITES, per wireless interface:
#
#   homelab_wifi_signal_dbm{device}     the signal level, in dBm
#   homelab_wifi_link_quality{device}   the driver's link quality figure
#
# and homelab_wifi_read 1, or 0 when /proc/net/wireless gave no interface it
# could parse, so a broken read never looks like a quiet link. A failed read
# also exits non-zero, so the unit fails and DisplayUnitFailed says so.
#
# WHERE. Like collect-pi-throttle.sh: the unit sets TEXTFILE_DIR to Debian's
# prometheus-node-exporter directory on heimdall; the default is the Alloy
# agents'.
set -uo pipefail

TEXTFILE_DIR="${TEXTFILE_DIR:-/var/lib/node_exporter/textfile_collector}"
PROM="${TEXTFILE_DIR}/wifi-signal.prom"
WIRELESS="${WIRELESS:-/proc/net/wireless}"

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

# /proc/net/wireless on stdin -> the .prom text on stdout. Returns 1 when no
# interface line could be read.
#   Inter-| sta-|   Quality        |   Discarded packets ...
#    face | tus | link level noise |  nwid  crypt ...
#    wlan0: 0000   65.  -45.  -256        0      0 ...
render() {
  local line dev _status link level rest rows=""
  while IFS= read -r line; do
    [[ "${line}" =~ ^[[:space:]]*([A-Za-z0-9_.-]+):[[:space:]]+(.*)$ ]] || continue
    dev="${BASH_REMATCH[1]}"
    read -r _status link level rest <<<"${BASH_REMATCH[2]}"
    link="${link%.}"; level="${level%.}"
    [[ "${link}" =~ ^-?[0-9]+$ && "${level}" =~ ^-?[0-9]+$ ]] || continue
    rows+="${dev} ${link} ${level}"$'\n'
  done
  printf '# HELP homelab_wifi_read 1 when /proc/net/wireless gave at least one interface this could read.\n'
  printf '# TYPE homelab_wifi_read gauge\n'
  if [[ -z "${rows}" ]]; then
    printf 'homelab_wifi_read 0\n'
    return 1
  fi
  printf 'homelab_wifi_read 1\n'
  printf '# HELP homelab_wifi_signal_dbm The interface'"'"'s signal level in dBm, from /proc/net/wireless.\n'
  printf '# TYPE homelab_wifi_signal_dbm gauge\n'
  while read -r dev link level; do
    [[ -n "${dev}" ]] && printf 'homelab_wifi_signal_dbm{device="%s"} %d\n' "${dev}" "${level}"
  done <<<"${rows}"
  printf '# HELP homelab_wifi_link_quality The driver'"'"'s link quality figure, from /proc/net/wireless.\n'
  printf '# TYPE homelab_wifi_link_quality gauge\n'
  while read -r dev link level; do
    [[ -n "${dev}" ]] && printf 'homelab_wifi_link_quality{device="%s"} %d\n' "${dev}" "${link}"
  done <<<"${rows}"
  # Explicitly: the loop's last test is the here-string's trailing empty line,
  # which would otherwise be this function's status.
  return 0
}

# Where render reads from. A missing or unreadable /proc/net/wireless is a
# failed read like any other: render then reads nothing and writes
# homelab_wifi_read 0. A bare `< "${WIRELESS}"` fails before render runs and
# would install an empty file instead.
wireless_source() {
  if [[ -r "${WIRELESS}" ]]; then
    printf '%s' "${WIRELESS}"
  else
    printf 'cannot read %s\n' "${WIRELESS}" >&2
    printf '/dev/null'
  fi
}

self_test() {
  local fail=0 out header
  check() {
    if [[ "$2" == *"$3"* ]]; then printf '  PASS %s\n' "$1"; else printf '  FAIL %s\n' "$1"; fail=1; fi
  }
  header=$'Inter-| sta-|   Quality        |   Discarded packets               | Missed | WE\n face | tus | link level noise |  nwid  crypt   frag  retry   misc | beacon | 22\n'
  out="$(printf '%s wlan0: 0000   65.  -45.  -256        0      0      0      0      0        0\n' "${header}" | render)"
  check "a connected interface gives its signal" "${out}" 'homelab_wifi_signal_dbm{device="wlan0"} -45'
  check "  and its link quality" "${out}" 'homelab_wifi_link_quality{device="wlan0"} 65'
  check "  and says it was read" "${out}" 'homelab_wifi_read 1'
  if printf '%s wlan0: 0000   65.  -45.  -256 0 0 0 0 0 0\n' "${header}" | render >/dev/null; then
    printf '  PASS   and returns zero\n'
  else
    printf '  FAIL   and returns zero\n'; fail=1
  fi
  out="$(printf '%s wlan0: 0000   20.  -82.  -256 0 0 0 0 0 0\n wlan1: 0000   70.  -40.  -256 0 0 0 0 0 0\n' "${header}" | render)"
  check "two interfaces give two signals" "${out}" 'homelab_wifi_signal_dbm{device="wlan1"} -40'
  check "  the weak one included" "${out}" 'homelab_wifi_signal_dbm{device="wlan0"} -82'
  out="$(printf '%s' "${header}" | render)"
  check "a radio with no association reads as not read" "${out}" 'homelab_wifi_read 0'
  if [[ "${out}" == *homelab_wifi_signal_dbm\{* ]]; then
    printf '  FAIL   and writes no signal\n'; fail=1
  else
    printf '  PASS   and writes no signal\n'
  fi
  if printf '%s' "${header}" | render >/dev/null; then
    printf '  FAIL   and returns non-zero\n'; fail=1
  else
    printf '  PASS   and returns non-zero\n'
  fi
  out="$(printf '%s wlan0: 0000   garbage\n' "${header}" | render)"
  check "a line it cannot read is skipped, not guessed" "${out}" 'homelab_wifi_read 0'
  # The whole run, as the unit does it, with no /proc/net/wireless at all.
  local dir rc=0
  dir="$(mktemp -d)"
  WIRELESS="${dir}/absent" TEXTFILE_DIR="${dir}" "${BASH_SOURCE[0]}" 2>/dev/null || rc=$?
  check "a missing /proc/net/wireless writes homelab_wifi_read 0" "$(cat "${dir}/wifi-signal.prom" 2>/dev/null)" 'homelab_wifi_read 0'
  if ((rc != 0)); then printf '  PASS   and exits non-zero\n'; else printf '  FAIL   and exits non-zero\n'; fail=1; fi
  rm -rf "${dir}"
  return "${fail}"
}

case "${1:-}" in
  --self-test) self_test; exit $? ;;
  --print)     render < "$(wireless_source)"; exit $? ;;
  '') ;;
  *) die "unknown argument: $1" ;;
esac

[[ -d "${TEXTFILE_DIR}" ]] || die "no ${TEXTFILE_DIR}"
tmp="$(mktemp "${TEXTFILE_DIR}/.wifi-signal.XXXXXX")" || die "cannot write in ${TEXTFILE_DIR}"
rc=0
render < "$(wireless_source)" > "${tmp}" || rc=$?
chmod 0644 "${tmp}"
mv -f "${tmp}" "${PROM}"
exit "${rc}"
