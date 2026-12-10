#!/usr/bin/env bash
#
# Pull morpheus's pfSense configuration, encrypt it at rest, and copy it off
# this host.
#
# morpheus routes every VLAN in this lab. If it dies, the house has no DHCP, no
# DNS and no internet until it is rebuilt — and until this script existed there
# was no config export, no runbook and no spare. That is the single largest
# unmitigated failure in the estate; see docs/runbooks/restore-the-firewall.md.
#
# WHY THE OUTPUT IS NOT COMMITTED
#
# Every other secret here lives in the repository, SOPS-encrypted, because
# `git log -p` then shows which credential rotated and when. A firewall config
# is different in kind. config.xml carries the WAN address, the full rule set,
# user password hashes and any certificate material — and docs/security.md
# states plainly that rule bodies and the WAN address are deliberately not
# published. Committing them, even encrypted, to a public repository means one
# age-key compromise hands over the complete blueprint of the network. This
# repository has already had one credential exposure; that is enough.
#
# So backups/ is gitignored, `make validate` asserts nothing under it is
# tracked, and CI asserts the same. The repository holds the tooling. The
# artifact goes to the backup target and offsite.
#
# WHY THE COPY IS PART OF THE JOB AND NOT A SEPARATE ONE
#
# For its first two weeks this script ended by printing "copy it to the backup
# target and offsite", and nothing did (#92). A backup on the machine it
# protects covers morpheus failing and nothing else; the shelf `prometheus`
# sits on is the same room, the same mains and the same burglar. So the copy is
# now a step of THIS job, and a run whose copy fails exits non-zero even though
# the local file was written and verified. That is deliberate: the nightly
# timer records the exit code (scripts/run-scheduled.sh), so "the export is
# happening but has stopped leaving this host" becomes ScheduledJobFailed
# within the hour instead of a sentence nobody reads. A separate copy job with
# its own metric would say the same thing with one more unit, one more lock and
# one more threshold to keep coherent.
#
# WHERE IT GOES, AND WHAT THE FAR END CAN DO WITH IT
#
# `oracle` (10.0.99.30), the other laptop on the shelf. It is on the management
# segment already, and this is the smallest job that needs a machine that is not
# the monitoring host: a directory and sshd. That is now its declared role
# rather than a convenience — ADR-0015 gives it the off-host jobs (#94). The
# age private key is NOT copied there and must never be. What lands on oracle
# is sops ciphertext, which is what makes a second copy of the most sensitive
# artefact in the estate acceptable — a compromise of oracle yields nothing.
# Since ADR-0205 neither does a compromise of the key on prometheus: the
# exports are encrypted to the operator's key and the medium's, and prometheus
# writes them without being able to read them.
#
# The login there is `atropos`, not `robo`. This shipped defaulting to
# `robo@10.0.99.30` and every copy would have failed on `Permission denied`
# from the first nightly run — the local export written and verified, the copy
# step dead, the job correctly reporting failure for a reason nobody would have
# guessed from the message. It was invisible for a day only because the
# checkout the timer runs from was behind this commit's parent.
#
# Same room, so this is off-host and not offsite. A fire still takes both.
# Offsite is scripts/backup-offsite.sh (ADR-0048): the newest export rides on
# the second age recipient's medium, carried there on its ninety-day visit.
#
# The verification pulls the bytes BACK and compares them against the file that
# was just checked — proving the remote holds a restorable backup
# without the remote ever being able to read one. Known limit, stated rather
# than engineered away: the ssh key that writes there can also delete there. A
# rogue prometheus could clobber every copy on oracle. Retention below widens
# that key's reach from overwrite to remove, which is the same trust in the
# same key rather than a new exposure. Append-only storage is a different
# mechanism and a different issue.
#
# WHAT RETENTION DELETES, AND WHAT IT REFUSES TO
#
# For its first day this script kept every export it had ever taken, on both
# sides, forever. Nightly, that is unbounded. FW_KEEP bounds it: the newest
# FW_KEEP exports survive here and on the far side, and nothing else is
# touched. The newest is never evicted, a file this script did not write is
# counted and reported but never deleted, and a name that fails validation is
# refused rather than removed — the posture scripts/backup-volumes.sh prune()
# already sets.
#
# It is one knob for both sides on purpose. A smaller far-side bound would have
# prune remove what the next run's copy step then re-uploads, nightly, forever;
# a larger one cannot be expressed at all, because the delete list is derived
# from a locally-computed picture of what the far side should be holding.
#
# FW_KEEP and not KEEP: all four units read the same /etc/default/homelab-timers
# and scripts/backup-volumes.sh already owns `KEEP` there. One line meant for
# nightly exports would otherwise also reset the retention on weekly volume
# sets, which are measured in gigabytes.
#
# Usage:
#   scripts/backup-firewall.sh                    pull, encrypt, verify, copy off-host
#   scripts/backup-firewall.sh --local-only       the same without the copy — bench use
#   scripts/backup-firewall.sh --verify-only      re-verify the newest backup, here and on the far side
#   scripts/backup-firewall.sh --list             show what exists, here and on the far side
#   scripts/backup-firewall.sh --prune            apply retention only, both sides
#   scripts/backup-firewall.sh --self-test        which keys an export is encrypted to, against fixtures
#
# Environment:
#   FW_HOST      default morpheus.matrix.elysium (falls back to 10.0.99.1)
#   FW_USER      default root. The key that logs in runs only the forced
#                command on the firewall (scripts/firewall-gate.sh, ADR-0150),
#                so the pull asks for the verb `config-xml`, which reads
#                /cf/conf/config.xml, and not for a shell command.
#   FW_OFFHOST   default atropos@10.0.99.30:backups/firewall — user@host:dir,
#                the dir relative to that user's home unless absolute. The
#                nightly unit can override it in /etc/default/homelab-timers.
#   FW_KEEP      default 30              exports to retain, here and there
#
# THE SWITCH, THROUGH THE SAME SCRIPT
#
# BACKUP_DEVICE=switch (`make backup-switch`) takes neo's RouterOS `/export`
# instead, with everything after the pull unchanged: encrypt, verify, copy to
# oracle, retention. The switch's export holds no password or key (RouterOS
# leaves users, certificates and SNMP passphrases out of it), but it does hold
# the rule bodies docs/security.md keeps unpublished, so it is handled exactly
# like config.xml. It goes to backups/switch/ here and on oracle.
#
# Its knobs are SW_*, never FW_*. Both units read /etc/default/homelab-timers,
# and an FW_OFFHOST set there for the firewall must not redirect the switch.
#   SW_HOST      default 10.7.7.2
#   SW_USER      default backup          read and ssh policy only, address 10.7.7.1/32
#   SW_JUMP      default swjump@10.0.99.1 the switch LAN admits SSH from itself
#                only, so the login arrives from morpheus's 10.7.7.1. swjump is
#                a tunnel-only pfSense user whose key opens 10.7.7.2:22 and
#                nothing else (ADR-0150)
#   SW_OFFHOST   default atropos@10.0.99.30:backups/switch
#   SW_KEEP      default 30
set -euo pipefail

