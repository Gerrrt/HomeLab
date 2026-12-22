#!/usr/bin/env bash
#
# Prove that the network syslog listener stores only what its senders send (#844).
#
# syslog.alloy publishes a TLS listener that morpheus writes filterlog and
# Suricata lines to, and the Loki security rules read those lines by
# {host="morpheus"}. Before #844 any host that could reach the port could
# write such lines, and a message's own hostname field overrode the label.
# Before #1049 the port was UDP, whose source address any host on VLAN 99 can
# forge. This boots the pinned Loki and the pinned Alloy, loading syslog.alloy
# and nothing else, on a scratch Docker network where every sender has a
# fixed address. It sends one line over UDP:
#
#   1. from the ALLOWED address, shaped as pfSense's syslogd sends it
#      -> absent: there is no UDP listener any more, so not even morpheus's
#         address gets a line in that way, forged or not
#
# and seven over TLS to the 6514 listener, which pins morpheus's own
# certificate, with certificates made for this run by a throwaway CA standing
# in for the estate's:
#
#   4. from the allowed address with morpheus's client certificate
#      -> stored, host="morpheus", transport="tls"
#   5. the same, claiming hostname `evil` -> stored, host="morpheus"
#   6. no client certificate                  -> refused in the handshake
#   7. ANOTHER clientAuth leaf from the same CA -> refused: not the pinned one
#   8. a serverAuth leaf, as Grafana's is     -> refused
#   9. a client certificate from another CA   -> refused
#  10. morpheus's certificate from another address
#      -> the handshake completes, the allowlist drops it, and it is counted
#
# and three for neo's log, which morpheus relays stamped with hostname `neo`
# (ADR-0127):
#
#  11. from the allowed address, hostname `neo`, tagged `filterlog`
#      -> stored as host="neo", app="routeros", with none of filterlog's labels
#  12. the same, tagged `suricata` on Skids's facility
#      -> stored as host="neo", app="routeros", and no `interface`
#  13. hostname `neo` from another address -> dropped and counted, like 10
#
# 11 and 12 are what keep a line on neo's path out of the firewall's alerts:
# those rules select by app, and a neo line must never carry the firewall's.
#
# Each refusal (1, 6-10) is checked for absence only after the accepted lines,
# which were sent after it, have arrived. "Absent" therefore means refused,
# not slow. The counter shows 10 reached Alloy at all, and Alloy's own log
# names the reason for 6 and for each of 7, 8 and 9. Case 7 is the one that
# fails if the listener trusts the CA rather than pinning the leaf. Case 1 is
# the one that fails if a UDP listener comes back (cases 2 and 3, the UDP
# allowlist cases, went with it).
#
# The one change made to syslog.alloy: the scratch network cannot be
# 10.0.99.0/24 without taking the monitoring host's real route to VLAN 99, so
# the allowed address literal is rewritten to the scratch "morpheus", in the
# morpheus rule and in the neo rule's "<address>;neo". The rewrite has to
# match both, or this fails rather than testing a file with no allowlist in it.
#
# Usage: scripts/check_syslog_senders.sh [--skips-file PATH] [--alloy-file PATH]
#   --alloy-file  test a different syslog config (used to measure alternatives
#                 and to check that this check fails when the fix is reverted)

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ALLOY_FILE="${REPO_ROOT}/stacks/observability/alloy/syslog.alloy"
SKIPS_FILE=""

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
info() { printf '\033[0;34m--\033[0m %s\n' "$*"; }
pass() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
fail() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; FAILED=1; }

while (($#)); do
  case "$1" in
    --skips-file) SKIPS_FILE="${2:?--skips-file needs a path}"; shift ;;
    --alloy-file) ALLOY_FILE="${2:?--alloy-file needs a path}"; shift ;;
    *) die "unknown argument: $1" ;;
  esac
  shift
done
[[ -f "${ALLOY_FILE}" ]] || die "no such file: ${ALLOY_FILE}"

