#!/usr/bin/env bash
#
# The forced command for the backup keys on oracle (ADR-0204).
#
# Installed on oracle as /usr/local/bin/homelab-backup-gate by
# scripts/install-backup-gate.sh, and named in ~atropos/.ssh/authorized_keys in
# front of each key that pushes backups:
#
#   restrict,from="10.0.99.20",command="/usr/local/bin/homelab-backup-gate prometheus" ssh-ed25519 ...
#   restrict,from="10.0.99.40",command="/usr/local/bin/homelab-backup-gate trinity" ssh-ed25519 ...
#
# sshd runs it in place of whatever the client asked for, with the request in
# SSH_ORIGINAL_COMMAND. The request is a VERB and its arguments, never a shell
# command: no word of it reaches a shell or eval. The first argument, from
# authorized_keys and not from the client, is the PROFILE, which says which
# areas under ~atropos/backups/ that key may touch.
#
# Clients send `homelab-backup-gate VERB ARGS`. On a pinned key sshd runs the
# gate whatever was sent, and the leading name is dropped. On a key not yet
# pinned the login shell runs the same command, so the clients work the same
# either way, and installing the gate and pinning the keys need not happen in
# the same minute as the deploy that changes the clients.
#
#   verb                 what runs                                      who sends it
#   true                 nothing, exit 0                                every reachability probe
#   version              this file's sha256                             install-backup-gate.sh --check
#   list DIR [S]         ls -1 DIR (or set S), nothing if it is missing every copy, --list, a restore
#   manifests DIR S...   S/MANIFEST for each set S that has one         backup-volumes.sh
#   sha256 DIR REL...    sha256sum of each REL, at nice 19              backup-volumes.sh --verify
#   get DIR REL          cat REL                                        the byte-for-byte checks, a restore
#   mkdir DIR [S]        mkdir -p DIR (and DIR/S), mode 700             every copy
#   df DIR               mkdir -p DIR, then df -Pk DIR                  backup-library.sh
#   put DIR REL          stdin to REL, refused if REL exists            every copy
#   wiki-ready           pg_isready in wiki-db                          backup-wiki.sh (prometheus only)
#   wiki-counts          the page and user counts from wiki-db          backup-wiki.sh (prometheus only)
#   wiki-dump            pg_dump -Ft from wiki-db                       backup-wiki.sh (prometheus only)
#
# NOTHING DELETES. There is no verb that removes or overwrites a finished file,
# and a set with a MANIFEST is sealed: put refuses any name in it. A key that
# can push a backup can no longer destroy one. Retention is oracle's own
# timer, `--retention` below, which ages sets by the time oracle wrote them, so
# a flood of new sets cannot push a good one out early.
#
# Every request is logged to the journal as homelab-backup-gate, which Alloy
# ships to Loki. A refusal exits 126, and BackupGateRefusedRequest alerts on it.
#
# Usage: homelab-backup-gate [--root DIR] PROFILE (from authorized_keys)
#        homelab-backup-gate VERB ARGS...         (an unpinned key's shell)
#        homelab-backup-gate --retention [--dry-run]   (oracle's timer, as root)
#        homelab-backup-gate --self-test
set -uo pipefail
set -f
umask 077
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH

# Set only by --self-test. Nothing a client sends can reach these: sshd passes
# no environment to a forced command, and neither is read from it.
BACKUP_ROOT=/home/atropos/backups
WIKI_DB_CONTAINER=wiki-db
NOW_OVERRIDE=""

# The areas, what they hold, and how long oracle keeps them. `files` areas hold
# one file per export; `sets` areas hold a directory per stamp, complete when
# it has a MANIFEST. DAYS and KEEP are the clients' own retention (FW_KEEP,
# KEEP, NAS_KEEP, LIB_KEEP), turned from a count into an age: a set is deleted
# when it is older than DAYS AND at least KEEP complete ones are newer.
#
#   area                   kind   days keep
AREAS=(
  "firewall              files  30   30"
  "switch                files  30   30"
  "nas                   sets   7    7"
  "volumes/observability sets   7    7"
  "volumes/sensitive     sets   7    7"
  "immich-library        sets   14   2"
)

