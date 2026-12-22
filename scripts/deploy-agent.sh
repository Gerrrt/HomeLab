#!/usr/bin/env bash
#
# Deploy, or redeploy, the Alloy agent on a monitored host.
#
#   ./scripts/deploy-agent.sh [--runtime docker|native] [--monitoring-host IP]
#                             [--no-verify] [--metrics-only] <user@host>
#   --metrics-only ships config.alloy without logs.alloy — metrics, no logs,
#   for the range host gandalf (#1651); it cannot be a docker host.
#
# One command, two runtimes, same result: the agent on the target runs the
# Alloy version compose.yaml pins, with the hardening compose.yaml applies, on
# the agent config this checkout holds. Run it again after a config change or
# an image bump and the host converges. It is safe to run from macOS — the
# local half is ssh, tar, cksum and curl, and every host-side step runs in one
# bash heredoc on the Linux target.
#
# Why this exists
# ---------------
# `oracle` was deployed on 2026-08-30 by hand from the runbook, and on
# 2026-09-01 it was found running:
#
#   - grafana/alloy:v1.18.1, while compose.yaml pinned v1.19.2 — the runbook
#     said "keep the tag in step" and nothing did;
#   - --privileged, no cap_drop, no cgroupns, no group_add — the shape #188
#     removed from compose.yaml a day after the host was deployed, and the
#     runbook still described;
#   - a config from the day it was copied, missing the self-scrape block (#81)
#     and the textfile collector (#77) — so `oracle-alloy` never existed in
#     Prometheus and nobody noticed, because nothing compared the two files;
#   - no volume for /var/lib/alloy/data, so every `docker rm` discarded the
#     WAL and the positions file;
#   - and a verification step in the runbook — `docker logs ... | grep -c
#     level=error` — that could never fail, because Alloy logs to stderr and
#     the pipe only carried stdout.
#
# Every one of those is a copy of compose.yaml drifting from compose.yaml. The
# fix is to not copy: the image comes from scripts/image-for.sh, the flags
# below are compose.yaml's `alloy` service written out as `docker run`, and
# the config is whatever stacks/observability/alloy/ holds right now.
#
# Two runtimes
# ------------
# docker  The compose service as `docker run`. Config in a named volume
#         (alloy-config) rather than a root-owned bind mount, so an account in
#         the docker group needs no sudo, and so that "edit the file and forget
#         to restart" cannot happen: the container is always recreated, and the
#         running config is the shipped config by construction.
# native  The .deb from the Alloy GitHub release matching the compose tag, for
#         a host that should not run Docker — Saruman is a Proxmox hypervisor,
#         whose own firewall ADR-0014 relies on and whose iptables Docker would
#         rewrite. No apt repository, deliberately: a repository installs
#         whatever is newest, and the version would then live in two places.
#         A Dependabot bump reaches a native host the same way it reaches a
#         Docker host — by running this again, once the bump's .deb sha256s
#         are in stacks/observability/alloy/alloy-deb.sha256 (below).
#
# What ships where
# ----------------
# config.alloy always; logs.alloy too, except to a --metrics-only host;
# docker.alloy only to the docker runtime, and never with --metrics-only;
# syslog.alloy never — it is the listener morpheus sends to, and it belongs on the
# monitoring host alone. The header of alloy/config.alloy has the reasoning.
#
# ingest-ca.pem, the estate CA's certificate, goes with them to every target,
# and INGEST_CA_FILE names it: the writers verify an https endpoint against it.
# Both proxies serve https under that CA, the estate's since #764 and the lab's
# since #1430, which reuses alexander's Grafana leaf. It is committed, so the
# Mac's checkout has it too.
#
# The token
# ---------
# 9090 and 3100 on the monitoring host are its ingest proxy, which passes a
# push through only with this host's agent token (#182, ADR-0067). The token is
# INGEST_TOKEN_<HOST> in secrets/observability.sops.yaml, with <HOST> the
# target's `hostname` upper-cased and every character that is not a letter or
# digit mapped to `_`. It is decrypted here with the checkout's SOPS key. Where
# that key is not present (the Mac, for Saruman), export INGEST_TOKEN yourself
# from the password manager and it is used instead. It reaches the target on
# ssh's stdin, never on a command line either side, and lands in a 0600
# file (native) or the container's environment (docker).
#
# The arrival check below reads Prometheus and Loki through the same proxy and
# needs the READER token: INGEST_TOKEN_READER, decrypted the same way, or
# exported. Without one it is skipped, with a warning.
#
# FOR THE LAB (--monitoring-host 10.0.30.40, phoenix) nothing is decrypted.
# The lab's proxy has its own tokens, in secrets/lab.sops.yaml on alexander,
# which no checkout here can open (#834). Export INGEST_TOKEN and
# INGEST_TOKEN_READER from that file before running this. Decrypting the
# estate's file instead would hand a lab host the estate's reader token, and
# send it across the segment built to hold attackers, which ADR-0007 forbids.
#
# What it does not do
# -------------------
# Firewall rules. A host outside VLAN 99 needs a pass to 10.0.99.20 on 9090
# and 3100 before its pushes get anywhere; the runbook says where that rule
# goes and what it must sit above. This script will tell you the pushes are
# failing, which is the most it can know.
#
# Verification is the part the runbook got wrong, so it is the part this
# script is strict about: the process must stay up for ten consecutive
# seconds, and then a full sixty-second window of its log must contain zero
# level=error lines — read from stderr, where they actually are. The first
# minute after a fresh deploy is *expected* to be noisy (Loki rejects every
# container log line older than its retention window), so the gate waits for
# the noise to stop rather than for it to never start.

set -euo pipefail

info()  { printf '\033[0;34m→\033[0m %s\n' "$*" >&2; }
pass()  { printf '\033[0;32m✓\033[0m %s\n' "$*" >&2; }
warn()  { printf '\033[0;33m!\033[0m %s\n' "$*" >&2; }
die()   { printf '\033[0;31m✗\033[0m %s\n' "$*" >&2; exit 1; }

