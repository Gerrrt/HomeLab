#!/usr/bin/env bash
#
# Prove the first half of scripts/gosu-skip.txt's rule on every pinned image it
# covers: started as 999:999, the entrypoint never runs gosu (#995, #980).
#
# scan-images.sh skips /usr/local/bin/gosu in the repositories gosu-skip.txt
# lists, so their gosu CVEs never reach an issue. That is honest only while
# gosu cannot run. check_compose_health.py holds every such service to
# `user: "999:999"`. This checks the other half, which is the image's to keep:
# that its entrypoint calls gosu only when started as root. A bump that changes
# that fails here, rather than hiding findings in a file that now runs.
#
# For each pinned image of a listed repository, under every stacks/*/compose.yaml
# (resolved per service through image-for.sh), it boots the image twice. A
# stand-in gosu is mounted over /usr/local/bin/gosu. It records that it ran and
# exits 1, so the entrypoint cannot carry on as if it had dropped privilege.
#
#   999:999  the service's own user, twice on one scratch volume: a first
#            start, which initialises it, and a restart against the cluster
#            that start made, which is every later start of a deployed
#            service. Both must reach "ready to accept connections" and leave
#            no marker. That is the claim gosu-skip.txt makes.
#   root     the image's default user. It must leave the marker. That proves
#            the stand-in is really on the entrypoint's path, so a clean
#            999:999 run means gosu was not called, not that it was not found.
#
# The data directory is a scratch volume (a tmpfs for the control) at the
# image's own PGDATA, removed at the end, and the password is a throwaway, so
# nothing persists and nothing real is touched. The containers
# carry homelab.logs=off, so production Alloy does not ingest them.
#
# Usage: scripts/check_gosu_skip.sh [--skips-file PATH]
#        scripts/check_gosu_skip.sh --self-test
#
# --self-test first checks which pull errors count as a throttle, which needs no
# docker. Then it runs this script four times at once, each over the pinned
# postgres images only: as it is, which must pass; with an entrypoint that
# calls gosu whatever the user, which must fail on the gosu call; with one
# that never calls it, even as root, which must fail on the control; and with
# a list that names a repository no stack pins, which must fail on the stale
# entry. A real image cannot be made to change its entrypoint on demand, so
# the two entrypoints are shell wrappers mounted over the image's, chosen by
# --entrypoint-wrapper FILE; --gosu-skip FILE stands in for gosu-skip.txt.
# Both are for the suite only.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKIPS_FILE=""
FAILED=0
READY_TIMEOUT=120

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
info() { printf '\033[0;34m--\033[0m %s\n' "$*"; }
pass() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
fail() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; FAILED=1; }

# True if a failed pull's output says the registry throttled it. ghcr.io words
# that two ways: `toomanyrequests: …`, and on 2026-12-22 `retry-after: 972.27µs,
# allowed: 44000/minute` without the word. The second needs both halves, so no
# other registry error matches. check_compose_health.py's THROTTLE_RE is the
# same test; change both together.
throttled() { # output
  local bare='retry-after: [^,]+, allowed: [0-9]+/minute'
  [[ "${1,,}" == *toomanyrequests* || "${1,,}" =~ ${bare} ]]
}

while (($#)); do
  case "$1" in
    --skips-file) SKIPS_FILE="${2:?--skips-file needs a path}"; shift ;;
    --gosu-skip) GOSU_SKIP_FILE="${2:?--gosu-skip needs a path}"; shift ;;
    --entrypoint-wrapper) WRAPPER="${2:?--entrypoint-wrapper needs a path}"; shift ;;
    --self-test) SELF_TEST=1 ;;
    *) die "unknown argument: $1" ;;
  esac
  shift
done
GOSU_SKIP_FILE="${GOSU_SKIP_FILE:-${REPO_ROOT}/scripts/gosu-skip.txt}"
WRAP=()
[[ -n "${WRAPPER:-}" ]] && WRAP=(-v "${WRAPPER}:/hl-entry:ro" --entrypoint /hl-entry)

