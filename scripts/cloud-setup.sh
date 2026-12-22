#!/usr/bin/env bash
# scripts/cloud-setup.sh
# Provision a Claude Code cloud VM for this repo (runs as root, before Claude
# starts, from the environment's setup script). Idempotent; ~3-4 min cold.
#   --dry-run    print what would happen, change nothing
#   --self-test  check the parsers on fixtures and on this checkout, then exit
#   --docker-mirror  only add the registry mirror to /etc/docker/daemon.json
#                (the SessionStart hook calls this before it starts dockerd)
#   --list-lint-images  print the lint-profile images of the checked-out
#                stacks/observability/compose.yaml, one per line
#   --setup-sum [ref]  print the checksum of this script and the pin files it
#                reads, from the working tree or from a git ref (origin/main)
#   --banner     print the SessionStart banner (the hook calls this). In a
#                cloud session it also starts pulling missing lint images in
#                the background. Never exits non-zero.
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

# The files a snapshot is built from: this script and every pin file it reads.
# A change to any of them on main makes the snapshot stale.
SUM_FILES=(scripts/cloud-setup.sh scripts/requirements.txt scripts/requirements-lint.txt
           ansible/requirements.txt ansible/requirements-lint.txt ansible/requirements.yml)

# setup_sum [ref]: sha256 of a "path<TAB>sha256" manifest of SUM_FILES, read
# from the working tree, or from <ref> when given. Fails if any file is missing.
setup_sum() {
  local ref=${1:-} f s manifest=''
  for f in "${SUM_FILES[@]}"; do
    if [ -n "$ref" ]; then
      s=$(set -o pipefail; git -C "$ROOT" show "$ref:$f" 2>/dev/null | sha256sum) || return 1
    else
      s=$(sha256sum <"$ROOT/$f") || return 1
    fi
    manifest+="$f"$'\t'"${s%% *}"$'\n'
  done
  s=$(printf '%s' "$manifest" | sha256sum)
  printf '%s\n' "${s%% *}"
}

# write_setup_sha <state dir>: record setup_sum, so the SessionStart banner can
# tell when the snapshot was built from older copies of SUM_FILES
write_setup_sha() {
  local sum; sum=$(setup_sum) || return 1
  printf '%s\n' "$sum" >"$1/setup-sha256"
}