# The usage block in the header, from the command line to the first empty
# comment line: bounded by the text, not by line numbers that go stale.
usage() {
  awk '/^#   \.\/scripts\/deploy-agent\.sh/ {on = 1} on && /^#$/ {exit}
       on {sub(/^# ?/, ""); print}' "${BASH_SOURCE[0]}" >&2
  exit "${1:-1}"
}

RUNTIME=""
MON="10.0.99.20"
VERIFY=1
METRICS_ONLY=0
TARGET=""

while (($#)); do
  case "$1" in
    --runtime)          RUNTIME="${2:-}"; shift 2 ;;
    --monitoring-host)  MON="${2:-}"; shift 2 ;;
    --no-verify)        VERIFY=0; shift ;;
    --metrics-only)     METRICS_ONLY=1; shift ;;
    -h|--help)          usage 0 ;;
    -*)                 die "unknown flag: $1" ;;
    *)                  [[ -z "$TARGET" ]] || die "one target only (got '$TARGET' and '$1')"
                        TARGET="$1"; shift ;;
  esac
done
[[ -n "$TARGET" ]] || usage
case "$RUNTIME" in ""|docker|native) ;; *) die "--runtime must be docker or native, not '$RUNTIME'" ;; esac

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ALLOY_DIR="${REPO_ROOT}/stacks/observability/alloy"
[[ -f "${ALLOY_DIR}/config.alloy" ]] || die "no config.alloy under ${ALLOY_DIR}"
PROXY_DIR="${REPO_ROOT}/stacks/observability/docker-socket-proxy"
[[ -f "${PROXY_DIR}/haproxy.cfg" ]] || die "no haproxy.cfg under ${PROXY_DIR}"

# The one place a version lives is compose.yaml; both runtimes read it from
# there. `--tag-only` strips the digest for the .deb URL; the docker runtime
# keeps it, so a remote host runs exactly the bytes the monitoring host does.
IMAGE="$("${REPO_ROOT}/scripts/image-for.sh" alloy)"
# The Docker runtime's socket proxy: the estate's, same digest (#193). Resolved
# whatever the runtime, because a native host simply never uses it.
PROXY_IMAGE="$("${REPO_ROOT}/scripts/image-for.sh" docker-socket-proxy)"
tag="$("${REPO_ROOT}/scripts/image-for.sh" --tag-only alloy)"
VERSION="${tag##*:v}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "could not read a version out of '${tag}'"

