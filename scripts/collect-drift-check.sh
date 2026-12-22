#!/usr/bin/env bash
#
# Whether the wiki's drift check ran, and what it found, as metrics.
#
# WHAT IT WATCHES. Gerrrt/Lemmiwinks/.claude/tools/drift-check reads twenty-odd
# of the wiki's machine-checkable claims — rule counts, services, probes, jobs,
# guests, OS releases, resolver names, SMART, age recipients, this repository's
# runbook and ADR counts — against Prometheus, Loki, the resolver, GitHub and
# oracle's own disk, and files a "Drift check:" issue on the wiki when a page
# and the machine disagree (Lemmiwinks #282). It runs on oracle, as the user who
# holds the wiki checkout and the GitHub credential, and until #470 it ran from
# that user's crontab with no metric: a job that stops looks exactly like a job
# with nothing to report — #400's shape, and #360's.
#
# WHAT THIS DOES. It is the checker's wrapper on the agent side, the way
# run-scheduled.sh is a job's wrapper on the monitoring host: run it, record
# when, record how it exited, record the four claim counts from its summary
# line, write them where the agent already reads. DriftCheckStopped in
# host.rules.yaml fires when the timestamp goes stale.
#
# WHY THE CHECKER STAYS IN THE WIKI'S REPOSITORY. Its claims are the wiki's
# sentences and its output is a wiki issue; it moves with the pages. This
# repository decides what of it may run, and watches that it ran. It runs from
# a commit on origin/main rather than the working tree, because that checkout
# is shared by concurrent sessions that switch its branch (the wiki's
# CLAUDE.md says why).
#
# TWO USERS, AND NOT FOR PRIVILEGE. The unit runs this as root, for the same
# one reason patch-state's does: the textfile directory on an agent host is
# root-owned. The checker runs as the user who holds the wiki checkout, the gh
# login and the git identity of the person who maintains the wiki, handed over
# with runuser -l so it gets their login environment rather than root's. That
# is about environment, not privilege: on oracle that user is in the docker
# group. The user and the checkout are per-host
# facts; oracle is the only host this collector suits, and the unit says so.
#
# ONLY SIGNED CODE RUNS (ADR-0210). The checker runs from the newest
# first-parent commit on origin/main that changed .claude/tools/, and only if
# GitHub's web-flow key signed it: the pin and the %GF test are converge.sh's
# and the wiki deploy's (ADR-0082). It runs from a detached worktree at that
# commit, so safe-post, which it calls from its own checkout, is the verified
# copy too. Pages are still read from origin/main: the checker only reads
# them. A refusal exits 3, which DriftCheckFailing raises. A fetch or a read of
# that commit that fails exits 4, with git's error in the report, so it is never
# mistaken for a refusal.
#
# Usage: scripts/collect-drift-check.sh [--print]
#        --print writes to stdout instead of the textfile directory.
#
# Environment:
#   DRIFT_CHECK_USER   default atropos                                 who runs the checker
#   DRIFT_CHECK_REPO   default /home/${DRIFT_CHECK_USER}/code/Gerrrt/Lemmiwinks
#   TEXTFILE_DIR       default /var/lib/node_exporter/textfile_collector
set -uo pipefail

TEXTFILE_DIR="${TEXTFILE_DIR:-/var/lib/node_exporter/textfile_collector}"
USER_NAME="${DRIFT_CHECK_USER:-atropos}"
REPO="${DRIFT_CHECK_REPO:-/home/${USER_NAME}/code/Gerrrt/Lemmiwinks}"
CHECKER=.claude/tools/drift-check
TOOLS=.claude/tools
# GitHub's web-flow signing key, as converge.sh pins it.
SIGNING_FPR="968479A1AFF927E37D1A566BB5690EEEBB952194"

# Not drift-check.prom's job name: run-scheduled.sh refuses to overwrite a .prom
# it did not write, and this one is never wrapped by it — but the rule stands
# (see collect-patch-state.sh: the wrapper overwrote a collector's file for a
# month and nobody noticed).
PROM="${TEXTFILE_DIR}/wiki-drift-check.prom"
HOSTNAME_LABEL="$(hostname)"

PRINT_ONLY=0
[[ "${1:-}" == "--print" ]] && PRINT_ONLY=1

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

id -u "${USER_NAME}" >/dev/null 2>&1 || die "no such user ${USER_NAME} — set DRIFT_CHECK_USER"
[[ -d "${REPO}/.git" || -f "${REPO}/.git" ]] || die "no wiki checkout at ${REPO} — set DRIFT_CHECK_REPO"

# RUN THE CHECKER, as its user, from the newest signed change to its tools. Its stdout is the report and
# its last line is the summary this parses; both go to the journal too, so a
# drift is readable in Loki under this unit without opening the wiki's issue.
#
# runuser -l rather than -u: -u keeps root's environment, so HOME=/root and gh
# finds no login. -l gives the user their own, which is where the credential
# and the git identity are. The cd is inside the -c because -l starts in the
# user's home.
if [[ "$(id -u)" == "$(id -u "${USER_NAME}")" ]]; then
  run() { bash -c "$1"; }
else
  [[ "$(id -u)" == 0 ]] || die "must run as root or as ${USER_NAME}"
  run() { runuser -l "${USER_NAME}" -c "$1"; }
fi

