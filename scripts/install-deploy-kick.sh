#!/usr/bin/env bash
#
# Install the deploy-ping listener and the kick that starts converge early.
#
#   scripts/install-deploy-kick.sh --check                       offline: the units agree with each other
#   scripts/install-deploy-kick.sh --install                     on prometheus (needs root)
#   scripts/install-deploy-kick.sh --install --profile sensitive on trinity (needs root)
#   scripts/install-deploy-kick.sh --status                      what systemd has loaded
#   scripts/install-deploy-kick.sh --self-test                   the fixtures below
#
# WHY A SEPARATE INSTALLER
#
# install-timers.sh owns the schedule, and every unit it installs is a timer
# pair. install-host-units.sh owns boot ordering and the DOCKER-USER rule.
# These three are neither: a long-running listener, a path unit and a oneshot
# that start the converge service the timer already starts. They depend on
# that converge unit being installed, and on nothing else in the checkout:
# the listener script is copied to /usr/local/lib/homelab, so a dirty or
# moving checkout cannot change what runs as the listener.
#
# The topic is not in this repository. --install refuses to finish until
# /etc/default/homelab-deploy-listen holds DEPLOY_PING_TOPIC, mode 0600, so a
# listener is never started subscribed to nothing.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${REPO_ROOT}/systemd/kick"
SYSTEMD_DIR="${SYSTEMD_DIR:-/etc/systemd/system}"
LIB_DIR="${LIB_DIR:-/usr/local/lib/homelab}"
ENV_FILE="${ENV_FILE:-/etc/default/homelab-deploy-listen}"
LISTEN=homelab-deploy-listen.service
KPATH=homelab-converge-kick.path
KICK=homelab-converge-kick.service
PROFILE=estate

pass() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
fail() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; FAILED=1; }
die()  { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

converge_unit() {
  case "$1" in
    estate)    printf 'homelab-converge.service' ;;
    sensitive) printf 'homelab-converge-sensitive.service' ;;
    *)         return 1 ;;
  esac
}

# The kick service with its converge unit filled in, on stdout.
render_kick() {
  local unit
  unit="$(converge_unit "$1")" || die "no converge unit for profile '$1'"
  sed "s/@CONVERGE_UNIT@/${unit}/g" "${SRC}/${KICK}"
}

# verdict <pass message> <fail message> <command...>
verdict() {
  local ok="$1" bad="$2"
  shift 2
  if "$@"; then pass "${ok}"; else fail "${bad}"; fi
}

check() {
  FAILED=0
  local f p u watched written
  for f in "${LISTEN}" "${KPATH}" "${KICK}"; do
    verdict "${f} exists" "${SRC}/${f} is missing" test -f "${SRC}/${f}"
  done
  watched="$(sed -n 's/^PathModified=//p' "${SRC}/${KPATH}")"
  written="/run/$(sed -n 's/^RuntimeDirectory=//p' "${SRC}/${LISTEN}")/kick"
  verdict "the path unit watches the file the listener writes (${written})" \
    "the path unit watches '${watched}', the listener writes '${written}'" test "${watched}" = "${written}"
  verdict "the path unit starts ${KICK}" "${KPATH} does not start ${KICK}" grep -qx "Unit=${KICK}" "${SRC}/${KPATH}"
  verdict "${KICK} names its converge unit through @CONVERGE_UNIT@" \
    "${KICK} must name the converge unit as @CONVERGE_UNIT@" grep -q '@CONVERGE_UNIT@' "${SRC}/${KICK}"
  for p in estate sensitive; do
    u="$(converge_unit "${p}")"
    verdict "profile ${p} kicks ${u}, which exists" "profile ${p} kicks ${u}, which is not in systemd/" \
      test -f "${REPO_ROOT}/systemd/${u}" -o -f "${REPO_ROOT}/systemd/sensitive/${u}"
  done
  verdict "stopping the path cancels a pending kick" "${KICK} must be PartOf=${KPATH}" \
    grep -qx "PartOf=${KPATH}" "${SRC}/${KICK}"
  # A StartLimit here would fail the path unit at its limit and leave it
  # stopped; the listener holds the rate limit instead (deploy-listen.sh).
  verdict "the kick has no start limit that could stop the path unit" \
    "${KICK} must not set StartLimitBurst or StartLimitIntervalSec" \
    bash -c "! grep -qE '^StartLimit(Burst|IntervalSec)=' '${SRC}/${KICK}'"
  verdict "the listener runs as a dynamic user" "${LISTEN} must keep DynamicUser=yes" \
    grep -qx 'DynamicUser=yes' "${SRC}/${LISTEN}"
  verdict "the listener gains no new privileges" "${LISTEN} must keep NoNewPrivileges=yes" \
    grep -qx 'NoNewPrivileges=yes' "${SRC}/${LISTEN}"
  verdict "the listener runs the copy in ${LIB_DIR}" "${LISTEN}'s ExecStart must be ${LIB_DIR}/deploy-listen.sh" \
    grep -qx "ExecStart=${LIB_DIR}/deploy-listen.sh" "${SRC}/${LISTEN}"
  # The topic is a secret; a command line is not (ps, systemctl status).
  # Exit 1 only, grep's clean no-match: a missing file is exit 2, which a bare
  # `!` would have passed.
  verdict "the listener keeps the topic off curl's command line" \
    "deploy-listen.sh must exist and hand curl the topic on stdin (-K -), not as an argument" \
    bash -c "grep -qE '^[^#]*curl .*DEPLOY_PING_TOPIC' '${REPO_ROOT}/scripts/deploy-listen.sh'; test \$? -eq 1"
  return "${FAILED}"
}