# banner: the SessionStart banner; SessionStart stdout becomes context for
# Claude. Never fails. Cloud only: the snapshot staleness check, and a
# background pull of any lint image that is missing.
banner() {
  set +eu
  local cloud=0 state=${HOMELAB_CLOUD_STATE:-/var/lib/homelab-cloud}
  [ "${CLAUDE_CODE_REMOTE:-}" = true ] && cloud=1
  cd "$ROOT" 2>/dev/null || return 0
  git fetch --quiet origin main 2>/dev/null
  local branch behind dk imgs list img have=0 total=0 missing='' stale='' px disk
  branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null) || branch='?'
  behind=$(git rev-list --count HEAD..origin/main 2>/dev/null) || behind='?'
  # Count against the lint images the checked-out compose.yaml pins now, not the
  # list written at provision time: after Dependabot moves a pin, that list still
  # reads 7/7 while the new digest is missing.
  if ! docker info >/dev/null 2>&1; then dk=down; imgs=n/a
  elif ! list=$(lint_images 2>/dev/null) || [ -z "$list" ]; then
    dk=up; imgs="unknown (could not read the lint images from stacks/observability/compose.yaml)"
  else
    dk=up
    while read -r img; do
      [ -n "$img" ] || continue; total=$((total+1))
      if docker image inspect "$img" >/dev/null 2>&1; then have=$((have+1))
      else missing+="$img"$'\n'; fi
    done <<<"$list"
    imgs="$have/$total"
    # Pull what is missing in the background, detached, so the session never
    # waits on it. Each run gets its own list; a worker waits for the lock
    # (one batch at a time) and rechecks each image, so a second SessionStart
    # neither overwrites a running batch's list nor pulls twice.
    local pl=''
    if [ "$cloud" = 1 ] && [ -n "$missing" ] && mkdir -p "$state" 2>/dev/null \
       && pl=$(mktemp "$state/pull-missing.XXXXXX" 2>/dev/null) \
       && printf '%s' "$missing" >"$pl" 2>/dev/null; then
      local log=${HOMELAB_PULL_LOG:-/var/log/homelab-pull.log}
      # The worker, on one quoted line like the setup pull below; its images
      # are lint_images', read from compose.yaml. $1 is its own list.
      # shellcheck disable=SC2016  # $1 and $(date) expand in the child sh
      local job='echo "$(date -u +%FT%TZ) pulling:"; cat "$1"; while read -r i; do docker image inspect "$i" >/dev/null 2>&1 || echo "$i"; done <"$1" | xargs -r -P 4 -n1 docker pull -q; rm -f "$1"'
      setsid nohup flock -w 1800 "$state/pull.lock" sh -c "$job" sh "$pl" </dev/null >>"$log" 2>&1 &
      imgs+=" (pulling $((total-have)) missing, log $log)"
    fi
  fi
  # Snapshot staleness: cloud-setup.sh records setup_sum when it provisions.
  # Compare with origin/main's copies, not the working tree: the snapshot is
  # rebuilt from main once the rev is bumped, so a branch that is editing these
  # files would otherwise call every session on it stale, and bumping rev for it
  # would not help until it merges. With no origin/main, say nothing.
  if [ "$cloud" = 1 ]; then
    local rec=$state/setup-sha256 main_sum
    if [ ! -r "$rec" ]; then
      stale="Snapshot predates the staleness check (no $rec): bump the rev line in the environment's setup script to rebuild it."
    elif main_sum=$(setup_sum origin/main) && [ "$(tr -d '[:space:]' <"$rec")" != "$main_sum" ]; then
      stale="Snapshot stale: cloud-setup.sh or a pin file it reads changed since it was provisioned. Bump the rev line in the environment's setup script."
    fi
  fi
  command -v pipx >/dev/null && px=yes || px=no
  disk=$(df -h / 2>/dev/null | awk 'NR==2{print $4}')
  echo "HomeLab: branch $branch, $behind behind origin/main; docker $dk; lint images $imgs; pipx $px; disk free $disk."
  [ "$behind" != 0 ] && [ "$behind" != '?' ] && echo "Branch is behind main: rebase or start from fresh main (CLAUDE.md)."
  [ -n "$stale" ] && echo "$stale"
  [ "$cloud" = 1 ] && echo "Cloud session: follow CLAUDE.md 'Cloud sessions' (no LAN, no secrets, no make validate)."
  return 0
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
  # write_setup_sha: the recorded sum is setup_sum's; an unwritable dir fails
  mkdir -p "$t/s"
  if ! { write_setup_sha "$t/s" \
         && [ "$(cat "$t/s/setup-sha256")" = "$(setup_sum)" ] \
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
  printf '%s\n' "$imgs" | grep -v '@sha256:' >/dev/null && { log "FAIL undigested lint image"; return 1; }
  banner_fixtures "$t" || return 1
  for p in "yamllint scripts/requirements-lint.txt" "ruff scripts/requirements-lint.txt" \
           "ansible-lint ansible/requirements-lint.txt" "ansible-core ansible/requirements.txt"; do
    read -r pkg file <<<"$p"; need_pin "$pkg" "$ROOT/$file" >/dev/null
  done
  log "self-test OK"
}

