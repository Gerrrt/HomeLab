#!/usr/bin/env bash
#
# Write whether each container of one compose project is running and healthy,
# for the textfile collector (#838, #2356).
#
#   scripts/collect-container-state.sh --project media [--host smaug] [--print] [--no-running]
#   scripts/collect-container-state.sh --self-test
#
# WHY THIS EXISTS
#
# A container that exits and stays down is silent everywhere cAdvisor is not.
# On the Docker hosts that run Alloy, ContainerGone (containers.rules.yaml)
# catches it from cAdvisor's series disappearing. smaug runs no Alloy and no
# cAdvisor (ADR-0016, ADR-0040): Prometheus scrapes its node_exporter and
# nothing else, so Jellyfin, Audiobookshelf and Navidrome could stop and stay
# stopped until a television said so.
#
# This is ADR-0047's answer for SMART, reused: a root cron job in TrueNAS's UI
# runs this script from the copy on the pool, writes a file into the directory
# the media stack's node_exporter already serves, and the existing scrape
# carries it. No new service, no new image, no firewall pass.
#
# WHAT IT WRITES
#
#   homelab_container_running{project, name}        1 running, 0 anything else
#   homelab_container_healthy{project, name}        1 when Docker's healthcheck
#                                                   passes, 0 when it does not
#   homelab_container_state_timestamp_seconds{project}  when this last ran
#   homelab_container_created_timestamp_seconds{project, name}  when Docker
#                                                   created the container
#
# The created time is the deploy time on hosts where no `make up` runs to
# record one (record-applied.sh): `docker compose up` creates a container
# again only when its image or its configuration changed, and a restart or a
# reboot keeps the one it has. So the newest in a project is when that stack
# last deployed a change, which is what Glance's Deploys card shows for media
# on smaug and wiki on oracle.
#
# Health is for the container that is up and not working: wiki-db's Postgres
# can fail while the container stays, which cAdvisor and the wiki's web probe
# both miss (#2356). It is read from docker ps's Status text, which every
# Docker version prints, where the newer HealthStatus field is not in them all.
# On a paused container that text says "(Paused)" in place of the verdict, and
# nothing in it is answering, so that is a 0. "starting" is a 0 too: the
# alert's `for` outlasts a normal start. A container with no healthcheck, or
# not up, has no health series; whether it is up is another alert's question.
#
# --no-running leaves out homelab_container_running, for a host where
# cAdvisor already watches whether the containers are up. oracle runs it that
# way (systemd/agent/homelab-container-state.service): its wiki stack has a
# one-shot, bootstrap-guard, that exits by design and would otherwise read as
# a stopped container to ContainerNotRunning.
#
# `docker ps -a`, so a stopped container is a 0 rather than an absence: the
# question is answered directly, and needs none of the look-back ContainerGone
# has to use. Only the named compose project, so TrueNAS's own app containers,
# which it stops and starts on its own schedule, are not this script's to
# report. Containers labelled homelab.logs=off are skipped: that label already
# marks the estate's throwaway containers (backup-volumes.sh), which exit by
# design.
#
# The stale-timestamp alert, ContainerStateStale, is what notices the cron job
# itself stopping.

set -euo pipefail

TEXTFILE_DIR="${TEXTFILE_DIR:-/var/lib/node_exporter/textfile_collector}"
PROJECT=""
HOST=""
PRINT=0
NO_RUNNING=0

die() { printf 'error: %s\n' "$*" >&2; exit 1; }

