#!/usr/bin/env bash
#
# Seal the weekly audit's private evidence with age, and leave no plain text
# behind (ADR-0185).
#
# The audit writes the evidence for each private finding to
# .audit-private/<id>.md in the checkout, beside a ledger row that says only
# `private` (ADR-0165). This step runs after the audit and before anything is
# packaged or uploaded. For each file it:
#
#   1. refuses a name that is not a 10-hex ledger id, or an id with no
#      `private` row in docs/audit/FINDINGS.md: the audit may only seal
#      evidence for a finding it recorded;
#   2. encrypts it to the one recipient in .github/audit-evidence-recipient,
#      a file the audit cannot edit (its Edit rules deny .github/**) and the
#      human-read label guards (ADR-0175);
#   3. deletes the plain text.
#
# Every plain-text file is deleted whatever happens, refused or not, and the
# directory with it, so nothing from it can reach the patch, the artifact or
# a later step. With no recipient on file the evidence is dropped, as it was
# before ADR-0185, and the job warns.
#
# Only the private key, held as AUDIT_EVIDENCE_AGE_KEY in Gerrrt/audit-sync,
# can read what this writes. It never exists in this repository or its runs.
#
# Usage:
#   scripts/seal-audit-evidence.sh SRC_DIR OUT_DIR [RECIPIENT_FILE] [LEDGER]
#     defaults: .github/audit-evidence-recipient, docs/audit/FINDINGS.md
#   scripts/seal-audit-evidence.sh --self-test
#
# Exits 1 if any file was refused or could not be sealed; the job then fails.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

warn() { printf '::warning::%s\n' "$*" >&2; }
err() { printf '::error::%s\n' "$*" >&2; }

# The one recipient: the first line that is an age public key, X25519
# (age1 and 58 characters) or post-quantum (age1pq1, about 1,950; age 1.3).
recipient_of() {
  [[ -f "$1" ]] || return 0
  grep -m1 -E '^age1([02-9ac-hj-np-z]{58}|pq1[02-9ac-hj-np-z]{1000,})$' "$1" || true
}

# True when LEDGER has a row `| ID | private |`.
is_private_row() {
  grep -qE "^\\| $1 \\| private \\|" "$2"
}

seal() {
  local src="$1" out="$2" rfile="$3" ledger="$4" rcpt f name id bad=0 n=0 seen=0
  [[ -d "${src}" ]] || return 0
  src="${src%/}"
  rcpt="$(recipient_of "${rfile}")"
  mkdir -p "${out}"
  while IFS= read -r -d '' f; do
    name="$(basename "${f}")"
    id="${name%.md}"
    seen=1
    # A directory, or anything inside one, is refused and left for the rm -rf
    # below: `rm -f` on a directory fails, and under errexit that failure once
    # ended the run with the plain text still on disk.
    if [[ -d "${f}" ]]; then
      [[ -z "${rcpt}" ]] || { err "refused a directory in the private evidence"; bad=1; }
      continue
    elif [[ "$(dirname "${f}")" != "${src}" ]]; then
      [[ -z "${rcpt}" ]] || { err "refused a private evidence file inside a directory"; bad=1; }
    elif [[ -z "${rcpt}" ]]; then
      :
    elif [[ ! "${name}" =~ ^[0-9a-f]{10}\.md$ ]]; then
      err "refused a private evidence file that is not named <10-hex id>.md"
      bad=1
    elif ! is_private_row "${id}" "${ledger}"; then
      err "refused evidence for ${id}: no private row with that id in the ledger"
      bad=1
    elif age -r "${rcpt}" -o "${out}/${id}.md.age" "${f}"; then
      n=$((n + 1))
      echo "sealed ${id}"
    else
      err "could not seal ${id}"
      rm -f -- "${out}/${id}.md.age"
      bad=1
    fi
    shred -u -- "${f}" 2>/dev/null || rm -f -- "${f}" || bad=1
  done < <(find "${src}" -mindepth 1 -print0)
  if [[ -z "${rcpt}" ]] && ((seen)); then
    warn "no age recipient in ${rfile}; private evidence was dropped, not sealed"
  fi
  # The directories skipped above, and what is in them, go here.
  rm -rf -- "${src}"
  [[ ! -e "${src}" ]] || { err "${src} is still there"; bad=1; }
  echo "sealed ${n} private evidence file(s)"
  return "${bad}"
}

self_test() {
  if ! command -v age >/dev/null || ! command -v age-keygen >/dev/null; then
    printf '\033[0;33m  SKIP\033[0m %s\n' "seal-audit-evidence.sh --self-test: age is not installed"
    return 0
  fi
  local d failed=0 rcpt got
  d="$(mktemp -d)"
  trap 'rm -rf "${d}"' RETURN
  ok() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
  bad() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; failed=1; }
  # expect OK_MESSAGE BAD_MESSAGE COMMAND...: ok when COMMAND succeeds.
  expect() {
    local good="$1" poor="$2"
    shift 2
    if "$@"; then ok "${good}"; else bad "${poor}"; fi
  }
  age-keygen -o "${d}/key" 2>/dev/null
  rcpt="$(age-keygen -y "${d}/key")"
  printf '# the audit evidence recipient\n%s\n' "${rcpt}" >"${d}/recipient"
  cat >"${d}/ledger.md" <<'MD'
