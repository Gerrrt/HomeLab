#!/usr/bin/env bash
#
# Carry the newest set of each kind onto the medium that leaves the estate,
# and prove that what is on it is what was written.
#
# WHAT THIS IS
#
# Four artefacts leave the monitoring host today — the firewall export
# (backup-firewall.sh, nightly), the volume sets (backup-volumes.sh, weekly),
# the NAS set (backup-nas.sh, weekly) and the wiki's database
# (backup-wiki.sh, nightly, since #251) — and every copy of each sits on the
# same shelf: here, on oracle, or in the wiki's case here alone. ADR-0048 sends one copy of each beyond it,
# on the spare HOUSEHOLD drive since ADR-0132, kept out of the house and
# brought back every ninety days; it holds no key. This script is what that
# visit runs against the drive. It is one of the JOBS rows with a deadline and
# no timer, beside restore-drill and verify-ca-key-backup.
#
# It moves nothing over a network. DEST is a mounted directory, and the whole
# point is that it is a directory on a disk that will be somewhere else by
# tonight. A copy that lands on this host's own disk is not offsite, and the
# script refuses it by filesystem device rather than by path, the way
# verify-key-backup.sh refuses the live key by device and inode.
#
# WHAT IT COPIES, AND WHAT IT KEEPS
#
# The newest COMPLETE set of each kind that the medium does not already hold:
# the newest volume set for STACK, the newest NAS set, the newest wiki set,
# the newest firewall export. Not every set — the sets change little, a visit is ninety days, and a
# successor rebuilding from nothing wants the newest one of each. OFFSITE_KEEP
# (default 1) bounds each kind on the medium, the newest is never evicted, and
# only names this script would have written are ever removed — the posture
# backup-volumes.sh prune() sets, and backup-firewall.sh after it.
#
# The layout on the medium mirrors oracle's rather than this host's:
#
#   DEST/backups/volumes/<stack>/<STAMP>/   the volume set, MANIFEST last
#   DEST/backups/nas/<STAMP>/               the NAS set, MANIFEST last
#   DEST/backups/wiki/<STAMP>/              the wiki's pg_dump set, MANIFEST last
#   DEST/backups/firewall/config-<STAMP>.sops.yaml, and a .sha256 beside it
#
# so a restore is "copy the directory back into backups/" and then the restore
# runbook as written. The wiki's sets are not on oracle at all — the set leaving
# oracle is their off-host copy (ADR-0065) — and they sit here the way the
# monitoring host keeps them. Everything on the medium is ciphertext to the estate's
# age recipients, exactly as it is here and on oracle; nothing is re-encrypted
# and no key is read.
#
# WHAT A RUN PROVES
#
# Before it writes anything, a run re-verifies every complete set already on
# the medium against that set's own MANIFEST — the hashes were computed on
# the ciphertext whose plaintext was checked as it streamed into age (and
# decrypted where the writing run held a key, which since ADR-0206 prometheus
# does not), and the far-side check on oracle uses the same column. That is the proof that LAST visit's bytes survived ninety days
# on the medium, and it is a stronger claim than hashing a copy the page cache
# still holds. Then it copies, syncs, and hashes the new copy the same way. A
# set that differs fails the run and is named with its repair; nothing is
# deleted on a failure path.
#
# The run is wrapped by run-scheduled.sh under the job name offsite-copy, so a
# success is a timestamp Prometheus can read and OffsiteCopyStale fires when it
# passes ninety days — the deadline lives in the JOBS table in
# install-timers.sh, beside the other timerless rows, and nowhere else. --list,
# --verify-only and --prune run unwrapped from the Makefile on purpose:
# inspecting the medium is not the same as refreshing it, and must not reset
# the clock. --prune still takes the `backups` lock itself, the one the wrapper
# holds for a copy: it deletes on the medium, and a prune run in a second
# terminal during a copy would otherwise remove the copy's own .part mid-write.
#
# ONE COPY OF RECORD. ADR-0024's argument applies to sets as much as to keys:
# nothing records a copy, so two media would share one timestamp and proving
# either would vouch for the other. The medium of record is the spare
# HOUSEHOLD drive (ADR-0132). A copy anywhere else is a convenience nothing
# here can see.
#
# Usage:
#   make backup-offsite DEST=<DEST>                  re-verify, copy the newest of each kind, prove, prune;
#                                                    the make target, never the script bare: it holds the
#                                                    `backups` lock and records the offsite-copy timestamp
#   scripts/backup-offsite.sh <DEST> --list          what is here and what is on the medium
#   scripts/backup-offsite.sh <DEST> --verify-only   re-verify every complete set on the medium; writes nothing
#   scripts/backup-offsite.sh <DEST> --prune         apply OFFSITE_KEEP on the medium only
#   scripts/backup-offsite.sh --self-test            the refusals and the proof, against a throwaway tree
#
# Environment:
#   STACK           default observability   whose volume sets travel
#   OFFSITE_KEEP    default 1               complete sets of each kind to keep on the medium
#   OFFSITE_SOURCE  default <repo>/backups  where the sets are read from (the self-test overrides it)
#   OFFSITE_UNSAFE_SKIP_MEDIUM_CHECKS   the self-test's, and nobody else's. It
#                   turns off every check that the destination is a real medium
#                   rather than this host's RAM, and a run with it set still
#                   records a success. Never set it by hand.
#
# See docs/runbooks/copy-the-backups-offsite.md and ADR-0048.

