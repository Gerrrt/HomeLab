#!/usr/bin/env bash
#
# Kernel audit rules on the hosts that hold the estate's keys, shipped to Loki
# through the journal (ADR-0208).
#
#   scripts/install-host-audit.sh --print            the rules this host would get
#   sudo scripts/install-host-audit.sh --install     install auditd and the rules, open the journal's audit socket, then --check
#   sudo scripts/install-host-audit.sh --check       the rules are installed as written, loaded, and a canary read reaches the journal
#   scripts/install-host-audit.sh --target USER@HOST [--check]   the same on a host with no checkout, over ssh and sudo
#   scripts/install-host-audit.sh --self-test
#
# WHERE: prometheus, trinity and oracle. Each holds something a foothold
# would go for: an SSH key that reaches another host, the age key that opens
# the stack secrets, or the authorized_keys that pin the backup keys to
# oracle's gate (ADR-0204). Run it on prometheus and trinity from the
# checkout; oracle has none, so from the Mac with --target atropos@10.0.99.30.
#
# WHAT IT WATCHES, each line with a key the Loki rules read:
#
#   homelab_ssh       writes to authorized_keys and authorized_keys2 of root
#                     and of every user with a home in /home, and a rename or
#                     removal of their .ssh, which would take the watch with
#                     it. A home with no .ssh has the directory watched until
#                     one appears. And sshd_config, with its .d.
#   homelab_agekey    any read of a sops age key directory
#                     (~/.config/sops/age) by a program other than sops.
#   homelab_sudoers   /etc/sudoers and /etc/sudoers.d.
#   homelab_accounts  /etc/passwd, shadow, group, gshadow.
#   homelab_persist   /etc/systemd/system, cron, /etc/ld.so.preload.
#   homelab_audit     /etc/audit and journald's own configuration.
#   homelab_canary    one file, read by --check to prove the path end to end.
#
# The first three page (HostCredentialTouched), the next three warn
# (HostPersistenceChanged), and the canary is ignored by both.
#
# HOW IT REACHES LOKI. auditd keeps its own log in /var/log/audit; the
# kernel also multicasts each record, and systemd-journald-audit.socket puts
# them in the journal with _TRANSPORT=audit. Alloy's journal source already
# ships the journal and labels the transport, so nothing changes in Alloy.
#
# The rules are generated, not copied: which homes exist, and where sops is,
# differ per host. --print shows the result, and --check fails if the
# installed file is not what this host would get now, for example after a
# user or a key directory was added. Run --install again then.

set -uo pipefail

RULES_FILE="${HOMELAB_AUDIT_RULES:-/etc/audit/rules.d/50-homelab.rules}"
CANARY="/etc/homelab/audit-canary"
# Existence checks look under ROOT, so the self-test can give a fake host.
# The rules always name the real paths.
ROOT="${HOMELAB_AUDIT_ROOT:-}"

die() { printf 'install-host-audit: %s\n' "$*" >&2; exit 1; }
ok()  { printf '  ok   %s\n' "$*"; }
bad() { printf '  FAIL %s\n' "$*"; FAILED=1; }
FAILED=0

# The homes to watch: root's, and each directory in /home.
homes() {
  printf '/root\n'
  local h
  for h in "${ROOT}"/home/*/; do
    [[ -d "${h}" ]] || continue
    h="${h%/}"
    printf '/home/%s\n' "${h##*/}"
  done
}

# sops's real path, for the one program allowed to read the age key. Empty
# where sops is not installed, and then every read is reported.
sops_path() {
  if [[ -n "${HOMELAB_AUDIT_SOPS+x}" ]]; then
    printf '%s' "${HOMELAB_AUDIT_SOPS}"
    return
  fi
  local s
  s="$(command -v sops 2>/dev/null)" || return 0
  readlink -f "${s}"
}

