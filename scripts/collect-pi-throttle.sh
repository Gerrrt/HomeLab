#!/usr/bin/env bash
#
# The Raspberry Pi's own throttle and under-voltage flags, as metrics.
#
# Usage: scripts/collect-pi-throttle.sh [--print]
#        scripts/collect-pi-throttle.sh --self-test
#
# WHY. `vcgencmd get_throttled` is the only place a Pi says its supply is
# short. build-heimdall.md checks it once, by hand, when the Pi is built
# ("throttled must read 0x0"). Nothing looked again. A tired USB-C supply, or a
# cable swapped for one that cannot carry 5 A, shows up as an under-voltage
# flag long before it shows up as a Pi that resets at random, and DisplayHot
# cannot see it: under-voltage throttles a cool SoC.
#
# WHAT IT WRITES. One series per flag, 0 or 1, from the bit field
# get_throttled prints (Raspberry Pi's documentation of vcgencmd):
#
#   bit  0  under_voltage_now          bit 16  under_voltage_since_boot
#   bit  1  freq_capped_now            bit 17  freq_capped_since_boot
#   bit  2  throttled_now              bit 18  throttled_since_boot
#   bit  3  soft_temp_limit_now        bit 19  soft_temp_limit_since_boot
#
# and homelab_pi_throttle_read 1, or 0 when vcgencmd gave nothing it could
# parse, so a broken read never looks like a healthy Pi.
#
# WHERE. heimdall runs Debian's prometheus-node-exporter, whose textfile
# directory is /var/lib/prometheus/node-exporter, not the Alloy agents'. The
# unit sets TEXTFILE_DIR; the default here is the agents' so the script reads
# like its siblings.
set -uo pipefail

TEXTFILE_DIR="${TEXTFILE_DIR:-/var/lib/node_exporter/textfile_collector}"
PROM="${TEXTFILE_DIR}/pi-throttle.prom"
VCGENCMD="${VCGENCMD:-/usr/bin/vcgencmd}"

FLAGS=(
  "0 under_voltage_now"
  "1 freq_capped_now"
  "2 throttled_now"
  "3 soft_temp_limit_now"
  "16 under_voltage_since_boot"
  "17 freq_capped_since_boot"
  "18 throttled_since_boot"
  "19 soft_temp_limit_since_boot"
)

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

# `throttled=0x50005` on stdin -> the .prom text on stdout. An unreadable
# line gives homelab_pi_throttle_read 0 and no flag series, and returns 1.
render() {
  local line value hex bit name
  IFS= read -r line || line=""
  printf '# HELP homelab_pi_throttle_read 1 when vcgencmd get_throttled was read and parsed.\n'
  printf '# TYPE homelab_pi_throttle_read gauge\n'
  if [[ "${line}" =~ ^throttled=0x([0-9a-fA-F]{1,8})$ ]]; then
    hex="${BASH_REMATCH[1]}"
    value=$((16#${hex}))
    printf 'homelab_pi_throttle_read 1\n'
    printf '# HELP homelab_pi_throttle_flag One get_throttled flag: 1 set, 0 clear. _now is the present state, _since_boot latches until reboot.\n'
    printf '# TYPE homelab_pi_throttle_flag gauge\n'
    for f in "${FLAGS[@]}"; do
      read -r bit name <<<"${f}"
      printf 'homelab_pi_throttle_flag{flag="%s"} %d\n' "${name}" $(((value >> bit) & 1))
    done
  else
    printf 'homelab_pi_throttle_read 0\n'
    return 1
  fi
}

self_test() {
  local fail=0 out
  check() {
    if [[ "$2" == *"$3"* ]]; then printf '  PASS %s\n' "$1"; else printf '  FAIL %s\n' "$1"; fail=1; fi
  }
  out="$(printf 'throttled=0x0\n' | render)"
  check "a healthy Pi reads every flag clear" "${out}" 'homelab_pi_throttle_flag{flag="under_voltage_since_boot"} 0'
  check "  and says it was read" "${out}" 'homelab_pi_throttle_read 1'
  out="$(printf 'throttled=0x50005\n' | render)"
  check "0x50005 sets under-voltage now" "${out}" 'homelab_pi_throttle_flag{flag="under_voltage_now"} 1'
  check "  and throttled now" "${out}" 'homelab_pi_throttle_flag{flag="throttled_now"} 1'
  check "  and under-voltage since boot" "${out}" 'homelab_pi_throttle_flag{flag="under_voltage_since_boot"} 1'
  check "  and leaves the frequency cap clear" "${out}" 'homelab_pi_throttle_flag{flag="freq_capped_now"} 0'
  out="$(printf 'throttled=0x10000\n' | render)"
  check "a past under-voltage alone sets only its latch" "${out}" 'homelab_pi_throttle_flag{flag="under_voltage_now"} 0'
  out="$(printf 'VCHI initialization failed\n' | render)"
  check "an error line reads as not read" "${out}" 'homelab_pi_throttle_read 0'
  if [[ "${out}" == *homelab_pi_throttle_flag* ]]; then
    printf '  FAIL   and writes no flags\n'; fail=1
  else
    printf '  PASS   and writes no flags\n'
  fi
  out="$(: | render)"
  check "no output at all reads as not read" "${out}" 'homelab_pi_throttle_read 0'
  if printf 'garbage\n' | render >/dev/null; then
    printf '  FAIL   an unreadable answer returns non-zero\n'; fail=1
  else
    printf '  PASS   an unreadable answer returns non-zero\n'
  fi
  return "${fail}"
}

case "${1:-}" in
  --self-test) self_test; exit $? ;;
  --print)     "${VCGENCMD}" get_throttled 2>/dev/null | render; exit $? ;;
  '') ;;
  *) die "unknown argument: $1" ;;
esac

[[ -d "${TEXTFILE_DIR}" ]] || die "no ${TEXTFILE_DIR}"
tmp="$(mktemp "${TEXTFILE_DIR}/.pi-throttle.XXXXXX")" || die "cannot write in ${TEXTFILE_DIR}"
# A failed or unparseable read still publishes homelab_pi_throttle_read 0,
# then exits non-zero: the unit fails, and DisplayUnitFailed says the
# supply is no longer being watched. With pipefail, a vcgencmd that exits
# non-zero fails the run as well as one whose answer cannot be read.
rc=0
"${VCGENCMD}" get_throttled 2>/dev/null | render > "${tmp}" || rc=$?
chmod 0644 "${tmp}"
mv -f "${tmp}" "${PROM}"
exit "${rc}"