# shellcheck disable=SC2016
# ^ the self-test hands assert() test expressions as single-quoted strings, on purpose.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# ---------------------------------------------------------------------------
# --self-test: the refusals and the proof, against a throwaway tree
# ---------------------------------------------------------------------------
# The real run needs a mounted medium and cannot happen in CI; the logic can,
# against a fake backups/ tree in a temp directory. OFFSITE_SOURCE points the
# script at that tree, so nothing here reads the host's backups/ or writes its
# textfile directory (the wrapper is not involved: this calls the script
# directly).
#
# THE DESTINATION IS THE HARD PART, and getting it wrong once is why the
# refusals below exist. This used to hand the copy fixtures /dev/shm and call
# it the medium, on the reasoning that it is a different filesystem from /tmp
# — true, and worthless: it is RAM on the host being insured. A real stand-in
# needs a loop mount, which needs root, which CI does not have. So the copy
# fixtures set OFFSITE_UNSAFE_SKIP_MEDIUM_CHECKS and every refusal gets a
# fixture of its own with it unset, /dev/shm first among them. What no test
# here can cover is a real medium; docs/runbooks/copy-the-backups-offsite.md
# is where that is a human step.
if [[ "${1:-}" == "--self-test" ]]; then
  T="$(mktemp -d)"
  INSIDE="${REPO_ROOT}/backups/.offsite-selftest.$$"
  # The same-device fixture cannot live under ${T}: mktemp puts that in /tmp,
  # which 2b refuses first and for a different reason, so the device check
  # would never be the thing under test. ${HOME} is on the same filesystem as
  # the repository on any host this runs on, which is exactly what 2c is about.
  SAME_DEV=""
  [[ -n ${HOME:-} && -w ${HOME} ]] && SAME_DEV="$(mktemp -d -p "${HOME}" homelab-offsite-selftest.XXXXXX)"
  # The trap must not decide the exit status. `rmdir ${REPO_ROOT}/backups` is
  # housekeeping for the one case where this run created that directory, and it
  # fails whenever the checkout has real sets in it — which is every monitoring
  # host. A bash EXIT trap's final $? becomes the script's, so 31 PASS and 0
  # FAIL still exited 1 there, and `make validate` reported the self-test red on
  # the only host whose backups/ is populated.
  #
  # Two things are needed and neither alone is enough. `|| :` keeps set -e from
  # ending the trap on the failing rmdir before it can exit; `exit "${rc}"`
  # restores the status captured on entry. `|| :` on its own would end the trap
  # at 0 and mask `exit "${fail}"` — the same class of bug one direction over, a
  # check that cannot report the failure it found — and `exit "${rc}"` on its
  # own never runs, because set -e has already left.
  trap 'rc=$?; rm -rf "${T}" "${INSIDE}" ${SAME_DEV:+"${SAME_DEV}"}; rmdir "${REPO_ROOT}/backups" 2>/dev/null || :; exit "${rc}"' EXIT INT TERM
  M="${T}/medium"
  mkdir -p "${M}"
  SRC="${T}/backups"
  mkdir -p "${SRC}/volumes" "${SRC}/nas" "${SRC}/wiki" "${SRC}/firewall" "${INSIDE}"

  # A set is a directory of *.tar.gz.age files and a MANIFEST whose five-field
  # rows are volume, service, mount, bytes, sha256 — the columns
  # backup-volumes.sh writes and manifest_*() below read.
  #
  # The `recipient` line is the comma-joined list backup-volumes.sh and
  # backup-nas.sh record: the keys the archives were encrypted to. K1 and K2
  # stand for the backup rule's two recipients in .sops.yaml now;
  # SET_RECIPIENTS makes a set from before K2 was added.
  K1=age1fixtureonefixtureonefixtureonefixtureonefixtureonefixtureo
  K2=age1fixturetwofixturetwofixturetwofixturetwofixturetwofixturet
  fake_set() {  # <dir> <stamp> <kind> <vol>...
    local dir="$1" stamp="$2" kind="$3"; shift 3
    local d="${dir}/${stamp}" v bytes sha
    mkdir -p "${d}"
    {
      printf '# %s set %s\nstack\tobservability\nmode\tquiesced\n' "${kind}" "${stamp}"
      printf 'recipient\t%s\n' "${SET_RECIPIENTS:-${K1},${K2}}"
      printf '#volume\tservice\tmount\tbytes\tsha256\n'
    } > "${d}/MANIFEST.tmp"
    for v in "$@"; do
      head -c 4096 /dev/urandom > "${d}/${v}.tar.gz.age"
      bytes="$(stat -c %s "${d}/${v}.tar.gz.age")"
      sha="$(sha256sum "${d}/${v}.tar.gz.age" | cut -d' ' -f1)"
      printf '%s\t%s\t/x\t%s\t%s\n' "${v}" "${v}" "${bytes}" "${sha}" >> "${d}/MANIFEST.tmp"
    done
    mv "${d}/MANIFEST.tmp" "${d}/MANIFEST"
  }
  # An export is sops YAML whose `sops:` block lists its recipients in
  # plaintext — the lines unfit() reads. The body stands in for ciphertext.
  fake_export() {  # <file>
    local r
    {
      printf 'data: ENC[AES256_GCM,data:%s,type:str]\nsops:\n    age:\n' "$(head -c 1500 /dev/urandom | base64 -w0)"
      tr ',' '\n' <<<"${SET_RECIPIENTS:-${K1},${K2}}" | while read -r r; do
        printf '        - recipient: %s\n          enc: |\n            fixture\n' "${r}"
      done
    } > "$1"
  }
  fake_set "${SRC}/volumes" 20260901T000000Z backup-volumes.sh grafana-data loki-data
  fake_set "${SRC}/volumes" 20260908T000000Z backup-volumes.sh grafana-data loki-data
  mkdir -p "${SRC}/volumes/20260915T000000Z"           # INCOMPLETE: no MANIFEST
  head -c 100 /dev/urandom > "${SRC}/volumes/20260915T000000Z/grafana-data.tar.gz.age"
  fake_set "${SRC}/nas" 20260907T000000Z backup-nas.sh jellyfin-config
  fake_set "${SRC}/wiki" 20260929T044500Z backup-wiki.sh wiki-db
  fake_set "${SRC}/wiki" 20260930T044500Z backup-wiki.sh wiki-db
  fake_export "${SRC}/firewall/config-20260910T000000Z.sops.yaml"
  fake_export "${SRC}/firewall/config-20260911T000000Z.sops.yaml"

  fail=0
  run() {  # <args...>  → OUT, RC
    set +e
    OUT="$(OFFSITE_SOURCE="${SRC_FOR_TEST:-${SRC}}" STACK=observability OFFSITE_KEEP="${KEEP_FOR_TEST:-1}" \
           OFFSITE_UNSAFE_SKIP_MEDIUM_CHECKS="${SKIP_MEDIUM-1}" HOMELAB_LOCK_DIR="${T}" \
           OFFSITE_LOCK_WAIT="${LOCK_WAIT_FOR_TEST:-900}" OFFSITE_RECIPIENTS="${RECIP_FOR_TEST-${K1},${K2}}" \
           "${BASH_SOURCE[0]}" "$@" 2>&1)"
    RC=$?
    set -e
  }
  # The expression is a string on purpose: [[ ]] is not a command a function
  # can be handed, and the test must be evaluated inside an `if` so set -e
  # does not end the self-test on the first false assertion.
  assert() {  # <name> <bash test expression, as a string>
    if eval "$2"; then printf '\033[0;32m  PASS\033[0m %s\n' "$1"
    else printf '\033[0;31m  FAIL\033[0m %s\n' "$1"; fail=1; fi
  }
  check() {  # <name> <expected rc> <expected substring>
    if [[ "${RC}" == "$2" && "${OUT}" == *"$3"* ]]; then
      printf '\033[0;32m  PASS\033[0m %s\n' "$1"
    else
      printf '\033[0;31m  FAIL\033[0m %s\n       exit %s, wanted %s; wanted output containing: %s\n' "$1" "${RC}" "$2" "$3"
      printf '%s\n' "${OUT}" | sed 's/^/       | /'
      fail=1
    fi
  }

  run;                            check "no DEST is a usage error" 2 "usage"
  run "${T}/nowhere";             check "a DEST that does not exist is refused" 1 "no such directory"
  run "${INSIDE}";                check "a DEST inside this repository is refused" 1 "inside this repository"

  # Every refusal below runs with the medium checks ON — the state a human
  # gets. SKIP_MEDIUM="" is what distinguishes these from the copy fixtures.
  if [[ -n ${SAME_DEV} ]]; then
    SKIP_MEDIUM="" run "${SAME_DEV}"
    check "a DEST on the same filesystem as the sets is refused" 1 "same filesystem"
  else
    printf '\033[0;33m  SKIP\033[0m no writable HOME — the same-filesystem refusal is unexercised\n'
  fi

  # The regression this script shipped with, 2026-09-21: tmpfs passes the
  # same-filesystem check and is RAM on the host being insured.
  if [[ -d /dev/shm && -w /dev/shm ]]; then
    SKIP_MEDIUM="" run /dev/shm
    check "a DEST on tmpfs is refused" 1 "not a medium"
  else
    printf '\033[0;33m  SKIP\033[0m /dev/shm is not available — the tmpfs refusal is unexercised\n'
  fi
  # 2b is only reachable through a /tmp on a real disk. Where /tmp is itself a
  # tmpfs — trinity, and any systemd host with tmp.mount on — 2a refuses it
  # first, correctly and with the better diagnosis, and every other tree 2b
  # names (/dev, /run, /proc, /sys) is synthetic everywhere. So the fixture
  # follows what /tmp is on this host: the path refusal where it can be
  # reached, and otherwise the refusal /tmp actually gets, with the gap said.
  # Both still assert rc 1 — /tmp is refused on every host.
  if [[ "$(stat -f -c %T /tmp 2>/dev/null)" == tmpfs ]]; then
    SKIP_MEDIUM="" run /tmp
    check "a DEST under /tmp is refused (here as tmpfs, by 2a)" 1 "not a medium"
    printf '\033[0;33m  SKIP\033[0m /tmp is a tmpfs on this host — the path refusal (2b) is unexercised; CI covers it\n'
  else
    SKIP_MEDIUM="" run /tmp
    check "a DEST under /tmp is refused whatever is mounted there" 1 "clears or recreates"
  fi

  run "${M}" --list;              check "--list on an empty medium says so" 0 "nothing on the medium"
  run "${M}" --verify-only;       check "--verify-only on an empty medium is not a proof" 1 "nothing to verify"
  run "${M}";                     check "the first copy lands and is proved" 0 "copied 20260908T000000Z"
  assert "the newest NAS set and the newest export travelled too" \
    '[[ "${OUT}" == *"copied 20260907T000000Z"* && "${OUT}" == *"copied config-20260911T000000Z"* ]]'
  assert "the newest wiki set travelled, into backups/wiki, and only the newest" \
    '[[ -f "${M}/backups/wiki/20260930T044500Z/MANIFEST" && ! -e "${M}/backups/wiki/20260929T044500Z" ]]'
  assert "only the newest COMPLETE set travelled, into the stack directory" \
    '[[ -d "${M}/backups/volumes/observability/20260908T000000Z" && ! -e "${M}/backups/volumes/observability/20260915T000000Z" && ! -e "${M}/backups/volumes/observability/20260901T000000Z" ]]'
  assert "the export carries its sha256 beside it" \
    '[[ -f "${M}/backups/firewall/config-20260911T000000Z.sops.yaml.sha256" ]]'

  run "${M}" --verify-only;       check "--verify-only proves what the medium holds" 0 "every set on the medium verifies"
  run "${M}";                     check "a second run re-verifies and has nothing new to copy" 0 "already holds"

  # A newer set appears here; the medium gets it and OFFSITE_KEEP=1 evicts the
  # old one — after the new one is complete, never before.
  fake_set "${SRC}/volumes" 20260920T000000Z backup-volumes.sh grafana-data loki-data
  run "${M}";                     check "a newer set replaces the old one" 0 "copied 20260920T000000Z"
  assert "OFFSITE_KEEP=1 evicted the older set and kept the newest" \
    '[[ ! -e "${M}/backups/volumes/observability/20260908T000000Z" && -f "${M}/backups/volumes/observability/20260920T000000Z/MANIFEST" ]]'

  # Tamper with one byte on the medium: the next verify must name it.
  #
  # The byte is FLIPPED, not set. This was `printf 'x' | dd ... seek=10`, and
  # the files it writes into are /dev/urandom — so one run in 256 per site
  # wrote the byte that was already there, the file did not change, the verify
  # correctly found nothing, and the fixture failed. Harmless while this suite
  # ran only under `make validate`; once #614 put it in front of every pull
  # request it became CI going red about one run in 128 for a reason no diff
  # could cause, which is the complaint #602 was filed over. Caught the first
  # day it gated a pull request, on the export site below.
  tamper() {  # <file> <offset> — change that byte to a different one, always
    local byte
    byte="$(dd if="$1" bs=1 skip="$2" count=1 status=none | od -An -tu1 | tr -d ' \n')"
    # shellcheck disable=SC2059  # the computed \NNN escape is the point
    printf "$(printf '\\%03o' "$(( (byte + 1) % 256 ))")" \
      | dd of="$1" bs=1 seek="$2" conv=notrunc status=none
  }
  tamper "${M}/backups/volumes/observability/20260920T000000Z/loki-data.tar.gz.age" 10
  run "${M}" --verify-only;       check "a tampered archive on the medium fails the verify" 1 "differs from its MANIFEST"
  run "${M}";                     check "a run does not copy over a medium that fails to verify" 1 "differs from its MANIFEST"
  # Repair by removing the bad set and letting the run copy again.
  rm -rf "${M}/backups/volumes/observability/20260920T000000Z"
  run "${M}";                     check "removing the bad set lets the run copy it again" 0 "copied 20260920T000000Z"

  # An export tampered with fails the same way.
  tamper "${M}/backups/firewall/config-20260911T000000Z.sops.yaml" 10
  run "${M}" --verify-only;       check "a tampered export on the medium fails the verify" 1 "differs from its recorded sha256"
  rm -f "${M}/backups/firewall/config-20260911T000000Z.sops.yaml" "${M}/backups/firewall/config-20260911T000000Z.sops.yaml.sha256"
  run "${M}";                     check "the export is copied again once removed" 0 "copied config-20260911T000000Z"

  # A copy that died between the MANIFEST and the rename leaves a .part WITH a
  # MANIFEST, from a stamp no later run will write again (#613). It used to
  # present as a set, fail verify_set_dir on its name, and refuse every visit
  # after it; an export's .part of an older stamp was simply immortal.
  P="${M}/backups/volumes/observability/20260801T000000Z.part"
  mkdir -p "${P}"
  cp "${SRC}/volumes/20260901T000000Z/"* "${P}/"
  head -c 2048 /dev/urandom > "${M}/backups/firewall/config-20260801T000000Z.sops.yaml.part"
  # copy_export writes the sidecar before the rename (#612), so a copy that
  # died between the two leaves a .sha256 whose export never arrived. Swept
  # with the .part, or it outlives it: retention only removes the sidecars of
  # exports it can see.
  printf '0  config-20260801T000000Z.sops.yaml\n' > "${M}/backups/firewall/config-20260801T000000Z.sops.yaml.sha256"
  run "${M}" --verify-only;       check "a dead copy's .part with a MANIFEST is not a set to verify" 0 "every set on the medium verifies"
  run "${M}";                     check "a dead copy's .part does not wedge the next visit" 0 "already holds"
  assert "the run removed both leftovers and nothing else" \
    '[[ ! -e "${P}" && ! -e "${M}/backups/firewall/config-20260801T000000Z.sops.yaml.part" && ! -e "${M}/backups/firewall/config-20260801T000000Z.sops.yaml.sha256" && -f "${M}/backups/volumes/observability/20260920T000000Z/MANIFEST" && -f "${M}/backups/firewall/config-20260911T000000Z.sops.yaml.sha256" ]]'

  # #612 is an ordering inside copy_export with no failure a fixture can
  # provoke — the window is a medium pulled before the kernel flushes. So the
  # order is read from the source: the sidecar is written before the sync, and
  # the sync comes before the rename that makes the export visible.
  # shellcheck disable=SC2034  # read inside assert's eval string
  order="$(sed -n '/^copy_export()/,/^}/p' "${BASH_SOURCE[0]}" | sed -nE \
    -e 's/.*> "\$\{FW_DST\}\/\$\{name\}\.sha256".*/sha256/p' \
    -e 's/^ *sync -f .*/sync/p' -e 's/^ *mv -- .*/mv/p' | tr '\n' ' ')"
  assert "copy_export writes the sha256, then syncs, then renames" '[[ ${order} == "sha256 sync mv " ]]'

  # --prune deletes on the medium, so it takes the lock a copy runs under. With
  # the lock held elsewhere and no wait, it must refuse before touching
  # anything — here, the .part a live copy would be writing into.
  mkdir -p "${M}/backups/volumes/observability/20260925T000000Z.part"
  exec 7>"${T}/homelab-backups.lock"
  flock 7
  LOCK_WAIT_FOR_TEST=0 run "${M}" --prune
  check "--prune refuses while a copy holds the backups lock" 1 "backups lock"
  assert "and the live copy's .part is untouched" '[[ -d "${M}/backups/volumes/observability/20260925T000000Z.part" ]]'
  exec 7>&-
  run "${M}" --prune;             check "--prune runs once the lock is free" 0 "removing 20260925T000000Z.part"

  # A stray on the medium is counted and never touched.
  mkdir -p "${M}/backups/volumes/observability/not-a-stamp"
  run "${M}" --prune;             check "a stray directory on the medium is reported, not removed" 0 "not-a-stamp"
  assert "the stray is still there" '[[ -d "${M}/backups/volumes/observability/not-a-stamp" ]]'

  # A kind with nothing complete under it (#611). The run must copy the kinds
  # that DO exist — refusing the whole visit would strand two good sets — and
  # must still not exit 0, because exit 0 is what run-scheduled.sh records as a
  # proof and what buys ninety days of OffsiteCopyStale silence.
  SRC2="${T}/backups-no-nas"; M2="${T}/medium-no-nas"
  mkdir -p "${SRC2}/volumes" "${SRC2}/nas" "${SRC2}/wiki" "${SRC2}/firewall" "${M2}"
  fake_set "${SRC2}/volumes" 20260921T000000Z backup-volumes.sh grafana-data
  fake_set "${SRC2}/wiki" 20260921T000000Z backup-wiki.sh wiki-db
  fake_export "${SRC2}/firewall/config-20260921T000000Z.sops.yaml"

  SRC_FOR_TEST="${SRC2}" run "${M2}"
  check "a missing kind is named, not summarised as a proof" 1 "NOT held: nas"
  assert "the kinds that do exist still travelled" \
    '[[ "${OUT}" == *"copied 20260921T000000Z"* && "${OUT}" == *"copied config-20260921T000000Z"* ]]'
  assert "the medium really did receive them" \
    '[[ -f "${M2}/backups/volumes/observability/20260921T000000Z/MANIFEST" && -f "${M2}/backups/firewall/config-20260921T000000Z.sops.yaml.sha256" ]]'
  assert "the green line names what is held rather than claiming each kind" \
    '[[ "${OUT}" == *"the medium holds volumes, wiki, firewall"* && "${OUT}" != *"newest of each kind"* ]]'

  # The second run reaches the OTHER terminal path — everything present is
  # already on the medium, nothing to copy — which made the same false claim
  # and is not the one #611 cites.
  SRC_FOR_TEST="${SRC2}" run "${M2}"
  check "nothing to copy is not a proof either while a kind is missing" 1 "NOT held: nas"
  assert "and it does not buy silence" \
    '[[ "${OUT}" == *"does not buy ninety days"* ]]'

  # The same tree with the gap filled proves the refusal is the missing kind
  # and not the fixture: one file appears, and the run goes green.
  fake_set "${SRC2}/nas" 20260921T000000Z backup-nas.sh jellyfin-config
  SRC_FOR_TEST="${SRC2}" run "${M2}"
  check "filling the gap restores the proof" 0 "the medium holds the newest of each kind, proved"

  # The wiki is a kind like the others (#251): a medium without a wiki set is
  # not a proof either, and a wiki set encrypted to one key of two is not fit.
  SRC5="${T}/backups-no-wiki"; M5="${T}/medium-no-wiki"
  mkdir -p "${SRC5}/volumes" "${SRC5}/nas" "${SRC5}/wiki" "${SRC5}/firewall" "${M5}"
  fake_set "${SRC5}/volumes" 20260930T000000Z backup-volumes.sh grafana-data
  fake_set "${SRC5}/nas" 20260930T000000Z backup-nas.sh jellyfin-config
  fake_export "${SRC5}/firewall/config-20260930T000000Z.sops.yaml"
  SRC_FOR_TEST="${SRC5}" run "${M5}"
  check "a missing wiki set is named, not summarised as a proof" 1 "NOT held: wiki — nothing complete under ${SRC5}/wiki, run \`make backup-wiki\`"
  SET_RECIPIENTS="${K1}" fake_set "${SRC5}/wiki" 20260930T044500Z backup-wiki.sh wiki-db
  SRC_FOR_TEST="${SRC5}" run "${M5}"
  check "a wiki set one key cannot open is not copied, and not a proof" 1 "NOT held: wiki — 20260930T044500Z is not encrypted to ${K2}"
  assert "and it is not on the medium" '[[ ! -e "${M5}/backups/wiki/20260930T044500Z" ]]'
  fake_set "${SRC5}/wiki" 20260930T054500Z backup-wiki.sh wiki-db
  SRC_FOR_TEST="${SRC5}" run "${M5}"
  check "a fit wiki set restores the proof" 0 "the medium holds the newest of each kind, proved"

  # WHO CAN OPEN WHAT TRAVELS — #573's first visit, as fixtures. The medium's
  # key is K2. A volume set from before K2 was a recipient, and an export
  # encrypted to K1 alone (backup-firewall.sh's first-key bug), both hash
  # perfectly and neither opens with the key beside them.
  SRC3="${T}/backups-stale"; M3="${T}/medium-stale"
  mkdir -p "${SRC3}/volumes" "${SRC3}/nas" "${SRC3}/wiki" "${SRC3}/firewall" "${M3}"
  SET_RECIPIENTS="${K1}" fake_set "${SRC3}/volumes" 20260920T033007Z backup-volumes.sh grafana-data
  fake_set "${SRC3}/nas" 20260922T223845Z backup-nas.sh jellyfin-config
  fake_set "${SRC3}/wiki" 20260922T044500Z backup-wiki.sh wiki-db
  SET_RECIPIENTS="${K1}" fake_export "${SRC3}/firewall/config-20260923T043134Z.sops.yaml"
  SRC_FOR_TEST="${SRC3}" run "${M3}"
  check "a set made before a recipient was added is not a proof" 1 "NOT held: volumes — 20260920T033007Z is not encrypted to ${K2}"
  assert "an export encrypted to one key of two is named the same way" \
    '[[ "${OUT}" == *"NOT held: firewall — config-20260923T043134Z.sops.yaml is not encrypted to ${K2}"* ]]'
  assert "neither was copied, and the fit NAS set was" \
    '[[ ! -e "${M3}/backups/volumes/observability/20260920T033007Z" && ! -e "${M3}/backups/firewall/config-20260923T043134Z.sops.yaml" && -f "${M3}/backups/nas/20260922T223845Z/MANIFEST" ]]'

  # A medium that already holds an unfit set, from a visit before this check
  # existed: --verify-only fails on it, and a copy run with a fit set replaces
  # it rather than being wedged by it.
  mkdir -p "${M3}/backups/volumes/observability"
  cp -R "${SRC3}/volumes/20260920T033007Z" "${M3}/backups/volumes/observability/"
  SRC_FOR_TEST="${SRC3}" run "${M3}" --verify-only
  check "--verify-only fails on an unfit newest set on the medium" 1 "on the medium, volumes: 20260920T033007Z is not encrypted to ${K2}"
  fake_set "${SRC3}/volumes" 20260923T213613Z backup-volumes.sh grafana-data
  fake_export "${SRC3}/firewall/config-20260923T220000Z.sops.yaml"
  SRC_FOR_TEST="${SRC3}" run "${M3}"
  check "fit sets replace the unfit one, and the proof is recorded" 0 "the medium holds the newest of each kind, proved"
  assert "the unfit set was pruned, not left beside the key that cannot open it" \
    '[[ ! -e "${M3}/backups/volumes/observability/20260920T033007Z" && -f "${M3}/backups/volumes/observability/20260923T213613Z/MANIFEST" ]]'

  # A MANIFEST from before the recipient line existed says nothing about who
  # opens it, and nothing is not a yes.
  SRC4="${T}/backups-norecip"; M4="${T}/medium-norecip"
  mkdir -p "${SRC4}/volumes" "${SRC4}/nas" "${SRC4}/wiki" "${SRC4}/firewall" "${M4}"
  fake_set "${SRC4}/volumes" 20260923T000000Z backup-volumes.sh grafana-data
  sed -i '/^recipient\t/d' "${SRC4}/volumes/20260923T000000Z/MANIFEST"
  fake_set "${SRC4}/nas" 20260923T000000Z backup-nas.sh jellyfin-config
  fake_set "${SRC4}/wiki" 20260923T000000Z backup-wiki.sh wiki-db
  fake_export "${SRC4}/firewall/config-20260923T000000Z.sops.yaml"
  SRC_FOR_TEST="${SRC4}" run "${M4}"
  check "a set that records no recipients is not a proof" 1 "records no recipients"

  # The newest volume set under backups/volumes is another stack's: it is not
  # filed under this STACK's directory on the medium.
  SRC9="${T}/backups-foreign"; M9="${T}/medium-foreign"
  mkdir -p "${SRC9}/volumes" "${SRC9}/nas" "${SRC9}/wiki" "${SRC9}/firewall" "${M9}"
  fake_set "${SRC9}/volumes" 20260924T000000Z backup-volumes.sh vaultwarden-data
  sed -i 's/^stack\tobservability$/stack\tsensitive/' "${SRC9}/volumes/20260924T000000Z/MANIFEST"
  fake_set "${SRC9}/nas" 20260924T000000Z backup-nas.sh jellyfin-config
  fake_set "${SRC9}/wiki" 20260924T044500Z backup-wiki.sh wiki-db
  fake_export "${SRC9}/firewall/config-20260924T000000Z.sops.yaml"
  SRC_FOR_TEST="${SRC9}" run "${M9}"
  check "another stack's volume set is not filed under this STACK, and not a proof" 1 \
    "NOT held: volumes — 20260924T000000Z's MANIFEST names stack 'sensitive', not observability"
  assert "it was not copied" '[[ ! -e "${M9}/backups/volumes/observability/20260924T000000Z" ]]'

  # The real lookup, with no OFFSITE_RECIPIENTS: what prometheus writes is
  # sealed to the .sops.yaml backup rule (ADR-0206), so a set sealed to those
  # keys travels, and one sealed to the stack's secrets recipients (the
  # catch-all, which holds prometheus's own key) does not.
  BACKUP_KEYS="$("${REPO_ROOT}/scripts/key-recipients.sh" --list --backups | paste -sd, -)"
  STACK_KEYS="$("${REPO_ROOT}/scripts/key-recipients.sh" --list --stack observability | paste -sd, -)"
  if [[ -n ${BACKUP_KEYS} && -n ${STACK_KEYS} && ${BACKUP_KEYS} != "${STACK_KEYS}" ]]; then
    SRC7="${T}/backups-realkeys"; M7="${T}/medium-realkeys"
    mkdir -p "${SRC7}/volumes" "${SRC7}/nas" "${SRC7}/wiki" "${SRC7}/firewall" "${M7}"
    SET_RECIPIENTS="${BACKUP_KEYS}" fake_set "${SRC7}/volumes" 20261212T033000Z backup-volumes.sh grafana-data
    SET_RECIPIENTS="${BACKUP_KEYS}" fake_set "${SRC7}/nas" 20261212T033000Z backup-nas.sh jellyfin-config
    SET_RECIPIENTS="${BACKUP_KEYS}" fake_set "${SRC7}/wiki" 20261212T044500Z backup-wiki.sh wiki-db
    SET_RECIPIENTS="${BACKUP_KEYS}" fake_export "${SRC7}/firewall/config-20261212T043000Z.sops.yaml"
    RECIP_FOR_TEST="" SRC_FOR_TEST="${SRC7}" run "${M7}"
    check "sets sealed to the backup rule travel, read through key-recipients.sh" 0 "the medium holds the newest of each kind, proved"
    SRC8="${T}/backups-stackkeys"; M8="${T}/medium-stackkeys"
    mkdir -p "${SRC8}/volumes" "${SRC8}/nas" "${SRC8}/wiki" "${SRC8}/firewall" "${M8}"
    SET_RECIPIENTS="${STACK_KEYS}" fake_set "${SRC8}/volumes" 20261212T033000Z backup-volumes.sh grafana-data
    SET_RECIPIENTS="${BACKUP_KEYS}" fake_set "${SRC8}/nas" 20261212T033000Z backup-nas.sh jellyfin-config
    SET_RECIPIENTS="${BACKUP_KEYS}" fake_set "${SRC8}/wiki" 20261212T044500Z backup-wiki.sh wiki-db
    SET_RECIPIENTS="${BACKUP_KEYS}" fake_export "${SRC8}/firewall/config-20261212T043000Z.sops.yaml"
    RECIP_FOR_TEST="" SRC_FOR_TEST="${SRC8}" run "${M8}"
    check "a volume set sealed to the stack's secrets recipients, not the backup rule, does not travel" 1 "NOT held: volumes"
  else
    printf '\033[0;31m  FAIL\033[0m %s\n' "key-recipients.sh could not tell the backup rule from the stack's recipients"
    fail=1
  fi

  KEEP_FOR_TEST=0 run "${M}" --list; check "OFFSITE_KEEP=0 is rejected" 1 "OFFSITE_KEEP must be a positive integer"
  exit "${fail}"
