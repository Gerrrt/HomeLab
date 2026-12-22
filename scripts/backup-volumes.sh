#!/usr/bin/env bash
#
# Quiesce the observability stack, archive its data volumes, encrypt them, and
# prove every archive is readable before calling the run a success.
#
# WHAT THIS REPLACES
#
# `make backup` used to be seven lines inline in the Makefile, and every defect
# in #64 followed from that. It wrote backups/<volume>.tar.gz — one fixed name,
# no timestamp, no rotation — and tar truncates at open(2), so a run that failed
# had already destroyed the last good backup: the only way to lose a backup was
# to take one. It hardcoded four volume names and had silently skipped
# alloy-data since Alloy was added. It ran an unpinned `alpine`. It tarred
# /prometheus while Prometheus was writing to it. It verified nothing — tar's
# exit status was the whole of the quality control. And it bind-mounted
# backups/ into a container running as root, so every archive came out
# root-owned and could not be rotated without sudo.
#
# WHY IT STOPS THE STACK
#
# The default is to `docker compose stop` the services that own the volumes,
# archive, then start them again. A copy of a live store is not a backup, it is
# a file that looks like one:
#
#   prometheus-data    the head block is mmap'd and the WAL is append-only
#                      mid-record. Prometheus replays and discards a torn tail,
#                      so this usually survives — but "usually" is not a restore
#                      procedure.
#   grafana-data       grafana.db is SQLite. A copy taken mid-transaction, with
#                      no journal to go with it, is the classic corruption case:
#                      the file opens, and is quietly missing writes. This is
#                      the volume a hot copy is most likely to ruin.
#   alertmanager-data  nflog and silences are snapshots written on the
#                      maintenance tick or at shutdown. SIGTERM is what makes
#                      them exist and be current.
#
# A trap restarts whatever was stopped on every exit path, including Ctrl-C and
# an error mid-archive. A backup script must never leave the monitoring stack
# down; that turns a routine job into an outage with nothing left watching.
#
# WHY age AND NOT sops
#
# Every other artefact here is encrypted with sops, and backup-firewall.sh pipes
# straight into it. sops holds the whole document in memory and stores it
# base64-encoded inside YAML: free for a 6 KB config.xml, a gigabyte of RSS and
# a 1.4 GB output file for a 1 GB TSDB. `age -r` streams. The recipients are
# read by scripts/key-recipients.sh, see recipients() below: on trinity the
# stack's own, and here the .sops.yaml rule for backups (ADR-0206), so there
# is still one list of keys, and changing it changes the next backup.
#
# The recipients are passed in argv and are therefore visible in `ps`. They
# are public keys; they can only encrypt. Do not "fix" this.
#
# This host writes backups it cannot read (ADR-0206). Verification used to
# decrypt what it had just written, which put the key that opens every set on
# the host that holds them all. It now checks the plaintext as it streams into
# age, and the ciphertext's header and sha256 after; a key that can open a set
# is used when the run has one (trinity, or an operator's --decrypt), and the
# monthly drill decrypts with the operator there. See Verification, below.
#
# WHY THE OUTPUT IS NOT COMMITTED
#
# backups/ is gitignored, `make validate` asserts nothing under it is tracked
# and CI asserts the same — see the header of scripts/backup-firewall.sh for the
# argument. It applies here with more force: grafana.db carries the admin
# password hash, every API token and every datasource credential.
#
# WHY THE COPY IS PART OF THE JOB AND NOT A SEPARATE ONE
#
# For three weeks this script ended by printing "copy the set to the backup
# target and offsite — see docs/roadmap.md #92", and nothing did. A set on the
# disk it protects is a copy, not a backup. ADR-0015 gave the copy a home —
# `oracle`, the other laptop on the shelf, which already receives the firewall
# export — and #535 built it, on the model scripts/backup-firewall.sh set: the
# copy is a step of THIS job, after the set is written, verified and the stack
# is back up, and a run whose copy fails exits non-zero even though the local
# set is complete. The weekly timer records the exit code
# (scripts/run-scheduled.sh), so "the sets have stopped leaving this host" is
# ScheduledJobFailed within ten minutes rather than a sentence nobody reads.
# The daily verify-backups run checks the far side too, so a copy that stops
# existing is a failed job the next morning. No new unit, lock, metric or
# alert rule: backup.rules.yaml names no job on purpose.
#
# What lands on oracle is age ciphertext. The private key is NOT there and must
# never be — a compromise of oracle yields nothing. The far side needs sshd and
# scripts/backup-gate.sh installed as homelab-backup-gate (ADR-0204). The proof
# that a copy is a backup is a far-side sha256 compared with the MANIFEST's
# column, which was computed on the ciphertext whose plaintext was listed
# in-stream on its way into age (and decrypted where the run holds a key) — the
# same claim backup-firewall.sh makes by pulling the bytes back, without the
# wire time (a set is close to a gigabyte on a 100 Mb/s link). The MANIFEST
# itself is small, so it IS pulled back and compared. The key that writes there
# cannot delete there: the gate has no verb that removes a file, and a set is
# sealed once its MANIFEST lands. And same room, so this is off-host and not
# offsite. A fire still takes both.
#
# One retention knob here, KEEP. prune() below keeps the newest KEEP complete
# sets, and an extra one when the newest quiesced set is past KEEP, so a run of
# --hot sets cannot evict the last one proven restorable. On oracle, retention
# is its own timer, `homelab-backup-gate --retention` (ADR-0204): a complete set
# goes once it is older than its area's days and at least its area's count of
# complete sets are newer, and a set that died part way goes after two days.
# Those numbers are fixed in backup-gate.sh's AREAS table, so changing KEEP here
# does not change them there. The far-side directory is per STACK, because
# trinity runs this script as STACK=sensitive against the same oracle, and the
# gate lets each host's key reach only its own area.
#
# WHAT MAY BE SENT TO THE FAR SIDE
#
# Verbs, never a shell command. Every request is `homelab-backup-gate VERB
# ARGS`, which oracle's gate (scripts/backup-gate.sh, ADR-0204) runs whether or
# not the key is pinned to it. This file sends list, manifests, sha256, get,
# mkdir and put; there is no verb that deletes. Every argument is the far-side
# directory or a name that passed is_stamp() or is_volume_name() first. That
# character class is the point: no quote, space, newline, leading dash or glob
# metacharacter survives it, so a validated name is one word to the gate and
# cannot be read as a flag or a pattern. The gate checks every name again.
# All the bash stays on this side. The helpers are deliberately a copy of the
# firewall script's rather than a shared library: the unit of transfer differs
# (a directory written MANIFEST-last, not a file) and a bug here must not be
# able to break a nightly job that has run since 2026-09-03.
#
# WHEN SOURCED
#
# scripts/backup-nas.sh sources this file rather than running it: it pulls
# the media tier's state off smaug over ssh (ADR-0045), a job this script's docker-
# and-quiesce shape cannot do, and it wants the same sentinel table, the same
# verify() and the same set layout rather than a second copy of them.
# scripts/backup-library.sh does the same on trinity for Immich's library, a
# bind mount no volume set can hold (ADR-0064). scripts/backup-wiki.sh and
# scripts/backup-offsite.sh source it too, for the tables, the set helpers and
# the MANIFEST readers. The guard just above the argument parsing returns to the caller, so everything
# above it is a library and everything below it is this script.
#
# Usage:
#   scripts/backup-volumes.sh                       quiesce, archive, verify, copy to oracle
#   scripts/backup-volumes.sh --hot                 skip the stop; UNPROVEN
#   scripts/backup-volumes.sh --local-only          any of the below without the far side
#   scripts/backup-volumes.sh --copy-only           copy every set oracle lacks; seeding, catch-up
#   scripts/backup-volumes.sh --list                show the sets that exist, here and there
#   scripts/backup-volumes.sh --inventory           print the derived volume table
#   scripts/backup-volumes.sh --project             print the compose project name
#   scripts/backup-volumes.sh --verify-only         re-verify the newest set, here and there
#   scripts/backup-volumes.sh --verify-only --all   re-verify every retained set, here and there
#   scripts/backup-volumes.sh --verify-only --set <STAMP> [--only vol,vol]
#   scripts/backup-volumes.sh --verify-only --decrypt [...]
#                                                   and fail any set the key at
#                                                   SOPS_AGE_KEY_FILE cannot open
#   scripts/backup-volumes.sh --prune               apply retention here only; oracle's is its own timer
#   scripts/backup-volumes.sh --self-test           back up, verify and refuse, against a
#                                                   throwaway volume and keys (#854)
#
# Environment:
#   STACK              default observability   selects stacks/<STACK>/compose.yaml
#   COMPOSE_PROJECT_NAME   overrides the volume prefix, as it does for compose
#   KEEP               default 7               complete sets to retain here (oracle's is
#                                              fixed in backup-gate.sh AREAS)
#   VOL_OFFHOST        default atropos@10.0.99.30:backups/volumes/<STACK> — user@host:dir,
#                      the dir relative to that user's home unless absolute. The
#                      weekly unit can override it in /etc/default/homelab-timers.
#   STOP_TIMEOUT       default 60              seconds before SIGKILL on stop
#   SOPS_AGE_KEY_FILE  default ~/.config/sops/age/keys.txt
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# ---------------------------------------------------------------------------
# --self-test (#854)
#
# The real script, run end to end with real age and real docker against a
# throwaway repository, volume and keys — scripts/volume-selftest-fixture.sh
# says what it builds. Only when RUN as --self-test: four scripts source this
# file, with their own arguments still in "$@", and one of them asking for its
# own self-test must not get this one.
#
# What it holds the script to:
#   - a backup writes a set whose MANIFEST names both recipients and the
#     sha256 of what is on disk;
#   - the set opens with EITHER recipient's key and not with a third — the
#     property the two-recipient rule (#835) exists for, which until this was
#     asserted only about the secrets file and never about an archive;
#   - a host with neither key writes a set, checks its plaintext in-stream,
#     and re-verifies it sealed (ADR-0206);
#   - a flipped byte, an archive without its sentinel, an archive carrying
#     another volume's, a MANIFEST with no recipient, and a project whose
#     volume does not exist all refuse;
#   - --copy-only refuses a set whose MANIFEST names another stack, before
#     ssh (2026-11-08).
# ---------------------------------------------------------------------------
if [[ ${BASH_SOURCE[0]} == "$0" && "${1:-}" == "--self-test" ]]; then
  # shellcheck source=scripts/volume-selftest-fixture.sh
  source "${REPO_ROOT}/scripts/volume-selftest-fixture.sh"
  vf_setup "${REPO_ROOT}" || exit 0
  ENV=(STACK=observability COMPOSE_FILE= TEXTFILE_DIR="${VF}/no-textfile")

  vf_volume "${VF_P}a" grafana
  vf_run "${ENV[@]}" COMPOSE_PROJECT_NAME="${VF_P}a" SOPS_AGE_KEY_FILE="${VF_K1}" -- backup-volumes.sh --local-only
  expect "backs up a volume, encrypted and verified" 0 "wrote backups/volumes/"
  STAMP="$(vf_newest_set)"
  SET="${VF_REPO}/backups/volumes/${STAMP}"
  check "  the MANIFEST names both recipients" \
    "$(awk -F'\t' '$1 == "recipient" { print $2 }' "${SET}/MANIFEST" | tr , '\n' | sort | paste -sd,)" \
    "$(printf '%s\n' "${VF_R1}" "${VF_R2}" | sort | paste -sd,)"
  check "  and the sha256 of the archive on disk" \
    "$(awk -F'\t' '$1 == "grafana-data" { print $5 }' "${SET}/MANIFEST")" \
    "$(sha256sum "${SET}/grafana-data.tar.gz.age" | awk '{ print $1 }')"
  check "  and the project it was taken from" \
    "$(awk -F'\t' '$1 == "project" { print $2 }' "${SET}/MANIFEST")" "${VF_P}a"

  # The two-recipient property, on an archive (#835).
  vf_run "${ENV[@]}" SOPS_AGE_KEY_FILE="${VF_K1}" -- backup-volumes.sh --verify-only --decrypt --set "${STAMP}" --local-only
  expect "the set opens with the first recipient's key" 0 "verified grafana-data.tar.gz.age"
  vf_run "${ENV[@]}" SOPS_AGE_KEY_FILE="${VF_K2}" -- backup-volumes.sh --verify-only --decrypt --set "${STAMP}" --local-only
  expect "the set opens with the second recipient's key" 0 "verified grafana-data.tar.gz.age"
  vf_run "${ENV[@]}" SOPS_AGE_KEY_FILE="${VF_K3}" -- backup-volumes.sh --verify-only --decrypt --set "${STAMP}" --local-only
  expect "the set does not open with a key it was not encrypted to" 1 "is not one this set is encrypted to"

  # ADR-0206: the host that wrote the set holds neither key. Its nightly
  # re-verify checks the header and the MANIFEST's sha256, and passes.
  vf_run "${ENV[@]}" SOPS_AGE_KEY_FILE="${VF_K3}" -- backup-volumes.sh --verify-only --set "${STAMP}" --local-only
  expect "a host with neither key re-verifies the set sealed" 0 "this host holds none of those keys"

  # A copy of the set, one byte changed. Without a key the MANIFEST's sha256
  # refuses it; with the sha256 made to agree, age's AEAD does.
  cp -a "${SET}" "${VF_REPO}/backups/volumes/20000101T000000Z"
  vf_flip "${VF_REPO}/backups/volumes/20000101T000000Z/grafana-data.tar.gz.age"
  vf_run "${ENV[@]}" SOPS_AGE_KEY_FILE="${VF_K3}" -- backup-volumes.sh --verify-only --set 20000101T000000Z --local-only
  expect "a flipped byte does not verify without a key" 1 "does not match the sha256 its MANIFEST recorded"
  flipped="$(sha256sum "${VF_REPO}/backups/volumes/20000101T000000Z/grafana-data.tar.gz.age" | awk '{ print $1 }')"
  sed -i "s/^\(grafana-data\t.*\t\)[0-9a-f]\{64\}\$/\1${flipped}/" "${VF_REPO}/backups/volumes/20000101T000000Z/MANIFEST"
  vf_run "${ENV[@]}" SOPS_AGE_KEY_FILE="${VF_K1}" -- backup-volumes.sh --verify-only --decrypt --set 20000101T000000Z --local-only
  expect "a flipped byte does not verify with a key" 1 "FAILED to decrypt or read"
  rm -rf "${VF_REPO}/backups/volumes/20000101T000000Z"

  # A set sealed to one key while its MANIFEST names two is not that set.
  cp -a "${SET}" "${VF_REPO}/backups/volumes/20000104T000000Z"
  sed -i "s/^recipient\t.*/recipient\t${VF_R1},${VF_R2},$(age-keygen -y "${VF_K3}")/" "${VF_REPO}/backups/volumes/20000104T000000Z/MANIFEST"
  vf_run "${ENV[@]}" SOPS_AGE_KEY_FILE="${VF_K3}" -- backup-volumes.sh --verify-only --set 20000104T000000Z --local-only
  expect "an archive sealed to fewer keys than its MANIFEST names fails" 1 "is sealed to 2 X25519 recipient(s); its set names 3"
  rm -rf "${VF_REPO}/backups/volumes/20000104T000000Z"

  # A set whose MANIFEST records no recipient is not called sealed.
  cp -a "${SET}" "${VF_REPO}/backups/volumes/20000105T000000Z"
  sed -i '/^recipient\t/d' "${VF_REPO}/backups/volumes/20000105T000000Z/MANIFEST"
  vf_run "${ENV[@]}" SOPS_AGE_KEY_FILE="${VF_K3}" -- backup-volumes.sh --verify-only --set 20000105T000000Z --local-only
  expect "a set whose MANIFEST records no recipient fails" 1 "its MANIFEST records no recipient"
  rm -rf "${VF_REPO}/backups/volumes/20000105T000000Z"

  # The monitoring host's own case: it writes a set with a key that is not a
  # recipient, and the plaintext is checked in-stream.
  vf_new_second
  vf_run "${ENV[@]}" COMPOSE_PROJECT_NAME="${VF_P}a" SOPS_AGE_KEY_FILE="${VF_K3}" -- backup-volumes.sh --local-only
  expect "backs up with a key that cannot open the set" 0 "verified grafana-data.tar.gz.age"
  check "  and says it did not decrypt it" "$(grep -c 'this host holds none of those keys' <<<"${OUT}")" 1
  STAMP="$(vf_newest_set)"
  SET="${VF_REPO}/backups/volumes/${STAMP}"

  # Another stack's set in the shared ${OUT_DIR}, the 2026-11-08 shape. The
  # refusal comes before ssh. If it ever stops doing that, the run would try
  # the .invalid target and fail with "cannot reach" instead. The real oracle
  # is never named.
  cp -a "${SET}" "${VF_REPO}/backups/volumes/20000102T000000Z"
  sed -i 's/^stack\t.*/stack\tsensitive/' "${VF_REPO}/backups/volumes/20000102T000000Z/MANIFEST"
  vf_run "${ENV[@]}" VOL_OFFHOST=selftest@offhost.invalid:backups/volumes/observability -- backup-volumes.sh --copy-only
  expect "refuses to copy a set whose MANIFEST names another stack" 1 "names stack 'sensitive', and this run copies observability's sets"
  check "  and names no other set" "$(grep -c 'names stack' <<<"${OUT}")" 1
  check "  and never reaches for the far side" "$(grep -c 'cannot reach' <<<"${OUT}")" 0
  vf_run "${ENV[@]}" SET_STACK=sensitive VOL_OFFHOST=selftest@offhost.invalid:backups/volumes/observability -- backup-volumes.sh --copy-only
  expect "  and a SET_STACK in the environment does not loosen a direct run" 1 "and this run copies observability's sets"
  rm -rf "${VF_REPO}/backups/volumes/20000102T000000Z"

  # The same check from a caller whose sets name another stack: backup-nas.sh
  # leaves STACK at observability and writes `stack media`. Its set must get
  # PAST the check, to the .invalid far side, and fail there.
  mkdir -p "${VF_REPO}/backups/nas"
  cp -a "${SET}" "${VF_REPO}/backups/nas/20000103T000000Z"
  sed -i 's/^stack\t.*/stack\tmedia/' "${VF_REPO}/backups/nas/20000103T000000Z/MANIFEST"
  vf_run NAS_OFFHOST=selftest@offhost.invalid:backups/nas TEXTFILE_DIR="${VF}/no-textfile" -- backup-nas.sh --copy-only
  expect "backup-nas.sh's media sets pass the stack check" 1 "cannot reach selftest@offhost.invalid"
  check "  and none is refused as another stack's" "$(grep -c 'names stack' <<<"${OUT}")" 0
  rm -rf "${VF_REPO}/backups/nas"

  # The copy through oracle's gate (ADR-0204), pinned as the real key is: an
  # ssh on PATH that hands the request to scripts/backup-gate.sh as sshd would.
  mkdir -p "${VF}/gate-bin" "${VF}/oracle"
  cat > "${VF}/gate-bin/ssh" <<SHIM
