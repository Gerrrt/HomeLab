#!/usr/bin/env bash
#
# Vendor the Atomic Red Team technique files atomics/catalogue.yaml uses into
# atomics/vendor/, from one commit of redcanaryco/atomic-red-team, or check
# that what is vendored is still that commit's, byte for byte (ADR-0189).
#
# WHY VENDORED. The tests decide what runs on a lab endpoint as its
# administrator. A change to them is a reviewed diff in a PR, not whatever
# upstream's master holds on the day of the run, and the run needs nothing
# from the internet. The reasoning is ADR-0080's for the Sysmon config.
#
# WHAT COMES IN. atomics/<T>/<T>.yaml for each technique the catalogue names,
# as <T>.yaml, and upstream's LICENSE.txt (MIT) as LICENSE. Nothing from
# atomics/<T>/src or bin: scripts/atomic_plan.py refuses a test that needs a
# prerequisite, so no payload file is ever needed.
#
# WHAT IS OURS, AND KEPT. NOTICE, which says this repository's licence does
# not extend to the vendored files, and VENDORED, which records the commit and
# each file's sha256. This script rewrites VENDORED and never touches NOTICE.
#
# Usage: scripts/vendor-atomics.sh <40-char commit>   replace the vendored files
#        scripts/vendor-atomics.sh --check            re-fetch VENDORED's commit and diff
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="${REPO}/atomics/vendor"
CATALOGUE="${REPO}/atomics/catalogue.yaml"
UPSTREAM="redcanaryco/atomic-red-team"
OURS=(NOTICE VENDORED)

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

command -v curl >/dev/null || die "curl is required"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

# The techniques the catalogue names, one per line, deduplicated.
techniques() {
  awk '/^[[:space:]]*-?[[:space:]]*technique:/ {print $NF}' "${CATALOGUE}" | sort -u
}

# Fetch <sha>'s copy of each technique file and the licence into ${WORK}/tree.
fetch() {
  local sha="$1" t
  mkdir -p "${WORK}/tree"
  while IFS= read -r t; do
    [[ "${t}" =~ ^T[0-9]{4}(\.[0-9]{3})?$ ]] || die "the catalogue names '${t}', not an ATT&CK technique ID"
    curl -fsSL --retry 3 "https://raw.githubusercontent.com/${UPSTREAM}/${sha}/atomics/${t}/${t}.yaml" \
      -o "${WORK}/tree/${t}.yaml" || die "could not fetch ${t} from ${UPSTREAM} at ${sha}"
  done < <(techniques)
  curl -fsSL --retry 3 "https://raw.githubusercontent.com/${UPSTREAM}/${sha}/LICENSE.txt" -o "${WORK}/tree/LICENSE" \
    || die "${sha} has no LICENSE.txt: the licence these were vendored under may have changed"
}

if [[ "${1:-}" == "--check" ]]; then
  [[ -f "${DEST}/VENDORED" ]] || die "nothing vendored at ${DEST}"
  [[ -s "${DEST}/NOTICE" ]] || die "${DEST}/NOTICE is missing or empty"
  sha="$(awk '/^commit:/ {print $2}' "${DEST}/VENDORED")"
  [[ "${sha}" =~ ^[0-9a-f]{40}$ ]] || die "VENDORED names no commit"
  fetch "${sha}"
  excludes=()
  for f in "${OURS[@]}"; do excludes+=(-x "${f}"); done
  if diff -r "${excludes[@]}" "${WORK}/tree" "${DEST}"; then
    printf 'vendored atomics match %s@%s\n' "${UPSTREAM}" "${sha}"
    exit 0
  fi
  die "the vendored atomics differ from ${UPSTREAM}@${sha}, or the catalogue names a technique not vendored"
fi

sha="${1:-}"
[[ "${sha}" =~ ^[0-9a-f]{40}$ ]] \
  || die "usage: scripts/vendor-atomics.sh <40-char commit sha> | --check — a branch moves, a full SHA does not"
[[ -s "${DEST}/NOTICE" ]] || die "${DEST}/NOTICE is missing or empty. Write it before vendoring"

fetch "${sha}"
cp "${DEST}/NOTICE" "${WORK}/tree/NOTICE"
{
  printf '# Vendored by scripts/vendor-atomics.sh. Do not edit the files beside this one\n'
  printf '# by hand: re-vendor instead, so the diff is upstream'"'"'s (ADR-0189).\n'
  printf 'upstream: https://github.com/%s\n' "${UPSTREAM}"
  printf 'commit: %s\n' "${sha}"
  printf 'vendored: %s\n' "$(date -u +%Y-%m-%d)"
  printf 'sha256:\n'
  (cd "${WORK}/tree" && for f in LICENSE T*.yaml; do
    printf '  %s: %s\n' "${f}" "$(sha256sum "${f}" | cut -d' ' -f1)"
  done)
} > "${WORK}/tree/VENDORED"

rm -rf "${DEST}"
mkdir -p "${DEST}"
cp -R "${WORK}/tree/." "${DEST}/"
printf 'vendored %s@%s into %s\n' "${UPSTREAM}" "${sha}" "${DEST#"${REPO}"/}"
