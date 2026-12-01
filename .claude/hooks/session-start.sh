#!/usr/bin/env bash
# .claude/hooks/session-start.sh
# SessionStart: in a cloud VM, start dockerd (processes don't survive the
# snapshot or a resume). Then print the banner from cloud-setup.sh --banner;
# SessionStart stdout becomes context for Claude. Never fails the session.
# Trust: this runs the checked-out branch's copy of the hook and of
# cloud-setup.sh, as root in a cloud VM. See CLAUDE.md "Cloud sessions".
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
# The banner (and, in a cloud session, the staleness check and a background
# pull of missing lint images) is cloud-setup.sh --banner, where --self-test
# covers it.
bash scripts/cloud-setup.sh --banner || echo "HomeLab: banner failed (scripts/cloud-setup.sh --banner)."
[ -n "${mirror_warn:-}" ] && echo "$mirror_warn"
exit 0