# The native runtime's .deb is held to a sha256 committed here, as the docker
# runtime is held to the image digest: TLS to github.com proves only where the
# bytes came from, and a checksum file fetched from the same release proves
# only that they arrived whole. The lines are copied from the release's own
# SHA256SUMS asset, for the architectures the estate runs. A version with no
# line is refused before anything on the host changes; after an alloy bump,
# add the new version's lines (amd64 and arm64) from
# https://github.com/grafana/alloy/releases/download/v<version>/SHA256SUMS.
DEB_SUMS_FILE="${ALLOY_DIR}/alloy-deb.sha256"
[[ -f "${DEB_SUMS_FILE}" ]] || die "no ${DEB_SUMS_FILE#"${REPO_ROOT}/"} — it is committed; is this checkout current?"
DEB_SUMS="$(grep -E "^[0-9a-f]{64}  alloy-${VERSION//./\\.}-1\.[a-z0-9]+\.deb\$" "${DEB_SUMS_FILE}" || true)"

# Both proxies serve https under the estate CA: the estate's on 9090 and 3100
# (#764), the lab's on 9443 and 13100 (#1430), whose plain ports were closed on
# 2026-11-12. CURL_CA is what every curl below adds to reach the
# same proxy the agent will: the committed CA, so the Mac verifies exactly what
# the agent does, with no certificates/ directory on it.
ESTATE_MON="10.0.99.20"
if [[ "${MON}" == "${ESTATE_MON}" ]]; then
  PROM_PORT=9090; LOKI_PORT=3100
else
  PROM_PORT=9443; LOKI_PORT=13100
fi
CURL_CA=(--cacert "${ALLOY_DIR}/ingest-ca.pem")
MON_URL="https://${MON}"
LOKI_URL="${MON_URL}:${LOKI_PORT}/loki/api/v1/push"
PROMETHEUS_REMOTE_WRITE_URL="${MON_URL}:${PROM_PORT}/api/v1/write"

SSH=(ssh -o BatchMode=yes -o ConnectTimeout=10 "$TARGET")

# ---------------------------------------------------------------------------
# Preflight
# ---------------------------------------------------------------------------
info "connecting to ${TARGET}"
# ssh's own words, not a guess: the first run against Saruman said "the key
# must already be authorised" over a stderr it had thrown away, when the actual
# answer could have been an unknown host key, a password-only root, or a route
# that does not exist. BatchMode turns every one of those into a fast failure
# with a distinct message, so show it.
ssh_err="$(mktemp "${TMPDIR:-/tmp}/deploy-agent.XXXXXX")"
if ! HOST="$("${SSH[@]}" hostname 2>"${ssh_err}")"; then
  sed 's/^/    /' "${ssh_err}" >&2
  rm -f "${ssh_err}"
  die "cannot reach ${TARGET} non-interactively. Unknown host key: connect once by hand and accept it. Permission denied: authorise your key (ssh-copy-id). Timed out: no route from here."
fi
rm -f "${ssh_err}"
[[ -n "$HOST" ]] || die "${TARGET} returned an empty hostname"

if [[ -z "$RUNTIME" ]]; then
  RUNTIME="$("${SSH[@]}" 'command -v docker >/dev/null 2>&1 && echo docker || echo native')"
  info "runtime not given; ${HOST} has $([[ $RUNTIME == docker ]] && echo "a Docker socket" || echo "no docker binary") → ${RUNTIME}"
fi

# Which files this host gets. config.alloy is the metrics pipeline; logs.alloy
# is the log pipeline (#1651), deployed with it everywhere EXCEPT a
# --metrics-only host, which ships metrics and no logs. docker.alloy's
# components forward to logs.alloy's log_processor and loki.write, so it cannot
# ride a metrics-only deploy. Never syslog.alloy — see the header.
FILES=(config.alloy)
if ((METRICS_ONLY)); then
  [[ "$RUNTIME" != docker ]] || die "--metrics-only cannot ship docker.alloy, whose log components need the logs.alloy pipeline this mode leaves off"
else
  FILES+=(logs.alloy)
  [[ "$RUNTIME" == docker ]] && FILES+=(docker.alloy)
fi
# The estate's CA, at the path the agent will read it from: /etc/alloy is the
# config directory on both runtimes, and Alloy loads only *.alloy from it
# (measured on the pinned image with a .pem beside the config).
# Both proxies' leaves are from the estate CA (#764, #1430), so every target
# gets it.
[[ -f "${ALLOY_DIR}/ingest-ca.pem" ]] || die "no ingest-ca.pem under ${ALLOY_DIR} — it is committed; is this checkout current?"
FILES+=(ingest-ca.pem)
INGEST_CA_FILE="/etc/alloy/ingest-ca.pem"

if [[ "$RUNTIME" == native && -z "${DEB_SUMS}" ]]; then
  die "no sha256 for alloy ${VERSION}'s .deb in ${DEB_SUMS_FILE#"${REPO_ROOT}/"}: copy the .deb lines from https://github.com/grafana/alloy/releases/download/v${VERSION}/SHA256SUMS into it; nothing was changed"
fi

pass "target ${HOST} · runtime ${RUNTIME} · alloy ${VERSION} · files ${FILES[*]}"

# ---------------------------------------------------------------------------
# The host's agent token, and the reader token for the arrival check
# ---------------------------------------------------------------------------
TOKEN_KEY="INGEST_TOKEN_$(printf '%s' "$HOST" | tr '[:lower:]' '[:upper:]' | tr -c 'A-Z0-9' '_')"
# An exported INGEST_TOKEN / INGEST_TOKEN_READER wins. Otherwise decrypt, if
# this checkout can. load_secrets sets shell variables without exporting them,
# and exits if sops cannot decrypt, so it runs in a subshell and only the two
# values come back out. Its stderr is left alone: it says why a decrypt
# failed, and it never prints a value.
# Where a refused token's other half lives, for the messages below: the
# estate's proxy and file, or the lab's (#834).
if [[ "${MON}" == "${ESTATE_MON}" ]]; then
  TOKEN_FILE="secrets/observability.sops.yaml"; PROXY_FILE="stacks/observability/Caddyfile"
else
  TOKEN_FILE="secrets/lab.sops.yaml"; PROXY_FILE="stacks/lab/Caddyfile"
fi
if [[ "${MON}" != "${ESTATE_MON}" ]]; then
  [[ -n "${INGEST_TOKEN:-}" ]] \
    || die "no agent token for ${HOST}: ${MON} is not the estate's stack, so nothing is decrypted here. Export INGEST_TOKEN from secrets/lab.sops.yaml on alexander (${TOKEN_KEY}), and INGEST_TOKEN_READER for the arrival check (#834)"
elif [[ -z "${INGEST_TOKEN:-}" || -z "${INGEST_TOKEN_READER:-}" ]]; then
  # Why nothing was decrypted, if nothing was. Without it, a checkout with no
  # sops or no age key got the "add the token" message for a token that was
  # already in the file.
  no_decrypt=""
  if ! command -v sops >/dev/null 2>&1; then
    no_decrypt="sops is not installed on this machine"
  elif [[ ! -f "${REPO_ROOT}/${TOKEN_FILE}" ]]; then
    no_decrypt="${TOKEN_FILE} is not in this checkout"
  else
    # The first line says whether load_secrets succeeded, so a failed decrypt
    # is told apart from a file that decrypts but has no key for this host.
    decrypted="$(
      # shellcheck source=scripts/secrets-env.sh
      source "${REPO_ROOT}/scripts/secrets-env.sh" || { echo failed; exit 0; }
      load_secrets observability >/dev/null || { echo failed; exit 0; }
      printf 'ok\n%s\n%s\n' "${!TOKEN_KEY:-}" "${INGEST_TOKEN_READER:-}"
    )" || true
    { read -r dec_status; read -r dec_agent; read -r dec_reader; } <<< "${decrypted}" || true
    [[ "${dec_status:-}" == ok ]] \
      || no_decrypt="this checkout could not decrypt ${TOKEN_FILE} (the error above says why)"
    INGEST_TOKEN="${INGEST_TOKEN:-${dec_agent:-}}"
    INGEST_TOKEN_READER="${INGEST_TOKEN_READER:-${dec_reader:-}}"
    unset decrypted dec_status dec_agent dec_reader
  fi
  if [[ -z "${INGEST_TOKEN:-}" && -n "${no_decrypt}" ]]; then
    die "no agent token for ${HOST}: ${no_decrypt}. Run this from a checkout that holds the SOPS key (the monitoring host), or export INGEST_TOKEN (${TOKEN_KEY}) and INGEST_TOKEN_READER from the password manager (docs/runbooks/add-monitored-device.md)"
  fi
fi
[[ -n "${INGEST_TOKEN:-}" ]] \
  || die "no agent token for ${HOST}: add ${TOKEN_KEY} to secrets/observability.sops.yaml and a line for it to stacks/observability/Caddyfile, or export INGEST_TOKEN (docs/runbooks/add-monitored-device.md)"
# The token is written into a shell assignment and an EnvironmentFile on the
# far side. Refusing anything but a plain token character set keeps both
# quoting-safe, and every generator the repository names produces this.
[[ "${INGEST_TOKEN}" =~ ^[A-Za-z0-9._~+/=-]{32,}$ ]] \
  || die "${TOKEN_KEY} is shorter than 32 characters or contains a character other than letters, digits and ._~+/=-"
pass "agent token ${TOKEN_KEY} loaded (${#INGEST_TOKEN} characters)"