if ((${SELF_TEST:-0})); then
  # What counts as a throttle, first: it needs no docker.
  st_failed=0
  wording() { # want(yes|no) output
    local got=no
    throttled "$2" && got=yes
    if [[ "${got}" == "$1" ]]; then
      pass "throttled=$1: $2"
    else
      printf '\033[0;31m  FAIL\033[0m throttled=%s, want %s: %s\n' "${got}" "$1" "$2"
      st_failed=1
    fi
  }
  wording yes 'toomanyrequests: retry-after: 694.632us, allowed: 44000/minute'
  wording yes 'Error response from daemon: error from registry: retry-after: 972.27µs, allowed: 44000/minute'
  wording no 'Error response from daemon: manifest unknown'
  wording no 'error from registry: retry-after: 30s'
  wording no 'error from registry: denied, allowed: 5/minute'
  if ! { command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; }; then
    printf '\033[0;33m  SKIP\033[0m %s\n' "check_gosu_skip.sh --self-test: no docker daemon"
    exit "${st_failed}"
  fi
  tmp="$(mktemp -d)"
  trap 'rm -rf "${tmp}"' EXIT
  printf 'postgres\n' > "${tmp}/list"
  printf 'postgres\nexample.invalid/no-such-repository\n' > "${tmp}/stale"
  # The official image's entrypoint and command, run after the wrapper's own
  # decision. `always` calls the stand-in gosu first, whoever it runs as;
  # `never` exits as root without it, where the real entrypoint would call it.
  # Exiting, not waiting, so the control ends at once rather than after the
  # whole READY_TIMEOUT.
  printf '#!/bin/sh\ngosu postgres true\nexec docker-entrypoint.sh postgres\n' > "${tmp}/always"
  # shellcheck disable=SC2016  # $(id -u) is the wrapper's, run inside the container
  printf '#!/bin/sh\n[ "$(id -u)" = 0 ] && exit 0\nexec docker-entrypoint.sh postgres\n' > "${tmp}/never"
  chmod 0755 "${tmp}/always" "${tmp}/never"
  run() { # name args...
    local name="$1" rc=0
    shift
    "$0" "$@" > "${tmp}/${name}.out" 2>&1 || rc=$?
    echo "${rc}" > "${tmp}/${name}.rc"
  }
  run real --gosu-skip "${tmp}/list" &
  run always --gosu-skip "${tmp}/list" --entrypoint-wrapper "${tmp}/always" &
  run never --gosu-skip "${tmp}/list" --entrypoint-wrapper "${tmp}/never" &
  run stale --gosu-skip "${tmp}/stale" &
  wait
  verdict() { # description name want_rc pattern
    local rc
    rc="$(cat "${tmp}/$2.rc")"
    if [[ "${rc}" == "$3" ]] && grep -qE "$4" "${tmp}/$2.out"; then
      pass "$1"
    else
      printf '\033[0;31m  FAIL\033[0m %s (exit %s; output:)\n' "$1" "${rc}"
      sed 's/^/        /' "${tmp}/$2.out" | tail -8
      st_failed=1
    fi
  }
  verdict "the pinned postgres images pass" real 0 'OK.* never run gosu as 999:999'
  verdict "an entrypoint that calls gosu as 999:999 fails" always 1 'FAIL.*as 999:999 .*the entrypoint ran gosu'
  verdict "an entrypoint that never calls gosu fails the control" never 1 'FAIL.*stand-in gosu was never called'
  verdict "a listed repository no stack pins fails" stale 1 'FAIL.*no-such-repository, which no stack pins'
  exit "${st_failed}"
fi

# Same contract as the other boot checks: no docker is a recorded skip, never
# a pass (#68).
if ! { command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; }; then
  msg="no docker daemon — gosu-skip.txt's root-only claim not exercised"
  printf '\033[0;33m  SKIP\033[0m %s\n' "${msg}"
  [[ -n "${SKIPS_FILE}" ]] && printf '%s\n' "${msg}" >> "${SKIPS_FILE}"
  exit 0
fi

GOSU_SKIP="$(grep -vE '^[[:space:]]*(#|$)' "${GOSU_SKIP_FILE}")" \
  || die "scripts/gosu-skip.txt lists no repository"

# A reference's repository: the digest dropped, then a tag dropped only from the
# last path component, so `registry:5000/postgres@sha256:…` keeps its port.
# check_compose_health.py's image_repository() and scan-images.sh do the same.
repo_of() {
  local name="${1%%@*}"
  [[ "${name##*/}" == *:* ]] && name="${name%:*}"
  printf '%s\n' "${name}"
}

