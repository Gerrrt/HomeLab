#!/usr/bin/env bash
#
# Prove that a backup copy of the age private key can decrypt this stack's SOPS
# file — and that it decrypted because of *that* file rather than because the
# live key on this host was quietly picked up instead.
#
# The second half is the whole point. `SOPS_AGE_KEY_FILE=<backup> sops -d ...`
# typed by hand looks like a verification and is not one: sops consults
# SOPS_AGE_KEY and the default ~/.config/sops/age/keys.txt as well, so on the
# host that already holds the real key it prints the secrets whatever is in the
# file you named. Measured, not theorised — pointing that command at a freshly
# generated unrelated keypair with SOPS_AGE_KEY set exits 0 and prints every
# secret. A backup that has never been verified and a backup that has been
# verified wrongly are the same backup; only one of them feels safe.
#
# Nothing here writes a secret to disk, to a temp file, or to the terminal.
#
# Usage: scripts/verify-key-backup.sh <backup-key-file> [stack]
#        make secrets-verify-backup KEY=/path/to/backup/keys.txt
#        scripts/verify-key-backup.sh --self-test
#
# The [stack] names secrets/<stack>.sops.yaml. It need not be a stack with a
# stacks/<stack>/compose.yaml: a secret that belongs to no stack (gjallarhorn,
# ADR-0214) is held to the keys its secrets/<stack>.example.yaml defines instead
# — see completeness() below.
#
# See docs/runbooks/back-up-the-age-key.md.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKUP="${1:-}"
STACK="${2:-observability}"
SECRETS_FILE="${REPO_ROOT}/secrets/${STACK}.sops.yaml"
SOPS_CONFIG="${REPO_ROOT}/.sops.yaml"

# Where the *live* key is. Read before the decrypt below scrubs the environment,
# and only ever used to refuse to verify the original by mistake.
LIVE_KEY="${SOPS_AGE_KEY_FILE:-${HOME}/.config/sops/age/keys.txt}"

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
info() { printf '\033[0;34m--\033[0m %s\n' "$*"; }
warn() { printf '\033[0;33m!!\033[0m %s\n' "$*"; }

