#!/usr/bin/env bash
# scripts/cloud-setup.sh
# Provision a Claude Code cloud VM for this repo (runs as root, before Claude
# starts, from the environment's setup script). Idempotent; ~3-4 min cold.
#   --dry-run    print what would happen, change nothing
#   --self-test  check the parsers on fixtures and on this checkout, then exit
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

# lint_images: every image in the observability stack's `lint` profile
lint_images() {
  python3 - "$ROOT/stacks/observability/compose.yaml" <<'PY'
import sys, yaml
svcs = (yaml.safe_load(open(sys.argv[1])) or {}).get("services") or {}
for s in svcs.values():
    if "lint" in (s.get("profiles") or []) and s.get("image"):
        print(s["image"])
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
  ensure_pyyaml
  local imgs; imgs=$(lint_images)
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
  mkdir -p /etc/docker
  [ -f /etc/docker/daemon.json ] || \
    printf '{"registry-mirrors":["https://mirror.gcr.io"]}\n' >/etc/docker/daemon.json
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
    "") ;;
    *) log "usage: $0 [--dry-run|--self-test]"; exit 2 ;;
  esac
  cd "$ROOT"
  local YL RF AL AC
  YL=$(need_pin yamllint scripts/requirements-lint.txt)
  RF=$(need_pin ruff scripts/requirements-lint.txt)
  AL=$(need_pin ansible-lint ansible/requirements-lint.txt)
  AC=$(need_pin ansible-core ansible/requirements.txt)
  run mkdir -p "$STATE"

  # apt (signed) in the background: pipx, the diagram renderer and its fonts
  ( if ! { run apt-get update -qq && run env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
      pipx librsvg2-bin fonts-inter fonts-jetbrains-mono; }; then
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
  [ "$DRY" = 1 ] || date -u +%FT%TZ >"$STATE/provisioned-at"
  log "done"
}
main "$@"
