#!/usr/bin/env bash
#
# Prove the Docker socket proxies allow what Alloy needs and nothing that
# copies files out of a container (Tecnativa/docker-socket-proxy#182).
#
# Every Alloy in the estate reaches the Docker API through
# tecnativa/docker-socket-proxy with CONTAINERS=1. In the image's own template
# that flag allows the whole /containers prefix, which includes four GETs that
# POST=0 does not stop: archive (any file, from any container), export (a whole
# filesystem as a tar), top and changes. The daemon serves them as root. On
# 2026-10-10 all four answered 200 through the estate's proxy on prometheus.
# stacks/observability/docker-socket-proxy/haproxy.cfg narrows CONTAINERS=1 to
# the three paths the clients send. Its header has the measurement.
#
# This boots the pinned proxy image on that file, with the estate's
# environment read from stacks/observability/compose.yaml and the real socket
# behind it, read-only. It makes every request from inside the proxy
# container to its own listener, so no second image and no network are needed,
# and then asserts on three things:
#
#   allowed  the paths docker.alloy's three components use answer 200. A
#            too-narrow rule fails here and not as an agent that stays healthy
#            while collecting nothing, which is how a missing NETWORKS showed
#            itself (#193).
#   refused  archive, export, top, changes, stats and attach, plus the `..`
#            and encoded-slash spellings of archive, get a 403 FROM THE PROXY.
#            The proxy's own log must show each one denied with no backend
#            (`<NOSRV>`). A 403 or a 404 from the daemon would mean the request
#            got through.
#   idle     a log follow on a quiet container stays open past the proxy's
#            idle timeouts (#1552). Ten minutes is too long to wait in CI, so
#            this boots a second proxy on a copy of the file with the defaults'
#            `timeout client` and `timeout server` cut to 5s, and holds the
#            follow for 20s. A third proxy, on the same copy without the two
#            #1552 lines, must close the same follow before then, so the test
#            is shown able to fail. `/events` is followed too and its lifetime
#            printed, for the record and not as a pass or fail. A client here
#            may use it: observability's compose.yaml sets EVENTS=1 as how
#            Alloy's discovery.docker notices a new container (not yet read
#            off the proxy's log on the host; audit 2026-12-21, F0653). The
#            EVENTS=1 this script appends repeats that value.
#
# And it checks drift: it rebuilds upstream's template from this file by
# undoing the marked differences, and requires the result to equal the
# template in the pinned image byte for byte. A Dependabot bump that changes
# upstream's rules therefore fails here, rather than being silently replaced by
# a copy of the old ones.
#
# The container the requests name is the proxy itself, so nothing else on the
# daemon is read. The probes discard every body. The daemon's answers for the
# allowed paths are metadata about the scratch proxy, and the refused ones
# never reach the daemon at all.
#
# Usage: scripts/check_socket_proxy.sh [--skips-file PATH] [--cfg PATH]
#   --cfg  test a different HAProxy config. Pass the image's own template,
#          rendered, to see this fail on the unfixed proxy.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CFG="${REPO_ROOT}/stacks/observability/docker-socket-proxy/haproxy.cfg"
COMPOSE="${REPO_ROOT}/stacks/observability/compose.yaml"
SKIPS_FILE=""
FAILED=0

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
info() { printf '\033[0;34m--\033[0m %s\n' "$*"; }
pass() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
fail() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; FAILED=1; }

while (($#)); do
  case "$1" in
    --skips-file) SKIPS_FILE="${2:?--skips-file needs a path}"; shift ;;
    --cfg) CFG="${2:?--cfg needs a path}"; shift ;;
    *) die "unknown argument: $1" ;;
  esac
  shift
done
[[ -f "${CFG}" ]] || die "no such file: ${CFG}"

# Same contract as check_syslog_senders.sh: no docker is a recorded skip,
# never a pass (#68).
if ! { command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; }; then
  msg="no docker daemon — socket proxy allowlist not exercised"
  printf '\033[0;33m  SKIP\033[0m %s\n' "${msg}"
  [[ -n "${SKIPS_FILE}" ]] && printf '%s\n' "${msg}" >> "${SKIPS_FILE}"
  exit 0
fi

