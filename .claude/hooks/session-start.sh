#!/usr/bin/env bash
# .claude/hooks/session-start.sh
# SessionStart: in a cloud VM, start dockerd (processes don't survive the
# snapshot or a resume). Then print a one-line banner; SessionStart stdout
# becomes context for Claude. Never fails the session.
cd "${CLAUDE_PROJECT_DIR:-.}" 2>/dev/null || exit 0
if [ "${CLAUDE_CODE_REMOTE:-}" = true ] && command -v dockerd >/dev/null \
   && ! docker info >/dev/null 2>&1; then
  # Add the registry mirror (merged into any existing daemon.json): without it,
  # pulls of the lint images hit Docker Hub's anonymous rate limit (429).
  # A failure must not stop the session, but it must say why in the banner.
  if ! out=$(bash scripts/cloud-setup.sh --docker-mirror 2>&1); then
    mirror_warn="DEGRADED: registry mirror not set (${out##*$'\n'}); Docker Hub pulls may hit 429."
  fi
  env HTTPS_PROXY="${HTTPS_PROXY:-}" HTTP_PROXY="${HTTP_PROXY:-${HTTPS_PROXY:-}}" \
      NO_PROXY="${NO_PROXY:-}" setsid nohup dockerd >/var/log/homelab-dockerd.log 2>&1 </dev/null &
  for _ in $(seq 1 20); do docker info >/dev/null 2>&1 && break; sleep 1; done
fi
git fetch --quiet origin main 2>/dev/null || true
branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo '?')
behind=$(git rev-list --count HEAD..origin/main 2>/dev/null || echo '?')
list=/var/lib/homelab-cloud/lint-images.txt
if ! docker info >/dev/null 2>&1; then dk=down; imgs=n/a
elif [ ! -r "$list" ]; then dk=up; imgs="unknown (no $list: cloud-setup.sh has not run)"
else
  dk=up; have=0; total=0
  while read -r img; do
    [ -n "$img" ] || continue; total=$((total+1))
    docker image inspect "$img" >/dev/null 2>&1 && have=$((have+1))
  done <"$list"
  imgs="$have/$total"
fi
command -v pipx >/dev/null && px=yes || px=no
disk=$(df -h / 2>/dev/null | awk 'NR==2{print $4}')
echo "HomeLab: branch $branch, $behind behind origin/main; docker $dk; lint images $imgs; pipx $px; disk free $disk."
[ "$behind" != 0 ] && [ "$behind" != '?' ] && echo "Branch is behind main: rebase or start from fresh main (CLAUDE.md)."
[ -n "${mirror_warn:-}" ] && echo "$mirror_warn"
[ "${CLAUDE_CODE_REMOTE:-}" = true ] && echo "Cloud session: follow CLAUDE.md 'Cloud sessions' (no LAN, no secrets, no make validate)."
exit 0