# Which areas each key may touch, and whether it may read the wiki.
profile_areas() {
  case $1 in
    prometheus) printf '%s\n' firewall switch nas volumes/observability ;;
    trinity)    printf '%s\n' volumes/sensitive immich-library ;;
    unpinned)   area_names ;;
    *)          return 1 ;;
  esac
}
profile_wiki() { [[ $1 == prometheus || $1 == unpinned ]]; }

area_names() { local r; for r in "${AREAS[@]}"; do read -r r _ <<<"${r}"; printf '%s\n' "${r}"; done; }

COUNT_SQL='set search_path to wiki; select (select count(*) from pages), (select count(*) from users)'

PROFILE=""
gate_log() {
  local from="${SSH_CLIENT:-local}"
  logger -p "auth.$1" -t homelab-backup-gate "homelab-backup-gate: ${PROFILE} from ${from%% *}: ${*:2}" 2>/dev/null || :
}
gate_refuse() {
  gate_log notice "refused: $1"
  printf 'homelab-backup-gate: refused: %s\n' "$1" >&2
  exit 126
}

now() { if [[ -n ${NOW_OVERRIDE} ]]; then printf '%s' "${NOW_OVERRIDE}"; else date -u +%s; fi; }

is_stamp() { [[ $1 =~ ^[0-9]{8}T[0-9]{6}Z$ ]]; }
is_name()  { [[ $1 =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$ && $1 != *..* ]]; }
# A path inside an area: NAME, or STAMP/NAME.
is_rel() {
  local s="${1%%/*}" n="${1#*/}"
  if [[ $1 == */* ]]; then is_stamp "${s}" && is_name "${n}" && [[ ${n} != */* ]]; else is_name "$1"; fi
}

# A stamp more than a day ahead of oracle's clock is refused, so no set can be
# written to sort ahead of every real one.
stamp_in_reach() {
  local t
  t="$(date -u -d "${1:0:4}-${1:4:2}-${1:6:2} ${1:9:2}:${1:11:2}:${1:13:2}" +%s 2>/dev/null)" || return 1
  ((t <= $(now) + 86400))
}