BACKUP_DEVICE="${BACKUP_DEVICE:-firewall}"
case $BACKUP_DEVICE in
  firewall)
    FW_HOST="${FW_HOST:-10.0.99.1}"
    FW_USER="${FW_USER:-root}"
    FW_PATH=/cf/conf/config.xml
    FW_OFFHOST="${FW_OFFHOST:-atropos@10.0.99.30:backups/firewall}"
    FW_KEEP="${FW_KEEP:-30}"
    KEEP_VAR=FW_KEEP
    PULL_CMD=config-xml
    PULL_JUMP=()
    RUNBOOK=docs/runbooks/restore-the-firewall.md
    ;;
  switch)
    FW_HOST="${SW_HOST:-10.7.7.2}"
    FW_USER="${SW_USER:-backup}"
    FW_PATH="/export"
    FW_OFFHOST="${SW_OFFHOST:-atropos@10.0.99.30:backups/switch}"
    FW_KEEP="${SW_KEEP:-30}"
    KEEP_VAR=SW_KEEP
    PULL_CMD="/export"
    PULL_JUMP=(-J "${SW_JUMP:-swjump@10.0.99.1}")
    RUNBOOK=docs/runbooks/swap-the-switch.md
    ;;
  *)
    printf '\033[0;31mBACKUP_DEVICE must be firewall or switch, got %s\033[0m\n' "$BACKUP_DEVICE" >&2
    exit 1 ;;
esac

# Anchored to the repository, not to the working directory, and that is not
# cosmetic (#611). These shipped relative, and agreed with where
# backup-offsite.sh looks — ${REPO_ROOT}/backups — only because the systemd
# unit sets WorkingDirectory=${DEPLOY_ROOT}. Run by hand from a worktree or
# from ${HOME}, the export landed somewhere the offsite copy does not read,
# and the ninety-day visit then carried two kinds while reporting three.
# backup-volumes.sh:158 and backup-nas.sh:155 were already absolute; this is
# the odd one out being brought into line.
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${REPO_ROOT}/backups/${BACKUP_DEVICE}"
SOPS_POLICY="${REPO_ROOT}/.sops.yaml"

# Nightly, so 30 is a month of history — long enough to reach back past a bad
# firewall change nobody noticed for a fortnight. backup-volumes.sh keeps 7 of
# a WEEKLY set, which is a longer window from a smaller number; the cadences
# differ, so the numbers do too.
#
# Rejected rather than clamped: a mistyped FW_KEEP in an environment file is
# not a request to delete every backup of the firewall.
if ! [[ $FW_KEEP =~ ^[0-9]+$ ]] || ((FW_KEEP < 1)); then
  printf '\033[0;31m%s must be a positive integer, got %s\033[0m\n' "$KEEP_VAR" "$FW_KEEP" >&2
  exit 1
fi

# BatchMode so a missing key, or an unknown host key, fails loudly instead of
# hanging a timer on a prompt.
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=10)

red()   { printf '\033[0;31m%s\033[0m\n' "$*" >&2; }
green() { printf '\033[0;32m%s\033[0m\n' "$*"; }
info()  { printf '\033[0;34m--\033[0m %s\n' "$*"; }
warn()  { printf '\033[0;33m!!\033[0m %s\n' "$*" >&2; }

need() { command -v "$1" >/dev/null 2>&1 || { red "missing dependency: $1"; exit 1; }; }