# ---------------------------------------------------------------------------
# Stage the config on the host and prove it arrived intact
# ---------------------------------------------------------------------------
STAGE="$("${SSH[@]}" 'mktemp -d /tmp/alloy-deploy.XXXXXX')"
[[ "$STAGE" == /tmp/alloy-deploy.* ]] || die "unexpected stage directory '${STAGE}'"
# The socket proxy's HAProxy config, in a stage of its own because the Alloy
# step below copies everything in STAGE into alloy-config. Staged whatever the
# runtime, like PROXY_IMAGE, because a native host simply never uses it.
PROXY_STAGE="$("${SSH[@]}" 'mktemp -d /tmp/alloy-deploy-proxy.XXXXXX')"
[[ "$PROXY_STAGE" == /tmp/alloy-deploy-proxy.* ]] || die "unexpected stage directory '${PROXY_STAGE}'"
cleanup() { "${SSH[@]}" "rm -rf '${STAGE}' '${PROXY_STAGE}'" >/dev/null 2>&1 || true; }
trap cleanup EXIT

tar -C "$ALLOY_DIR" -cf - "${FILES[@]}" | "${SSH[@]}" "tar -C '${STAGE}' -xf -"
tar -C "$PROXY_DIR" -cf - haproxy.cfg | "${SSH[@]}" "tar -C '${PROXY_STAGE}' -xf -"

# A truncated config does not fail loudly — Alloy starts and collects less —
# so the copy is checked, not assumed. cksum is POSIX and prints the same on
# macOS and Linux; sha256sum is not on macOS and shasum is not on a minimal
# Debian, so neither is used.
for f in "${FILES[@]}"; do
  local_sum="$(cksum < "${ALLOY_DIR}/${f}")"
  remote_sum="$("${SSH[@]}" "cksum < '${STAGE}/${f}'")"
  [[ "$local_sum" == "$remote_sum" ]] || die "${f} differs after copy (local ${local_sum}, remote ${remote_sum})"
done
local_sum="$(cksum < "${PROXY_DIR}/haproxy.cfg")"
remote_sum="$("${SSH[@]}" "cksum < '${PROXY_STAGE}/haproxy.cfg'")"
[[ "$local_sum" == "$remote_sum" ]] || die "haproxy.cfg differs after copy (local ${local_sum}, remote ${remote_sum})"
pass "staged ${FILES[*]} in ${STAGE}, and haproxy.cfg in ${PROXY_STAGE}"

