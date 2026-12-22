#!/usr/bin/env bash
#
# Rotate tofu/'s state passphrase on phoenix, and write its new escrow.
#
#   scripts/rotate-tofu-passphrase.sh               on phoenix, from the checkout
#   scripts/rotate-tofu-passphrase.sh --self-test   CI: rotate a canary's state
#
# WHY THIS EXISTS
#
# The passphrase's escrow, secrets/tofu.sops.yaml, was encrypted to the estate
# key on prometheus. ADR-0206 took the backups off that key, and the operator
# chose on 2026-12-11 to take this off it too. Re-encrypting the escrow alone
# would change almost nothing: git history keeps every old copy, and the
# estate key opens them all. So the passphrase itself changes, and only the
# new one is escrowed, to the backup rule's two keys (desktop-02's and the
# offline medium's).
#
# HOW THE STATE MOVES TO THE NEW PASSPHRASE
#
# OpenTofu reads a state with a fallback method and writes it with the primary
# one. tofu/encryption.tf names its key provider `phoenix`, and the provider's
# name is stored in the state beside the salt, so a provider under another
# name cannot read it. The rotation therefore takes two writes, each set by
# TF_ENCRYPTION, which OpenTofu merges over the file's configuration:
#
#   1. read with `phoenix` (old passphrase), write with `next` (new)
#   2. read with `next` (new), write with `phoenix` (new)
#
# After the second, tofu/encryption.tf as committed reads the state with the new
# passphrase alone, and nothing in this repository changes. Each write is
# `tofu state pull | tofu state push -force -`: the state is never on disk in
# plaintext, and no provider is asked anything. The stage is read from the
# state's own metadata, so a run that stops between the two resumes.
#
# WHAT IT DOES ON phoenix, in order, stopping at the first failure:
#
#   - makes the new passphrase, or reuses one an interrupted run left, in
#     ~/.config/proxmox/state-passphrase.next (0600);
#   - copies the state aside, still under the old passphrase, until the end;
#   - the two writes; then proves the new passphrase reads it and the old one
#     does not;
#   - replaces TF_VAR_state_passphrase in phoenix.env, keeping a 0600 copy of
#     the old file until the escrow is written; a re-run reads the old
#     passphrase from that copy, since phoenix.env may already hold the new one;
#   - writes secrets/tofu.sops.yaml to the recipients .sops.yaml gives it, and
#     checks they are scripts/key-recipients.sh --list --backups's two;
#   - removes the old state copies, the old phoenix.env and the .next file,
#     and prints the new passphrase's sha256 for the check on prometheus.
#
# It prints no secret. Commit the new escrow through a pull request.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

pass() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
fail() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; FAILED=1; }
skip() { printf '\033[0;33m  SKIP\033[0m %s\n' "$*"; }
die()  { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
info() { printf '\033[0;34m--\033[0m %s\n' "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }
FAILED=0

# The merged configuration for one write: <passphrase for next> <write with>
# <read with>. Base64 has no quote or backslash, so the value needs no escaping;
# anything else is refused rather than escaped.
encryption_for() {
  [[ "$1" =~ ^[A-Za-z0-9+/=]+$ ]] || die "the new passphrase is not base64; refusing to put it in TF_ENCRYPTION"
  printf 'key_provider "pbkdf2" "next" {\n  passphrase = "%s"\n}\n' "$1"
  printf 'method "aes_gcm" "next" {\n  keys = key_provider.pbkdf2.next\n}\n'
  printf 'state {\n  method   = method.aes_gcm.%s\n  enforced = true\n' "$2"
  printf '  fallback {\n    method = method.aes_gcm.%s\n  }\n}\n' "$3"
}

# Which provider wrote <state>: phoenix or next.
stage_of() {
  python3 - "$1" <<'PY'
import json, sys
meta = json.load(open(sys.argv[1])).get("meta") or {}
names = [k.rsplit(".", 1)[-1] for k in meta if k.startswith("key_provider.pbkdf2.")]
print(names[0] if len(names) == 1 else "unknown")
PY
}

# One write: <tofu runner...> is a function name that runs tofu with the env
# it is given. pull | push, so the plaintext stays in the pipe.
rewrite() {  # <runner> <TF_VAR_state_passphrase> <TF_ENCRYPTION>
  local runner="$1" pp="$2" enc="$3"
  ( set -o pipefail
    "${runner}" "${pp}" "${enc}" state pull | "${runner}" "${pp}" "${enc}" state push -force - )
}

# Both writes, from wherever <state> is. <runner> as above.
rotate() {  # <runner> <state file> <old> <new>
  local runner="$1" state="$2" old="$3" new="$4" stage
  stage="$(stage_of "${state}")"
  case "${stage}" in
    phoenix)
      # Already the new passphrase? Then there is nothing to do.
      if "${runner}" "${new}" "" state list >/dev/null 2>&1; then
        info "the state already opens with the new passphrase"
        return 0
      fi
      info "write 1 of 2: read with the old passphrase, write with the new one as 'next'"
      rewrite "${runner}" "${old}" "$(encryption_for "${new}" next phoenix)" >/dev/null ;;
    next) info "resuming: the state is already written as 'next'" ;;
    *) die "${state} names no single pbkdf2 key provider; it is not a state this can rotate" ;;
  esac
  [[ "$(stage_of "${state}")" == next ]] || die "write 1 did not leave the state written as 'next'"
  info "write 2 of 2: read as 'next', write as 'phoenix' with the new passphrase"
  rewrite "${runner}" "${new}" "$(encryption_for "${new}" phoenix next)" >/dev/null
  [[ "$(stage_of "${state}")" == phoenix ]] || die "write 2 did not leave the state written as 'phoenix'"
}

