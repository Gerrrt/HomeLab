#!/usr/bin/env bash
#
# The range host's own controls, for Prometheus (#1651, ADR-0126).
#
# WHAT THIS IS FOR. `collect-pve-firewall-state.sh` reads the Proxmox firewall,
# which is one of the barriers §7's read-back checks on `gandalf`. The others
# are not Proxmox's: the netdev `ingress` table `vmbr1_host_in` that drops what
# the range bridge sends the host (§2), `vmbr0`'s IP forwarding being off (§2),
# and `sshd`'s forwarding being off (§4). On a host that is on by design
# (ADR-0125), the per-session read-back is a gap of days, so this emits those
# controls as metrics and the range rules alert on them. The attack VM's stop
# timer was one of them until ADR-0209 kept `ragnarok` on and retired it;
# `HypervisorGuestStopped` reports the VM now.
#
# HOST ONLY. Every fact here is read on `gandalf` itself — `nft`, `sysctl` and
# `sshd -T`. None is read from inside a guest, so this stays the ADR-0028 class
# ADR-0126 allows across, not guest telemetry.
#
# Usage:
#   collect-range-state.sh              write the .prom to the textfile dir
#   collect-range-state.sh --print      write it to stdout instead
#   collect-range-state.sh --self-test  run the parser fixtures
set -euo pipefail

TEXTFILE_DIR="${TEXTFILE_DIR:-/var/lib/node_exporter/textfile_collector}"
PROM="${TEXTFILE_DIR}/range-state.prom"
HOSTNAME_LABEL="$(hostname)"

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

# 1 when a netdev ingress chain on `vmbr1` drops by default — the barrier that
# stops a rooted target reaching the host (§2, `vmbr1_host_in`). Reads the
# chain's policy from `nft list chain netdev vmbr1_host_in ingress`. An absent
# table (nft prints nothing, or an error to stderr the caller drops) is 0: no
# barrier. `policy accept`, or any chain that is not an ingress hook, is 0 too.
parse_ingress_drop() {
  awk '
    /type[[:space:]]+filter[[:space:]]+hook[[:space:]]+ingress/ { hook = 1 }
    hook && /policy[[:space:]]+drop/ { drop = 1 }
    END { print (drop ? 1 : 0) }
  '
}

# For an `sshd -T` keyword, 0 only when it reads `no`, 1 for any other value,
# and nothing when the keyword is absent. `sshd -T` lowercases its keys and
# prints one setting per line, e.g. `allowtcpforwarding no`. Only `no` disables
# forwarding: AllowTcpForwarding also takes `local` and `remote`, which both
# permit a tunnel, so anything but `no` is the fault (1-is-bad).
parse_sshd_flag() {
  awk -v key="$1" '
    $1 == key { print ($2 == "no") ? 0 : 1; found = 1; exit }
    END { if (!found) exit 0 }
  '
}

is_uint() { [[ "$1" =~ ^[0-9]+$ ]]; }

# The controls that could not be read, comma-separated, or nothing. The range
# rules match `== 1`, so a series left out reads as a pass and nothing notices:
# an `sshd -T` that fails on a bad drop-in, or a sysctl that cannot be read,
# would rewrite the file without those lines and exit 0. Both forwarding
# sysctls exist on `gandalf` (§2's read-back reads both), and `sshd -T` always
# prints both keys, so an empty value is a failed read, never an absent control.
unreadable_controls() {
  local fwd4="$1" fwd6="$2" x11="$3" tcpf="$4" out=()
  is_uint "$fwd4" || out+=("net.ipv4.conf.vmbr0.forwarding")
  is_uint "$fwd6" || out+=("net.ipv6.conf.vmbr0.forwarding")
  [[ "$x11" =~ ^[01]$ ]] || out+=("sshd -T x11forwarding")
  [[ "$tcpf" =~ ^[01]$ ]] || out+=("sshd -T allowtcpforwarding")
  local IFS=,
  printf '%s' "${out[*]}"
}

