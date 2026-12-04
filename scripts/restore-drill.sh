#!/usr/bin/env bash
#
# The monthly restore drill (ADR-0176): put the newest volume set back into
# scratch volumes, prove what came back is that set's data, and remove it.
#
# The nightly verify-backups job proves every set decrypts and that each
# archive holds the volume its name claims. That is not a restore. The one
# rehearsal of a real restore (2026-08-29, restore-the-stack.md) found that a
# restore which put back nothing still looks healthy, because dashboards, rules
# and datasources all come from git. So this drill never boots the stack. It
# restores into volumes nothing else uses and reads them with the services' own
# images, offline, for data that predates the set's stamp.
#
# WHAT IT NEVER TOUCHES
#
# The live volumes and the running stack. It does not call restore-volumes.sh,
# whose second phase stops the stack and overwrites volumes behind a typed
# confirmation; that path is for a person. Here every volume is created fresh,
# under a project name that must start with `restore-drill`, and the script
# refuses to start if any such volume already exists, so it can only ever write
# to a volume it made in this run. A trap removes them on every exit.
#
# THE CHECKS
#
#   every volume    non-empty, and no file newer than the stamp plus an hour:
#                   data from after the set cannot have come from it
#   prometheus-data promtool, from the stack's own pinned image, lists at least
#                   one block, and the newest block ends within three days
#                   before the stamp (blocks are cut every two hours)
#   grafana-data    grafana.db is an SQLite database, not an empty file
#   alertmanager-   nflog and silences are both there
#   data
#
# Each check is written as homelab_restore_drill_check{check=...} 0 or 1 to
# restore-drill-checks.prom, and homelab_restore_drill_last_success_timestamp_
# seconds moves only when all of them pass. RestoreDrillFailed and
# RestoreDrillMissed (backup.rules.yaml) read them. The file is not
# restore-drill.prom: run-scheduled.sh writes that one for the timer (#360).
#
# Usage:
#   scripts/restore-drill.sh              drill the newest observability set
#   scripts/restore-drill.sh --set STAMP  drill a named set
#   scripts/restore-drill.sh --self-test  a drill against throwaway volumes
#
# Environment:
#   STACK                  default observability
#   RESTORE_DRILL_PROJECT  default restore-drill; must start with restore-drill
#   SOPS_AGE_KEY_FILE      default ~/.config/sops/age/keys.txt
#   TEXTFILE_DIR           default /var/lib/node_exporter/textfile_collector
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# ---------------------------------------------------------------------------
# --self-test: the real script against the #854 fixture's throwaway set
# ---------------------------------------------------------------------------
if [[ "${1:-}" == "--self-test" ]]; then
  # shellcheck source=scripts/volume-selftest-fixture.sh
  source "${REPO_ROOT}/scripts/volume-selftest-fixture.sh"
  vf_setup "${REPO_ROOT}" || exit 0
  cp "${REPO_ROOT}/scripts/restore-drill.sh" "${VF_REPO}/scripts/"
  TF="${VF}/textfile"
  mkdir -p "${TF}"
  DRILL="restore-drill-${VF_P}"
  VF_VOLUMES+=("${DRILL}_grafana-data")
  ENV=(STACK=observability COMPOSE_FILE= TEXTFILE_DIR="${TF}" SOPS_AGE_KEY_FILE="${VF_K1}")

  vf_volume "${VF_P}a" grafana
  vf_run "${ENV[@]}" COMPOSE_PROJECT_NAME="${VF_P}a" -- backup-volumes.sh --local-only
  expect "a set to drill" 0 "wrote backups/volumes/"
  GOOD="$(vf_newest_set)"

  vf_run "${ENV[@]}" RESTORE_DRILL_PROJECT="${DRILL}" -- restore-drill.sh --set "${GOOD}"
  expect "a good set passes the drill" 0 "restore drill passed"
  expect "  and grafana.db came back a database" 0 "PASS grafana-data: grafana.db is an SQLite database"
  check "  and removes what it restored" "$(vf_exists "${DRILL}_grafana-data" && echo left || echo removed)" removed
  check "  and records the pass" \
    "$(grep -c '^homelab_restore_drill_last_success_timestamp_seconds{stack="observability"} [1-9]' "${TF}/restore-drill-checks.prom")" 1
  check "  and each check" \
    "$(grep -c 'homelab_restore_drill_check{stack="observability",check="grafana-data/sqlite"} 1' "${TF}/restore-drill-checks.prom")" 1
  PASSED_AT="$(awk '/^homelab_restore_drill_last_success/ { print $2 }' "${TF}/restore-drill-checks.prom")"

  # Negative fixtures: each must fail.
  vf_run "${ENV[@]}" RESTORE_DRILL_PROJECT="${VF_P}a" -- restore-drill.sh --set "${GOOD}"
  expect "refuses a project that could be a live one" 1 "must start with restore-drill"

  docker volume create "${DRILL}_grafana-data" >/dev/null
  vf_run "${ENV[@]}" RESTORE_DRILL_PROJECT="${DRILL}" -- restore-drill.sh --set "${GOOD}"
  expect "refuses to start over a leftover drill volume" 1 "already exists"
  check "  and leaves that volume for a person to look at" \
    "$(vf_exists "${DRILL}_grafana-data" && echo left || echo removed)" left
  docker volume rm -f "${DRILL}_grafana-data" >/dev/null

  vf_docker "${VF_P}a_grafana-data" 'printf "not a database" > /data/grafana.db'
  vf_new_second
  vf_run "${ENV[@]}" COMPOSE_PROJECT_NAME="${VF_P}a" -- backup-volumes.sh --local-only
  expect "a set whose grafana.db is not a database" 0 "wrote backups/volumes/"
  BAD="$(vf_newest_set)"
  vf_run "${ENV[@]}" RESTORE_DRILL_PROJECT="${DRILL}" -- restore-drill.sh --set "${BAD}"
  expect "fails the drill on that set" 1 "FAIL grafana-data: grafana.db is an SQLite database"
  check "  and removes what it restored" "$(vf_exists "${DRILL}_grafana-data" && echo left || echo removed)" removed
  check "  and records the failed check" \
    "$(grep -c 'check="grafana-data/sqlite"} 0' "${TF}/restore-drill-checks.prom")" 1
  check "  and keeps the last pass's time" \
    "$(awk '/^homelab_restore_drill_last_success/ { print $2 }' "${TF}/restore-drill-checks.prom")" "${PASSED_AT}"

  vf_docker "${VF_P}a_grafana-data" 'touch -d "2099-01-01" /data/png/render.png'
  vf_new_second
  vf_run "${ENV[@]}" COMPOSE_PROJECT_NAME="${VF_P}a" -- backup-volumes.sh --local-only
  FUTURE="$(vf_newest_set)"
  vf_run "${ENV[@]}" RESTORE_DRILL_PROJECT="${DRILL}" -- restore-drill.sh --set "${FUTURE}"
  expect "fails a volume holding a file newer than its set" 1 "FAIL grafana-data: nothing newer than the set"

  vf_run "${ENV[@]}" SOPS_AGE_KEY_FILE="${VF_K3}" RESTORE_DRILL_PROJECT="${DRILL}" -- restore-drill.sh --set "${GOOD}"
  expect "fails a set the key in hand cannot open" 1 "did not verify"

  exit "${fail}"