# banner_fixtures <tmp>: run banner against a throwaway repo with a stub docker
banner_fixtures() {
  local t=$1 r=$1/repo f out
  for f in "${SUM_FILES[@]}"; do mkdir -p "$r/$(dirname "$f")"; cp "$ROOT/$f" "$r/$f"; done
  mkdir -p "$r/stacks/observability" "$t/bin" "$t/st"
  printf 'services:\n  a: {image: "x@sha256:1", profiles: [lint]}\n  c: {image: "z@sha256:2", profiles: [lint]}\n' \
    >"$r/stacks/observability/compose.yaml"
  if ! { git -C "$r" init -q && git -C "$r" add -A \
         && git -C "$r" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -qm t \
         && git -C "$r" update-ref refs/remotes/origin/main HEAD; }; then
    log "FAIL banner fixture repo"; return 1
  fi
  # shellcheck disable=SC2016  # the stub's own $1 and $3
  # stub docker: up; has the images listed in $STUB_HAVE; a pull logs its image
  printf '#!/bin/sh\ncase "$1" in\n  info) exit 0 ;;\n  image) grep -qxF "$3" "$STUB_HAVE" ;;\n  pull) echo "pulled $3" ;;\n  *) exit 1 ;;\nesac\n' >"$t/bin/docker"
  chmod +x "$t/bin/docker"
  printf 'x@sha256:1\nz@sha256:2\n' >"$t/have"
  b() { local ROOT=$r CLAUDE_CODE_REMOTE=true HOMELAB_CLOUD_STATE=$t/st HOMELAB_PULL_LOG=$t/pull.log
        (PATH="$t/bin:$PATH" STUB_HAVE="$t/have" banner) 2>&1; }
  rsum() { local ROOT=$r; setup_sum "$@"; }
  ok() { log "PASS banner $1"; }
  bad() { log "FAIL banner $1"; printf '%s\n' "$out" >&2; return 1; }

  out=$(b)
  case $out in *"Snapshot predates"*"lint images 2/2;"*|*"lint images 2/2;"*"Snapshot predates"*) ;; *) bad predates; return 1 ;; esac
  case $out in *pulling*) bad "predates: pulled with nothing missing"; return 1 ;; esac; ok predates

  rsum origin/main >"$t/st/setup-sha256"
  out=$(b)
  case $out in *Snapshot*) bad fresh; return 1 ;; *"HomeLab: branch"*) ok fresh ;; *) bad fresh; return 1 ;; esac

  echo 0000 >"$t/st/setup-sha256"
  out=$(b)
  case $out in *"Snapshot stale"*) ok stale ;; *) bad stale; return 1 ;; esac

  git -C "$r" update-ref -d refs/remotes/origin/main
  out=$(b) || { bad "no origin/main: non-zero"; return 1; }
  case $out in *Snapshot*) bad "no origin/main"; return 1 ;; *"HomeLab: branch"*) ok "no origin/main" ;; *) bad "no origin/main"; return 1 ;; esac
  git -C "$r" update-ref refs/remotes/origin/main HEAD

  printf 'x@sha256:1\n' >"$t/have"
  out=$(b)
  case $out in *"lint images 1/2 (pulling 1 missing"*) ;; *) bad "image count 1/2"; return 1 ;; esac
  for _ in $(seq 1 50); do grep -q 'pulled z@sha256:2' "$t/pull.log" 2>/dev/null && break; sleep 0.1; done
  if ! { grep -q 'pulled z@sha256:2' "$t/pull.log" && ! grep -q 'pulled x@' "$t/pull.log"; }; then
    out=$(cat "$t/pull.log" 2>&1); bad "background pull"; return 1
  fi
  ok "image count 1/2 and background pull"

  # Overlap: a second run while the lock is held waits, then pulls only what
  # is still missing; its list is its own, and is removed after
  : >"$t/pull.log"; printf 'x@sha256:1\n' >"$t/have"
  flock "$t/st/pull.lock" sleep 1 & local holder=$!
  sleep 0.2; out=$(b)
  case $out in *"pulling 1 missing"*) ;; *) bad "overlap banner"; return 1 ;; esac
  printf 'z@sha256:2\n' >>"$t/have"   # the first batch "finished" z meanwhile
  wait "$holder"
  for _ in $(seq 1 50); do ls "$t"/st/pull-missing.* >/dev/null 2>&1 || break; sleep 0.1; done
  if grep -q 'pulled' "$t/pull.log" || ls "$t"/st/pull-missing.* >/dev/null 2>&1; then
    out=$(cat "$t/pull.log" 2>&1); bad "overlap: pulled an image already present, or left its list"; return 1
  fi
  ok "overlapping runs"

  # setup_sum: tree and ref agree; a changed pin file changes the tree's sum
  [ "$(rsum)" = "$(rsum origin/main)" ] \
    || { log "FAIL setup_sum tree vs ref"; return 1; }
  echo '# changed' >>"$r/ansible/requirements.yml"
  [ "$(rsum)" != "$(rsum origin/main)" ] \
    || { log "FAIL setup_sum pin file change"; return 1; }
  log "PASS setup_sum"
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
    --setup-sum) setup_sum "${2:-}"; exit $? ;;
    --banner) banner; exit 0 ;;
    "") ;;
    *) log "usage: $0 [--dry-run|--self-test|--docker-mirror|--list-lint-images [compose.yaml]|--setup-sum [ref]|--banner]"; exit 2 ;;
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

  # PyYAML from PyPI is network trouble like any other: without it the image
  # list cannot be read, so the pulls are skipped rather than the run failed.
  local imgs=''
  if ensure_pyyaml; then imgs=$(lint_images)
  else log "DEGRADED: PyYAML not installed; lint images not pulled"; fi

  # Docker: start, pull the lint images in parallel, stop cleanly for the snapshot
  if [ -z "$imgs" ]; then :
  elif [ "$DRY" = 1 ]; then printf '%s\n' "$imgs" | sed 's/^/would pull: /' >&2
  elif start_dockerd; then
    printf '%s\n' "$imgs" | xargs -P 4 -I{} sh -c 'docker pull -q "{}" >/dev/null || echo "DEGRADED: pull {}" >&2'
    stop_dockerd
  fi

  wait "$apt_pid" || true
  if command -v pipx >/dev/null; then
    run pipx run --spec "yamllint==$YL" yamllint --version || log "DEGRADED: yamllint"
    run pipx run --spec "ruff==$RF" ruff --version || log "DEGRADED: ruff"
    run pipx run --spec "ansible-lint==$AL" ansible-lint --version || log "DEGRADED: ansible-lint"
    # This proves ansible/requirements.yml's pins resolve and warms the
    # download cache. It installs to ~/.ansible/collections, not the
    # ansible/.ansible/ that lint.sh's ansible-lint installs into for itself.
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