# Fixed addresses need a user-defined Docker network, so there is no
# native-binary fallback the way check_loki_rules.sh has one. Recorded as a
# skip and not passed, on the same contract (#68).
if ! { command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; }; then
  msg="no docker daemon — syslog sender allowlist not exercised"
  printf '\033[0;33m  SKIP\033[0m %s\n' "${msg}"
  [[ -n "${SKIPS_FILE}" ]] && printf '%s\n' "${msg}" >> "${SKIPS_FILE}"
  exit 0
fi

LOKI_IMAGE="$("${REPO_ROOT}/scripts/image-for.sh" loki)"
ALLOY_IMAGE="$("${REPO_ROOT}/scripts/image-for.sh" alloy)"

# A /24 nothing in the lab uses. Docker adds a host route for it while the
# network exists, so it must not overlap anything real.
NET_PREFIX="172.31.244"
LOKI_IP="${NET_PREFIX}.2"
ALLOY_IP="${NET_PREFIX}.3"
ALLOWED_IP="${NET_PREFIX}.10"
STRANGER_IP="${NET_PREFIX}.11"

TAG="syslogcheck-$$"
NET="${TAG}"
WORK="$(mktemp -d)"
# shellcheck disable=SC2317,SC2329  # reached through the EXIT trap
cleanup() {
  docker rm -f "${TAG}-loki" "${TAG}-alloy" >/dev/null 2>&1 || true
  docker network rm "${NET}" >/dev/null 2>&1 || true
  rm -rf "${WORK}" 2>/dev/null || true
}
trap cleanup EXIT

# The one PyYAML bootstrap (#848), as in check_loki_rules.sh: the host's
# python3-yaml, or on a runner the hash-pinned scripts/requirements.txt.
pydeps="$(python3 "${REPO_ROOT}/scripts/_deps.py" --pythonpath)" \
  || die "PyYAML is required: sudo apt install python3-yaml"
[[ -n "${pydeps}" ]] && export PYTHONPATH="${pydeps}${PYTHONPATH:+:${PYTHONPATH}}"

mkdir -p "${WORK}/data" "${WORK}/rules/fake" "${WORK}/alloy" "${WORK}/tls"

# Certificates for the TLS cases, from a throwaway CA shaped as
# scripts/gen-certs.sh issues: the listener's own serverAuth leaf with the
# scratch Alloy's address as an IP SAN, morpheus's clientAuth leaf, a second
# clientAuth leaf from the same CA, a serverAuth leaf standing in for a server
# key lifted from Grafana, and a clientAuth leaf from a second CA.
command -v openssl >/dev/null 2>&1 || die "openssl is required for the TLS cases"
mkca() { # dir
  openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj "/CN=syslogcheck-$1" \
    -keyout "${WORK}/tls/$1-ca-key.pem" -out "${WORK}/tls/$1-ca.pem" \
    -addext 'basicConstraints=critical,CA:TRUE,pathlen:0' \
    -addext 'keyUsage=critical,keyCertSign,cRLSign' 2>/dev/null
}
mkleaf() { # name ca eku san
  openssl req -newkey rsa:2048 -nodes -subj "/CN=$1" \
    -keyout "${WORK}/tls/$1-key.pem" -out "${WORK}/tls/$1.csr" 2>/dev/null
  openssl x509 -req -in "${WORK}/tls/$1.csr" -days 1 \
    -CA "${WORK}/tls/$2-ca.pem" -CAkey "${WORK}/tls/$2-ca-key.pem" -CAcreateserial \
    -out "${WORK}/tls/$1.pem" \
    -extfile <(printf 'subjectAltName=%s\nbasicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=%s\n' "$4" "$3") 2>/dev/null
}
mkca estate
mkca other
mkleaf cert     estate serverAuth "IP:${ALLOY_IP}"
mkleaf morpheus estate clientAuth "DNS:morpheus.matrix.elysium"
mkleaf sibling  estate clientAuth "DNS:sibling.matrix.elysium"
mkleaf grafana  estate serverAuth "DNS:grafana.matrix.elysium"
mkleaf rogue    other  clientAuth "DNS:morpheus.matrix.elysium"
# The names syslog.alloy reads, under the path compose mounts them at:
# cert.pem and key.pem are the listener's own, morpheus.pem is the pin.
# ca.pem is for the senders, which check the listener against it.
cp "${WORK}/tls/estate-ca.pem" "${WORK}/tls/ca.pem"
mv "${WORK}/tls/cert-key.pem" "${WORK}/tls/key.pem"
python3 "${REPO_ROOT}/scripts/loki_scratch_config.py" \
  "${REPO_ROOT}/stacks/observability/loki/loki-config.yaml" "${WORK}" --for-tests \
  > "${WORK}/loki.yaml"

