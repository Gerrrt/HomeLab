#!/usr/bin/env bash
#
# The Phoenix drill's stopwatch (ADR-0156, docs/runbooks/run-the-phoenix-drill.md).
#
#   scripts/phoenix-drill.sh start "<scope>"   start the clock; one drill at a time
#   scripts/phoenix-drill.sh mark "<phase>"    a phase just finished
#   scripts/phoenix-drill.sh status            what has been recorded so far
#   scripts/phoenix-drill.sh finish            stop the clock, print the As-run row
#                                              and the phase table, and archive
#   scripts/phoenix-drill.sh abort             drop a drill that will not finish
#   scripts/phoenix-drill.sh recorded [--within DAYS]
#                                              exit 0 if the runbook's As-run table
#                                              holds a row from the last DAYS (14)
#   scripts/phoenix-drill.sh --self-test
#
# It changes nothing in the lab. The drill is the runbook's steps, typed by a
# person. This only writes down when each one finished, so the time the
# rebuild took is measured rather than remembered, the way restore-the-
# firewall.md's "42 on the 2026-09-27 rehearsal" was.
#
# State lives in ${PHOENIX_DRILL_STATE:-~/.local/state/homelab/phoenix-drill}:
# current.tsv while a drill runs, and a dated copy once it finishes. One line
# per event: epoch seconds, a tab, and the scope or the phase name.
#
# PHOENIX_DRILL_NOW overrides the clock for the self-test, and for nothing
# else.
#
# THE DEADLINE. `recorded` is what `make phoenix-drill-record` runs on the
# monitoring host, under run-scheduled.sh as the job phoenix-drill, whose row
# in install-timers.sh gives it a hundred days: a quarter and a little more.
# A skipped drill then ages out into ScheduledJobStale instead of going
# unnoticed. It reads the As-run table on this checkout, so the record
# follows a row merged to main, never a drill only remembered.
# PHOENIX_DRILL_RUNBOOK points it at another copy, for the self-test.
set -euo pipefail

STATE="${PHOENIX_DRILL_STATE:-${HOME}/.local/state/homelab/phoenix-drill}"
RUNBOOK="${PHOENIX_DRILL_RUNBOOK:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/docs/runbooks/run-the-phoenix-drill.md}"
CURRENT="${STATE}/current.tsv"

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
now() { printf '%s\n' "${PHOENIX_DRILL_NOW:-$(date +%s)}"; }
utc() { date -u -d "@$1" '+%Y-%m-%d %H:%M'; }
dur() { printf '%dh %02dm' $(($1 / 3600)) $((($1 % 3600) / 60)); }

clean() {
  # A tab or a newline would break the record's columns.
  [[ -n "$1" && "$1" != *$'\t'* && "$1" != *$'\n'* && "$1" != *'|'* ]] \
    || die "a name must be non-empty, one line, with no tab and no '|'"
}

start() {
  clean "$1"
  [[ -e "${CURRENT}" ]] && die "a drill is already running (${CURRENT}); finish or abort it"
  mkdir -p "${STATE}"
  chmod 0700 "${STATE}"
  printf '%s\t%s\n' "$(now)" "$1" > "${CURRENT}"
  printf 'started: %s at %s UTC\n' "$1" "$(utc "$(now)")"
}

mark() {
  clean "$1"
  [[ -e "${CURRENT}" ]] || die "no drill is running; start one first"
  local t last
  t="$(now)"
  last="$(tail -n 1 "${CURRENT}" | cut -f1)"
  (( t >= last )) || die "the clock went backwards (${t} < ${last})"
  printf '%s\t%s\n' "${t}" "$1" >> "${CURRENT}"
  printf 'marked: %s, %s after the start\n' "$1" "$(dur $((t - $(head -n 1 "${CURRENT}" | cut -f1))))"
}

table() {
  local t0 scope prev t name
  IFS=$'\t' read -r t0 scope < <(head -n 1 "${CURRENT}")
  printf 'Scope: %s, started %s UTC\n\n' "${scope}" "$(utc "${t0}")"
  printf '| Phase | Finished (UTC) | Took | Elapsed |\n| --- | --- | --- | --- |\n'
  prev="${t0}"
  while IFS=$'\t' read -r t name; do
    printf '| %s | %s | %s | %s |\n' "${name}" "$(utc "${t}")" "$(dur $((t - prev)))" "$(dur $((t - t0)))"
    prev="${t}"
  done < <(tail -n +2 "${CURRENT}")
}

finish() {
  [[ -e "${CURRENT}" ]] || die "no drill is running"
  local t0 scope t day
  IFS=$'\t' read -r t0 scope < <(head -n 1 "${CURRENT}")
  t="$(now)"
  printf '%s\t%s\n' "${t}" "finished" >> "${CURRENT}"
  table
  day="$(date -u -d "@${t0}" +%Y-%m-%d)"
  printf '\nAs-run row for docs/runbooks/run-the-phoenix-drill.md:\n\n'
  printf '| %s | %s | %s | <met / missed the RTO, and what broke> |\n' "${day}" "${scope}" "$(dur $((t - t0)))"
  printf '\nOnce that row is on main, on the monitoring host: make phoenix-drill-record\n' 
  mv "${CURRENT}" "${STATE}/${day}-$(date -u -d "@${t0}" +%H%M).tsv"
}