| ID | Status | Severity |
| --- | --- | --- |
| 0123456789 | private | high |
| abcdefabcd | open | low |
MD
  fresh() {
    rm -rf "${d}/src" "${d}/out"
    mkdir -p "${d}/src"
  }

  fresh
  printf 'the secret detail\n' >"${d}/src/0123456789.md"
  if seal "${d}/src" "${d}/out" "${d}/recipient" "${d}/ledger.md" >/dev/null 2>&1; then
    got="$(age -d -i "${d}/key" "${d}/out/0123456789.md.age")"
    expect "a private row's evidence is sealed and opens with the key" \
      "the sealed evidence did not decrypt to the original" test "${got}" = "the secret detail"
  else
    bad "sealing a private row's evidence failed"
  fi
  expect "the plain text and its directory are gone" "plain text left behind" test ! -e "${d}/src"
  if grep -rq "the secret detail" "${d}/out"; then bad "plain text reached the output"; else ok "no plain text in the output"; fi

  fresh
  printf 'x\n' >"${d}/src/abcdefabcd.md"
  if seal "${d}/src" "${d}/out" "${d}/recipient" "${d}/ledger.md" >/dev/null 2>&1; then
    bad "evidence for a non-private row was accepted"
  else
    ok "evidence for a row that is not private is refused"
  fi
  expect "the refused file is deleted, not sealed" "a refused file was kept or sealed" \
    test ! -e "${d}/src" -a ! -e "${d}/out/abcdefabcd.md.age"

  fresh
  printf 'x\n' >"${d}/src/notes.txt"
  mkdir "${d}/src/sub" && printf 'y\n' >"${d}/src/sub/0123456789.md"
  if seal "${d}/src" "${d}/out" "${d}/recipient" "${d}/ledger.md" >/dev/null 2>&1; then
    bad "a badly named file was accepted"
  else
    ok "a file not named <id>.md is refused"
  fi
  expect "a nested directory is removed too" "a nested directory survived" test ! -e "${d}/src"

  # As the workflow runs it: a child process under errexit, not a call inside
  # `if`, where errexit is off and the cases above cannot see it stop early.
  # find lists aaa, then sub, then sub's file, then zzz.
  fresh
  printf 'a\n' >"${d}/src/aaa.md"
  mkdir "${d}/src/sub" && printf 'the secret detail\n' >"${d}/src/sub/0123456789.md"
  printf 'the secret detail\n' >"${d}/src/0123456789.md"
  printf 'z\n' >"${d}/src/zzz.md"
  if "${BASH_SOURCE[0]}" "${d}/src" "${d}/out" "${d}/recipient" "${d}/ledger.md" >/dev/null 2>&1; then
    bad "a subdirectory in the evidence was accepted"
  else
    ok "a subdirectory in the evidence is refused"
  fi
  expect "run as a child, a subdirectory still leaves no plain text" "plain text left behind by a child run" \
    test ! -e "${d}/src"
  expect "  and the file beside it is still sealed" "the file beside a subdirectory was not sealed" \
    test "$(age -d -i "${d}/key" "${d}/out/0123456789.md.age" 2>/dev/null)" = "the secret detail"

  fresh
  printf 'the secret detail\n' >"${d}/src/0123456789.md"
  if seal "${d}/src" "${d}/out" "${d}/none" "${d}/ledger.md" >/dev/null 2>&1; then
    expect "with no recipient the evidence is dropped, nothing written" "with no recipient something was kept" \
      test ! -e "${d}/src" -a -z "$(ls -A "${d}/out")"
  else
    bad "no recipient should warn, not fail"
  fi

  if age-keygen -pq -o "${d}/pqkey" 2>/dev/null; then
    printf '%s\n' "$(age-keygen -y "${d}/pqkey")" >"${d}/pqrecipient"
    fresh
    printf 'the secret detail\n' >"${d}/src/0123456789.md"
    seal "${d}/src" "${d}/out" "${d}/pqrecipient" "${d}/ledger.md" >/dev/null 2>&1 || true
    expect "a post-quantum recipient seals, and its key opens it" "a post-quantum recipient did not round-trip" \
      test "$(age -d -i "${d}/pqkey" "${d}/out/0123456789.md.age" 2>/dev/null)" = "the secret detail"
  else
    # This age predates 1.3 and cannot make a post-quantum key (ci.yml's is
    # 1.2.1; the audit's seal step builds 1.3.1): check only that such a
    # recipient line is the one read.
    printf '# comment\nage1pq1%s\n' "$(printf 'q%.0s' {1..1950})" >"${d}/pqrecipient"
    expect "a post-quantum recipient line is read (no round trip: age < 1.3)" \
      "a post-quantum recipient line was not read" \
      test "$(recipient_of "${d}/pqrecipient")" = "$(sed -n 2p "${d}/pqrecipient")"
  fi

  rm -rf "${d}/src" "${d}/out"
  if seal "${d}/src" "${d}/out" "${d}/recipient" "${d}/ledger.md" >/dev/null 2>&1; then
    ok "no evidence directory is a clean no-op"
  else
    bad "a missing directory failed"
  fi

  return "${failed}"
}

if [[ "${1:-}" == "--self-test" ]]; then
  self_test
  exit $?
fi
(($# >= 2 && $# <= 4)) || { sed -n '27,31p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2; exit 2; }
seal "$1" "$2" "${3:-${REPO_ROOT}/.github/audit-evidence-recipient}" "${4:-${REPO_ROOT}/docs/audit/FINDINGS.md}"
