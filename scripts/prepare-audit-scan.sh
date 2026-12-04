#!/usr/bin/env bash
#
# Lay out what the weekly audit is about to publish, for gitleaks (ADR-0174).
#
# The weekly audit runs Claude Code over this repository, then publishes three
# things: the patch and pr-body.md as an artifact and a pull request, and
# pr-body.md again in the job summary. Claude also reads files and runs
# commands, and its execution transcript holds every result it saw. A secret
# that reached the transcript is one the model could have copied into any of
# those, or into an issue it filed. So the job scans the transcript and the
# outputs before anything is uploaded, and a finding stops the job.
#
# gitleaks reads files, not JSON. This writes:
#
#   <dir>/transcript.txt  every string in the execution file, decoded, one per
#                         line, so an escaped "\n" or quote cannot split a
#                         token in two
#   <dir>/<name>          a copy of each other file named, when it exists
#
# and empties every SOPS value, ENC[AES256_GCM,data:...,iv:...,tag:...,type:...],
# to ENC[]. Ciphertext is public in this repository and trips the entropy
# rules; the audit may read the encrypted files. Only that exact shape is
# emptied: anything else in ENC[...] is left for gitleaks to read, so a token
# cannot hide in the scan by being wrapped in ENC[ ].
#
# Usage:
#   scripts/prepare-audit-scan.sh <dir> <execution-file> [file...]
#   scripts/prepare-audit-scan.sh --canary <dir>   write one planted token
#   scripts/prepare-audit-scan.sh --self-test
#
# --canary exists so the job can prove the scan sees a secret before it trusts
# a clean result: a gitleaks that reads nothing passes everything. The token
# is built at run time so this file holds none.
#
# <dir> must not exist yet. A missing or empty execution file is an error: an
# audit without a transcript cannot be shown to be clean.

set -euo pipefail

canary_token() {
  # The shape of a GitHub personal access token, which gitleaks's default
  # github-pat rule matches. Random, so it is never a real one twice.
  printf 'gh%s_' p
  head -c 256 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 36
}

prepare() {
  local dir="$1" exec_file="$2"
  shift 2
  if [[ -e "${dir}" ]]; then
    echo "prepare-audit-scan: ${dir} already exists" >&2
    return 1
  fi
  if [[ ! -s "${exec_file}" ]]; then
    echo "prepare-audit-scan: no execution transcript at '${exec_file}'" >&2
    return 1
  fi
  mkdir -p "${dir}"
  # -s reads a JSON array and JSON lines alike; `.. | strings` is every
  # string at any depth, keys excluded.
  if ! jq -rs '.. | strings' "${exec_file}" > "${dir}/transcript.txt"; then
    echo "prepare-audit-scan: ${exec_file} is not JSON" >&2
    return 1
  fi
  local f
  for f in "$@"; do
    [[ -f "${f}" ]] && cp -- "${f}" "${dir}/$(basename -- "${f}")"
  done
  local b64='[A-Za-z0-9+/=]'
  for f in "${dir}"/*; do
    sed -E -i "s#ENC\\[AES256_GCM,data:${b64}*,iv:${b64}+,tag:${b64}+,type:[a-z]+\\]#ENC[]#g" "${f}"
  done
}

if [[ "${1:-}" == "--self-test" ]]; then
  T="$(mktemp -d)"
  trap 'rm -rf "${T}"' EXIT
  fail=0
  ok() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
  bad() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; fail=1; }
  run() { "${BASH_SOURCE[0]}" "$@" >/dev/null 2>&1; }

  printf '%s\n' '[{"type":"user","message":{"content":[{"type":"tool_result","content":"line one\nTOKEN: ENC[AES256_GCM,data:abc,iv:x,tag:y,type:str]"}]}}]' > "${T}/array.json"
  printf '%s\n%s\n' '{"type":"system","note":"a \"quoted\" word"}' '{"type":"result","result":"done"}' > "${T}/lines.json"
  printf 'patch with ENC[AES256_GCM,data:zz+/=,iv:i0=,tag:t0==,type:str]\n' > "${T}/audit.patch"
  printf 'TOKEN: ENC[not-sops-at-all]\nX: ENC[AES256_GCM,data:abc]\n' > "${T}/fake.json.txt"
  jq -Rs '[.]' "${T}/fake.json.txt" > "${T}/fake.json"
  : > "${T}/empty.json"
  printf 'not json\n' > "${T}/bad.json"

  if run "${T}/a" "${T}/array.json" "${T}/audit.patch" "${T}/absent.md" \
    && grep -qx 'line one' "${T}/a/transcript.txt" \
    && grep -qx 'TOKEN: ENC\[\]' "${T}/a/transcript.txt"; then
    ok "a JSON-array transcript is decoded, one line per line, with ciphertext emptied"
  else
    bad "a JSON-array transcript is decoded, one line per line, with ciphertext emptied"
  fi
  if grep -qx 'patch with ENC\[\]' "${T}/a/audit.patch" 2>/dev/null && [[ ! -e "${T}/a/absent.md" ]]; then
    ok "a named file is copied and emptied of ciphertext; a missing one is skipped"
  else
    bad "a named file is copied and emptied of ciphertext; a missing one is skipped"
  fi
  if run "${T}/b" "${T}/lines.json" && grep -qx 'a "quoted" word' "${T}/b/transcript.txt" \
    && grep -qx 'done' "${T}/b/transcript.txt"; then
    ok "a JSON-lines transcript is decoded, escapes and all"
  else
    bad "a JSON-lines transcript is decoded, escapes and all"
  fi
  if run --canary "${T}/c" && grep -qE '^ghp_[A-Za-z0-9]{36}$' "${T}/c/canary.txt"; then
    ok "the canary is one token in the github-pat shape"
  else
    bad "the canary is one token in the github-pat shape"
  fi
  if run "${T}/g" "${T}/fake.json" && grep -qx 'TOKEN: ENC\[not-sops-at-all\]' "${T}/g/transcript.txt" \
    && grep -qx 'X: ENC\[AES256_GCM,data:abc\]' "${T}/g/transcript.txt"; then
    ok "text in ENC[...] that is not a SOPS value is kept for the scan"
  else
    bad "text in ENC[...] that is not a SOPS value is kept for the scan"
  fi
  # Negative fixtures: each must fail.
  if run "${T}/d" "${T}/empty.json"; then bad "an empty transcript passed"; else ok "an empty transcript fails"; fi
  if run "${T}/e" "${T}/nowhere.json"; then bad "a missing transcript passed"; else ok "a missing transcript fails"; fi
  if run "${T}/f" "${T}/bad.json"; then bad "a transcript that is not JSON passed"; else ok "a transcript that is not JSON fails"; fi
  if run "${T}/a" "${T}/array.json"; then bad "an existing directory was reused"; else ok "an existing directory fails"; fi
  if run; then bad "no arguments passed"; else ok "no arguments is a usage error"; fi
  exit "${fail}"
fi

if [[ "${1:-}" == "--canary" ]]; then
  [[ -n "${2:-}" && ! -e "$2" ]] || { echo "usage: $0 --canary <new dir>" >&2; exit 2; }
  mkdir -p "$2"
  canary_token > "$2/canary.txt"
  exit 0
fi

if (($# < 2)); then
  echo "usage: $0 <dir> <execution-file> [file...]" >&2
  exit 2
fi
prepare "$@"