recorded() {
  local within="${1:-14}" newest age
  [[ "${within}" =~ ^[0-9]+$ ]] || die "--within takes a whole number of days"
  [[ -r "${RUNBOOK}" ]] || die "cannot read ${RUNBOOK}"
  # The As-run rows: a table row whose first cell is a date.
  newest="$(sed -n 's/^| \([0-9]\{4\}-[0-9]\{2\}-[0-9]\{2\}\) |.*/\1/p' "${RUNBOOK}" | sort | tail -n 1)"
  [[ -n "${newest}" ]] || die "no As-run row in ${RUNBOOK}"
  age=$(( ($(now) - $(date -u -d "${newest}" +%s)) / 86400 ))
  (( age >= 0 )) || die "the newest As-run row, ${newest}, is in the future"
  (( age <= within )) \
    || die "the newest As-run row is ${newest}, ${age} days ago; merge this drill's row first (or --within ${age})"
  printf 'recorded: the drill of %s, %s days ago\n' "${newest}" "${age}"
}

self_test() {
  local T fail=0 out
  T="$(mktemp -d)"
  trap 'rm -rf "${T}"' RETURN
  run() { PHOENIX_DRILL_STATE="${T}" PHOENIX_DRILL_NOW="$1" "${BASH_SOURCE[0]}" "${@:2}"; }
  check() {
    if [[ "$2" == "$3" ]]; then printf '  PASS %s\n' "$1"; else
      printf '  FAIL %s (got %q, want %q)\n' "$1" "$2" "$3"; fail=1; fi
  }

  run 1764547200 start "lab domain, six guests" >/dev/null
  check "a second start is refused" "$(run 1764547200 start again 2>&1 >/dev/null | grep -c 'already running')" 1
  run 1764549000 mark "destroy" >/dev/null
  run 1764553800 mark "tofu apply" >/dev/null
  check "a clock that goes backwards is refused" \
    "$(run 1764549000 mark "late" 2>&1 >/dev/null | grep -c 'backwards')" 1
  check "a name with a '|' is refused" "$(run 1764553800 mark "a|b" 2>&1 >/dev/null | grep -c "no '|'")" 1
  out="$(run 1764561000 finish)"
  check "the phase table times each phase" "$(grep -c '^| tofu apply | 2025-12-01 01:50 | 1h 20m | 1h 50m |$' <<< "${out}")" 1
  check "the last row is the finish" "$(grep -c '^| finished | 2025-12-01 03:50 | 2h 00m | 3h 50m |$' <<< "${out}")" 1
  check "the As-run row carries the total" \
    "$(grep -c '^| 2025-12-01 | lab domain, six guests | 3h 50m |' <<< "${out}")" 1
  check "finish archives the drill" "$(ls "${T}")" "2025-12-01-0000.tsv"
  check "a mark with no drill is refused" "$(run 1764561000 mark x 2>&1 >/dev/null | grep -c 'no drill')" 1
  run 1764561000 start "again" >/dev/null
  run 1764561000 abort >/dev/null
  check "abort drops the drill and keeps the archive" "$(ls "${T}")" "2025-12-01-0000.tsv"

  printf '| Date | Scope | Total | Result |\n| --- | --- | --- | --- |\n' > "${T}/rb.md"
  printf '| 2025-09-01 | old | 5h | met |\n| 2025-12-01 | lab | 3h 50m | met |\n' >> "${T}/rb.md"
  rec() { PHOENIX_DRILL_RUNBOOK="${T}/rb.md" run "$@"; }
  check "a row nine days old is recorded" "$(rec 1765324800 recorded 2>&1 | grep -c 'drill of 2025-12-01, 9 days')" 1
  check "a row past the window is refused" "$(rec 1767225600 recorded 2>&1 | grep -c '31 days ago')" 1
  check "--within widens the window" "$(rec 1767225600 recorded --within 31 >/dev/null 2>&1; echo $?)" 0
  check "a bad --within is refused" "$(rec 1767225600 recorded --within x 2>&1 | grep -c 'whole number')" 1
  printf 'no rows\n' > "${T}/rb.md"
  check "a runbook with no row is refused" "$(rec 1767225600 recorded 2>&1 | grep -c 'no As-run row')" 1
  return "${fail}"
}

case "${1:-}" in
  start)  [[ $# -eq 2 ]] || die "usage: $0 start \"<scope>\""; start "$2" ;;
  mark)   [[ $# -eq 2 ]] || die "usage: $0 mark \"<phase>\""; mark "$2" ;;
  status) [[ -e "${CURRENT}" ]] || die "no drill is running"; table ;;
  finish) finish ;;
  abort)  [[ -e "${CURRENT}" ]] || die "no drill is running"; rm -f "${CURRENT}"; echo "aborted" ;;
  recorded)
    case "$#" in
      1) recorded ;;
      3) [[ "$2" == --within ]] || die "usage: $0 recorded [--within DAYS]"; recorded "$3" ;;
      *) die "usage: $0 recorded [--within DAYS]" ;;
    esac ;;
  --self-test) self_test ;;
  *) sed -n '3,13p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