# Every service in every stack whose image is from a listed repository, as
# `<compose file> <service>` pairs, read the way image-for.sh reads a service.
# Each image is then resolved through image-for.sh itself, the one way a script
# here may name an image, so this boots exactly what compose.yaml pins.
stack_paths="$("${REPO_ROOT}/scripts/stacks.sh" --paths)" || die "scripts/stacks.sh failed"
pairs=()
while read -r sd; do
  compose="${REPO_ROOT}/${sd}/compose.yaml"
  while read -r svc ref; do
    grep -qxF "$(repo_of "${ref}")" <<<"${GOSU_SKIP}" && pairs+=("${compose} ${svc}")
  done < <(awk '
    /^services:/            { in_services = 1; next }
    /^[^[:space:]#]/        { in_services = 0 }
    !in_services            { next }
    /^  [A-Za-z0-9_.-]+:/   { line = $0; sub(/^  /, "", line); sub(/:.*/, "", line); current = line }
    $1 == "image:" && current != "" {
      v = $2
      sub(/^"/, "", v); sub(/"$/, "", v)
      sub(/^\047/, "", v); sub(/\047$/, "", v)
      if (v != "") print current, v
    }
  ' "${compose}")
done <<<"${stack_paths}"

declare -A seen=()
images=()
for pair in "${pairs[@]}"; do
  read -r compose svc <<<"${pair}"
  img="$(COMPOSE_FILE="${compose}" "${REPO_ROOT}/scripts/image-for.sh" "${svc}")" \
    || die "image-for.sh could not resolve ${svc} in ${compose#"${REPO_ROOT}"/}"
  [[ "${img}" == *@sha256:* ]] || die "${compose#"${REPO_ROOT}"/}: ${svc} runs ${img}, not pinned by digest"
  [[ -n "${seen[${img}]+x}" ]] && continue
  seen[${img}]=1
  images+=("${img}")
done

# A listed repository that no stack pins any more is a stale entry: the skip
# would apply to nothing, but the list would still claim it was checked.
while read -r repo; do
  covered=0
  for img in "${images[@]}"; do
    [[ "$(repo_of "${img}")" == "${repo}" ]] && covered=1
  done
  ((covered)) || fail "gosu-skip.txt lists ${repo}, which no stack pins; remove the entry"
done <<<"${GOSU_SKIP}"
((${#images[@]} > 0)) || die "no stack pins a repository gosu-skip.txt lists"

TAG="gosucheck-$$"
n=0
WORK="$(mktemp -d)"
# shellcheck disable=SC2317,SC2329  # reached through the EXIT trap
cleanup() {
  docker ps -aq --filter "label=homelab.gosucheck=${TAG}" | xargs -r docker rm -f >/dev/null 2>&1 || true
  docker volume ls -q --filter "label=homelab.gosucheck=${TAG}" | xargs -r docker volume rm -f >/dev/null 2>&1 || true
  rm -rf "${WORK}" 2>/dev/null || true
}
trap cleanup EXIT

mkdir -p "${WORK}/bin"
printf '#!/bin/sh\necho "gosu $*" > /gosu-mark/ran\nexit 1\n' > "${WORK}/bin/gosu"
chmod 0755 "${WORK}/bin/gosu"

# The image's own data directory.
pgdata_of() { docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$1" | sed -n 's/^PGDATA=//p'; }

# One boot. Prints `ready`, `exited` or `timeout`; the marker is read after.
#   mode   init      an empty data directory: initdb runs, then the server.
#          existing  an initialised one, as on every restart of a deployed
#                    service: the entrypoint must skip initialisation.
#   data   the mount for PGDATA, as `docker run` arguments.
boot() { # image user markdir name mode data...
  local img="$1" user="$2" mark="$3" name="$4" mode="$5" state i want
  shift 5
  local as=()
  [[ "${user}" == root ]] || as=(--user "${user}")
  docker run --network none -d --name "${name}" --label homelab.logs=off --label "homelab.gosucheck=${TAG}" \
    "${as[@]}" -e POSTGRES_PASSWORD=gosucheck "$@" \
    -v "${WORK}/bin/gosu:/usr/local/bin/gosu:ro" -v "${mark}:/gosu-mark" \
    "${WRAP[@]}" "${img}" >/dev/null
  # The last "ready" line is the real server's: an init run's temporary
  # server logs one too, before "init process complete".
  if [[ "${mode}" == init ]]; then
    want='PostgreSQL init process complete'
  else
    want='Skipping initialization'
  fi
  state="timeout"
  for ((i = 0; i < READY_TIMEOUT; i++)); do
    if [[ "$(docker inspect -f '{{.State.Running}}' "${name}" 2>/dev/null)" != true ]]; then
      state="exited"
      break
    fi
    # Not `docker logs | grep -q`: grep -q exits at the first match, docker logs
    # takes SIGPIPE, and pipefail turns a found pattern into exit 141.
    if grep -q "${want}" <<<"$(docker logs "${name}" 2>&1)" \
       && docker logs "${name}" 2>&1 | tail -n 3 | grep 'ready to accept connections' >/dev/null; then
      state="ready"
      break
    fi
    sleep 1
  done
  echo "${state}"
}

# Fails or passes one 999:999 boot. The marker first: a gosu call also kills
# the container (the stand-in exits 1), and "it ran gosu" is the finding, not
# "it did not come up".
judge() { # shown what mark state name
  if [[ -e "$3/ran" ]]; then
    fail "$1: as 999:999 $2 the entrypoint ran gosu ($(cat "$3/ran")); the skip is no longer honest"
  elif [[ "$4" != ready ]]; then
    fail "$1: as 999:999 $2 the server did not come up ($4)"
    docker logs --tail 8 "$5" 2>&1 | sed 's/^/        /'
  else
    pass "$1: as 999:999 $2 it is ready, and gosu never ran"
  fi
}

# Pull, retrying only when the registry throttles. ghcr.io refuses
# pulls (throttled() has the wordings) under load from shared CI runners, and a bare pull turned
# that into a red "Validate configs" on main twice on 2026-10-21/22 — which in
# turn made converge.sh refuse to deploy a commit that was fine. The pauses are
# check_compose_health.py's PULL_RETRY_PAUSES (#602): 85 s at most, enough to
# outlast a per-minute throttle. Any other failure — a missing tag, a bad
# digest — fails at once: retrying does not fix it.
#
# The argument is named `img` on purpose: check_image_pins.py traces a docker
# command's image by variable name back to image-for.sh, and `img` is the name
# the loop below already resolves that way. `$1` would be untraceable.
pull_with_retry() {
  local img="$1" out pause
  for pause in 5 20 60 0; do
    if out="$(docker pull -q "${img}" 2>&1)"; then
      return 0
    fi
    if ! throttled "${out}" || ((pause == 0)); then
      printf '%s\n' "${out}" >&2
      return 1
    fi
    info "throttled by the registry; retrying in ${pause}s"
    sleep "${pause}"
  done
}

newmark() {
  n=$((n + 1))
  mkdir -p "${WORK}/mark-${n}"
  chmod 0777 "${WORK}/mark-${n}"
}

for img in "${images[@]}"; do
  shown="${img%%@*}"
  info "${shown}"
  pull_with_retry "${img}" || { fail "${shown}: could not pull ${img}"; continue; }

  pgdata="$(pgdata_of "${img}")"
  [[ -n "${pgdata}" ]] || { fail "${shown}: the image sets no PGDATA"; continue; }

  # 999:999, the service's own user, on both paths a deployed service takes:
  # its first start on an empty volume, and every restart after it on the
  # cluster that start made. One scratch volume carries the data between them.
  # It is chowned the way the entrypoint would as root, by the image itself
  # with gosu out of the way, so the 999:999 boots meet a usable directory.
  vol="${TAG}-${n}"
  docker volume create --label "homelab.gosucheck=${TAG}" "${vol}" >/dev/null
  docker run --network none --rm --label "homelab.gosucheck=${TAG}" --user 0 --entrypoint sh \
    -v "${vol}:${pgdata}" "${img}" -c "chown 999:999 '${pgdata}' && chmod 0700 '${pgdata}'"
  for mode in init existing; do
    newmark
    state="$(boot "${img}" 999:999 "${WORK}/mark-${n}" "${TAG}-${n}" "${mode}" -v "${vol}:${pgdata}")"
    if [[ "${mode}" == init ]]; then what="(first start)"; else what="(restart, existing cluster)"; fi
    judge "${shown}" "${what}" "${WORK}/mark-${n}" "${state}" "${TAG}-${n}"
    # Stopped cleanly, so the restart finds a cluster that shut down normally.
    docker stop -t 30 "${TAG}-${n}" >/dev/null 2>&1 || true
    docker rm -f "${TAG}-${n}" >/dev/null 2>&1 || true
    [[ "${state}" == ready ]] || break
  done
  docker volume rm -f "${vol}" >/dev/null 2>&1 || true

  # root, the control: the stand-in must be on the path and get called.
  newmark
  mark="${WORK}/mark-${n}"
  boot "${img}" root "${mark}" "${TAG}-${n}" init --tmpfs "${pgdata}:uid=999,gid=999,mode=0700" >/dev/null
  if [[ -e "${mark}/ran" ]]; then
    pass "${shown}: as root it called the stand-in gosu, so the 999:999 run was a real test"
  else
    fail "${shown}: as root the stand-in gosu was never called, so the 999:999 result proves nothing"
  fi
  docker rm -f "${TAG}-${n}" >/dev/null 2>&1 || true
done

if ((FAILED)); then
  printf '\033[0;31mFAIL\033[0m gosu-skip.txt claims something an image no longer does\n'
  exit 1
fi
printf '\033[0;32mOK\033[0m %d pinned image(s) never run gosu as 999:999, on a first start or a restart, and each control called it as root\n' "${#images[@]}"
