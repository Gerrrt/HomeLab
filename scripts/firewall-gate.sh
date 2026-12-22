#!/bin/sh
# The forced command for prometheus's job key on morpheus (ADR-0150).
#
# Installed on the firewall as /root/bin/homelab-gate by
# scripts/install-firewall-gate.sh, and named in root's authorized_keys as
#
#   restrict,from="10.0.99.20",command="/root/bin/homelab-gate" ssh-ed25519 ...
#
# sshd runs it in place of whatever the client asked for, with the request in
# SSH_ORIGINAL_COMMAND. The request is a VERB and its arguments, never a shell
# command: nothing here passes a word of it to a shell, eval or `sh -s`, and the
# client's stdin is never read. A request that is not one of the verbs below,
# with arguments of the shape that verb takes, is refused with exit 126 and
# logged to the firewall's syslog, which morpheus ships to Loki.
#
#   verb                       what runs                                   used by
#   config-xml                 cat /cf/conf/config.xml                     make backup-firewall,
#                                                                          check-network-inventory
#   gateway-status             pfSsh.php playback gatewaystatus            make gateway-state
#   ping4 ADDR | ping6 ADDR    ping -c 2 -t 5 ADDR, exit status only       make gateway-state
#   ddns-state RESOLVER        the DDNS record check below, one word       make gateway-state
#   cert-enddate 127.0.0.1:P   the notAfter of the local TLS service on P  make gateway-state
#   ups-status NAME            upsc NAME@127.0.0.1 ups.status, then rc=N   make gateway-state
#   pkg-version                pkg version -vRL=                           make pkg-state
#   pkg-count                  pkg info | wc -l                            make pkg-state
#   smart TYPE /dev/NODE       smartctl --json -x -d TYPE /dev/NODE        make smart-state-remote
#   pf-rules                   pfctl -a '*' -sr, a marker, ifconfig        make check-firewall
#   pf-tables NAME...          each table's entries, under @@T NAME        make check-firewall
#   pf-counters                pfctl -a '*' -vsr, each rule's counters     make pf-hygiene
#   arp-table                  arp -an                                     make check-network-inventory
#   version                    this file's sha256                          scripts/install-firewall-gate.sh
#
# Every verb only reads. The key can no longer write a file, change a rule,
# open a shell or forward a port; the switch jump has a user of its own
# (`swjump`, tunnel only, permitopen to the switch and nothing else).
#
# POSIX sh, because it runs under FreeBSD's /bin/sh. HOMELAB_GATE_LIB=1 makes
# sourcing it define the functions and stop, which is how
# collect-gateway-state.sh --self-test exercises the DDNS verdict below.
set -f
umask 077
PATH=/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/sbin:/usr/local/bin
export PATH

GATE_IFCONFIG_MARKER='@@HOMELAB-IFCONFIG@@'

gate_log() { logger -p auth.notice -t homelab-gate "$*" 2>/dev/null || :; }
gate_refuse() {
  gate_log "refused from ${SSH_CLIENT%% *}: $1"
  printf 'homelab-gate: refused: %s\n' "$1" >&2
  exit 126
}

# Argument shapes. Glob classes, not a regex tool, so nothing here depends on
# what grep or expr the firewall has. None admits a leading `-`, so no argument
# can turn into an option of the command it reaches.
gate_is_addr() {
  case $1 in ''|-*|*[!0-9A-Fa-f:.]*) return 1 ;; esac
  [ ${#1} -le 45 ]
}
gate_is_name() {
  case $1 in ''|[!A-Za-z0-9]*|*[!A-Za-z0-9._-]*) return 1 ;; esac
  [ ${#1} -le 64 ]
}
gate_is_table() {
  case $1 in ''|[!A-Za-z0-9_]*|*[!A-Za-z0-9_]*) return 1 ;; esac
  [ ${#1} -le 64 ]
}

# The verdict on one `drill NAME A` answer, given the WAN address as `wan`.
# Prints exactly one of match, stale or unchecked.
#
#   NOERROR, every A equals wan (after any CNAME)  match
#   NOERROR, any A differs, or no A at all         stale — deleted counts
#   NXDOMAIN                                       stale
#   SERVFAIL, REFUSED, no header (timeout)         unchecked
#
# An answer with one right A and one wrong one is stale: a peer picks either.
# collect-gateway-state.sh --self-test runs it against drill's output.
# shellcheck disable=SC2016  # awk's fields, not the shell's
GATE_DDNS_AWK='
  /^;; ->>HEADER<<-/ {
    for (i = 1; i <= NF; i++) if ($i == "rcode:") { rcode = $(i + 1); sub(/,$/, "", rcode) }
  }
  /^;; ANSWER SECTION:/ { inans = 1; next }
  inans && /^[[:space:]]*$/ { inans = 0 }
  inans && $4 == "A" { n++; if ($5 != wan) bad++ }
  END {
    if (rcode == "NXDOMAIN") print "stale"
    else if (rcode != "NOERROR") print "unchecked"
    else if (n == 0 || bad > 0) print "stale"
    else print "match"
  }
'

# Whether the remote path's dynamic DNS name still resolves, at a public
# resolver, to the WAN address (#604). The PHP reads config.xml with pfSense's
# own config API and hands each enabled entry's name and interface address to
# the loop below; both stay on the firewall, and one word comes back.
#
# The name is `host`, or `host.domainname` for the providers pfSense splits
# that way — the rule the Dynamic DNS status widget applies, reproduced because
# it is not in a shared include. `-v6` client types update AAAA records, which
# ADR-0044 decision 3 does not use, and are skipped.
gate_ddns_state() {
  resolver=$1
  entries="$(/usr/local/bin/php 2>/dev/null <<'PHP'
<?php
require_once("config.inc");
require_once("interfaces.inc");
foreach (config_get_path('dyndnses/dyndns', []) as $e) {
  if (!isset($e['enable']) || empty($e['host']) || empty($e['interface'])) continue;
  if (substr($e['type'] ?? '', -3) === '-v6') continue;
  $name = empty($e['domainname']) ? $e['host'] : $e['host'] . '.' . $e['domainname'];
  echo $name, ' ', get_interface_ip($e['interface']), "\n";
}
PHP
)"
  [ -n "$entries" ] || { echo unchecked; return 0; }
  result=match
  while read -r name wan; do
    [ -n "$name" ] || continue
    if [ -z "$wan" ]; then
      v=unchecked
    else
      v="$(drill @"$resolver" "$name" A 2>/dev/null | awk -v wan="$wan" "$GATE_DDNS_AWK")"
    fi
    case "$v" in
      stale) result=stale ;;
      match) ;;
      *) [ "$result" = stale ] || result=unchecked ;;
    esac
  done <<EOF
