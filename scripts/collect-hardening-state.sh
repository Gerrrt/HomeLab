#!/usr/bin/env bash
#
# Whether `Saruman` is still the host harden-saruman.md and ADR-0107 leave.
#
# THE GAP. A read-only audit of `Saruman` on 2026-11-13 found eleven things,
# and docs/runbooks/harden-saruman.md closed them; the audit closed 2026-11-30.
# Every section of that runbook ends with a check, and a person ran each one
# once. On 2026-12-01 a re-check found §6's already failing again: the
# 2026-11-29 upgrade's `autoremove` had left an `rc` kernel package
# (proxmox-kernel-7.0.14-28-pve-signed) behind, and nothing had said so. The
# existing collectors watch patches, certificates, SMART, the firewall switch,
# thin pools, guests and the Zeek mirror, and none of them the hardening. This
# runs each runbook check on a timer.
#
# WHAT IT READS. One check per runbook fact, published as 1 (as the runbook
# leaves it) or 0. As in collect-appliance-state.sh (#1577), whose shape this
# copies, a check whose input cannot be read is 0, never 1: an `sshd -T` that
# errored is not an sshd that passed. The journal line names the failed checks.
#
#   check             source                                 the fact
#   sshd              harden-saruman.md §1  keys only, no X11, as `sshd -T` reads it
#   root_tfa          §2                    root@pam has an enabled TOTP factor
#   api_tokens        §3                    the API tokens are exactly the ones the repo declares
#   apt_sources       §4                    exactly the four source files, each URI an allowed one
#   rpcbind           §5                    both units masked, nothing listening on 111
#   rc_kernels        §6                    no kernel package left in `rc`
#   boot_kernels      §6                    /boot holds only kernels `proxmox-boot-tool` selects
#   guest_stop_cap    ADR-0107              down=90 on the four ordered guests, 150-153
#   upsmon_exit       ADR-0107              SHUTDOWNEXIT no in upsmon.conf
#   nut_order         ADR-0107              nut-monitor ordered Before=pve-guests.service
#   snapshots         (housekeeping)        no snapshot older than SNAPSHOT_MAX_DAYS
#
# NOTHING READ LEAVES THE HOST AS A VALUE. No token ID, package, kernel, URI,
# guest or snapshot name is a label. Prometheus sees `check="<name>"` and 0 or
# 1, so a failing check says which runbook section to re-run, and the journal
# line (`journalctl -u homelab-hardening-state`) says no more than that either.
#
# SNAPSHOTS ARE NOT IN THE RUNBOOK, and are here because a snapshot left behind
# pins the thin pool's old blocks and, on `ramuh` and `titan`, is what the
# fs-freeze hangs came from. A snapshot named `clean` is exempt: it is the
# deliberate baseline test-the-dotfiles-layers.md §3 and build-the-playground.md
# take, and is meant to be old. Any other snapshot older than
# SNAPSHOT_MAX_DAYS is one somebody forgot.
#
# WHAT IT CANNOT CATCH. Whoever has root on `Saruman` can stop this timer, edit
# this script or write 1s to the file. It catches drift by accident: an
# upgrade, a quick fix, a token made for a test. That is the drift that has
# happened here.
#
# THE ALLOWLISTS are the runbook's own outcomes and are written below, so a
# change to the runbook is a change here in the same PR.
#
# Usage: scripts/collect-hardening-state.sh [--print | --self-test]
#        --print      writes to stdout instead of the textfile directory
#        --self-test  runs the parsers against fixtures
set -uo pipefail

TEXTFILE_DIR="${TEXTFILE_DIR:-/var/lib/node_exporter/textfile_collector}"
# Not a job name in install-timers.sh's JOBS table: collect-patch-state.sh's
# header has the reason.
PROM="${TEXTFILE_DIR}/hardening-state.prom"
HOSTNAME_LABEL="$(hostname)"