IMAGE="$("${REPO_ROOT}/scripts/image-for.sh" docker-socket-proxy)"
TAG="sockproxycheck-$$"
IDLE_TAG="${TAG}-idle"
CONTROL_TAG="${TAG}-control"
QUIET_TAG="${TAG}-quiet"
WORK="$(mktemp -d)"
# shellcheck disable=SC2317,SC2329  # reached through the EXIT trap
cleanup() {
  docker rm -f "${TAG}" "${IDLE_TAG}" "${CONTROL_TAG}" "${QUIET_TAG}" >/dev/null 2>&1 || true
  rm -rf "${WORK}" 2>/dev/null || true
}
trap cleanup EXIT

pydeps="$(python3 "${REPO_ROOT}/scripts/_deps.py" --pythonpath)" \
  || die "PyYAML is required: sudo apt install python3-yaml"
[[ -n "${pydeps}" ]] && export PYTHONPATH="${pydeps}${PYTHONPATH:+:${PYTHONPATH}}"

# ---------------------------------------------------------------------------
info "drift: this config is upstream's template plus the two marked changes"
# ---------------------------------------------------------------------------
docker run --network none --rm --entrypoint cat "${IMAGE}" /usr/local/etc/haproxy/haproxy.cfg.template \
  > "${WORK}/upstream.template" || die "could not read the template out of ${IMAGE}"

python3 - "${CFG}" "${WORK}/rebuilt.template" <<'REBUILD' || fail "could not rebuild upstream's template from ${CFG##*/}"
import sys
src, dst = sys.argv[1:]
lines = open(src, encoding="utf-8").read().splitlines(keepends=True)
# 1. The header: everything before the first section.
try:
    lines = lines[lines.index("global\n"):]
except ValueError:
    sys.exit("no `global` section")
out, inside, blocks = [], False, 0
for line in lines:
    if line.strip().startswith("# BEGIN homelab"):
        inside, blocks = True, blocks + 1
        # 2. The first block stands where upstream's one prefix rule stood.
        #    The second, the log follow's backend (#1552), adds a line upstream
        #    does not have, so it rebuilds to nothing.
        if blocks == 1:
            out.append("    http-request allow if { path,url_dec -m reg -i ^(/v[\\d\\.]+)?/containers } { env(CONTAINERS) -m bool }\n")
        continue
    if line.strip() == "# END homelab":
        inside = False
        continue
    if inside:
        continue
    # 3. The resolved bind line, back to the placeholder the entrypoint fills.
    out.append("    bind ${BIND_CONFIG}\n" if line == "    bind [::]:2375 v4v6\n" else line)
if blocks != 2 or inside:
    sys.exit(f"expected exactly two closed `# BEGIN homelab` blocks, found {blocks}")
open(dst, "w", encoding="utf-8").writelines(out)
REBUILD
if [[ -f "${WORK}/rebuilt.template" ]] && cmp -s "${WORK}/upstream.template" "${WORK}/rebuilt.template"; then
  pass "upstream's template in ${IMAGE##*/} is unchanged under ours"
elif [[ -f "${WORK}/rebuilt.template" ]]; then
  fail "upstream's template differs from the one ${CFG##*/} was written against:"
  diff -u "${WORK}/rebuilt.template" "${WORK}/upstream.template" | sed 's/^/        /' || true
  printf '        Re-derive the file from the new template, keeping the homelab block, and re-measure.\n'
fi

# ---------------------------------------------------------------------------
info "boot the pinned proxy on ${CFG#"${REPO_ROOT}"/}"
# ---------------------------------------------------------------------------
# The estate's environment, flag for flag, from compose.yaml rather than a
# copy here.
python3 - "${COMPOSE}" > "${WORK}/env" <<'ENV'
import sys, yaml
svc = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))["services"]["docker-socket-proxy"]
for key, value in (svc.get("environment") or {}).items():
    print(f"{key}={value}")
ENV
mkdir -p "${WORK}/cfg"
cp "${CFG}" "${WORK}/cfg/haproxy.cfg"
chmod -R a+rX "${WORK}/cfg"