install_units() {
  ((EUID == 0)) || die "--install needs root: sudo $0 --install"
  [[ -f "${ENV_FILE}" ]] || die "${ENV_FILE} does not exist. Create it, root-owned and mode 0600, with
  DEPLOY_PING_TOPIC=<the topic in the repository's DEPLOY_PING_TOPIC secret>
then run this again (docs/runbooks/converge-the-host.md)."
  [[ "$(stat -c '%a %U' "${ENV_FILE}")" == "600 root" ]] || die "${ENV_FILE} must be root's, mode 0600"
  grep -qE '^DEPLOY_PING_TOPIC=[A-Za-z0-9_-]+$' "${ENV_FILE}" || die "${ENV_FILE} has no DEPLOY_PING_TOPIC=<topic> line"
  systemctl cat "$(converge_unit "${PROFILE}")" >/dev/null 2>&1 \
    || die "$(converge_unit "${PROFILE}") is not installed here; run make install-timers first"
  install -D -m 0755 "${REPO_ROOT}/scripts/deploy-listen.sh" "${LIB_DIR}/deploy-listen.sh"
  install -D -m 0644 "${SRC}/${LISTEN}" "${SYSTEMD_DIR}/${LISTEN}"
  install -D -m 0644 "${SRC}/${KPATH}" "${SYSTEMD_DIR}/${KPATH}"
  render_kick "${PROFILE}" > "${SYSTEMD_DIR}/${KICK}"
  chmod 0644 "${SYSTEMD_DIR}/${KICK}"
  systemctl daemon-reload
  systemctl enable --now "${KPATH}" "${LISTEN}"
  # enable --now leaves a listener that is already running on the old copy.
  systemctl restart "${LISTEN}"
  printf 'installed; a green merge now starts %s about two minutes after CI finishes\n' "$(converge_unit "${PROFILE}")"
}

# Each unit's state, one line each, and the journal. Not `systemctl status`:
# its CGroup lines print every process's full command line, and a listener
# installed before the topic moved off curl's arguments had the topic in its.
status() {
  local u
  for u in "${LISTEN}" "${KPATH}"; do
    p() { systemctl show --value -p "$1" "${u}" 2>/dev/null; }
    printf '%s: %s (%s), %s, since %s\n' "${u}" "$(p ActiveState)" "$(p SubState)" \
      "$(p UnitFileState)" "$(p ActiveEnterTimestamp)"
  done
  journalctl -u "${LISTEN}" -u "${KICK}" -n 10 --no-pager 2>/dev/null || :
}

self_test() {
  FAILED=0
  local out T
  out="$(render_kick sensitive)"
  if [[ "${out}" == *"systemctl start --no-block homelab-converge-sensitive.service"* && "${out}" != *@CONVERGE_UNIT@* ]]; then
    pass "the sensitive profile kicks converge-sensitive"
  else
    fail "render_kick sensitive: ${out}"
  fi
  out="$(render_kick estate)"
  if [[ "${out}" == *"start --no-block homelab-converge.service"* ]]; then
    pass "the estate profile kicks converge"
  else
    fail "render_kick estate"
  fi
  if (render_kick nope >/dev/null 2>&1); then fail "an unknown profile renders"; else pass "an unknown profile is refused"; fi
  # check() against a broken copy: a path unit watching the wrong file.
  T="$(mktemp -d)"
  cp -R "${REPO_ROOT}/systemd" "${T}/"
  sed -i 's|^PathModified=.*|PathModified=/run/elsewhere/kick|' "${T}/systemd/kick/${KPATH}"
  if (REPO_ROOT="${T}" SRC="${T}/systemd/kick" check >/dev/null 2>&1); then
    fail "a path unit watching the wrong file passes --check"
  else
    pass "a path unit watching the wrong file fails --check"
  fi
  rm -rf "${T}"
  # check() against a copy with no scripts/deploy-listen.sh: the topic check
  # must fail, not read the missing file as "no curl line found".
  T="$(mktemp -d)"
  cp -R "${REPO_ROOT}/systemd" "${T}/"
  out="$(REPO_ROOT="${T}" SRC="${T}/systemd/kick" check 2>/dev/null)" || true
  if [[ "${out}" == *"FAIL"*"deploy-listen.sh must exist"* ]]; then
    pass "a missing deploy-listen.sh fails --check"
  else
    fail "a missing deploy-listen.sh passes --check"
  fi
  rm -rf "${T}"
  if (check >/dev/null); then pass "the committed units pass --check"; else fail "the committed units fail --check"; fi
  return "${FAILED}"
}

ACTION="${1:-}"
shift || true
if [[ "${1:-}" == --profile ]]; then
  converge_unit "${2:-}" >/dev/null || die "--profile takes estate or sensitive"
  PROFILE="$2"
fi
case "${ACTION}" in
  --check)     check ;;
  --install)   install_units ;;
  --status)    status ;;
  --self-test) self_test ;;
  *)           sed -n '3,9p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
