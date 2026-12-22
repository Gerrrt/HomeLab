#!/usr/bin/env bash
#
# Put a backup set back into the stack's data volumes.
#
# This is the destructive half of scripts/backup-volumes.sh, and it is a
# separate script on purpose: one program that both writes archives and
# overwrites live volumes is one mistyped flag away from an outage, and
# scripts/backup-firewall.sh — the model for both — never writes to the thing
# it backs up and never deletes outside its own retention window (#92).
# The volume inventory is not duplicated either; it comes from
# `backup-volumes.sh --inventory`, the way every SNMP tool reads
# scripts/snmp-targets.sh.
#
# THE ORDER MATTERS MORE THAN ANYTHING ELSE HERE
#
# Every selected archive is decrypted and read end to end BEFORE a single byte
# of live data is removed. A restore that destroys the current volume and then
# discovers the backup will not decrypt has taken a recoverable situation and
# made it final. That is the one property this script exists to guarantee, and
# --dry-run runs exactly that phase and stops.
#
# WHY THERE IS NO DEFAULT SET
#
# --from is mandatory. docs/runbooks/restore-the-firewall.md already states the
# principle: "a config that predates the change you are trying to recover from
# restores you into the problem". Here it inverts — the NEWEST set is the one
# most likely to contain the corruption you are recovering from. A bad Grafana
# upgrade at 22:00 and a backup at 03:00 means the newest grafana.db is the
# broken one. `--from latest` exists, resolves the stamp, prints it and its age,
# and still asks you to confirm against the resolved stamp, so "newest" is
# something you chose rather than something that happened to you.
#
# WHY IT DOES NOT RESTART THE STACK
#
# It stops the stack and leaves it stopped. Bringing it back up is `make up`,
# followed by section 4 of the runbook. A script that restarts the stack itself
# invites reading "it came back up" as "the restore worked", and those are
# different claims — the dashboards, rules and datasources all come from git and
# render perfectly over a volume that never came back.
#
# Usage:
#   scripts/restore-volumes.sh --list
#   scripts/restore-volumes.sh --dry-run --from <STAMP>       verify, touch nothing
#   scripts/restore-volumes.sh --from <STAMP>                 restore the whole set
#   scripts/restore-volumes.sh --from <STAMP> --only grafana-data[,loki-data]
#   scripts/restore-volumes.sh --from latest
#   scripts/restore-volumes.sh --self-test       a round trip into a throwaway volume (#854)
#
# Options:
#   --no-safety-net   skip the pre-restore snapshot of the current contents
#
# Environment:
#   STACK              default observability
#   COMPOSE_PROJECT_NAME   overrides the volume prefix, as it does for compose.
#                          This is how a set is rehearsed into a scratch stack
#                          rather than restored over the live one — see the last
#                          section of docs/runbooks/restore-the-stack.md.
#   SOPS_AGE_KEY_FILE  default ~/.config/sops/age/keys.txt
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# ---------------------------------------------------------------------------
# --self-test (#854)
#
# The round trip, for real: a throwaway volume is backed up by the real
# backup-volumes.sh, restored by this script into a SECOND volume under another
# compose project (the rehearsal COMPOSE_PROJECT_NAME is documented for above),
# and the two are compared path by path — type, size, mode, owner, link target
# and sha256. scripts/volume-selftest-fixture.sh says what it builds.
#
# The restore decrypts with the SECOND recipient's key, the one an operator
# who has lost theirs would be holding (#835). The confirmation is typed at a
# pseudo-terminal, because there is deliberately no --yes.
# ---------------------------------------------------------------------------
if [[ "${1:-}" == "--self-test" ]]; then
  # shellcheck source=scripts/volume-selftest-fixture.sh
  source "${REPO_ROOT}/scripts/volume-selftest-fixture.sh"
  vf_setup "${REPO_ROOT}" script || exit 0
  A="${VF_P}a_grafana-data" B="${VF_P}b_grafana-data"
  VF_VOLUMES+=("${B}")
  ENV=(STACK=observability COMPOSE_FILE= TEXTFILE_DIR="${VF}/no-textfile")
  INTO_B=("${ENV[@]}" COMPOSE_PROJECT_NAME="${VF_P}b")

  vf_volume "${VF_P}a" grafana
  vf_run "${ENV[@]}" COMPOSE_PROJECT_NAME="${VF_P}a" SOPS_AGE_KEY_FILE="${VF_K1}" -- backup-volumes.sh --local-only
  expect "a set to restore from" 0 "wrote backups/volumes/"
  STAMP="$(vf_newest_set)"
  WANT="$(vf_fingerprint "${A}")"

  vf_run "${INTO_B[@]}" SOPS_AGE_KEY_FILE="${VF_K2}" -- restore-volumes.sh --from latest --dry-run
  expect "a dry run proves the set with the second recipient's key" 0 "Nothing was changed"
  check "  and creates nothing" "$(vf_exists "${B}" && echo created || echo absent)" absent

  vf_run "${INTO_B[@]}" SOPS_AGE_KEY_FILE="${VF_K2}" -- restore-volumes.sh --from "${STAMP}" --no-safety-net
  expect "refuses to restore without a terminal" 1 "restore needs a terminal"

  vf_tty "not-the-stamp" "${INTO_B[@]}" SOPS_AGE_KEY_FILE="${VF_K2}" -- restore-volumes.sh --from "${STAMP}" --no-safety-net
  expect "refuses when the stamp typed is not the set's" 1 "not confirmed"
  check "  and creates nothing" "$(vf_exists "${B}" && echo created || echo absent)" absent

  vf_run "${INTO_B[@]}" SOPS_AGE_KEY_FILE="${VF_K3}" -- restore-volumes.sh --from "${STAMP}" --dry-run
  expect "refuses a set the key in hand cannot open" 1 "the archives did not verify"

  vf_tty "${STAMP}" "${INTO_B[@]}" SOPS_AGE_KEY_FILE="${VF_K2}" -- restore-volumes.sh --from "${STAMP}" --no-safety-net
  expect "restores the set into a second volume" 0 "restored 1 volume(s) from ${STAMP}"
  expect "  owned as grafana expects" 0 "owned by uid 472"
  check "  and it is the same tree, byte for byte" "$(vf_fingerprint "${B}")" "${WANT}"

  # A changed archive is caught by the MANIFEST before anything is decrypted.
  cp -a "${VF_REPO}/backups/volumes/${STAMP}" "${VF_REPO}/backups/volumes/20000101T000000Z"
  vf_flip "${VF_REPO}/backups/volumes/20000101T000000Z/grafana-data.tar.gz.age"
  vf_run "${INTO_B[@]}" SOPS_AGE_KEY_FILE="${VF_K2}" -- restore-volumes.sh --from 20000101T000000Z --dry-run
  expect "refuses an archive that no longer matches its MANIFEST" 1 "sha256 does not match the manifest"
  rm -rf "${VF_REPO}/backups/volumes/20000101T000000Z"

  # The safety net: what a restore replaces is kept, and can be put back.
  vf_docker "${B}" 'printf "written after the backup\n" > /data/after.txt'
  CHANGED="$(vf_fingerprint "${B}")"
  vf_tty "${STAMP}" "${INTO_B[@]}" SOPS_AGE_KEY_FILE="${VF_K1}" -- restore-volumes.sh --from "${STAMP}"
  expect "restores over a volume, snapshotting it first" 0 "What you replaced is in"
  check "  and the volume is the set again" "$(vf_fingerprint "${B}")" "${WANT}"
  check "  and the snapshot is a set with a MANIFEST" \
    "$(awk -F'\t' '$1 == "grafana-data" { print $5 }' "${VF_REPO}/backups/volumes/.pre-restore-${STAMP}/MANIFEST")" \
    "$(sha256sum "${VF_REPO}/backups/volumes/.pre-restore-${STAMP}/grafana-data.tar.gz.age" | awk '{ print $1 }')"
  vf_tty ".pre-restore-${STAMP}" "${INTO_B[@]}" SOPS_AGE_KEY_FILE="${VF_K2}" -- restore-volumes.sh --from ".pre-restore-${STAMP}" --no-safety-net
  expect "rolls back from the snapshot" 0 "restored 1 volume(s)"
  check "  to exactly what was replaced" "$(vf_fingerprint "${B}")" "${CHANGED}"

  # The snapshot has a MANIFEST, so `--from latest` sees it. In a glibc locale
  # `sort -r` ignores its '.' and puts `pre…` above every stamp; the byte sort
  # must pass it over there too. Only where such a locale is installed.
  loc="$(grep -m1 -E '^[a-z]{2}_[A-Z]{2}\.(utf8|UTF-8)$' < <(locale -a 2>/dev/null) || true)"
  if [[ -n ${loc} ]]; then
    vf_run "${INTO_B[@]}" LC_ALL="${loc}" SOPS_AGE_KEY_FILE="${VF_K2}" -- restore-volumes.sh --from latest --dry-run
    expect "--from latest passes over the snapshot in ${loc}" 0 "--from latest resolves to ${STAMP}"
  else
    printf '  note: no glibc UTF-8 locale installed, so --from latest was not tried in one\n'
  fi

  exit "${fail}"