# DIR as the clients send it, `backups/AREA`, resolved to a path, or a refusal.
AREA_DIR=""
area_dir() {
  local want="${1#backups/}" a
  [[ $1 == backups/* ]] || gate_refuse "not an area: $1"
  while IFS= read -r a; do
    if [[ ${a} == "${want}" ]]; then AREA_DIR="${BACKUP_ROOT}/${a}"; return 0; fi
  done < <(profile_areas "${PROFILE}")
  gate_refuse "area ${want} is not this key's"
}

gate_main() {
  local cmd="${SSH_ORIGINAL_COMMAND-}"
  local -a w
  if [[ -z ${SSH_ORIGINAL_COMMAND+x} ]]; then
    # Not a forced command: an unpinned key's login shell ran the gate with the
    # verb as arguments. That key has a shell anyway, so nothing is narrowed;
    # the verbs only keep the clients working until the pin goes in.
    PROFILE=unpinned
    w=("$@")
  else
    # --root comes from authorized_keys, like the profile, never from the
    # client. The self-tests of the clients use it to point a pinned gate at a
    # throwaway tree.
    if [[ ${1:-} == --root ]]; then BACKUP_ROOT="${2:?--root needs a directory}"; shift 2; fi
    PROFILE="${1:-}"
    profile_areas "${PROFILE}" >/dev/null || gate_refuse "no such profile: ${PROFILE}"
    case ${cmd} in *[!A-Za-z0-9\ ._/-]*) gate_refuse "a character the verbs never use" ;; esac
    read -r -a w <<<"${cmd}"
    [[ ${w[0]:-} == homelab-backup-gate ]] && w=("${w[@]:1}")
  fi
  ((${#w[@]})) || gate_refuse "an empty request"
  local verb="${w[0]}"
  set -- "${w[@]:1}"
  gate_log info "${verb}${*:+ $*}"

  local s r
  case ${verb} in
    true) (($# == 0)) || gate_refuse "true takes nothing"; exit 0 ;;
    version)
      (($# == 0)) || gate_refuse "version takes nothing"
      sha256sum "${BASH_SOURCE[0]}" | cut -d' ' -f1; exit 0 ;;
    list)
      (($# == 1 || $# == 2)) || gate_refuse "list takes DIR [STAMP]"
      area_dir "$1"
      if (($# == 2)); then
        is_stamp "$2" || gate_refuse "not a stamp: $2"
        AREA_DIR="${AREA_DIR}/$2"
      fi
      [[ -d ${AREA_DIR} ]] && ls -1 -- "${AREA_DIR}"
      exit 0 ;;
    manifests)
      (($# >= 2)) || gate_refuse "manifests takes DIR STAMP..."
      area_dir "$1"; shift
      for s in "$@"; do is_stamp "${s}" || gate_refuse "not a stamp: ${s}"; done
      for s in "$@"; do [[ -f ${AREA_DIR}/${s}/MANIFEST ]] && printf '%s/MANIFEST\n' "${s}"; done
      exit 0 ;;
    sha256)
      (($# >= 2)) || gate_refuse "sha256 takes DIR REL..."
      area_dir "$1"; shift
      for r in "$@"; do is_rel "${r}" || gate_refuse "not a backup name: ${r}"; done
      cd -- "${AREA_DIR}" 2>/dev/null || exit 1
      exec nice -n 19 sha256sum -- "$@" 2>/dev/null ;;
    get)
      (($# == 2)) || gate_refuse "get takes DIR REL"
      area_dir "$1"; is_rel "$2" || gate_refuse "not a backup name: $2"
      exec cat -- "${AREA_DIR}/$2" ;;
    mkdir)
      (($# == 1 || $# == 2)) || gate_refuse "mkdir takes DIR [STAMP]"
      area_dir "$1"
      if (($# == 2)); then
        is_stamp "$2" || gate_refuse "not a stamp: $2"
        stamp_in_reach "$2" || gate_refuse "a stamp from the future: $2"
      fi
      mkdir -p -- "${AREA_DIR}" && chmod 700 -- "${AREA_DIR}" || exit 1
      if (($# == 2)); then mkdir -p -- "${AREA_DIR}/$2" && chmod 700 -- "${AREA_DIR}/$2" || exit 1; fi
      exit 0 ;;
    df)
      (($# == 1)) || gate_refuse "df takes DIR"
      area_dir "$1"
      mkdir -p -- "${AREA_DIR}" && exec df -Pk -- "${AREA_DIR}" ;;
    put)
      (($# == 2)) || gate_refuse "put takes DIR REL"
      area_dir "$1"; is_rel "$2" || gate_refuse "not a backup name: $2"
      [[ $2 == *.part ]] && gate_refuse "put names the finished file, not a .part"
      local target="${AREA_DIR}/$2" set_dir
      if [[ $2 == */* ]]; then
        set_dir="${AREA_DIR}/${2%%/*}"
        stamp_in_reach "${2%%/*}" || gate_refuse "a stamp from the future: ${2%%/*}"
        [[ -d ${set_dir} ]] || gate_refuse "no set ${2%%/*}: mkdir it first"
        [[ -e ${set_dir}/MANIFEST ]] && gate_refuse "set ${2%%/*} is sealed"
      else
        [[ -d ${AREA_DIR} ]] || gate_refuse "no ${1}: mkdir it first"
      fi
      # A set is open until its MANIFEST lands, and a copy that died part way
      # resends its archives into it, so inside an open set an archive may be
      # replaced. Nothing else may: not a finished export, not a MANIFEST, and
      # nothing in a sealed set (above).
      if [[ $2 != */* || ${2##*/} == MANIFEST ]]; then
        [[ -e ${target} ]] && gate_refuse "$2 exists, and nothing is overwritten"
      fi
      # Into a .part, then renamed. A finished name is made with a hard link,
      # because link(2) fails if the name exists, so two pushes racing cannot
      # replace one another. A copy that dies leaves only the .part, which
      # retention clears.
      cat > "${target}.part" || exit 1
      if [[ $2 == */* && ${2##*/} != MANIFEST ]]; then
        mv -f -- "${target}.part" "${target}" || exit 1
      else
        ln -- "${target}.part" "${target}" 2>/dev/null || { rm -f -- "${target}.part"; gate_refuse "$2 exists, and nothing is overwritten"; }
        rm -f -- "${target}.part"
      fi
      exit 0 ;;
    wiki-ready|wiki-counts|wiki-dump)
      (($# == 0)) || gate_refuse "${verb} takes nothing"
      profile_wiki "${PROFILE}" || gate_refuse "${verb} is not this key's"
      case ${verb} in
        wiki-ready)  exec docker exec "${WIKI_DB_CONTAINER}" pg_isready -q -U wiki -d wiki ;;
        wiki-counts) exec docker exec "${WIKI_DB_CONTAINER}" psql -U wiki -d wiki -Atqc "${COUNT_SQL}" ;;
        wiki-dump)   exec docker exec "${WIKI_DB_CONTAINER}" pg_dump -U wiki -d wiki -Ft ;;
      esac ;;
    *) gate_refuse "no such verb: ${verb}" ;;
  esac
}

