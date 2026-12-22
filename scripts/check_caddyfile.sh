#!/usr/bin/env bash
#
# Validate every stack's Caddyfile the way promtool validates the alert rules.
#
# A Caddyfile with a typo does not fail at `docker compose config`, which never
# reads it; it fails when the container starts, and `restart: unless-stopped`
# then retries forever behind a healthcheck that never goes green. That is the
# shape of failure this repository keeps finding — a config that is wrong and a
# service that looks merely slow — so the file is checked where the alert rules
# are: before a commit lands, by the same binary that will serve it (#129).
#
# Two checks, both against the pinned image rather than a host-installed caddy,
# for the reason scripts/check_loki_rules.sh gives: the only thing that
# genuinely understands the format is the thing that will run it.
#
#   1. `caddy validate` — adapts and provisions the config without starting it.
#      Provisioning loads the PEM files the Caddyfile names — the trusted root
#      for its ACME issuer — so a throwaway self-signed certificate is
#      generated into a temp dir and mounted where compose.yaml mounts the
#      real one. Nothing is dialled: `--network none`, and provisioning an
#      ACME issuer does not contact the directory; obtaining a certificate
#      does, and that happens only when the server starts. The real root never
#      exists on a CI runner and must not: certificates/ is gitignored and
#      stays that way.
#   2. `caddy fmt --diff` — the file is formatted the way `caddy fmt` would
#      write it, so a diff shows a change and not a reindent.
#
# Skips are recorded, not just printed, on the contract scripts/validate.sh
# and scripts/check_loki_rules.sh share: without docker there is nothing to run
# and the caller counts the skip rather than reading exit 0 as a pass (#68).
# openssl is probed the same way, since the throwaway certificate below is made
# with it: without it the check would otherwise end as "does not validate",
# blaming the Caddyfile for a missing tool.
#
# Usage: scripts/check_caddyfile.sh [--stack NAME] [--skips-file PATH]
#        scripts/check_caddyfile.sh --self-test
#
# --self-test runs both checks against the observability Caddyfile and against
# copies of it broken one way each: a directive Caddy does not know, two token
# map keys built from one variable, a leaf certificate path nothing mounts,
# and a line indented with spaces. The real file must pass both checks, and
# each copy must fail the check named for it, so a check that stopped
# refusing anything fails here. A last case puts a failing openssl on PATH,
# which must be named as the cause. It needs docker as the check does.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKIPS_FILE=""
STACK_NAME=""
SELF_TEST=0
while (($#)); do
  case "$1" in
    --self-test) SELF_TEST=1 ;;
    --skips-file) SKIPS_FILE="${2:?--skips-file needs a path}"; shift ;;
    --stack) STACK_NAME="${2:?--stack needs a name}"; shift ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
  shift
done

pass() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
fail() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; }
info() { printf '\033[0;34m--\033[0m %s\n' "$*"; }

have_docker() { command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; }
have_openssl() { command -v openssl >/dev/null 2>&1; }