generate() {
  local h sops arch
  sops="$(sops_path)"
  printf '## Written by scripts/install-host-audit.sh (ADR-0208). Edit that, not this.\n'
  printf '## Regenerate with: sudo scripts/install-host-audit.sh --install\n\n'

  printf '## homelab_ssh\n'
  printf -- '-w /etc/ssh/sshd_config -p wa -k homelab_ssh\n'
  printf -- '-w /etc/ssh/sshd_config.d -p wa -k homelab_ssh\n'
  while read -r h; do
    if [[ -d "${ROOT}${h}/.ssh" ]]; then
      printf -- '-w %s/.ssh/authorized_keys -p wa -k homelab_ssh\n' "${h}"
      printf -- '-w %s/.ssh/authorized_keys2 -p wa -k homelab_ssh\n' "${h}"
      # A file watch hangs on its directory, so moving .ssh aside and making a
      # new one would leave both files unwatched. The move itself is caught.
      for arch in b64 b32; do
        printf -- '-a always,exit -F arch=%s -S rename,renameat,renameat2,rmdir -F path=%s/.ssh -k homelab_ssh\n' "${arch}" "${h}"
      done
    elif [[ -d "${ROOT}${h}" ]]; then
      printf -- '-w %s/.ssh -p wa -k homelab_ssh\n' "${h}"
    fi
  done < <(homes)

  printf '\n## homelab_agekey\n'
  while read -r h; do
    [[ -d "${ROOT}${h}/.config/sops/age" ]] || continue
    for arch in b64 b32; do
      if [[ -n "${sops}" ]]; then
        printf -- '-a always,exit -F arch=%s -F dir=%s/.config/sops/age -F perm=r -F exe!=%s -k homelab_agekey\n' "${arch}" "${h}" "${sops}"
      else
        printf -- '-a always,exit -F arch=%s -F dir=%s/.config/sops/age -F perm=r -k homelab_agekey\n' "${arch}" "${h}"
      fi
    done
  done < <(homes)

  printf '\n## homelab_sudoers\n'
  printf -- '-w /etc/sudoers -p wa -k homelab_sudoers\n'
  printf -- '-w /etc/sudoers.d -p wa -k homelab_sudoers\n'

  printf '\n## homelab_accounts\n'
  for f in passwd shadow group gshadow; do
    printf -- '-w /etc/%s -p wa -k homelab_accounts\n' "${f}"
  done

  printf '\n## homelab_persist\n'
  # cron is every place it reads, run-parts directories included: a script
  # dropped in /etc/cron.daily runs as root as surely as a cron.d line.
  for f in /etc/systemd/system /etc/cron.d /etc/crontab /etc/cron.hourly /etc/cron.daily \
      /etc/cron.weekly /etc/cron.monthly /var/spool/cron /etc/ld.so.preload; do
    printf -- '-w %s -p wa -k homelab_persist\n' "${f}"
  done

  printf '\n## homelab_audit\n'
  printf -- '-w /etc/audit -p wa -k homelab_audit\n'
  printf -- '-w /etc/systemd/journald.conf -p wa -k homelab_audit\n'
  printf -- '-w /etc/systemd/journald.conf.d -p wa -k homelab_audit\n'

  printf '\n## homelab_canary\n'
  printf -- '-w %s -p r -k homelab_canary\n' "${CANARY}"
}

# The keys a generated file uses, one per line.
# The keys the rule lines carry. Only rule lines: each section's heading
# names its key too, whether or not the host gets any of its rules.
keys_of() { grep -E '^-[wa] ' | grep -oE 'homelab_[a-z]+$' | sort -u; }

check() {
  ((EUID == 0)) || die "--check needs root (auditctl -l): sudo $0 --check"
  local want loaded k t0 i seen
  want="$(generate)"
  if [[ -f "${RULES_FILE}" ]] && [[ "$(cat "${RULES_FILE}")" == "${want}" ]]; then
    ok "${RULES_FILE} is what this host gets"
  else
    bad "${RULES_FILE} is missing or differs from --print: run --install"
  fi
  loaded="$(auditctl -l 2>/dev/null)"
  for k in $(keys_of <<<"${want}"); do
    if grep -q "key=${k}\$\|-k ${k}\$" <<<"${loaded}"; then
      ok "the kernel holds the ${k} rules"
    else
      bad "the kernel holds no ${k} rule: sudo augenrules --load"
    fi
  done
  # An age key with no sops to exempt would page on every deploy's decrypt.
  if grep -qx homelab_agekey <<<"$(keys_of <<<"${want}")"; then
    if [[ -n "$(sops_path)" ]]; then
      ok "reads of the age key by $(sops_path) are not reported"
    else
      bad "this host has an age key and sops is not on root's PATH, so every decrypt would page"
    fi
  fi
  if [[ "$(systemctl is-active systemd-journald-audit.socket 2>/dev/null)" == active ]]; then
    ok "systemd-journald-audit.socket is active"
  else
    bad "systemd-journald-audit.socket is not active: run --install"
  fi
  # The whole path on this host: the rule fires, and journald stores it.
  t0="$(date +%s)"
  cat "${CANARY}" >/dev/null 2>&1 || bad "cannot read ${CANARY}"
  for i in 1 2 3 4 5 6 7 8 9 10; do
    seen="$(journalctl -q -o cat _TRANSPORT=audit --since "@${t0}" 2>/dev/null)"
    if grep -qF 'key="homelab_canary"' <<<"${seen}"; then
      ok "a read of ${CANARY} reached the journal (${i}s); Alloy ships it from there"
      break
    fi
    ((i == 10)) && bad "a read of ${CANARY} did not reach the journal in 10s"
    sleep 1
  done
  return "${FAILED}"
}