# ---------------------------------------------------------------------------
# Retention, oracle's own (ADR-0204)
#
# Ages come from the files' mtimes, which oracle set when it wrote them: the
# gate gives a client no way to set one. A complete set's age is its
# MANIFEST's, an export's is its own, unless the stamp in its name is older:
# then the stamp's. A complete entry goes when it is older than the area's
# DAYS and at least KEEP complete entries are newer, so:
#
#   - a flood of new sets deletes nothing young: age, not rank, decides;
#   - if the pushes stop, the newest KEEP are never deleted, however old;
#   - a set copied late (a --copy-only repair, a retried copy) ranks by when
#     it was taken, not by when it arrived. Ranked by arrival alone, an old
#     set copied a week late outlived the newer set behind it, and oracle
#     deleted a set prometheus still held: volumes/observability/
#     20261029T213621Z, written 2026-11-08, cost 20261101T033009Z on
#     2026-12-13, and verify-backups failed from then on. The stamp can only
#     make an entry older, never younger, so a client still cannot buy a
#     set more time with a name;
#   - an incomplete set or a .part goes after two days. A copy retries within
#     a day, reusing the same names, so one that old will never finish.
#
# Names the clients never write are counted and left alone.
# ---------------------------------------------------------------------------
# The earlier of an entry's mtime and the stamp in its name (a set's name,
# or an export's config-<STAMP>.sops.yaml). A name without a readable stamp
# keeps its mtime.
taken_at() {
  local name=$1 mt=$2 st s
  if [[ ${name} =~ ([0-9]{4})([0-9]{2})([0-9]{2})T([0-9]{2})([0-9]{2})([0-9]{2})Z ]]; then
    s="${BASH_REMATCH[1]}-${BASH_REMATCH[2]}-${BASH_REMATCH[3]} ${BASH_REMATCH[4]}:${BASH_REMATCH[5]}:${BASH_REMATCH[6]}"
    if st="$(date -u -d "${s}" +%s 2>/dev/null)" && ((st < mt)); then
      printf '%s' "${st}"
      return
    fi
  fi
  printf '%s' "${mt}"
}