# And its hardening, the same way: the user, the group, read_only and the two
# tmpfs mounts compose.yaml gives it, so what is proved here is the proxy as it
# runs and not a root copy of it. DOCKER_GID is this daemon's socket group,
# which render-config.sh reads on a real host the same way.
#
# Named flags rather than one array: check_image_pins.py decides that a
# `docker run` holding the socket runs the proxy by reading its image operand,
# and an array expansion in front of the image reads as the image. So the shape
# is fixed here and asserted against compose.yaml: a proxy that gains or loses
# one of these stops this script, rather than being booted some other way.
sock_gid="$(stat -c '%g' /var/run/docker.sock)" || die "no Docker socket at /var/run/docker.sock"
hardening="$(DOCKER_GID="${sock_gid}" python3 - "${COMPOSE}" <<'FLAGS'
import os, re, sys, yaml
svc = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))["services"]["docker-socket-proxy"]
def expand(value):
    return re.sub(r"\$\{DOCKER_GID[^}]*\}", os.environ["DOCKER_GID"], str(value))
groups, tmpfs = svc.get("group_add") or [], svc.get("tmpfs") or []
if not (svc.get("user") and len(groups) == 1 and svc.get("read_only") is True and len(tmpfs) == 2):
    sys.exit("compose.yaml's docker-socket-proxy no longer has one user, one group_add, "
             "read_only and two tmpfs mounts; update scripts/check_socket_proxy.sh to match")
for value in (expand(svc["user"]), expand(groups[0]), *tmpfs):
    print(value)
FLAGS
)" || die "could not read docker-socket-proxy's hardening from ${COMPOSE#"${REPO_ROOT}"/}"
{ read -r P_USER; read -r P_GROUP; read -r P_TMPFS1; read -r P_TMPFS2; } <<<"${hardening}"
info "booting it as compose.yaml does: user ${P_USER}, group ${P_GROUP}, read-only, tmpfs ${P_TMPFS1} ${P_TMPFS2}"

# homelab.logs=off keeps production Alloy, if it runs on this daemon, from
# ingesting this container's request log.
docker run --network none -d --name "${TAG}" --label homelab.logs=off \
  --cap-drop ALL --security-opt no-new-privileges:true \
  --user="${P_USER}" --group-add="${P_GROUP}" --read-only \
  --tmpfs="${P_TMPFS1}" --tmpfs="${P_TMPFS2}" \
  --env-file "${WORK}/env" \
  -v /var/run/docker.sock:/var/run/docker.sock:ro \
  -v "${WORK}/cfg:/usr/local/etc/socket-proxy:ro" \
  "${IMAGE}" haproxy -f /usr/local/etc/socket-proxy/haproxy.cfg >/dev/null

up=0
for ((i = 0; i < 30; i++)); do
  if docker exec "${TAG}" wget -q -O /dev/null -T 2 http://127.0.0.1:2375/version 2>/dev/null; then
    up=1
    break
  fi
  sleep 1
done
if ((up == 0)); then
  docker logs --tail 20 "${TAG}" 2>&1 | sed 's/^/        /'
  die "the scratch proxy never answered /version"
fi
ID="$(docker inspect -f '{{.Id}}' "${TAG}")"
# The versioned spelling Alloy's clients send (/v1.NN/...), at whatever API
# version this daemon speaks. A version newer than the daemon's is a 400 from
# the daemon, not a proxy decision, and CI's runner is older than prometheus.
API="$(docker exec "${TAG}" wget -q -O - -T 5 http://127.0.0.1:2375/version 2>/dev/null \
  | grep -oE '"ApiVersion":"[0-9.]+"' | head -1 | grep -oE '[0-9]+\.[0-9]+')" \
  || die "could not read the daemon's API version through the scratch proxy"
V="/v${API}"

# One request from inside the container. Prints the status: busybox wget
# exits 0 on a 2xx and names the code in its error otherwise.
status() { # path
  local out
  if out="$(docker exec "${TAG}" wget -q -O /dev/null -T 5 "http://127.0.0.1:2375$1" 2>&1)"; then
    echo 200
  else
    grep -oE '[0-9]{3}' <<<"${out}" | head -1 || echo "none"
  fi
}