fi

STACK="${STACK:-observability}"
STACK_DIR="${REPO_ROOT}/stacks/${STACK}"
COMPOSE_FILE="${STACK_DIR}/compose.yaml"
COMPOSE=(docker compose -f "${COMPOSE_FILE}")
OUT_DIR="${REPO_ROOT}/backups/volumes"
AGE_IDENTITY="${SOPS_AGE_KEY_FILE:-${HOME}/.config/sops/age/keys.txt}"
BACKUP="${REPO_ROOT}/scripts/backup-volumes.sh"

# Which runbook the closing lines point at. The scripts are the same for every
# stack; what a restore gets wrong operationally is not (#131).
case "${STACK}" in
  sensitive) RUNBOOK="docs/runbooks/restore-the-sensitive-tier.md" ;;
  *)         RUNBOOK="docs/runbooks/restore-the-stack.md" ;;
esac

umask 077

red()   { printf '\033[0;31m%s\033[0m\n' "$*" >&2; }
green() { printf '\033[0;32m%s\033[0m\n' "$*"; }
info()  { printf '\033[0;34m--\033[0m %s\n' "$*"; }
warn()  { printf '\033[0;33mwarning:\033[0m %s\n' "$*" >&2; }
die()   { red "$*"; exit 1; }

need() { command -v "$1" >/dev/null 2>&1 || die "missing dependency: $1"; }