fi

# ---------------------------------------------------------------------------
# Library
# ---------------------------------------------------------------------------
# backup-volumes.sh is sourced for the set helpers, the MANIFEST readers,
# is_stamp(), the colours, die() and need(); it returns at its source guard
# before parsing arguments. VOL_OFFHOST is set first only because it validates
# that value while loading and the environment file the timers share could
# hand it something unrelated to this run; nothing here ever contacts it.
STACK="${STACK:-observability}"
VOL_OFFHOST="atropos@10.0.99.30:backups/volumes/${STACK}"
# shellcheck source=scripts/backup-volumes.sh
source "${REPO_ROOT}/scripts/backup-volumes.sh"
# The refusals and the set's copy, proof and retention.
# shellcheck source=scripts/medium.sh
source "${REPO_ROOT}/scripts/medium.sh"

SOURCE_ROOT="${OFFSITE_SOURCE:-${REPO_ROOT}/backups}"
OFFSITE_KEEP="${OFFSITE_KEEP:-1}"

# Rejected rather than clamped, as backup-firewall.sh rejects FW_KEEP: a
# mistyped value is not a request to empty the medium.
if ! [[ ${OFFSITE_KEEP} =~ ^[0-9]+$ ]] || ((OFFSITE_KEEP < 1)); then
  die "OFFSITE_KEEP must be a positive integer, got '${OFFSITE_KEEP}'"