# The age recipient is read from .sops.yaml rather than duplicated here. One
# source of truth for the key; rotating it in .sops.yaml rotates it here too.
#
# Read from the rule that actually covers backups/firewall/, not the first key
# in the file. This was `grep ... | head -1` while .sops.yaml held exactly one
# creation_rule, which made "first key" and "the right key" the same string.
# ADR-0020 added a second rule above it for the lab stack, and the moment that
# rule's placeholder is replaced with a real key, `head -1` would encrypt every
# firewall backup to the LAB guest — silently, since sops would happily do it
# and the file would still look like a backup. That is the same trust inversion
# the second rule was created to prevent, arriving through the back door.
#
# Anchored on the path_regex naming backups/firewall, so it follows the rule
# rather than the ordering.
#
# EVERY KEY OF THAT RULE, NOT THE FIRST. This stopped at the first key after
# the path_regex, and `sops --age` then encrypted to that one key alone: an
# explicit --age replaces the rule's recipient list rather than adding to it.
# Harmless while the rule held one key. From 2026-09-09 it held two (ADR-0024),
# and every export after that opened with age1yrdu996… only, never with the
# second recipient's key. The export is the one artefact with a real rebuild
# cost, and it is what ADR-0048 carries on that recipient's medium. Found on
# 2026-09-23, when the first offsite visit put one there (#573).
#
# Comma-joined, which is the list form `sops --age` takes. The rule ends at the
# next path_regex; comment lines inside it are skipped, so a key quoted in a
# comment is never encrypted to.
#
# The length floor is RLENGTH, not an interval expression: mawk 1.3.4-20240123
# (Debian and Ubuntu's default awk) reads /x{50,}/ as exactly 50 and cut every
# key to its first 54 characters (found 2026-09-26, #92).
recipients() {  # [policy file, default .sops.yaml] [device, default $BACKUP_DEVICE]
  awk -v want="backups/${2:-$BACKUP_DEVICE}/" '
    /^[[:space:]]*#/ { next }
    /path_regex:/ { if (inrule) exit; if (index($0, want)) inrule = 1; next }
    inrule {
      line = $0
      while (match(line, /age1[0-9a-z]+/)) {
        if (RLENGTH >= 54) keys = keys (keys == "" ? "" : ",") substr(line, RSTART, RLENGTH)
        line = substr(line, RSTART + RLENGTH)
      }
    }
    END { print keys }
  ' "${1:-$SOPS_POLICY}"
}

# Newest first, sorted by NAME and not by mtime. The stamp is UTC ISO-8601
# basic form, so a reverse name sort IS a reverse chronological sort — the same
# rule and the same reasoning as backup-volumes.sh. It matters twice now that
# retention exists: mtime is something a touch, a cp or a restore-from-media can
# change, and retention must not key on it; and the far side can only offer a
# name sort, so keying on names here makes both sides the same function of the
# same strings. Two orderings in one script is how the two sides come to
# disagree about which are the newest FW_KEEP, and that disagreement is a
# delete/re-upload loop that repeats every night.
list_backups() {
  if [[ -d $OUT_DIR ]] && compgen -G "$OUT_DIR/*.sops.yaml" >/dev/null; then
    ls -1r "$OUT_DIR"/*.sops.yaml
  fi
}

newest() { list_backups | head -1; }

# An untested backup is not a backup. Since ADR-0205 this host cannot decrypt
# what it writes: the exports are encrypted to the operator's key and the
# medium's, and prometheus's own key is not one of them. So the content is
# checked where the plaintext still is, before sops sees it (check_plain), and
# what sops wrote is checked as ciphertext (verify): sops' age block names
# exactly the rule's keys, and the data is sops ciphertext. A run whose key
# IS one of the export's recipients (an operator's, or an export from before
# ADR-0205) decrypts it as well, in a clean environment, as every run did.

# check_plain TEXT NAME: TEXT is this device's config, whole.
check_plain() {
  local plain="$1" name="$2" rules ver
  if [[ $BACKUP_DEVICE == switch ]]; then
    # The export's first line names the release, and a switch config without
    # a bridge is not this switch's.
    ver=$(sed -n '1s/.* by RouterOS \([^[:space:]]*\).*/\1/p' <<<"$plain" | tr -d '\r')
    if [[ -z $ver ]] || ! grep -q '^/interface bridge' <<<"$plain"; then
      red "$name does not look like a RouterOS export of neo"; return 1
    fi
    # RouterOS skips a menu it cannot read in time and carries on, leaving a
    # `#error exporting` line where it was. That is a partial config, and
    # accepting it would let retention prune a whole one.
    if grep -q '^#error' <<<"$plain"; then
      red "$name: RouterOS left part of it out ($(grep -c '^#error' <<<"$plain") #error line(s))"; return 1
    fi
    rules=$(sed -n '/^\/ip firewall filter/,/^\/[a-z]/p' <<<"$plain" | grep -c '^add ' || true)
    green "verified $name — RouterOS ${ver}, ${rules} input filter rules"
    return 0
  fi
  grep -q '<pfsense>' <<<"$plain" \
    || { red "$name does not look like a pfSense config"; return 1; }
  rules=$(grep -c '<rule>' <<<"$plain" || true)
  ver=$(sed -n 's:.*<version>\(.*\)</version>.*:\1:p' <<<"$plain" | head -1)
  green "verified $name — config version ${ver:-unknown}, ${rules} firewall rules"
}

# The age keys a sops file is encrypted to, sorted and comma-joined: the
# `recipient:` lines of its own `sops:` block, as key-recipients.sh reads them.
sealed_to() {
  grep -oE '^[[:space:]]*(-[[:space:]]+)?recipient:[[:space:]]*age1[a-z0-9]+' "$1" \
    | grep -oE 'age1[a-z0-9]+' | sort -u | paste -sd, -
}