# ---------------------------------------------------------------------------
# Everything host-side, in one shell on the host
# ---------------------------------------------------------------------------
# The variables are expanded HERE, on purpose, and passed as an environment
# prefix rather than as positional arguments: scripts/check_image_pins.py reads
# this heredoc as shell and requires every `docker run`/`docker pull` in it to
# name $IMAGE or $PROXY_IMAGE, which it traces to image-for.sh above. Rename
# either and the check fails, which is the check working. It also refuses a
# socket mount on anything but $PROXY_IMAGE.
#
# The token is the exception, and it travels differently: as the first line of
# the script itself, on ssh's stdin. The prefix above becomes the remote
# shell's command line, which any user on the target can read in `ps` while
# the deploy runs. stdin is not visible that way. The character set was
# checked above, so the single quotes cannot be broken out of.
# shellcheck disable=SC2029
{ printf "INGEST_TOKEN='%s'\n" "${INGEST_TOKEN}"; cat <<'REMOTE'
set -euo pipefail
export INGEST_TOKEN
info() { printf '\033[0;34m→\033[0m %s\n' "$*" >&2; }
pass() { printf '\033[0;32m✓\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[0;31m✗\033[0m %s\n' "$*" >&2; exit 1; }

# Stay up for ten consecutive seconds. A process about to die on a bad config
# is briefly alive, so one sample proves nothing — the same rule
# reload-config.sh applies on the monitoring host.
require_stable() {  # $1 = command that exits 0 while the agent is running
  local stable=0 deadline=$((SECONDS + 60))
  while ((stable < 10)); do
    if eval "$1"; then stable=$((stable + 1)); else stable=0; fi
    ((SECONDS < deadline)) || die "agent did not stay up for ten seconds — its config does not load; see the log above"
    sleep 1
  done
}

# Then a full minute with no level=error. The window slides: a fresh deploy
# floods "timestamp too old" for the first minute or so while it catches up on
# old container logs, and that is expected; what must happen is that it stops.
#
# Two signatures are not counted, and the list is meant to stay this short:
#
#   rootDiskErr   cAdvisor walking /var/lib/docker/overlay2 to size each
#                 container's writable layer, which root without
#                 DAC_READ_SEARCH cannot do. A cost of #188 that was never
#                 written down: the monitoring host logs it ~80 times in six
#                 hours and has since the capability drop. It is partial —
#                 container_fs_usage_bytes still exists for every container —
#                 and the one container_fs_* series a dashboard charts is the
#                 blkio write counter, which does not come from that walk. So
#                 it is noise, and noise every few minutes would make this
#                 gate flaky rather than strict.
#   udev          node_exporter's diskstats collector looking for
#                 /run/udev/data, which is not mounted into the container.
#                 Logged once at startup, and inside the first window.
#
# Anything else is a failure, and it is printed, so a new benign line becomes a
# deliberate addition here rather than a silent one.
KNOWN_NOISE='rootDiskErr|disabling udev device properties'
require_quiet() {  # $1 = command printing the last 60s of the agent's log
  local deadline=$((SECONDS + 240)) errors
  info "waiting for a 60s window with no level=error (up to 4 min; the first minute is expected to be noisy)"
  sleep 60
  while :; do
    errors="$(eval "$1" | grep 'level=error' | grep -Evc "$KNOWN_NOISE" || true)"
    if [[ "$errors" == 0 ]]; then pass "no errors in the last 60s"; return; fi
    if ((SECONDS >= deadline)); then
      eval "$1" | grep 'level=error' | grep -Ev "$KNOWN_NOISE" | tail -5 >&2
      die "${errors} level=error line(s) in the last 60s after four minutes — not calling this done"
    fi
    sleep 10
  done
}

HOSTNAME_LABEL="$(hostname)"

case "$RUNTIME" in
docker)
  command -v docker >/dev/null 2>&1 || die "no docker on this host; use --runtime native"
  docker info >/dev/null 2>&1 || die "cannot talk to the Docker daemon as $(id -un) — is the account in the docker group?"

  info "pulling ${IMAGE}"
  docker pull "$IMAGE" >/dev/null

  # Two group IDs, both derived rather than written down, for the reasons
  # compose.yaml gives beside group_add: the group that owns the syslog files
  # is a property of the host's distribution, and the image's own alloy group
  # (473 today) is a property of the pinned image.
  LOG_GID="$(stat -c %g /var/log/syslog 2>/dev/null || echo 4)"
  ALLOY_GID="$(docker run --network none --rm --entrypoint sh "$IMAGE" -c 'stat -c %g /var/lib/alloy')"
  [[ "$ALLOY_GID" =~ ^[0-9]+$ ]] || die "could not read the alloy group out of the image (got '${ALLOY_GID}')"
  # The third: the socket's group, which the proxy below joins as uid 65534,
  # read the way render-config.sh reads DOCKER_GID for the compose stacks.
  DOCKER_GID="$(stat -c %g /var/run/docker.sock 2>/dev/null || true)"
  [[ "$DOCKER_GID" =~ ^[0-9]+$ ]] || die "could not read the group of /var/run/docker.sock (got '${DOCKER_GID}')"

  # The config lives in a named volume, populated from the stage by the image
  # that is about to run it — no second image, nothing unpinned, no sudo. Stale
  # files are removed first so a host that stops being a Docker host does not
  # keep loading docker.alloy, and one moved to the lab's proxy does not keep
  # the estate's CA. The stage holds exactly FILES, so /src/* is that list.
  docker volume create alloy-config >/dev/null
  docker volume create alloy-data >/dev/null
  docker run --network none --rm -v alloy-config:/dst -v "${STAGE}:/src:ro" --entrypoint sh "$IMAGE" \
    -c 'rm -f /dst/*.alloy /dst/*.pem && cp /src/* /dst/ && chmod 0644 /dst/*'

  # node_exporter reads this on every scrape and logs level=error while it is
  # missing — which would hold the gate below shut forever. Same privilege
  # class as the volume step above: docker-group membership is root on the host
  # already, and this is one mkdir.
  docker run --network none --rm -v /var/lib:/hostvarlib --entrypoint sh "$IMAGE" \
    -c 'mkdir -p /hostvarlib/node_exporter/textfile_collector && chmod 0755 /hostvarlib/node_exporter /hostvarlib/node_exporter/textfile_collector'

  # The socket proxy, before Alloy, and the reason Alloy below has no socket.
  # `:ro` on the socket does not stop POST /containers/create, so an Alloy
  # holding it held root on this host. #193 moved the estate's Alloy behind
  # this proxy and #836 the lab's three; this one was a `docker run` rather
  # than a compose service, so the compose check could not see it, and it kept
  # the socket longest. The allowlist is compose.yaml's exactly, flag for flag:
  # read that file's comment before changing one, especially NETWORKS, whose
  # absence silently stops container logs. A private network carries the one
  # client to it, and nothing is published.
  info "recreating container alloy-socket-proxy (GET-only, #193)"
  docker pull "$PROXY_IMAGE" >/dev/null
  docker network inspect alloy >/dev/null 2>&1 || docker network create alloy >/dev/null
  docker rm -f alloy alloy-socket-proxy >/dev/null 2>&1 || true
  # compose.yaml's HAProxy config, which allows three /containers paths where
  # the image's template allows the whole prefix, archive and export included
  # (Tecnativa/docker-socket-proxy#182). A volume for the alloy-config reason:
  # no root-owned bind mount, and the running config is the shipped one.
  docker volume create alloy-socket-proxy-config >/dev/null
  docker run --network none --rm -v alloy-socket-proxy-config:/dst -v "${PROXY_STAGE}:/src:ro" --entrypoint sh "$IMAGE" \
    -c 'rm -f /dst/* && cp /src/haproxy.cfg /dst/ && chmod 0644 /dst/haproxy.cfg'
  # The user, group and filesystem are compose.yaml's docker-socket-proxy
  # (#1874): nobody plus the socket's group, a read-only root, and the two
  # tmpfs its HAProxy writes, a pidfile in /run and scratch in /tmp. Not
  # carried over: init and pids_limit 512, which compose's service defaults
  # give it. This script missed that change until trinity was found still running the old
  # shape as root on 2026-11-30.
  docker run -d --name alloy-socket-proxy \
    --network alloy \
    --restart unless-stopped \
    --user 65534:65534 \
    --group-add "$DOCKER_GID" \
    --read-only \
    --tmpfs /run:size=1m,uid=65534,gid=65534 \
    --tmpfs /tmp:size=8m,uid=65534,gid=65534 \
    --cap-drop ALL \
    --security-opt no-new-privileges:true \
    --memory 64m --memory-swap 64m \
    --log-driver json-file --log-opt max-size=10m --log-opt max-file=3 \
    -e CONTAINERS=1 -e IMAGES=1 -e INFO=1 -e VERSION=1 -e EVENTS=1 -e NETWORKS=1 \
    -e POST=0 -e BUILD=0 -e COMMIT=0 -e CONFIGS=0 -e DISTRIBUTION=0 -e EXEC=0 \
    -e NODES=0 -e PLUGINS=0 -e SECRETS=0 -e SERVICES=0 -e SESSION=0 -e SWARM=0 \
    -e SYSTEM=0 -e TASKS=0 -e VOLUMES=0 \
    -v /var/run/docker.sock:/var/run/docker.sock:ro \
    -v alloy-socket-proxy-config:/usr/local/etc/socket-proxy:ro \
    "$PROXY_IMAGE" haproxy -f /usr/local/etc/socket-proxy/haproxy.cfg >/dev/null
  require_stable "[[ \$(docker inspect -f '{{.State.Running}}' alloy-socket-proxy 2>/dev/null) == true ]]"
  pass "alloy-socket-proxy running: $(docker inspect -f 'user={{.Config.User}} groups={{.HostConfig.GroupAdd}} read_only={{.HostConfig.ReadonlyRootfs}}' alloy-socket-proxy)"

  info "recreating container alloy (log gid ${LOG_GID}, alloy gid ${ALLOY_GID}, host label ${HOSTNAME_LABEL})"

  # compose.yaml's `alloy` service, flag for flag but one: its mem_limit and
  # memswap_limit (768m) are not set here, so a remote Alloy runs unbounded.
  # Read that file's comments before changing anything here; each line below
  # has a measured reason there.
  # No --hostname: ALLOY_HOSTNAME does the labelling, and a container hostname
  # registers a DNS name (config.alloy header). No /var/lib/docker/containers:
  # nothing reads it (#188). No syslog port is published: syslog.alloy is not
  # shipped, so there is nothing listening. /rootfs/run is masked, for the
  # reason compose.yaml's alloy gives: /:/rootfs:ro otherwise carries
  # /rootfs/run/docker.sock, a read-only mount does not stop connect(), and
  # Alloy runs as the socket's owner, which would put the API one connect()
  # away around the proxy above. The root is read-only with compose's two
  # tmpfs (#1873): /root/.cache, which Alloy writes at start, and /tmp.
  docker run -d --name alloy \
    --network alloy \
    --restart unless-stopped \
    --init \
    --pids-limit 1024 \
    --read-only \
    --tmpfs /tmp:size=32m \
    --tmpfs /root/.cache:size=16m \
    --cap-drop ALL \
    --security-opt no-new-privileges:true \
    --cgroupns host \
    --group-add "$LOG_GID" \
    --group-add "$ALLOY_GID" \
    --log-driver json-file --log-opt max-size=10m --log-opt max-file=3 \
    -e ALLOY_HOSTNAME="$HOSTNAME_LABEL" \
    -e LOKI_URL \
    -e PROMETHEUS_REMOTE_WRITE_URL \
    -e INGEST_TOKEN \
    -e INGEST_CA_FILE \
    -e DOCKER_API=tcp://alloy-socket-proxy:2375 \
    -v alloy-config:/etc/alloy:ro \
    -v alloy-data:/var/lib/alloy/data \
    -v /var/log:/var/log:ro \
    -v /:/rootfs:ro \
    --tmpfs /rootfs/run:size=64k,mode=0755 \
    -p 127.0.0.1:12345:12345 \
    "$IMAGE" run \
      --server.http.listen-addr=0.0.0.0:12345 \
      --disable-reporting \
      --storage.path=/var/lib/alloy/data \
      /etc/alloy >/dev/null

  require_stable "[[ \$(docker inspect -f '{{.State.Running}}' alloy 2>/dev/null) == true ]]"
  pass "alloy running: $(docker inspect -f '{{.Config.Image}} privileged={{.HostConfig.Privileged}} cgroupns={{.HostConfig.CgroupnsMode}} caps={{.HostConfig.CapDrop}} read_only={{.HostConfig.ReadonlyRootfs}}' alloy)"
  # 2>&1 is the whole point: Alloy logs to stderr, and without it this count
  # is always zero — see the header.
  require_quiet "docker logs --since 60s alloy 2>&1"
  ;;