fi

usage() { sed -n 's|^# \{0,1\}||; /^Usage:/,/^$/p' "$0" | head -20; }

# ---------------------------------------------------------------------------
# Arguments
# ---------------------------------------------------------------------------
MODE=copy
DEST=""
while (($#)); do
  case "$1" in
    --list)        MODE=list ;;
    --verify-only) MODE=verify ;;
    --prune)       MODE=prune ;;
    -h|--help)     usage; exit 0 ;;
    --*)           usage >&2; die "unknown argument: $1" ;;
    *)             [[ -z ${DEST} ]] || die "one DEST only, got '${DEST}' and '$1'"; DEST="$1" ;;
  esac
  shift
done

if [[ -z ${DEST} ]]; then
  usage >&2
  printf '\nusage: mount the medium, then:  make backup-offsite DEST=/path/to/the/medium\n' >&2
  exit 2
fi

need sha256sum
need cmp
need df

# ---------------------------------------------------------------------------
# The destination has to be somewhere else
# ---------------------------------------------------------------------------
[[ -d ${DEST} ]] || die "no such directory: ${DEST}
Mount the medium first. The path is a directory on it, not a device."
DEST_ABS="$(cd "${DEST}" && pwd -P)"

# 1-3. Not inside this repository, not RAM, not a tree this host clears, not
# the sets' own filesystem; then advice. scripts/medium.sh carries each
# refusal and the 2026-09-21 /dev/shm run that made them refusals. The
# self-test sets OFFSITE_UNSAFE_SKIP_MEDIUM_CHECKS to reach the copy fixtures —
# a real stand-in medium needs a loop mount, which needs root, which CI does
# not have — and asserts each refusal with it unset.
medium_refuse "${DEST_ABS}" "${SOURCE_ROOT}" "$([[ -n ${OFFSITE_UNSAFE_SKIP_MEDIUM_CHECKS:-} ]] && echo 1 || echo 0)" \
  OffsiteCopyStale docs/runbooks/copy-the-backups-offsite.md \
  "the spare HOUSEHOLD drive that carries the offsite copy (ADR-0132)"

