#!/usr/bin/env bash
#
# Scan every pinned image in every stack for fixable HIGH and CRITICAL CVEs.
#
# A digest says which bytes run; it says nothing about whether those bytes are
# safe. digests.yml checks the first claim weekly, and until #852 nothing checked
# the second: Dependabot moves a tag when upstream releases, and is silent about
# a digest that has carried a fixed CVE for a month because no release came.
#
# This is the scan half. It writes one trivy JSON report per image into --out,
# and scripts/cve_report.py turns those into a job summary and issues. The split
# keeps every `docker run` in shell, where scripts/check_image_pins.py can trace
# its image back to image-for.sh, and keeps the issue logic in something that
# can be self-tested.
#
# What is scanned
# ---------------
# Every `image:` line in every compose.yaml that scripts/stacks.sh lists —
# profiled tooling included, because a linter image runs in CI with a token in
# reach — deduplicated, so caddy pinned in three stacks is scanned once and
# reported against all three. A reference without a digest is refused: the scan
# is a statement about what is deployed, and a tag is not that.
#
# Also every Dockerfile under a stack's directory, built here and scanned as
# built, under that stack (ADR-0147, ADR-0184). A service built on its host has
# no `image:` to read. Its base is digest-pinned and its apt packages come from
# the archive snapshot that base names, so this build installs what the host's
# build installs, and scanning it covers the packages layered on the base as
# well as the base. The built image is reported as `built/<stack>/<dir>` at its
# image id. Each base must still be pinned by digest, or nothing is scanned.
# A build that fails is recorded like a scan that fails.
#
# An image whose service is profiled `lint` or `scan` only is reported under
# the pseudo-stack `tooling`, not the stack whose compose.yaml pins it. Those
# are the linters and scanners CI and the Mac run (markdownlint, tofu, packer,
# gitleaks, trivy, ...); they are pinned in stacks/observability/compose.yaml
# so Dependabot sees them, and never run on prometheus. Reported under
# `observability`, their CVE issues said they did. cve_report.py labels
# `tooling` as `ci`. Every other profile (capture, backup, rip, ml, certs)
# runs on its stack's host, and keeps its stack.
#
# How
# ---
# trivy, pinned in stacks/observability/compose.yaml, with --image-src remote:
# it reads manifest and layers from the registry by digest, so nothing is
# pulled into the daemon, the same way pin-digests.sh needs no daemon. The
# vulnerability database is fetched once before the loop, from ghcr.io with
# public.ecr.aws as the fallback, and every scan then runs with
# --skip-db-update, so fifty scans do not mean fifty downloads.
#
# --ignore-unfixed is the filter, and it is the point: a finding with a fixed
# version is one a bump closes. There is deliberately no ignore file —
# see the .gitleaksignore argument in scripts/check_docs.py. What there is
# instead is vex/ (ADR-0186): an OpenVEX statement that one image DIGEST is not
# affected by one finding in one PACKAGE, with the reason, for 180 days at
# most. scripts/check_vex.py --emit writes the statements still in force into
# one document, and trivy is given it with --show-suppressed, so a covered
# finding is reported as not affected, never dropped. A bump changes the
# digest and the statement stops applying. Built images are not covered: a
# finding in one is fixed in its Dockerfile. The one thing
# cve_report.py drops is a shape of version, not a list of IDs: a Go main
# module's `+dirty` VCS stamp, which trivy cannot order against a release
# (#985). Its docstring says why that cannot grow into one. The one file
# skipped is gosu, and only in the repositories scripts/gosu-skip.txt lists,
# under the rule that file states and two checks enforce (#995, #980).
#
# An image that fails to scan is recorded and the loop carries on, and the
# script exits non-zero at the end. A skipped image must not read as a clean
# one.
#
# Usage:
#   scripts/scan-images.sh [--out DIR] [--cache DIR] [--extra REF]
#
#   --out DIR     where reports go (default: .scan/ in the repo, gitignored)
#   --cache DIR   trivy's cache, i.e. the database (default: ~/.cache/trivy)
#   --extra REF   also scan REF, reported under the pseudo-stack `test`. This
#                 is how a known-vulnerable image proves the issue path works.
#   --self-test   run the compose-reading fixtures, then exit (no docker)
#
# Writes DIR/images.tsv (index, reference, comma-separated stacks), per
# image DIR/<index>.json or DIR/<index>.err, and DIR/vex.openvex.json when a
# VEX statement is in force. DIR/images.complete, the row count, is written
# only once every image has its row: cve_report.py closes an issue as "no
# longer pinned" only against a complete index, since a run that stopped short
# has not shown an image unpinned.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${REPO_ROOT}/.scan"
CACHE="${XDG_CACHE_HOME:-${HOME}/.cache}/trivy"
EXTRA=""

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
info() { printf '\033[0;34m--\033[0m %s\n' "$*" >&2; }