# The address rewrite, asserted to happen at all.
python3 - "${ALLOY_FILE}" "${WORK}/alloy/syslog.alloy" "${ALLOWED_IP}" <<'REWRITE'
import sys
src, dst, ip = sys.argv[1:]
text = open(src, encoding="utf-8").read()
esc = ip.replace(".", "\\\\.")
for old, new in (('"10\\\\.0\\\\.99\\\\.1"', '"' + esc + '"'),
                 ('"10\\\\.0\\\\.99\\\\.1;neo"', '"' + esc + ';neo"')):
    if text.count(old) != 1:
        sys.exit(f"the sender literal {old} is not in {src} exactly once: nothing to test")
    text = text.replace(old, new)
open(dst, "w", encoding="utf-8").write(text)
REWRITE
chmod -R a+rwX "${WORK}"

docker network create --subnet "${NET_PREFIX}.0/24" --gateway "${NET_PREFIX}.1" "${NET}" >/dev/null

# homelab.logs=off keeps production Alloy, if it is running on this daemon,
# from ingesting these containers' own output.
docker run -d --name "${TAG}-loki" --label homelab.logs=off \
  --network "${NET}" --ip "${LOKI_IP}" --user "$(id -u):$(id -g)" \
  -v "${WORK}:${WORK}" -w "${WORK}" "${LOKI_IMAGE}" \
  -config.file="${WORK}/loki.yaml" -target=all >/dev/null

docker run -d --name "${TAG}-alloy" --label homelab.logs=off \
  --network "${NET}" --ip "${ALLOY_IP}" \
  -e LOKI_URL="http://${LOKI_IP}:3100/loki/api/v1/push" \
  -v "${WORK}/alloy:/etc/alloy:ro" -v "${WORK}/tls:/etc/syslog-tls:ro" "${ALLOY_IMAGE}" \
  run --server.http.listen-addr=0.0.0.0:12345 --disable-reporting --storage.path=/tmp/alloy /etc/alloy >/dev/null

wait_for() { # url seconds
  local i
  for ((i = 0; i < $2; i++)); do
    curl -fsS -m 2 "$1" >/dev/null 2>&1 && return 0
    sleep 1
  done
  return 1
}

wait_for "http://${LOKI_IP}:3100/ready" 90 || {
  docker logs --tail 20 "${TAG}-loki" 2>&1 | sed 's/^/        /'
  die "scratch Loki never became ready"
}
# What has to be up is the TLS listener on 6514, so wait for the syslog
# source's own metric rather than /-/ready: on a busy daemon /-/ready once took
# past 60s while the log already said "syslog listening". A line sent before
# the listener exists never arrives, so this is a hard wait, not a sleep.
alloy_up=0
for ((i = 0; i < 120; i++)); do
  # Not `curl | grep -q`: grep -q exits at the first match, curl takes a
  # write error, and pipefail turns a found pattern into a failure. curl's own
  # status still counts: a timed-out transfer can stop after the match.
  if metrics="$(curl -fsS -m 2 "http://${ALLOY_IP}:12345/metrics" 2>/dev/null)" \
       && grep -q '^loki_source_syslog' <<<"${metrics}"; then
    alloy_up=1
    break
  fi
  sleep 1
