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
# The fewest seconds between two kicks. The rate limit lives here and not as
# a StartLimit on the kick service: systemd fails a path unit whose triggered
# unit hits its start limit, and a failed path unit stops watching for good,
# so a flood would have switched the trigger off until someone noticed. Here
# a ping inside the gap is logged and dropped, and the path unit never sees
# it. 300 s is at most 12 kicks an hour; the run a dropped ping wanted is the
# one the last kick already started, or the next.
KICK_MIN_GAP="${KICK_MIN_GAP:-300}"

# Lines on stdin -> a write to KICK_FILE per line that is a SHA, at most one
# per KICK_MIN_GAP seconds. KICK_NOW is the self-test's clock.
kick_on_sha() {
  while IFS= read -r line; do
    case "${line}" in
      *[!0-9a-f]*|'') continue ;;
    esac
    [ "${#line}" -eq 40 ] || continue
    now="${KICK_NOW:-$(date +%s)}"
    last="$(cat "${KICK_FILE}" 2>/dev/null || echo 0)"
    case "${last}" in *[!0-9]*|'') last=0 ;; esac
    if [ $((now - last)) -lt "${KICK_MIN_GAP}" ]; then
      printf 'deploy-listen: ping for %s inside %ss of the last kick; not kicking again\n' "${line}" "${KICK_MIN_GAP}"
      continue
    fi
    printf '%s\n' "${now}" > "${KICK_FILE}.tmp" && mv -f "${KICK_FILE}.tmp" "${KICK_FILE}"
    printf 'deploy-listen: ping for %s\n' "${line}"
  done
}

# One subscription: stream the topic into kick_on_sha until curl exits. The
# URL holds the topic, the only secret here, so it reaches curl as a config
# line on stdin (-K -) and not as an argument: argv is readable by every local
# user through ps, and systemctl status prints it in the unit's CGroup list.
# printf is a shell builtin, so the line is never on a command line either.
subscribe_once() {
  printf 'url = "https://ntfy.sh/%s/raw"\n' "${DEPLOY_PING_TOPIC}" \
    | curl -K - -fsSN --max-time 3600 | kick_on_sha || :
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
  rm -f "${T}/kick"
  printf '%s\n' "${sha}" | KICK_NOW=1000 kick_on_sha > /dev/null
  printf '%s\n' "${sha}" | KICK_NOW=1299 kick_on_sha > "${T}/out"
  check "a second ping inside the gap does not kick again" "$(cat "${T}/kick")" 1000
  check "  and says why" "$(grep -c 'not kicking again' "${T}/out")" 1
  printf '%s\n' "${sha}" | KICK_NOW=1300 kick_on_sha > /dev/null
  check "a ping once the gap has passed kicks" "$(cat "${T}/kick")" 1300
  # A stand-in curl that records its argv and stdin, and streams one SHA.
  mkdir "${T}/bin"
  cat > "${T}/bin/curl" <<'STUB'
#!/bin/sh
printf '%s\n' "$@" > "${STUB_DIR}/argv"
cat > "${STUB_DIR}/stdin"
echo 89abcdef0123456789abcdef0123456789abcdef
STUB
  chmod +x "${T}/bin/curl"
  rm -f "${T}/kick"
  topic=selftest-topic-0123456789
  DEPLOY_PING_TOPIC="${topic}" STUB_DIR="${T}" PATH="${T}/bin:${PATH}" subscribe_once > /dev/null
  check "the topic is not in curl's argv" "$(grep -c "${topic}" "${T}/argv")" 0
  check "  it reaches curl as a config line on stdin" "$(cat "${T}/stdin")" "url = \"https://ntfy.sh/${topic}/raw\""
  check "  and the stream still kicks" "$([ -s "${T}/kick" ] && echo yes)" yes
  return "${fail}"
}

# A case arm, not a [ ] test: scripts/self-tests.sh discovers suites by their
# dispatch, and this is one of the shapes it reads.
case "${1:-}" in
  --self-test) self_test; exit $? ;;
esac

: "${DEPLOY_PING_TOPIC:?set DEPLOY_PING_TOPIC (from /etc/default/homelab-deploy-listen)}"
case "${DEPLOY_PING_TOPIC}" in
  *[!A-Za-z0-9_-]*) echo "deploy-listen: DEPLOY_PING_TOPIC has characters a topic cannot" >&2; exit 1 ;;
esac

# One long-lived GET per loop; ntfy streams each message as a line. A dropped
# connection, an ntfy.sh outage or an hour's --max-time all end in the sleep
# and a new subscription. The hourly timer is the backstop for any ping missed
# in between.
while :; do
  subscribe_once
  sleep 5
done