#!/usr/bin/env bash
SSH_ORIGINAL_COMMAND="\${*: -1}" SSH_CLIENT="10.0.99.20 1 22" exec bash "${REPO_ROOT}/scripts/backup-gate.sh" --root "${VF}/oracle" prometheus
SHIM
  chmod +x "${VF}/gate-bin/ssh"
  GATE_ENV=(PATH="${VF}/gate-bin:${PATH}" VOL_OFFHOST=atropos@gate.invalid:backups/volumes/observability)
  vf_run "${ENV[@]}" "${GATE_ENV[@]}" SOPS_AGE_KEY_FILE="${VF_K1}" -- backup-volumes.sh --copy-only
  expect "copies a set through the gate" 0 "copied ${STAMP}"
  check "  and the gate holds its MANIFEST" \
    "$(cmp -s "${SET}/MANIFEST" "${VF}/oracle/volumes/observability/${STAMP}/MANIFEST" && echo same)" same
  vf_run "${ENV[@]}" "${GATE_ENV[@]}" SOPS_AGE_KEY_FILE="${VF_K1}" -- backup-volumes.sh --copy-only
  expect "  and a second copy sends nothing" 0 "already has every complete set"
  vf_run "${ENV[@]}" "${GATE_ENV[@]}" SOPS_AGE_KEY_FILE="${VF_K1}" -- backup-volumes.sh --verify-only --set "${STAMP}"
  expect "  and the far side's hashes verify through it" 0 "${STAMP}"
  vf_run "${ENV[@]}" "${GATE_ENV[@]}" -- backup-volumes.sh --list
  expect "  and --list reads the far side through it" 0 "${STAMP}"$'\t'"complete"
  vf_run "${ENV[@]}" "${GATE_ENV[@]}" SOPS_AGE_KEY_FILE="${VF_K1}" -- backup-volumes.sh --prune
  expect "  and retention there is left to oracle" 0 "this key cannot delete there"
  check "  so the set is still there" "$(test -d "${VF}/oracle/volumes/observability/${STAMP}" && echo kept)" kept

  vf_volume "${VF_P}u" unmarked
  vf_new_second
  vf_run "${ENV[@]}" COMPOSE_PROJECT_NAME="${VF_P}u" SOPS_AGE_KEY_FILE="${VF_K3}" -- backup-volumes.sh --local-only
  expect "refuses an archive without the volume's sentinel, with no key to open it" 1 "grafana.db is not in the archive"
  check "  and writes no MANIFEST for it" "$(vf_newest_set)" "${STAMP}"

  vf_volume "${VF_P}f" foreign
  vf_new_second
  vf_run "${ENV[@]}" COMPOSE_PROJECT_NAME="${VF_P}f" SOPS_AGE_KEY_FILE="${VF_K3}" -- backup-volumes.sh --local-only
  expect "refuses an archive carrying another volume's sentinel, with no key to open it" 1 "carries the sentinel of"

  # `docker run -v` would create the volume empty; the inspect before it is
  # what keeps a wrong project name from writing a plausible empty archive.
  vf_run "${ENV[@]}" COMPOSE_PROJECT_NAME="${VF_P}missing" SOPS_AGE_KEY_FILE="${VF_K1}" -- backup-volumes.sh --local-only
  expect "refuses a project whose volume does not exist" 1 "no volume ${VF_P}missing_grafana-data"
  vf_exists "${VF_P}missing_grafana-data" && VF_VOLUMES+=("${VF_P}missing_grafana-data")
  check "  and does not create it" "$(vf_exists "${VF_P}missing_grafana-data" && echo created || echo absent)" absent

  sed -i 's/age1[0-9a-z]*/REPLACE_WITH_DESKTOP_02_AGE_PUBLIC_KEY/' "${VF_REPO}/.sops.yaml"
  vf_run "${ENV[@]}" COMPOSE_PROJECT_NAME="${VF_P}a" SOPS_AGE_KEY_FILE="${VF_K1}" -- backup-volumes.sh --local-only
  expect "refuses a backup rule that still holds a placeholder" 1 "still holds a placeholder"
  printf 'creation_rules: []\n' > "${VF_REPO}/.sops.yaml"
  vf_run "${ENV[@]}" COMPOSE_PROJECT_NAME="${VF_P}a" SOPS_AGE_KEY_FILE="${VF_K1}" -- backup-volumes.sh --local-only
  expect "refuses a stack with no recipients to encrypt to" 1 "no age recipients"

  exit "${fail}"
fi

STACK="${STACK:-observability}"
# The stack a set's MANIFEST must name before copy_offhost sends it
# (refuse_foreign_sets). Run directly, that is STACK. A caller whose sets name
# another stack sets SET_STACK before its source line: backup-nas.sh's sets
# name `media` while STACK stays at its default. The environment is read only
# when sourced, so a stray SET_STACK cannot loosen a direct run.
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  SET_STACK="${STACK}"
else
  SET_STACK="${SET_STACK:-${STACK}}"
fi
STACK_DIR="${REPO_ROOT}/stacks/${STACK}"
COMPOSE_FILE="${STACK_DIR}/compose.yaml"
OUT_DIR="${REPO_ROOT}/backups/volumes"
AGE_IDENTITY="${SOPS_AGE_KEY_FILE:-${HOME}/.config/sops/age/keys.txt}"
# --decrypt, or a caller that must read the plaintext (the drill, a restore):
# a set this run's key cannot open is a failure rather than "sealed".
REQUIRE_DECRYPT=0
KEEP="${KEEP:-7}"
STOP_TIMEOUT="${STOP_TIMEOUT:-60}"
VOL_OFFHOST="${VOL_OFFHOST:-atropos@10.0.99.30:backups/volumes/${STACK}}"

# BatchMode so a missing key, or an unknown host key, fails loudly instead of
# hanging a timer on a prompt.
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=10)

# An archive smaller than this cannot even be an age header around a gzip
# stream, so it is a truncated or empty FILE. It does not decide whether the
# VOLUME was empty. verify()'s entry count and sentinel decide that.
#
# This was 512, set between an empty volume (306 bytes) and the smallest real
# one (872) on the monitoring host. That line does not hold. Measured
# 2026-09-28, empty tar.gz vs paperless-media's three empty directories:
#
#   recipients   empty volume   ./documents/{originals,thumbnails}
#       1          306 bytes        371 bytes
#       2          404 bytes        469 bytes
#
# Each recipient adds about 100 bytes of header, so with a second recipient an
# EMPTY archive is larger than a real one with one. trinity's first backup
# refused paperless-media at 368 bytes, with its sentinel present, before any
# document had been consumed. Nothing is lost by the lower floor: an empty
# volume still fails on `entries <= 1`, and a wrong one on its sentinel.
MIN_BYTES=256

# The archives are age-encrypted, so this is defence in depth rather than the
# control. grafana-data is in here; it is cheap.
umask 077

red()   { printf '\033[0;31m%s\033[0m\n' "$*" >&2; }
green() { printf '\033[0;32m%s\033[0m\n' "$*"; }
info()  { printf '\033[0;34m--\033[0m %s\n' "$*"; }
warn()  { printf '\033[0;33mwarning:\033[0m %s\n' "$*" >&2; }
die()   { red "$*"; exit 1; }

need() { command -v "$1" >/dev/null 2>&1 || die "missing dependency: $1"; }

# ---------------------------------------------------------------------------
# Configuration checks — before any mode is dispatched, because KEEP reaches
# `rm -rf` here and VOL_OFFHOST names the far side's directory.
# ---------------------------------------------------------------------------

# STACK names the far-side directory, so it is remote command text.
[[ ${STACK} =~ ^[a-z][a-z0-9-]*$ ]] \
  || die "STACK may only contain lowercase letters, digits and -, got '${STACK}'"

# Rejected rather than clamped: a mistyped KEEP in an environment file is not a
# request to delete every set. Before this the local prune survived KEEP="" only
# because \${sets[@]:KEEP} is a bash error.
if ! [[ ${KEEP} =~ ^[0-9]+$ ]] || ((KEEP < 1)); then
  die "KEEP must be a positive integer, got '${KEEP}'"
fi

OFFHOST_TARGET="${VOL_OFFHOST%%:*}"
OFFHOST_DIR="${VOL_OFFHOST#*:}"
[[ ${VOL_OFFHOST} == *:* && -n ${OFFHOST_TARGET} && -n ${OFFHOST_DIR} ]] \
  || die "VOL_OFFHOST must be user@host:dir, got '${VOL_OFFHOST}'"