# docker ps lines on stdin: NAME TAB STATE TAB STATUS TAB CREATED TAB
# homelab.logs-label, STATUS as in "Up 29 hours (healthy)" and CREATED as in
# "2026-11-28 22:46:04 +0000 UTC". The label, the one field that can be empty,
# is last: a tab is whitespace to read, so an empty field in the middle would
# vanish and shift the ones after it.
# Prints the metrics for one run at time $1.
render() {
  local now="$1" name state status logs created ts healthy made="" health=""
  if ! ((NO_RUNNING)); then
    printf '# HELP homelab_container_running 1 when the container is running, 0 when it exists and is not.\n'
    printf '# TYPE homelab_container_running gauge\n'
  fi
  while IFS=$'\t' read -r name state status created logs; do
    [[ -n "${name}" ]] || continue
    [[ "${logs}" == "off" ]] && continue
    # Container names are compose's or container_name:, both of which Docker
    # restricts to [a-zA-Z0-9][a-zA-Z0-9_.-]. Refused otherwise, because the
    # name goes into a label value.
    [[ "${name}" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]] || continue
    ((NO_RUNNING)) || printf 'homelab_container_running{project="%s",name="%s"} %d\n' \
      "${PROJECT}" "${name}" "$([[ "${state}" == running ]] && echo 1 || echo 0)"
    healthy=""
    case "${status}" in
      Up*"(healthy)") healthy=1 ;;
      Up*"(unhealthy)" | Up*"(health: starting)" | Up*"(Paused)") healthy=0 ;;
    esac
    [[ -n "${healthy}" ]] && health+="$(printf 'homelab_container_healthy{project="%s",name="%s"} %d' \
      "${PROJECT}" "${name}" "${healthy}")"$'\n'
    # The date, offset and time without the zone's name, which date -d does
    # not always know. A time it cannot read is left out, not guessed; and an
    # empty one is refused first, because date -d "" is midnight today.
    ts=""
    [[ "${created}" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}\  ]] \
      && ts="$(date -d "$(cut -d' ' -f1-3 <<< "${created}")" +%s 2>/dev/null || true)"
    [[ "${ts}" =~ ^[0-9]+$ ]] && made+="$(printf 'homelab_container_created_timestamp_seconds{project="%s",name="%s"} %s' \
      "${PROJECT}" "${name}" "${ts}")"$'\n'
  done
  printf '# HELP homelab_container_state_timestamp_seconds When collect-container-state.sh last wrote this file.\n'
  printf '# TYPE homelab_container_state_timestamp_seconds gauge\n'
  printf 'homelab_container_state_timestamp_seconds{project="%s"} %s\n' "${PROJECT}" "${now}"
  # After the timestamp, and only when there is one, so a family's samples
  # stay together, as the exposition format requires.
  if [[ -n "${health}" ]]; then
    printf '# HELP homelab_container_healthy 1 when the container is up and its healthcheck passes, 0 when it is up and failing, starting or paused.\n'
    printf '# TYPE homelab_container_healthy gauge\n'
    printf '%s' "${health}"
  fi
  if [[ -n "${made}" ]]; then
    printf '# HELP homelab_container_created_timestamp_seconds When Docker created the container: when compose last deployed a change to it.\n'
    printf '# TYPE homelab_container_created_timestamp_seconds gauge\n'
    printf '%s' "${made}"
  fi
}