# check_one STACK CADDYFILE: both checks, against STACK's pinned image and
# validation environment, over CADDYFILE. Returns 1 if either fails.
check_one() {
  local stack="$1" caddyfile="$2" stack_dir image work status=0
  # The image this stack pins, never a floating tag — see scripts/image-for.sh.
  stack_dir="${REPO_ROOT}/stacks/${stack}"
  image="$(COMPOSE_FILE="${stack_dir}/compose.yaml" "${REPO_ROOT}/scripts/image-for.sh" caddy)"

  work="$(mktemp -d)"
  # A throwaway certificate, one day, unrelated to any CA this estate has ever
  # run. It exists so the issuer's `trusted_roots /etc/caddy/tls/ca.pem` has a
  # PEM to parse; it proves nothing about the real root and is not meant to.
  # The same pair is also offered as /etc/caddy/tls/cert.pem and key.pem, for
  # a Caddyfile that loads its leaf from files rather than over ACME — the
  # wiki's (#847) and the ingest proxy's (#764) — since `caddy validate` loads
  # them and fails on a missing one. It proves the paths and the syntax, not
  # the leaf. It is offered as /etc/caddy/tls/ingest-ca.pem too, the trust pool
  # of the sensitive tier's one off-host upstream (the wall page, ADR-0119),
  # and as /etc/caddy/tls/velociraptor-ca.pem, the SOC proxies' trust pool for
  # the Velociraptor GUI (ADR-0183).
  # Its output is shown only when it fails. check_one runs where errexit is
  # off (`|| status=1`, `$(...) || true`), so a failure here must be reported
  # and returned, not left to surface as a Caddyfile that does not validate.
  local ssl_out
  if ! ssl_out="$(openssl req -x509 -newkey rsa:2048 -nodes -days 1 \
    -subj '/CN=caddyfile-validation' \
    -keyout "${work}/key.pem" -out "${work}/ca.pem" 2>&1)"; then
    printf '%s\n' "${ssl_out}" >&2
    fail "${stack}: openssl could not make the throwaway certificate — Caddyfile unchecked"
    rm -rf "${work}"
    return 1
  fi
  chmod 644 "${work}"/*.pem
  chmod 755 "${work}"

  # The stack's validation environment, the same throwaway values
  # `docker compose config` is checked with. A Caddyfile can read the
  # environment (`{$VAR}`), and the observability one builds its token map
  # from it (#182). Unset, every token would be empty and the map would hold
  # four identical keys, which Caddy refuses. Seeded, they are distinct, so this
  # proves the map provisions with the values it will really be given.
  "${REPO_ROOT}/scripts/seed-validation-env.sh" "${work}/env" "${stack}"

  # cp rather than a bind of the tracked file: the container reads as root and
  # writes nothing, but a bind mount of a file inside the checkout is one
  # `caddy fmt --overwrite` away from an edit nobody asked for.
  cp "${caddyfile}" "${work}/Caddyfile"

  # Backslash-continued on purpose: scripts/check_image_pins.py reads a docker
  # command as one statement only across `\` continuations, and it has to see
  # the image token on the same statement as `docker run` to trace it back to
  # image-for.sh above.
  local -a run
  run=(docker run --rm --network none \
    --env-file "${work}/env" \
    -v "${work}/Caddyfile:/etc/caddy/Caddyfile:ro" \
    -v "${work}/ca.pem:/etc/caddy/tls/ca.pem:ro" \
    -v "${work}/ca.pem:/etc/caddy/tls/ingest-ca.pem:ro" \
    -v "${work}/ca.pem:/etc/caddy/tls/velociraptor-ca.pem:ro" \
    -v "${work}/ca.pem:/etc/caddy/tls/cert.pem:ro" \
    -v "${work}/key.pem:/etc/caddy/tls/key.pem:ro" \
    "${image}")

  info "${stack}: caddy validate against $(basename "${image%%@*}")"
  if "${run[@]}" caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile; then
    pass "${stack}: Caddyfile adapts and provisions"
  else
    fail "${stack}: Caddyfile does not validate — see above"
    status=1
  fi

  if "${run[@]}" caddy fmt --diff /etc/caddy/Caddyfile >/dev/null 2>&1; then
    pass "${stack}: Caddyfile is formatted"
  else
    fail "${stack}: Caddyfile is not formatted — run \`caddy fmt\` (the diff:)"
    "${run[@]}" caddy fmt --diff /etc/caddy/Caddyfile || true
    status=1
  fi

  rm -rf "${work}"
  return "${status}"
}

if ((SELF_TEST)); then
  if ! have_docker; then
    printf '\033[0;33m  SKIP\033[0m %s\n' "check_caddyfile.sh --self-test: no docker daemon"
    exit 0
  fi
  if ! have_openssl; then
    printf '\033[0;33m  SKIP\033[0m %s\n' "check_caddyfile.sh --self-test: openssl not installed"
    exit 0
  fi
  tmp="$(mktemp -d)"
  trap 'rm -rf "${tmp}" 2>/dev/null || true' EXIT
  failed=0
  # fixture NAME WANT EDIT: the observability Caddyfile with EDIT (a sed
  # script, or empty) applied, and the outcome expected: ok, validate (only
  # `caddy validate` fails) or fmt (only `caddy fmt --diff` fails).
  fixture() {
    local name="$1" want="$2" edit="$3" f="${tmp}/Caddyfile.$RANDOM" out got
    cp "${REPO_ROOT}/stacks/observability/Caddyfile" "${f}"
    if [[ -n "${edit}" ]]; then
      sed -i -E "${edit}" "${f}"
      # An edit that matched nothing would test the real file twice.
      if cmp -s "${REPO_ROOT}/stacks/observability/Caddyfile" "${f}"; then
        fail "${name}: the edit changed nothing — the fixture is stale"
        failed=1
        return
      fi
    fi
    out="$(check_one observability "${f}" 2>&1)" || true
    got=""
    grep -q 'FAIL.*does not validate' <<<"${out}" && got="${got}validate"
    grep -q 'FAIL.*is not formatted' <<<"${out}" && got="${got}fmt"
    [[ -z "${got}" ]] && got=ok
    if [[ "${got}" == "${want}" ]]; then
      pass "${name}"
    else
      fail "${name} (got ${got}, expected ${want})"
      failed=1
    fi
  }
  fixture "the real observability Caddyfile passes both checks" ok ""
  fixture "a directive Caddy does not know fails validate" validate "0,/respond 401/s//respondd 401/"
  fixture "two map keys from one variable fail validate" validate "0,/INGEST_TOKEN_TRINITY/s//INGEST_TOKEN_ORACLE/"
  fixture "a leaf path nothing mounts fails validate" validate "0,/tls\/cert\.pem/s//tls\/absent.pem/"
  fixture "a line indented with spaces fails fmt" fmt "0,/^	admin off$/s//    admin off/"
  # An openssl that fails must be named as the cause, not read as a Caddyfile
  # that does not validate. A shim earlier on PATH stands in for a broken one.
  mkdir -p "${tmp}/shim"
  printf '#!/bin/sh\necho "openssl: simulated failure" >&2\nexit 1\n' >"${tmp}/shim/openssl"
  chmod +x "${tmp}/shim/openssl"
  out="$(PATH="${tmp}/shim:${PATH}" check_one observability "${REPO_ROOT}/stacks/observability/Caddyfile" 2>&1)" || true
  if grep -q 'FAIL.*openssl could not' <<<"${out}" && ! grep -q 'does not validate' <<<"${out}"; then
    pass "a failing openssl is reported as openssl, not as the Caddyfile"
  else
    fail "a failing openssl was not named as the cause:"
    printf '%s\n' "${out}" | sed 's/^/       | /'
    failed=1
  fi
  exit "${failed}"
fi

if [[ -n "${STACK_NAME}" ]]; then
  STACKS=("${STACK_NAME}")
else
  mapfile -t STACKS < <("${REPO_ROOT}/scripts/stacks.sh")
fi

status=0
for stack in "${STACKS[@]}"; do
  caddyfile="${REPO_ROOT}/stacks/${stack}/Caddyfile"
  if [[ ! -f "${caddyfile}" ]]; then
    pass "${stack}: no Caddyfile — nothing to validate"
    continue
  fi

  if ! have_docker; then
    msg="${stack}: no docker daemon — Caddyfile unchecked"
    printf '\033[0;33m  SKIP\033[0m %s\n' "${msg}"
    [[ -n "${SKIPS_FILE}" ]] && printf '%s\n' "${msg}" >> "${SKIPS_FILE}"
    continue
  fi
  if ! have_openssl; then
    msg="${stack}: openssl not installed — Caddyfile unchecked"
    printf '\033[0;33m  SKIP\033[0m %s\n' "${msg}"
    [[ -n "${SKIPS_FILE}" ]] && printf '%s\n' "${msg}" >> "${SKIPS_FILE}"
    continue
  fi

  check_one "${stack}" "${caddyfile}" || status=1
done

exit "${status}"