native)
  SUDO=""
  if [[ "$(id -u)" != 0 ]]; then
    sudo -n true 2>/dev/null || die "not root and no passwordless sudo for $(id -un)"
    SUDO="sudo -n"
  fi
  command -v systemctl >/dev/null 2>&1 || die "no systemd on this host; the native runtime needs the packaged unit"
  command -v dpkg >/dev/null 2>&1 || die "not a Debian-family host; the native runtime installs a .deb"

  installed="$(dpkg-query -W -f='${Version}' alloy 2>/dev/null || true)"
  if [[ "$installed" == "${VERSION}-1" ]]; then
    pass "alloy ${VERSION} already installed"
  else
    arch="$(dpkg --print-architecture)"
    deb="alloy-${VERSION}-1.${arch}.deb"
    want="$(printf '%s\n' "${DEB_SUMS}" | awk -v f="${deb}" '$2 == f { print $1 }')"
    [[ "$want" =~ ^[0-9a-f]{64}$ ]] \
      || die "no committed sha256 for ${deb} (stacks/observability/alloy/alloy-deb.sha256 has: ${DEB_SUMS//$'\n'/, }); nothing was changed"
    url="https://github.com/grafana/alloy/releases/download/v${VERSION}/${deb}"
    info "installing alloy ${VERSION} (${installed:-not installed}) from ${url}"
    curl -fsSL --retry 3 -o "${STAGE}/alloy.deb" "$url" \
      || die "download failed — check the release page for the asset name; nothing was changed"
    got="$(sha256sum "${STAGE}/alloy.deb" | awk '{ print $1 }')"
    if [[ "$got" != "$want" ]]; then
      rm -f "${STAGE}/alloy.deb"
      die "${deb} has sha256 ${got}, not the committed ${want}; refusing to install it, nothing was changed"
    fi
    pass "${deb} matches its committed sha256"
    # --force-confold: /etc/default/alloy is the package's conffile, and this
    # script rewrites it below, so on an upgrade dpkg finds it modified and asks
    # whether to keep it. There is no terminal on this side of ssh, so the
    # question ends the install with "dpkg returned an error code (1)" and a
    # half-configured package. Saruman's 1.19.2 -> 1.20.0 upgrade failed with
    # exactly that line on 2026-09-30, with dpkg's reason thrown away. Keep
    # ours; it is rewritten a few lines down anyway. apt's output is now kept,
    # and shown on failure, so the next reason is not a guess.
    if ! DEBIAN_FRONTEND=noninteractive $SUDO apt-get install -y -q \
         -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold \
         "${STAGE}/alloy.deb" >"${STAGE}/apt.log" 2>&1; then
      tail -20 "${STAGE}/apt.log" >&2
      die "installing alloy ${VERSION} failed — dpkg's last lines are above"
    fi
    pass "installed $(dpkg-query -W -f='alloy ${Version}' alloy)"
  fi

  # Only the files this host was sent. A stale docker.alloy left behind would
  # be loaded — a directory is one config — and log errors every interval.
  $SUDO install -d -m 0755 /etc/alloy /var/lib/node_exporter/textfile_collector
  # The CA likewise: removed, then installed again below from this checkout.
  $SUDO find /etc/alloy -maxdepth 1 \( -name '*.alloy' -o -name '*.pem' \) -delete
  $SUDO install -m 0644 -o root -g root "${STAGE}"/*.alloy /etc/alloy/
  $SUDO install -m 0644 -o root -g root "${STAGE}/ingest-ca.pem" "${INGEST_CA_FILE}"

  # The unit reads this as its EnvironmentFile, so every line reaches the
  # process — CONFIG_FILE and CUSTOM_ARGS are the package's own, the rest are
  # what config.alloy reads from the environment. CONFIG_FILE is the DIRECTORY.
  # The debug UI stays on loopback, as it does everywhere else (ADR-0012).
  # ALLOY_ROOTFS=/ because there is no bind mount; the process reads the host.
  #
  # It holds this host's ingest token now, so it is 0600 root before a byte is
  # written. A file tee truncates keeps the mode it had, and the package's
  # own copy of this file is 0644. systemd reads an EnvironmentFile as root.
  $SUDO install -m 0600 -o root -g root /dev/null /etc/default/alloy
  $SUDO tee /etc/default/alloy >/dev/null <<DEFAULTS
## Written by scripts/deploy-agent.sh from the HomeLab repository. Edits here
## are overwritten on the next deploy; change the repository instead.
CONFIG_FILE="/etc/alloy"
CUSTOM_ARGS="--server.http.listen-addr=127.0.0.1:12345 --disable-reporting"
RESTART_ON_UPGRADE=true
ALLOY_HOSTNAME="${HOSTNAME_LABEL}"
LOKI_URL="${LOKI_URL}"
PROMETHEUS_REMOTE_WRITE_URL="${PROMETHEUS_REMOTE_WRITE_URL}"
INGEST_TOKEN="${INGEST_TOKEN}"
INGEST_CA_FILE="${INGEST_CA_FILE}"
ALLOY_ROOTFS="/"
DEFAULTS

  # The journal is root:systemd-journal 0640 and /var/log/*.log is root:adm;
  # the package's user is in neither. Same idea as group_add in compose.yaml,
  # and applied before the restart because groups are read at process start.
  $SUDO usermod -aG systemd-journal,adm alloy

  for f in /etc/alloy/*.alloy; do
    $SUDO alloy fmt --test "$f" >/dev/null || die "${f} does not parse — not restarting the agent on it"
  done

  info "restarting alloy.service (host label ${HOSTNAME_LABEL})"
  $SUDO systemctl enable alloy >/dev/null 2>&1
  $SUDO systemctl restart alloy

  require_stable "systemctl is-active --quiet alloy"
  pass "alloy.service active as $(systemctl show -p User --value alloy 2>/dev/null || echo '?')"
  require_quiet "journalctl -u alloy --since '60 seconds ago' --no-pager -o cat"

  info "listening sockets (expect 12345 on loopback only, and no 1514 or 6514):"
  ss -ltnup 2>/dev/null | grep -E ':(12345|1514|6514)\b' >&2 || true
  ;;
esac
REMOTE
} | "${SSH[@]}" "IMAGE='${IMAGE}' PROXY_IMAGE='${PROXY_IMAGE}' VERSION='${VERSION}' DEB_SUMS='${DEB_SUMS}' STAGE='${STAGE}' PROXY_STAGE='${PROXY_STAGE}' RUNTIME='${RUNTIME}' LOKI_URL='${LOKI_URL}' PROMETHEUS_REMOTE_WRITE_URL='${PROMETHEUS_REMOTE_WRITE_URL}' INGEST_CA_FILE='${INGEST_CA_FILE}' bash -s"

# ---------------------------------------------------------------------------
# Did it arrive? Asked of the monitoring host, not the agent.
# ---------------------------------------------------------------------------
# "The host is listed" is not the question. Prometheus keeps a series for five
# minutes after its last sample and Loki lists a host label for as long as it
# holds a line from it, so an agent whose every push is being refused (a
# wrong token, a missing Caddyfile line) passes that check. Alloy retries and
# buffers quietly (#182), so the agent side looks healthy too. The question
# is whether data written by the agent that just started has arrived:
#
#   - a sample from every expected job, timestamped after the new agent
#     passed its checks above (the old one was gone by then);
#   - a Loki line for this host that the deploy itself wrote: a marker sent
#     with logger(1) on the target once the agent is up, looked for by its
#     exact text. Asking for "any line newer than the deploy" failed on a
#     quiet host: golem, an idle backup server, logged nothing in the three
#     minutes, so a working agent read as a broken one (2026-10-04). The
#     marker travels the host's own logging (journald, and rsyslog where it
#     runs), so it arrives exactly when the host's logs are being shipped;
#   - no rise in the agent's own loki_write_dropped_entries_total, which is
#     where a refused log push is counted. A refused metric push cannot be
#     counted this way, because the counter would travel on the refused path.
#     The first check is what catches that.
#
# ARRIVED_AFTER is this machine's clock; a sample's timestamp is the agent
# host's. A skew of more than the three-minute wait makes the Prometheus half
# fail, which is a fault worth hearing about anyway. The marker is found by
# its text, not its time, so the Loki half searches from ten minutes before
# the deploy to ten minutes after the wait ends. Loki stamps a line with the
# target's clock, so a target running fast puts the marker in the future: an
# end left to default (Loki's now) missed it, which a review of #908 caught.
# Skew of up to ten minutes either way is tolerated; more than that fails.
ARRIVED_AFTER="$(date +%s)"
promql="up{instance=\"${HOST}\"}"
logql="{host=\"${HOST}\"}"
MARKER="homelab-deploy-check ${HOST} ${ARRIVED_AFTER}-$$-${RANDOM}"
marker_logql="{host=\"${HOST}\"} |= \"${MARKER}\""
expected=2
[[ "$RUNTIME" == docker ]] && expected=3   # + integrations/cadvisor

# curl with the reader token, read from stdin as a config line so it is never
# on a command line.
mon_curl() {
  printf 'header = "Authorization: Bearer %s"\n' "${INGEST_TOKEN_READER}" \
    | curl -K - -fsS --max-time 10 "${CURL_CA[@]}" "$@"
}

arrival_failed=0
if ((VERIFY)); then
  if [[ -z "${INGEST_TOKEN_READER:-}" ]]; then
    warn "no reader token (INGEST_TOKEN_READER) — skipping the arrival check; run it by hand with the queries below"
  elif ! curl -fsS --max-time 5 "${CURL_CA[@]}" "${MON_URL}:${PROM_PORT}/-/ready" >/dev/null 2>&1; then
    warn "${MON_URL}:${PROM_PORT} is not reachable from here, or its certificate does not verify against ${CURL_CA[1]}; skipping the arrival check"
  elif ! mon_curl "${MON_URL}:${PROM_PORT}/api/v1/query" --data-urlencode "query=vector(1)" >/dev/null 2>&1; then
    warn "${MON}:${PROM_PORT} refused the reader token — is INGEST_TOKEN_READER the one in ${TOKEN_FILE}? Skipping the arrival check"
  else
    # The marker. logger(1) is util-linux, present on every target this ships
    # to, and needs no root. If it is missing anyway, fall back to asking for
    # any line newer than the deploy, and say that a quiet host can fail that.
    # A --metrics-only host ships no logs (#1651), so there is nothing to look
    # for in Loki: in_loki starts satisfied and no marker is sent.
    loki_query="${marker_logql}"; loki_since=$((ARRIVED_AFTER - 600)); loki_what="the deploy's marker line"
    loki_until=$((ARRIVED_AFTER + 180 + 600))   # the 3-minute wait, plus the skew allowance
    marker_sent=0
    in_loki=0
    if ((METRICS_ONLY)); then
      in_loki=1
      info "waiting for metrics newer than the deploy from ${HOST} in Prometheus at ${MON} (up to 3 min); metrics only, no logs"
    else
      marker_sent=1
      if ! "${SSH[@]}" "logger -t homelab-deploy-check '${MARKER}'" 2>/dev/null; then
        warn "could not run logger on ${HOST}; looking for any line newer than the deploy instead, which an idle host can fail"
        loki_query="${logql}"; loki_since="${ARRIVED_AFTER}"; loki_what="a line newer than the deploy"
        marker_sent=0
      fi
      info "waiting for data newer than the deploy from ${HOST} in Prometheus, and ${loki_what} in Loki, at ${MON} (up to 3 min)"
    fi
    fresh_promql="count by (job) (timestamp(${promql}) > ${ARRIVED_AFTER})"
    deadline=$((SECONDS + 180)); jobs=0
    while ((SECONDS < deadline)); do
      # `|| true`, and it matters: until the first fresh sample lands, grep
      # matches nothing and exits 1, pipefail makes that the pipeline's
      # status, and set -e ended the whole script here with no word said
      # (oracle, 2026-09-30). No match is an answer (0 jobs), not an error.
      jobs="$(mon_curl "${MON_URL}:${PROM_PORT}/api/v1/query" --data-urlencode "query=${fresh_promql}" 2>/dev/null \
              | grep -o '"job":"[^"]*"' | sort -u | wc -l | tr -d ' ' || true)"
      jobs="${jobs:-0}"
      # Not `mon_curl | grep -q`: grep -q exits at the first match, curl takes a
      # write error, and pipefail turns a found pattern into a failure. curl's own
      # status still counts: a timed-out transfer can stop after the match.
      if ((!METRICS_ONLY)) && loki_body="$(mon_curl -G "${MON_URL}:${LOKI_PORT}/loki/api/v1/query_range" \
           --data-urlencode "query=${loki_query}" --data-urlencode "start=${loki_since}000000000" \
           --data-urlencode "end=${loki_until}000000000" \
           --data-urlencode "limit=1" --data-urlencode "direction=forward" 2>/dev/null)" \
         && grep -q '"values":\[\[' <<<"${loki_body}"; then
        in_loki=1
      fi
      ((jobs >= expected && in_loki)) && break
      sleep 10
    done
    if ((jobs >= expected)); then
      pass "Prometheus has samples newer than the deploy from ${jobs} job(s) for instance=\"${HOST}\""
    else
      warn "Prometheus has samples newer than the deploy from ${jobs} job(s) for instance=\"${HOST}\" (expected ${expected}). A refused token looks exactly like this: check the agent's log for 401, then ${TOKEN_KEY} in ${TOKEN_FILE} and its line in ${PROXY_FILE}. On another VLAN, check the pass to ${MON}:${PROM_PORT}."
      arrival_failed=1
    fi
    if ((METRICS_ONLY)); then
      pass "metrics only — no logs expected from ${HOST} (#1651)"
    else
      if ((in_loki)); then
        pass "Loki has ${loki_what} for host=\"${HOST}\""
      else
        if ((marker_sent)); then
          warn "Loki has not received ${loki_what} for host=\"${HOST}\". Same suspects as above, on ${MON}:${LOKI_PORT}. The marker was logged on ${HOST} as: ${MARKER}"
        else
          warn "Loki has not received ${loki_what} for host=\"${HOST}\". Same suspects as above, on ${MON}:${LOKI_PORT}."
        fi
        arrival_failed=1
      fi
      dropped="$(mon_curl "${MON_URL}:${PROM_PORT}/api/v1/query" \
                   --data-urlencode "query=sum(increase(loki_write_dropped_entries_total{job=\"${HOST}-alloy\"}[5m]))" 2>/dev/null \
                 | grep -o '"value":\[[^]]*\]' | grep -o '"[0-9.e+-]*"\]' | tr -d '"]' || true)"
      if [[ -n "${dropped}" ]] && awk -v d="${dropped}" 'BEGIN { exit !(d > 0) }'; then
        warn "the agent has dropped ~${dropped} log entries in the last 5 min — see LogEntriesDropped; a 401 from the proxy is counted here"
        arrival_failed=1
      fi
    fi
  fi
fi

printf '\n\033[0;32mdeployed\033[0m — alloy %s on %s (%s)\n' "$VERSION" "$HOST" "$RUNTIME" >&2
printf 'Check by hand:\n  PromQL  %s\n  LogQL   %s\n' "$promql" "$logql" >&2
((arrival_failed == 0)) || die "the agent is running but its data is not arriving — see the warnings above"
