#!/usr/bin/env bash
#
# The entrypoint of the wazuh.certs service in stacks/soc and stacks/scratch:
# mint the SIEM's CA and leaves with the stack's VENDORED Wazuh 5.0 cert tool,
# offline, and refuse a tool whose sha256 is not the one VENDORED records
# (ADR-0094, ADR-0219, ADR-0233).
#
# WHY NOT scripts/wazuh-certs-mint.sh. That one is the entrypoint of the
# wazuh-certs-generator image, which 4.14 needs and 5.0 does not ship: 5.0's
# tool runs on any host with bash and openssl, and issues two manager leaves
# 4.14's never did, <node>-remoted (the agent listener on 1517 and enrolment on
# 1515) and <node>-apid (the Server API), without which the 5.0 manager does not
# start. So the service runs this inside the stack's own pinned indexer image,
# which has both, with no network: there is no new image to pin. Once odin is
# on 5.0 (ADR-0233) nothing runs that script; phase 6 of ADR-0219 retires it.
#
# WHERE THINGS GO. The tool takes base_path from its own location and reads
# config.yml beside it, so it is copied with the stack's wazuh/certs.yml into a
# work directory first; the mounted /certs-tool stays read-only. Leaves land in
# /certificates (stacks/<stack>/wazuh/certs). The CA, key included, lands in
# /ca (stacks/<stack>/wazuh/ca), outside the directory the containers mount, so
# no service is ever handed the CA key; a second run reuses it, which is how a
# node is added without a new CA. Both directories are gitignored. scratch's
# die with the guest (ADR-0071); odin's CA is the one thing to keep, because
# every 5.0 agent will pin it (build-the-soc-guest.md).
#
# MODES. Every leaf is root:101, 0640. 101 is the group the three 5.0 images run
# their services under, and each image's start script refuses a mounted
# certificate or key that group cannot read ("UNSAFE … run chown 0:101 and
# chmod 640"). Root owns them, so the containers' root reads them with every
# capability dropped (owner, not DAC_OVERRIDE).
#
# Usage (by compose, on odin or diabolos):
#   docker compose -f stacks/soc/compose.yaml --profile certs run --rm wazuh.certs
#   docker compose -f stacks/scratch/compose.yaml --profile certs run --rm wazuh.certs
#   scripts/wazuh5-certs-mint.sh --self-test     the hash refusal, against fake tools
set -uo pipefail

CERTS_TOOL_DIR="${CERTS_TOOL_DIR:-/certs-tool}"
TOOL="wazuh-certs-tool.sh"
SERVICE_GID=101

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# verify DIR: 0 and the sha256 if DIR/wazuh-certs-tool.sh is what DIR/VENDORED
# pins, else 1 and why not. The same test as scripts/wazuh-certs-mint.sh's.
verify() {
  local dir="$1" want have
  [[ -f "${dir}/VENDORED" ]] || { echo "no VENDORED in ${dir}"; return 1; }
  [[ -f "${dir}/${TOOL}" ]] || { echo "no ${TOOL} in ${dir}"; return 1; }
  want="$(awk '$1 == "sha256:" {print $2; exit}' "${dir}/VENDORED")"
  [[ "${want}" =~ ^[0-9a-f]{64}$ ]] || { echo "VENDORED records no sha256"; return 1; }
  have="$(sha256sum "${dir}/${TOOL}" | cut -d' ' -f1)"
  [[ "${have}" == "${want}" ]] || { echo "${TOOL} is ${have}, VENDORED pins ${want}"; return 1; }
  echo "${want}"
}

if [[ "${1:-}" == "--self-test" ]]; then
  fail=0
  T="$(mktemp -d)"
  trap 'rm -rf "${T}"' EXIT
  ok()  { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
  bad() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; fail=1; }
  case_() {  # <want 0|1> <what> — against ${T}/d as it stands
    local rc=0
    verify "${T}/d" >/dev/null || rc=$?
    if ((rc == $1)); then ok "$2"; else bad "$2 (rc ${rc}, wanted $1)"; fi
  }
  mkdir -p "${T}/d"
  printf '#!/bin/bash\necho tool\n' > "${T}/d/${TOOL}"
  sum="$(sha256sum "${T}/d/${TOOL}" | cut -d' ' -f1)"
  printf 'url: https://example.invalid/%s\nsha256: %s\n' "${TOOL}" "${sum}" > "${T}/d/VENDORED"
  case_ 0 "the tool VENDORED pins passes"
  printf '\n' >> "${T}/d/${TOOL}"
  case_ 1 "one byte added to the tool refuses"
  printf '#!/bin/bash\necho tool\n' > "${T}/d/${TOOL}"
  printf 'sha256: %s\n' "${sum^^}" > "${T}/d/VENDORED"
  case_ 1 "a hash that is not lowercase hex refuses rather than half-matching"
  printf 'url: x\n' > "${T}/d/VENDORED"
  case_ 1 "a VENDORED with no sha256 refuses"
  command rm -f "${T}/d/VENDORED"
  case_ 1 "no VENDORED at all refuses"
  printf 'sha256: %s\n' "${sum}" > "${T}/d/VENDORED"
  command rm -f "${T}/d/${TOOL}"
  case_ 1 "no tool at all refuses"
  repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  for stack in soc scratch; do
    d="${repo}/stacks/${stack}/wazuh/certs-tool"
    if verify "${d}" >/dev/null; then
      ok "the vendored tool in stacks/${stack}/wazuh/certs-tool matches its VENDORED"
    else
      bad "the vendored tool in stacks/${stack} does not match its VENDORED: $(verify "${d}")"
    fi
    if grep -q 'remoted' "${d}/${TOOL}"; then
      ok "stacks/${stack}'s tool issues the remoted leaf the 5.0 manager needs"
    else
      bad "stacks/${stack}'s tool issues no remoted leaf: it is not a 5.x tool"
    fi
  done
  exit "${fail}"
fi

[[ "$(id -u)" == "0" ]] || die "run by the certs profile in compose, as root, not as uid $(id -u)"
[[ -d /certificates && -d /ca && -f /config/certs.yml ]] \
  || die "expects /certificates, /ca and /config/certs.yml mounted: run it through compose's certs profile"

if ! pinned="$(verify "${CERTS_TOOL_DIR}")"; then
  die "refusing to mint: ${pinned}. Re-vendor with scripts/vendor-wazuh-certs-tool.sh, read the diff, and commit both files together."
fi
echo "Wazuh cert tool sha256 ${pinned}, as VENDORED pins. Minting offline."

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
cp "${CERTS_TOOL_DIR}/${TOOL}" /config/certs.yml "${work}/" || die "could not stage the tool"
mv "${work}/certs.yml" "${work}/config.yml"
chmod 0700 /ca
( cd "${work}" && WAZUH_CA_DIR=/ca bash "./${TOOL}" -A ) || die "the cert tool failed; its log is above"

compgen -G "${work}/wazuh-certificates/*.pem" >/dev/null || die "the tool wrote no certificates"
cp "${work}"/wazuh-certificates/*.pem /certificates/ || die "could not copy into /certificates"
[[ ! -e /certificates/root-ca.key ]] || die "a CA key reached /certificates; remove it, the containers mount that directory"

chown 0:0 /certificates
chmod 0755 /certificates
for f in /certificates/*.pem; do
  chown "0:${SERVICE_GID}" "${f}"
  chmod 0640 "${f}"
done
echo "Minted into /certificates (root:${SERVICE_GID} 0640); the CA and its key stay in /ca."