# The passphrase the state is under before the rotation: <phoenix.env> <the
# copy of it the run keeps>. A run that stopped after replacing phoenix.env
# left that copy, and phoenix.env then holds the NEW passphrase, which read as
# the old one would make the resume die on "the old passphrase still opens".
old_passphrase() {
  local from="$1"
  [[ -f "$2" ]] && from="$2"
  # shellcheck source=/dev/null  # phoenix.env, on the host only
  (set -a; . "${from}"; printf '%s' "${TF_VAR_state_passphrase:-}")
}

# ---------------------------------------------------------------------------
# --self-test
# ---------------------------------------------------------------------------
if [[ "${1:-}" == "--self-test" ]]; then
  T="$(mktemp -d)"
  trap 'rm -rf "${T}"' EXIT
  # The resume after phoenix.env was replaced: no tofu needed, so it runs first.
  printf 'PM_API=x\nTF_VAR_state_passphrase=oldpass\n' > "${T}/phoenix.env"
  if [[ "$(old_passphrase "${T}/phoenix.env" "${T}/phoenix.env.before-rotation")" == oldpass ]]; then
    pass "a first run reads the old passphrase from phoenix.env"
  else fail "a first run should read the old passphrase from phoenix.env"; fi
  cp "${T}/phoenix.env" "${T}/phoenix.env.before-rotation"
  printf 'PM_API=x\nTF_VAR_state_passphrase=newpass\n' > "${T}/phoenix.env"
  if [[ "$(old_passphrase "${T}/phoenix.env" "${T}/phoenix.env.before-rotation")" == oldpass ]]; then
    pass "a run that stopped after phoenix.env was replaced reads the old passphrase from its copy"
  else fail "a re-run after phoenix.env was replaced should read the old passphrase from phoenix.env.before-rotation"; fi
  rm -f "${T}/phoenix.env" "${T}/phoenix.env.before-rotation"

  have python3 || { skip "python3 not installed"; exit "${FAILED}"; }
  if have tofu; then
    MODE=binary
  elif have docker && docker info >/dev/null 2>&1; then
    MODE=docker
    IMAGE="$("${REPO_ROOT}/scripts/image-for.sh" tofu)"
  else
    skip "tofu: no binary and no docker daemon, so no state can be rotated"
    exit "${FAILED}"
  fi
  W="${T}/w"
  mkdir -p "${W}"
  cp "${REPO_ROOT}/tofu/encryption.tf" "${W}/"
  CANARY="canary-$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"
  printf 'resource "terraform_data" "canary" {\n  input = "%s"\n}\n' "${CANARY}" > "${W}/canary.tf"
  OLD="$(head -c 32 /dev/urandom | base64 | tr -d '\n')"
  NEW="$(head -c 32 /dev/urandom | base64 | tr -d '\n')"

  runner() {  # <passphrase> <TF_ENCRYPTION> <tofu args...>
    local pp="$1" enc="$2"; shift 2
    if [[ "${MODE}" == binary ]]; then
      (cd "${W}" && TF_IN_AUTOMATION=1 TF_VAR_state_passphrase="${pp}" TF_ENCRYPTION="${enc}" tofu "$@")
    else
      docker run -i --network none --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -e TF_IN_AUTOMATION=1 \
        -e TF_VAR_state_passphrase="${pp}" -e TF_ENCRYPTION="${enc}" -v "${W}:/w" -w /w "${IMAGE}" "$@"
    fi
  }
  opens() { runner "$1" "" state list >/dev/null 2>&1; }

  runner "${OLD}" "" init -input=false >/dev/null 2>&1 || { fail "tofu init"; exit 1; }
  runner "${OLD}" "" apply -auto-approve -input=false >/dev/null 2>&1 || { fail "the canary's first apply"; exit 1; }
  if opens "${OLD}" && ! opens "${NEW}"; then pass "before: the old passphrase opens the state, the new one does not"
  else fail "before: the old passphrase should open the state and the new one not"; fi

  # Stop after write 1, as a run killed part way would, then resume.
  rewrite runner "${OLD}" "$(encryption_for "${NEW}" next phoenix)" >/dev/null 2>&1 || fail "write 1"
  if [[ "$(stage_of "${W}/terraform.tfstate")" == next ]]; then pass "write 1 leaves the state written as 'next'"
  else fail "write 1 did not leave the state written as 'next'"; fi
  if ! opens "${OLD}" && ! opens "${NEW}"; then pass "  and between the writes the committed config opens it with neither"
  else fail "  between the writes, the committed config should open it with neither passphrase"; fi
  if rotate runner "${W}/terraform.tfstate" "${OLD}" "${NEW}" >/dev/null 2>&1; then pass "a stopped rotation resumes from 'next'"
  else fail "a stopped rotation did not resume"; fi

  if opens "${NEW}" && ! opens "${OLD}"; then pass "after: the new passphrase opens the state, the old one does not"
  else fail "after: the new passphrase should open the state and the old one not"; fi
  if runner "${NEW}" "" plan -input=false -detailed-exitcode >/dev/null 2>&1; then pass "  and a plan with tofu/encryption.tf as committed has no changes"
  else fail "  a plan after the rotation should have no changes"; fi
  if ! grep -q "${CANARY}" "${W}/terraform.tfstate"; then pass "  and the state is still ciphertext"
  else fail "  the canary is in the rotated state in plaintext"; fi
  if rotate runner "${W}/terraform.tfstate" "${OLD}" "${NEW}" >/dev/null 2>&1; then pass "a second run is a no-op"
  else fail "a second run on a rotated state should do nothing and succeed"; fi
  if ( encryption_for 'not"base64' next phoenix ) >/dev/null 2>&1; then fail "a passphrase with a quote should be refused"
  else pass "a passphrase that is not base64 is refused, not escaped"; fi
  exit "${FAILED}"