done
# A listener whose tls_config was lost would still listen, in plain TCP, and
# every refusal below would then fail for the wrong reason. Alloy says which
# it started. Matched on the port, not the address: Alloy logs 0.0.0.0 as
# `[::]` inside the container. And waited for, not read once: the syslog
# metric can appear before this line is written.
tls_up=0
if ((alloy_up)); then
  for ((i = 0; i < 30; i++)); do
    # Not `docker logs | grep -q`: grep -q exits at the first match, docker logs
    # takes SIGPIPE, and pipefail turns a found pattern into exit 141.
    if grep -qE 'address=[^ ]*:6514 protocol=tcp tls=true' <<<"$(docker logs "${TAG}-alloy" 2>&1)"; then
      tls_up=1
      break
    fi
    sleep 1
  done
  if ((!tls_up)); then
    docker logs --tail 20 "${TAG}-alloy" 2>&1 | sed 's/^/        /'
    die "the 6514 listener did not start with TLS"
  fi
fi
if ((!alloy_up)); then
  docker logs --tail 20 "${TAG}-alloy" 2>&1 | sed 's/^/        /'
  curl -sS -m 2 "http://${ALLOY_IP}:12345/-/ready" 2>&1 | sed 's/^/        ready: /' || true
  die "scratch Alloy's syslog listener never came up"
fi

dropped() {
  curl -fsS -m 5 "http://${ALLOY_IP}:12345/metrics" \
    | awk '/^loki_process_dropped_lines_total\{/ && /reason="syslog_sender_not_allowed"/ {s += $NF} END {print s + 0}'
}

send_udp() { # from-ip line
  docker run --rm --label homelab.logs=off --network "${NET}" --ip "$1" \
    --entrypoint bash "${ALLOY_IMAGE}" \
    -c 'printf "%s\n" "$1" > "/dev/udp/$2/1514"' _ "$2" "${ALLOY_IP}"
}

# RFC 5424 with octet-counted framing, as syslog-ng's syslog() driver sends
# it, through openssl s_client in the pinned Alloy image. The last argument
# names the client certificate, or is empty for none.
send_tls() { # from-ip line cert-name
  docker run --rm --label homelab.logs=off --network "${NET}" --ip "$1" \
    -v "${WORK}/tls:/tls:ro" --entrypoint bash "${ALLOY_IMAGE}" -c '
      msg="$1"; args=(-connect "$2:6514" -CAfile /tls/ca.pem -quiet -no_ign_eof)
      [[ -n "$3" ]] && args+=(-cert "/tls/$3.pem" -key "/tls/$3-key.pem")
      printf "%d %s" "${#msg}" "${msg}" | timeout 15 openssl s_client "${args[@]}" >/dev/null 2>&1 || true
    ' _ "$2" "${ALLOY_IP}" "$3"
}
rfc5424() { # hostname token [app] [pri]
  printf '<%s>1 %s %s %s 4242 - - %s,,,1000000103,igc0.20,match,block,in,4 [Priority: 1]' \
    "${4:-134}" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "${3:-filterlog}" "$2"
}

RUN_ID="$(date +%s)-$$"
TOK_UDP="udp-allowed-${RUN_ID}"
TOK_TLS="tls-allowed-${RUN_ID}"
TOK_TLS_EVIL="tls-evilname-${RUN_ID}"
TOK_TLS_NOCERT="tls-nocert-${RUN_ID}"
TOK_TLS_SIBLING="tls-sibling-${RUN_ID}"
TOK_TLS_SERVER="tls-serverleaf-${RUN_ID}"
TOK_TLS_OTHERCA="tls-otherca-${RUN_ID}"
TOK_TLS_STRANGER="tls-stranger-${RUN_ID}"
TOK_NEO="neo-filterlog-${RUN_ID}"
TOK_NEO_SURICATA="neo-suricata-${RUN_ID}"
TOK_NEO_STRANGER="neo-stranger-${RUN_ID}"
STAMP="$(LC_ALL=C date -u '+%b %e %H:%M:%S')"

