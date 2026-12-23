#!/usr/bin/env bash
#
# Put the SQL Server Express offline installer into the directory the SOC
# stack's caddy service serves on :8448, next to the agent MSIs, so
# roles/weakness_mssql can fetch it on ramuh (ADR-0228). Run on odin, as root,
# from the repository checkout, after `make up STACK=soc`.
#
# WHY A SCRIPT, AND WHY YOU PASS THE FILE. Microsoft does not publish a stable
# sha256 for the Express download, and the small web bootstrapper
# (SQL2022-SSEI-Expr.exe) only *downloads* the media at run time — which ramuh,
# on the lab segment, cannot reach. So the role needs the full offline package,
# SQLEXPR_x64_ENU.exe (a self-extracting archive with setup.exe and the media
# inside). You download that once from Microsoft, pass its path here, and this
# stages it and prints its sha256. Commit that into sqlexpress_sha256 in
# ansible/inventory/group_vars/all.yaml; until it is set, weakness_mssql refuses
# to install (the soc_agents pattern — a service never installs from an
# unpinned binary).
#
# The file is served as sqlexpress-<version>.exe, mode 0644. This script owns
# only that name: it leaves the agent MSIs and .debs that stage-agent-msis.sh
# stages in the same directory untouched, and that script likewise keeps this
# file (its cleanup excludes sqlexpress-*.exe).
#
# Usage: sudo scripts/stage-sqlexpress.sh /path/to/SQLEXPR_x64_ENU.exe
set -euo pipefail

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
info() { printf '\033[0;34m--\033[0m %s\n' "$*"; }
ok() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GROUP_VARS="${REPO}/ansible/inventory/group_vars/all.yaml"

[[ $# -eq 1 ]] || die "usage: sudo scripts/stage-sqlexpress.sh /path/to/SQLEXPR_x64_ENU.exe"
SRC="$1"
[[ ${EUID} -eq 0 ]] || die "run as root: the served directory is root's"
[[ -f "${GROUP_VARS}" ]] || die "no ${GROUP_VARS}; run from the repository checkout"
[[ -f "${SRC}" ]] || die "no such file: ${SRC}"
command -v sha256sum >/dev/null || die "sha256sum is required"

# The same SOC_DATA_DIR the SOC compose.yaml mounts, found the same way
# stage-agent-msis.sh finds it, so both stage into the one served directory.
stack_setting() {
  local f
  for f in "${REPO}/stacks/soc/.env" "${REPO}/stacks/soc/.env.example"; do
    [[ -f "${f}" ]] || continue
    sed -nE "s/^$1=[\"']?([^\"'#[:space:]]+)[\"']?.*$/\1/p" "${f}" | tail -n1
    return 0
  done
}
DATA="${SOC_DATA_DIR:-$(stack_setting SOC_DATA_DIR)}"
DATA="${DATA:-/srv/soc-data}"
OUT="${DATA}/agent-msi"

version="$(sed -nE 's/^sqlexpress_version:[[:space:]]*"?([^"#[:space:]]+)"?.*$/\1/p' "${GROUP_VARS}")"
[[ -n "${version}" ]] || die "no sqlexpress_version in ${GROUP_VARS}"
dest="sqlexpress-${version}.exe"

# It must be a Windows PE (the self-extracting installer), not an HTML error
# page or the tiny web bootstrapper saved under the wrong name. "MZ" is the DOS
# header every PE starts with; the bootstrapper is well under 10 MB, the offline
# package is hundreds of MB, so a size floor catches a bootstrapper passed here.
[[ "$(head -c2 "${SRC}")" == "MZ" ]] || die "${SRC} is not a Windows executable (no MZ header)"
size="$(wc -c < "${SRC}")"
[[ "${size}" -ge 104857600 ]] \
  || die "${SRC} is ${size} bytes; the offline SQLEXPR_x64_ENU.exe is hundreds of MB.
  This looks like the web bootstrapper (SQL2022-SSEI-Expr.exe), which only
  downloads the media at run time and will not work on the lab segment."

install -d -m 0755 "${OUT}"
stage="$(mktemp "${OUT}/.sqlexpress.XXXXXX")"
trap 'rm -f "${stage}"' EXIT
cp "${SRC}" "${stage}"
chmod 0644 "${stage}"
sha="$(sha256sum "${stage}" | cut -d' ' -f1)"
mv -f "${stage}" "${OUT}/${dest}"
trap - EXIT

# Only stale copies of this installer, never the agent files staged alongside.
find "${OUT}" -mindepth 1 -maxdepth 1 -name 'sqlexpress-*.exe' ! -name "${dest}" -exec rm -f -- {} +

ok "staged ${OUT}/${dest}"
info "Commit this into sqlexpress_sha256 in ${GROUP_VARS#"${REPO}/"}:"
printf '  sqlexpress_sha256: "%s"\n' "${sha}"