# The gate on oracle checks it again, but a stray quote or space in an
# operator-edited /etc/default/homelab-timers is better refused here, by name.
[[ ${OFFHOST_DIR} =~ ^[A-Za-z0-9._/-]+$ ]] \
  || die "VOL_OFFHOST directory may only contain letters, digits, . _ - and /, got '${OFFHOST_DIR}'"
[[ ${OFFHOST_DIR} != "/" && ${OFFHOST_DIR} != *..* ]] \
  || die "VOL_OFFHOST directory may not be / or contain '..', got '${OFFHOST_DIR}'"

# The recipients are the STACK's, read out of its encrypted secrets file by
# key-recipients.sh — the `sops:` metadata, which is fact, where .sops.yaml is
# policy; that script's header carries the argument. This used to take the
# first age1 key in .sops.yaml, whichever rule it sat in, which was right for
# exactly as long as the estate's was the only real key there. The day
# `make secrets-init STACK=sensitive` fills trinity's placeholder — which sits
# ABOVE the catch-all — the estate's weekly backup would have been encrypted
# to trinity's key, one this host does not hold, and failed at its own verify
# step after stopping the stack for nothing. And on trinity the same line
# picked the estate's key, so the tier's backups could never have been opened
# where they were made (#131).
#
# EVERY recipient of the file, not the first. A volume archive holds what the
# secrets file holds — grafana-data carries the admin password hash and every
# datasource credential; vaultwarden-data is the vault — so whoever can open
# the one is exactly who should be able to open the other. For the estate that
# is ADR-0024's second recipient; for the sensitive tier it is the recipient
# ADR-0023 requires of the off-estate copy, "the key that opens it cannot be
# the one only the operator holds". One --recipient each to age; the manifest
# records them comma-separated.
#
# Called on the main path only, after the mode dispatch: --inventory, --list
# and --verify-only need no recipient and must keep working on a host whose
# secrets file is not yet there.
#
# EXCEPT ON THIS HOST, since ADR-0206. The estate's sets, and the NAS and wiki
# sets written beside them, are encrypted to the .sops.yaml rule for backups
# (the operator's key on desktop-02 and the medium's), and not to the key in
# ~/.config/sops/age/keys.txt here. That key decrypts this stack's secrets,
# which it must; it no longer also decrypts every copy of the router, the NAS
# and the wiki. trinity's sensitive sets keep trinity's two: ADR-0206 is about
# prometheus.
recipients() {
  case "${STACK}" in
    sensitive) "${REPO_ROOT}/scripts/key-recipients.sh" --list --stack "${STACK}" ;;
    *)         "${REPO_ROOT}/scripts/key-recipients.sh" --list --backups ;;
  esac
}

human() { numfmt --to=iec --suffix=B "$1" 2>/dev/null || printf '%sB' "$1"; }

# ---------------------------------------------------------------------------
# Inventory
#
# The volume list is DERIVED, not written down. alloy-data was missing from the
# old recipe precisely because the list was hardcoded; adding a fifth entry
# would have fixed today's symptom and left the mechanism in place. Text
# parsing rather than PyYAML or `docker compose config`, for the reasons in the
# header of scripts/image-for.sh: this must work before either is guaranteed
# present, and needs no .env for the ${VAR:?} guards.
#
# A named volume is discriminated from a bind mount by its source not starting
# with . or / — which is what compose itself uses.
# ---------------------------------------------------------------------------

# Volume -> the one entry that proves an archive holds THAT volume.
#
# This is the analogue of backup-firewall.sh's `<pfsense>` grep, and it carries
# more weight than it looks: `age -r` has no associated data, so
# loki-data.tar.gz.age and prometheus-data.tar.gz.age are interchangeable as far
# as age is concerned. The sentinel is the only thing binding a filename to its
# content, so it has to discriminate rather than merely be present.
#
# ./wal is deliberately NOT the sentinel for Prometheus or Loki even though it
# is the most reliably present entry in both — both have it, so a crossed
# mapping, the exact failure this exists to catch, would sail through.
#
# The table is the union across stacks; load_inventory() takes the entries the
# selected compose file declares. A nested path is as good a sentinel as a
# top-level one — the match is the whole listing line — and the two Caddy
# volumes need that: both hold a single `./caddy` directory, so a top-level
# entry would be the crossed mapping this exists to catch, present in both.
#
# A sentinel must also be unique across the union — load_inventory() refuses
# the table if two volumes share one — but it MAY coincide with an entry some
# other volume legitimately carries, and one does: paperless-data's ./index is
# Loki's index directory, listed under loki-data in COMPANIONS below. From
# 2026-09-13, the first weekly run after #133's table reached the host, every
# Loki archive — five sets that had verified clean the day before — was refused
# as "a paperless-data backup", and no manifest was written since (#468).
# verify() now reads a foreign sentinel that is one of the volume's own
# companions as evidence only when the volume's own sentinel is ALSO missing,
# which is what a mislabelled archive looks like and what a real Loki volume
# never does.
#
# The sensitive tier's (STACK=sensitive) were read off the volumes after a
# boot of the pinned images, not guessed — and this table is the reason a
# stack backup on trinity works at all: load_inventory() below dies on the
# first declared volume with no entry here, and the foundation's three had
# none until Vaultwarden (#131) and Paperless-ngx (#133) each needed the
# mechanism on the same day. Caddy writes ./caddy/instance.uuid to /data and
# ./caddy/autosave.json to /config on every start, admin API or not. step-ca's
# is the one entry here written from construction rather than a boot: the
# image's entrypoint refuses to start without config/ca.json, so a
# step-ca-data that lacks it is a volume that never held a CA. Vaultwarden
# creates ./db.sqlite3 and ./rsa_key.pem on first start (read off a boot of
# the pinned image on 2026-09-09; the WAL beside the database is where a
# stopped container's last writes sit, see COMPANIONS). Home Assistant writes
# ./.HA_VERSION at the top of /config on every start (read off a boot of the
# pinned image on 2026-09-10; the volume also carries .storage/ and the
# recorder's home-assistant_v2.db, and the bind-mounted configuration.yaml
# appears in it as an empty placeholder). AdGuard's ./data/sessions.db is
# there ten seconds into a first start, beside stats.db and the filters
# directory (read off a boot of the pinned image on 2026-09-10, ports
# unpublished). Immich's Postgres (17, mounted at .../data) has ./PG_VERSION
# at the top, where Paperless's 18 nests it under ./18/docker; its model cache
# gains ./huggingface — huggingface_hub's own store — on the first fetch of
# either model, beside ./clip or ./facial-recognition (one CLIP text model
# fetched into the pinned image on 2026-09-10). Before that fetch the cache is
# EMPTY, and an empty archive is fatal in verify() by design — which is why
# the cache is not archived at all: DISPOSABLE, below. Paperless:
# paperless-data holds the Tantivy index the container rebuilds at every
# start, so ./index is there from the first boot; paperless-media is
# ./documents/{originals,archive,thumbnails} from the first consume and
# ./documents alone before it; Postgres 18 lays its cluster out one level down
# as ./18/docker, so the sentinel carries the major and a bump to 19 has to
# move it here — loudly, since the script refuses to write an archive it
# cannot verify; and Valkey's ./dump.rdb is written by `--save 60 1` and again
# on the SIGTERM a quiesce sends, which is the case that was checked.
# Miniflux's Postgres is the same image, so compose.yaml gives it
# PGDATA=.../18/miniflux: with the image's default the two volumes carried
# the same ./18/docker/PG_VERSION, check_sentinel_table() refused the whole
# run, and a crossed mapping between them could not have been seen anyway.
#
# Actual's (actual-data, #142) was read off a boot of the pinned image on
# 2026-09-29, read-only as 1001: ./server-files/account.sqlite and an empty
# ./user-files exist before the listener answers, with ./.migrate beside them.
# account.sqlite holds the password hash and the sessions. A budget is a
# ./user-files/file-<id>.blob, written by its first upload (measured with a
# 20 MiB one), and a group-<id>.sqlite of its sync messages beside it, whose
# name is read from the source rather than seen. account.sqlite is in rollback-journal mode, not WAL
# (header bytes 18-19 read 1 1), so there is no -wal to list, for
# Audiobookshelf's reason below. The budgets are the record; the account
# file is only how to reach them, and seed-actual-password.sh re-creates it
# on an empty volume.
#
# Wealthfolio's (wealthfolio-data, #2059) was read off a boot of the pinned
# image on 2026-12-04, read-only as 1000: ./profiles.json and ./profiles.lock
# exist before the listener answers, and ./profiles/<id>/app.db, with its -wal
# and -shm, appears on the first signed-in request. profiles.json names the
# profiles and is the sentinel because it is there from the first start. The
# databases are encrypted under WEALTHFOLIO_SECRET_KEY (ADR-0177 §4), so an
# archive of them is checked here by its files, and opened only with that key.
#
# Jellyfin's (jellyfin-config) is the one entry here that no compose file on
# this host declares: it is an ARCHIVE name, consumed by scripts/backup-nas.sh,
# which sources this file for the tables and verify() and pulls the directory
# off smaug over ssh (ADR-0045). Read off a boot of the pinned image on
# 2026-09-19: ./data/jellyfin.db is created about thirty seconds into a first
# start, when the migration service seeds it — a listing taken at twenty
# seconds shows ./data holding only its .jellyfin-data marker — and the log
# names the path outright ("Data Source=/config/data/jellyfin.db"). The WAL
# beside it is where the writes are, as with Vaultwarden: 1.6 MB in
# jellyfin.db-wal against 12 KB in jellyfin.db while running, and a clean stop
# checkpoints it into a 536 KB main file with no -wal at all. A ZFS snapshot
# taken while Jellyfin runs carries all three files (db, -wal, -shm) at one
# instant, which is what makes reading one consistent; see COMPANIONS.
#
# Audiobookshelf's (audiobookshelf-state) is the second such archive name, and
# the one directory holds both of its bind mounts, config/ and metadata/
# (ADR-0050). Read off a boot of the pinned image on 2026-09-22, read-only as
# 65534: ./config/absdatabase.sqlite exists before the listener answers, with
# ./config/migrations beside it; ./metadata/items/<id>/metadata.json appears
# on the first scan and ./metadata/logs on the first boot. The database is in
# rollback-journal mode, not WAL (`PRAGMA journal_mode` reads `delete`), so
# there is no -wal to list: a hot -journal is only ever present mid-write, and
# a snapshot that caught one carries it at the same instant as the database.
#
# Navidrome's (navidrome-data) is the third (#141). Read off a boot of the
# pinned image on 2026-09-22 as uid 65534 with ND_PLUGINS_ENABLED=false:
# ./navidrome.db exists within a second of start, before the first scan
# finishes, with a 4 MB -wal and a -shm beside it, and ./artwork appears as
# the scanner extracts covers. Nothing else is written there — the cache is a
# tmpfs on ND_CACHEFOLDER.
#
# Memos' (memos-data, #145) is the sensitive tier's fourth SQLite, read off a
# boot of the pinned image on 2026-09-29 as uid 10001: ./memos_prod.db exists
# before the port opens, 4 KB, with the schema and every later write in a
# -wal beside it until a checkpoint. A clean stop checkpoints: read after
# `docker stop`, the main file held the account and the -wal was empty.
#
# Mealie's (mealie-data, #146) was read off a boot of the pinned image on
# 2026-09-29, as capless root and read-only: ./mealie.db exists before the
# listener answers, with ./.secret and ./.session_secret beside it — the keys
# that sign its tokens, generated on first start, so a restore without them
# logs everyone out. ./recipes/<id>/ appears on the first import. The
# database is in rollback-journal mode, as Audiobookshelf's is, so there is
# no -wal to list. ./backups is where Mealie's own exports would go; nothing
# schedules one, and none is made.
#
# linkding's (linkding-data, #144) is the sixth SQLite here. Read off two boots
# of the pinned image on 2026-09-29 under its compose hardening: bootstrap.sh
# switches db.sqlite3 to WAL before the first request, so a -wal and a -shm sit
# beside it from the first start, and secretkey.txt signs every session — a
# restore without it logs everyone out, as Vaultwarden's rsa_key.pem does.
# favicons and previews stay empty with background tasks off.
#
# Its sentinel is ./secretkey.txt, NOT ./db.sqlite3: that is Vaultwarden's, and
# load_inventory() refused the table the day linkding joined it (#731), which
# stops every sensitive backup before anything is archived. The volume cannot
# take a nested path the way miniflux-db-data did (#734): /etc/linkding holds
# the application, so the volume can only be mounted at data/ itself. So the
# two share an entry and differ in their sentinels, the way loki-data and
# paperless-data share ./index (#468): ./db.sqlite3 is in linkding's
# COMPANIONS, which makes Vaultwarden's sentinel in a linkding archive a soft
# hit, excused only while ./secretkey.txt is present too. A crossed mapping is
# still caught both ways: a vault archive lacks secretkey.txt, and a linkding
# archive under the vault's name carries a sentinel the vault does not list.
# Read off the pinned 1.47.0 image on 2026-09-29, booted with its compose
# hardening: secretkey.txt is written before the first healthy check, and was
# byte-identical after a second start and a clean stop. No volume on trinity
# carries one at its top level.
#
# Immich's library (immich-library, #132) is the other ARCHIVE name no compose
# file declares, and the one on trinity: the originals are a bind mount on the
# USB disk, so scripts/backup-library.sh sources this file for the table and
# verify() and tars the directory itself, stopping nothing (ADR-0064). Every
# folder Immich mounts carries a .immich marker the server writes at start and
# refuses to boot without; read off trinity's library on 2026-09-29, six of
# them, each 13 bytes. ./library/.immich is the sentinel because the set is
# read from the library's root, and no volume here has a ./library at all.
#
# wiki-db (#251) is the third ARCHIVE name, and the first that is not a
# directory at all: scripts/backup-wiki.sh pulls `pg_dump -Ft` off oracle,
# and a pg_dump tar is a flat listing with no ./ prefix. toc.dat is its table
# of contents, present in every dump pg_restore can read; restore.sql is
# written beside it by every pg_dump since 8.x. Read off a dump of the running
# 17.6 on 2026-09-30. No volume archive here carries a top-level toc.dat.
#
# speedtest-data (#914) is speedtest-tracker's /config: the SQLite database
# with every result and the app's settings, including the Prometheus switch
# the scrape depends on. Read off a first boot of the pinned 1.15.0 on
# 2026-10-05: database.sqlite, .migrations, keys, log, nginx, php and www at
# the top level. database.sqlite is created by the first boot's migrations and
# no other volume carries one. keys/ holds only the mount points of the
# read-only leaf; the leaf itself lives in certificates/ and is not archived.
declare -A SENTINEL=(
  [prometheus-data]="./chunks_head"
  [loki-data]="./chunks"
  [grafana-data]="./grafana.db"
  [alertmanager-data]="./nflog"
  [alloy-data]="./alloy_seed.json"
  [caddy-data]="./caddy/instance.uuid"
  [caddy-config]="./caddy/autosave.json"
  [step-ca-data]="./config/ca.json"
  [vaultwarden-data]="./db.sqlite3"
  [memos-data]="./memos_prod.db"
  [home-assistant-config]="./.HA_VERSION"
  # DISPOSABLE, so never archived (ADR-0055). The row stays: listing_verdict
  # reads every sentinel, so AdGuard's files inside another archive are named.
  [adguard-work]="./data/sessions.db"
  [immich-db]="./PG_VERSION"
  [paperless-data]="./index"
  [paperless-media]="./documents"
  [paperless-db-data]="./18/docker/PG_VERSION"
  [paperless-broker-data]="./dump.rdb"
  [miniflux-db-data]="./18/miniflux/PG_VERSION"
  [jellyfin-config]="./data/jellyfin.db"
  [audiobookshelf-state]="./config/absdatabase.sqlite"
  [navidrome-data]="./navidrome.db"
  [mealie-data]="./mealie.db"
  [linkding-data]="./secretkey.txt"
  [actual-data]="./server-files/account.sqlite"
  [wealthfolio-data]="./profiles.json"
  [immich-library]="./library/.immich"
  [wiki-db]="toc.dat"
  [speedtest-data]="./database.sqlite"
)