dropped_before="$(dropped)"
# Every refusal goes before the accepted lines. See the header for why.
send_udp "${ALLOWED_IP}" "<134>${STAMP} filterlog[4242]: ${TOK_UDP},,,1000000103,igc0.20,match,block,in,4"

# The TLS refusals first, for the same reason.
send_tls "${ALLOWED_IP}"  "$(rfc5424 - "${TOK_TLS_NOCERT}")"   ""
send_tls "${ALLOWED_IP}"  "$(rfc5424 - "${TOK_TLS_SIBLING}")"  sibling
send_tls "${ALLOWED_IP}"  "$(rfc5424 - "${TOK_TLS_SERVER}")"   grafana
send_tls "${ALLOWED_IP}"  "$(rfc5424 - "${TOK_TLS_OTHERCA}")"  rogue
send_tls "${STRANGER_IP}" "$(rfc5424 - "${TOK_TLS_STRANGER}")" morpheus
send_tls "${STRANGER_IP}" "$(rfc5424 neo "${TOK_NEO_STRANGER}")" morpheus
send_tls "${ALLOWED_IP}"  "$(rfc5424 - "${TOK_TLS}")"          morpheus
send_tls "${ALLOWED_IP}"  "$(rfc5424 evil "${TOK_TLS_EVIL}")"  morpheus
# 142 is local1.info, the facility syslog.alloy maps to Skids's Suricata.
send_tls "${ALLOWED_IP}"  "$(rfc5424 neo "${TOK_NEO}")"                     morpheus
send_tls "${ALLOWED_IP}"  "$(rfc5424 neo "${TOK_NEO_SURICATA}" suricata 142)" morpheus

# Prints the label set of every stream holding the token, one JSON per line.
streams_with() {
  python3 - "http://${LOKI_IP}:3100" "$1" <<'QUERY'
import json, sys, time, urllib.parse, urllib.request
base, token = sys.argv[1:]
now = time.time_ns()
q = urllib.parse.urlencode({
    "query": '{source="network"} |= "%s"' % token,
    "start": now - 600 * 10**9, "end": now + 60 * 10**9, "limit": 100,
})
with urllib.request.urlopen(f"{base}/loki/api/v1/query_range?{q}", timeout=10) as r:
    for s in json.load(r)["data"]["result"]:
        print(json.dumps(s["stream"], sort_keys=True))
QUERY
}

wait_streams() { # token seconds -> prints streams once present
  local out i
  for ((i = 0; i < $2; i++)); do
    out="$(streams_with "$1" || true)"
    [[ -n "${out}" ]] && { printf '%s\n' "${out}"; return 0; }
    sleep 1
  done
  return 1
}

FAILED=0
info "sent one line over UDP and ten over TLS through ${ALLOY_FILE#"${REPO_ROOT}"/}"

# host_is <streams> — every stream carries host="morpheus" and nothing else
# says `evil`.
host_is_morpheus() {
  python3 -c '
import json, sys
streams = [json.loads(l) for l in sys.stdin if l.strip()]
ok = streams and all(s.get("host") == "morpheus" and "evil" not in s.values() for s in streams)
sys.exit(0 if ok else 1)'
}

# --- TLS (#1049) ---------------------------------------------------------------

transport_is_tls() {
  python3 -c '
import json, sys
streams = [json.loads(l) for l in sys.stdin if l.strip()]
sys.exit(0 if streams and all(s.get("transport") == "tls" for s in streams) else 1)'
}

if s4="$(wait_streams "${TOK_TLS}" 45)"; then
  if printf '%s\n' "${s4}" | host_is_morpheus && printf '%s\n' "${s4}" | transport_is_tls; then
    pass "TLS with morpheus's client certificate stored as host=\"morpheus\", transport=\"tls\""
  else
    fail "TLS line stored with the wrong labels: ${s4}"
  fi
else
  fail "TLS line with morpheus's client certificate never reached Loki"
fi