human() { numfmt --to=iec --suffix=B "$1" 2>/dev/null || printf '%sB' "$1"; }

# The stack's recipients, comma-joined, read the way backup-volumes.sh reads
# them — its recipients() says why: trinity's own for the sensitive tier, the
# .sops.yaml rule for backups everywhere else (ADR-0206). One string, because
# the two uses here compare it against the manifest and print it into one.
recipient() {
  local -a rs
  case "${STACK}" in
    sensitive) mapfile -t rs < <("${REPO_ROOT}/scripts/key-recipients.sh" --list --stack "${STACK}") ;;
    *)         mapfile -t rs < <("${REPO_ROOT}/scripts/key-recipients.sh" --list --backups) ;;
  esac
  ((${#rs[@]})) || return 0
  (IFS=,; printf '%s' "${rs[*]}")
}

manifest_field() {
  awk -F'\t' -v k="$2" '$1 == k { print $2; exit }' "$1/MANIFEST" 2>/dev/null
}

manifest_sha() {
  awk -F'\t' -v v="$2" '$1 == v { print $5; exit }' "$1/MANIFEST" 2>/dev/null
}

manifest_bytes() {
  awk -F'\t' -v v="$2" '$1 == v { print $4; exit }' "$1/MANIFEST" 2>/dev/null
}

# 20260829T062231Z -> "3 day(s) old". Best-effort: a set whose name will not
# parse is still restorable, it just does not get an age printed next to it.
stamp_age() {
  local s="$1" epoch now
  epoch="$(date -u -d "${s:0:4}-${s:4:2}-${s:6:2} ${s:9:2}:${s:11:2}:${s:13:2} UTC" +%s 2>/dev/null)" || return 0
  [[ -n ${epoch} ]] || return 0
  now="$(date +%s)"
  printf '%s day(s) old' "$(( (now - epoch) / 86400 ))"
}

# The uid each service runs as, and therefore the uid its volume's contents must
# come back owned by. A restore that returns every byte and leaves Grafana
# unable to write its own database is a restore that failed.
#
# The sensitive tier's (#131): Caddy and Vaultwarden run as root, for the
# measured reason stacks/sensitive/compose.yaml gives — the image's data
# directory is root-owned and a named volume inherits it — so 0 is what their
# volumes must come back as. step-ca is the one non-root service there, and
# the one whose tree was populated by hand; a restore that hands it back
# root-owned is a CA that cannot open its own key. Home Assistant's image has
# no non-root mode at all (DIFFERENCE 6 there), so its volume is root's too.
#
# An archived volume with no row here is restored but its ownership is not
# checked: today alertmanager-data, alloy-data and speedtest-data.
declare -A EXPECT_UID=(
  [prometheus-data]=65534
  [loki-data]=10001
  [grafana-data]=472
  [caddy-data]=0
  [caddy-config]=0
  [step-ca-data]=1000
  [vaultwarden-data]=0
  # Memos runs as the image's own 10001, which owns /var/opt/memos in it.
  [memos-data]=10001
  [home-assistant-config]=0
  # Postgres, as the image's own postgres user.
  [immich-db]=999
  # Paperless-ngx's Postgres and Valkey run as 999 too. Its other two volumes
  # belong to the operator's uid — whatever ran `make up` — which is not a
  # constant this table can carry, so they are not checked here.
  [paperless-db-data]=999
  [paperless-broker-data]=999
  # Miniflux's Postgres (#147), paperless-db's shape and uid.
  [miniflux-db-data]=999
  # Mealie runs as root for Vaultwarden's reason (compose.yaml, #146).
  [mealie-data]=0
  # linkding's bootstrap chowns its tree to www-data on every start, so a
  # restore that came back as root would be repaired at the next one; 33 is
  # what the archive was taken from, and what a correct restore shows.
  [linkding-data]=33
  # Actual runs as the image's own `actual` user, which owns /data in the
  # image (#142). Back as root, it cannot open account.sqlite to log anyone in.
  [actual-data]=1001
  # Wealthfolio runs as the image's own user, 1000, which owns /data in the
  # image (#2059). Back as root, SQLite cannot write its databases.
  [wealthfolio-data]=1000
)

FROM=""
ONLY=""
SNAP_DIR=""
DRY=0
SAFETY=1
MODE=restore

while (($#)); do
  case "$1" in
    --from)           FROM="${2:?--from needs a stamp, or 'latest'}"; shift ;;
    --only)           ONLY="${2:?--only needs a comma-separated volume list}"; shift ;;
    --dry-run)        DRY=1 ;;
    --no-safety-net)  SAFETY=0 ;;
    --list)           MODE=list ;;
    -h|--help)        sed -n 's|^# \{0,1\}||; /^Usage:/,/^set -euo/p' "$0" | sed '$d'; exit 0 ;;
    "")               ;;
    *)                die "unknown argument: $1" ;;
  esac
  shift