# Every `image:` in a compose file, one per line as `<reference>\t<tool>`,
# where <tool> is 1 when the image's service is profiled `lint` or `scan` and
# nothing else, and 0 otherwise. A service's `profiles:` may come before or
# after its `image:` (gitleaks lists it first), so each service is held until
# the next one starts. Only the inline list form (`profiles: ["lint"]`) is read,
# which is the only form in this tree; any other form counts as not a tool, so a
# misread keeps an image under its stack rather than moving it. Quotes are
# stripped as pin-digests.sh strips them.
images_of() {
  awk '
    function flush() {
      if (img != "") print img "\t" ((prof != "" && tool) ? 1 : 0)
      img = ""; prof = ""; tool = 1
    }
    BEGIN { tool = 1 }
    /^[^[:space:]#]/ { flush(); in_services = ($0 ~ /^services:[[:space:]]*$/); next }
    in_services && /^  [A-Za-z0-9_.-]+:[[:space:]]*$/ { flush(); next }
    $1 == "image:" {
      v = $2
      sub(/^"/, "", v); sub(/"$/, "", v)
      sub(/^\047/, "", v); sub(/\047$/, "", v)
      if (v == "") next
      if (!in_services) { print v "\t0"; next }
      img = v; next
    }
    in_services && $1 == "profiles:" {
      line = $0
      sub(/^[^:]*:[[:space:]]*/, "", line)
      if (line !~ /^\[.*\]/) { prof = "?"; tool = 0; next }
      gsub(/[][\"\047[:space:]]/, "", line)
      n = split(line, names, ",")
      prof = line
      for (k = 1; k <= n; k++) if (names[k] != "lint" && names[k] != "scan") tool = 0
      if (n == 0) tool = 0
      next
    }
    END { flush() }
  ' "$1"
}

# Every `FROM` reference in the Dockerfiles under a directory, one per line.
# Only the plain form is read (`FROM ref` or `FROM ref AS name`); a `--platform`
# flag is skipped over, and a stage that builds FROM an earlier stage's name is
# not an image and is left out.
froms_of() {
  local f
  while IFS= read -r -d '' f; do
    awk '
      toupper($1) == "FROM" {
        i = 2
        while ($i ~ /^--/) i++
        ref = $i
        if (ref == "") next
        if (ref in stage) next
        print ref
        if (toupper($(i + 1)) == "AS" && $(i + 2) != "") stage[$(i + 2)] = 1
      }
    ' "${f}"
  done < <(find "$1" -name Dockerfile -type f -print0 | sort -z)
}

# Every directory under DIR holding a Dockerfile, one per line, sorted.
build_dirs_of() {
  # dirname, not GNU find's -printf, so this runs on a Mac's BSD find too.
  find "$1" -name Dockerfile -type f -exec dirname {} \; | sort
}

self_test() {
  local dir failed=0 got want
  dir="$(mktemp -d)" || die "mktemp failed"
  trap 'rm -rf "${dir}"' RETURN
  ok() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
  bad() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; failed=1; }
  cat >"${dir}/compose.yaml" <<'YAML'
x-defaults: &defaults
  restart: unless-stopped

services:
  app:
    <<: *defaults
    image: "app:1@sha256:aa"
  gitleaks:
    profiles: ["scan"]
    image: zricethezav/gitleaks:v8@sha256:bb
  markdownlint:
    image: 'davidanson/markdownlint-cli2:v0@sha256:cc'
    profiles: ["lint"]
  capture:
    image: tcpdump:1@sha256:dd
    profiles: ["capture"]
  mixed:
    image: tool:1@sha256:ee
    profiles: ["lint", "backup"]
  block:
    image: other:1@sha256:ff
    profiles:
      - lint

volumes:
  data:
YAML
  got="$(images_of "${dir}/compose.yaml")"
  want="$(printf '%s\n' 'app:1@sha256:aa	0' 'zricethezav/gitleaks:v8@sha256:bb	1' \
    'davidanson/markdownlint-cli2:v0@sha256:cc	1' 'tcpdump:1@sha256:dd	0' \
    'tool:1@sha256:ee	0' 'other:1@sha256:ff	0')"
  check() { if [[ "$2" == "$3" ]]; then ok "$1"; else bad "$1: got [$2] want [$3]"; fi; }
  check "a service with no profile keeps its stack" "$(sed -n 1p <<<"${got}")" "$(sed -n 1p <<<"${want}")"
  check "profiles before image: a scan tool" "$(sed -n 2p <<<"${got}")" "$(sed -n 2p <<<"${want}")"
  check "profiles after image: a lint tool, quotes stripped" "$(sed -n 3p <<<"${got}")" "$(sed -n 3p <<<"${want}")"
  check "a host-side profile keeps its stack" "$(sed -n 4p <<<"${got}")" "$(sed -n 4p <<<"${want}")"
  check "lint plus a host profile keeps its stack" "$(sed -n 5p <<<"${got}")" "$(sed -n 5p <<<"${want}")"
  check "a block-list profile is not read as a tool" "$(sed -n 6p <<<"${got}")" "$(sed -n 6p <<<"${want}")"
  check "every image is listed once, none outside services invented" "$(wc -l <<<"${got}" | tr -d ' ')" "6"
  mkdir -p "${dir}/stack/tool"
  cat >"${dir}/stack/tool/Dockerfile" <<'DOCKERFILE'
# a comment naming FROM debian is not read
FROM --platform=linux/amd64 debian:13-slim@sha256:aa AS build
RUN true
FROM build
from alpine:3@sha256:bb
DOCKERFILE
  got="$(froms_of "${dir}/stack")"
  check "a Dockerfile's FROM images are read, flags skipped" "$(sed -n 1p <<<"${got}")" "debian:13-slim@sha256:aa"
  check "a lowercase from is read" "$(sed -n 2p <<<"${got}")" "alpine:3@sha256:bb"
  check "a FROM an earlier stage is not an image" "$(wc -l <<<"${got}" | tr -d ' ')" "2"
  mkdir -p "${dir}/stack/other"
  printf 'FROM alpine:3@sha256:cc\n' >"${dir}/stack/other/Dockerfile"
  got="$(build_dirs_of "${dir}/stack")"
  check "every Dockerfile's directory is built" "${got}" "$(printf '%s\n' "${dir}/stack/other" "${dir}/stack/tool")"
  return "${failed}"
}

while (($#)); do
  case "$1" in
    --out) OUT="${2:?--out needs a directory}"; shift 2 ;;
    --cache) CACHE="${2:?--cache needs a directory}"; shift 2 ;;
    --extra) [[ -n "${2:-}" ]] || die "--extra needs a value"; EXTRA="$2"; shift 2 ;;
    --self-test) self_test; exit $? ;;
    -h | --help) sed -n '71,82p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

