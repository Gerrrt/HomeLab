#!/usr/bin/env bash
#
# The hourly converge of smaug's stack, as TrueNAS's cron runs it (ADR-0148).
#
#   /bin/bash /mnt/erebor/apps/converge/HomeLab/scripts/smaug-converge.sh
#
# Run as root. It is what install-timers.sh's unit is on the hosts with
# systemd timers of their own: the same environment, the job declared, and
# converge.sh run under run-scheduled.sh so a run that fails is
# ScheduledJobFailed and one that stops running is ScheduledJobStale.
#
#   - TEXTFILE_DIR is smaug's, the directory node-exporter in stacks/media
#     reads (SMART_TEXTFILE_PATH in its .env.example).
#   - GNUPGHOME is on the pool beside the checkout, not root's home on the boot
#     pool, so the imported GitHub signing key survives a TrueNAS update the
#     way the checkout does.
#   - homelab-jobs.prom declares converge-media with the converge row's three
#     hours, written here because smaug has no install-timers.sh.
#   - report-only while /mnt/erebor/apps/converge/report-only exists: converge
#     fetches, verifies and records, and applies nothing
#     (HOMELAB_CONVERGE_APPLY=0, DeployApplyDisabled). `rm` it to let it act.
#   - The run's output goes to /mnt/erebor/apps/converge/last-run.log,
#     replaced each run. TrueNAS's cron would mail it otherwise.
set -euo pipefail

BASE="/mnt/erebor/apps/converge"
ROOT="${BASE}/HomeLab"
export TEXTFILE_DIR="/mnt/erebor/apps/textfile"
export GNUPGHOME="${BASE}/gnupg"
export PATH="/usr/sbin:/usr/bin:/sbin:/bin"

[[ "$(id -u)" == 0 ]] || { echo "error: run as root: the stack and the cron scripts are root's" >&2; exit 1; }

if [[ -e "${BASE}/report-only" ]]; then
  export HOMELAB_CONVERGE_APPLY=0
fi

tmp="${TEXTFILE_DIR}/homelab-jobs.prom.$$"
{
  printf '# HELP homelab_job_max_age_seconds How stale this job'"'"'s last success may get before it is a finding.\n'
  printf '# TYPE homelab_job_max_age_seconds gauge\n'
  printf 'homelab_job_max_age_seconds{homelab_job="converge-media"} 10800\n'
} > "${tmp}"
chmod 0644 "${tmp}"
mv -f "${tmp}" "${TEXTFILE_DIR}/homelab-jobs.prom"

exec > "${BASE}/last-run.log" 2>&1
date -u +'%FT%TZ'
exec /bin/bash "${ROOT}/scripts/run-scheduled.sh" --job converge-media -- \
  /bin/bash "${ROOT}/scripts/converge.sh" --stack media