# Reported when absent, never fatal. These cover the fresh-volume case, where
# the discriminating entry above may not exist yet.
#
# rsa_key.pem signs every Vaultwarden session token: a restore without it
# logs every client out, which is not data loss but is worth seeing in the
# verify line. attachments, sends and icon_cache appear on first use. The WAL
# is listed because it is where the last writes ARE: measured on the pinned
# image, a `docker stop` leaves a 12 KB db.sqlite3-wal holding the account
# registered a minute earlier, and db.sqlite3 read on its own shows no such
# user. The quiesced archive carries all three files, so a restore is
# consistent; a check that copies the main file alone is not.
#
# Memos is the same shape: while it runs, its fresh database is a 4 KB header
# and the account and the first notes live only in memos_prod.db-wal. A clean
# stop folds them back; a killed one leaves them there, which is why it is
# listed. ./assets is where every attachment goes, and appears on the first
# upload.
declare -A COMPANIONS=(
  [prometheus-data]="./wal ./lock ./queries.active"
  [loki-data]="./wal ./index ./compactor"
  [grafana-data]="./plugins ./dashboards ./png"
  [alertmanager-data]="./silences"
  [alloy-data]="./remotecfg"
  [caddy-data]="./caddy/locks ./caddy/last_clean.json"
  [caddy-config]=""
  [step-ca-data]="./certs ./secrets ./db"
  [vaultwarden-data]="./rsa_key.pem ./db.sqlite3-wal ./attachments ./sends ./icon_cache"
  [memos-data]="./memos_prod.db-wal ./assets"
  [home-assistant-config]="./.storage ./home-assistant_v2.db"
  # Read only while adguard-work is archived, which it is not (DISPOSABLE).
  [adguard-work]="./data/stats.db ./data/filters"
  [immich-db]="./base ./pg_wal ./postgresql.conf"
  [paperless-data]="./log ./celerybeat-schedule.db"
  [paperless-media]="./documents/originals ./documents/archive ./documents/thumbnails"
  [paperless-db-data]="./18/docker/base ./18/docker/pg_wal"
  [paperless-broker-data]=""
  [miniflux-db-data]="./18/miniflux/base ./18/miniflux/pg_wal"
  [jellyfin-config]="./data/jellyfin.db-wal ./config/system.xml ./metadata ./plugins"
  [audiobookshelf-state]="./config/migrations ./metadata/items ./metadata/logs"
  [navidrome-data]="./navidrome.db-wal ./artwork"
  [mealie-data]="./.secret ./.session_secret ./recipes ./users"
  [linkding-data]="./db.sqlite3 ./db.sqlite3-wal"
  [actual-data]="./user-files ./.migrate"
  [wealthfolio-data]="./profiles"
  [immich-library]="./upload/.immich ./profile/.immich ./backups/.immich ./thumbs/.immich ./encoded-video/.immich"
  [wiki-db]="restore.sql"
  [speedtest-data]="./.migrations ./nginx ./php"
)

# Volumes archived by NOTHING, each with the reason — the third table, and
# the only way a declared volume leaves a set without the run failing. A
# cache the service re-fetches on first use is not data: archiving Immich's
# model cache would add a gigabyte of downloadable weights to every set and,
# worse, fail the run on a host where the models have not been fetched yet,
# because an empty archive is refused above and rightly so. Listed by name so
# the omission is a decision recorded here rather than a volume that fell
# through; a volume in neither this table nor SENTINEL is still fatal (#131).
#
# jellyfin-cache is here for the same reason and one more: stacks/media runs
# on smaug, where this script does not, so the entry exists to make
# `STACK=media backup-volumes.sh --inventory` say the true thing — nothing in
# that file is this script's to archive — instead of dying over a sentinel.
# What IS archived from that host is backup-nas.sh's, and it is bind mounts
# on erebor/apps rather than volumes, which is why none of jellyfin-config,
# audiobookshelf-state and navidrome-data is declared there at all (ADR-0045,
# ADR-0050). Navidrome's cache is a tmpfs, so it needs no entry here.
# adguard-work joined 2026-09-28, for a reason the other two do not have:
# archiving it meant stopping AdGuard, and since that day AdGuard is the only
# forwarder behind morpheus's resolver. trinity's first backup took DNS away
# from the whole house for about two minutes. The volume holds blocklists
# AdGuard downloads again, statistics, UI sessions and a query log that
# restore-the-sensitive-tier.md already says to protect rather than restore.
# Its settings are adguard/AdGuardHome.yaml, in git. Not archiving it is
# what takes AdGuard off the stop list: SERVICES is derived from the volumes
# that ARE archived.
# ntfy-data (#136) holds two SQLite files and neither is a record. user.db is
# re-provisioned from NTFY_AUTH_* on every start — measured on the pinned
# image: a rotated token and a changed hash each replaced the stored one after
# a restart — and cache.db is at most twelve hours of notifications already
# delivered. ADR-0023 classes ntfy as Unclassed for the same reason. Skipping
# it also keeps ntfy running through a backup, which is when a failed backup
# would want to page.
# stirling-pdf-configs (#143) holds no document, by ADR-0063's design: they
# live on a tmpfs and never reach a volume. What it does hold is rebuilt on an
# empty volume. The admin comes back from STIRLING_ADMIN_PASSWORD, the settings
# are the environment's, and the keys it generates sign sessions and encrypt
# integrations this deployment does not use. A rebuild costs the admin's TOTP
# enrolment and any account added in the UI since, which is a re-enrolment,
# not a record lost. The nightly SQL dump Stirling writes into the same volume
# is left out for the same reason.
# ring-mqtt-data (ADR-0104) holds ring-mqtt's state file, whose one thing of
# value is Ring's refresh token, and Ring rotates that token as it is used. A
# copy from last night is usually already spent, and restoring it would put a
# live credential back for nothing. A rebuild is one sign-in with 2FA:
# docs/runbooks/connect-the-ring-alarm.md.
declare -A DISPOSABLE=(
  [immich-model-cache]="a model cache immich-machine-learning re-downloads on first use"
  [adguard-work]="blocklists, stats and a query log AdGuard rebuilds; archiving it would stop the house's only DNS forwarder"
  [ntfy-data]="users re-provisioned from SOPS on every start, and twelve hours of notifications already delivered"
  [stirling-pdf-configs]="an admin rebuilt from SOPS and settings from the environment; documents are never on it"
  [ring-mqtt-data]="a Ring refresh token Ring rotates in use; a rebuild is one sign-in from the runbook"
  [jellyfin-cache]="transcode scratch and image caches Jellyfin regenerates on demand"
)

VOLUMES=()
SERVICES=()
declare -A VOL_SERVICE=()
declare -A VOL_MOUNT=()
PROJECT=""