install_all() {
  ((EUID == 0)) || die "--install needs root: sudo $0 --install"
  if ! command -v auditctl >/dev/null 2>&1; then
    DEBIAN_FRONTEND=noninteractive apt-get install -y -q auditd || die "apt-get install auditd failed"
  fi
  if grep -qx homelab_agekey <<<"$(keys_of <<<"$(generate)")" && [[ -z "$(sops_path)" ]]; then
    die "this host has an age key and sops is not on root's PATH: every decrypt would page. Install sops first"
  fi
  systemctl enable --now auditd.service || die "could not start auditd"
  # audit 4 loads rules.d from its own oneshot, audit-rules.service, which
  # auditd's start pulls in. Loading ours while it runs interleaves the two
  # loads and the kernel answers "Rule exists". Starting a oneshot waits for
  # it to finish, and is a no-op once it has.
  if systemctl cat audit-rules.service >/dev/null 2>&1; then
    systemctl start audit-rules.service || die "audit-rules.service failed: systemctl status audit-rules.service"
  fi
  install -d -m 0755 /etc/homelab || die "could not make /etc/homelab"
  if [[ ! -f "${CANARY}" ]]; then
    printf 'read by install-host-audit.sh --check\n' > "${CANARY}" || die "could not write ${CANARY}"
    chmod 0600 "${CANARY}" || die "could not chmod ${CANARY}"
  fi
  generate > "${RULES_FILE}.new" || die "could not write ${RULES_FILE}.new"
  chmod 0640 "${RULES_FILE}.new" || die "could not chmod ${RULES_FILE}.new"
  mv -f "${RULES_FILE}.new" "${RULES_FILE}" || die "could not move ${RULES_FILE}.new into place"
  augenrules --load || die "augenrules --load failed: read the line it names in ${RULES_FILE}"
  if [[ "$(systemctl is-active systemd-journald-audit.socket 2>/dev/null)" != active ]]; then
    # systemd refuses to start a socket whose service is already running
    # ("already active, refusing"), and journald always is. So enable it, which
    # makes journald want it, and restart journald: the restart starts the
    # socket first, since a socket is ordered before its service.
    systemctl enable systemd-journald-audit.socket || die "could not enable systemd-journald-audit.socket"
    systemctl restart systemd-journald.service || die "could not restart systemd-journald"
    [[ "$(systemctl is-active systemd-journald-audit.socket 2>/dev/null)" == active ]] \
      || die "systemd-journald-audit.socket did not start with journald: systemctl status systemd-journald-audit.socket"
  fi
  printf 'installed %s and loaded it; checking:\n' "${RULES_FILE}"
  check
}

remote() {
  local target="$1" mode="$2" tmp
  # The copy runs under sudo, so its name is made by mktemp on the far side:
  # a fresh 0600 file with a name nobody could have guessed, which another
  # account there cannot have made first or swap before the sudo run. A name
  # from this side's $$ could be pre-created by any local user.
  tmp="$(ssh -o ConnectTimeout=10 "${target}" 'mktemp /tmp/install-host-audit.XXXXXXXX' </dev/null | tr -d '\r')"
  [[ "${tmp}" == /tmp/install-host-audit.* ]] || die "could not make a temporary file on ${target}"
  ssh -o ConnectTimeout=10 "${target}" "cat > ${tmp}" < "${BASH_SOURCE[0]}" || die "could not copy this script to ${target}"
  ssh -t -o ConnectTimeout=10 "${target}" "sudo bash ${tmp} ${mode}; rc=\$?; rm -f ${tmp}; exit \$rc"
}