fi

# ---------------------------------------------------------------------------
# On phoenix
# ---------------------------------------------------------------------------
(($# == 0)) || die "usage: scripts/rotate-tofu-passphrase.sh [--self-test]"
cd "${REPO_ROOT}"
ENV_FILE="${HOME}/.config/proxmox/phoenix.env"
NEXT_FILE="${HOME}/.config/proxmox/state-passphrase.next"
STATE="tofu/state/lab.tfstate"
ESCROW="secrets/tofu.sops.yaml"
for t in tofu sops python3 openssl git; do have "${t}" || die "${t} is not installed here: this runs on phoenix"; done
[[ -f "${ENV_FILE}" ]] || die "no ${ENV_FILE}: this runs on phoenix, as the user that owns it"
[[ -f "${STATE}" ]] || die "no ${STATE}: nothing to rotate"
[[ -s tofu/identities.auto.tfvars ]] || die "no tofu/identities.auto.tfvars: the escrow needs it (provision-lab-guests.md §3)"
umask 077

OLD_ENV="${ENV_FILE}.before-rotation"
[[ -f "${OLD_ENV}" ]] && info "an earlier run left ${OLD_ENV}: the old passphrase is read from it"
OLD="$(old_passphrase "${ENV_FILE}" "${OLD_ENV}")"
[[ -n "${OLD}" ]] || die "phoenix.env has no TF_VAR_state_passphrase"

# The escrow's recipients, from the rule on this checkout, before anything moves.
mapfile -t WANT < <(scripts/key-recipients.sh --list --backups)
((${#WANT[@]} == 2)) || die "key-recipients.sh --list --backups gave ${#WANT[@]} keys, not 2: is this checkout on the branch that moves the escrow?"

if [[ -s "${NEXT_FILE}" ]]; then
  info "an earlier run left ${NEXT_FILE}: resuming with that passphrase"
else
  openssl rand -base64 32 | tr -d '\n' > "${NEXT_FILE}"
fi
chmod 600 "${NEXT_FILE}"
NEW="$(cat "${NEXT_FILE}")"
((${#NEW} >= 32)) || die "the new passphrase is ${#NEW} characters; encryption.tf wants 32"

BEFORE="${HOME}/.config/proxmox/lab.tfstate.before-rotation"
[[ -f "${BEFORE}" ]] || cp -p "${STATE}" "${BEFORE}"
info "the state, still under the old passphrase, is copied to ${BEFORE} until the end"

tofu_run() {  # <passphrase> <TF_ENCRYPTION> <tofu args...>
  local pp="$1" enc="$2"; shift 2
  TF_IN_AUTOMATION=1 TF_VAR_state_passphrase="${pp}" TF_ENCRYPTION="${enc}" tofu -chdir=tofu "$@"
}
tofu_run "${OLD}" "" init -input=false >/dev/null

rotate tofu_run "${STATE}" "${OLD}" "${NEW}"
tofu_run "${NEW}" "" state list >/dev/null || die "the new passphrase does not open the rotated state; ${BEFORE} is the old one"
if tofu_run "${OLD}" "" state list >/dev/null 2>&1; then die "the old passphrase still opens the state"; fi
info "the state opens with the new passphrase and not the old one"

if ! grep -q "^TF_VAR_state_passphrase=" "${ENV_FILE}"; then die "phoenix.env has no TF_VAR_state_passphrase= line to replace"; fi
[[ -f "${OLD_ENV}" ]] || cp -p "${ENV_FILE}" "${OLD_ENV}"
python3 - "${ENV_FILE}" "${NEXT_FILE}" <<'PY'
import os, sys
env, nxt = sys.argv[1], sys.argv[2]
new = open(nxt).read().strip()
lines = open(env).read().splitlines(keepends=True)
out = [f"TF_VAR_state_passphrase={new}\n" if l.startswith("TF_VAR_state_passphrase=") else l for l in lines]
tmp = env + ".tmp"
fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd, "w") as f:
    f.writelines(out)
os.replace(tmp, env)
PY
# shellcheck source=/dev/null  # phoenix.env, on the host only
[[ "$(set -a; . "${ENV_FILE}"; printf '%s' "${TF_VAR_state_passphrase}")" == "${NEW}" ]] \
  || die "phoenix.env does not hold the new passphrase; ${OLD_ENV} is the old file"
info "phoenix.env holds the new passphrase"

info "writing ${ESCROW} to the backup rule's two keys"
( set -o pipefail
  { printf 'TOFU_STATE_PASSPHRASE: %s\n' "${NEW}"
    printf 'TOFU_GUEST_IDENTITIES: |\n'; sed 's/^/  /' tofu/identities.auto.tfvars; } \
    | sops --encrypt --filename-override "${ESCROW}" --input-type yaml --output-type yaml /dev/stdin > "${ESCROW}.new" )
mapfile -t HAVE < <(python3 -c 'import sys,re; print("\n".join(sorted(set(re.findall(r"recipient: (age1[0-9a-z]+)", open(sys.argv[1]).read())))))' "${ESCROW}.new")
if [[ "$(printf '%s\n' "${HAVE[@]}" | sort)" != "$(printf '%s\n' "${WANT[@]}" | sort)" ]]; then
  rm -f "${ESCROW}.new"
  die "the new escrow is not sealed to exactly the backup rule's two keys; the old ${ESCROW} is unchanged"
fi
mv -f "${ESCROW}.new" "${ESCROW}"
info "the escrow is sealed to: ${HAVE[*]}"

# The old passphrase's copies go last, once everything they could rescue is done.
for f in "${BEFORE}" "${STATE}.backup" "${OLD_ENV}" "${NEXT_FILE}"; do
  [[ -e "${f}" ]] && shred -u "${f}"
done
info "removed the old state copies, the old phoenix.env and ${NEXT_FILE}"
printf '%s' "${NEW}" | sha256sum | awk '{ print "new passphrase sha256: " $1 }'
printf '\nNext: git add %s, commit and push it to this branch.\n' "${ESCROW}"