# ---------------------------------------------------------------------------
# The four kinds
# ---------------------------------------------------------------------------
VOL_SRC="${SOURCE_ROOT}/volumes"
NAS_SRC="${SOURCE_ROOT}/nas"
WIKI_SRC="${SOURCE_ROOT}/wiki"
FW_SRC="${SOURCE_ROOT}/firewall"
VOL_DST="${DEST_ABS}/backups/volumes/${STACK}"
NAS_DST="${DEST_ABS}/backups/nas"
WIKI_DST="${DEST_ABS}/backups/wiki"
FW_DST="${DEST_ABS}/backups/firewall"

# sets_in and all_dirs_in are scripts/medium.sh's.
exports_in()   { find "$1" -mindepth 1 -maxdepth 1 -type f -name 'config-*.sops.yaml' -printf '%f\n' 2>/dev/null | sort -r; }
is_export()    { [[ $1 =~ ^config-[0-9]{8}T[0-9]{6}Z\.sops\.yaml$ ]]; }

# ---------------------------------------------------------------------------
# Who can open what travels
# ---------------------------------------------------------------------------
# A hash proves the bytes on the medium are the bytes that were written. It
# does not prove the keys that must open them can. Since ADR-0132 the drive
# holds no key, and a restore from it needs one of the recipients of
# .sops.yaml's backup rule. Each archive is encrypted to the recipients
# its stack's secrets file listed WHEN THE BACKUP RAN. So a set made before a
# recipient was added cannot be opened by that recipient, however well it
# hashes.
#
# Measured, not supposed: the first visit, 2026-09-23 (#573), carried volume
# set 20260920T033007Z. The medium's key, age19mkg76v0…, had been added on
# 2026-09-22. Every hash matched, the run printed its green line, and the key
# on the medium could not open the set beside it. The firewall export was worse:
# backup-firewall.sh encrypted to the FIRST key of its rule only, so no export
# ever opened with the second recipient.
#
# Both halves are read without decrypting anything. A set's MANIFEST carries a
# `recipient` line, the comma-joined keys backup-volumes.sh and backup-nas.sh
# encrypted to. An export's own `sops:` block lists its recipients in
# plaintext, the same metadata key-recipients.sh reads. Against them: the keys
# the backup scripts encrypt that kind to now. A set is fit to travel when
# every one of those opens it. A key it names that has since been removed does
# no harm, so the test is "none missing", not "equal".
#
# Which keys, by ADR-0206: everything prometheus writes (its volume sets, the
# NAS's, the wiki's and the firewall's exports) is sealed to the .sops.yaml
# backup rule, the operator's key and the offline medium's, as
# backup-volumes.sh's recipients() does. Only trinity's sensitive sets keep
# their stack's own two. Reading the stack's secrets file instead, as this did
# until 2026-12-21, wanted prometheus's own key in every set, and ADR-0206 put
# it in none: every set written since would have been refused as unfit.
#
# OFFSITE_RECIPIENTS overrides the "now" list, comma-joined. Only the
# self-test sets it, because its fake sets are sealed to fake keys.
current_recipients() {  # <stack>
  if [[ -n ${OFFSITE_RECIPIENTS:-} ]]; then
    tr ',' '\n' <<<"${OFFSITE_RECIPIENTS}"
    return
  fi
  case "$1" in
    sensitive) "${REPO_ROOT}/scripts/key-recipients.sh" --list --stack "$1" 2>/dev/null || true ;;
    *)         "${REPO_ROOT}/scripts/key-recipients.sh" --list --backups 2>/dev/null || true ;;
  esac
}
set_recipients()    { manifest_field "$1" recipient | tr ',' '\n'; }
export_recipients() { grep -oE 'recipient: age1[a-z0-9]+' "$1" 2>/dev/null | cut -d' ' -f2 || true; }