done

if [[ ${MODE} == list ]]; then
  exec "${BACKUP}" --list
fi

need docker
need age
need tar
need numfmt
need sha256sum
docker info >/dev/null 2>&1 || die "cannot reach the docker daemon"
[[ -f ${AGE_IDENTITY} ]] || die "no age identity at ${AGE_IDENTITY} — the archives cannot be read without it"

[[ -n ${FROM} ]] || die "--from is required. Run --list to see the sets, and read ${RUNBOOK} before picking the newest one by reflex."

# ---------------------------------------------------------------------------
# Inventory, from backup-volumes.sh rather than restated here
# ---------------------------------------------------------------------------
VOLUMES=()
declare -A VOL_SERVICE=()
while IFS=$'\t' read -r v s _; do
  [[ -n ${v} ]] || continue
  VOLUMES+=("${v}")
  VOL_SERVICE["${v}"]="${s}"
done < <("${BACKUP}" --inventory)
((${#VOLUMES[@]})) || die "could not read the volume inventory from ${BACKUP}"

PROJECT="$("${BACKUP}" --project)"
[[ -n ${PROJECT} ]] || die "could not read the compose project name"

TARGETS=()
if [[ -n ${ONLY} ]]; then
  IFS=',' read -r -a TARGETS <<<"${ONLY}"
  for v in "${TARGETS[@]}"; do
    [[ -n ${VOL_SERVICE[$v]:-} ]] || die "unknown volume: ${v} (have: ${VOLUMES[*]})"
  done
else
  TARGETS=("${VOLUMES[@]}")
fi

# ---------------------------------------------------------------------------
# Resolve the set
# ---------------------------------------------------------------------------
if [[ ${FROM} == latest ]]; then
  # LC_ALL=C: see the pre-restore snapshot's note below.
  SET_DIR="$(find "${OUT_DIR}" -mindepth 2 -maxdepth 2 -name MANIFEST -printf '%h\n' 2>/dev/null | LC_ALL=C sort -r | head -1)"
  [[ -n ${SET_DIR} ]] || die "no complete sets in ${OUT_DIR}"
  STAMP="$(basename "${SET_DIR}")"
  info "--from latest resolves to ${STAMP}"
else
  STAMP="${FROM}"
  SET_DIR="${OUT_DIR}/${STAMP}"
fi

[[ -d ${SET_DIR} ]] || die "no such set: ${SET_DIR}"
[[ -f ${SET_DIR}/MANIFEST ]] \
  || die "${STAMP} has no MANIFEST — it is an incomplete set left by a failed backup, and this script will not restore from one"

SET_MODE="$(manifest_field "${SET_DIR}" mode)"
SET_RECIPIENT="$(manifest_field "${SET_DIR}" recipient)"
ARCHIVER="$(manifest_field "${SET_DIR}" archiver)"

if [[ -n ${SET_RECIPIENT} && ${SET_RECIPIENT} != "$(recipient)" ]]; then
  warn "this set was encrypted to ${SET_RECIPIENT}, which is not the list this stack's sets are encrypted to now."
  warn "the keys have changed since. Decryption below will tell you whether the key at ${AGE_IDENTITY} opens it."
fi

# The archiver image is what does the extraction. Prefer the one recorded in the
# manifest, so a set is put back by the same tar that took it.
if [[ -z ${ARCHIVER} ]]; then
  ARCHIVER="$("${REPO_ROOT}/scripts/image-for.sh" archiver)"
fi
docker image inspect "${ARCHIVER}" >/dev/null 2>&1 || {
  info "pulling ${ARCHIVER}"
  docker pull -q "${ARCHIVER}" >/dev/null
}

# ---------------------------------------------------------------------------
# Phase 1 — read-only. Nothing below this section touches a live volume.
# ---------------------------------------------------------------------------
info "phase 1: proving every selected archive is readable before anything is destroyed"

failed=0
for v in "${TARGETS[@]}"; do
  f="${SET_DIR}/${v}.tar.gz.age"
  if [[ ! -f ${f} ]]; then
    red "${v}: no archive in ${STAMP}"
    failed=1
    continue
  fi
  want="$(manifest_sha "${SET_DIR}" "${v}")"
  if [[ -n ${want} ]]; then
    got="$(sha256sum "${f}" | awk '{print $1}')"
    if [[ ${got} != "${want}" ]]; then
      red "${v}: sha256 does not match the manifest — the file has changed since it was written"
      red "  manifest: ${want}"
      red "  on disk:  ${got}"
      failed=1
      continue
    fi
  else
    warn "${v}: no sha256 in the manifest to check against"
  fi
done
((failed == 0)) || die "phase 1 failed — nothing was touched"

# The decrypt-and-read pass is backup-volumes.sh's own verify(), not a second
# implementation of it. One sentinel table, one set of assertions, used by the
# script that writes archives and the script that consumes them. --local-only
# because a restore happens when things are broken: oracle may be off, or this
# may be a rebuilt host whose key is not authorised there yet, and neither is
# a reason the set in front of us cannot be restored (#535).
#
# --decrypt: a restore reads the plaintext, so a key that cannot open the set
# fails here, in phase 1, and not half way through phase 2. On the monitoring
# host that is the normal case since ADR-0206: its own key opens none of the
# estate's sets, and SOPS_AGE_KEY_FILE must name the operator's or the
# medium's (restore-the-stack.md).
"${BACKUP}" --verify-only --decrypt --set "${STAMP}" --local-only ${ONLY:+--only "${ONLY}"} \
  || die "phase 1 failed — the archives did not verify with the key at ${AGE_IDENTITY}, and nothing was touched"

# ---------------------------------------------------------------------------
# The plan
# ---------------------------------------------------------------------------
printf '\n'
printf 'Restoring set %s — %s, %s\n\n' "${STAMP}" "${SET_MODE:-unknown mode}" "$(stamp_age "${STAMP}")"
printf '  %-32s %14s %14s\n' "volume" "live now" "in the set"
for v in "${TARGETS[@]}"; do
  live="?"
  if docker volume inspect "${PROJECT}_${v}" >/dev/null 2>&1; then
    kb="$(docker run --rm --network none --log-driver none --label homelab.logs=off \
          -v "${PROJECT}_${v}:/data:ro" "${ARCHIVER}" du -sk /data | awk '{print $1}')"
    live="$(human $((kb * 1024)))"
  else
    live="does not exist"
  fi
  printf '  %-32s %14s %14s\n' "${PROJECT}_${v}" "${live}" "$(human "$(manifest_bytes "${SET_DIR}" "${v}")")"
done
printf '\n'

if ((DRY)); then
  green "--dry-run: every selected archive decrypts and reads clean. Nothing was changed."
  printf '\n'
  info "That proves the key works, the ciphertext is intact, each archive unpacks to a"
  info "complete tar, and each holds the volume its name claims. It does NOT prove that"
  info "the services will open what comes back, or that ownership survives the round"
  info "trip. See ${RUNBOOK}."
  exit 0
fi

# ---------------------------------------------------------------------------
# Confirmation — before the stop, because stopping the stack is itself
# disruptive and must not happen on a set that is about to be rejected.
# ---------------------------------------------------------------------------
[[ -t 0 ]] || die "restore needs a terminal — it will not run unattended, and there is deliberately no --yes"

printf '\033[0;33mThis destroys the current contents of the %s volume(s) above.\033[0m\n' "${#TARGETS[@]}"
((SAFETY)) && printf 'A pre-restore snapshot is written first.\n'
read -r -p "Type '${STAMP}' to continue: " reply
[[ ${reply} == "${STAMP}" ]] || die "not confirmed — nothing was touched"

if [[ ${SET_MODE} == hot ]]; then
  # A hot copy of Prometheus or Loki can hold a torn WAL. Prometheus will either
  # refuse to start or silently drop the head block, and the second is worse.
  printf '\033[0;33m%s was taken with --hot: the services were running, so nothing in it is proven restorable.\033[0m\n' "${STAMP}"
  read -r -p "Type 'unproven' to continue anyway: " reply2
  [[ ${reply2} == unproven ]] || die "not confirmed — nothing was touched"
fi

# ---------------------------------------------------------------------------
# Phase 2 — destructive
# ---------------------------------------------------------------------------
info "stopping the stack"
"${COMPOSE[@]}" stop -t 60

for v in "${TARGETS[@]}"; do
  holders="$(docker ps -q --filter "volume=${PROJECT}_${v}")"
  [[ -z ${holders} ]] \
    || die "a container is still running against ${PROJECT}_${v} — refusing to replace a volume in use"
done

if ((SAFETY)); then
  SNAP_DIR="${OUT_DIR}/.pre-restore-${STAMP}"
  mkdir -p "${SNAP_DIR}"
  AGE_RECIPIENT="$(recipient)"
  [[ -n ${AGE_RECIPIENT} ]] || die "no age recipients for stack ${STACK} — cannot write the safety snapshot"
  AGE_ARGS=()
  IFS=',' read -r -a rs <<<"${AGE_RECIPIENT}"
  for r in "${rs[@]}"; do AGE_ARGS+=(--recipient "${r}"); done
  unset rs r
  info "snapshotting the current contents to ${SNAP_DIR#"${REPO_ROOT}"/}"
  snapped=()
  for v in "${TARGETS[@]}"; do
    docker volume inspect "${PROJECT}_${v}" >/dev/null 2>&1 || continue
    # --log-driver none for the reason archive_one() in backup-volumes.sh
    # spells out: stdout here is the gzip stream, and without this it is shipped
    # into Loki as log lines (#286).
    docker run --rm --network none --read-only --security-opt no-new-privileges \
        --log-driver none --label homelab.logs=off \
        -v "${PROJECT}_${v}:/data:ro" "${ARCHIVER}" \
        tar --numeric-owner -czf - -C /data . 2>/dev/null \
      | age "${AGE_ARGS[@]}" --output "${SNAP_DIR}/${v}.tar.gz.age"
    snapped+=("${v}")
  done
  # The snapshot gets a manifest of its own, in the same shape, so rolling back
  # is `--from .pre-restore-<STAMP>` rather than a hand-written docker command
  # typed under pressure. backup-volumes.sh's set listing does see it (it has a
  # MANIFEST), but nothing prunes it but you: prune() refuses any directory
  # whose name does not start with a digit, and copy_offhost skips it as not a
  # stamp. `--from latest` and the drill's newest set pass it over because
  # their `sort -r` runs under LC_ALL=C, where '.' sorts byte-wise below the
  # digits. Not in a glibc locale such as en_US.UTF-8: there punctuation is
  # ignored at the first level, `.pre-restore-…` collates as `prerestore…`,
  # letters come after digits, and the snapshot would be the newest set.
  {
    printf '# pre-restore snapshot taken before restoring %s\n' "${STAMP}"
    printf 'stack\t%s\n' "${STACK}"
    printf 'project\t%s\n' "${PROJECT}"
    printf 'mode\tquiesced\n'
    printf 'recipient\t%s\n' "${AGE_RECIPIENT}"
    printf 'archiver\t%s\n' "${ARCHIVER}"
    printf '#volume\tservice\tmount\tbytes\tsha256\n'
    for v in "${snapped[@]}"; do
      printf '%s\t%s\t-\t%s\t%s\n' "${v}" "${VOL_SERVICE[$v]}" \
        "$(stat -c %s "${SNAP_DIR}/${v}.tar.gz.age")" \
        "$(sha256sum "${SNAP_DIR}/${v}.tar.gz.age" | awk '{print $1}')"
    done
  } > "${SNAP_DIR}/MANIFEST"

  # Restoring onto a bare host replaces nothing, so there is nothing to snapshot
  # and an empty directory claiming to hold "the only copy" of what was replaced
  # is worse than no directory at all.
  if ((${#snapped[@]} == 0)); then
    rm -rf -- "${SNAP_DIR}"
    SNAP_DIR=""
    info "no existing volumes to snapshot — nothing is being replaced"
  fi
fi

for v in "${TARGETS[@]}"; do
  info "restoring ${PROJECT}_${v}"
  # Empty and extract in ONE container invocation, so a half-emptied volume
  # needs the container to die between the two. It cannot be made properly
  # transactional — Docker cannot rename a volume, so "extract to a scratch
  # volume and swap" is really "wipe the real one and copy", the same window and
  # twice the disk. The honest answer to an unavoidable window is the snapshot
  # above, not pretending the window is closed.
  #
  # Extracted as root, with --numeric-owner, so tar can put back the uids the
  # services run as (EXPECT_UID's, above) rather than remapping them.
  age --decrypt -i "${AGE_IDENTITY}" "${SET_DIR}/${v}.tar.gz.age" \
    | docker run --rm -i --network none --log-driver none --label homelab.logs=off \
        -v "${PROJECT}_${v}:/data" "${ARCHIVER}" \
        sh -c 'set -e; cd /data && find . -mindepth 1 -delete && tar --numeric-owner -xzf - -C /data'
done

# ---------------------------------------------------------------------------
# Ownership — reported, never silently corrected
# ---------------------------------------------------------------------------
printf '\n'
for v in "${TARGETS[@]}"; do
  want="${EXPECT_UID[$v]:-}"
  [[ -n ${want} ]] || continue
  got="$(docker run --rm --network none --log-driver none --label homelab.logs=off \
        -v "${PROJECT}_${v}:/data:ro" "${ARCHIVER}" \
        stat -c '%u' /data/. 2>/dev/null || echo '?')"
  if [[ ${got} == "${want}" ]]; then
    green "${v}: owned by uid ${got}, as ${VOL_SERVICE[$v]} expects"
  else
    warn "${v}: owned by uid ${got}, but ${VOL_SERVICE[$v]} runs as ${want}."
    warn "  ${VOL_SERVICE[$v]} will not be able to write to it. To correct, deliberately:"
    warn "  docker run --rm -v ${PROJECT}_${v}:/data ${ARCHIVER} chown -R ${want}:${want} /data"
  fi
done

printf '\n'
green "restored ${#TARGETS[@]} volume(s) from ${STAMP}"
printf '\n'
if ((SAFETY)) && [[ -n ${SNAP_DIR} ]]; then
  info "What you replaced is in ${SNAP_DIR#"${REPO_ROOT}"/} — the only copy. To roll back:"
  info "  make restore ARGS=\"--from .pre-restore-${STAMP}\""
fi
info "The stack is STOPPED. Bring it up and then verify:"
info "  make up"
info "  ${RUNBOOK} section 4"
printf '\n'
case "${STACK}" in
  sensitive)
    warn "Three things a restore gets right mechanically and wrong operationally:"
    warn "  Every vault item added after ${STAMP} is gone, and only the account holders know what those were."
    warn "  If rsa_key.pem did not come back identical, every client on every device is logged out"
    warn "  and needs its second factor again — check the recovery codes are to hand before starting it."
    warn "  step-ca has no record of any leaf it issued after ${STAMP}; renewals will re-issue, revocations are lost."
    ;;
  *)
    warn "Four things a restore gets right mechanically and wrong operationally:"
    warn "  Grafana's admin password now comes from the restored grafana.db, not .env —"
    warn "  GF_SECURITY_ADMIN_PASSWORD only applies when the admin user is created."
    warn "  Silences live at ${STAMP} are back and are suppressing alerts nobody remembers silencing."
    # No figure for the retention: it is each stack's own (PROMETHEUS_RETENTION,
    # with a different default per compose file), and this runs for all of them.
    warn "  Prometheus ages restored blocks from their own timestamps: a set N days old"
    warn "  brings back N days less history than this stack's retention keeps, shrinking."
    warn "  Alloy's log positions went back to their old offsets — expect either duplicate"
    warn "  lines in Loki, or a silent gap where the files have since rotated."
    ;;
esac
printf '\n'
warn "This put data back. It did not verify the data is correct. Run section 4."