# §3. The tokens build-the-jumpbox.md declares, as `user!tokenid`, and no other.
ALLOWED_TOKENS="phoenix@pve!builder"
# §4's table: the four files `ls /etc/apt/sources.list.d/` should print.
ALLOWED_APT_SOURCES="ceph.sources debian.sources hpe-mcp.list proxmox.sources"
# What those files may point at, trailing slash dropped. A filename says nothing
# about its contents: a second Debian mirror inside debian.sources, which the
# audit found, passes a filename check and fails this one.
ALLOWED_APT_URIS="http://deb.debian.org/debian http://security.debian.org/debian-security"
ALLOWED_APT_URIS+=" http://download.proxmox.com/debian/pve http://download.proxmox.com/debian/ceph-tentacle"
ALLOWED_APT_URIS+=" https://downloads.linux.hpe.com/SDR/repo/mcp"
# ADR-0107: the four ordered guests whose stop is capped at 90 s.
ORDERED_GUESTS="150 151 152 153"
# Long enough for an exercise that spans a weekend and its write-up; short
# enough that a forgotten one is found inside the fortnight.
SNAPSHOT_MAX_DAYS=7
# The deliberate baselines (see the header).
SNAPSHOT_EXEMPT="clean"
PVE_CONF_DIRS="/etc/pve/qemu-server /etc/pve/lxc"

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

# --- The parsers. Each reads its input on stdin (or from the arguments it
# names) and returns 0 when the fact is as the runbook leaves it.

# `sshd -T`: the four settings §1's drop-in sets. sshd -T lowercases keywords
# and prints each once. Four must be seen, so a missing line is not a pass.
sshd_ok() {
  awk '
    $1 == "permitrootlogin"              { seen++; if ($2 != "without-password") bad = 1 }
    $1 == "passwordauthentication"       { seen++; if ($2 != "no") bad = 1 }
    $1 == "kbdinteractiveauthentication" { seen++; if ($2 != "no") bad = 1 }
    $1 == "x11forwarding"                { seen++; if ($2 != "no") bad = 1 }
    END { exit (seen == 4 && !bad) ? 0 : 1 }
  '
}

# `pvesh get /access/tfa/root@pam --output-format json` on stdin: an enabled
# TOTP entry. An absent `enable` is enabled, as Proxmox reads it. jq's -e makes
# false or null a non-zero exit, and bad JSON is one too.
tfa_ok() {
  jq -e 'type == "array" and any(.[]; .type == "totp" and (.enable // 1) != 0)' >/dev/null 2>&1
}