command -v docker >/dev/null 2>&1 || die "docker is required"

TRIVY_IMAGE="$("${REPO_ROOT}/scripts/image-for.sh" trivy)"
DB_REPOS='ghcr.io/aquasecurity/trivy-db:2,public.ecr.aws/aquasecurity/trivy-db:2'
JAVA_DB_REPOS='ghcr.io/aquasecurity/trivy-java-db:1,public.ecr.aws/aquasecurity/trivy-java-db:1'

# --out is cleared of the previous run's reports, so it must be a directory
# this script owns: empty, new, or carrying the marker an earlier run left. A
# directory with anything else in it is refused rather than cleaned, because
# `--out ~/somewhere` must not cost someone their settings.json.
MARKER=".scan-images"
if [[ -d "${OUT}" && ! -e "${OUT}/${MARKER}" ]] && [[ -n "$(ls -A "${OUT}")" ]]; then
  die "${OUT} is not empty and was not written by this script; pick a new --out"
fi
mkdir -p "${OUT}" "${CACHE}"
touch "${OUT}/${MARKER}"
# Only the names this script writes: images.tsv, images.complete,
# vex.openvex.json and NNN.json / NNN.err.
for f in "${OUT}"/*; do
  [[ "${f##*/}" =~ ^(images\.(tsv|complete)|vex\.openvex\.json|[0-9]{3,}\.(json|err))$ ]] && rm -f -- "${f}"
