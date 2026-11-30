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

render() {
  printf '# Written by scripts/install-jobs-key.sh (ADR-0152). Edit it there, not here.\n'
  printf '# The unattended jobs'"'"' logins, and only those, use the jobs'"'"' own key.\n'
  local pair
  for pair in "${PAIRS[@]}"; do
    printf 'Match user %s host %s\n  IdentityFile %s\n  IdentitiesOnly yes\n' \
      "${pair% *}" "${pair#* }" "~/.ssh/id_ed25519_jobs"
  done
  printf 'Match all\n'
}

if [[ "${1:-}" == "--check" ]]; then
  fail=0
  [[ -r "$KEY" ]] || die "no $KEY"
  cmp -s "$DROPIN" <(render) && ok "$DROPIN is as committed" || bad "$DROPIN differs from the committed blocks; run without --check"
  for pair in "${PAIRS[@]}"; do
    host="${pair#* }"
    users="${pair% *}"
    for user in ${users//,/ }; do
      cfg="$(ssh -G "${user}@${host}" 2>/dev/null)"
      # -G prints the path as configured, ~ and all.
      if grep -qx "identityfile ~/.ssh/id_ed25519_jobs" <<<"$cfg" && grep -qx 'identitiesonly yes' <<<"$cfg" \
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
  login() { ssh -o BatchMode=yes -o ConnectTimeout=10 -o ControlPath=none "$@" </dev/null >/dev/null 2>&1; }
  login root@10.0.99.1 version && ok "root@10.0.99.1 logs in (the gate answers)" || bad "root@10.0.99.1 refused the jobs' key"
  login -J swjump@10.0.99.1 backup@10.7.7.2 '/system identity print' \
    && ok "swjump@10.0.99.1 -> backup@10.7.7.2 logs in" || bad "the switch export's jump or login refused the jobs' key"
  login atropos@10.0.99.30 true && ok "atropos@10.0.99.30 logs in" || bad "atropos@10.0.99.30 refused the jobs' key"
  login frodo@10.0.40.30 true && ok "frodo@10.0.40.30 logs in" || bad "frodo@10.0.40.30 refused the jobs' key"
  # The default key keeps everything that is not a job: GitHub here.
  grep -qx 'identitiesonly yes' <<<"$(ssh -G git@github.com 2>/dev/null)" \
    && bad "git@github.com was caught by a jobs block" || ok "git@github.com is not a job login"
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