parse_compose() {
  awk '
    /^services:/     { in_services = 1; in_volumes = 0; next }
    /^volumes:/      { in_services = 0; in_volumes = 1; next }
    /^[^[:space:]#]/ { in_services = 0; in_volumes = 0 }

    /^name:/ && !printed_name { printf "project\t%s\n", $2; printed_name = 1 }

    in_volumes && /^  [A-Za-z0-9_.-]+:/ {
      n = $0; sub(/^  /, "", n); sub(/:.*/, "", n)
      printf "declared\t%s\n", n
      next
    }

    in_services && /^  [A-Za-z0-9_.-]+:/ {
      s = $0; sub(/^  /, "", s); sub(/:.*/, "", s)
      svc = s; inlist = 0
      next
    }
    in_services && /^    volumes:[[:space:]]*$/ { inlist = 1; next }
    in_services && /^    [A-Za-z_<]/           { inlist = 0 }
    in_services && inlist && /^      - / {
      # A bind mount is a host path, and one spelled as a variable is still
      # one: stacks/media names every host path through .env, and a source
      # like ${X:?}/config would otherwise split on its own colon into a
      # "volume" called ${X that two mounts share (#140).
      if ($2 ~ /^[.\/$]/) next
      split($2, p, ":")
      if (p[1] == "" || p[2] == "") next
      printf "mount\t%s\t%s\t%s\n", p[1], svc, p[2]
    }
  ' "${COMPOSE_FILE}"
}

# Two volumes sharing a sentinel is the one thing verify() cannot recover from:
# owner[] keeps whichever came last, so one of the two would always read as the
# other's archive. Refused at load, before any volume is stopped, for the same
# reason a missing sentinel is — a named error beats an archive nothing can
# verify. A sentinel that merely appears among another volume's COMPANIONS is
# allowed, and verify() says how it is treated (#468).
check_sentinel_table() {
  local v w
  for v in "${!SENTINEL[@]}"; do
    for w in "${!SENTINEL[@]}"; do
      if [[ ${v} < ${w} && ${SENTINEL[$v]} == "${SENTINEL[$w]}" ]]; then
        die "${v} and ${w} share the sentinel ${SENTINEL[$v]} in $(basename "$0") — verify() could not tell their archives apart; give one of them a nested path"
      fi
    done
  done
}

load_inventory() {
  [[ -f ${COMPOSE_FILE} ]] || die "no compose file at ${COMPOSE_FILE}"
  check_sentinel_table

  local -a declared=()
  local kind a b c
  while IFS=$'\t' read -r kind a b c; do
    case "${kind}" in
      project)  PROJECT="${a}" ;;
      declared) declared+=("${a}") ;;
      mount)
        [[ -z ${VOL_SERVICE[$a]:-} ]] \
          || die "volume ${a} is mounted by both ${VOL_SERVICE[$a]} and ${b} — this script cannot say which service to stop"
        VOL_SERVICE["${a}"]="${b}"
        VOL_MOUNT["${a}"]="${c}"
        ;;
    esac
  done < <(parse_compose)

  # The project name is what prefixes the volumes, and it is NOT $STACK. STACK
  # is a directory name; this host still carries orphan prometheus_grafana-data
  # and prometheus_loki-data volumes from when the two diverged.
  #
  # COMPOSE_PROJECT_NAME wins over the file's name: key, because that is the
  # order docker compose itself resolves them in. Getting this backwards would
  # archive one project's volumes while compose ran another's — and the restore
  # would then overwrite the wrong ones. It is also what makes a rehearsal
  # possible: COMPOSE_PROJECT_NAME=restoretest restores a set into a scratch
  # stack instead of over the live one. See docs/runbooks/restore-the-stack.md.
  PROJECT="${COMPOSE_PROJECT_NAME:-${PROJECT}}"
  [[ -n ${PROJECT} ]] || die "no top-level name: in ${COMPOSE_FILE} — cannot derive the volume prefix"
  ((${#declared[@]} > 0)) || die "no named volumes declared in ${COMPOSE_FILE}"

  local v
  for v in "${declared[@]}"; do
    # A volume nothing mounts is a volume this script cannot attribute, and a
    # volume it cannot attribute is one it would silently skip. That is exactly
    # how alloy-data went missing.
    [[ -n ${VOL_SERVICE[$v]:-} ]] \
      || die "volume ${v} is declared in ${COMPOSE_FILE} but no service mounts it — refusing to run"
    # To stderr: --inventory's stdout is a table restore-volumes.sh parses.
    if [[ -n ${DISPOSABLE[$v]:-} ]]; then
      printf '\033[0;34m--\033[0m not archiving %s: %s\n' "${v}" "${DISPOSABLE[$v]}" >&2
      continue
    fi
    # Derivation solves one inventory; the sentinel table is a second one.
    # Making its absence fatal means adding a sixth volume produces a named
    # error rather than an archive nothing can verify.
    [[ -n ${SENTINEL[$v]:-} ]] \
      || die "no sentinel defined for ${v} in $(basename "$0") — add one; this script will not write a backup it cannot verify"
    VOLUMES+=("${v}")
  done

  ((${#VOLUMES[@]} > 0)) || die "every volume ${COMPOSE_FILE} declares is listed as disposable — nothing to archive"

  # The services stopped are the owners of what is ARCHIVED, not of every
  # mount: immich-machine-learning owns only a cache nobody is copying, and
  # quiescing it would cost the tier its search for the length of the run.
  mapfile -t SERVICES < <(for v in "${VOLUMES[@]}"; do printf '%s\n' "${VOL_SERVICE[$v]}"; done | sort -u)
}

print_inventory() {
  local v
  for v in "${VOLUMES[@]}"; do
    printf '%s\t%s\t%s\n' "${v}" "${VOL_SERVICE[$v]}" "${VOL_MOUNT[$v]}"
  done
}

# ---------------------------------------------------------------------------
# Sets
# ---------------------------------------------------------------------------

# A set is complete when its MANIFEST exists; the manifest is written last.
# Sorted by name, not mtime — mtime can be touched, and the stamp is UTC
# ISO-8601 basic form, so a name sort IS a chronological sort. A byte sort
# (LC_ALL=C), so restore-volumes.sh's `.pre-restore-<STAMP>` snapshot, which has
# a MANIFEST too, sorts below every stamp: in a glibc locale the '.' is ignored
# and `pre…` sorts above them, and the snapshot would be the newest set.
complete_sets() {
  find "${OUT_DIR}" -mindepth 2 -maxdepth 2 -name MANIFEST -printf '%h\n' 2>/dev/null | LC_ALL=C sort -r
}

all_sets() {
  find "${OUT_DIR}" -mindepth 1 -maxdepth 1 -type d -name '2*' -printf '%p\n' 2>/dev/null | sort -r
}

newest_complete() { complete_sets | head -1; }

manifest_field() {
  awk -F'\t' -v k="$2" '$1 == k { print $2; exit }' "$1/MANIFEST" 2>/dev/null
}

newest_quiesced() {
  local d
  while read -r d; do
    [[ -n ${d} ]] || continue
    [[ "$(manifest_field "${d}" mode)" == quiesced ]] && { printf '%s\n' "${d}"; return 0; }
  done < <(complete_sets)
  return 0
}

list_sets() {
  local d state mode count n=0
  if [[ ! -d ${OUT_DIR} ]] || [[ -z "$(all_sets)" ]]; then
    info "no sets in ${OUT_DIR}"
    return 0
  fi
  while read -r d; do
    [[ -n ${d} ]] || continue
    if [[ -f ${d}/MANIFEST ]]; then
      state=complete
      mode="$(manifest_field "${d}" mode)"
      # A complete set whose manifest will not parse is not a proven-quiesced
      # set. Say so rather than printing a blank column.
      [[ -n ${mode} ]] || mode=unreadable
    else
      state=INCOMPLETE
      mode=unknown
    fi
    count=$(find "${d}" -maxdepth 1 -name '*.tar.gz.age' | wc -l)
    printf '%s\t%s\t%s\t%s archive(s)\n' "$(basename "${d}")" "${state}" "${mode}" "${count}"
    n=$((n + 1))
  done < <(all_sets)
  info "${n} set(s), keeping ${KEEP}"
}

# The volumes a MANIFEST lists, and the sha256 it recorded for one of them.
# The five-field rows are the volume table; everything else is two fields.
manifest_volumes() { awk -F'\t' 'NF == 5 && $1 !~ /^#/ { print $1 }' "$1/MANIFEST" 2>/dev/null; }
manifest_sha()     { awk -F'\t' -v v="$2" 'NF == 5 && $1 == v { print $5; exit }' "$1/MANIFEST" 2>/dev/null; }
manifest_bytes()   { awk -F'\t' 'NF == 5 && $1 !~ /^#/ { s += $4 } END { print s + 0 }' "$1/MANIFEST" 2>/dev/null; }

# ---------------------------------------------------------------------------
# The far side — see WHAT MAY BE SENT TO THE FAR SIDE in the header.
#
# Nothing here needs more than sshd and homelab-backup-gate on the target: no
# rsync, no agent, no key. The gate's put streams each file into a .part name
# and renames it, and a set's MANIFEST goes last, so a copy that dies
# mid-transfer leaves a directory with no MANIFEST — INCOMPLETE, by the same
# rule as here — and never a plausible-looking set that is short.
# ---------------------------------------------------------------------------

# stdin closed by default so a command that does not stream cannot eat the
# caller's. The copy is the one that streams, and says so.
remote()       { "${SSH[@]}" "${OFFHOST_TARGET}" "$@" </dev/null; }
remote_stdin() { "${SSH[@]}" "${OFFHOST_TARGET}" "$@"; }

# The two predicates every name passes before it is sent to the gate as an
# argument. Stamps are what this script writes (date -u +%Y%m%dT%H%M%SZ);
# volume names come from compose.yaml, not from this file.
is_stamp()       { [[ $1 =~ ^[0-9]{8}T[0-9]{6}Z$ ]]; }
is_volume_name() { [[ $1 =~ ^[A-Za-z0-9._-]+$ ]]; }

# Everything known about the far side, in two round trips, into three arrays:
# the stamp-named directories (newest first), those of them that hold a
# MANIFEST (newest first), and the top-level names that are not stamps —
# counted and reported, never touched. Returns non-zero only when the host
# could not be asked; an empty directory and a missing one are the same
# finding. The MANIFEST probe is the gate's `manifests` verb, which names each
# stamp explicitly and answers with S/MANIFEST for each set that has one.
REMOTE_STAMPS=()
REMOTE_COMPLETE=()
REMOTE_STRAYS=()
read_remote() {
  local out cmd s
  REMOTE_STAMPS=(); REMOTE_COMPLETE=(); REMOTE_STRAYS=()
  out="$(remote "homelab-backup-gate list ${OFFHOST_DIR}")" || return 1
  while IFS= read -r s; do
    [[ -n ${s} ]] || continue
    if is_stamp "${s}"; then REMOTE_STAMPS+=("${s}"); else REMOTE_STRAYS+=("${s}"); fi
  done < <(sort -r <<<"${out}")
  ((${#REMOTE_STAMPS[@]})) || return 0
  cmd="homelab-backup-gate manifests ${OFFHOST_DIR}"
  for s in "${REMOTE_STAMPS[@]}"; do cmd+=" ${s}"; done
  out="$(remote "${cmd}")" || return 1
  while IFS= read -r s; do
    [[ ${s} == */MANIFEST ]] || continue
    s="${s%/MANIFEST}"
    is_stamp "${s}" && REMOTE_COMPLETE+=("${s}")
  done < <(sort -r <<<"${out}")
  return 0
}

remote_has_complete() {
  local s
  for s in "${REMOTE_COMPLETE[@]}"; do [[ ${s} == "$1" ]] && return 0; done
  return 1
}


# The proof that a copy is a backup: the far side hashes what it holds and the
# hashes must equal the MANIFEST's column, which was computed on the ciphertext
# whose plaintext was listed in-stream (and decrypted where the run holds a
# key). One round trip for every archive of every set
# named — one handshake on that CPU instead of one per file. stdout is kept
# whatever the exit status: sha256sum reports a missing name and hashes the
# rest, so a partial answer is the finding, and only ssh's own 255 means the
# host could not be asked. Honours --only, like verify_set.
verify_remote_archives() {
  local -a dirs=("$@") names=() want=()
  local d stamp vol sha n out rc failed=0
  local -A expect=() got=()
  for d in "${dirs[@]}"; do
    stamp="$(basename "${d}")"
    is_stamp "${stamp}" || { red "refusing to check a set with an unexpected name: ${stamp}"; return 1; }
    if ((${#ONLY_VOLUMES[@]})); then want=("${ONLY_VOLUMES[@]}"); else mapfile -t want < <(manifest_volumes "${d}"); fi
    ((${#want[@]})) || { red "${stamp}: the MANIFEST lists no volumes"; failed=1; continue; }
    for vol in "${want[@]}"; do
      is_volume_name "${vol}" || { red "refusing to send an unexpected volume name: ${vol}"; return 1; }
      sha="$(manifest_sha "${d}" "${vol}")"
      [[ -n ${sha} ]] || { red "${stamp}: no sha256 for ${vol} in the MANIFEST"; failed=1; continue; }
      n="${stamp}/${vol}.tar.gz.age"
      expect["${n}"]="${sha}"
      names+=("${n}")
    done
  done
  ((${#names[@]})) || return "${failed}"

  local cmd="homelab-backup-gate sha256 ${OFFHOST_DIR}"
  for n in "${names[@]}"; do cmd+=" ${n}"; done
  rc=0
  out="$(remote "${cmd}")" || rc=$?
  ((rc != 255)) || { red "cannot reach ${OFFHOST_TARGET}"; return 1; }
  while read -r sha n; do
    [[ -n ${n} ]] && got["${n}"]="${sha}"
  done <<<"${out}"
  for n in "${names[@]}"; do
    if [[ -z ${got[${n}]:-} ]]; then
      red "${OFFHOST_TARGET}:${OFFHOST_DIR}/${n} is missing"
      failed=1
    elif [[ ${got[${n}]} != "${expect[${n}]}" ]]; then
      red "${OFFHOST_TARGET}:${OFFHOST_DIR}/${n} differs from the local copy (sha256 ${got[${n}]:0:12}… there, ${expect[${n}]:0:12}… in the MANIFEST)"
      failed=1
    fi
  done
  return "${failed}"
}

# Small, so this one IS pulled back and compared byte for byte.
verify_remote_manifest() {
  local d="$1" stamp
  stamp="$(basename "${d}")"
  is_stamp "${stamp}" || return 1
  if remote "homelab-backup-gate get ${OFFHOST_DIR} ${stamp}/MANIFEST" 2>/dev/null | cmp -s - "${d}/MANIFEST"; then
    return 0
  fi
  red "${OFFHOST_TARGET}:${OFFHOST_DIR}/${stamp}/MANIFEST is missing or differs from the local copy"
  return 1
}

# What --verify-only asks of the far side: every archive of every target, then
# each MANIFEST. A set that fails is named with its repair, and the repair is
# by hand: this script never deletes anything on a failure path (#64), and a
# copy that differs is a finding to look at before it is overwritten.
verify_remote_sets() {
  local d failed=0 n=0
  verify_remote_archives "$@" || failed=1
  for d in "$@"; do
    verify_remote_manifest "${d}" || failed=1
    n=$((n + 1))
  done
  if ((failed)); then
    red "repair: on ${OFFHOST_TARGET} remove the set named above — rm -rf '${OFFHOST_DIR}/<STAMP>' — then here: make backup ARGS=--copy-only"
    return 1
  fi
  green "verified ${n} set(s) on ${OFFHOST_TARGET}:${OFFHOST_DIR} — every archive hashes to its MANIFEST entry, every MANIFEST byte-identical"
}

# ${OUT_DIR} is one directory for every stack on this host; only the far side
# is per STACK. So a run under the wrong STACK sees another stack's sets as its
# own. On 2026-11-08 `make backup ARGS=--copy-only` on trinity, without
# STACK=sensitive, copied trinity's seven sensitive sets into oracle's
# observability directory. prune_offhost then kept the newest KEEP of them and
# deleted the five real observability sets there. Every MANIFEST has named its
# stack since the first set this script wrote, so a set whose MANIFEST names
# a stack other than SET_STACK, or none, is refused before anything is sent. One refusal stops
# the whole copy, and the prune after it never runs.
refuse_foreign_sets() {
  local d stack bad=0
  for d in "$@"; do
    stack="$(manifest_field "${d}" stack)"
    [[ ${stack} == "${SET_STACK}" ]] && continue
    red "$(basename "${d}"): its MANIFEST names stack '${stack:-<none>}', and this run copies ${SET_STACK}'s sets"
    bad=1
  done
  ((bad == 0)) && return 0
  red "refusing to copy to ${OFFHOST_TARGET}:${OFFHOST_DIR} — run it with STACK set to the stack these sets belong to"
  return 1
}

# Every complete local set the far side does not have, newest first, not just
# the one this run wrote. A Sunday oracle was off would otherwise leave one set
# that never left this host, and nothing would ever go back for it. Archives
# first, then the hashes are checked, then the MANIFEST — so the far side's
# "complete" means what it means here.
copy_offhost() {
  local -a local_sets=() vols=()
  local d stamp vol name copied=0
  mapfile -t local_sets < <(complete_sets)
  if ((${#local_sets[@]} == 0)) || [[ -z ${local_sets[0]} ]]; then
    info "no complete sets in ${OUT_DIR} — nothing to copy"
    return 0
  fi
  refuse_foreign_sets "${local_sets[@]}" || return 1
  read_remote || { red "cannot reach ${OFFHOST_TARGET}"; return 1; }
  remote "homelab-backup-gate mkdir ${OFFHOST_DIR}" \
    || { red "cannot create ${OFFHOST_DIR} on ${OFFHOST_TARGET}"; return 1; }
  for d in "${local_sets[@]}"; do
    stamp="$(basename "${d}")"
    is_stamp "${stamp}" || { warn "skipping ${stamp} — not a stamp this script writes"; continue; }
    remote_has_complete "${stamp}" && continue
    mapfile -t vols < <(manifest_volumes "${d}")
    ((${#vols[@]})) || { red "${stamp}: the MANIFEST lists no volumes — not copying it"; return 1; }
    info "copying ${stamp} ($(human "$(manifest_bytes "${d}")")) to ${OFFHOST_TARGET}:${OFFHOST_DIR}"
    remote "homelab-backup-gate mkdir ${OFFHOST_DIR} ${stamp}" \
      || { red "cannot create ${OFFHOST_DIR}/${stamp} on ${OFFHOST_TARGET}"; return 1; }
    for vol in "${vols[@]}"; do
      is_volume_name "${vol}" || { red "refusing to send an unexpected volume name: ${vol}"; return 1; }
      name="${vol}.tar.gz.age"
      [[ -f ${d}/${name} ]] || { red "${stamp}: ${name} is missing here although the MANIFEST lists it"; return 1; }
      remote_stdin "homelab-backup-gate put ${OFFHOST_DIR} ${stamp}/${name}" < "${d}/${name}" \
        || { red "copy of ${stamp}/${name} to ${OFFHOST_TARGET} failed"; return 1; }
    done
    verify_remote_archives "${d}" || return 1
    remote_stdin "homelab-backup-gate put ${OFFHOST_DIR} ${stamp}/MANIFEST" < "${d}/MANIFEST" \
      || { red "copy of ${stamp}/MANIFEST to ${OFFHOST_TARGET} failed"; return 1; }
    verify_remote_manifest "${d}" || return 1
    green "copied ${stamp} to ${OFFHOST_TARGET} — every archive hashes to its MANIFEST entry"
    copied=$((copied + 1))
  done
  ((copied)) || info "${OFFHOST_TARGET}:${OFFHOST_DIR} already has every complete set here"
}

# ---------------------------------------------------------------------------
# Far-side retention is oracle's own since ADR-0204
#
# The key this script holds reaches homelab-backup-gate on oracle, which has no
# verb that deletes and seals a set once its MANIFEST lands. A compromised host
# that holds the key can add sets but not remove or change one. oracle's timer
# (`homelab-backup-gate --retention`) ages complete sets by the time it wrote
# their MANIFEST, against the days and count in backup-gate.sh's AREAS table,
# and clears sets that died part way after two days. prune_offhost stays so the
# main path and --prune keep their shape, and says where the work went.
# ---------------------------------------------------------------------------
prune_offhost() {
  info "retention on ${OFFHOST_TARGET} is its own timer's (ADR-0204): this key cannot delete there"
}

# The far-side half of --list: what oracle holds, complete or not.
list_remote_sets() {
  local s state
  printf '\n'
  info "on ${OFFHOST_TARGET}:${OFFHOST_DIR}"
  read_remote || { red "unreachable — nothing off this host is known to exist"; return 0; }
  if ((${#REMOTE_STAMPS[@]} == 0)); then
    info "(nothing)"
  else
    for s in "${REMOTE_STAMPS[@]}"; do
      state=INCOMPLETE
      remote_has_complete "${s}" && state=complete
      printf '%s\t%s\n' "${s}" "${state}"
    done
  fi
  info "${#REMOTE_STAMPS[@]} set(s) there (${#REMOTE_COMPLETE[@]} complete); oracle's own timer keeps them (ADR-0204)"
  ((${#REMOTE_STRAYS[@]} == 0)) \
    || warn "${#REMOTE_STRAYS[@]} name(s) there not written by this script — never pruned, inspect by hand"
}

# The lock every mode that reads or changes a set takes. Without it a hand-run
# copy and the daily verify overlap freely — the outer lock in
# scripts/run-scheduled.sh is held by timer runs only — and the verify sees a
# set mid-stream on the far side, reports it missing and pages. The main path
# refuses to wait, as it always has: a second backup queued behind a first
# would stop the stack twice. Everything else queues for as long as the timer
# units do (--lock-wait 900), so a hand seed delays the verify instead of
# failing it.
take_lock() {
  mkdir -p "${OUT_DIR}"
  exec 9>"${OUT_DIR}/.lock"
  if [[ ${1:-} == wait ]]; then
    flock -w 900 9 || die "timed out waiting for another $(basename "$0") to finish"
  else
    flock -n 9 || die "another $(basename "$0") is already running"
  fi
}

# ---------------------------------------------------------------------------
# Verification
#
# Since ADR-0206 the sets this host writes are encrypted to keys it does not
# hold, so "decrypt what was just written" cannot be the proof here any more.
# The proof moved to where the plaintext still is:
#
#   (a) seal() lists the gzip tar stream AS IT PASSES into age: the whole
#       stream parses as a tar (gzip checks CRC32 and ISIZE at its end) and
#       the volume's own sentinel is in it, and no other volume's is. Nothing
#       plaintext is written to disk for this; it is a fifo.
#   (b) what age wrote is checked as ciphertext: an age v1 header with one
#       X25519 stanza per recipient, no smaller than MIN_BYTES, and its
#       sha256 goes in the MANIFEST. oracle and the medium are held to that
#       sha256, as they always were.
#   (c) when the identity this run has IS one of the set's recipients, the
#       archive is decrypted and listed as well, as every run did before
#       ADR-0206. That is trinity, whose sets are still its own key's, and
#       any run where the operator has supplied a key (--decrypt, the drill).
#       age's STREAM construction is AEAD per chunk with a final-chunk flag,
#       so a decrypt also rejects a truncated, bit-flipped or tampered file.
#
# The nightly re-verify of a stored set is (b) plus the MANIFEST's sha256
# without a key, and (b) plus (c) with one. What (c) adds, decrypting with a
# key no host holds, is the monthly restore drill's, run with the operator
# there (restore-the-stack.md).
# ---------------------------------------------------------------------------

# The public keys of the identity file, one per line; nothing when there is
# no file or it holds no age identity.
identity_recipients() {
  [[ -r ${AGE_IDENTITY} ]] || return 0
  age-keygen -y "${AGE_IDENTITY}" 2>/dev/null || true
}

# opens CSV: the identity this run has is one of these recipients.
opens() {
  local csv="$1" r
  [[ -n ${csv} ]] || return 1
  while IFS= read -r r; do
    [[ -n ${r} && ",${csv}," == *",${r},"* ]] && return 0
  done < <(identity_recipients)
  return 1
}

# listing_verdict VOL: reads a `tar -t` listing on stdin and prints
# entries<TAB>found<TAB>foreign<TAB>missing for judge_listing.
#
# Every volume's sentinel is handed to awk, not just this one's. Finding
# somebody else's is how a crossed mapping is caught, and that has to be fatal
# in both modes — see judge_listing.
#
# Unless the other volume's sentinel is an entry THIS volume is documented to
# carry. paperless-data's ./index is loki-data's index directory (COMPANIONS),
# so on its own it proves nothing about a Loki archive — every Loki set on
# the host was refused on that basis from 2026-09-13 (#468). Such a hit is
# "soft": awk counts it as foreign only when the volume's own sentinel is
# absent too, in --hot as well as strict, because an archive that carries
# paperless-data's marker and lacks loki-data's IS the crossed mapping.
#
# The listing is NOT piped through head, grep -q or grep -m1. Any reader that
# exits early SIGPIPEs tar, tar dies on signal 13, the shell reports 141, and
# `set -o pipefail` turns a perfectly good archive into a failed verification
# — a backup script reporting corruption it invented. awk consumes every line
# to EOF and does the matching itself.
#
# Whole-line comparison rather than $NF, and -tzf rather than -tzvf, because
# Grafana's plugin and dashboard trees contain filenames with spaces. Matching
# whole lines also means a sentinel is a full relative path, at any depth: a
# nested one such as ./caddy/instance.uuid matches only that path.
listing_verdict() {
  local vol="$1" companions all="" soft="" v
  companions="${COMPANIONS[$vol]:-}"
  for v in "${!SENTINEL[@]}"; do
    all+=" ${v}|${SENTINEL[$v]}"
    if [[ ${v} != "${vol}" && " ${companions} " == *" ${SENTINEL[$v]} "* ]]; then
      soft+=" ${v}"
    fi
  done
  awk -v vol="${vol}" -v all="${all# }" -v companions="${companions}" -v soft="${soft# }" '
    BEGIN {
      n = split(all, pairs, " ")
      for (i = 1; i <= n; i++) {
        split(pairs[i], kv, "|")
        owner[kv[2]] = kv[1]
      }
      m = split(companions, c, " ")
      for (i = 1; i <= m; i++) want[c[i]] = 1
      k = split(soft, sv, " ")
      for (i = 1; i <= k; i++) softvol[sv[i]] = 1
    }
    {
      entries++
      line = $0
      sub(/\/$/, "", line)         # tar suffixes directories
      if (line in owner) hit[owner[line]] = 1
      if (line in want)  seen[line] = 1
    }
    END {
      foreign = ""
      for (v in hit) {
        if (v == vol) continue
        # A soft hit (see above) is not foreign while the
        # sentinel of this volume is itself present.
        if ((v in softvol) && (vol in hit)) continue
        foreign = foreign " " v
      }
      missing = ""
      for (k in want) if (!(k in seen)) missing = missing " " k
      # "-" rather than "" for an empty list. Tab is an IFS
      # WHITESPACE character, so bash collapses a run of them
      # into one delimiter — an empty field here silently
      # shifts every later field left, and `missing` arrives in
      # `foreign` as a phantom crossed-mapping report.
      if (foreign == "") foreign = "-"
      if (missing == "") missing = "-"
      printf "%d\t%d\t%s\t%s\n", entries, (vol in hit), foreign, missing
    }'
}

# judge_listing VOL LENIENT NAME BYTES VERDICT: what a listing says about an
# archive, from listing_verdict's line.
judge_listing() {
  local vol="$1" lenient="$2" name="$3" bytes="$4" verdict="$5"
  local entries found foreign missing must
  must="${SENTINEL[$vol]:-}"
  [[ -n ${must} ]] || { red "no sentinel for ${vol}"; return 1; }
  IFS=$'\t' read -r entries found foreign missing <<<"${verdict}"
  [[ ${entries:-} =~ ^[0-9]+$ ]] || { red "${name}: no listing to judge"; return 1; }

  if ((entries <= 1)); then
    red "${name} unpacks to ${entries} entries — that is an empty archive, not a backup"
    return 1
  fi

  # Fatal in BOTH modes. --hot forgives a sentinel that is merely absent, but an
  # archive carrying another volume's sentinel is not a fresh volume — it is the
  # wrong file under this name. age -r has no associated data, so nothing but
  # this check binds a filename to its content.
  if [[ ${foreign} != "-" ]]; then
    red "${vol}: this archive carries the sentinel of${foreign} — it is not a ${vol} backup"
    return 1
  fi

  if ((found == 0)); then
    if ((lenient)); then
      # --hot only. alertmanager-data has no entry that survives a fresh,
      # never-cleanly-stopped Alertmanager: nflog and silences are snapshots
      # written on the maintenance tick or at SIGTERM — and SIGTERM is exactly
      # what quiescing sends. So this falls out of the mode rather than needing
      # a per-volume exception.
      warn "${vol}: ${must} is not in the archive. A hot copy of a service that has never shut down cleanly may legitimately lack it, but nothing here proves this archive is ${vol}."
      warn "checked ${name} — ${entries} entries, $(human "${bytes}"), ${must} MISSING"
    else
      red "${vol}: ${must} is not in the archive — this does not look like a ${vol} backup"
      return 1
    fi
  else
    green "verified ${name} — ${entries} entries, $(human "${bytes}"), ${must} present"
  fi

  [[ ${missing} != "-" ]] && info "  not present: ${missing# }"
  return 0
}

# check_sealed FILE CSV: FILE is age ciphertext to as many X25519 recipients
# as CSV names. Read from the file directly and not through head: awk stops at
# the header's end, and a `head | awk` that stopped there would SIGPIPE head.
# It cannot say WHICH keys the stanzas are for, only how many; the MANIFEST
# says which, and the drill proves one of them opens it.
check_sealed() {
  local f="$1" csv="$2" want got
  want="$(tr ',' '\n' <<<"${csv}" | grep -c '^age1' || true)"
  got="$(LC_ALL=C awk '
    NR == 1 { if ($0 != "age-encryption.org/v1") { done = 1; print "not-age"; exit } next }
    /^---/  { print n + 0; done = 1; exit }
    /^-> X25519 / { n++ }
    NR > 200 { exit }
    END { if (!done) print "no-header-end" }' "${f}")"
  case "${got}" in
    not-age)       red "$(basename "${f}") is not age ciphertext"; return 1 ;;
    no-header-end) red "$(basename "${f}") has no complete age header"; return 1 ;;
  esac
  if [[ ${got} != "${want}" ]]; then
    red "$(basename "${f}") is sealed to ${got} X25519 recipient(s); its set names ${want}"
    return 1
  fi
  return 0
}

# seal VOL OUT VERDICT: encrypt stdin to OUT for AGE_ARGS, listing the
# plaintext as it passes, and write listing_verdict's line to the file VERDICT.
# A file and not a variable: seal is the right-hand side of a pipeline, so it
# runs in a subshell and nothing it assigns reaches the caller. Returns
# non-zero if age failed or the stream was not a gzip tar.
#
# tee -p so that a listing which ends before the stream does (it should not:
# tar reads to the end of the gzip stream, the same reason the listing above
# is not piped through head) cannot SIGPIPE the copy age is writing.
seal() {
  local vol="$1" out="$2" verdict="$3" dir rc lrc lpid
  : >"${verdict}"
  dir="$(mktemp -d)"
  mkfifo -m 0600 "${dir}/plain"
  { tar -tzf - <"${dir}/plain" | listing_verdict "${vol}"; } >"${dir}/verdict" 2>"${dir}/err" &
  lpid=$!
  set +e
  tee -p "${dir}/plain" | age "${AGE_ARGS[@]}" --output "${out}"
  rc=$?
  wait "${lpid}"
  lrc=$?
  set -e
  cat "${dir}/verdict" >"${verdict}"
  if ((lrc != 0)); then
    red "${vol}: the plaintext is not a whole gzip tar stream: $(tr '\n' ' ' <"${dir}/err")"
    rm -rf "${dir}"
    return 1
  fi
  rm -rf "${dir}"
  return "${rc}"
}

# verify FILE VOL [LENIENT]: a stored or just-written archive. CSV of its
# recipients from SET_RECIPIENTS (verify_set sets it from the MANIFEST) or
# AGE_RECIPIENT (a run that is writing one).
verify() {
  local f="$1" vol="$2" lenient="${3:-0}"
  local bytes out csv
  csv="${SET_RECIPIENTS:-${AGE_RECIPIENT:-}}"

  [[ -f ${f} ]] || { red "no such archive: ${f}"; return 1; }

  bytes=$(stat -c %s "${f}")
  if ((bytes < MIN_BYTES)); then
    red "$(basename "${f}") is ${bytes} bytes — implausibly small; that is not a backup"
    return 1
  fi
  [[ -n ${SENTINEL[$vol]:-} ]] || { red "no sentinel for ${vol}"; return 1; }
  if [[ -n ${csv} ]]; then
    check_sealed "${f}" "${csv}" || return 1
  fi

  if ! opens "${csv}"; then
    if ((REQUIRE_DECRYPT)); then
      red "$(basename "${f}"): the key at ${AGE_IDENTITY} is not one this set is encrypted to (${csv:-none recorded})"
      return 1
    fi
    green "sealed $(basename "${f}") — $(human "${bytes}"), to ${csv:-?}; this host holds none of those keys, so it is not decrypted here"
    return 0
  fi

  if ! out="$(age --decrypt -i "${AGE_IDENTITY}" "${f}" | tar -tzf - | listing_verdict "${vol}")"; then
    red "FAILED to decrypt or read $(basename "${f}")"
    return 1
  fi
  judge_listing "${vol}" "${lenient}" "$(basename "${f}")" "${bytes}" "${out}"
}

# When a volume joined the stack, as the first set stamp that must hold it.
# A volume with no row here has been in every retained set and must be in
# every one. verify_set() excuses a set for lacking a volume only when the
# set is older than that volume's row — absence from a MANIFEST alone is not
# proof of age, because a damaged MANIFEST that kept some rows reads the same
# (#917 review). Add a row when a volume is added to compose.yaml; stamps
# compare as strings because is_stamp() fixes their shape.
declare -A VOLUME_SINCE=(
  [speedtest-data]="20261006T000000Z"   # #915, deployed 2026-10-06 02:13Z
  # #2059, deployed on trinity 2026-12-04.
  [wealthfolio-data]="20261205T000000Z"
)

# Without --only, a set is held to what its own MANIFEST says it archived, as
# verify_remote_archives already does, plus every current volume the set is
# not older than. The first half is the fix for speedtest-data (#914): it
# arrived on 2026-10-06, and the next --verify-only --all called every set
# before it incomplete ("no archive in …"), raising ScheduledJobFailed over
# backups that were whole. The second half keeps that from becoming a hole:
# a set missing a volume it should hold — by VOLUME_SINCE — still fails.
verify_set() {
  local d="$1"; shift
  local lenient=0 vol failed=0
  local -a want=("$@") listed=()
  [[ -d ${d} ]] || die "no such set: ${d}"
  if ((${#want[@]} == 0)); then
    mapfile -t listed < <(manifest_volumes "${d}")
    ((${#listed[@]})) || { red "$(basename "${d}"): the MANIFEST lists no volumes"; return 1; }
    want=("${listed[@]}")
    for vol in "${VOLUMES[@]}"; do
      [[ " ${listed[*]} " == *" ${vol} "* ]] && continue
      if [[ -n ${VOLUME_SINCE[${vol}]:-} && "$(basename "${d}")" < "${VOLUME_SINCE[${vol}]}" ]]; then
        info "${vol}: not in $(basename "${d}") — the set predates it (${VOLUME_SINCE[${vol}]}); the next backup takes it"
      else
        red "${vol}: missing from $(basename "${d}")'s MANIFEST, and the set is not older than the volume"
        failed=1
      fi
    done
  fi
  [[ "$(manifest_field "${d}" mode)" == hot ]] && lenient=1
  # Which keys this set is sealed to: what verify() counts the stanzas
  # against, and what decides whether this run can open it (ADR-0206).
  local SET_RECIPIENTS want_sha
  SET_RECIPIENTS="$(manifest_field "${d}" recipient)"
  # A MANIFEST with no recipient line says nothing about who opens the set,
  # and nothing is not a yes (backup-offsite.sh holds the medium to the same).
  # Without this, verify() fell back to this run's AGE_RECIPIENT, or to no
  # list at all, skipped the age-header count, and called the set sealed.
  if [[ -z ${SET_RECIPIENTS//[[:space:]]/} ]]; then
    red "$(basename "${d}"): its MANIFEST records no recipient, so which keys open it is unknown and its archives cannot be held to their age headers"
    return 1
  fi
  info "verifying $(basename "${d}")"
  for vol in "${want[@]}"; do
    if [[ ! -f ${d}/${vol}.tar.gz.age ]]; then
      red "${vol}: no archive in $(basename "${d}")"
      failed=1
      continue
    fi
    # Without a key the MANIFEST's sha256 is what binds the bytes here to the
    # ones that were listed in-stream when the set was written. With one it
    # is checked too: it costs a read, and it is the claim oracle is held to.
    want_sha="$(awk -F'\t' -v v="${vol}" 'NF == 5 && $1 == v { print $5; exit }' "${d}/MANIFEST")"
    if [[ -z ${want_sha} || "$(sha256sum "${d}/${vol}.tar.gz.age" | awk '{print $1}')" != "${want_sha}" ]]; then
      red "${vol}: $(basename "${d}")/${vol}.tar.gz.age does not match the sha256 its MANIFEST recorded"
      failed=1
      continue
    fi
    verify "${d}/${vol}.tar.gz.age" "${vol}" "${lenient}" || failed=1
  done
  return "${failed}"
}

# ---------------------------------------------------------------------------
# Quiesce
# ---------------------------------------------------------------------------
STOPPED=()

quiesce() {
  # Only the services that are actually running. If prometheus is deliberately
  # down for maintenance, this must not quietly bring it back up.
  mapfile -t STOPPED < <(
    "${COMPOSE[@]}" ps --status running --services 2>/dev/null \
      | grep -Fx -f <(printf '%s\n' "${SERVICES[@]}") || true
  )
  if ((${#STOPPED[@]} == 0)); then
    info "nothing to stop — the stack is already down"
    return 0
  fi

  # -t 60, not the 10s default. Prometheus flushing its head block and
  # Alertmanager writing its nflog and silences snapshots are exactly what
  # quiescing is for; a SIGKILL at ten seconds skips both and leaves the WAL to
  # carry state the archive was meant to capture cleanly.
  info "stopping ${STOPPED[*]} (timeout ${STOP_TIMEOUT}s)"
  "${COMPOSE[@]}" stop -t "${STOP_TIMEOUT}" "${STOPPED[@]}"
}

cleanup() {
  local rc=$?
  ((${#STOPPED[@]})) || return "${rc}"
  info "restarting ${STOPPED[*]}"
  # `start`, not `up -d`: the containers still exist, and up -d would recreate
  # them from a compose file that may need a rendered .env. errexit is off
  # inside a trap on purpose — the restart must be attempted whatever failed.
  if ! "${COMPOSE[@]}" start "${STOPPED[@]}" >/dev/null 2>&1 \
    && ! "${COMPOSE[@]}" up -d "${STOPPED[@]}" >/dev/null 2>&1; then
    red "############################################################"
    red "THE STACK IS DOWN. backup-volumes.sh stopped these services"
    red "and could not start them again:"
    red "  ${STOPPED[*]}"
    red "Run: make up"
    red "############################################################"
    STOPPED=()
    return 1
  fi
  STOPPED=()
  return "${rc}"
}

# ---------------------------------------------------------------------------
# Archiving
# ---------------------------------------------------------------------------
TORN=()

archive_one() {
  local vol="$1" out="$2" tar_rc age_rc verdict
  local -a rcs=()
  verdict="$(mktemp)"
  # shellcheck disable=SC2064  # the path is fixed now; the trap runs at return
  trap "rm -f '${verdict}'; trap - RETURN" RETURN

  # tar writes to stdout and age writes the file as the operator. The plaintext
  # never touches this disk — the property backup-firewall.sh gets by piping ssh
  # into sops — and backups/ is never bind-mounted into a container, which is
  # what used to make every archive root-owned and unrotatable.
  #
  # :ro on the source: a backup must not be able to write to the thing it is
  # backing up. --network none and --read-only because tar to stdout needs
  # neither. --numeric-owner because these volumes belong to uids the container
  # has no names for (65534, 10001, 472) and the restore path needs them back
  # verbatim.
  #
  # errexit is lifted for the pipeline because BOTH statuses are needed, and
  # `rc=$?` afterwards would clobber PIPESTATUS.
  # --log-driver none, and it is load-bearing rather than tidiness. This
  # container's stdout IS the gzip stream, the json-file driver records stdout
  # whether or not anyone reads it, and Alloy's loki.source.docker tails every
  # container on the socket — so this line used to ship each archive back into
  # Loki as log lines. Measured on 2026-08-29: 765 MB across three volumes in
  # about three minutes, 2.7 MiB/s against a 950 B/s baseline, which took loki's
  # RSS to 1015 MiB and is the whole reason its mem_limit is 1536M (#286, #114).
  #
  # It also undid this function's own argument. The comment above says the
  # plaintext never touches this disk; the *compressed* plaintext was landing in
  # the loki-data volume, which is not encrypted, and staying there for the
  # 30-day retention.
  #
  # `none` rather than a size cap: there is no volume of this that is useful.
  # The stream is binary, nothing reads `docker logs` on a container the shell
  # is already piping, and a cap would only change how much of it arrives.
  set +e
  docker run --rm --network none --read-only \
      --security-opt no-new-privileges \
      --log-driver none --label homelab.logs=off \
      -v "${PROJECT}_${vol}:/data:ro" \
      "${TAR_IMAGE}" \
      tar --numeric-owner -czf - -C /data . \
    | seal "${vol}" "${out}" "${verdict}"
  # Copied in one go: reading PIPESTATUS is itself a command, and the first
  # assignment would reset it before the second could see index 1.
  rcs=("${PIPESTATUS[@]}")
  set -e
  tar_rc="${rcs[0]}"; age_rc="${rcs[1]}"

  ((age_rc == 0)) || { red "${vol}: age, or the listing of what went into it, failed (rc ${age_rc})"; return 1; }

  case "${tar_rc}" in
    0) ;;
    # GNU tar exits 1 — not 2 — for "file changed as we read it", which is
    # precisely the hot-copy hazard. BusyBox tar cannot report it at all, which
    # is why the archiver image is Debian; see compose.yaml.
    1)
      if ((HOT)); then
        warn "${vol}: a file changed while tar was reading it — this archive is torn"
        TORN+=("${vol}")
      else
        red "${vol}: a file changed while tar was reading it, with the service stopped — something else is writing to this volume"
        return 1
      fi
      ;;
    *) red "${vol}: tar failed (rc ${tar_rc})"; return 1 ;;
  esac
  # The plaintext's verdict, judged now that tar's status says whether a torn
  # copy was expected (ADR-0206: this is the content check on this host).
  judge_listing "${vol}" "${HOT}" "$(basename "${out%.part}")" "$(stat -c %s "${out}")" "$(cat "${verdict}")"
}

# ---------------------------------------------------------------------------
# Retention
# ---------------------------------------------------------------------------
prune() {
  local -a sets=()
  mapfile -t sets < <(complete_sets)

  local d incomplete
  incomplete=$(comm -23 <(all_sets | sort) <(printf '%s\n' "${sets[@]}" | sort) | wc -l)
  if ((incomplete > 0)); then
    # Reported, never deleted. Deleting data on a failure path is the exact bug
    # class #64 is about.
    warn "${incomplete} incomplete set(s) in ${OUT_DIR} — a failed run left these. Inspect, then remove them by hand."
  fi

  if ((${#sets[@]} <= KEEP)); then
    info "${#sets[@]} complete set(s), keeping ${KEEP} — nothing to prune"
    return 0
  fi

  local keep_quiesced
  keep_quiesced="$(newest_quiesced)"

  for d in "${sets[@]:KEEP}"; do
    # Never construct an rm -rf target from an unvalidated variable.
    if [[ -z ${d} || ${d} != "${OUT_DIR}/"[0-9]* || ! -f ${d}/MANIFEST ]]; then
      red "refusing to prune ${d}"
      continue
    fi
    # A run of --hot backups must not evict the last archive anyone has actually
    # proven restorable.
    if [[ ${d} == "${keep_quiesced}" ]]; then
      info "keeping $(basename "${d}") — the newest quiesced set"
      continue
    fi
    info "pruning $(basename "${d}")"
    rm -rf -- "${d}"
  done
}

# ---------------------------------------------------------------------------
# When sourced
#
# scripts/backup-nas.sh sources this file for everything above this line — the
# three tables, check_sentinel_table(), the set helpers, verify(), verify_set()
# and prune() — and stops here, so one sentinel table and one set of
# assertions cover the archives written on this host AND the one pulled off
# smaug (ADR-0045). backup-library.sh, backup-wiki.sh and backup-offsite.sh
# source it the same way, so the rule binds all four: nothing above this line
# may gain a side effect beyond
# `set -euo pipefail`, `umask 077` and definitions: a sourcing caller has not
# parsed its own arguments yet, and OUT_DIR, KEEP and VOLUMES are what it
# overrides after this returns.
# ---------------------------------------------------------------------------
[[ ${BASH_SOURCE[0]} == "$0" ]] || return 0

# ---------------------------------------------------------------------------
# Arguments
#
# --hot is a modifier that still runs the main path, so a bare case on $1 will
# not do. The loop keeps the recognisable shape — an explicit "" arm and a
# rejecting * arm — and refuses a second mode rather than letting the last one
# win silently.
# ---------------------------------------------------------------------------
usage() { sed -n 's|^# \{0,1\}||; /^Usage:/,/^$/p' "$0" | head -20; }

MODE=backup
MODE_SET=""
HOT=0
LOCAL_ONLY=0
ALL=0
SET_ARG=""
ONLY=""

set_mode() {
  [[ -z ${MODE_SET} ]] || die "conflicting modes: --${MODE_SET} and --$1"
  MODE="$1"; MODE_SET="$1"
}

while (($#)); do
  case "$1" in
    --hot)         HOT=1 ;;
    --local-only)  LOCAL_ONLY=1 ;;
    --copy-only)   set_mode copy ;;
    --all)         ALL=1 ;;
    --set)         SET_ARG="${2:?--set needs a stamp}"; shift ;;
    --only)        ONLY="${2:?--only needs a comma-separated volume list}"; shift ;;
    --list)        set_mode list ;;
    --inventory)   set_mode inventory ;;
    --project)     set_mode project ;;
    --verify-only) set_mode verify ;;
    --decrypt)     REQUIRE_DECRYPT=1 ;;
    --prune)       set_mode prune ;;
    -h|--help)     usage; exit 0 ;;
    "")            ;;
    *)             die "unknown argument: $1" ;;
  esac
  shift
done

if [[ ${MODE} == copy ]]; then
  ((HOT == 0))        || die "--copy-only takes no --hot: it archives nothing"
  ((LOCAL_ONLY == 0)) || die "--copy-only --local-only would do nothing"
fi

COMPOSE=(docker compose -f "${COMPOSE_FILE}")

load_inventory

# Resolved after the inventory so a typo is checked against the real volume list
# rather than silently restoring nothing.
ONLY_VOLUMES=()
if [[ -n ${ONLY} ]]; then
  IFS=',' read -r -a ONLY_VOLUMES <<<"${ONLY}"
  for v in "${ONLY_VOLUMES[@]}"; do
    [[ -n ${SENTINEL[$v]:-} && -n ${VOL_SERVICE[$v]:-} ]] \
      || die "unknown volume: ${v} (have: ${VOLUMES[*]})"
  done
fi

case "${MODE}" in
  inventory)
    print_inventory
    exit 0
    ;;
  # The compose project name is what prefixes the volumes. Exposed so
  # restore-volumes.sh does not have to derive it a second time.
  project)
    printf '%s\n' "${PROJECT}"
    exit 0
    ;;
  list)
    list_sets
    ((LOCAL_ONLY)) || list_remote_sets
    exit 0
    ;;
  # Needs ssh and cmp, not age, docker or the identity: it moves ciphertext
  # that has already been proven, and never stops the stack. This is how the
  # sets that predate the copy get seeded, and how a stretch with oracle off
  # is caught up.
  copy)
    need ssh
    need cmp
    take_lock wait
    if ! copy_offhost; then
      red "the off-host copy FAILED — check: ${OFFHOST_TARGET} reachable, its host key in ~/.ssh/known_hosts,"
      red "and this host's key authorised there — docs/runbooks/restore-the-stack.md §0"
      exit 1
    fi
    prune_offhost
    exit 0
    ;;
esac

need age
need age-keygen
# The identity is optional since ADR-0206: the sets this host writes are not
# encrypted to it. --decrypt is how a run says it must read them.
if ((REQUIRE_DECRYPT)) && [[ ! -f ${AGE_IDENTITY} ]]; then
  die "--decrypt, and no age identity at ${AGE_IDENTITY} — SOPS_AGE_KEY_FILE names the key to read the sets with"
fi

case "${MODE}" in
  verify)
    take_lock wait
    failed=0
    if ((ALL)); then
      mapfile -t targets < <(complete_sets)
    elif [[ -n ${SET_ARG} ]]; then
      targets=("${OUT_DIR}/${SET_ARG}")
    else
      mapfile -t targets < <(newest_complete)
    fi
    if ((${#targets[@]} == 0)) || [[ -z ${targets[0]} ]]; then
      die "no complete sets in ${OUT_DIR}"
    fi
    for t in "${targets[@]}"; do
      verify_set "${t}" "${ONLY_VOLUMES[@]}" || failed=1
    done
    # The far side is checked even when a local set failed, and both are
    # reported: they are different findings with different repairs. Skipped
    # with --local-only, which is what restore-volumes.sh passes — a restore
    # happens when things are broken, and oracle may be one of them.
    if ((LOCAL_ONLY)); then
      info "--local-only: the copy on ${OFFHOST_TARGET} was not checked"
    else
      need ssh
      need cmp
      verify_remote_sets "${targets[@]}" || failed=1
    fi
    ((failed == 0)) || die "verification FAILED"
    exit 0
    ;;
  prune)
    take_lock wait
    prune
    if ((LOCAL_ONLY)); then
      info "--local-only: retention was applied here; ${OFFHOST_TARGET} was not touched"
    else
      printf '\n'
      prune_offhost
    fi
    exit 0
    ;;
esac

# ---------------------------------------------------------------------------
# Main path
#
# Everything that can fail is made to fail BEFORE anything is stopped.
# ---------------------------------------------------------------------------
need docker
need tar
need awk
need flock
need numfmt
if ((LOCAL_ONLY == 0)); then
  need ssh
  need cmp
fi
docker info >/dev/null 2>&1 || die "cannot reach the docker daemon"

# Without this a cron run and a manual run overlap: one stops the stack while
# the other is mid-archive, and the first to finish restarts it under the second.
take_lock

# A warning and not a refusal: the local set is still worth taking, and the
# copy step will say the same thing as a failure. This just says it before the
# stack goes down rather than after.
if ((LOCAL_ONLY == 0)) && ! remote true >/dev/null 2>&1; then
  warn "cannot reach ${OFFHOST_TARGET} now — the set will be written here and the copy step will fail"
fi

# mapfile over a process substitution loses the child's exit status, so the
# check is on what arrived: key-recipients.sh has already said why on stderr.
mapfile -t AGE_RECIPIENTS < <(recipients)
((${#AGE_RECIPIENTS[@]})) || die "no age recipients for stack ${STACK} — nothing to encrypt to"
AGE_ARGS=()
for r in "${AGE_RECIPIENTS[@]}"; do AGE_ARGS+=(--recipient "${r}"); done
AGE_RECIPIENT="$(IFS=,; printf '%s' "${AGE_RECIPIENTS[*]}")"
unset r

"${COMPOSE[@]}" config -q >/dev/null 2>&1 \
  || die "docker compose config failed — the \${VAR:?} guards need a rendered .env. Run: make render"

# `docker run -v missing_volume:/data` CREATES an empty volume, so a wrong
# prefix produces five plausible-looking 45-byte archives and exit 0. This host
# already carries orphan prometheus_* volumes from an older project name.
for v in "${VOLUMES[@]}"; do
  docker volume inspect "${PROJECT}_${v}" >/dev/null 2>&1 \
    || die "no volume ${PROJECT}_${v} — the stack has not been started under project '${PROJECT}', or it was created under a different one (docker volume ls)"
done

TAR_IMAGE="$("${REPO_ROOT}/scripts/image-for.sh" archiver)"
docker image inspect "${TAR_IMAGE}" >/dev/null 2>&1 || {
  info "pulling ${TAR_IMAGE}"
  docker pull -q "${TAR_IMAGE}" >/dev/null
}

# The sizing pass doubles as proof the archiver image actually runs, before the
# stack goes down. This is what stops the classic "stack is down, and now the
# registry is unreachable".
info "sizing ${#VOLUMES[@]} volume(s)"
total_kb=0
for v in "${VOLUMES[@]}"; do
  kb="$(docker run --rm --network none --log-driver none --label homelab.logs=off \
        -v "${PROJECT}_${v}:/data:ro" "${TAR_IMAGE}" \
        du -sk /data | awk '{print $1}')"
  total_kb=$((total_kb + kb))
done
avail_kb="$(df --output=avail -k "${OUT_DIR}" | tail -1 | tr -d ' ')"
if ((avail_kb < total_kb * 11 / 10)); then
  die "only $(human $((avail_kb * 1024))) free at ${OUT_DIR}, and the volumes hold $(human $((total_kb * 1024))) uncompressed — refusing to start"
fi

STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
SET_DIR="${OUT_DIR}/${STAMP}"
# No -p: a duplicate stamp is a named error, not a merge.
mkdir "${SET_DIR}" || die "set ${STAMP} already exists"

if ((HOT)); then
  warn "--hot: the stack keeps running, so nothing here is proven restorable."
  warn "grafana.db in particular is SQLite; a copy taken mid-transaction, with no"
  warn "journal to go with it, opens fine and is silently missing writes."
else
  # EXIT alone does not cover an uncaught SIGINT. Turning the signal into a
  # normal exit is what guarantees the EXIT trap runs exactly once, on every
  # path a backup can die on. SIGKILL cannot be trapped, and note that
  # `restart: unless-stopped` does NOT help — a container stopped by
  # `docker compose stop` is one Docker has been told to leave alone.
  trap cleanup EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
fi

started=${SECONDS}
((HOT)) || quiesce
downtime_start=${SECONDS}

failed=0
declare -A BYTES=() SHA=()
for v in "${VOLUMES[@]}"; do
  info "archiving ${v} (${VOL_SERVICE[$v]}${VOL_MOUNT[$v]})"
  part="${SET_DIR}/${v}.tar.gz.age.part"
  if ! archive_one "${v}" "${part}"; then
    rm -f "${part}"
    failed=1
    continue
  fi
  if ! verify "${part}" "${v}" "${HOT}"; then
    failed=1
    continue
  fi
  BYTES["${v}"]="$(stat -c %s "${part}")"
  SHA["${v}"]="$(sha256sum "${part}" | awk '{print $1}')"
  mv "${part}" "${SET_DIR}/${v}.tar.gz.age"
done

downtime=$((SECONDS - downtime_start))

# Restart before writing the manifest: the stack matters more than the paperwork.
if ((HOT == 0)); then
  trap - EXIT INT TERM
  cleanup || failed=1
fi

if ((failed)); then
  red "one or more volumes failed — no manifest written, nothing pruned"
  red "the incomplete set is at ${SET_DIR}"
  exit 1
fi

# Written last: its presence is what marks the set complete. Extension-free on
# purpose — .yamllint.yaml has no backups/ ignore and markdownlint globs
# **/*.md, so MANIFEST.yaml or MANIFEST.md would be linted by `make lint`.
{
  printf '# %s set %s\n' "$(basename "$0")" "${STAMP}"
  printf 'stack\t%s\n' "${STACK}"
  printf 'project\t%s\n' "${PROJECT}"
  printf 'mode\t%s\n' "$( ((HOT)) && echo hot || echo quiesced )"
  # Which key is needed to read this set, and so which sets survived a rotation.
  printf 'recipient\t%s\n' "${AGE_RECIPIENT}"
  printf 'archiver\t%s\n' "${TAR_IMAGE}"
  printf 'downtime\t%s\n' "${downtime}"
  ((${#TORN[@]})) && printf 'torn\t%s\n' "${TORN[*]}"
  printf '#volume\tservice\tmount\tbytes\tsha256\n'
  for v in "${VOLUMES[@]}"; do
    printf '%s\t%s\t%s\t%s\t%s\n' \
      "${v}" "${VOL_SERVICE[$v]}" "${VOL_MOUNT[$v]}" "${BYTES[$v]}" "${SHA[$v]}"
  done
} > "${SET_DIR}/MANIFEST"

# Local retention before the copy: copy_offhost sends every complete set here
# that oracle lacks, so copying a set past KEEP first would move a gigabyte
# that prune() then removes here in the same run.
prune

set_bytes=0
for v in "${VOLUMES[@]}"; do set_bytes=$((set_bytes + BYTES[$v])); done

printf '\n'
green "wrote ${SET_DIR#"${REPO_ROOT}"/} — ${#VOLUMES[@]} volumes, $(human "${set_bytes}"), $( ((HOT)) && echo "stack never stopped (UNPROVEN)" || echo "stack down ${downtime}s" ), $((SECONDS - started))s total"
printf '\n'

if ((LOCAL_ONLY)); then
  info "--local-only: this is on the same host as everything it protects."
  info "Retention was applied here; ${OFFHOST_TARGET} was not touched. Copy it: make backup ARGS=--copy-only"
else
  # The set is written and proven and the stack is up. From here a failure is
  # still a failure of the JOB — see the header — but the message has to say
  # which half.
  if ! copy_offhost; then
    printf '\n'
    red "wrote ${STAMP} but the off-host copy FAILED — this backup is on the machine it protects"
    red "the local set is complete and verified, and the stack is up"
    red "check: ${OFFHOST_TARGET} reachable, its host key in ~/.ssh/known_hosts, and this"
    red "host's key authorised there — docs/runbooks/restore-the-stack.md §0"
    exit 1
  fi
  # Says where the far side's retention went (ADR-0204); it cannot fail.
  prune_offhost
  printf '\n'
  info "Copied to ${OFFHOST_TARGET}:${OFFHOST_DIR} — off-host, not offsite; a fire takes both. Offsite is make backup-offsite, on the medium's visit (ADR-0048)."
fi
info "On a timer: systemctl list-timers 'homelab-*' — docs/runbooks/schedule-maintenance.md."
case "${STACK}" in
  sensitive) info "Restoring it: docs/runbooks/restore-the-sensitive-tier.md" ;;
  *)         info "Restoring it: docs/runbooks/restore-the-stack.md" ;;
esac