fi

STACK="${STACK:-observability}"
PROJECT="${RESTORE_DRILL_PROJECT:-restore-drill}"
OUT_DIR="${REPO_ROOT}/backups/volumes"
AGE_IDENTITY="${SOPS_AGE_KEY_FILE:-${HOME}/.config/sops/age/keys.txt}"
TEXTFILE_DIR="${TEXTFILE_DIR:-/var/lib/node_exporter/textfile_collector}"
BACKUP="${REPO_ROOT}/scripts/backup-volumes.sh"
SET_ARG=""

red()   { printf '\033[0;31m%s\033[0m\n' "$*" >&2; }
green() { printf '\033[0;32m%s\033[0m\n' "$*"; }
info()  { printf '\033[0;34m--\033[0m %s\n' "$*"; }
die()   { red "$*"; exit 1; }

while (($#)); do
  case "$1" in
    --set) SET_ARG="${2:?--set needs a stamp}"; shift ;;
    *) die "unknown argument: $1 (see the header of $0)" ;;
  esac
  shift
done

# The one guard everything else rests on: a name that cannot be the live
# stack's project, so no volume this run creates or removes is a live one.
[[ ${PROJECT} =~ ^restore-drill[a-z0-9-]*$ ]] \
  || die "RESTORE_DRILL_PROJECT must start with restore-drill, got '${PROJECT}'"