# opens CSV: the identity at SOPS_AGE_KEY_FILE is one of these keys.
opens() {
  local id="${SOPS_AGE_KEY_FILE:-$HOME/.config/sops/age/keys.txt}" r
  [[ -r $id ]] || return 1
  while IFS= read -r r; do
    [[ -n $r && ",$1," == *",$r,"* ]] && return 0
  done < <(age-keygen -y "$id" 2>/dev/null || true)
  return 1
}

# verify FILE [WANT]: FILE is a sops export, to WANT's keys when given.
verify() {
  local f="$1" want="${2:-}" have plain
  [[ -f $f ]] || { red "no such backup: $f"; exit 1; }
  grep -q 'ENC\[AES256_GCM,data:' "$f" || { red "$f holds no sops ciphertext"; exit 1; }
  have="$(sealed_to "$f")"
  [[ -n $have ]] || { red "$f names no age recipient"; exit 1; }
  if [[ -n $want && $have != "$(tr ',' '\n' <<<"$want" | sort -u | paste -sd, -)" ]]; then
    red "$f is encrypted to $have, and the backup rule names $want"; exit 1
  fi
  if ! opens "$have"; then
    green "sealed $(basename "$f") — to $have; this host holds none of those keys, so it is not decrypted here"
    return 0
  fi
  # --input-type yaml, matching the --output-type yaml these are written with.
  # It said binary, which made sops parse a `data: ENC[...]` document as JSON
  # and fail on the first character. --output-type binary is right and stays:
  # it emits the stored bytes, which are the config.
  plain="$(env -i "PATH=$PATH" "HOME=$HOME" ${SOPS_AGE_KEY_FILE:+"SOPS_AGE_KEY_FILE=$SOPS_AGE_KEY_FILE"} \
             sops --decrypt --input-type yaml --output-type binary "$f" 2>/dev/null)" \
    || { red "FAILED to decrypt $f"; exit 1; }
  check_plain "$plain" "$(basename "$f") (decrypted)" || exit 1
}

# ---------------------------------------------------------------------------
# The far side
#
# Nothing here needs more than sshd and coreutils on the target: no rsync, no
# agent, no key. Files are streamed over ssh into a temp name and renamed, so a
# copy that dies mid-transfer leaves a .part on the far side and never a
# plausible-looking backup that is short.
# ---------------------------------------------------------------------------
OFFHOST_TARGET="${FW_OFFHOST%%:*}"
OFFHOST_DIR="${FW_OFFHOST#*:}"
[[ $FW_OFFHOST == *:* && -n $OFFHOST_TARGET && -n $OFFHOST_DIR ]] \
  || { red "FW_OFFHOST must be user@host:dir, got '$FW_OFFHOST'"; exit 1; }

# The checks above are enough for a directory only ever handed to `ls` and
# `cat`. They are not enough for one handed to `rm`, and retention now hands it
# to `rm`. FW_OFFHOST is read from an operator-edited
# /etc/default/homelab-timers, so this is typo-safety and not a threat model —
# but a stray quote in that file would otherwise close the quoting around
# $OFFHOST_DIR and turn the rest of the line into remote command text. Same
# rule as backup-volumes.sh: never construct an rm target from an unvalidated
# variable.
[[ $OFFHOST_DIR =~ ^[A-Za-z0-9._/-]+$ ]] \
  || { red "FW_OFFHOST directory may only contain letters, digits, . _ - and /, got '$OFFHOST_DIR'"; exit 1; }
[[ $OFFHOST_DIR != "/" && $OFFHOST_DIR != *..* ]] \
  || { red "FW_OFFHOST directory may not be / or contain '..', got '$OFFHOST_DIR'"; exit 1; }

