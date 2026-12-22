#!/usr/bin/env bash
#
# The monthly restore drill (ADR-0176): put the newest volume set back into
# scratch volumes, prove what came back is that set's data, and remove it.
#
# The nightly verify-backups job proves every set is still the ciphertext its
# MANIFEST recorded, and the backup itself listed each archive's plaintext on
# its way into age. That is not a restore.
#
# WHO HOLDS THE KEY (ADR-0206)
#
# The sets are encrypted to the operator's key on desktop-02 and the offline
# medium's, and to no key the monitoring host holds. So this drill runs with
# the operator there, once a month, with SOPS_AGE_KEY_FILE naming a copy of
# the operator's key on a tmpfs for the length of the run:
# docs/runbooks/restore-the-stack.md, The monthly restore drill, has every
# command. There is no timer any more; RestoreDrillMissed is the reminder. A
# run whose key does not open the set stops before it writes anything, so it
# records no failure: it was not a drill. The one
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
# restore-drill.prom: run-scheduled.sh writes that one for `make restore-drill`
# (#360). There is no timer; the operator runs it (ADR-0206).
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

  # A real grafana.db: one user, created long before any set here.
  realdb="${VF}/grafana.db"
  python3 -I - "${realdb}" <<'PY'
import sqlite3, sys
con = sqlite3.connect(sys.argv[1])
con.execute("CREATE TABLE user (id INTEGER PRIMARY KEY, login TEXT, created DATETIME)")
con.execute("INSERT INTO user (login, created) VALUES ('admin', '2020-01-01 00:00:00')")
con.commit()
PY
  vf_volume "${VF_P}a" grafana
  vf_docker_in "${VF_P}a_grafana-data" 'cat > /data/grafana.db && chown 472:472 /data/grafana.db' <"${realdb}"
  vf_run "${ENV[@]}" COMPOSE_PROJECT_NAME="${VF_P}a" -- backup-volumes.sh --local-only
  expect "a set to drill" 0 "wrote backups/volumes/"
  GOOD="$(vf_newest_set)"
  PROM="${TF}/restore-drill-checks.prom"

  vf_run "${ENV[@]}" RESTORE_DRILL_PROJECT="${DRILL}" -- restore-drill.sh
  expect "the newest good set passes the drill" 0 "restore drill passed"
  expect "  and grafana.db opens and predates the set" 0 "PASS grafana-data: grafana.db passes quick_check"
  expect "  and its archives match the manifest" 0 "PASS ${GOOD}: every archive matches its manifest's sha256"
  expect "  and the scratch volumes are removed" 0 "PASS every scratch volume was removed"
  check "  and nothing is left" "$(vf_exists "${DRILL}_grafana-data" && echo left || echo removed)" removed
  check "  and records the pass" \
    "$(grep -c '^homelab_restore_drill_last_success_timestamp_seconds{stack="observability"} [1-9]' "${PROM}")" 1
  check "  and each check" \
    "$(grep -c 'homelab_restore_drill_check{stack="observability",check="grafana-data/sqlite"} 1' "${PROM}")" 1
  PASSED_AT="$(awk '/^homelab_restore_drill_last_success/ { print $2 }' "${PROM}")"

  # Negative fixtures: each must fail.
  vf_run "${ENV[@]}" RESTORE_DRILL_PROJECT="${VF_P}a" -- restore-drill.sh
  expect "refuses a project that could be a live one" 1 "must start with restore-drill"

  for leftover in grafana-data space-probe; do
    docker volume create "${DRILL}_${leftover}" >/dev/null
    VF_VOLUMES+=("${DRILL}_${leftover}")
    vf_run "${ENV[@]}" RESTORE_DRILL_PROJECT="${DRILL}" -- restore-drill.sh
    expect "refuses to start over a leftover ${leftover}" 1 "already exists"
    check "  and leaves it for a person to look at" \
      "$(vf_exists "${DRILL}_${leftover}" && echo left || echo removed)" left
    docker volume rm -f "${DRILL}_${leftover}" >/dev/null
  done

  exec 8>"${VF_REPO}/backups/volumes/.restore-drill.lock"
  flock -n 8
  vf_run "${ENV[@]}" RESTORE_DRILL_PROJECT="${DRILL}" -- restore-drill.sh
  expect "refuses while another drill holds the lock" 1 "another restore drill holds"
  exec 8>&-

  # A step that stops the script under set -u/-e after the lock: an unset
  # name in the reserve's arithmetic. It used to exit with nothing recorded.
  vf_run "${ENV[@]}" RESTORE_DRILL_RESERVE_GB=not_a_number RESTORE_DRILL_PROJECT="${DRILL}" -- restore-drill.sh
  expect "a drill that stops on an error fails" 1 "FAIL the drill ran to its end"
  check "  and records it" "$(grep -c 'check="drill/completed"} 0' "${PROM}")" 1
  check "  and keeps the last pass's time" \
    "$(awk '/^homelab_restore_drill_last_success/ { print $2 }' "${PROM}")" "${PASSED_AT}"

  vf_run "${ENV[@]}" RESTORE_DRILL_RESERVE_GB=999999 RESTORE_DRILL_PROJECT="${DRILL}" -- restore-drill.sh
  expect "refuses without room for the restore and the reserve" 1 "FAIL room for the restore"
  check "  and removes its probe" "$(vf_exists "${DRILL}_space-probe" && echo left || echo removed)" removed

  vf_docker "${VF_P}a_grafana-data" 'printf "SQLite format 3\000 but truncated" > /data/grafana.db'
  vf_new_second
  vf_run "${ENV[@]}" COMPOSE_PROJECT_NAME="${VF_P}a" -- backup-volumes.sh --local-only
  expect "a set whose grafana.db has the header and nothing else" 0 "wrote backups/volumes/"
  vf_run "${ENV[@]}" RESTORE_DRILL_PROJECT="${DRILL}" -- restore-drill.sh
  expect "fails the drill on that set" 1 "FAIL grafana-data: grafana.db passes quick_check"
  check "  and removes what it restored" "$(vf_exists "${DRILL}_grafana-data" && echo left || echo removed)" removed
  check "  and records the failed check" "$(grep -c 'check="grafana-data/sqlite"} 0' "${PROM}")" 1
  check "  and keeps the last pass's time" \
    "$(awk '/^homelab_restore_drill_last_success/ { print $2 }' "${PROM}")" "${PASSED_AT}"

  vf_run "${ENV[@]}" RESTORE_DRILL_PROJECT="${DRILL}" -- restore-drill.sh --set "${GOOD}"
  expect "an older set can still be drilled by hand" 0 "a diagnostic run, so nothing is recorded"
  check "  and its pass does not clear the newest set's failure" "$(grep -c 'check="grafana-data/sqlite"} 0' "${PROM}")" 1

  vf_docker_in "${VF_P}a_grafana-data" 'cat > /data/grafana.db' <"${realdb}"
  vf_docker "${VF_P}a_grafana-data" 'touch -d "2099-01-01" /data/png/render.png'
  vf_new_second
  vf_run "${ENV[@]}" COMPOSE_PROJECT_NAME="${VF_P}a" -- backup-volumes.sh --local-only
  vf_run "${ENV[@]}" RESTORE_DRILL_PROJECT="${DRILL}" -- restore-drill.sh
  expect "fails a volume holding a file newer than its set" 1 "FAIL grafana-data: nothing newer than the set"

  SWAPPED="$(vf_newest_set)"
  cp "${VF_REPO}/backups/volumes/${GOOD}/grafana-data.tar.gz.age" "${VF_REPO}/backups/volumes/${SWAPPED}/grafana-data.tar.gz.age"
  vf_run "${ENV[@]}" RESTORE_DRILL_PROJECT="${DRILL}" -- restore-drill.sh
  expect "fails a set whose archive was swapped for another valid one" 1 "FAIL ${SWAPPED}: every archive matches its manifest's sha256"

  vf_run "${ENV[@]}" SOPS_AGE_KEY_FILE="${VF_K3}" RESTORE_DRILL_PROJECT="${DRILL}" -- restore-drill.sh --set "${GOOD}"
  expect "stops at a set the key in hand cannot open" 1 "does not open ${GOOD}"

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

