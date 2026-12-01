#!/usr/bin/env bash
#
# Point prometheus's unattended jobs at a key of their own (ADR-0152).
#
# The jobs log in to five places, as the users below, and nowhere else. Until
# 2026-11-30 they did it with robo's default key, which is also a key on the
# operator's GitHub account, so any host that ran `ssh-import-id gh:Gerrrt`
# trusted it with no options. The jobs now hold ~/.ssh/id_ed25519_jobs, which is
# on no account and authorised only on these five logins, each with the options
# ADR-0150 and the host's own runbook give it.
#
# This writes ~/.ssh/config.d/20-jobs-key.conf for the user that runs the
# timers. robo's ~/.ssh/config includes config.d/ first, so these blocks pick
# the key for exactly these (user, host) pairs, with IdentitiesOnly so the
# default key is never offered there. Everything else robo does, a push to
# GitHub included, keeps its own key.
#
#   user              host          job
#   root, admin       10.0.99.1     every morpheus collector, the firewall
#                                   export, check-firewall (the gate, ADR-0150)
#   swjump            10.0.99.1     the switch export's tunnel-only jump
#   backup            10.7.7.2      the switch export itself
#   atropos           10.0.99.30    every off-host copy, and the wiki dump
#   frodo             10.0.40.30    the NAS pull
#
# The key is made here if it does not exist. Authorising it on each host is by
# hand, from that host's runbook, and --check proves the result.
#
# Usage: scripts/install-jobs-key.sh            write the drop-in (and the key)
#        scripts/install-jobs-key.sh --check    the drop-in is as committed,
#                                               each login offers the key alone,
#                                               and each logs in with it
set -euo pipefail

KEY="${HOME}/.ssh/id_ed25519_jobs"
DROPIN="${HOME}/.ssh/config.d/20-jobs-key.conf"

# user,user host — one line per Match block.
PAIRS=(
  "root,admin,swjump 10.0.99.1"
  "backup 10.7.7.2"
  "atropos 10.0.99.30"
  "frodo 10.0.40.30"
)

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
ok()  { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
bad() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; fail=1; }

# Written into the config as is: ssh expands the ~, the shell must not.
# shellcheck disable=SC2088
KEY_IN_CONFIG='~/.ssh/id_ed25519_jobs'

# PASS when the command succeeds, FAIL otherwise.
check() { local yes="$1" no="$2"; shift 2; if "$@"; then ok "$yes"; else bad "$no"; fi; }

render() {
  printf '# Written by scripts/install-jobs-key.sh (ADR-0152). Edit it there, not here.\n'
  printf '# The unattended jobs'"'"' logins, and only those, use the jobs'"'"' own key.\n'
  local pair
  for pair in "${PAIRS[@]}"; do
    printf 'Match user %s host %s\n  IdentityFile %s\n  IdentitiesOnly yes\n' \
      "${pair% *}" "${pair#* }" "$KEY_IN_CONFIG"
  done
  printf 'Match all\n'
}

if [[ "${1:-}" == "--check" ]]; then
  fail=0
  [[ -r "$KEY" ]] || die "no $KEY"
  check "$DROPIN is as committed" "$DROPIN differs from the committed blocks; run without --check" \
    cmp -s "$DROPIN" <(render)
  for pair in "${PAIRS[@]}"; do
    host="${pair#* }"
    users="${pair% *}"
    for user in ${users//,/ }; do
      cfg="$(ssh -G "${user}@${host}" 2>/dev/null)"
      # -G prints the path as configured, ~ and all.
      if grep -qx "identityfile ${KEY_IN_CONFIG}" <<<"$cfg" && grep -qx 'identitiesonly yes' <<<"$cfg" \
         && [[ "$(grep -c '^identityfile ' <<<"$cfg")" == 1 ]]; then
        ok "${user}@${host} offers the jobs' key and nothing else"
      else
        bad "${user}@${host} does not resolve to ${KEY} alone"
      fi
    done
  done
  # And each login works. Harmless reads: the gate's version, the switch's
  # name, and nothing at all on the two hosts that run shell commands. `admin`
  # is root's line on morpheus, so root's login proves it.
  # shellcheck disable=SC2329  # called through check(), which shellcheck cannot follow
  login() { ssh -o BatchMode=yes -o ConnectTimeout=10 -o ControlPath=none "$@" </dev/null >/dev/null 2>&1; }
  check "root@10.0.99.1 logs in (the gate answers)" "root@10.0.99.1 refused the jobs' key" \
    login root@10.0.99.1 version
  # Not -J: that starts a second ssh for swjump, which would not inherit
  # ControlPath=none and could ride a master opened with another key.
  check "swjump@10.0.99.1 -> backup@10.7.7.2 logs in" "the switch export's jump or login refused the jobs' key" \
    login -o 'ProxyCommand=ssh -o BatchMode=yes -o ConnectTimeout=10 -o ControlPath=none -W %h:%p swjump@10.0.99.1' \
    backup@10.7.7.2 '/system identity print'
  check "atropos@10.0.99.30 logs in" "atropos@10.0.99.30 refused the jobs' key" \
    login atropos@10.0.99.30 true
  check "frodo@10.0.40.30 logs in" "frodo@10.0.40.30 refused the jobs' key" \
    login frodo@10.0.40.30 true
  # The default key keeps everything that is not a job: GitHub here.
  if grep -qx 'identitiesonly yes' <<<"$(ssh -G git@github.com 2>/dev/null)"; then
    bad "git@github.com was caught by a jobs block"
  else
    ok "git@github.com is not a job login"
  fi
  exit "$fail"
fi

[[ $# -eq 0 ]] || die "unknown argument $1"
if [[ ! -e "$KEY" ]]; then
  ssh-keygen -q -t ed25519 -N '' -C prometheus-jobs -f "$KEY"
  printf 'made %s — authorise its .pub on each host before the next job runs\n' "$KEY"
fi
chmod 600 "$KEY"
mkdir -p "$(dirname "$DROPIN")" && chmod 700 "$(dirname "$DROPIN")"
render > "${DROPIN}.new" && chmod 600 "${DROPIN}.new" && mv -f "${DROPIN}.new" "$DROPIN"
printf 'wrote %s\n' "$DROPIN"
ssh-keygen -lf "${KEY}.pub"
# ssh reads config.d/ only if ~/.ssh/config includes it. A rebuilt host may not,
# and then the drop-in is inert: the jobs offer the default key, which their
# logins refuse. So prove it took effect rather than report that it was written.
if ! grep -qx "identityfile ${KEY_IN_CONFIG}" <<<"$(ssh -G root@10.0.99.1 2>/dev/null)"; then
  die "ssh does not read ${DROPIN}. Put this line at the TOP of ~/.ssh/config, before any Host or Match block, and run this again:
  Include ~/.ssh/config.d/*.conf"
fi
printf 'ssh reads it: root@10.0.99.1 now offers %s\n' "$KEY_IN_CONFIG"
