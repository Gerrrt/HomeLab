#!/usr/bin/env bash
# scripts/cloud-setup.sh
# Provision a Claude Code cloud VM for this repo (runs as root, before Claude
# starts, from the environment's setup script). Idempotent; ~3-4 min cold.
#   --dry-run    print what would happen, change nothing
#   --self-test  check the parsers on fixtures and on this checkout, then exit
#   --docker-mirror  only add the registry mirror to /etc/docker/daemon.json
#                (the SessionStart hook calls this before it starts dockerd)
#   --list-lint-images  print the lint-profile images of the checked-out
#                stacks/observability/compose.yaml, one per line (the hook
#                counts the pulled images against this)
# Fails (non-zero) only on a repo bug, such as a pin it cannot parse. Network
# trouble is logged as DEGRADED, because a non-zero exit stops the session.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
STATE=/var/lib/homelab-cloud
DRY=0
log() { printf 'cloud-setup: %s\n' "$*" >&2; }
run() { if [ "$DRY" = 1 ]; then log "would run: $*"; else "$@"; fi; }

# pin_of <package> <requirements file>: the version after "==", case-insensitive
pin_of() { sed -nE "s/^$1==([^ ;\\\\]+).*/\\1/Ip" "$2" | head -n1; }

# lint_images [compose.yaml]: every image in the observability stack's `lint`
# profile. Fails if the file does not parse or names no lint image.
lint_images() {
  python3 - "${1:-$ROOT/stacks/observability/compose.yaml}" <<'PY'
import sys, yaml
svcs = (yaml.safe_load(open(sys.argv[1])) or {}).get("services") or {}
imgs = [s["image"] for s in svcs.values()
        if "lint" in (s.get("profiles") or []) and s.get("image")]
if not imgs:
    sys.exit(f"no lint-profile image in {sys.argv[1]}")
print("\n".join(imgs))
PY
}

# write_setup_sha <state dir>: record the sha256 of this script, so the
# SessionStart hook can tell when the snapshot was built from an older copy
write_setup_sha() {
  local sum; sum=$(sha256sum "$ROOT/scripts/cloud-setup.sh") || return 1
  printf '%s\n' "${sum%% *}" >"$1/setup-sha256"
}

# merge_mirror <daemon.json>: add the registry mirror, keeping every other key.
# Creates the file if missing; leaves a file that is not valid JSON alone.
MIRROR=https://mirror.gcr.io
merge_mirror() {
  python3 - "$1" "$MIRROR" <<'PY'
import json, os, sys
path, mirror = sys.argv[1], sys.argv[2]
try:
    with open(path) as f:
        cfg = json.load(f)
except FileNotFoundError:
    cfg = {}
except ValueError:
    sys.exit(f"{path} is not valid JSON; left alone")
if not isinstance(cfg, dict) or not isinstance(cfg.get("registry-mirrors", []), list):
    sys.exit(f"{path} has an unexpected shape; left alone")
mirrors = cfg.setdefault("registry-mirrors", [])
if mirror not in mirrors:
    mirrors.append(mirror)
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "w") as f:
        json.dump(cfg, f, indent=2)
        f.write("\n")
PY
}

need_pin() {
  local v; v=$(pin_of "$1" "$2")
  [ -n "$v" ] || { log "no $1== pin in $2"; exit 1; }
  printf '%s' "$v"
}

ensure_pyyaml() {
  python3 -c 'import yaml' 2>/dev/null && return 0
  run python3 -m pip install --quiet --require-hashes -r "$ROOT/scripts/requirements.txt" \
    || run env PIP_BREAK_SYSTEM_PACKAGES=1 python3 -m pip install --quiet \
         --require-hashes -r "$ROOT/scripts/requirements.txt"
}