if [[ "${1:-}" == "--self-test" ]]; then
  fail=0
  check() {
    if [[ "$2" == "$3" ]]; then printf '\033[0;32m  PASS\033[0m %s\n' "$1"
    else printf '\033[0;31m  FAIL\033[0m %s\n       got      %s\n       expected %s\n' "$1" "$2" "$3"; fail=1; fi
  }
  PROJECT=media
  run() { printf '%b' "$1" | render 1700000000 | grep -v '^#'; }
  C='2026-11-28 22:46:04 +0000 UTC'
  check "a running container is 1, then the timestamp, then when it was made" \
    "$(run "jellyfin\trunning\tUp 2 hours\t${C}\t\n")" \
    "$(printf 'homelab_container_running{project="media",name="jellyfin"} 1\nhomelab_container_state_timestamp_seconds{project="media"} 1700000000\nhomelab_container_created_timestamp_seconds{project="media",name="jellyfin"} 1795905964')"
  check "an exited container is 0, not absent" \
    "$(run "audiobookshelf\texited\tExited (0) 2 hours ago\t${C}\t\n" | head -1)" \
    'homelab_container_running{project="media",name="audiobookshelf"} 0'
  check "restarting is not running" \
    "$(run "navidrome\trestarting\tRestarting (1) 2 seconds ago\t${C}\t\n" | head -1)" \
    'homelab_container_running{project="media",name="navidrome"} 0'
  check "a homelab.logs=off throwaway is skipped" \
    "$(run "archiver-x\texited\tExited (0) 2 hours ago\t${C}\toff\n" | grep -c 'container_running\|created_' || true)" "0"
  check "a name that would break the label is skipped" \
    "$(run "bad\"name\trunning\tUp 2 hours\t${C}\t\n" | grep -c 'container_running\|created_' || true)" "0"
  check "an empty project still writes its timestamp" \
    "$(run '' | grep -c state_timestamp)" "1"
  check "and no created family" "$(run '' | grep -c created_ || true)" "0"
  check "the offset is applied" \
    "$(run "x\trunning\tUp 2 hours\t2026-11-28 17:46:04 -0500 EST\t\n" | grep created_ | cut -d' ' -f2)" "1795905964"
  check "an empty created time is left out, not midnight today" \
    "$(run "x\trunning\tUp 2 hours\t\t\n" | grep -c 'created_' || true)" "0"
  check "an unreadable created time is left out, the container still counted" \
    "$(run "x\trunning\tUp 2 hours\tyesterday-ish\t\n" | grep -c 'created_\|running{' )" "1"
  # One container's health value, or nothing when it has no series.
  health() { run "wiki-db\t$1\t$2\t${C}\t${3:-}\n" | grep container_healthy | cut -d' ' -f2 || true; }
  check "healthy is 1" "$(health running 'Up 29 hours (healthy)')" "1"
  check "unhealthy is 0" "$(health running 'Up 29 hours (unhealthy)')" "0"
  check "a check that has not passed yet is 0" "$(health running 'Up 9 seconds (health: starting)')" "0"
  check "paused is 0, though the text gives no verdict" "$(health paused 'Up 29 hours (Paused)')" "0"
  check "no healthcheck, no health series" "$(health running 'Up 29 hours')" ""
  check "nor for an exited container" "$(health exited 'Exited (0) 29 hours ago')" ""
  check "nor for a restarting one" "$(health restarting 'Restarting (1) 2 seconds ago')" ""
  check "nor for one never started" "$(health created 'Created')" ""
  check "nor for a homelab.logs=off throwaway" "$(health running 'Up 2 hours (unhealthy)' off)" ""
  check "each family's samples stay together" \
    "$(run "a\trunning\tUp 1 hour (healthy)\t${C}\t\nb\trunning\tUp 1 hour (unhealthy)\t${C}\t\n" | cut -d'{' -f1 | uniq)" \
    "$(printf 'homelab_container_running\nhomelab_container_state_timestamp_seconds\nhomelab_container_healthy\nhomelab_container_created_timestamp_seconds')"
  NO_RUNNING=1
  check "--no-running still writes health" "$(health running 'Up 29 hours (unhealthy)')" "0"
  check "--no-running writes no running gauge for an exited one-shot" \
    "$(run "wiki-bootstrap-guard\texited\tExited (0) 2 hours ago\t${C}\t\n" | grep -c 'container_running' || true)" "0"
  check "--no-running still writes its timestamp and the created time" \
    "$(run "wiki-bootstrap-guard\texited\tExited (0) 2 hours ago\t${C}\t\n" | grep -c 'state_timestamp\|created_')" "2"
  NO_RUNNING=0
  exit "${fail}"
fi

while (($#)); do
  case "$1" in
    --project) PROJECT="${2:?--project needs a compose project name}"; shift ;;
    --host)    HOST="${2:?--host needs a name}"; shift ;;
    --print)   PRINT=1 ;;
    --no-running) NO_RUNNING=1 ;;
    *) die "unknown argument: $1" ;;
  esac
  shift
done
[[ "${PROJECT}" =~ ^[a-z0-9][a-z0-9_-]*$ ]] || die "--project must name a compose project"
# --host is accepted for the same command line as collect-smart-state.sh; the
# scrape supplies `instance`, so it is not written as a label.
: "${HOST}"
command -v docker >/dev/null 2>&1 || die "no docker on PATH (cron's PATH: see build-the-nas.md)"

out="$(docker ps -a --filter "label=com.docker.compose.project=${PROJECT}" \
         --format $'{{.Names}}\t{{.State}}\t{{.Status}}\t{{.CreatedAt}}\t{{.Label "homelab.logs"}}' \
       | render "$(date +%s)")"

if ((PRINT)); then
  printf '%s\n' "${out}"
  exit 0
fi

[[ -d "${TEXTFILE_DIR}" ]] || die "no textfile directory at ${TEXTFILE_DIR}"
prom="${TEXTFILE_DIR}/homelab-containers-${PROJECT}.prom"
tmp="${prom}.$$"
printf '%s\n' "${out}" > "${tmp}"
chmod 0644 "${tmp}"
mv -f "${tmp}" "${prom}"