if s5="$(wait_streams "${TOK_TLS_EVIL}" 15)"; then
  if printf '%s\n' "${s5}" | host_is_morpheus; then
    pass "over TLS too, a message hostname of \"evil\" does not override host=\"morpheus\""
  else
    fail "over TLS the message hostname set the labels: ${s5}"
  fi
else
  fail "TLS line with a hostname never reached Loki"
fi

# --- neo, relayed by morpheus (ADR-0127) ----------------------------------------

# neo_labels_ok <forbidden label>... — every stream is host="neo",
# app="routeros", and carries none of the named labels.
neo_labels_ok() {
  python3 -c '
import json, sys
bad = sys.argv[1:]
streams = [json.loads(l) for l in sys.stdin if l.strip()]
ok = streams and all(s.get("host") == "neo" and s.get("app") == "routeros"
                     and not any(b in s for b in bad) for s in streams)
sys.exit(0 if ok else 1)' "$@"
}

if s11="$(wait_streams "${TOK_NEO}" 15)"; then
  if printf '%s\n' "${s11}" | neo_labels_ok action interface direction; then
    pass "hostname \"neo\" on morpheus's connection is host=\"neo\", and its filterlog tag becomes app=\"routeros\""
  else
    fail "neo's line tagged filterlog was stored with the wrong labels: ${s11}"
  fi
else
  fail "neo's line on morpheus's connection never reached Loki"
fi

if s12="$(wait_streams "${TOK_NEO_SURICATA}" 15)"; then
  if printf '%s\n' "${s12}" | neo_labels_ok interface priority classification; then
    pass "neo's line tagged suricata on Skids's facility gets app=\"routeros\" and no interface"
  else
    fail "neo's line tagged suricata was stored with the wrong labels: ${s12}"
  fi
else
  fail "neo's line tagged suricata never reached Loki"
fi

absent() { # token description
  local out
  if ! out="$(streams_with "$1")"; then
    fail "the Loki query for $2 failed, so its absence is unproven"
  elif [[ -z "${out}" ]]; then
    pass "$2 is not in Loki"
  else
    fail "$2 was stored: ${out}"
  fi
}
absent "${TOK_UDP}"          "a UDP line from morpheus's own address"
absent "${TOK_TLS_NOCERT}"   "a TLS line with no client certificate"
absent "${TOK_TLS_SIBLING}"  "a TLS line with another client certificate from the same CA"
absent "${TOK_TLS_SERVER}"   "a TLS line authenticated with a serverAuth leaf"
absent "${TOK_TLS_OTHERCA}"  "a TLS line with another CA's client certificate"
absent "${TOK_TLS_STRANGER}" "a TLS line with morpheus's certificate from ${STRANGER_IP}"
absent "${TOK_NEO_STRANGER}" "a line with hostname neo from ${STRANGER_IP}"

# The handshake refusals, by Alloy's own reason, so a refusal for some other
# cause (a broken leaf, a wrong path) cannot pass as the intended one. Cases 7,
# 8 and 9 all fail the pin the same way: none of them is morpheus.pem.
ALLOY_LOG="$(docker logs "${TAG}-alloy" 2>&1)"
if grep -qF "client didn't provide a certificate" <<< "${ALLOY_LOG}"; then
  pass "Alloy refused a handshake with no client certificate"
else
  fail "Alloy never logged \"client didn't provide a certificate\""
fi
unknown="$(grep -cF "certificate signed by unknown authority" <<< "${ALLOY_LOG}" || true)"
if ((unknown == 3)); then
  pass "Alloy refused the three certificates that are not the pinned one"
else
  fail "Alloy logged \"unknown authority\" ${unknown} times, expected 3"
fi

dropped_after="$(dropped)"
if ((dropped_after - dropped_before == 2)); then
  pass "both TLS lines from ${STRANGER_IP} are counted (reason=\"syslog_sender_not_allowed\")"
else
  fail "drop counter moved by $((dropped_after - dropped_before)), expected 2"
fi

exit "${FAILED}"