for c in docker age awk sha256sum; do
  command -v "${c}" >/dev/null 2>&1 || die "missing dependency: ${c}"
done

# ---------------------------------------------------------------------------
# The set
# ---------------------------------------------------------------------------
if [[ -n ${SET_ARG} ]]; then
  STAMP="${SET_ARG}"
else
  STAMP="$(find "${OUT_DIR}" -mindepth 2 -maxdepth 2 -name MANIFEST -printf '%h\n' 2>/dev/null \
    | sort -r | head -1 | xargs -r basename)"
  [[ -n ${STAMP} ]] || die "no complete sets in ${OUT_DIR}"
fi
SET_DIR="${OUT_DIR}/${STAMP}"
[[ -f ${SET_DIR}/MANIFEST ]] || die "no complete set ${STAMP} in ${OUT_DIR}"
[[ ${STAMP} =~ ^([0-9]{4})([0-9]{2})([0-9]{2})T([0-9]{2})([0-9]{2})([0-9]{2})Z$ ]] \
  || die "${STAMP} is not a set name this drill can date"
STAMP_EPOCH="$(date -u -d "${BASH_REMATCH[1]}-${BASH_REMATCH[2]}-${BASH_REMATCH[3]} ${BASH_REMATCH[4]}:${BASH_REMATCH[5]}:${BASH_REMATCH[6]} UTC" +%s)"

ARCHIVER="$(awk -F'\t' '$1 == "archiver" { print $2; exit }' "${SET_DIR}/MANIFEST")"
[[ -n ${ARCHIVER} ]] || ARCHIVER="$("${REPO_ROOT}/scripts/image-for.sh" archiver)"

VOLUMES=()
while IFS=$'\t' read -r v _; do
  [[ -n ${v} && -f ${SET_DIR}/${v}.tar.gz.age ]] && VOLUMES+=("${v}")