done

# reference -> comma-separated stacks, in first-seen order. Same awk as
# pin-digests.sh, quote stripping included.
declare -A stacks_of=()
declare -a order=()
add() {
  local ref="$1" stack="$2"
  if [[ -z "${stacks_of[${ref}]+x}" ]]; then
    order+=("${ref}")
    stacks_of[${ref}]="${stack}"
  elif [[ ",${stacks_of[${ref}]}," != *",${stack},"* ]]; then
    stacks_of[${ref}]+=",${stack}"
  fi
}

# Captured first, not read from a process substitution: stacks.sh prints the
# good stacks before failing on a malformed one, and `< <(...)` would discard
# that failure and scan an incomplete list as if it were complete.
stack_paths="$("${REPO_ROOT}/scripts/stacks.sh" --paths)" || die "scripts/stacks.sh failed; not scanning a partial list"

unpinned=()
builds=()
while read -r sd; do
  stack="${sd#stacks/}"
  while IFS=$'\t' read -r ref tool; do
    [[ "${ref}" == *@sha256:* ]] || { unpinned+=("${stack}: ${ref}"); continue; }
    if ((tool)); then add "${ref}" "tooling"; else add "${ref}" "${stack}"; fi
  done < <(images_of "${REPO_ROOT}/${sd}/compose.yaml")
  while read -r ref; do
    [[ "${ref}" == *@sha256:* ]] || unpinned+=("${stack}: ${ref}")
  done < <(froms_of "${REPO_ROOT}/${sd}")
  while read -r bd; do
    [[ -n "${bd}" ]] && builds+=("${stack}"$'\t'"${bd}")
  done < <(build_dirs_of "${REPO_ROOT}/${sd}")
done <<<"${stack_paths}"