$entries
EOF
  echo "$result"
}

# The notAfter of the certificate a local TLS service presents, as
# "notAfter=<date>", or "-" when no handshake completed. The second attempt
# admits the old ciphers some management interfaces still offer.
gate_read_end() {
  # $2 is unquoted on purpose: empty, or one option and its value.
  # shellcheck disable=SC2086
  timeout 20 openssl s_client -connect "$1" $2 </dev/null 2>/dev/null \
    | openssl x509 -noout -enddate 2>/dev/null
}
gate_cert_enddate() {
  e="$(gate_read_end "$1" "")"
  [ -n "$e" ] || e="$(gate_read_end "$1" "-cipher DEFAULT@SECLEVEL=0")"
  printf '%s\n' "${e:--}"
}

gate_main() {
  cmd=${SSH_ORIGINAL_COMMAND-}
  [ -n "$cmd" ] || gate_refuse "an interactive login"
  # Nothing a verb takes needs any other character, and refusing them here
  # means no later mistake can hand a shell metacharacter to anything.
  case $cmd in
    *[!A-Za-z0-9._:/@\ -]*) gate_refuse "a character no verb takes" ;;
  esac
  IFS=' '
  # shellcheck disable=SC2086  # split on spaces, globbing off (set -f)
  set -- $cmd
  verb=$1
  shift
  nargs=$#
  want() { [ "$nargs" -eq "$1" ] || gate_refuse "$verb takes $1 argument(s), got $nargs"; }
  # One line per request; a refusal adds a second. Every character here has
  # passed the check above.
  gate_log "request from ${SSH_CLIENT%% *}: $verb${*:+ $*}"
  case $verb in
    config-xml)
      want 0
      exec cat /cf/conf/config.xml ;;
    gateway-status)
      want 0
      exec /usr/local/sbin/pfSsh.php playback gatewaystatus ;;
    ping4|ping6)
      want 1
      gate_is_addr "$1" || gate_refuse "$verb needs an address"
      if [ "$verb" = ping4 ]; then p=ping; else p=ping6; fi
      exec "$p" -c 2 -t 5 "$1" >/dev/null 2>&1 ;;
    ddns-state)
      want 1
      gate_is_addr "$1" || gate_refuse "ddns-state needs a resolver address"
      gate_ddns_state "$1" ;;
    cert-enddate)
      want 1
      port=${1#127.0.0.1:}
      case $port in ''|*[!0-9]*) gate_refuse "cert-enddate takes 127.0.0.1:PORT" ;; esac
      [ "$1" = "127.0.0.1:$port" ] || gate_refuse "cert-enddate takes 127.0.0.1:PORT"
      gate_cert_enddate "$1" ;;
    ups-status)
      want 1
      gate_is_name "$1" || gate_refuse "ups-status needs a UPS name"
      upsc "$1@127.0.0.1" ups.status 2>&1
      echo "rc=$?" ;;
    pkg-version)
      want 0
      exec pkg version -vRL= ;;
    pkg-count)
      want 0
      pkg info | wc -l ;;
    smart)
      want 2
      case $1 in nvme|ata|sat|scsi) ;; *) gate_refuse "smart takes a device type" ;; esac
      case $2 in
        /dev/nvme[0-9]|/dev/nvme[0-9][0-9]|/dev/ada[0-9]|/dev/ada[0-9][0-9]|/dev/da[0-9]|/dev/da[0-9][0-9]) ;;
        *) gate_refuse "smart takes a disk device node" ;;
      esac
      exec smartctl --json -x -d "$1" "$2" ;;
    pf-rules)
      want 0
      pfctl -a '*' -sr
      echo "$GATE_IFCONFIG_MARKER"
      ifconfig ;;
    pf-counters)
      want 0
      exec pfctl -a '*' -vsr ;;
    pf-tables)
      [ "$nargs" -ge 1 ] && [ "$nargs" -le 128 ] || gate_refuse "pf-tables takes 1 to 128 table names"
      for t in "$@"; do gate_is_table "$t" || gate_refuse "pf-tables takes table names"; done
      for t in "$@"; do
        echo "@@T $t"
        pfctl -t "$t" -T show 2>/dev/null || :
      done ;;
    arp-table)
      want 0
      exec arp -an ;;
    version)
      want 0
      exec sha256 -q "$0" ;;
    *)
      gate_refuse "an unknown verb, $(printf '%.40s' "$verb")" ;;
  esac
}

[ "${HOMELAB_GATE_LIB:-}" = 1 ] || gate_main