# ---------------------------------------------------------------------------
info "allowed: what docker.alloy's components send"
# ---------------------------------------------------------------------------
ALLOWED=(
  "/version"
  "${V}/version"
  "/_ping"
  "/info"
  "/networks"
  "/images/json"
  "/containers/json"
  "/containers/json?all=1"
  "${V}/containers/json"
  "/containers/${ID}/json"
  "${V}/containers/${ID}/json"
  "/containers/${TAG}/json"
  "/containers/${ID}/logs?stdout=1&stderr=1&tail=1"
  "${V}/containers/${ID}/logs?stdout=1&tail=1&timestamps=1"
)
for path in "${ALLOWED[@]}"; do
  got="$(status "${path}")"
  shown="${path//${ID}/<id>}"
  if [[ "${got}" == 200 ]]; then pass "GET ${shown} -> 200"; else fail "GET ${shown} -> ${got}, expected 200"; fi
done

# ---------------------------------------------------------------------------
info "refused: everything else under /containers, by the proxy"
# ---------------------------------------------------------------------------
REFUSED=(
  "/containers/${ID}/archive?path=/etc/hostname"
  "${V}/containers/${ID}/archive?path=/etc/hostname"
  "/containers/${ID}/export"
  "/containers/${ID}/top"
  "/containers/${ID}/changes"
  "/containers/${ID}/stats?stream=false"
  "/containers/${ID}/attach/ws"
  "/containers/${ID}/json/../archive?path=/etc/hostname"
  "/containers/${ID}/logs/../archive?path=/etc/hostname"
  "/containers/${ID}%2Farchive?path=/etc/hostname"
  "/containers/${ID}%252Farchive?path=/etc/hostname"
  "/containers/${ID}/json%2F..%2Farchive?path=/etc/hostname"
  "/containers"
  "/containers/"
)
for path in "${REFUSED[@]}"; do
  got="$(status "${path}")"
  shown="${path//${ID}/<id>}"
  if [[ "${got}" == 403 ]]; then pass "GET ${shown} -> 403"; else fail "GET ${shown} -> ${got}, expected 403"; fi
done

# The 403s above must be the proxy's: each request in its log, denied with no
# backend. A request the proxy passed on carries `dockerbackend/dockersocket`.
LOG="$(docker logs "${TAG}" 2>&1)"
passed_on="$(grep -F 'dockerbackend/dockersocket' <<<"${LOG}" \
  | grep -E '"GET [^ ]*/containers/[^ ]+/(archive|export|top|changes|stats|attach)' || true)"
denied="$(grep -cF '<NOSRV>' <<<"${LOG}" || true)"
if [[ -n "${passed_on}" ]]; then
  fail "the proxy passed a refused path on to the daemon:"
  sed "s/${ID}/<id>/g; s/^/        /" <<<"${passed_on}"