# ---------------------------------------------------------------------------
# The completeness check (section 5), as a function so it can be tested
# ---------------------------------------------------------------------------
# A zero exit from sops with empty or partial output is indistinguishable from
# the caller's side from a complete decrypt, and this is the one check standing
# between a lost key and a lost network. The real decrypt can only run on a host
# that holds the private key, so this logic is the part that CAN be tested — it
# is pure, over the already-decrypted plaintext and two files on disk — and
# --self-test below drives it with fabricated plaintext, no sops or age needed.
#
# Passing the plaintext as a function argument keeps it in-process: what the rest
# of this script guards against is a decrypted value reaching ANOTHER process's
# argv or a file, and a shell function call is neither.
#
# Two shapes of secret:
#
#   A stack (stacks/<stack>/compose.yaml exists). Hold the decrypt to every name
#   render-config.sh would require: the stack's compose guards, less the four it
#   skips because they are not secrets, plus — for observability alone — the SNMP
#   and Alertmanager names that stack's snmp.yaml and alertmanager.yaml add.
#   compose-guards.sh failing is fatal rather than an empty list, for the reason
#   render-config.sh gives: an empty required set would pass anything. Those two
#   observability lists are the copy nothing asserts (an SNMPv3 migration once
#   left them naming removed keys); keep the one-name-per-line shape and
#   render-config.sh's order so the two read as the diff they are.
#
#   A secret that belongs to no stack (gjallarhorn, ADR-0214). Nothing renders
#   it, so there is no render-time required set — the example template is the
#   universe of keys it MAY hold, and some of them (WIREGUARD_PRIVATE_KEY on
#   gjallarhorn) are deferred by design and legitimately absent. Requiring all of
#   them would fail a correct file, so the honest check is the one this section
#   exists for and no more: the decrypt must have produced at least one of the
#   template's keys, so an empty or truncated result with a zero exit cannot pass.
#   Which keys decoded, and which did not, are reported either way.
completeness() {
  local stack="$1" plaintext="$2"
  local root="${DATA_ROOT:-${REPO_ROOT}}"
  local compose="${root}/stacks/${stack}/compose.yaml"
  local example="${root}/secrets/${stack}.example.yaml"
  local var

  if [[ -f "${compose}" ]]; then
    local -a required=() missing=()
    local guards
    if ! guards="$("${REPO_ROOT}/scripts/compose-guards.sh" "${compose}")"; then
      die "could not read the guards from stacks/${stack}/compose.yaml — see above"
    fi
    while read -r var; do
      [[ -n "${var}" ]] || continue
      case "${var}" in
        RENDER_UID | RENDER_GID | LOG_READ_GID | DOCKER_GID) continue ;;
        # Guarded in compose.yaml but written by render-config.sh, reshaped
        # from GLANCE_PODCASTS: SOPS holds the source, so require that.
        GLANCE_PODCAST_SHOWS) var=GLANCE_PODCASTS ;;
      esac
      required+=("${var}")
    done <<< "${guards}"
    if [[ "${stack}" == observability ]]; then
      required+=(
        SNMP_COMMUNITY_PFSENSE
        SNMP_AUTHPASS_APC
        SNMP_PRIVPASS_APC
        SNMP_AUTHPASS_ILO
        SNMP_PRIVPASS_ILO
        SNMP_AUTHPASS_NEO
        SNMP_PRIVPASS_NEO
      )
      required+=(
        ALERTMANAGER_WEBHOOK_URL
        ALERTMANAGER_URGENT_WEBHOOK_URL
        ALERTMANAGER_SECURITY_WEBHOOK_URL
        ALERTMANAGER_HEARTBEAT_URL
        ALERTMANAGER_URGENT_EXTERNAL_URL
        ALERTMANAGER_SECURITY_EXTERNAL_URL
        ALERTMANAGER_NTFY_TOKEN
      )
    fi
    ((${#required[@]})) || die "stacks/${stack}/compose.yaml guards no secrets, so there is nothing to hold the decrypted file to"
    for var in "${required[@]}"; do
      # Pure bash matching: no grep, no process substitution, nothing that could
      # put a decrypted value into another process's argv or into a file.
      [[ $'\n'"${plaintext}" == *$'\n'"${var}":* ]] || missing+=("${var}")
    done
    if ((${#missing[@]} > 0)); then
      die "the key decrypted the file, but the result is missing keys that
render-config.sh requires: ${missing[*]}

The backup is fine; the encrypted file is incomplete. Fix it with
'make secrets-edit' on a working host, then verify the backup again."
    fi
    # For the ok line. A pass means missing is empty, so these are equal.
    PROVED_FOUND=$((${#required[@]} - ${#missing[@]}))
    PROVED_TOTAL=${#required[@]}
    return 0
  fi

  # Stackless: the example template is the only description of what keys the file
  # should hold.
  [[ -f "${example}" ]] || die "no stacks/${stack}/compose.yaml and no secrets/${stack}.example.yaml:
nothing describes what keys secrets/${stack}.sops.yaml should hold, so a
zero-length decrypt cannot be told from a complete one. Add the example template."
  local -a candidates=() present=() absent=()
  # Top-level keys, the same shape check_credentials.py reads a template by: a
  # shell identifier at column 0 followed by a colon. `sops` is the encrypted
  # file's metadata block, never a key; the template has none, but exclude it so
  # this cannot be fooled by one.
  while IFS= read -r var; do
    [[ -n "${var}" ]] || continue
    candidates+=("${var}")
  done < <(grep -oE '^[A-Za-z_][A-Za-z0-9_]*:' "${example}" | sed 's/:$//' | grep -vxF sops | sort -u)
  ((${#candidates[@]})) || die "secrets/${stack}.example.yaml defines no keys to hold the decrypted file to"
  for var in "${candidates[@]}"; do
    if [[ $'\n'"${plaintext}" == *$'\n'"${var}":* ]]; then
      present+=("${var}")
    else
      absent+=("${var}")
    fi
  done
  ((${#present[@]})) || die "the key decrypted the file, but none of the keys
secrets/${stack}.example.yaml defines are in the result:
  ${candidates[*]}

A zero exit from sops with empty or partial output is exactly what this guards.
The backup key itself is a proven recipient; the decrypt is suspect — re-run on
a host that can reach the file, and if it persists the encrypted file is damaged."
  info "decrypted ${#present[@]} of ${#candidates[@]} template key(s): ${present[*]}"
  ((${#absent[@]})) && info "absent (deferred by design, or not yet recorded): ${absent[*]}"
  PROVED_FOUND=${#present[@]}
  PROVED_TOTAL=${#candidates[@]}
  return 0
}

# ---------------------------------------------------------------------------
# Self-test: the completeness check, the one piece a host without the key can
# exercise. No sops, no age — fabricated plaintext against fabricated trees.
# ---------------------------------------------------------------------------
if [[ "${1:-}" == "--self-test" ]]; then
  command -v python3 >/dev/null 2>&1 || { warn "python3 not found — compose-guards needs it"; }
  T="$(mktemp -d)"
  trap 'rm -rf "${T}"' EXIT INT TERM
  mkdir -p "${T}/stacks/webby" "${T}/secrets"
  # A stacked stack: two compose guards, nothing else.
  cat > "${T}/stacks/webby/compose.yaml" <<'YAML'
services:
  web:
    image: busybox
    environment:
      - FOO=${FOO:?set me}
      - BAR=${BAR:?set me}
YAML
  # A stackless secret, gjallarhorn's shape: one deferred key.
  cat > "${T}/secrets/c2.example.yaml" <<'YAML'
---
SLIVER_OPERATOR_CONFIG: |
  change-me
WIREGUARD_PRIVATE_KEY: change-me
YAML

  fail=0
  run() {  # <stack> <plaintext>  → OUT, RC
    set +e
    # DATA_ROOT and the call are two statements in one subshell, so the plain
    # assignment reaches the function (an env-prefix would not, SC2097) and
    # completeness()'s die exits only the subshell.
    OUT="$(
      DATA_ROOT="${T}"
      completeness "$1" "$2" 2>&1
    )"
    RC=$?
    set -e
  }
  check() {  # <name> <expected rc> <expected substring>
    if [[ "${RC}" == "$2" && "${OUT}" == *"$3"* ]]; then
      printf '\033[0;32m  PASS\033[0m %s\n' "$1"
    else
      printf '\033[0;31m  FAIL\033[0m %s\n       exit %s, wanted %s; wanted output containing: %s\n' "$1" "${RC}" "$2" "$3"
      printf '%s\n' "${OUT}" | sed 's/^/       | /'
      fail=1
    fi
  }

  run webby $'FOO: a\nBAR: b';            check "a stack with every guard present passes" 0 ""
  run webby $'FOO: a';                    check "a stack missing a guard is refused" 1 "missing keys that"
  run c2 $'SLIVER_OPERATOR_CONFIG: |\n  x'; check "a stackless secret with its one live key passes" 0 "decrypted 1 of 2"
  run c2 $'SLIVER_OPERATOR_CONFIG: |\n  x'; check "and reports the deferred key absent" 0 "WIREGUARD_PRIVATE_KEY"
  run c2 '';                              check "a stackless empty decrypt is refused" 1 "none of the keys"
  run c2 $'UNRELATED: x';                 check "a stackless decrypt of only junk is refused" 1 "none of the keys"
  run c2 $'SLIVER_OPERATOR_CONFIG: |\n  x\nWIREGUARD_PRIVATE_KEY: y'; check "a stackless secret with both keys passes" 0 "decrypted 2 of 2"
  run nope $'X: y';                       check "a stack with no compose and no example is refused" 1 "nothing describes what keys"

  ((fail)) && printf '\033[0;31mFAIL\033[0m verify-key-backup.sh --self-test\n' >&2
  exit "${fail}"
fi

if [[ -z "${BACKUP}" ]]; then
  cat >&2 <<EOF
usage: scripts/verify-key-backup.sh <backup-key-file> [stack]
   or: make secrets-verify-backup KEY=/path/to/backup/keys.txt

Checks that the age key in <backup-key-file> decrypts secrets/${STACK}.sops.yaml.
Procedure: docs/runbooks/back-up-the-age-key.md
EOF
  exit 2
fi

for tool in sops age-keygen; do
  command -v "${tool}" >/dev/null 2>&1 || die "${tool} not found.
  age:  https://github.com/FiloSottile/age/releases
  sops: https://github.com/getsops/sops/releases"
done

[[ -f "${SECRETS_FILE}" ]] || die "no encrypted secrets at ${SECRETS_FILE}
There is nothing to verify a key against. Run 'make secrets-init' first."
[[ -f "${BACKUP}" ]] || die "no such file: ${BACKUP}"
[[ -r "${BACKUP}" ]] || die "${BACKUP} is not readable by $(id -un)"

# Directory symlinks are resolved with `pwd -P`; the leaf is left alone so the
# stat comparison below is what catches a symlink pointing back at the live key.
BACKUP_ABS="$(cd "$(dirname "${BACKUP}")" && pwd -P)/$(basename "${BACKUP}")"

# ---------------------------------------------------------------------------
# 1. It has to be a different file from the live key
# ---------------------------------------------------------------------------
# Verifying the original proves nothing at all, and it is an easy mistake: the
# obvious way to test the command before pointing it at the real backup is to
# point it at the key you already have. Device + inode rather than path, so a
# symlink or a hard link back to the original is caught too.
# -L dereferences: without it GNU stat reports the symlink's own inode, and a
# symlink pointing straight back at the live key sails through as a "backup".
file_id() { stat -Lc '%d:%i' "$1" 2>/dev/null || stat -Lf '%d:%i' "$1" 2>/dev/null; }

if [[ -e "${LIVE_KEY}" ]]; then
  backup_id="$(file_id "${BACKUP}" || true)"
  live_id="$(file_id "${LIVE_KEY}" || true)"
  live_abs="$(cd "$(dirname "${LIVE_KEY}")" && pwd -P)/$(basename "${LIVE_KEY}")"

  if { [[ -n "${backup_id}" ]] && [[ "${backup_id}" == "${live_id}" ]]; } \
     || [[ "${BACKUP_ABS}" == "${live_abs}" ]]; then
    die "that is the live key on this host, not a backup of it:
  ${BACKUP_ABS}

A copy that lives on the same disk as the original is not a backup, and
verifying the original proves only that the original works. Point this at the
copy — a mounted USB stick, or a file you pasted back out of your password
manager. See docs/runbooks/back-up-the-age-key.md."
  fi
fi

# ---------------------------------------------------------------------------
# 2. It must not be somewhere that republishes it
# ---------------------------------------------------------------------------
# Issue #11's third checkbox. The repo case is a hard failure because this tree
# is a public repository and .gitignore's `keys.txt` rule is a filename match,
# not a guarantee — a copy named anything else is committable.
if [[ "${BACKUP_ABS}" == "${REPO_ROOT}/"* ]]; then
  die "the backup is inside this repository:
  ${BACKUP_ABS}

This tree is published. Move it out before verifying it, and check that it was
never committed:  git log --all --oneline -- $(printf '%q' "${BACKUP_ABS#"${REPO_ROOT}/"}")"
fi

# The same checkbox, one tree out. The failure above only knows about *this*
# repository. A copy parked in any other working tree — a dotfiles repo, a notes
# repo, a scratch clone — passes it silently, and `.gitignore` is a filename
# match there too, so the copy is committable wherever it landed. Warned rather
# than refused for the reason the sync folders below are: the script cannot see
# whether that repository has a remote, and a git-tracked air-gapped vault is a
# legitimate place to keep this.
#
# GIT_DIR and GIT_WORK_TREE are cleared for the same reason section 4 clears
# SOPS_AGE_KEY: inherited, either one makes the answer describe some other
# repository entirely.
if backup_repo="$(env -u GIT_DIR -u GIT_WORK_TREE \
                    git -C "$(dirname "${BACKUP_ABS}")" \
                    rev-parse --show-toplevel 2>/dev/null)"; then
  warn "the backup is inside a git working tree:  ${backup_repo}"
  warn "if that repository has a remote, one 'git add .' publishes the private key."
  warn "check whether it is even ignored there:"
  warn "  git -C $(printf '%q' "${backup_repo}") check-ignore -v $(printf '%q' "${BACKUP_ABS}")"
fi

# Advice, not a verdict: the script cannot know what a directory syncs to, and
# for some people a synced vault *is* the durable copy. Saying so out loud is
# the useful part.
for pattern in Dropbox OneDrive 'Google Drive' Nextcloud ownCloud Syncthing iCloud 'Mobile Documents'; do
  shopt -s nocasematch
  if [[ "${BACKUP_ABS}" == *"${pattern}"* ]]; then
    warn "the path contains '${pattern}' — if that folder syncs to a third party,"
    warn "the private key is now wherever that service keeps it."
  fi
  shopt -u nocasematch
done

# ---------------------------------------------------------------------------
# 3. Is it even the right key? (offline, no ciphertext involved)
# ---------------------------------------------------------------------------
# A decrypt failure alone cannot distinguish "this is not the key the file was
# encrypted to" from "this file is not an age identity at all", and those have
# completely different fixes.
if ! PUBLIC_KEYS="$(age-keygen -y "${BACKUP}" 2>&1)"; then
  die "${BACKUP_ABS}
is not a readable age identity file.

age-keygen said: ${PUBLIC_KEYS}

An age key file holds a line beginning AGE-SECRET-KEY-1. If you transcribed
this from paper, check for a truncated or wrapped line."
fi

# Matched against the RECIPIENTS OF THE FILE, not against .sops.yaml.
#
# .sops.yaml is the policy for the next encryption; the `sops:` block inside the
# encrypted file is the list of keys that can open the bytes on disk. They
# diverge for exactly as long as it takes somebody to add a recipient and forget
# `sops updatekeys` — and in that window this check used to pass on a key that
# then failed at section 4 with "the secret half is damaged or truncated",
# sending you to re-copy a backup that was never the problem.
mapfile -t RECIPIENTS < <("${REPO_ROOT}/scripts/key-recipients.sh" --list --stack "${STACK}")
((${#RECIPIENTS[@]})) || die "could not read the recipients of secrets/${STACK}.sops.yaml — see above"

matched=""
while IFS= read -r pub; do
  [[ -n "${pub}" ]] || continue
  if printf '%s\n' "${RECIPIENTS[@]}" | grep -xF "${pub}" >/dev/null; then
    matched="${pub}"
    break
  fi
done <<< "${PUBLIC_KEYS}"

if [[ -z "${matched}" ]]; then
  die "this is a valid age key, but not one the secrets are encrypted to.

  backup holds:             $(printf '%s' "${PUBLIC_KEYS}" | tr '\n' ' ')
  the file is encrypted to: $(printf '%s ' "${RECIPIENTS[@]}")
  .sops.yaml lists:         $(grep -oE 'age1[a-z0-9]+' "${SOPS_CONFIG}" | tr '\n' ' ')

A freshly generated keypair looks exactly like this. If the first two lines
agree and the third does not, .sops.yaml has drifted from the ciphertext.

If you meant to ADD this key as a recipient rather than restore an old one:
  make secrets-add-recipient PUBKEY=$(printf '%s' "${PUBLIC_KEYS}" | head -n1)"
fi
info "recipient ${matched}"
info "this file has ${#RECIPIENTS[@]} recipient(s); this run proves one of them"

# ---------------------------------------------------------------------------
# 4. The real test: decrypt with nothing but the backup available
# ---------------------------------------------------------------------------
# Every element of the env line below is load-bearing:
#
#   -u SOPS_AGE_KEY        takes precedence over SOPS_AGE_KEY_FILE, so an
#                          inherited value would make any file "pass"
#   HOME / XDG_CONFIG_HOME pointed at an empty directory, so that if sops falls
#                          back to the default ~/.config/sops/age/keys.txt it
#                          finds nothing and fails — rather than decrypting with
#                          the live key and reporting the backup good
#
# Remove any one of them and this script becomes the hand-typed command it
# exists to replace.
TMP_HOME="$(mktemp -d)"
trap 'rm -rf "${TMP_HOME}"' EXIT INT TERM

info "decrypting $(basename "${SECRETS_FILE}") with the backup key only"

# Plaintext is captured into a shell variable and never redirected anywhere. A
# here-string is deliberately not used to search it further down: bash may
# implement one as a temp file, which is exactly what this is avoiding.
if ! plaintext="$(env -u SOPS_AGE_KEY -u XDG_CONFIG_HOME \
                     HOME="${TMP_HOME}" SOPS_AGE_KEY_FILE="${BACKUP}" \
                     sops --decrypt "${SECRETS_FILE}" 2>"${TMP_HOME}/sops.err")"; then
  die "decryption failed with this key.

sops said:
$(sed 's/^/  /' "${TMP_HOME}/sops.err")

The public half is a recipient of the file, so the secret half is damaged or truncated —
the usual cause is a partial copy or a mis-transcribed line."
fi

# ---------------------------------------------------------------------------
# 5. Do not trust the exit status alone
# ---------------------------------------------------------------------------
# A zero exit from sops with empty or partial output is indistinguishable from
# a complete decrypt, and this is the one check standing between a lost key and
# a lost network. completeness() — defined near the top, and the piece
# --self-test exercises — holds the plaintext to the names this secret must
# contain (a stack's compose guards, or a stackless secret's example-template
# keys) and dies if a required one is missing.
completeness "${STACK}" "${plaintext}"
unset plaintext

# ---------------------------------------------------------------------------
# 6. Housekeeping notes on the copy itself
# ---------------------------------------------------------------------------
mode="$(stat -Lc '%a' "${BACKUP}" 2>/dev/null || stat -Lf '%Lp' "${BACKUP}" 2>/dev/null || true)"
if [[ -n "${mode}" && "${mode: -2}" != "00" ]]; then
  warn "mode ${mode} — group or other can read this copy:  chmod 600 $(printf '%q' "${BACKUP_ABS}")"
fi

# ---------------------------------------------------------------------------
# 7. Record WHICH recipient was proved
# ---------------------------------------------------------------------------
# ADR-0024. run-scheduled.sh wraps this call and records one timestamp under
# homelab_job="verify-key-backup" whichever key was mounted, so with more than
# one recipient it answers "a key was proved" to the question "was THIS key
# proved" — and proving one silences the ninety-day deadline for all of them.
# key-recipients.sh keeps a series per recipient. No alert reads it since
# ADR-0120; it is the record of which copy was checked and when.
#
# Before the ok line and allowed to be fatal, deliberately. An unrecorded proof
# is the failure #77 is about: the job ran, nothing can see that it ran, and the
# gap is invisible until the day it matters.
"${REPO_ROOT}/scripts/key-recipients.sh" --record --stack "${STACK}" --proved "${matched}"

printf '\033[0;32mok\033[0m — %s decrypts secrets/%s.sops.yaml (%d/%d keys)\n' \
  "$(basename "${BACKUP}")" "${STACK}" "${PROVED_FOUND}" "${PROVED_TOTAL}"
printf '   Proven: this key, on its own, recovers every secret in %s.\n' "secrets/${STACK}.sops.yaml"

# With more than one recipient, a run proves exactly one of them.
if ((${#RECIPIENTS[@]} > 1)); then
  printf '   Not checked by this run: the other %d recipient(s) of this file.\n' \
    "$((${#RECIPIENTS[@]} - 1))"
fi

printf '   Not proven: that where you keep it will still exist after a fire,\n'
printf '   a theft, or a forgotten password. That part is your judgement.\n'