# zsh resolves a `cd` argument through CDPATH unless it starts with / ./ or ../
# and oracle's login shell IS zsh, so a CDPATH set in its zshenv could land the
# prune's cd somewhere else entirely. Anchoring it here costs two characters.
# `ls` and `cat` do not consult CDPATH, so nothing else in this file needs it.
OFFHOST_CD="$OFFHOST_DIR"
[[ $OFFHOST_CD == /* ]] || OFFHOST_CD="./$OFFHOST_CD"

# WHAT MAY BE SENT THROUGH HERE, AND WHY IT IS NARROWER THAN IT LOOKS
#
# Every command below is handed to the far side's LOGIN SHELL, which on oracle
# is zsh. zsh has `nomatch` on by default, so a glob matching nothing is a
# fatal error rather than the literal that bash would pass through: the obvious
# `rm -f "$dir"/*.part` exits non-zero on an empty directory, and a non-zero
# remote command here fails the whole job. A clean night would report
# ScheduledJobFailed and send the reader to debug the copy step, which is fine,
# over an rm that had nothing to delete.
#
# So: nothing sent from this file may contain a glob. Retention deletes by
# explicit basename, each one a string the far side just reported and that was
# re-validated here. And nothing sent may be bash-only — no arrays, no [[ ]],
# no $( ). What crosses the wire is ls, mkdir -p, cat, mv, cd, rm and
# single-quoted literals, which behave the same under zsh, dash, bash or ash.
# All the bash stays on this side.
#
# The four commands that predate retention happened to comply. That was luck.
# This is the note that makes it a rule.
#
# stdin closed by default so a command that does not stream cannot eat the
# caller's. The copy is the one that streams, and says so.
remote()       { "${SSH[@]}" "$OFFHOST_TARGET" "$@" </dev/null; }
remote_stdin() { "${SSH[@]}" "$OFFHOST_TARGET" "$@"; }

# Basenames only; the far side is a mirror of $OUT_DIR, nothing more. Returns
# non-zero only when the host could not be asked — an empty directory and a
# missing one both come back as nothing, which is the same finding.
remote_ls() { remote "ls -1 '$OFFHOST_DIR' 2>/dev/null; true"; }

# Newest first, like list_backups, and for the same reason: retention slices
# the tail off this list, so an ascending list would delete the newest export
# and keep the oldest. `ls -1` on the far side is ascending, so the reverse is
# applied HERE — sort is a local dependency, and nothing that could be read as
# a pattern is sent over there.
list_remote() {
  local out
  out="$(remote_ls)" || return 1
  grep -E '^config-.*\.sops\.yaml$' <<<"$out" | sort -r || true
}

# The regex above requires a .sops.yaml ending, so a .part left behind by a
# copy that died mid-transfer is invisible to every other path in this file and
# accumulates forever, up to 200 KB at a time. This is what makes them
# visible. The grep runs here, not there — see the note on remote().
list_remote_parts() {
  local out
  out="$(remote_ls)" || return 1
  grep -E '^config-.*\.sops\.yaml\.part$' <<<"$out" || true
}

# The proof that a copy is a backup: pull the bytes back and compare them with
# the file verify() already decrypted. Byte-identical to something proven to
# decrypt IS proven to decrypt, and it costs one round trip instead of a second
# decrypt — which oracle could not do anyway, and must not be able to.
verify_remote() {
  local f="$1" name
  name="$(basename "$f")"
  if remote "cat '$OFFHOST_DIR/$name'" | cmp -s - "$f"; then
    green "verified $name on $OFFHOST_TARGET — byte-identical to the local copy"
  else
    red "$OFFHOST_TARGET:$OFFHOST_DIR/$name is missing or differs from the local copy"
    return 1
  fi
}

# Every local backup the far side does not have, not just the newest. A night
# oracle was off would otherwise leave one export that never left this host,
# and nothing would ever go back for it.
copy_offhost() {
  local have name f copied=0 local_files=()
  have="$(list_remote)" || { red "cannot reach $OFFHOST_TARGET"; return 1; }
  remote "mkdir -p '$OFFHOST_DIR' && chmod 700 '$OFFHOST_DIR'" \
    || { red "cannot create $OFFHOST_DIR on $OFFHOST_TARGET"; return 1; }
  mapfile -t local_files < <(list_backups)
  for f in "${local_files[@]}"; do
    name="$(basename "$f")"
    grep -qxF "$name" <<<"$have" && continue
    info "copying $name to $OFFHOST_TARGET:$OFFHOST_DIR"
    remote_stdin "cat > '$OFFHOST_DIR/$name.part' && mv -f '$OFFHOST_DIR/$name.part' '$OFFHOST_DIR/$name'" < "$f" \
      || { red "copy of $name to $OFFHOST_TARGET failed"; return 1; }
    verify_remote "$f" || return 1
    copied=$((copied + 1))
  done
  ((copied)) || info "$OFFHOST_TARGET:$OFFHOST_DIR already has every local backup"
}

# ---------------------------------------------------------------------------
# Retention
#
# ORDER: prune_local, then copy_offhost, then prune_offhost. Both boundaries
# are forced, and getting either wrong is a loop rather than a wrong answer.
#
# prune_offhost AFTER the copy, because copy_offhost uploads every local file
# the far side lacks. Prune the far side first and the copy in the SAME run
# sees a directory it just shortened, re-uploads what was deleted, and verifies
# it — then tomorrow deletes it again. That cycle is invisible except as
# slightly longer runs.
#
# prune_local BEFORE the copy, because a file outside the newest FW_KEEP here is
# outside the newest FW_KEEP there too. Copying it first would transfer it,
# spend a full verify round trip on it, and have prune_offhost delete it
# seconds later in the same run. Pruning first means the copy only ever moves
# bytes we intend to keep.
#
# Worst case — oracle unreachable for longer than FW_KEEP nights, so the two
# sides share no file at all — the next successful run uploads the local set
# and removes oracle's stale one. One run, converged, no state kept anywhere.
# ---------------------------------------------------------------------------

# One predicate, used before anything is deleted on either side. The character
# class is the point: no quote, backtick, $, space, newline, leading dash, and
# no glob metacharacter can survive it. So a validated name cannot break out of
# the single quotes it gets embedded in, cannot be read as a flag, and cannot
# be a pattern for zsh's nomatch to fire on.
is_backup_name() { [[ $1 =~ ^config-[0-9A-Za-z._-]+\.sops\.yaml(\.part)?$ ]]; }

# Local retention. Runs on the strength of the local write, not the job's:
# a night when oracle is unreachable still writes a file here, so if this hung
# off the copy's success an unreachable far side would quietly restore the
# unbounded growth it exists to stop.
prune_local() {
  local -a files=() victims=() strays=()
  local f name newest_f
  newest_f="$(newest)"

  while IFS= read -r f; do
    [[ -n $f ]] || continue
    if is_backup_name "$(basename "$f")"; then files+=("$f"); else strays+=("$f"); fi
  done < <(list_backups)

  # Reported, never deleted. backups/firewall is not this script's private
  # property and a file it did not write is not a failed backup.
  ((${#strays[@]} == 0)) \
    || warn "${#strays[@]} file(s) in $OUT_DIR not written by this script — never pruned, inspect by hand"

  ((${#files[@]} > FW_KEEP)) || {
    info "${#files[@]} export(s) here, keeping $FW_KEEP — nothing to prune"
    return 0
  }

  victims=("${files[@]:FW_KEEP}")
  for f in "${victims[@]}"; do
    name="$(basename "$f")"
    # FW_KEEP >= 1 already makes this unreachable. It stays because an
    # invariant that holds only by arithmetic is one refactor from not holding.
    [[ $f == "$newest_f" ]] && { info "keeping $name — the newest export"; continue; }
    if [[ -z $f || $f != "$OUT_DIR/config-"*.sops.yaml || ! -f $f ]]; then
      red "refusing to prune $f"
      continue
    fi
    info "pruning $name"
    rm -f -- "$f"
  done
}

# Far-side retention, plus the dead .part files nothing else can see. One round
# trip carries both.
#
# A .part is deleted on a STATE predicate rather than an age guard, which is
# strictly stronger and needs no clock on either host: copy_offhost reuses the
# same .part name for a given export on every attempt, so a fragment is
# consumed by the next run that retries that export. It survives only if the
# export will never be retried — which is exactly when the export is already
# on the far side, or is no longer in the local retained set. The one case
# excluded is the file a concurrent run would be streaming right now, so this
# cannot race a live transfer. An age guard only makes that unlikely, and would
# want find(1), which the far side is not required to have.
prune_offhost() {
  local -a have=() parts=() victims=() strays=()
  local name out newest_name
  newest_name="$(basename "$(newest)")"

  local have_out parts_out
  have_out="$(list_remote)"        || { red "cannot reach $OFFHOST_TARGET"; return 1; }
  parts_out="$(list_remote_parts)" || { red "cannot reach $OFFHOST_TARGET"; return 1; }
  [[ -n $have_out ]]  && mapfile -t have   <<<"$have_out"
  [[ -n $parts_out ]] && mapfile -t parts  <<<"$parts_out"

  local -a keep_names=()
  while IFS= read -r name; do
    [[ -n $name ]] && keep_names+=("$(basename "$name")")
  done < <(list_backups)

  local i=0
  for name in "${have[@]}"; do
    [[ -n $name ]] || continue
    i=$((i + 1))
    ((i > FW_KEEP)) || continue
    [[ $name == "$newest_name" ]] && continue
    if is_backup_name "$name"; then victims+=("$name"); else strays+=("$name"); fi
  done

  local part base
  for part in "${parts[@]}"; do
    [[ -n $part ]] || continue
    is_backup_name "$part" || { strays+=("$part"); continue; }
    base="${part%.part}"
    # Dead if the finished file is already there, or if nothing local will ever
    # retry it. Live otherwise, and left alone.
    if printf '%s\n' "${have[@]}" | grep -xF "$base" >/dev/null \
       || ! printf '%s\n' "${keep_names[@]}" | grep -xF "$base" >/dev/null; then
      victims+=("$part")
    fi
  done

  ((${#strays[@]} == 0)) \
    || warn "${#strays[@]} file(s) on $OFFHOST_TARGET not written by this script — never pruned, inspect by hand"

  ((${#victims[@]})) || {
    info "$OFFHOST_TARGET:$OFFHOST_DIR holds ${#have[@]} export(s), keeping $FW_KEEP — nothing to prune"
    return 0
  }

  # Every name here came back from the far side and passed is_backup_name, so
  # the delete set is by construction a subset of what we were just shown. cd
  # first and name the files relatively: no path is concatenated over there,
  # and a cd that fails for any reason short-circuits before the rm.
  local cmd="cd -- '$OFFHOST_CD' && rm -f --"
  for name in "${victims[@]}"; do cmd+=" '$name'"; done

  info "pruning ${#victims[@]} file(s) on $OFFHOST_TARGET"
  out="$(remote "$cmd" 2>&1)" || { red "prune on $OFFHOST_TARGET failed: $out"; return 1; }

  local n_parts=0
  for name in "${victims[@]}"; do [[ $name == *.part ]] && n_parts=$((n_parts + 1)); done
  ((n_parts == 0)) \
    || info "removed $n_parts stale .part file(s) on $OFFHOST_TARGET — a copy died mid-transfer"
}

LOCAL_ONLY=0
case "${1:-}" in
  --self-test)
    # recipients() against fixture policies. The first-key bug above passed
    # every other check this script has, because an export encrypted to one
    # key of two still decrypts with the live key, and verify() uses that.
    t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
    fail=0
    A=age1yrdu996u5mhdh0qf93l7s8zz8stneqnqxpncrcarrmgxvsy264rqmkcs6x
    B=age19mkg76v0x70wkqwuykxxqpdwrq8mhgklpjw44j6xw73psnhwyvcqa9995j
    L=age1lablablablablablablablablablablablablablablablablablablabl
    expect() {  # <name> <want> <policy text>
      printf '%s\n' "$3" > "$t/sops.yaml"
      local got; got="$(recipients "$t/sops.yaml" firewall)"
      if [[ $got == "$2" ]]; then printf '\033[0;32m  PASS\033[0m %s\n' "$1"
      else printf '\033[0;31m  FAIL\033[0m %s\n       got      %s\n       expected %s\n' "$1" "$got" "$2"; fail=1; fi
    }
    expect "both keys of the rule, not the first" "$A,$B" \
"creation_rules:
  - path_regex: (secrets/.*|backups/firewall/.*)\\.sops\\.ya?ml\$
    age: >-
      $A,
      $B"
    expect "a rule above for the lab is not read (ADR-0020)" "$A,$B" \
"creation_rules:
  - path_regex: secrets/lab(\\..+)?\\.sops\\.ya?ml\$
    age: >-
      $L
  - path_regex: (secrets/.*|backups/firewall/.*)\\.sops\\.ya?ml\$
    age: >-
      $A,
      $B"
    expect "the rule ends at the next path_regex" "$A" \
"creation_rules:
  - path_regex: (secrets/.*|backups/firewall/.*)\\.sops\\.ya?ml\$
    age: >-
      $A
  - path_regex: secrets/later.*
    age: >-
      $L"
    expect "a key quoted in a comment inside the rule is not a recipient" "$A,$B" \
"creation_rules:
  - path_regex: (secrets/.*|backups/firewall/.*)\\.sops\\.ya?ml\$
    # $L was removed on some date
    age: >-
      $A,
      $B"
    expect "one key on one line" "$A" \
"creation_rules:
  - path_regex: backups/firewall/.*
    age: $A"
    # ADR-0205: what this host can check without a key that opens the export.
    sealed() {  # <recipients...> → an export-shaped sops file on stdout
      printf 'data: ENC[AES256_GCM,data:Zml4dHVyZQ==,iv:x,tag:x,type:str]\nsops:\n    age:\n'
      local r; for r in "$@"; do printf '        - recipient: %s\n          enc: |\n            fixture\n' "$r"; done
    }
    judge() {  # <name> <want rc> <command...>
      local name="$1" want="$2" rc; shift 2
      set +e; ( "$@" ) >"$t/out" 2>&1; rc=$?; set -e
      if [[ $rc == "$want" ]]; then printf '\033[0;32m  PASS\033[0m %s\n' "$name"
      else printf '\033[0;31m  FAIL\033[0m %s (exit %s, wanted %s)\n' "$name" "$rc" "$want"; sed 's/^/       | /' "$t/out"; fail=1; fi
    }
    sealed "$A" "$B" > "$t/ok.sops.yaml"
    sealed "$A" > "$t/one.sops.yaml"
    printf 'data: plaintext\n' > "$t/plain.sops.yaml"
    judge "an export sealed to the rule's keys passes, with no key here to open it" 0 \
      env SOPS_AGE_KEY_FILE="$t/no-such-key" bash -c "$(declare -f red green sealed_to opens verify); verify '$t/ok.sops.yaml' '$B,$A'"
    judge "an export sealed to fewer keys than the rule names fails" 1 \
      env SOPS_AGE_KEY_FILE="$t/no-such-key" bash -c "$(declare -f red green sealed_to opens verify); verify '$t/one.sops.yaml' '$A,$B'"
    judge "a file that is not sops ciphertext fails" 1 \
      env SOPS_AGE_KEY_FILE="$t/no-such-key" bash -c "$(declare -f red green sealed_to opens verify); verify '$t/plain.sops.yaml'"
    judge "a pfSense config passes before it is encrypted" 0 \
      check_plain $'<?xml version="1.0"?>\n<pfsense>\n<version>23.3</version>\n<rule></rule>\n</pfsense>\n' fixture
    judge "an error page does not" 1 check_plain $'<html>502 Bad Gateway</html>\n' fixture
    judge "a switch export with a #error line does not" 1 \
      env BACKUP_DEVICE=switch bash -c "$(declare -f red green check_plain); BACKUP_DEVICE=switch check_plain \$'# by RouterOS 7.16\n/interface bridge\n#error exporting /ip ipsec\n' fixture"

    # And the file this script reads, so a .sops.yaml that stops naming both of
    # the estate's keys for exports is caught before the next export.
    live="$(recipients)"
    if [[ $live == *,* ]]; then printf '\033[0;32m  PASS\033[0m %s\n' ".sops.yaml gives exports more than one recipient"
    else printf '\033[0;31m  FAIL\033[0m %s (%s)\n' ".sops.yaml gives exports more than one recipient" "$live"; fail=1; fi
    exit "$fail" ;;
  --list)
    # The dry run for retention, which is what makes it defensible as a default.
    # It must agree with prune: same newest-first order, same FW_KEEP, and the
    # same is_backup_name partition — a listing that counted the strays prune
    # skips would mark the wrong files, which is the one way this output could
    # do harm.
    for side in here there; do
      if [[ $side == there ]]; then
        printf '\n'
        info "on $OFFHOST_TARGET:$OFFHOST_DIR"
        listing="$(list_remote)" || { red "unreachable — nothing off this host is known to exist"; exit 0; }
      else
        listing="$(list_backups)"
      fi
      n=0; n_strays=0
      while IFS= read -r f; do
        [[ -n $f ]] || continue
        f="$(basename "$f")"
        is_backup_name "$f" || { n_strays=$((n_strays + 1)); continue; }
        n=$((n + 1))
        if ((n > FW_KEEP)); then printf '%s\tprunes next run\n' "$f"
        else printf '%s\n' "$f"; fi
      done <<<"$listing"
      ((n)) || info "(nothing)"
      info "$n export(s) $side, keeping $FW_KEEP"
      ((n_strays == 0)) || warn "$n_strays file(s) $side not written by this script — never pruned, inspect by hand"
    done
    # Counted, not classified: whether a given fragment is dead depends on the
    # state prune_offhost computes, and a second copy of that rule here is a
    # second thing to keep true.
    if remote_parts="$(list_remote_parts)" && [[ -n $remote_parts ]]; then
      warn "$(grep -c . <<<"$remote_parts") .part file(s) there from a copy that died mid-transfer — retention removes the ones nothing can finish"
    fi
    exit 0 ;;
  --prune)
    need ssh
    prune_local
    printf '\n'
    prune_offhost || exit 1
    exit 0 ;;
  --verify-only)
    need sops
    need cmp
    need age-keygen
    f="$(newest)"; [[ -n $f ]] || { red "no backups in $OUT_DIR"; exit 1; }
    verify "$f"
    verify_remote "$f" || { red "the newest backup exists only on this host"; exit 1; }
    exit 0 ;;
  --local-only) LOCAL_ONLY=1 ;;
  "") ;;
  *) red "unknown argument: $1"; exit 1 ;;
esac

need ssh
need sops
need cmp
need age-keygen

# A placeholder is refused here rather than handed to sops, which would fail
# on it as an invalid key, after the pull, with a message about the key.
if awk -v want="backups/${BACKUP_DEVICE}/" '/^[[:space:]]*#/ { next }
     /path_regex:/ { if (inrule) exit; if (index($0, want)) inrule = 1; next }
     inrule && /REPLACE_WITH/ { found = 1 } END { exit !found }' "$SOPS_POLICY"; then
  red "the .sops.yaml rule for backups/${BACKUP_DEVICE}/ still holds a placeholder — nothing is encrypted to a key that does not exist (ADR-0205)"
  exit 1
fi
AGE_RECIPIENT="$(recipients)"
[[ -n $AGE_RECIPIENT ]] || { red "no age recipient found in $SOPS_POLICY"; exit 1; }

mkdir -p "$OUT_DIR"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
DEST="$OUT_DIR/config-$STAMP.sops.yaml"

info "pulling $FW_PATH from $FW_USER@$FW_HOST"

# Held in memory, checked, then piped into sops — the plaintext config never
# touches this disk. It is checked BEFORE it is encrypted because after, this
# host cannot read it (ADR-0205). The trailing x keeps the export's own last
# newline, which $( ) would strip, so the bytes encrypted are the bytes pulled.
# These are text configs: a NUL, which a shell variable cannot hold, is not in
# either.
if ! plain="$("${SSH[@]}" "${PULL_JUMP[@]}" "$FW_USER@$FW_HOST" "$PULL_CMD" && printf x)"; then
  red "pull failed — nothing written"
  red "check: SSH reaches $FW_HOST${PULL_JUMP[1]:+ through ${PULL_JUMP[1]}}, key authorised for $FW_USER"
  exit 1
fi
plain="${plain%x}"
check_plain "$plain" "the pulled config" || { red "nothing written"; exit 1; }

# --filename-override is load-bearing, not cosmetic. sops matches its
# creation_rules against the path of the INPUT, and the input here is
# /dev/stdin, which matches nothing in .sops.yaml — so every run of this script
# since it was written died on `error loading config: no matching creation rules
# found` before a byte reached the disk. Passing --age does not skip that check.
# The override tells sops to match rules as though it were writing $DEST, which
# .sops.yaml now has a rule for.
#
# shellcheck disable=SC2094  # --filename-override never opens $DEST; it is a
# string sops matches creation_rules against. The only reader here is
# /dev/stdin and the only writer is the redirect.
if ! printf '%s' "$plain" \
     | sops --encrypt --age "$AGE_RECIPIENT" --input-type binary --output-type yaml \
            --filename-override "$DEST" /dev/stdin \
     > "$DEST"; then
  rm -f "$DEST"
  red "encrypt failed — nothing written"
  red "check: sops on PATH, and a .sops.yaml creation rule matching $DEST"
  exit 1
fi
unset plain

# A zero-byte or tiny result means the pipeline succeeded while producing
# nothing useful — which is exactly the failure a backup script must not
# report as success.
if [[ $(wc -c < "$DEST") -lt 512 ]]; then
  rm -f "$DEST"
  red "result was implausibly small — nothing written"
  exit 1
fi

verify "$DEST" "$AGE_RECIPIENT"
green "wrote $DEST"

# Local retention here, before the copy: a file past FW_KEEP here is past it
# there too, so copying it first would transfer and verify bytes that
# prune_offhost deletes seconds later in the same run. It sits ahead of the
# --local-only exit deliberately, so a bench run is bounded as well.
prune_local

if ((LOCAL_ONLY)); then
  printf '\n'
  info "--local-only: this is on the same host as everything else it protects."
  info "Retention was applied here; $OFFHOST_TARGET was not touched."
  info "Run without the flag, or copy it yourself — see $RUNBOOK"
  exit 0
fi

# The local file is written and proven. From here a failure is still a failure
# of the JOB — see the header — but the message has to say which half.
if ! copy_offhost; then
  printf '\n'
  red "wrote $DEST but the off-host copy FAILED — this backup is on the machine it protects"
  red "check: $OFFHOST_TARGET reachable, its host key in ~/.ssh/known_hosts, and this"
  red "host's key authorised there — $RUNBOOK"
  exit 1
fi

# Only once the copy has succeeded, so the far side is never shortened in a run
# that then re-uploads what it removed.
if ! prune_offhost; then
  printf '\n'
  red "wrote and copied $DEST but retention on $OFFHOST_TARGET FAILED"
  red "the backup is safe; the far side is growing unbounded — see docs/roadmap.md"
  exit 1
fi