# One sentence naming why a set or export is unfit to travel, or nothing when
# every current recipient opens it. WANT_VOL, WANT_EST and WANT_WIKI are read
# once, below, before either path that calls this.
#
# A volume set must also be STACK's: backups/volumes is one directory for every
# stack on the host, and the newest set in it is filed under volumes/${STACK}
# on the medium, so a run under the wrong STACK would file another stack's set
# there, and with OFFSITE_KEEP=1 evict the right one. Its MANIFEST names its
# stack (refuse_foreign_sets in backup-volumes.sh holds the off-host copy to
# the same line).
unfit() {  # <volumes|nas|wiki|firewall> <set dir or export file>
  local kind="$1" p="$2" have want missing stack
  if [[ ${kind} == volumes ]]; then
    stack="$(manifest_field "${p}" stack)"
    if [[ ${stack} != "${STACK}" ]]; then
      printf "%s's MANIFEST names stack '%s', not %s, so it is not filed under volumes/%s\n" \
        "$(basename "${p}")" "${stack:-<none>}" "${STACK}" "${STACK}"
      return
    fi
  fi
  case "${kind}" in
    volumes)  have="$(set_recipients "${p}")";    want="${WANT_VOL}" ;;
    nas)      have="$(set_recipients "${p}")";    want="${WANT_EST}" ;;
    wiki)     have="$(set_recipients "${p}")";    want="${WANT_WIKI}" ;;
    firewall) have="$(export_recipients "${p}")"; want="${WANT_EST}" ;;
  esac
  if [[ -z ${have//[[:space:]]/} ]]; then
    printf '%s records no recipients, so which keys open it is unknown\n' "$(basename "${p}")"
    return
  fi
  missing="$(cannot_open "${have}" "${want}")"
  [[ -z ${missing} ]] || printf '%s is not encrypted to %s, so that key cannot open it\n' \
    "$(basename "${p}")" "$(paste -sd, <<<"${missing}")"
}

# ---------------------------------------------------------------------------
# Proof: an export hashes to its sidecar. A set's proof, verify_set_dir, is
# scripts/medium.sh's.
# ---------------------------------------------------------------------------
verify_export_file() {  # <export on the medium>
  local f="$1" want got
  [[ -f ${f}.sha256 ]] || { red "${f} has no .sha256 beside it — not written by this script, or half-copied"; return 1; }
  want="$(cut -d' ' -f1 "${f}.sha256")"
  got="$(sha256sum -- "${f}" | cut -d' ' -f1)"
  if [[ ${got} != "${want}" ]]; then
    red "${f} differs from its recorded sha256 (${got:0:12}… on the medium, ${want:0:12}… recorded)"
    return 1
  fi
  return 0
}

# Every complete thing on the medium. Returns 1 if anything differs, 2 if
# there was nothing to check at all — --verify-only treats an empty medium as
# not a proof, and the copy path treats it as a first visit.
verify_medium() {
  local d f n=0 failed=0
  while read -r d; do
    [[ -n ${d} ]] || continue
    verify_set_dir "${d}" || failed=1
    n=$((n + 1))
  done < <(sets_in "${VOL_DST}"; sets_in "${NAS_DST}"; sets_in "${WIKI_DST}")
  while read -r f; do
    [[ -n ${f} ]] || continue
    verify_export_file "${FW_DST}/${f}" || failed=1
    n=$((n + 1))
  done < <(exports_in "${FW_DST}")
  ((n)) || return 2

  # The newest of each kind is what a successor would reach for, so that is
  # what has to open with the key on the medium. Under --verify-only an unfit
  # one fails the proof. On a copy run it is only noted here: the copy below
  # replaces it if a fit set exists, and names it NOT held if not. Failing it
  # here would wedge the very visit that repairs it.
  local kind newest why
  for kind in volumes nas wiki firewall; do
    case "${kind}" in
      volumes)  newest="$(sets_in "${VOL_DST}" | head -1)" ;;
      nas)      newest="$(sets_in "${NAS_DST}" | head -1)" ;;
      wiki)     newest="$(sets_in "${WIKI_DST}" | head -1)" ;;
      firewall) newest="$(exports_in "${FW_DST}" | head -1)"; newest="${newest:+${FW_DST}/${newest}}" ;;
    esac
    [[ -n ${newest} ]] || continue
    why="$(unfit "${kind}" "${newest}")"
    [[ -n ${why} ]] || continue
    if [[ ${MODE} == verify ]]; then
      red "on the medium, ${kind}: ${why}. Run the copy with a set made since the key was added."
      failed=1
    else
      warn "on the medium, ${kind}: ${why} — replaced below if a newer set opens with every key"
    fi
  done
  ((failed)) && return 1
  green "every set on the medium verifies — ${n} item(s): each archive hashes to its MANIFEST entry, each export to its sha256"
  return 0
}

# ---------------------------------------------------------------------------
# Copy. A set's, copy_set, is scripts/medium.sh's: into a .part name, MANIFEST
# last, then renamed. An export's is the same shape with a sidecar.
# ---------------------------------------------------------------------------
copy_export() {  # <local export file>
  local src="$1" name sha
  name="$(basename "${src}")"
  is_export "${name}" || { red "refusing to copy an export with an unexpected name: ${name}"; return 1; }
  mkdir -p -- "${FW_DST}"
  sha="$(sha256sum -- "${src}" | cut -d' ' -f1)"
  cp -- "${src}" "${FW_DST}/${name}.part"
  # The sidecar before the flush, not after it: verify_export_file fails an
  # export with no .sha256, and a failed verify stops the whole next visit. A
  # medium pulled before a late sidecar reached it would take the volume and
  # NAS sets down with the export, ninety days on (#612). copy_set has the same
  # order — everything written, then sync, then the rename.
  printf '%s  %s\n' "${sha}" "${name}" > "${FW_DST}/${name}.sha256"
  sync -f "${FW_DST}" 2>/dev/null || sync
  mv -- "${FW_DST}/${name}.part" "${FW_DST}/${name}"
  cmp -s -- "${src}" "${FW_DST}/${name}" || { red "${name}: the copy on the medium is not byte-identical"; return 1; }
  green "copied ${name} to ${FW_DST} — byte-identical, sha256 recorded beside it"
}