done < <("${BACKUP}" --inventory)
((${#VOLUMES[@]})) || die "${STAMP} holds none of the stack's volumes"

info "drilling ${STAMP} (${#VOLUMES[@]} volumes) into ${PROJECT}_*"

# ---------------------------------------------------------------------------
# Results, written whatever happens
# ---------------------------------------------------------------------------
declare -A RESULT=()
CHECKS=()
record() { # record <check> <0|1> <description>
  CHECKS+=("$1")
  RESULT["$1"]="$2"
  if [[ $2 == 1 ]]; then
    printf '\033[0;32m  PASS %s\033[0m\n' "$3"
  else
    printf '\033[0;31m  FAIL %s\033[0m\n' "$3"
  fi
}

write_prom() {
  local ok="$1" prom tmp last=0 c
  [[ -d ${TEXTFILE_DIR} && -w ${TEXTFILE_DIR} ]] || {
    info "no writable textfile directory at ${TEXTFILE_DIR}; not recording the drill"
    return 0
  }
  prom="${TEXTFILE_DIR}/restore-drill-checks.prom"
  if ((ok)); then
    last="$(date +%s)"
  elif [[ -r ${prom} ]]; then
    last="$(awk '/^homelab_restore_drill_last_success_timestamp_seconds/ { print $2; exit }' "${prom}")"
  fi
  tmp="$(mktemp "${TEXTFILE_DIR}/.restore-drill.XXXXXX")"
  {
    printf '# HELP homelab_restore_drill_last_success_timestamp_seconds When every check of the restore drill last passed.\n'
    printf '# TYPE homelab_restore_drill_last_success_timestamp_seconds gauge\n'
    printf 'homelab_restore_drill_last_success_timestamp_seconds{stack="%s"} %s\n' "${STACK}" "${last:-0}"
    printf '# HELP homelab_restore_drill_set_stamp_seconds The stamp of the set the last drill restored.\n'
    printf '# TYPE homelab_restore_drill_set_stamp_seconds gauge\n'
    printf 'homelab_restore_drill_set_stamp_seconds{stack="%s"} %s\n' "${STACK}" "${STAMP_EPOCH}"
    printf '# HELP homelab_restore_drill_check 1 if this check passed on the last drill.\n'
    printf '# TYPE homelab_restore_drill_check gauge\n'
    for c in "${CHECKS[@]}"; do
      printf 'homelab_restore_drill_check{stack="%s",check="%s"} %s\n' "${STACK}" "${c}" "${RESULT[$c]}"
    done
  } >"${tmp}"
  chmod 0644 "${tmp}"
  mv -f "${tmp}" "${prom}"
}

CREATED=()
# shellcheck disable=SC2317,SC2329  # reached through the EXIT trap
cleanup() {
  local rc=$? v
  for v in "${CREATED[@]}"; do docker volume rm -f "${v}" >/dev/null 2>&1 || :; done
  exit "${rc}"
}
trap cleanup EXIT INT TERM

finish() {
  local ok=1 c
  for c in "${CHECKS[@]}"; do [[ ${RESULT[$c]} == 1 ]] || ok=0; done
  ((${#CHECKS[@]})) || ok=0
  write_prom "${ok}"
  if ((ok)); then
    green "restore drill passed: ${STAMP} came back into ${#VOLUMES[@]} scratch volumes, and they are now removed"
    exit 0
  fi
  red "restore drill FAILED on ${STAMP}; see docs/runbooks/restore-the-stack.md, The monthly restore drill"
  exit 1
}

in_volume() { # in_volume <volume> <sh script>, read-only, offline
  docker run --rm --network none --read-only --log-driver none --label homelab.logs=off \
    -v "$1:/data:ro" "${ARCHIVER}" sh -c "$2"
}

# ---------------------------------------------------------------------------
# Refuse a leftover, then restore
# ---------------------------------------------------------------------------
for v in "${VOLUMES[@]}"; do
  if docker volume inspect "${PROJECT}_${v}" >/dev/null 2>&1; then
    die "${PROJECT}_${v} already exists: a drill did not clean up, or something else uses the name. Look at it, then: docker volume rm ${PROJECT}_${v}"
  fi
done

# Every archive decrypts and holds its volume: the nightly job's own check.
if "${BACKUP}" --verify-only --set "${STAMP}" --local-only >/dev/null 2>&1; then
  record set/decrypts 1 "${STAMP}: every archive decrypts and holds its volume"
else
  record set/decrypts 0 "${STAMP}: the archives did not verify (make verify-backups says why)"
  finish
fi

docker image inspect "${ARCHIVER}" >/dev/null 2>&1 || docker pull -q "${ARCHIVER}" >/dev/null

# Room, before writing a byte: the archives are gzip, so the volumes will need
# several times their size. Four times, measured where the volumes live. A
# drill that fills the host's disk would be the outage it is meant to prevent.
NEED_KB=$(( $(awk -F'\t' '$1 !~ /^#/ && $4 ~ /^[0-9]+$/ { s += $4 } END { print s + 0 }' "${SET_DIR}/MANIFEST") * 4 / 1024 ))
probe="${PROJECT}_space-probe"
docker volume create --label homelab.restore-drill=1 "${probe}" >/dev/null
CREATED+=("${probe}")
# shellcheck disable=SC2016  # expanded by the container's sh and awk, not here
FREE_KB="$(in_volume "${probe}" 'df -Pk /data | awk "NR == 2 { print \$4 }"')"
if ((FREE_KB < NEED_KB)); then
  record host/space 0 "room for the restore: ${NEED_KB} KiB needed, ${FREE_KB} KiB free"
  finish
fi
record host/space 1 "room for the restore: ${NEED_KB} KiB needed, ${FREE_KB} KiB free"

for v in "${VOLUMES[@]}"; do
  vol="${PROJECT}_${v}"
  [[ ${vol} == restore-drill* ]] || die "refusing to create ${vol}"
  docker volume create --label homelab.restore-drill=1 "${vol}" >/dev/null
  CREATED+=("${vol}")
  if age --decrypt -i "${AGE_IDENTITY}" "${SET_DIR}/${v}.tar.gz.age" \
      | docker run --rm -i --network none --log-driver none --label homelab.logs=off \
          -v "${vol}:/data" "${ARCHIVER}" tar --numeric-owner -xzf - -C /data; then
    record "${v}/restored" 1 "${v}: restored into ${vol}"
  else
    record "${v}/restored" 0 "${v}: could not be restored into ${vol}"
  fi
done

# ---------------------------------------------------------------------------
# What came back
# ---------------------------------------------------------------------------
LATEST_OK=$((STAMP_EPOCH + 3600))
for v in "${VOLUMES[@]}"; do
  vol="${PROJECT}_${v}"
  [[ ${RESULT[${v}/restored]} == 1 ]] || continue
  # shellcheck disable=SC2016  # expanded by the container's sh and awk, not here
  read -r count newest < <(in_volume "${vol}" \
    'find /data -type f -printf "%T@\n" | awk "{ n++; t = int(\$1); if (t > m) m = t } END { print n + 0, m + 0 }"')
  if ((count > 0)); then
    record "${v}/nonempty" 1 "${v}: ${count} files came back"
  else
    record "${v}/nonempty" 0 "${v}: came back empty"
  fi
  if ((newest <= LATEST_OK)); then
    record "${v}/predates" 1 "${v}: nothing newer than the set"
  else
    record "${v}/predates" 0 "${v}: nothing newer than the set (newest file is $(date -u -d "@${newest}" +%FT%TZ))"
  fi

  case "${v}" in
    grafana-data)
      if [[ "$(in_volume "${vol}" 'head -c 15 /data/grafana.db 2>/dev/null')" == "SQLite format 3" ]]; then
        record grafana-data/sqlite 1 "grafana-data: grafana.db is an SQLite database"
      else
        record grafana-data/sqlite 0 "grafana-data: grafana.db is an SQLite database"
      fi
      ;;
    alertmanager-data)
      if in_volume "${vol}" 'test -f /data/nflog && test -f /data/silences'; then
        record alertmanager-data/state 1 "alertmanager-data: nflog and silences came back"
      else
        record alertmanager-data/state 0 "alertmanager-data: nflog and silences came back"
      fi
      ;;
    prometheus-data)
      image="$("${REPO_ROOT}/scripts/image-for.sh" prometheus)"
      # Read-write: promtool opens a read-only DB through a sandbox directory
      # it makes inside the data directory. This is the drill's own volume.
      newest_block="$(docker run --rm --network none --read-only --log-driver none --label homelab.logs=off \
          --entrypoint promtool -v "${vol}:/prometheus" "${image}" tsdb list /prometheus 2>/dev/null \
        | awk 'NR > 1 && $3 ~ /^[0-9]+$/ { if ($3 > m) m = $3 } END { print int(m / 1000) }')" || newest_block=0
      if ((newest_block > STAMP_EPOCH - 3 * 86400 && newest_block <= LATEST_OK)); then
        record prometheus-data/blocks 1 "prometheus-data: promtool reads the TSDB, newest block ends $(date -u -d "@${newest_block}" +%FT%TZ)"
      else
        record prometheus-data/blocks 0 "prometheus-data: promtool reads a TSDB whose newest block ends within three days before the set"
      fi
      ;;
  esac
done

finish