started="$(date -u +%s)"
# The commit to run from: the newest on main's first-parent line that changed
# the tools. A later commit that leaves them alone changes nothing that runs.
verified=""
# A fetch or a read that fails is its own outcome, exit 4 with git's own error,
# and never the unsigned refusal: on 2026-11-15 the fetch failed with exit 128,
# and a refusal would have sent the operator looking for a push to main.
errf="$(mktemp)"
signed="$(run "cd '${REPO}' && git fetch -q origin && c=\$(git log -1 --first-parent --format=%H origin/main -- ${TOOLS}) && test -n \"\$c\" && printf '%s %s' \"\$c\" \"\$(git log -1 --format=%GF \"\$c\")\"" 2>"${errf}")"
read_rc=$?
read_err="$(tr '\n' ' ' < "${errf}" | sed 's/ *$//')"
rm -f "${errf}"
if ((read_rc != 0)) || [[ ! "${signed}" =~ ^[0-9a-f]+\  ]]; then
  report="could not fetch the wiki or read the newest change to ${TOOLS} on its main (exit ${read_rc}): ${read_err:-no error output}. Nothing ran."
  rc=4
elif [[ "${signed#* }" != "${SIGNING_FPR}" ]]; then
  report="refused: the newest change to ${TOOLS} on the wiki's main (${signed%% *}) is not signed by GitHub's web-flow key ${SIGNING_FPR}, so nothing from it runs. Merge tool changes through a pull request on GitHub, or import the key for ${USER_NAME} (stacks/wiki/README.md)."
  rc=3
else
  verified="${signed%% *}"
  report="$(run "cd '${REPO}' && git worktree prune && d=\$(mktemp -d) && git worktree add -q --detach \"\$d\" ${verified} && (cd \"\$d\" && LEMMI_ROOT=\"\$d\" bash ${CHECKER} --file-issue); r=\$?; git worktree remove --force \"\$d\"; exit \$r" 2>&1)"
  rc=$?
fi
printf '%s\n' "${report}"

# "2026-09-14T04:41:23Z: 26 claims — 26 pass, 0 drift, 0 missing anchor, 0 unreadable"
summary="$(printf '%s\n' "${report}" | grep -E '^[0-9T:Z-]+: [0-9]+ claims — ' | tail -1)"
claims=""; pass=""; drift=""; missing=""; unread=""
if [[ -n "${summary}" ]]; then
  claims="$(sed -E 's/^.*: ([0-9]+) claims.*/\1/' <<<"${summary}")"
  pass="$(sed -E 's/^.* — ([0-9]+) pass.*/\1/' <<<"${summary}")"
  drift="$(sed -E 's/^.*, ([0-9]+) drift.*/\1/' <<<"${summary}")"
  missing="$(sed -E 's/^.*, ([0-9]+) missing anchor.*/\1/' <<<"${summary}")"
  unread="$(sed -E 's/^.*, ([0-9]+) unreadable.*/\1/' <<<"${summary}")"
fi
# A run that produced no summary — the checker did not start, or died — is
# recorded as such: exit code as observed, counts absent. Absent counts and a
# fresh timestamp is what "it ran and said nothing" looks like, which is worse
# than a stale timestamp and is left visible rather than smoothed to zero.

emit() {
  printf '# HELP homelab_drift_check_last_run_timestamp_seconds Unix time the wiki drift check last ran on this host, whatever it found.\n'
  printf '# TYPE homelab_drift_check_last_run_timestamp_seconds gauge\n'
  printf 'homelab_drift_check_last_run_timestamp_seconds{host="%s"} %s\n' "${HOSTNAME_LABEL}" "${started}"
  printf '# HELP homelab_drift_check_last_exit_code Exit status of the last run. 0 every claim passed, 1 drift or a missing anchor, 2 a claim could not be read, 3 refused because the newest change to the tools is not signed by GitHub, 4 the wiki fetch or the read of that change failed; any other value is a failure of the checker or its worktree.\n'
  printf '# TYPE homelab_drift_check_last_exit_code gauge\n'
  printf 'homelab_drift_check_last_exit_code{host="%s"} %s\n' "${HOSTNAME_LABEL}" "${rc}"
  if [[ -n "${claims}" ]]; then
    printf '# HELP homelab_drift_check_claims Claims by outcome on the last run. pass + drift + missing + unread is every claim the checker knows.\n'
    printf '# TYPE homelab_drift_check_claims gauge\n'
    printf 'homelab_drift_check_claims{host="%s",result="pass"} %s\n' "${HOSTNAME_LABEL}" "${pass}"
    printf 'homelab_drift_check_claims{host="%s",result="drift"} %s\n' "${HOSTNAME_LABEL}" "${drift}"
    printf 'homelab_drift_check_claims{host="%s",result="missing"} %s\n' "${HOSTNAME_LABEL}" "${missing}"
    printf 'homelab_drift_check_claims{host="%s",result="unread"} %s\n' "${HOSTNAME_LABEL}" "${unread}"
  fi
}

if ((PRINT_ONLY)); then
  emit
  exit "${rc}"
fi

[[ -d "${TEXTFILE_DIR}" ]] || die "no textfile directory at ${TEXTFILE_DIR}"
tmp="${PROM}.$$"
emit > "${tmp}" || { rm -f "${tmp}"; die "could not write ${tmp}"; }
chmod 0644 "${tmp}"
mv -f "${tmp}" "${PROM}"

printf 'drift-check host=%s exit=%s claims=%s pass=%s drift=%s missing=%s unread=%s\n' \
  "${HOSTNAME_LABEL}" "${rc}" "${claims:--}" "${pass:--}" "${drift:--}" "${missing:--}" "${unread:--}"
exit "${rc}"