# ---------------------------------------------------------------------------
# Retention on the medium: OFFSITE_KEEP per kind, newest never, only names
# this script writes, strays counted and never touched.
# ---------------------------------------------------------------------------
prune_kind() { prune_sets "$1" "${OFFSITE_KEEP}"; }  # <kind dir on the medium>

prune_exports() {
  local -a names=()
  [[ -d ${FW_DST} ]] || return 0
  mapfile -t names < <(exports_in "${FW_DST}")
  local n
  if ((${#names[@]} > OFFSITE_KEEP)); then
    for n in "${names[@]:OFFSITE_KEEP}"; do
      is_export "${n}" || { red "refusing to prune ${n}"; continue; }
      info "pruning ${n} from ${FW_DST}"
      rm -f -- "${FW_DST}/${n}" "${FW_DST}/${n}.sha256"
    done
  fi
}

# Leftovers of copies that died, of any stamp. copy_set only ever cleared the
# .part of the stamp it was about to write, so one from an older stamp was
# immortal: prune_kind counted it as a stray and left it, and it held up to a
# volume set's worth of a medium whose floor is a few gigabytes (#613). Only
# the names this script writes are matched — <stamp>.part directories,
# <export>.part files, and the <export>.sha256 of an export that is not there.
# copy_export writes that sidecar before its rename (#612), so a copy that died
# between the two leaves one, and prune_exports only ever removes the sidecars
# of exports it can list.
#
# NOT SAFE ALONGSIDE A COPY: a live copy's .part matches too. Both callers run
# under the `backups` lock — the copy path because the Makefile wraps it in
# run-scheduled.sh --lock backups, --prune because it takes that lock itself.
sweep_parts() {
  local x base
  sweep_set_parts "${VOL_DST}" "${NAS_DST}" "${WIKI_DST}"
  [[ -d ${FW_DST} ]] || return 0
  while read -r x; do
    [[ -n ${x} ]] || continue
    base="${x%.part}"
    is_export "${base}" || continue
    info "removing ${x} from ${FW_DST} — a copy that did not finish"
    rm -f -- "${FW_DST:?}/${x}"
  done < <(find "${FW_DST}" -mindepth 1 -maxdepth 1 -type f -name '*.part' -printf '%f\n' 2>/dev/null)
  while read -r x; do
    [[ -n ${x} ]] || continue
    base="${x%.sha256}"
    is_export "${base}" || continue
    [[ -e ${FW_DST}/${base} ]] && continue
    info "removing ${x} from ${FW_DST} — the sidecar of an export that never arrived"
    rm -f -- "${FW_DST:?}/${x}"
  done < <(find "${FW_DST}" -mindepth 1 -maxdepth 1 -type f -name '*.sha256' -printf '%f\n' 2>/dev/null)
}

prune_medium() { sweep_parts; prune_kind "${VOL_DST}"; prune_kind "${NAS_DST}"; prune_kind "${WIKI_DST}"; prune_exports; }

# ---------------------------------------------------------------------------
# --list
# ---------------------------------------------------------------------------
list_side() {  # <label> <vol dir> <nas dir> <wiki dir> <fw dir>
  local label="$1" v="$2" n="$3" w="$4" f="$5" x c=0
  info "${label}"
  while read -r x; do [[ -n ${x} ]] && { printf '  volumes/%s\t%s\n' "${STACK}" "$(basename "${x}")"; c=$((c + 1)); }; done < <(sets_in "${v}")
  while read -r x; do [[ -n ${x} ]] && { printf '  nas\t\t%s\n' "$(basename "${x}")"; c=$((c + 1)); }; done < <(sets_in "${n}")
  while read -r x; do [[ -n ${x} ]] && { printf '  wiki\t\t%s\n' "$(basename "${x}")"; c=$((c + 1)); }; done < <(sets_in "${w}")
  while read -r x; do [[ -n ${x} ]] && { printf '  firewall\t%s\n' "${x}"; c=$((c + 1)); }; done < <(exports_in "${f}")
  ((c)) || printf '  (nothing)\n'
  return 0
}

if [[ ${MODE} == list ]]; then
  list_side "complete here, newest first (${SOURCE_ROOT})" "${VOL_SRC}" "${NAS_SRC}" "${WIKI_SRC}" "${FW_SRC}"
  if [[ -d ${DEST_ABS}/backups ]]; then
    list_side "on the medium (${DEST_ABS}/backups), keeping ${OFFSITE_KEEP} of each" "${VOL_DST}" "${NAS_DST}" "${WIKI_DST}" "${FW_DST}"
  else
    info "nothing on the medium yet (${DEST_ABS}/backups does not exist)"
  fi
  exit 0
fi

# Who must be able to open what travels, read once for both paths below.
# Volumes are sealed by the stack's rule in current_recipients(); the NAS and
# wiki sets and the firewall export are always prometheus's, so always the
# backup rule's (backup-nas.sh, backup-wiki.sh and backup-firewall.sh read
# key-recipients.sh --list --backups).
if [[ ${MODE} == verify || ${MODE} == copy ]]; then
  WANT_VOL="$(current_recipients "${STACK}")"
  WANT_EST="$(current_recipients observability)"
  WANT_WIKI="${WANT_EST}"
  [[ -n ${WANT_VOL} && -n ${WANT_EST} && -n ${WANT_WIKI} ]] \
    || die "could not read who can open the secrets now (scripts/key-recipients.sh --list), so whether the sets open with the key on the medium cannot be checked"
fi

if [[ ${MODE} == verify ]]; then
  rc=0
  verify_medium || rc=$?
  case "${rc}" in
    0) exit 0 ;;
    2) red "nothing to verify on the medium — ${DEST_ABS}/backups holds no complete set"; exit 1 ;;
    *) red "the medium does not verify. A set that differs is not repaired here: remove that one directory (or export) on the medium and run the copy again"; exit 1 ;;
  esac
fi

if [[ ${MODE} == prune ]]; then
  # The lock run-scheduled.sh --lock backups takes for a copy, by the same
  # file, so a prune waits for a copy in progress instead of sweeping its
  # .part (and a copy started during a prune waits for it). Only here: the
  # copy path already runs inside that lock when made through the Makefile,
  # and taking it again on a second descriptor would wait on itself.
  lock_file="${HOMELAB_LOCK_DIR:-/run/lock}/homelab-backups.lock"
  exec 8>"${lock_file}" || die "cannot open ${lock_file}"
  flock -w "${OFFSITE_LOCK_WAIT:-900}" 8 \
    || die "another job holds the backups lock (${lock_file}) — a copy or a backup is running; --prune waits for it rather than sweeping under it"
  prune_medium
  exit 0
fi

# ---------------------------------------------------------------------------
# The copy of record: re-verify, copy what is missing, prove, prune
# ---------------------------------------------------------------------------
rc=0
verify_medium || rc=$?
case "${rc}" in
  0) ;;
  2) info "first visit — nothing on the medium to re-verify" ;;
  *) die "the medium does not verify, so nothing is written to it. Remove the set (or export) named above from the medium and run again." ;;
esac
# Before the room check, which would otherwise count a dead copy's bytes
# against the live one and refuse it.
sweep_parts

# What travels: the newest complete of each kind that the medium lacks.
newest_vol="$(sets_in "${VOL_SRC}" | head -1)"
newest_nas="$(sets_in "${NAS_SRC}" | head -1)"
newest_wiki="$(sets_in "${WIKI_SRC}" | head -1)"
newest_fw="$(exports_in "${FW_SRC}" | head -1)"
[[ -n ${newest_vol} || -n ${newest_nas} || -n ${newest_wiki} || -n ${newest_fw} ]] \
  || die "nothing complete under ${SOURCE_ROOT} — run the backups first (make backup, make backup-nas, make backup-wiki, make backup-firewall)"