# `pvesh get /access/users --full 1 --output-format json` on stdin: the set of
# `user!tokenid` is exactly ALLOWED_TOKENS. A token added is drift (§3's
# builder2), and so is the declared one gone. No users at all fails: root@pam
# always exists, so an empty list means the read went wrong.
tokens_ok() {
  local got
  got="$(jq -r 'if type == "array" and length > 0
                then [.[] | .userid as $u | (.tokens // [])[] | "\($u)!\(.tokenid)"] | sort | join(" ")
                else error("no users") end' 2>/dev/null)" || return 1
  [[ "${got}" == "$(printf '%s\n' ${ALLOWED_TOKENS} | sort | paste -sd' ')" ]]
}

# Words on stdin, every one in the allowed list $1, and at least one word.
subset_ok() {
  local allowed="$1"
  awk -v allowed="${allowed}" '
    BEGIN { n = split(allowed, a, " "); for (i = 1; i <= n; i++) ok[a[i]] = 1 }
    { for (i = 1; i <= NF; i++) { seen++; if (!($i in ok)) bad = 1 } }
    END { exit (seen && !bad) ? 0 : 1 }
  '
}

# Words on stdin are exactly the list $1: every one allowed, and every allowed
# one present. For sources.list.d, where §4 leaves all four files: a missing
# debian.sources passes a subset check and loses the security updates (review
# on #1942).
set_eq_ok() {
  local want="$1"
  awk -v want="${want}" '
    BEGIN { n = split(want, a, " "); for (i = 1; i <= n; i++) ok[a[i]] = 1 }
    { for (i = 1; i <= NF; i++) { if (!($i in ok)) bad = 1; else if (!seen[$i]++) found++ } }
    END { exit (!bad && found == n) ? 0 : 1 }
  '
}

# Active apt source lines on stdin, .list and deb822 alike: every URI is one
# ALLOWED_APT_URIS names. From collect-appliance-state.sh, which has the
# reasoning, with one addition: a deb822 field continues on indented lines
# until the next field or a blank line, and apt reads URIs from those too, so
# an unlisted mirror on a continuation line is checked like any other (review
# on #1942). No URI at all fails.
apt_uris_ok() {
  awk -v allowed="${ALLOWED_APT_URIS}" '
    BEGIN { n = split(allowed, a, " "); for (i = 1; i <= n; i++) ok[a[i]] = 1 }
    function check(u) { sub(/\/+$/, "", u); seen++; if (!(u in ok)) bad = 1 }
    /^[[:space:]]*$/ { inuris = 0; next }
    /^#/ { next }
    /^[[:space:]]/ && inuris { for (i = 1; i <= NF; i++) if ($i != ".") check($i); next }
    /^[[:space:]]*#/ { next }
    { inuris = 0 }
    $1 == "deb" || $1 == "deb-src" {
      i = 2
      if ($i ~ /^\[/) { while ($i !~ /\]$/ && i < NF) i++; i++ }
      check($i)
    }
    tolower($1) == "uris:" { inuris = 1; for (i = 2; i <= NF; i++) check($i) }
    END { exit (seen && !bad) ? 0 : 1 }
  '
}

# `systemctl is-enabled rpcbind.socket rpcbind.service` on stdin: two lines,
# both `masked`. `disabled` is not enough: §5 masks them so that another unit's
# dependency cannot start them again.
masked_ok() {
  awk '{ n++; if ($1 != "masked") bad = 1 } END { exit (n == 2 && !bad) ? 0 : 1 }'
}

# `ss -H -lntu` on stdin: nothing on port 111, on any address or protocol. No
# listener at all fails: sshd is always one, so empty output means ss did not
# run.
no_port_111_ok() {
  awk 'NF >= 5 { seen++; if ($5 ~ /:111$/) bad = 1 } END { exit (seen && !bad) ? 0 : 1 }'
}

# `dpkg-query -W -f '${db:Status-Abbrev} ${Package}\n'` on stdin: no kernel
# package in `rc` (removed, configuration left). The status is padded to three
# characters, so `rc ` is the field. No package at all fails.
rc_kernels_ok() {
  awk '
    NF >= 2 { seen++ }
    $1 == "rc" && $2 ~ /^(proxmox-kernel|pve-kernel|linux-image)-/ { bad = 1 }
    END { exit (seen && !bad) ? 0 : 1 }
  '
}

# $1 is `proxmox-boot-tool kernel list`'s output, stdin is `ls /boot`. Every
# vmlinuz-<version> in /boot is a version the list selects. Neither may be
# empty: a host with no kernel in /boot did not boot from it, and a list with
# none in it is a tool that failed.
boot_kernels_ok() {
  local selected="$1"
  awk -v sel="${selected}" '
    BEGIN {
      n = split(sel, lines, "\n")
      for (i = 1; i <= n; i++) if (lines[i] ~ /^[0-9]+\.[0-9]+\.[0-9]+-[0-9]+-pve$/) { ok[lines[i]] = 1; nsel++ }
    }
    /^vmlinuz-/ { v = substr($0, 9); seen++; if (!(v in ok)) bad = 1 }
    END { exit (nsel && seen && !bad) ? 0 : 1 }
  '
}

# A guest's config file on stdin: its own `startup:` line, in the section
# before the first snapshot's `[name]`, carries down=90.
down90_ok() {
  awk '
    /^\[/ { exit }
    /^startup:/ { found = 1; if ($0 !~ /(^startup:[[:space:]]*|,)down=90(,|[[:space:]]*$)/) bad = 1 }
    END { exit (found && !bad) ? 0 : 1 }
  '
}

# upsmon.conf on stdin: one active SHUTDOWNEXIT, and it says no. upsmon reads
# the last one it meets, so a second line saying yes is drift even after a no.
upsmon_exit_ok() {
  awk '
    /^[[:space:]]*#/ { next }
    toupper($1) == "SHUTDOWNEXIT" { n++; v = tolower($2) }
    END { exit (n == 1 && v == "no") ? 0 : 1 }
  '
}

# `systemctl show nut-monitor -p Before` on stdin: pve-guests.service is in it.
# systemd stops units in the reverse of start order, so Before= here is what
# keeps the monitor logged in until the guests are down.
nut_order_ok() {
  awk -F= '$1 == "Before" { n = split($2, u, " "); for (i = 1; i <= n; i++) if (u[i] == "pve-guests.service") ok = 1 }
           END { exit ok ? 0 : 1 }'
}

# Guest config files on stdin, concatenated: no snapshot but an exempt one is
# older than SNAPSHOT_MAX_DAYS. $1 is now in epoch seconds. A snapshot's
# section is `[name]`; its `snaptime:` is when it was taken. `[PENDING]` and
# `[special:...]` are not snapshots and carry no snaptime.
snapshots_ok() {
  local now="$1"
  awk -v now="${now}" -v max="$((SNAPSHOT_MAX_DAYS * 86400))" -v exempt="${SNAPSHOT_EXEMPT}" '
    BEGIN { n = split(exempt, e, " "); for (i = 1; i <= n; i++) ex[e[i]] = 1 }
    /^\[/ { name = substr($0, 2, length($0) - 2); next }
    /^snaptime:/ && !(name in ex) { if (now - $2 > max) bad = 1 }
    END { exit bad ? 1 : 0 }
  '
}

# --- --self-test

if [[ "${1:-}" == "--self-test" ]]; then
  command -v jq >/dev/null || die "jq is needed for the token and TFA parsers"
  fail=0
  expect() {
    local name="$1" want="$2" rc
    shift 2
    "$@" && rc=0 || rc=1
    if [[ "${rc}" == "${want}" ]]; then
      printf '\033[0;32m  PASS\033[0m %s\n' "${name}"
    else
      printf '\033[0;31m  FAIL\033[0m %s: returned %s, expected %s\n' "${name}" "${rc}" "${want}"
      fail=1
    fi
  }
  # shellcheck disable=SC2329 # called through expect "$@"
  feed() { local input="$1"; shift; printf '%s\n' "${input}" | "$@"; }

  # What Saruman printed on 2026-12-01.
  SSHD_GOOD="port 22
permitrootlogin without-password
passwordauthentication no
kbdinteractiveauthentication no
x11forwarding no"
  expect "sshd: §1's settings pass" 0 feed "${SSHD_GOOD}" sshd_ok
  expect "sshd: the main file's PermitRootLogin yes winning fails" 1 feed "${SSHD_GOOD/permitrootlogin without-password/permitrootlogin yes}" sshd_ok
  expect "sshd: passwords back on fails" 1 feed "${SSHD_GOOD/passwordauthentication no/passwordauthentication yes}" sshd_ok
  expect "sshd: X11 back on fails" 1 feed "${SSHD_GOOD/x11forwarding no/x11forwarding yes}" sshd_ok
  expect "sshd: a missing setting fails" 1 feed "$(printf '%s\n' "${SSHD_GOOD}" | grep -v kbdinteractive)" sshd_ok
  expect "sshd: empty output (sshd -T failed) fails" 1 feed "" sshd_ok

  expect "tfa: TOTP and recovery keys pass" 0 feed '[{"type":"recovery","enable":1},{"type":"totp","enable":1}]' tfa_ok
  expect "tfa: TOTP with no enable field passes" 0 feed '[{"type":"totp"}]' tfa_ok
  expect "tfa: recovery keys alone fail" 1 feed '[{"type":"recovery","enable":1}]' tfa_ok
  expect "tfa: a disabled TOTP fails" 1 feed '[{"type":"totp","enable":0}]' tfa_ok
  expect "tfa: no factors fail" 1 feed '[]' tfa_ok
  expect "tfa: an error instead of JSON fails" 1 feed 'no such user' tfa_ok

  USERS_GOOD='[{"userid":"phoenix@pve","tokens":[{"tokenid":"builder","expire":0,"privsep":0}]},{"userid":"root@pam","tokens":[]}]'
  expect "tokens: builder alone passes" 0 feed "${USERS_GOOD}" tokens_ok
  expect "tokens: builder2 back fails" 1 feed '[{"userid":"phoenix@pve","tokens":[{"tokenid":"builder"},{"tokenid":"builder2"}]},{"userid":"root@pam"}]' tokens_ok
  expect "tokens: a token on another user fails" 1 feed '[{"userid":"phoenix@pve","tokens":[{"tokenid":"builder"}]},{"userid":"root@pam","tokens":[{"tokenid":"test"}]}]' tokens_ok
  expect "tokens: builder gone fails" 1 feed '[{"userid":"phoenix@pve","tokens":[]},{"userid":"root@pam"}]' tokens_ok
  expect "tokens: no users (the read failed) fails" 1 feed '[]' tokens_ok
  expect "tokens: an error instead of JSON fails" 1 feed 'ipcc_send_rec failed' tokens_ok

  expect "apt files: §4's four pass" 0 feed "ceph.sources
debian.sources
hpe-mcp.list
proxmox.sources" set_eq_ok "${ALLOWED_APT_SOURCES}"
  # The case a subset check missed (review on #1942).
  expect "apt files: debian.sources gone fails" 1 feed "ceph.sources
hpe-mcp.list
proxmox.sources" set_eq_ok "${ALLOWED_APT_SOURCES}"
  expect "apt files: 1password.list back fails" 1 feed "1password.list
ceph.sources
debian.sources
hpe-mcp.list
proxmox.sources" set_eq_ok "${ALLOWED_APT_SOURCES}"
  expect "apt files: none listed fails" 1 feed "" set_eq_ok "${ALLOWED_APT_SOURCES}"

  # What Saruman's four files held on 2026-12-01, concatenated as c_apt does.
  APT_GOOD="Types: deb
URIs: http://download.proxmox.com/debian/ceph-tentacle
Suites: trixie
Components: no-subscription

Types: deb
URIs: http://deb.debian.org/debian/
Suites: trixie trixie-updates
Components: main contrib non-free-firmware

Types: deb
URIs: http://security.debian.org/debian-security/
Suites: trixie-security
Components: main contrib non-free-firmware
deb [signed-by=/usr/share/keyrings/hpe-mcp.gpg] https://downloads.linux.hpe.com/SDR/repo/mcp trixie/current non-free
Types: deb
URIs: http://download.proxmox.com/debian/pve
Suites: trixie
Components: pve-no-subscription"
  expect "apt: the measured origins pass" 0 feed "${APT_GOOD}" apt_uris_ok
  expect "apt: the second Debian mirror the audit found fails" 1 feed "${APT_GOOD}

Types: deb
URIs: http://ftp.us.debian.org/debian/
Suites: trixie" apt_uris_ok
  expect "apt: pve-dbgsym inside proxmox.sources fails" 1 feed "${APT_GOOD}
Types: deb
URIs: http://download.proxmox.com/debian/pve-dbgsym
Suites: trixie" apt_uris_ok
  # deb822 continuation lines (review on #1942).
  expect "apt: an unlisted mirror on a URIs: continuation line fails" 1 feed "Types: deb
URIs: http://deb.debian.org/debian/
 http://ftp.us.debian.org/debian/
Suites: trixie" apt_uris_ok
  expect "apt: an allowed URI on a continuation line passes" 0 feed "Types: deb
URIs:
 http://deb.debian.org/debian/
Suites: trixie" apt_uris_ok
  expect "apt: an indented line under another field is not a URI" 0 feed "Types: deb
URIs: http://deb.debian.org/debian/
Signed-By:
 -----BEGIN PGP PUBLIC KEY BLOCK-----
 .
 mQINBF
Suites: trixie" apt_uris_ok
  expect "apt: no source at all fails" 1 feed "" apt_uris_ok

  expect "rpcbind: both masked pass" 0 feed "masked
masked" masked_ok
  expect "rpcbind: one only disabled fails" 1 feed "masked
disabled" masked_ok
  expect "rpcbind: one line (systemctl failed part-way) fails" 1 feed "masked" masked_ok

  SS_GOOD="tcp   LISTEN 0 128          0.0.0.0:22    0.0.0.0:*
tcp   LISTEN 0 4096               *:8006        *:*
udp   UNCONN 0 0          127.0.0.1:323   0.0.0.0:*"
  expect "port 111: nothing on it passes" 0 feed "${SS_GOOD}" no_port_111_ok
  expect "port 111: rpcbind on tcp fails" 1 feed "${SS_GOOD}
tcp   LISTEN 0 4096         0.0.0.0:111   0.0.0.0:*" no_port_111_ok
  expect "port 111: rpcbind on udp v6 fails" 1 feed "${SS_GOOD}
udp   UNCONN 0 0               [::]:111      [::]:*" no_port_111_ok
  expect "port 111: port 1110 is not 111" 0 feed "${SS_GOOD}
tcp   LISTEN 0 4096         0.0.0.0:1110  0.0.0.0:*" no_port_111_ok
  expect "port 111: empty output (ss failed) fails" 1 feed "" no_port_111_ok

  DPKG_GOOD="ii  proxmox-kernel-6.8
ii  proxmox-kernel-6.8.12-43-pve-signed
ii  proxmox-kernel-7.0.14-31-pve-signed
rc  libmagic1:amd64
rc  systemd-boot"
  expect "rc kernels: rc libraries but no kernel pass" 0 feed "${DPKG_GOOD}" rc_kernels_ok
  # The one the 2026-12-01 re-check found.
  expect "rc kernels: the 2026-11-29 leftover fails" 1 feed "${DPKG_GOOD}
rc  proxmox-kernel-7.0.14-28-pve-signed" rc_kernels_ok
  expect "rc kernels: an old pve-kernel name fails" 1 feed "${DPKG_GOOD}
rc  pve-kernel-6.2.16-20-pve" rc_kernels_ok
  expect "rc kernels: no packages (dpkg-query failed) fails" 1 feed "" rc_kernels_ok

  PBT_GOOD="Manually selected kernels:
None.

Automatically selected kernels:
6.8.12-43-pve
7.0.14-30-pve
7.0.14-31-pve"
  BOOT_GOOD="config-6.8.12-43-pve
efi
grub
initrd.img-7.0.14-31-pve
memtest86+x64.efi
pve
vmlinuz-6.8.12-43-pve
vmlinuz-7.0.14-30-pve
vmlinuz-7.0.14-31-pve"
  expect "boot: every kernel selected passes" 0 feed "${BOOT_GOOD}" boot_kernels_ok "${PBT_GOOD}"
  # §6's audit finding: installed, in /boot, and not selected.
  expect "boot: an unselected 6.8.12-9 fails" 1 feed "${BOOT_GOOD}
vmlinuz-6.8.12-9-pve" boot_kernels_ok "${PBT_GOOD}"
  expect "boot: an empty selection (the tool failed) fails" 1 feed "${BOOT_GOOD}" boot_kernels_ok ""
  expect "boot: no kernel in /boot fails" 1 feed "efi
grub" boot_kernels_ok "${PBT_GOOD}"

  CONF_GOOD="boot: order=scsi0
name: bahamut
startup: order=1,up=120,down=90

[clean]
startup: order=1,up=120
snaptime: 1700000000"
  expect "down=90: the guest's own line passes" 0 feed "${CONF_GOOD}" down90_ok
  expect "down=90: down=900 is not 90" 1 feed "${CONF_GOOD/down=90/down=900}" down90_ok
  expect "down=90: no down at all fails" 1 feed "${CONF_GOOD/,down=90/}" down90_ok
  expect "down=90: only a snapshot's line carrying it fails" 1 feed "name: bahamut
startup: order=1,up=120

[s]
startup: order=1,up=120,down=90" down90_ok
  expect "down=90: no startup line fails" 1 feed "name: bahamut" down90_ok
  expect "down=90: down first in the list passes" 0 feed "startup: down=90,order=1" down90_ok

  expect "upsmon: SHUTDOWNEXIT no passes" 0 feed "MONITOR ups@10.0.30.1 1 user pass secondary
SHUTDOWNEXIT no" upsmon_exit_ok
  expect "upsmon: commented out fails" 1 feed "# SHUTDOWNEXIT no" upsmon_exit_ok
  expect "upsmon: yes fails" 1 feed "SHUTDOWNEXIT yes" upsmon_exit_ok
  expect "upsmon: a later yes overriding fails" 1 feed "SHUTDOWNEXIT no
SHUTDOWNEXIT yes" upsmon_exit_ok
  expect "upsmon: an empty file fails" 1 feed "" upsmon_exit_ok

  expect "nut order: Before=pve-guests passes" 0 feed "Before=pve-guests.service nut.target shutdown.target" nut_order_ok
  expect "nut order: the drop-in gone fails" 1 feed "Before=nut.target shutdown.target" nut_order_ok
  expect "nut order: a similarly named unit is not it" 1 feed "Before=pve-guests.service.d nut.target" nut_order_ok
  expect "nut order: empty (no such unit) fails" 1 feed "" nut_order_ok

  NOW=1800000000
  OLD=$((NOW - 30 * 86400)); NEW=$((NOW - 86400))
  expect "snapshots: none passes" 0 feed "name: titan
startup: order=3" snapshots_ok "${NOW}"
  expect "snapshots: an old clean passes" 0 feed "name: dot-ubuntu

[clean]
snaptime: ${OLD}" snapshots_ok "${NOW}"
  expect "snapshots: a day-old one passes" 0 feed "name: titan

[pre-exercise]
snaptime: ${NEW}" snapshots_ok "${NOW}"
  expect "snapshots: a month-old one fails" 1 feed "name: titan

[pre-exercise]
snaptime: ${OLD}" snapshots_ok "${NOW}"
  expect "snapshots: PENDING is not a snapshot" 0 feed "name: titan

[PENDING]
memory: 8192" snapshots_ok "${NOW}"

  exit "${fail}"
fi

PRINT_ONLY=0
[[ "${1:-}" == "--print" ]] && PRINT_ONLY=1
((EUID == 0)) || die "run as root: sshd -T, /etc/pve/priv and the API need it"
command -v jq >/dev/null || die "no jq: apt-get install jq"

# --- The checks, in the order the runbook applies them.

declare -A result=()
order=()
record() {
  local name="$1"
  shift
  order+=("${name}")
  if "$@"; then result[${name}]=1; else result[${name}]=0; fi
}

# Each check's command is in a function so `record` runs it whole, pipes
# included (pipefail), and a failure anywhere in it is a 0.
c_sshd()      { sshd -T 2>/dev/null | sshd_ok; }
# The API rather than tfa.cfg: the file exists once any user has had a factor,
# and holds secrets this script has no reason to open.
c_root_tfa()  { [[ -s /etc/pve/priv/tfa.cfg ]] \
                  && pvesh get /access/tfa/root@pam --output-format json 2>/dev/null | tfa_ok; }
c_tokens()    { pvesh get /access/users --full 1 --output-format json 2>/dev/null | tokens_ok; }
# sources.list carries no active line, the directory holds §4's four files and
# no other,
# and every URI apt would read from them is an allowed one.
c_apt() {
  if [[ -e /etc/apt/sources.list ]]; then
    [[ -f /etc/apt/sources.list && -r /etc/apt/sources.list ]] || return 1
    local rc=0
    grep -qE '^[[:space:]]*deb(-src)?[[:space:]]' /etc/apt/sources.list || rc=$?
    ((rc == 1)) || return 1
  fi
  find /etc/apt/sources.list.d -mindepth 1 -printf '%f\n' 2>/dev/null \
    | set_eq_ok "${ALLOWED_APT_SOURCES}" || return 1
  local f files=()
  for f in /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources; do
    [[ -e "${f}" ]] || continue
    [[ -f "${f}" && -r "${f}" ]] || return 1
    files+=("${f}")
  done
  ((${#files[@]})) && cat "${files[@]}" | apt_uris_ok
}
# is-enabled exits non-zero for `masked`, so its status is not the answer;
# masked_ok reads the two words.
c_rpcbind()   { { systemctl is-enabled rpcbind.socket rpcbind.service 2>/dev/null || true; } | masked_ok \
                  && ss -H -lntu 2>/dev/null | no_port_111_ok; }
c_rc_kernels() { dpkg-query -W -f '${db:Status-Abbrev} ${Package}\n' 2>/dev/null | rc_kernels_ok; }
c_boot()      { local sel; sel="$(proxmox-boot-tool kernel list 2>/dev/null)" \
                  && find /boot -mindepth 1 -maxdepth 1 -printf '%f\n' 2>/dev/null \
                     | boot_kernels_ok "${sel}"; }
c_down90()    { local id; for id in ${ORDERED_GUESTS}; do
                  [[ -r "/etc/pve/qemu-server/${id}.conf" ]] || return 1
                  down90_ok < "/etc/pve/qemu-server/${id}.conf" || return 1
                done; }
c_upsmon()    { [[ -r /etc/nut/upsmon.conf ]] && upsmon_exit_ok < /etc/nut/upsmon.conf; }
c_nut_order() { systemctl show nut-monitor.service -p Before 2>/dev/null | nut_order_ok; }
# Every guest's config, read straight from pmxcfs rather than through
# `qm listsnapshot` per guest, which takes each guest's lock. No config at all
# fails: this host always holds guests, so none means /etc/pve was not mounted.
c_snapshots() { local d f files=()
                 for d in ${PVE_CONF_DIRS}; do
                   for f in "${d}"/*.conf; do [[ -e "${f}" ]] && files+=("${f}"); done
                 done
                 ((${#files[@]})) || return 1
                 local all; all="$(cat "${files[@]}")" || return 1
                 printf '%s\n' "${all}" | snapshots_ok "$(date +%s)"; }

record sshd           c_sshd
record root_tfa       c_root_tfa
record api_tokens     c_tokens
record apt_sources    c_apt
record rpcbind        c_rpcbind
record rc_kernels     c_rc_kernels
record boot_kernels   c_boot
record guest_stop_cap c_down90
record upsmon_exit    c_upsmon
record nut_order      c_nut_order
record snapshots      c_snapshots

failed=()
for name in "${order[@]}"; do ((result[${name}])) || failed+=("${name}"); done

emit() {
  printf '# HELP homelab_hardening_check 1 when this fact is as harden-saruman.md or ADR-0107 leaves it, 0 when not or unreadable.\n'
  printf '# TYPE homelab_hardening_check gauge\n'
  for name in "${order[@]}"; do
    printf 'homelab_hardening_check{host="%s",check="%s"} %s\n' "${HOSTNAME_LABEL}" "${name}" "${result[${name}]}"
  done
}

if ((PRINT_ONLY)); then
  emit
  exit 0
fi

[[ -d "${TEXTFILE_DIR}" ]] || die "no ${TEXTFILE_DIR}: deploy-agent.sh creates it"

# Written beside the target and renamed: collect-patch-state.sh has the reason.
tmp="${PROM}.$$"
emit > "${tmp}" || { rm -f "${tmp}"; die "could not write ${tmp}"; }
chmod 0644 "${tmp}"
mv -f "${tmp}" "${PROM}"

if ((${#failed[@]})); then
  printf 'hardening-state host=%s FAILED: %s\n' "${HOSTNAME_LABEL}" "${failed[*]}"
else
  printf 'hardening-state host=%s all %d checks pass\n' "${HOSTNAME_LABEL}" "${#order[@]}"
fi