if [[ "${1:-}" == "--self-test" ]]; then
  fail=0
  check() {
    local name="$1" got="$2" expect="$3"
    if [[ "$got" == "$expect" ]]; then
      printf '\033[0;32m  PASS\033[0m %s\n' "$name"
    else
      printf '\033[0;31m  FAIL\033[0m %s\n       got      %s\n       expected %s\n' "$name" "$got" "$expect"
      fail=1
    fi
  }

  # The table as §2 loads it: an ingress hook with a drop policy.
  check "a loaded vmbr1_host_in ingress chain is a barrier" \
    "$(printf '%s\n' 'chain ingress {
                type filter hook ingress device "vmbr1" priority filter; policy drop;
                counter name "dropped" drop
        }' | parse_ingress_drop)" "1"
  check "an ingress chain that accepts is not a barrier" \
    "$(printf '%s\n' 'chain ingress {
                type filter hook ingress device "vmbr1" priority filter; policy accept;
        }' | parse_ingress_drop)" "0"
  check "no table at all is not a barrier" "$(printf '' | parse_ingress_drop)" "0"
  # A drop policy on some other hook is not the ingress barrier.
  check "a drop on a non-ingress hook does not count" \
    "$(printf '%s\n' 'chain output {
                type filter hook output priority filter; policy drop;
        }' | parse_ingress_drop)" "0"

  check "x11forwarding yes is the fault" \
    "$(printf 'x11forwarding yes\nallowtcpforwarding no\n' | parse_sshd_flag x11forwarding)" "1"
  check "allowtcpforwarding no is clean" \
    "$(printf 'x11forwarding yes\nallowtcpforwarding no\n' | parse_sshd_flag allowtcpforwarding)" "0"
  # AllowTcpForwarding local and remote both permit a tunnel — only no is off.
  check "allowtcpforwarding local is the fault" \
    "$(printf 'allowtcpforwarding local\n' | parse_sshd_flag allowtcpforwarding)" "1"
  check "allowtcpforwarding remote is the fault" \
    "$(printf 'allowtcpforwarding remote\n' | parse_sshd_flag allowtcpforwarding)" "1"
  check "an absent key prints nothing" \
    "$(printf 'permitrootlogin without-password\n' | parse_sshd_flag x11forwarding)" ""
  # sshd -T prints the key once; a value that is a substring must not match.
  check "the key matches the whole field, not a prefix" \
    "$(printf 'x11forwardingtrusted yes\nx11forwarding no\n' | parse_sshd_flag x11forwarding)" "0"

  check "every control read is nothing unreadable" "$(unreadable_controls 0 0 0 0)" ""
  # sshd -T exits non-zero on a bad drop-in and prints nothing, so both keys
  # come back empty; the old collector wrote the file without them.
  check "an empty sshd -T is two unreadable controls" \
    "$(unreadable_controls 0 0 '' '')" "sshd -T x11forwarding,sshd -T allowtcpforwarding"
  check "an unreadable sysctl is named" \
    "$(unreadable_controls '' 0 1 0)" "net.ipv4.conf.vmbr0.forwarding"

  exit $fail
fi

PRINT_ONLY=0
[[ "${1:-}" == "--print" ]] && PRINT_ONLY=1

command -v nft >/dev/null 2>&1 || die "no nft on this host — it is not the range host."

# An absent table makes nft exit non-zero; `|| true` keeps that from aborting
# the collector under `set -e`, so the 0 sample (no barrier) is still written.
ingress_drop="$({ nft list chain netdev vmbr1_host_in ingress 2>/dev/null || true; } | parse_ingress_drop)"
fwd4="$(sysctl -n net.ipv4.conf.vmbr0.forwarding 2>/dev/null || echo "")"
fwd6="$(sysctl -n net.ipv6.conf.vmbr0.forwarding 2>/dev/null || echo "")"
sshd_out="$(sshd -T 2>/dev/null || true)"
x11="$(printf '%s\n' "$sshd_out" | parse_sshd_flag x11forwarding)"
tcpf="$(printf '%s\n' "$sshd_out" | parse_sshd_flag allowtcpforwarding)"

# A control that could not be read writes nothing and fails the unit, as
# collect-pve-firewall-state.sh does: the old file stands, RangeStateStale
# fires on its age, and the journal says which read failed.
bad="$(unreadable_controls "$fwd4" "$fwd6" "$x11" "$tcpf")"
[[ -z "$bad" ]] || die "could not read ${bad}; writing nothing"

emit() {
  printf '# HELP homelab_range_ingress_table_loaded 1 when vmbr1 drops what it sends the host (vmbr1_host_in, build-the-playground.md §2).\n'
  printf '# TYPE homelab_range_ingress_table_loaded gauge\n'
  printf 'homelab_range_ingress_table_loaded{host="%s"} %s\n' "$HOSTNAME_LABEL" "$ingress_drop"

  printf '# HELP homelab_range_forwarding IP forwarding on a bridge; 0 is the wanted state (build-the-playground.md §2).\n'
  printf '# TYPE homelab_range_forwarding gauge\n'
  is_uint "${fwd4}" && printf 'homelab_range_forwarding{host="%s",dev="vmbr0",family="ipv4"} %s\n' "$HOSTNAME_LABEL" "$fwd4"
  is_uint "${fwd6}" && printf 'homelab_range_forwarding{host="%s",dev="vmbr0",family="ipv6"} %s\n' "$HOSTNAME_LABEL" "$fwd6"

  printf '# HELP homelab_range_sshd_forwarding 1 when sshd permits a forwarding kind; 0 is the wanted state (build-the-playground.md §4).\n'
  printf '# TYPE homelab_range_sshd_forwarding gauge\n'
  [[ -n "$x11" ]] && printf 'homelab_range_sshd_forwarding{host="%s",kind="x11"} %s\n' "$HOSTNAME_LABEL" "$x11"
  [[ -n "$tcpf" ]] && printf 'homelab_range_sshd_forwarding{host="%s",kind="tcp"} %s\n' "$HOSTNAME_LABEL" "$tcpf"
  # An absent tcp line must not make emit fail and the write die.
  return 0
}

if ((PRINT_ONLY)); then emit; exit 0; fi

[[ -d "${TEXTFILE_DIR}" ]] || die "no ${TEXTFILE_DIR}"
tmp="${PROM}.$$"
emit > "${tmp}" || { rm -f "${tmp}"; die "could not write ${tmp}"; }
chmod 0644 "${tmp}"
mv -f "${tmp}" "${PROM}"
printf 'range-state host=%s ingress=%s fwd4=%s fwd6=%s x11=%s tcp=%s\n' \
  "$HOSTNAME_LABEL" "$ingress_drop" "${fwd4:-?}" "${fwd6:-?}" "${x11:-?}" "${tcpf:-?}"