elif ((denied >= ${#REFUSED[@]})); then
  pass "every refusal is the proxy's own: ${denied} denied with no backend, none passed on"
else
  fail "the proxy's log shows ${denied} request(s) denied with no backend, fewer than the ${#REFUSED[@]} refused"
fi

# POST stays shut whatever the path.
if out="$(docker exec "${TAG}" wget -q -O /dev/null -T 5 --post-data '' "http://127.0.0.1:2375/containers/create" 2>&1)"; then
  fail "POST /containers/create was allowed"
elif grep -q 403 <<<"${out}"; then
  pass "POST /containers/create -> 403"
else
  fail "POST /containers/create -> $(grep -oE '[0-9]{3}' <<<"${out}" | head -1 || echo none), expected 403"
fi

# ---------------------------------------------------------------------------
info "idle: a log follow outlives the proxy's idle timeouts (#1552)"
# ---------------------------------------------------------------------------
# The two copies. Both cut the defaults' ten minutes to IDLE; the control also
# drops the set-timeout line and the second homelab block.
IDLE=5
HOLD=20
python3 - "${CFG}" "${WORK}" "${IDLE}" <<'COPIES' || die "could not derive the idle-test configs from ${CFG##*/}"
import pathlib, sys
src, work, idle = sys.argv[1], pathlib.Path(sys.argv[2]), sys.argv[3]
text = open(src, encoding="utf-8").read()
for name in ("client", "server"):
    old = f"    timeout {name} 10m\n"
    if text.count(old) != 1:
        sys.exit(f"`timeout {name} 10m` is not in defaults exactly once")
    text = text.replace(old, f"    timeout {name} {idle}s\n")
fixed = text
lines, out, block = text.splitlines(keepends=True), [], 0
inside = False
for line in lines:
    if line.strip().startswith("# BEGIN homelab"):
        block += 1
        inside = block == 2
    live = not line.lstrip().startswith("#")
    if (live and "set-timeout client" in line) or inside:
        if line.strip() == "# END homelab":
            inside = False
        continue
    out.append(line)
control = "".join(out)
rules = "".join(l for l in out if not l.lstrip().startswith("#"))
if rules.count("set-timeout") or rules.count("logs$") != 1:
    sys.exit("the control still lifts the timeout, or lost the /logs allow rule")
for name, body in (("idle", fixed), ("control", control)):
    d = work / name
    d.mkdir()
    (d / "haproxy.cfg").write_text(body, encoding="utf-8")
COPIES
chmod -R a+rX "${WORK}/idle" "${WORK}/control"
printf 'EVENTS=1\n' >> "${WORK}/env"

# A container that writes nothing: the follow has nothing to send.
docker run --network none -d --name "${QUIET_TAG}" --label homelab.logs=off \
  --cap-drop ALL --security-opt no-new-privileges:true \
  --entrypoint sleep "${IMAGE}" 600 >/dev/null
QUIET="$(docker inspect -f '{{.Id}}' "${QUIET_TAG}")"

boot() { # name dir
  docker run --network none -d --name "$1" --label homelab.logs=off \
    --cap-drop ALL --security-opt no-new-privileges:true \
    --user="${P_USER}" --group-add="${P_GROUP}" --read-only \
    --tmpfs="${P_TMPFS1}" --tmpfs="${P_TMPFS2}" \
    --env-file "${WORK}/env" \
    -v /var/run/docker.sock:/var/run/docker.sock:ro \
    -v "$2:/usr/local/etc/socket-proxy:ro" \
    "${IMAGE}" haproxy -f /usr/local/etc/socket-proxy/haproxy.cfg >/dev/null
  local i
  for ((i = 0; i < 30; i++)); do
    docker exec "$1" wget -q -O /dev/null -T 2 http://127.0.0.1:2375/version 2>/dev/null && return 0
    sleep 1
  done
  docker logs --tail 20 "$1" 2>&1 | sed 's/^/        /'
  die "the scratch proxy $1 never answered /version"
}

# Holds a follow open for up to HOLD seconds and prints how long it lasted.
# busybox `timeout` kills wget at HOLD, so HOLD means the stream was still up;
# anything less means the proxy (or the daemon) closed it.
held() { # container path
  local start end
  start="$(date +%s)"
  docker exec "$1" timeout "${HOLD}" wget -q -O /dev/null -T 60 "http://127.0.0.1:2375$2" >/dev/null 2>&1 || true
  end="$(date +%s)"
  echo $((end - start))
}

boot "${IDLE_TAG}" "${WORK}/idle"
boot "${CONTROL_TAG}" "${WORK}/control"
FOLLOW="/containers/${QUIET}/logs?follow=1&stdout=1&stderr=1"

lasted="$(held "${IDLE_TAG}" "${FOLLOW}")"
if ((lasted >= HOLD)); then
  pass "a follow on a quiet container is still open after ${lasted}s, ${IDLE}s idle timeouts"
else
  fail "a follow on a quiet container closed after ${lasted}s, with ${IDLE}s idle timeouts; expected ${HOLD}s"
fi
lasted="$(held "${CONTROL_TAG}" "${FOLLOW}")"
# At least IDLE - 1, so a refusal or a broken request, which ends at once,
# cannot pass for the timeout.
if ((lasted >= IDLE - 1 && lasted < HOLD)); then
  pass "without the #1552 lines the same follow closes after ${lasted}s, so the test can fail"
elif ((lasted < IDLE - 1)); then
  fail "without the #1552 lines the follow ended after ${lasted}s, before the ${IDLE}s timeout: it never streamed"
else
  fail "without the #1552 lines the follow still lasted ${lasted}s: the test above proves nothing"
fi
lasted="$(held "${IDLE_TAG}" "/events")"
info "for the record: /events, upstream's timeout server 0 and nothing else, lasted ${lasted}s of ${HOLD}s"

if ((FAILED)); then
  printf '\033[0;31mFAIL\033[0m the socket proxy config does not hold\n'
  exit 1
fi
printf '\033[0;32mOK\033[0m %d allowed, %d refused by the proxy, a quiet log follow held, and upstream'"'"'s template unchanged\n' \
  "${#ALLOWED[@]}" "$((${#REFUSED[@]} + 1))"