self_test() {
  local t; t=$(mktemp -d); trap 'rm -rf "$t"' RETURN
  printf 'PyYAML==6.0.2 \\\n    --hash=sha256:abc\nRuff==0.16.10\nyamllint==1.38.0 ; python_version>"3"\n' >"$t/r.txt"
  [ "$(pin_of pyyaml "$t/r.txt")" = 6.0.2 ] || { log "FAIL pin_of hash-continued"; return 1; }
  [ "$(pin_of ruff "$t/r.txt")" = 0.16.10 ] || { log "FAIL pin_of case"; return 1; }
  [ "$(pin_of yamllint "$t/r.txt")" = 1.38.0 ] || { log "FAIL pin_of marker"; return 1; }
  [ -z "$(pin_of absent "$t/r.txt")" ] || { log "FAIL pin_of absent"; return 1; }
  merge_mirror "$t/d/daemon.json"
  [ "$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["registry-mirrors"])' "$t/d/daemon.json")" \
    = "['$MIRROR']" ] || { log "FAIL merge_mirror new file"; return 1; }
  printf '{"debug":true,"registry-mirrors":["https://other.example"]}\n' >"$t/d/daemon.json"
  merge_mirror "$t/d/daemon.json"; merge_mirror "$t/d/daemon.json"
  python3 -c 'import json,sys;c=json.load(open(sys.argv[1]));assert c["debug"] is True
assert c["registry-mirrors"]==["https://other.example",sys.argv[2]],c' "$t/d/daemon.json" "$MIRROR" \
    || { log "FAIL merge_mirror existing file"; return 1; }
  printf 'not json' >"$t/d/daemon.json"
  ! merge_mirror "$t/d/daemon.json" 2>/dev/null && [ "$(cat "$t/d/daemon.json")" = "not json" ] \
    || { log "FAIL merge_mirror invalid file"; return 1; }
  # write_setup_sha: the recorded sum is this script's; an unwritable dir fails
  mkdir -p "$t/s"
  if ! { write_setup_sha "$t/s" \
         && [ "$(cat "$t/s/setup-sha256")" = "$(sha256sum "$ROOT/scripts/cloud-setup.sh" | cut -d' ' -f1)" ] \
         && grep -qxE '[0-9a-f]{64}' "$t/s/setup-sha256"; }; then
    log "FAIL write_setup_sha"; return 1
  fi
  : >"$t/notadir"
  ! write_setup_sha "$t/notadir" 2>/dev/null || { log "FAIL write_setup_sha unwritable"; return 1; }
  ensure_pyyaml
  # --list-lint-images: only lint-profile images; no lint image or bad YAML fails
  printf 'services:\n  a: {image: "x@sha256:1", profiles: [lint]}\n  b: {image: y, profiles: [core]}\n  c: {image: "z@sha256:2", profiles: [core, lint]}\n  d: {profiles: [lint]}\n' >"$t/c.yaml"
  [ "$(main --list-lint-images "$t/c.yaml" | tr '\n' ' ')" = "x@sha256:1 z@sha256:2 " ] \
    || { log "FAIL --list-lint-images fixture"; return 1; }
  printf 'services:\n  b: {image: y, profiles: [core]}\n' >"$t/none.yaml"
  ! (main --list-lint-images "$t/none.yaml") >/dev/null 2>&1 || { log "FAIL --list-lint-images no lint image"; return 1; }
  printf 'services: [unclosed\n' >"$t/bad.yaml"
  ! (main --list-lint-images "$t/bad.yaml") >/dev/null 2>&1 || { log "FAIL --list-lint-images bad YAML"; return 1; }
  local imgs; imgs=$(main --list-lint-images)
  [ "$(printf '%s\n' "$imgs" | grep -c .)" -ge 7 ] || { log "FAIL <7 lint images"; return 1; }
  printf '%s\n' "$imgs" | grep -qv '@sha256:' && { log "FAIL undigested lint image"; return 1; }
  for p in "yamllint scripts/requirements-lint.txt" "ruff scripts/requirements-lint.txt" \
           "ansible-lint ansible/requirements-lint.txt" "ansible-core ansible/requirements.txt"; do
    read -r pkg file <<<"$p"; need_pin "$pkg" "$ROOT/$file" >/dev/null
  done
  log "self-test OK"
}

