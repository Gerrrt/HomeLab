#!/bin/sh
# Subscribe to the deploy-ping topic and touch a file for each green SHA.
#
#   DEPLOY_PING_TOPIC=<topic> scripts/deploy-listen.sh        listen (as the unit runs it)
#   scripts/deploy-listen.sh --self-test                      run the fixtures
#
# WHY THIS EXISTS
#
# Converge runs hourly, so a merge reached the house up to an hour later. The
# Deploy ping workflow posts each SHA that CI passed on main to an ntfy.sh
# topic; this holds that subscription open from the host, outbound only, and
# writes the time to KICK_FILE for each message. A root path unit
# (systemd/kick/) sees the write, waits two minutes so a burst of merges is one
# run, and starts the host's own converge service.
#
# WHAT IT DOES NOT DO
#
# Nothing a message says is trusted or acted on beyond "converge soon": the SHA
# is not checked out, passed on or even required to exist. Converge fetches
# main itself and verifies the signature and CI as it always does. A line that
# is not a 40-hex SHA is ignored, only so that ntfy's own keepalive and a stray
# post do not kick. It runs as a dynamic user with no write access anywhere but
# its runtime directory, and it holds no credential: the topic name only.
set -eu

KICK_FILE="${KICK_FILE:-/run/homelab-kick/kick}"

# Lines on stdin -> one write to KICK_FILE per line that is a SHA.
kick_on_sha() {
  while IFS= read -r line; do
    case "${line}" in
      *[!0-9a-f]*|'') continue ;;
    esac
    [ "${#line}" -eq 40 ] || continue
    date +%s > "${KICK_FILE}.tmp" && mv -f "${KICK_FILE}.tmp" "${KICK_FILE}"
    printf 'deploy-listen: ping for %s\n' "${line}"
  done
}

self_test() {
  T="$(mktemp -d)"
  trap 'rm -rf "${T}"' EXIT
  fail=0
  check() {
    if [ "$2" = "$3" ]; then printf '  PASS %s\n' "$1"; else printf '  FAIL %s (got %s, wanted %s)\n' "$1" "$2" "$3"; fail=1; fi
  }
  KICK_FILE="${T}/kick"
  sha=0123456789abcdef0123456789abcdef01234567
  printf '%s\n' "${sha}" | kick_on_sha > /dev/null
  check "a SHA writes the kick file" "$([ -s "${T}/kick" ] && echo yes)" yes
  rm -f "${T}/kick"
  printf '\nkeepalive\n%s\nDEADBEEF\n../../etc/passwd\n%s0\n' "${sha%7}" "${sha}" | kick_on_sha > /dev/null
  check "keepalives, short, upper-case, path-like and long lines do not" "$([ -e "${T}/kick" ] && echo yes || echo no)" no
  printf '%s\n%s\n' "${sha}" "${sha}" | kick_on_sha > "${T}/out"
  check "each SHA is logged" "$(grep -c 'ping for' "${T}/out")" 2
  return "${fail}"
}

if [ "${1:-}" = "--self-test" ]; then
  self_test
  exit $?
fi

: "${DEPLOY_PING_TOPIC:?set DEPLOY_PING_TOPIC (from /etc/default/homelab-deploy-listen)}"
case "${DEPLOY_PING_TOPIC}" in
  *[!A-Za-z0-9_-]*) echo "deploy-listen: DEPLOY_PING_TOPIC has characters a topic cannot" >&2; exit 1 ;;
esac

# One long-lived GET per loop; ntfy streams each message as a line. A dropped
# connection, an ntfy.sh outage or an hour's --max-time all end in the sleep
# and a new subscription. The hourly timer is the backstop for any ping missed
# in between.
while :; do
  curl -fsSN --max-time 3600 "https://ntfy.sh/${DEPLOY_PING_TOPIC}/raw" | kick_on_sha || :
  sleep 5
done