self_test() {
  local d out pass=0 fail=0 rules k ruled
  d="$(mktemp -d)"
  trap 'rm -rf "${d}"' RETURN
  # t NAME RESULT: RESULT is 0 for a pass, as a command's status would be.
  t() { if (($2 == 0)); then pass=$((pass + 1)); printf '  PASS %s\n' "$1"; else fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; fi; }
  has() { grep -qxF -- "$1" <<<"${out}"; echo $?; }
  twice() { [[ "$(grep -cF -- "$1" <<<"${out}")" == 2 ]]; echo $?; }
  hasnt() { if grep -qF -- "$1" <<<"${out}"; then echo 1; else echo 0; fi; }

  mkdir -p "${d}/root/.ssh" "${d}/home/robo/.ssh" "${d}/home/robo/.config/sops/age" "${d}/home/nokeys"
  out="$(ROOT="${d}" HOMELAB_AUDIT_SOPS=/usr/local/bin/sops generate)"
  t "a home with .ssh gets authorized_keys watched" "$(has '-w /home/robo/.ssh/authorized_keys -p wa -k homelab_ssh')"
  t "and authorized_keys2" "$(has '-w /home/robo/.ssh/authorized_keys2 -p wa -k homelab_ssh')"
  t "root is watched like a user" "$(has '-w /root/.ssh/authorized_keys -p wa -k homelab_ssh')"
  t "moving .ssh aside is caught on both arches" \
    "$(twice '-S rename,renameat,renameat2,rmdir -F path=/home/robo/.ssh -k homelab_ssh')"
  t "a home with no .ssh has the directory watched" "$(has '-w /home/nokeys/.ssh -p wa -k homelab_ssh')"
  for k in hourly daily weekly monthly; do
    t "/etc/cron.${k} is watched as persistence" "$(has "-w /etc/cron.${k} -p wa -k homelab_persist")"
  done
  t "the age key is watched for reads other than sops, on both arches" \
    "$(twice '-F dir=/home/robo/.config/sops/age -F perm=r -F exe!=/usr/local/bin/sops -k homelab_agekey')"
  t "a home with no age key gets no agekey rule" "$(hasnt 'nokeys/.config')"
  t "no line names the fake root" "$(hasnt "${d}")"
  t "every rule line carries a homelab_ key" \
    "$(grep -E '^-[wa]' <<<"${out}" | grep -cvE ' -k homelab_[a-z]+$')"
  out="$(ROOT="${d}" HOMELAB_AUDIT_SOPS='' generate)"
  t "without sops, every read of the age key is reported" \
    "$(has '-a always,exit -F arch=b64 -F dir=/home/robo/.config/sops/age -F perm=r -k homelab_agekey')"

  mkdir -p "${d}/bare/root" "${d}/bare/home/atropos"
  out="$(ROOT="${d}/bare" HOMELAB_AUDIT_SOPS='' generate)"
  t "a host with no age key has no agekey rule, so needs no sops" \
    "$(if grep -qx homelab_agekey <<<"$(keys_of <<<"${out}")"; then echo 1; else echo 0; fi)"
  out="$(ROOT="${d}" HOMELAB_AUDIT_SOPS='' generate)"

  # The Loki rules read every key but the canary, and nothing else.
  rules="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/stacks/observability/loki/rules/security.rules.yaml"
  ruled="$(grep -oE 'key="homelab_\([a-z|]+\)"' "${rules}" | sed -E 's/.*\(([a-z|]+)\).*/\1/' \
    | tr '|' '\n' | sed 's/^/homelab_/' | sort -u)"
  for k in $(keys_of <<<"${out}"); do
    [[ ${k} == homelab_canary ]] && continue
    grep -qx -- "${k}" <<<"${ruled}"
    t "the Loki rules read ${k}" "$?"
  done
  grep -qx homelab_canary <<<"${ruled}"
  t "the Loki rules leave the canary alone" "$((! $?))"

  printf '%d passed, %d failed\n' "${pass}" "${fail}"
  ((fail == 0))
}

TARGET=''
MODE=''
while (($#)); do
  case "$1" in
    --target) TARGET="${2:-}"; [[ -n "${TARGET}" ]] || die "--target needs USER@HOST"; shift 2 ;;
    --print|--install|--check|--self-test) MODE="$1"; shift ;;
    *) die "unknown argument: $1" ;;
  esac
done

if [[ -n "${TARGET}" ]]; then
  case "${MODE}" in
    ''|--install) remote "${TARGET}" --install ;;
    --check|--print) remote "${TARGET}" "${MODE}" ;;
    *) die "--target takes --install, --check or --print" ;;
  esac
  exit $?
fi

case "${MODE}" in
  --print)     generate ;;
  --install)   install_all ;;
  --check)     check ;;
  --self-test) self_test ;;
  *) grep -E '^#   (sudo )?scripts/install-host-audit' "${BASH_SOURCE[0]}" | sed 's/^# \{0,3\}//'; exit 2 ;;
esac
