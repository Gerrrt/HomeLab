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
set -euo pipefail

STATE="${PHOENIX_DRILL_STATE:-${HOME}/.local/state/homelab/phoenix-drill}"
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
  mv "${CURRENT}" "${STATE}/${day}-$(date -u -d "@${t0}" +%H%M).tsv"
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
  return "${fail}"
}

case "${1:-}" in
  start)  [[ $# -eq 2 ]] || die "usage: $0 start \"<scope>\""; start "$2" ;;
  mark)   [[ $# -eq 2 ]] || die "usage: $0 mark \"<phase>\""; mark "$2" ;;
  status) [[ -e "${CURRENT}" ]] || die "no drill is running"; table ;;
  finish) finish ;;
  abort)  [[ -e "${CURRENT}" ]] || die "no drill is running"; rm -f "${CURRENT}"; echo "aborted" ;;
  --self-test) self_test ;;
  *) sed -n '3,10p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