retention() {
  local dry=0 row area kind days keep d n now_s age i deleted=0 failed=0
  [[ ${1:-} == --dry-run ]] && dry=1
  now_s="$(now)"
  for row in "${AREAS[@]}"; do
    read -r area kind days keep <<<"${row}"
    d="${BACKUP_ROOT}/${area}"
    [[ -d ${d} ]] || continue
    local -a complete=() stale=() strays=()
    local name mt
    while IFS= read -r name; do
      [[ -n ${name} ]] || continue
      if [[ ${kind} == sets ]]; then
        if is_stamp "${name}" && [[ -d ${d}/${name} ]]; then
          if [[ -f ${d}/${name}/MANIFEST ]]; then
            mt="$(stat -c %Y -- "${d}/${name}/MANIFEST")"
            complete+=("$(taken_at "${name}" "${mt}") ${name}")
          else
            mt="$(stat -c %Y -- "${d}/${name}")"
            ((now_s - mt > 2 * 86400)) && stale+=("${name}")
          fi
        else
          strays+=("${name}")
        fi
      else
        if [[ ${name} =~ ^config-[A-Za-z0-9._-]+\.sops\.yaml$ ]]; then
          complete+=("$(taken_at "${name}" "$(stat -c %Y -- "${d}/${name}")") ${name}")
        elif [[ ${name} =~ ^config-[A-Za-z0-9._-]+\.sops\.yaml\.part$ ]]; then
          mt="$(stat -c %Y -- "${d}/${name}")"
          ((now_s - mt > 2 * 86400)) && stale+=("${name}")
        else
          strays+=("${name}")
        fi
      fi
    done < <(ls -1 -- "${d}")
    # Newest first by the time oracle wrote them.
    ((${#complete[@]})) && mapfile -t complete < <(printf '%s\n' "${complete[@]}" | sort -rn)
    local -a victims=()
    i=0
    for n in "${complete[@]}"; do
      [[ -n ${n} ]] || continue
      read -r mt name <<<"${n}"
      i=$((i + 1))
      age=$(((now_s - mt) / 86400))
      ((i > keep && age >= days)) && victims+=("${name}")
    done
    victims+=("${stale[@]}")
    printf '%s: %d complete, keeping %d days and at least %d; %d to delete, %d name(s) not ours left alone\n' \
      "${area}" "${#complete[@]}" \
      "${days}" "${keep}" "${#victims[@]}" "${#strays[@]}"
    for name in "${victims[@]}"; do
      if ((dry)); then printf '  would delete %s/%s\n' "${area}" "${name}"; continue; fi
      if rm -rf -- "${d:?}/${name:?}"; then
        printf '  deleted %s/%s\n' "${area}" "${name}"; deleted=$((deleted + 1))
      else
        printf '  FAILED to delete %s/%s\n' "${area}" "${name}" >&2; failed=1
      fi
    done
  done
  ((dry)) || printf 'retention: %d deleted\n' "${deleted}"
  return "${failed}"
}

# ---------------------------------------------------------------------------
# Self-test: the verbs against a throwaway root, as each profile.
# ---------------------------------------------------------------------------
self_test() {
  local T fails=0 out rc
  T="$(mktemp -d)"
  # shellcheck disable=SC2064  # expanded now, while T is in scope
  trap "rm -rf '${T}'" EXIT
  BACKUP_ROOT="${T}/backups"
  NOW_OVERRIDE="$(date -u -d '2026-12-10 12:00:00' +%s)"
  logger() { :; }
  pass() { printf '  PASS %s\n' "$1"; }
  fail() { printf '  FAIL %s\n' "$1"; fails=$((fails + 1)); }
  # gate PROFILE REQUEST [stdin-file]: run the gate as a pinned key would.
  gate() {
    local in="${3:-/dev/null}"
    out="$( (SSH_ORIGINAL_COMMAND="$2" SSH_CLIENT="10.0.99.20 1 22"; export SSH_ORIGINAL_COMMAND SSH_CLIENT; gate_main "$1") < "${in}" 2>&1)"
    rc=$?
  }
  expect() {  # name want-rc [want-substring]
    if [[ ${rc} -eq $2 && ( -z ${3:-} || ${out} == *"$3"* ) ]]; then pass "$1"; else fail "$1 (rc ${rc}: ${out})"; fi
  }

  printf 'secret-free bytes\n' > "${T}/blob"

  gate prometheus "homelab-backup-gate true";                    expect "true answers" 0
  gate prometheus "true";                                        expect "bare true answers, as install-jobs-key.sh --check sends it" 0
  gate prometheus "homelab-backup-gate list backups/firewall";   expect "list of a missing area is empty, not an error" 0
  gate prometheus "homelab-backup-gate mkdir backups/firewall";  expect "mkdir makes the area" 0
  if [[ $(stat -c %a "${BACKUP_ROOT}/firewall") == 700 ]]; then pass "the area is mode 700"; else fail "the area is mode 700"; fi
  gate prometheus "homelab-backup-gate put backups/firewall config-20261210T040000Z.sops.yaml" "${T}/blob"
  expect "put writes a new export" 0
  if cmp -s "${T}/blob" "${BACKUP_ROOT}/firewall/config-20261210T040000Z.sops.yaml"; then pass "the export holds what was sent"; else fail "the export holds what was sent"; fi
  if [[ ! -e ${BACKUP_ROOT}/firewall/config-20261210T040000Z.sops.yaml.part ]]; then pass "no .part is left behind"; else fail "no .part is left behind"; fi
  gate prometheus "homelab-backup-gate put backups/firewall config-20261210T040000Z.sops.yaml" "${T}/blob"
  expect "put refuses to overwrite a finished export" 126 "nothing is overwritten"
  gate prometheus "homelab-backup-gate get backups/firewall config-20261210T040000Z.sops.yaml"
  expect "get returns it" 0 "secret-free bytes"
  gate prometheus "homelab-backup-gate list backups/firewall";   expect "list names it" 0 "config-20261210T040000Z.sops.yaml"

  gate prometheus "homelab-backup-gate mkdir backups/volumes/observability 20261210T043000Z"
  expect "mkdir makes a set" 0
  gate prometheus "homelab-backup-gate put backups/volumes/observability 20261210T043000Z/grafana.tar.gz.age" "${T}/blob"
  expect "put writes an archive into an open set" 0
  gate prometheus "homelab-backup-gate put backups/volumes/observability 20261210T043000Z/grafana.tar.gz.age" "${T}/blob"
  expect "a copy that died may resend an archive into its open set" 0
  gate prometheus "homelab-backup-gate manifests backups/volumes/observability 20261210T043000Z"
  if [[ ${rc} -eq 0 && -z ${out} ]]; then pass "an open set has no MANIFEST"; else fail "an open set has no MANIFEST (${out})"; fi
  gate prometheus "homelab-backup-gate put backups/volumes/observability 20261210T043000Z/MANIFEST" "${T}/blob"
  expect "put writes the MANIFEST" 0
  gate prometheus "homelab-backup-gate manifests backups/volumes/observability 20261210T043000Z 20261209T043000Z"
  expect "manifests names the complete set" 0 "20261210T043000Z/MANIFEST"
  gate prometheus "homelab-backup-gate put backups/volumes/observability 20261210T043000Z/extra.tar.gz.age" "${T}/blob"
  expect "a set with a MANIFEST is sealed" 126 "sealed"
  gate prometheus "homelab-backup-gate put backups/volumes/observability 20261210T043000Z/grafana.tar.gz.age" "${T}/blob"
  expect "an archive in a sealed set cannot be replaced" 126 "sealed"
  gate prometheus "homelab-backup-gate list backups/volumes/observability 20261210T043000Z"
  expect "list names a set's files, for a restore" 0 "grafana.tar.gz.age"
  gate prometheus "homelab-backup-gate sha256 backups/volumes/observability 20261210T043000Z/grafana.tar.gz.age"
  expect "sha256 hashes an archive" 0 "$(sha256sum < "${T}/blob" | cut -d' ' -f1)"
  gate prometheus "homelab-backup-gate df backups/nas";          expect "df answers with a size" 0 "Available"

  gate prometheus "homelab-backup-gate mkdir backups/volumes/observability 20271210T043000Z"
  expect "a stamp a year ahead is refused" 126 "future"
  gate prometheus "homelab-backup-gate put backups/firewall ../../.ssh/authorized_keys" "${T}/blob"
  expect "a path out of the area is refused" 126
  gate prometheus "homelab-backup-gate put backups/firewall config-x.sops.yaml.part" "${T}/blob"
  expect "a .part name is refused" 126 ".part"
  gate prometheus "homelab-backup-gate list backups/volumes/sensitive"
  expect "prometheus cannot reach trinity's area" 126 "not this key's"
  gate trinity "homelab-backup-gate list backups/firewall"
  expect "trinity cannot reach prometheus's area" 126 "not this key's"
  gate trinity "homelab-backup-gate wiki-dump"
  expect "trinity cannot read the wiki" 126 "not this key's"
  gate prometheus "rm -rf backups"
  expect "a shell command is refused" 126 "no such verb"
  gate prometheus "homelab-backup-gate list backups/firewall; rm -rf ~"
  expect "a shell metacharacter is refused" 126 "character"
  gate prometheus "homelab-backup-gate list \$HOME"
  expect "an expansion is refused" 126 "character"
  gate nobody "homelab-backup-gate true"
  expect "an unknown profile is refused" 126 "profile"
  gate prometheus ""
  expect "an empty request is refused" 126 "empty"
  gate prometheus "homelab-backup-gate version"
  expect "version is this file's hash" 0 "$(sha256sum "${BASH_SOURCE[0]}" | cut -d' ' -f1)"

  out="$( (unset SSH_ORIGINAL_COMMAND; gate_main list backups/volumes/sensitive) 2>&1)"; rc=$?
  expect "an unpinned key's shell reaches every area" 0

  # Retention. touch -d sets the mtimes oracle would have written.
  local a="${BACKUP_ROOT}/volumes/sensitive" i s
  mkdir -p "${a}"
  for i in 01 02 03 04 05 06 07 08 09 10; do
    s="202611${i}T043000Z"; mkdir -p "${a}/${s}"; : > "${a}/${s}/MANIFEST"
    touch -d "2026-11-${i} 04:30" "${a}/${s}/MANIFEST" "${a}/${s}"
  done
  mkdir -p "${a}/20261101T050000Z"; touch -d "2026-11-01 05:00" "${a}/20261101T050000Z"
  mkdir -p "${a}/20261210T040000Z"; touch -d "2026-12-10 04:00" "${a}/20261210T040000Z"
  mkdir -p "${a}/lost+found"
  out="$(retention 2>&1)"; rc=$?
  expect "retention runs" 0 "volumes/sensitive: 10 complete"
  if [[ -d ${a}/20261110T043000Z && -d ${a}/20261104T043000Z ]]; then pass "the newest seven are kept, however old"; else fail "the newest seven are kept, however old"; fi
  if [[ ! -e ${a}/20261103T043000Z && ! -e ${a}/20261101T043000Z ]]; then pass "older ones past keep and days go"; else fail "older ones past keep and days go"; fi
  if [[ ! -e ${a}/20261101T050000Z ]]; then pass "an incomplete set two days old goes"; else fail "an incomplete set two days old goes"; fi
  if [[ -d ${a}/20261210T040000Z ]]; then pass "an incomplete set from today stays: a copy may still finish it"; else fail "an incomplete set from today stays"; fi
  if [[ -d ${a}/lost+found ]]; then pass "a name the clients never write is left alone"; else fail "a name the clients never write is left alone"; fi

  # A flood: twenty fresh sets do not shorten the life of one written yesterday.
  a="${BACKUP_ROOT}/nas"; mkdir -p "${a}"
  s=20261209T043000Z; mkdir -p "${a}/${s}"; : > "${a}/${s}/MANIFEST"; touch -d "2026-12-09 04:30" "${a}/${s}/MANIFEST"
  for i in $(seq -w 10 29); do
    mkdir -p "${a}/20261210T0400${i}Z"; : > "${a}/20261210T0400${i}Z/MANIFEST"; touch -d "2026-12-10 11:00" "${a}/20261210T0400${i}Z/MANIFEST"
  done
  out="$(retention 2>&1)"; rc=$?
  if [[ ${rc} -eq 0 && -d ${a}/${s} ]]; then pass "a flood of new sets deletes nothing young"; else fail "a flood of new sets deletes nothing young (${out})"; fi

  # A late copy: an old set that arrived after a newer one ranks by its stamp,
  # so it is the one that goes, not the newer set the client still holds
  # (2026-12-13: 20261029T213621Z, copied 11-08, cost 20261101T033009Z).
  a="${BACKUP_ROOT}/volumes/observability"; rm -rf "${a:?}"; mkdir -p "${a}"
  for s in 20261101T033009Z 20261108T033017Z 20261115T033015Z 20261122T033021Z 20261129T033026Z 20261206T033017Z 20261213T033050Z; do
    mkdir -p "${a}/${s}"; : > "${a}/${s}/MANIFEST"
    touch -d "${s:0:4}-${s:4:2}-${s:6:2} 03:40" "${a}/${s}/MANIFEST"
  done
  s=20261029T213621Z; mkdir -p "${a}/${s}"; : > "${a}/${s}/MANIFEST"; touch -d "2026-11-08 21:09" "${a}/${s}/MANIFEST"
  out="$(retention 2>&1)"; rc=$?
  if [[ ${rc} -eq 0 && -d ${a}/20261101T033009Z && ! -e ${a}/20261029T213621Z ]]; then
    pass "a set copied late goes by its stamp, not the newer set before it"
  else
    fail "a set copied late goes by its stamp, not the newer set before it (${out})"
  fi
  # A stamp cannot make a set younger than when oracle wrote it.
  a="${BACKUP_ROOT}/volumes/sensitive"
  s=20991231T000000Z; mkdir -p "${a}/${s}"; : > "${a}/${s}/MANIFEST"; touch -d "2026-10-01 04:00" "${a}/${s}/MANIFEST"
  out="$(retention 2>&1)"; rc=$?
  if [[ ${rc} -eq 0 && ! -e ${a}/${s} ]]; then pass "a future stamp buys a set no time"; else fail "a future stamp buys a set no time (${out})"; fi

  a="${BACKUP_ROOT}/firewall"
  touch -d "2026-10-01 04:00" "${a}/config-20261210T040000Z.sops.yaml"
  : > "${a}/config-20261001T040000Z.sops.yaml.part"; touch -d "2026-10-01 04:00" "${a}/config-20261001T040000Z.sops.yaml.part"
  out="$(retention --dry-run 2>&1)"; rc=$?
  if [[ ${rc} -eq 0 && -e ${a}/config-20261001T040000Z.sops.yaml.part && ${out} == *"would delete firewall/config-20261001T040000Z.sops.yaml.part"* ]]; then
    pass "--dry-run names a stale .part and deletes nothing"
  else
    fail "--dry-run names a stale .part and deletes nothing (${out})"
  fi
  out="$(retention 2>&1)"; rc=$?
  if [[ -e ${a}/config-20261210T040000Z.sops.yaml && ! -e ${a}/config-20261001T040000Z.sops.yaml.part ]]; then
    pass "the only export stays, however old; its stale .part goes"
  else
    fail "the only export stays; its stale .part goes (${out})"
  fi

  ((fails == 0)) || { printf '%d fixture(s) failed\n' "${fails}"; return 1; }
}

case ${1:-} in
  --self-test) self_test; exit $? ;;
  --retention) shift; retention "$@"; exit $? ;;
esac
gate_main "$@"