for c in docker age age-keygen awk sha256sum gzip flock python3; do
  command -v "${c}" >/dev/null 2>&1 || die "missing dependency: ${c}"
done

# ---------------------------------------------------------------------------
# The set
# ---------------------------------------------------------------------------
# A byte sort, as complete_sets() in backup-volumes.sh says why: in a glibc
# locale a `.pre-restore-<STAMP>` snapshot would sort above every stamp.
NEWEST="$(find "${OUT_DIR}" -mindepth 2 -maxdepth 2 -name MANIFEST -printf '%h\n' 2>/dev/null \
  | LC_ALL=C sort -r | head -1 | xargs -r basename)"
STAMP="${SET_ARG:-${NEWEST}}"
[[ -n ${STAMP} ]] || die "no complete sets in ${OUT_DIR}"
# Only a drill of the newest set is the monthly proof. Any other set is a
# diagnostic run: it prints its checks and records nothing, so it can never
# clear an alert the newest set raised.
PUBLISH=0
[[ ${STAMP} == "${NEWEST}" ]] && PUBLISH=1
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

# The key first, before the lock or a single check is recorded: a run that
# cannot decrypt is the operator not being here yet, not a failed drill.
SET_KEYS="$(awk -F'\t' '$1 == "recipient" { print $2; exit }' "${SET_DIR}/MANIFEST")"
opened=0
if [[ -r ${AGE_IDENTITY} ]]; then
  while IFS= read -r r; do
    [[ -n ${r} && ",${SET_KEYS}," == *",${r},"* ]] && opened=1
  done < <(age-keygen -y "${AGE_IDENTITY}" 2>/dev/null || true)