start_dockerd() {
  docker info >/dev/null 2>&1 && return 0
  merge_mirror /etc/docker/daemon.json || log "DEGRADED: registry mirror not set"
  env HTTPS_PROXY="${HTTPS_PROXY:-}" HTTP_PROXY="${HTTP_PROXY:-${HTTPS_PROXY:-}}" \
      NO_PROXY="${NO_PROXY:-}" setsid nohup dockerd >/var/log/homelab-dockerd.log 2>&1 </dev/null &
  for _ in $(seq 1 30); do docker info >/dev/null 2>&1 && return 0; sleep 1; done
  log "DEGRADED: dockerd did not start (see /var/log/homelab-dockerd.log)"; return 1
}

stop_dockerd() {
  pkill -TERM -x dockerd 2>/dev/null || return 0
  for _ in $(seq 1 30); do pgrep -x dockerd >/dev/null || return 0; sleep 1; done
}

main() {
  case "${1:-}" in
    --self-test) self_test; exit $? ;;
    --dry-run) DRY=1 ;;
    --docker-mirror) merge_mirror /etc/docker/daemon.json; exit $? ;;
    --list-lint-images) lint_images "${2:-}"; return $? ;;
    "") ;;
    *) log "usage: $0 [--dry-run|--self-test|--docker-mirror|--list-lint-images [compose.yaml]]"; exit 2 ;;
  esac
  cd "$ROOT"
  local YL RF AL AC
  YL=$(need_pin yamllint scripts/requirements-lint.txt)
  RF=$(need_pin ruff scripts/requirements-lint.txt)
  AL=$(need_pin ansible-lint ansible/requirements-lint.txt)
  AC=$(need_pin ansible-core ansible/requirements.txt)
  run mkdir -p "$STATE"

  # apt (signed) in the background: pipx, the diagram renderer and its fonts,
  # and the ssh client that backup-volumes.sh's self-test needs
  ( if ! { run apt-get update -qq && run env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
      pipx librsvg2-bin fonts-inter fonts-jetbrains-mono openssh-client; }; then
      log "DEGRADED: apt install failed"; fi ) &
  local apt_pid=$!

  ensure_pyyaml
  local imgs; imgs=$(lint_images)
  [ "$DRY" = 1 ] || printf '%s\n' "$imgs" >"$STATE/lint-images.txt"

  # Docker: start, pull the lint images in parallel, stop cleanly for the snapshot
  if [ "$DRY" = 1 ]; then printf '%s\n' "$imgs" | sed 's/^/would pull: /' >&2
  elif start_dockerd; then
    printf '%s\n' "$imgs" | xargs -P 4 -I{} sh -c 'docker pull -q "{}" >/dev/null || echo "DEGRADED: pull {}" >&2'
    stop_dockerd
  fi

  wait "$apt_pid" || true
  if command -v pipx >/dev/null; then
    run pipx run --spec "yamllint==$YL" yamllint --version || log "DEGRADED: yamllint"
    run pipx run --spec "ruff==$RF" ruff --version || log "DEGRADED: ruff"
    run pipx run --spec "ansible-lint==$AL" ansible-lint --version || log "DEGRADED: ansible-lint"
    run pipx run --spec "ansible-core==$AC" ansible-galaxy collection install \
        -r ansible/requirements.yml || log "DEGRADED: galaxy collections"
  else
    log "DEGRADED: no pipx"
  fi
  if [ "$DRY" = 0 ]; then
    date -u +%FT%TZ >"$STATE/provisioned-at"
    write_setup_sha "$STATE"
  fi
  log "done"
}
main "$@"
