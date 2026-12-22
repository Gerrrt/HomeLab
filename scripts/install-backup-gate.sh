#!/usr/bin/env bash
#
# Install, or check, the forced command for the backup keys on oracle
# (scripts/backup-gate.sh, ADR-0204).
#
# INSTALL runs from a Hicks workstation with a checkout, over your own key on
# atropos, which is not one of the backup keys: those reach only the gate once
# they are pinned, so they could not replace it, and that is the point. It
# needs sudo on oracle and asks for the password once. The gate goes to
# /usr/local/bin/homelab-backup-gate, owned by root and mode 0755, so atropos
# runs it and cannot change it.
#
# CHECK runs from prometheus, with the jobs' key (~/.ssh/id_ed25519_jobs picks
# itself for atropos@10.0.99.30, install-jobs-key.sh). It proves two things:
# the installed gate is the repository's (the verb `version`), and the key is
# pinned to it (a shell command comes back refused, exit 126, rather than run).
# From trinity, pass --target atropos@10.0.99.30 and it checks that key the
# same way.
#
# Usage: scripts/install-backup-gate.sh [--target USER@HOST]
#        scripts/install-backup-gate.sh --check [--target USER@HOST]
#        scripts/install-backup-gate.sh --keys
#
#   --target   default atropos@10.0.99.30
#   --keys     print the authorized_keys options for each backup key
set -euo pipefail

GATE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/backup-gate.sh"
REMOTE=/usr/local/bin/homelab-backup-gate
MODE=install
TARGET=atropos@10.0.99.30

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
ok()  { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }

while (($#)); do
  case "$1" in
    --check)  MODE=check; shift ;;
    --keys)   MODE=keys; shift ;;
    --target) TARGET="${2:?--target needs USER@HOST}"; shift 2 ;;
    *) die "unknown argument $1" ;;
  esac
done
[[ -r ${GATE} ]] || die "cannot read ${GATE}"
want="$(sha256sum "${GATE}" | cut -d' ' -f1)"

if [[ ${MODE} == keys ]]; then
  cat <<EOF
In ~atropos/.ssh/authorized_keys on oracle, put these options in front of each
backup key's line, in place of the options it has now. Leave your own keys'
lines as they are.

The jobs' key on prometheus (robo's ~/.ssh/id_ed25519_jobs; its line is the
one ending "prometheus-jobs"):
  restrict,from="10.0.99.20",command="${REMOTE} prometheus"

trinity's backup key (the line ending "trinity backups"):
  restrict,from="10.0.99.40",command="${REMOTE} trinity"
EOF
  exit 0
fi

SSH=(ssh -o BatchMode=yes -o ConnectTimeout=10)

if [[ ${MODE} == check ]]; then
  # A fresh login every time. A multiplexed master opened before the
  # options went in front of the key keeps serving sessions on the old
  # login, shell and all, so a check through it reads "not pinned" for a
  # key that is (2026-12-11, prometheus's ControlPersist 600).
  SSH+=(-o ControlPath=none)
  got="$("${SSH[@]}" "${TARGET}" homelab-backup-gate version </dev/null)" \
    || die "${TARGET} did not answer \`homelab-backup-gate version\`: the gate is not installed, or this key cannot log in"
  [[ ${got} == "${want}" ]] \
    || die "the gate on ${TARGET} is ${got}, the repository's is ${want}. Run this without --check from a Hicks workstation"
  ok "the gate on ${TARGET} matches the repository (${want})"
  set +e
  out="$("${SSH[@]}" "${TARGET}" 'echo not-pinned' </dev/null 2>&1)"
  rc=$?
  set -e
  if ((rc == 126)) && [[ ${out} == *"refused"* ]]; then
    ok "this key is pinned to the gate: a shell command was refused"
  elif [[ ${out} == *not-pinned* ]]; then
    die "this key still gets a shell on ${TARGET}: put the options from --keys in front of it"
  else
    die "a shell command on ${TARGET} exited ${rc}: ${out}"
  fi
  exit 0
fi

# Copied to a temporary name and moved into place by sudo, so a dropped
# connection never leaves a half-written gate that every backup would run.
# Staged in a directory of the login's own (mktemp -d, mode 0700), not at a
# predictable name in /tmp, where another local user could swap the file
# between the copy and the root install.
stage="$("${SSH[@]}" "${TARGET}" 'mktemp -d' </dev/null)" && [[ ${stage} == /* ]] \
  || die "could not make a staging directory on ${TARGET}"
tmp="${stage}/homelab-backup-gate"
"${SSH[@]}" "${TARGET}" "cat > ${tmp}" < "${GATE}" || die "could not copy the gate to ${TARGET}"
ssh -t -o ConnectTimeout=10 "${TARGET}" \
  "sudo install -o root -g root -m 0755 ${tmp} ${REMOTE}.new && sudo mv -f ${REMOTE}.new ${REMOTE}; rm -rf ${stage}" \
  || die "could not install ${REMOTE} on ${TARGET}"
got="$("${SSH[@]}" "${TARGET}" "sha256sum ${REMOTE}" </dev/null | cut -d' ' -f1)" || die "could not read back ${REMOTE}"
[[ ${got} == "${want}" ]] || die "${REMOTE} on ${TARGET} is ${got} after the copy, expected ${want}"
ok "installed ${REMOTE} on ${TARGET} (${want})"
printf '\nNext: scripts/install-backup-gate.sh --keys, then --check from prometheus and from trinity.\n'