fi
((opened)) || die "the key at ${AGE_IDENTITY} does not open ${STAMP}, which is encrypted to ${SET_KEYS:-no recorded key}.
The drill decrypts with the operator's key: docs/runbooks/restore-the-stack.md, The monthly restore drill."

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
  if ((!PUBLISH)); then
    info "${STAMP} is not the newest set (${NEWEST}): a diagnostic run, so nothing is recorded"
    return 0
  fi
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
# remove_created: remove every volume this run made. 0 if all are gone.
remove_created() {
  local v left=0
  for v in "${CREATED[@]}"; do
    docker volume rm -f "${v}" >/dev/null 2>&1 || :
    if docker volume inspect "${v}" >/dev/null 2>&1; then
      red "could not remove ${v}"
      left=1
    fi
  done
  CREATED=()
  return "${left}"
}
# STARTED once the lock is held, FINISHED once finish() has the result in hand.
# Between the two, a step that fails under set -e (a docker pull, an
# age | gzip | wc, a volume create, a read from in_volume) or a die() would
# otherwise exit with nothing recorded: the previous drill's checks stayed in
# the .prom and no FAIL line said this one had stopped. The EXIT trap records
# that as a failed check of its own and writes the .prom, as finish() would.
STARTED=0
FINISHED=0
STOPPED_AT=""
# The command set -e stopped on, for the failed check's line. Not inherited
# by functions or subshells (no set -E), so it names the step in the script.
trap 'STOPPED_AT="line ${LINENO}: ${BASH_COMMAND}"' ERR
# shellcheck disable=SC2317,SC2329  # reached through the EXIT trap
cleanup() {
  local rc=$?
  if ((STARTED && !FINISHED)); then
    FINISHED=1
    ((rc)) || rc=1
    if ((${#CREATED[@]})); then
      if remove_created; then
        record host/cleanup 1 "every scratch volume was removed"
      else
        record host/cleanup 0 "every scratch volume was removed"
      fi
    fi
    record drill/completed 0 "the drill ran to its end${STOPPED_AT:+ (it stopped at ${STOPPED_AT})}"
    write_prom 0 || :
    red "restore drill FAILED on ${STAMP}: it stopped before its end; see docs/runbooks/restore-the-stack.md, The monthly restore drill"
  fi
  remove_created || :
  exit "${rc}"
}
trap cleanup EXIT INT TERM

# Removal is a check like any other, made before the result is recorded: a
# pass that left a set's worth of data on the host's disk is not a pass.
finish() {
  local ok=1 c
  FINISHED=1
  if ((${#CREATED[@]})); then
    if remove_created; then
      record host/cleanup 1 "every scratch volume was removed"
    else
      record host/cleanup 0 "every scratch volume was removed"
    fi
  fi
  for c in "${CHECKS[@]}"; do [[ ${RESULT[$c]} == 1 ]] || ok=0; done
  ((${#CHECKS[@]})) || ok=0
  write_prom "${ok}"
  if ((ok)); then
    green "restore drill passed: ${STAMP} came back into ${#VOLUMES[@]} scratch volumes, and they are removed"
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
# One drill at a time, through make or by hand: two would share volume names, and
# `docker volume create` hands an existing volume back rather than failing.
LOCK="${OUT_DIR}/.restore-drill.lock"
exec 9>"${LOCK}"
flock -n 9 || die "another restore drill holds ${LOCK}; wait for it to finish"
STARTED=1

for v in "${VOLUMES[@]}" space-probe; do
  if docker volume inspect "${PROJECT}_${v}" >/dev/null 2>&1; then
    die "${PROJECT}_${v} already exists: a drill did not clean up, or something else uses the name. Look at it, then: docker volume rm ${PROJECT}_${v}"
  fi
done

# Every archive is the one its manifest names, as restore-volumes.sh demands
# before a real restore: an archive swapped for another valid one would
# otherwise decrypt and pass.
hashes_ok=1
for v in "${VOLUMES[@]}"; do
  want="$(awk -F'\t' -v v="${v}" '$1 == v { print $5; exit }' "${SET_DIR}/MANIFEST")"
  got="$(sha256sum "${SET_DIR}/${v}.tar.gz.age" | awk '{ print $1 }')"
  [[ -n ${want} && ${got} == "${want}" ]] || { red "${v}: sha256 does not match the manifest"; hashes_ok=0; }
done
if ((hashes_ok)); then
  record set/manifest 1 "${STAMP}: every archive matches its manifest's sha256"
else
  record set/manifest 0 "${STAMP}: every archive matches its manifest's sha256"
  finish
fi

# Every archive decrypts and holds its volume: the nightly job's check, with
# the decryption the nightly job can no longer do (ADR-0206).
if "${BACKUP}" --verify-only --decrypt --set "${STAMP}" --local-only >/dev/null 2>&1; then
  record set/decrypts 1 "${STAMP}: every archive decrypts and holds its volume"
else
  record set/decrypts 0 "${STAMP}: the archives did not verify (make verify-backups says why)"
  finish
fi

docker image inspect "${ARCHIVER}" >/dev/null 2>&1 || docker pull -q "${ARCHIVER}" >/dev/null

# Room, before writing a byte. The archives are gzip, so their size says
# little about what they expand to: each is decrypted and decompressed once to
# count its bytes, and the restore must still leave RESERVE_GB free for the
# live stack, whose volumes share this filesystem.
RESERVE_KB=$(( ${RESTORE_DRILL_RESERVE_GB:-10} * 1024 * 1024 ))
NEED_KB=0
for v in "${VOLUMES[@]}"; do
  bytes="$(age --decrypt -i "${AGE_IDENTITY}" "${SET_DIR}/${v}.tar.gz.age" | gzip -dc | wc -c)"
  NEED_KB=$(( NEED_KB + bytes / 1024 + 1 ))
done
probe="${PROJECT}_space-probe"
docker volume create --label homelab.restore-drill=1 "${probe}" >/dev/null
CREATED+=("${probe}")
# shellcheck disable=SC2016  # expanded by the container's sh and awk, not here
FREE_KB="$(in_volume "${probe}" 'df -Pk /data | awk "NR == 2 { print \$4 }"')"
if ((FREE_KB < NEED_KB + RESERVE_KB)); then
  record host/space 0 "room for the restore: ${NEED_KB} KiB to restore plus ${RESERVE_KB} KiB kept free, ${FREE_KB} KiB free"
  finish
fi
record host/space 1 "room for the restore: ${NEED_KB} KiB to restore plus ${RESERVE_KB} KiB kept free, ${FREE_KB} KiB free"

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
      # Copied out and opened read-only by the host's own sqlite3 module: the
      # pinned images carry no sqlite3. quick_check reads every page, and the
      # oldest user's `created` before the stamp is the runbook's proof that
      # this is the old database, not one a fresh start provisioned.
      db="$(mktemp)"
      in_volume "${vol}" 'cat /data/grafana.db' >"${db}" 2>/dev/null || :
      if why="$(python3 -I - "${db}" "${STAMP_EPOCH}" <<'PY' 2>&1
import datetime, sqlite3, sys
con = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True)
if con.execute("PRAGMA quick_check").fetchone()[0] != "ok":
    sys.exit("quick_check failed")
row = con.execute("SELECT min(created) FROM user").fetchone()
if not row or not row[0]:
    sys.exit("no users")
created = datetime.datetime.fromisoformat(str(row[0])[:19]).replace(tzinfo=datetime.timezone.utc)
if created.timestamp() >= int(sys.argv[2]):
    sys.exit(f"oldest user created {created:%F %T}, not before the set")
PY
      )"; then
        record grafana-data/sqlite 1 "grafana-data: grafana.db passes quick_check and its oldest user predates the set"
      else
        why="${why##*$'\n'}"
        record grafana-data/sqlite 0 "grafana-data: grafana.db passes quick_check and its oldest user predates the set (${why})"
      fi
      rm -f "${db}"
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