((${#unpinned[@]} == 0)) || die "refusing to scan unpinned references: ${unpinned[*]}"
((${#order[@]} > 0)) || die "no image: lines found under stacks/"

if [[ -n "${EXTRA}" ]]; then
  [[ "${EXTRA}" == *@sha256:* ]] || die "--extra ${EXTRA} has no digest; pin it as compose.yaml would"
  add "${EXTRA}" "test"
fi

# --user keeps the cache and reports owned by whoever ran this, not root.
# --network bridge: Trivy downloads its vulnerability databases below.
# /in holds the saved tarballs of the images built here, read-only.
BUILT="$(mktemp -d)"
trap 'rm -rf "${BUILT}"' EXIT
chmod 755 "${BUILT}"
trivy() {
  docker run --network bridge --rm --user "$(id -u):$(id -g)" -e HOME=/tmp \
    -v "${CACHE}:/cache" -v "${BUILT}:/in:ro" "${TRIVY_IMAGE}" "$@" --cache-dir /cache
}

# The VEX statements in force (ADR-0186), checked first: a malformed one is
# refused here as CI refuses it. The document is kept beside the reports, so
# cve_report.py can quote each statement's reason.
python3 "${REPO_ROOT}/scripts/check_vex.py" --emit "${BUILT}/vex.openvex.json" >&2 \
  || die "vex/ has errors; see scripts/check_vex.py"
vex=()
if [[ -f "${BUILT}/vex.openvex.json" ]]; then
  chmod 644 "${BUILT}/vex.openvex.json"
  cp "${BUILT}/vex.openvex.json" "${OUT}/vex.openvex.json"
  vex=(--vex /in/vex.openvex.json --show-suppressed)
fi

info "trivy: ${TRIVY_IMAGE}"
info "updating the vulnerability databases"
trivy image --quiet --download-db-only --db-repository "${DB_REPOS}"
trivy image --quiet --download-java-db-only --java-db-repository "${JAVA_DB_REPOS}"

# The repositories whose gosu is skipped, comments and blank lines removed.
GOSU_SKIP="$(grep -vE '^[[:space:]]*(#|$)' "${REPO_ROOT}/scripts/gosu-skip.txt")" \
  || die "scripts/gosu-skip.txt lists no repository"

failed=0
i=0
# One count across both loops, so the registry images' [i/total] ends at total.
total=$((${#builds[@]} + ${#order[@]}))

# The locally built images first: build, save, scan the tarball. trivy reads a
# tarball with --input, so nothing here needs the daemon's socket.
for entry in "${builds[@]}"; do
  stack="${entry%%$'\t'*}"
  bd="${entry#*$'\t'}"
  i=$((i + 1))
  n="$(printf '%03d' "${i}")"
  name="built/${stack}/$(basename "${bd}")"
  info "[build ${i}] ${name}"
  if ! id="$(docker build --quiet --platform linux/amd64 "${bd}" 2>"${OUT}/${n}.err")"; then
    printf '%s\t%s\t%s\n' "${n}" "${name}@unbuilt" "${stack}" >>"${OUT}/images.tsv"
    printf '  \033[0;31mbuild failed\033[0m: %s\n' "$(tail -n 1 "${OUT}/${n}.err")" >&2
    failed=$((failed + 1))
    continue
  fi
  printf '%s\t%s\t%s\n' "${n}" "${name}@${id}" "${stack}" >>"${OUT}/images.tsv"
  if ! docker save -o "${BUILT}/${n}.tar" "${id}" 2>"${OUT}/${n}.err" \
    || ! chmod 644 "${BUILT}/${n}.tar" \
    || ! trivy image --quiet --input "/in/${n}.tar" \
      --scanners vuln --severity HIGH,CRITICAL --ignore-unfixed \
      --skip-db-update --skip-java-db-update --format json \
      >"${OUT}/${n}.json" 2>"${OUT}/${n}.err"; then
    rm -f "${OUT}/${n}.json"
    printf '  \033[0;31mscan failed\033[0m: %s\n' "$(tail -n 1 "${OUT}/${n}.err")" >&2
    failed=$((failed + 1))
    continue
  fi
  rm -f "${OUT}/${n}.err" "${BUILT}/${n}.tar"
done

for ref in "${order[@]}"; do
  i=$((i + 1))
  n="$(printf '%03d' "${i}")"
  printf '%s\t%s\t%s\n' "${n}" "${ref}" "${stacks_of[${ref}]}" >>"${OUT}/images.tsv"
  info "[${i}/${total}] ${ref%%@*}"
  # The one skipped file: gosu, in a repository scripts/gosu-skip.txt lists
  # (#995, #980). That file states the rule: gosu runs only when the container
  # starts as root, and every service runs the image as 999:999.
  # check_compose_health.py enforces the second half and check_gosu_skip.sh
  # proves the first, on each pinned image. gosu in any other image is still
  # reported.
  skip=()
  name="${ref%%@*}"
  # A tag comes off only the last path component, so a registry port stays:
  # `registry:5000/postgres@sha256:…` is `registry:5000/postgres`, as in
  # check_compose_health.py's image_repository().
  [[ "${name##*/}" == *:* ]] && name="${name%:*}"
  if grep -qxF "${name}" <<<"${GOSU_SKIP}"; then
    skip=(--skip-files usr/local/bin/gosu)
  fi
  if ! trivy image --quiet --image-src remote --platform linux/amd64 \
      --scanners vuln --severity HIGH,CRITICAL --ignore-unfixed "${skip[@]}" "${vex[@]}" \
      --skip-db-update --skip-java-db-update --format json "${ref}" \
      >"${OUT}/${n}.json" 2>"${OUT}/${n}.err"; then
    rm -f "${OUT}/${n}.json"
    printf '  \033[0;31mscan failed\033[0m: %s\n' "$(tail -n 1 "${OUT}/${n}.err")" >&2
    failed=$((failed + 1))
    continue
  fi
  rm -f "${OUT}/${n}.err"
done

# Every image has its row, scanned or not: the index is whole.
printf '%s\n' "${i}" >"${OUT}/images.complete"
info "scanned ${i} image(s) into ${OUT}"
((failed == 0)) || die "${failed} image(s) could not be scanned; see ${OUT}/*.err"