# A kind whose newest set would not open with every current key is not
# copied: on this medium it would sit beside a key that cannot read it. It is
# named NOT held below, so the run records no proof.
unfit_vol=""; unfit_nas=""; unfit_wiki=""; unfit_fw=""
[[ -n ${newest_vol} ]] && unfit_vol="$(unfit volumes "${newest_vol}")"
[[ -n ${newest_nas} ]] && unfit_nas="$(unfit nas "${newest_nas}")"
[[ -n ${newest_wiki} ]] && unfit_wiki="$(unfit wiki "${newest_wiki}")"
[[ -n ${newest_fw} ]]  && unfit_fw="$(unfit firewall "${FW_SRC}/${newest_fw}")"

todo_vol=""; todo_nas=""; todo_wiki=""; todo_fw=""
need_bytes=0
if [[ -n ${unfit_vol} ]]; then
  red "not copying ${unfit_vol}"
elif [[ -n ${newest_vol} ]]; then
  if [[ -f ${VOL_DST}/$(basename "${newest_vol}")/MANIFEST ]]; then
    info "the medium already holds $(basename "${newest_vol}") (volumes/${STACK})"
  else
    todo_vol="${newest_vol}"; need_bytes=$((need_bytes + $(manifest_bytes "${newest_vol}")))
  fi
else
  warn "no complete volume set under ${VOL_SRC}"
fi
if [[ -n ${unfit_nas} ]]; then
  red "not copying ${unfit_nas}"
elif [[ -n ${newest_nas} ]]; then
  if [[ -f ${NAS_DST}/$(basename "${newest_nas}")/MANIFEST ]]; then
    info "the medium already holds $(basename "${newest_nas}") (nas)"
  else
    todo_nas="${newest_nas}"; need_bytes=$((need_bytes + $(manifest_bytes "${newest_nas}")))
  fi
else
  warn "no complete NAS set under ${NAS_SRC}"
fi
if [[ -n ${unfit_wiki} ]]; then
  red "not copying ${unfit_wiki}"
elif [[ -n ${newest_wiki} ]]; then
  if [[ -f ${WIKI_DST}/$(basename "${newest_wiki}")/MANIFEST ]]; then
    info "the medium already holds $(basename "${newest_wiki}") (wiki)"
  else
    todo_wiki="${newest_wiki}"; need_bytes=$((need_bytes + $(manifest_bytes "${newest_wiki}")))
  fi
else
  warn "no complete wiki set under ${WIKI_SRC}"
fi
if [[ -n ${unfit_fw} ]]; then
  red "not copying ${unfit_fw}"
elif [[ -n ${newest_fw} ]]; then
  if [[ -f ${FW_DST}/${newest_fw} && -f ${FW_DST}/${newest_fw}.sha256 ]]; then
    info "the medium already holds ${newest_fw} (firewall)"
  else
    todo_fw="${FW_SRC}/${newest_fw}"; need_bytes=$((need_bytes + $(stat -c %s "${todo_fw}")))
  fi
else
  warn "no firewall export under ${FW_SRC}"
fi

# WHICH KINDS ARE ABSENT, AND WHY THAT IS NOT A SUCCESS (#611)
#
# The warns above used to be the only trace a missing kind left. The run
# copied what it had, printed "the medium holds the newest of each kind" in
# green and exited 0 — so run-scheduled.sh recorded
# homelab_job_last_success_timestamp_seconds{homelab_job="offsite-copy"} and
# OffsiteCopyStale went quiet for ninety days over a medium that is missing a
# set. The sentence was false, and the silence was bought with it.
#
# The COPY is not refused. Someone who has never run `make backup-nas` should
# still be able to carry the other two off the estate, and a visit that carried
# two kinds is better than one that carried none. What is refused is the PROOF:
# a run with a kind absent copies everything it has, names what is missing, and
# exits non-zero, so the deadline keeps nagging until somebody fixes the gap
# rather than a warn scrolling past nobody.
#
# The kinds are named here rather than counted, because "3 of 4" does not
# tell the reader which one a successor will not find.
missing=()
held=()
if [[ -n ${unfit_vol} ]]; then missing+=("volumes — ${unfit_vol}; run \`make backup\` for a set every current key opens")
elif [[ -n ${newest_vol} ]]; then held+=("volumes")
else missing+=("volumes — nothing complete under ${VOL_SRC}, run \`make backup\`"); fi
if [[ -n ${unfit_nas} ]]; then missing+=("nas — ${unfit_nas}; run \`make backup-nas\` for a set every current key opens")
elif [[ -n ${newest_nas} ]]; then held+=("nas")
else missing+=("nas — nothing complete under ${NAS_SRC}, run \`make backup-nas\`"); fi
if [[ -n ${unfit_wiki} ]]; then missing+=("wiki — ${unfit_wiki}; run \`make backup-wiki\` for a set every current key opens")
elif [[ -n ${newest_wiki} ]]; then held+=("wiki")
else missing+=("wiki — nothing complete under ${WIKI_SRC}, run \`make backup-wiki\`"); fi
if [[ -n ${unfit_fw} ]]; then missing+=("firewall — ${unfit_fw}; run \`make backup-firewall\` for an export every current key opens")
elif [[ -n ${newest_fw} ]]; then held+=("firewall")
else missing+=("firewall — no export under ${FW_SRC}, run \`make backup-firewall\`"); fi

# Both terminal paths go through this. #611 cites only the one after the copy,
# but the "nothing to copy" path below made the same claim about the same
# kinds and exited 0 just as readily — a medium already holding two of three
# reported a clean proof on every subsequent run.
finish() {  # <green sentence, used only when nothing is missing>
  local m
  prune_medium
  if ((${#missing[@]} == 0)); then
    green "$1"
    exit 0
  fi
  # printf -v rather than a loop or `${held[*]}`: the format is applied once
  # even with no arguments, so the obvious "%s and " join prints " and volumes"
  # for a single kind. Trailing separator stripped instead.
  local list
  printf -v list '%s, ' "${held[@]}"
  list="${list%, }"
  green "the medium holds ${list:-nothing}, and that verifies."
  for m in "${missing[@]}"; do red "NOT held: ${m}"; done
  red "No proof is recorded while a kind is missing, so this run does not buy ninety days of OffsiteCopyStale silence."
  exit 1
}

if [[ -z ${todo_vol} && -z ${todo_nas} && -z ${todo_wiki} && -z ${todo_fw} ]]; then
  finish "the medium already holds the newest of each kind, and it verifies — nothing to copy"
fi

# Enough room, before the first byte. Refused rather than filled: a medium
# that fills mid-set leaves a .part and no MANIFEST, which is recoverable, but
# the newest set of one kind is then missing while the alert says proved.
avail="$(df --output=avail -B1 -- "${DEST_ABS}" | tail -1 | tr -d ' ')"
if [[ ${avail} =~ ^[0-9]+$ ]] && ((need_bytes > avail)); then
  die "not enough room on the medium: ${DEST_ABS} has $(human "${avail}") free and the copy needs $(human "${need_bytes}").
Prune it (make backup-offsite DEST=… ARGS=--prune), or bring a larger medium; nothing was written."
fi

failed=0
if [[ -n ${todo_vol} ]]; then mkdir -p -- "${VOL_DST}"; copy_set "${todo_vol}" "${VOL_DST}" || failed=1; fi
if [[ -n ${todo_nas} ]]; then mkdir -p -- "${NAS_DST}"; copy_set "${todo_nas}" "${NAS_DST}" || failed=1; fi
if [[ -n ${todo_wiki} ]]; then mkdir -p -- "${WIKI_DST}"; copy_set "${todo_wiki}" "${WIKI_DST}" || failed=1; fi
if [[ -n ${todo_fw} ]];  then copy_export "${todo_fw}" || failed=1; fi

if ((failed)); then
  red "the copy of record did not complete — the medium may hold a .part; the next run removes it and copies again"
  exit 1
fi

finish "the medium holds the newest of each kind, proved — offsite, not just off-host. Keep it out of the house."
