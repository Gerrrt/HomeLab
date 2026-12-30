#!/usr/bin/env bash
#
# Deploy one stack from this checkout: everything `make up` does after the
# config is rendered.
#
#   scripts/up.sh STACK
#   scripts/up.sh --self-test
#
# Not for calling directly. `make up` takes the stack's deploy lock
# (scripts/deploy-lock.sh), renders, then runs this; the lock is the point.
#
# THE ORDER IS THE CONTRACT. Any step that fails ends the deploy there.
#
#   1. seed-ha-http.sh and seed-actual-password.sh, on the sensitive tier only,
#      before any container starts: a fresh Home Assistant trusts no proxy, and
#      a fresh Actual belongs to whoever reaches it first.
#   2. ensure-textfile-dir.sh, before the Alloy that reads the directory.
#   3. `docker compose up -d --build`. --build, because a service built from a
#      Dockerfile here (the decoy, ADR-0187) is otherwise built once and never
#      again, and a merged base bump would never reach the host. An unchanged
#      build is all cache.
#   4. check_mounted_config.py --fix, BEFORE the reload: a reload re-reads a
#      stale single-file mount faithfully and returns 200 (#355).
#   5. reload-config.sh, since `up -d` does not see an edited config file.
#   6. check_container_health.py. Everything above reports only that commands
#      were issued; this asks whether what came up is serving (#205). It waits
#      as long as each service's own healthcheck allows.
#   7. check_alert_channels.py, as the container sees its files (#214). A check
#      and not an alert, because it is the delivery path that would be broken.
#   8. The controls, SLO and secret-age series, on observability only
#      (ADR-0154). A failure warns and the deploy goes on: CI has checked the
#      sources already, and the stack is up.
#   9. prune_superseded_images.py, only after every check passed, so that a bad
#      deploy still has the old images on disk to go back to (#1027).
#  10. Where to find it. See `announce`.
#  11. record-applied.sh, last, so a record exists only for a deploy that
#      finished: it is what converge.sh compares HEAD with.
#
# PYTHON is the interpreter that can import yaml. The Makefile chooses and
# exports it.
set -euo pipefail

PYTHON="${PYTHON:-python3}"

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

# Print a command, then run it, as make does with a recipe line: converge's
# journal is read by these lines.
run() {
  printf '%s\n' "$*"
  "$@"
}

# The last value of a key in the stack's rendered .env, or nothing. The last,
# because compose takes the last of duplicate keys.
env_value() {
  grep -E "^$2=" "stacks/$1/.env" 2>/dev/null | tail -1 | cut -d= -f2- || true
}

# The Grafana URL, for a stack that has a Grafana, read off its compose file
# rather than a list of stack names: the sensitive tier has none, and the line
# pointed there at a port nothing listens on (#533). The port and address come
# from the rendered .env, which compose reads and this shell does not, so a
# bare ${GRAFANA_PORT:-3000} would print 3000 whatever the operator set. Both
# are %s arguments, never part of the format.
announce() {
  local port addr
  if grep -qE '^  grafana:' "stacks/$1/compose.yaml"; then
    port="$(env_value "$1" GRAFANA_PORT)"
    addr="$(env_value "$1" BIND_ADDR)"
    printf '\n\033[0;32mup\033[0m — Grafana: https://%s:%s\n' "${addr:-10.0.99.20}" "${port:-3000}"
    printf '   (self-signed by the lab CA — trust certificates/ca.pem, see docs/runbooks/generate-certificates.md)\n'
  else
    printf '\n\033[0;32mup\033[0m — %s\n' "$1"
  fi
}

# Call it bare: inside an `if`, `&&` or `||`, bash ignores set -e in here.
deploy() {
  local stack="$1"
  if [[ "${stack}" == sensitive ]]; then
    ./scripts/seed-ha-http.sh
    ./scripts/seed-actual-password.sh
  fi
  run ./scripts/ensure-textfile-dir.sh "${stack}"
  run docker compose -f "stacks/${stack}/compose.yaml" up -d --build --remove-orphans
  run "${PYTHON}" scripts/check_mounted_config.py --fix "${stack}"
  run ./scripts/reload-config.sh "${stack}"
  run "${PYTHON}" scripts/check_container_health.py "${stack}"
  run "${PYTHON}" scripts/check_alert_channels.py --files --live "${stack}"
  if [[ "${stack}" == observability ]]; then
    "${PYTHON}" scripts/check_controls.py --write-prom \
      || echo "warning: homelab-controls.prom not written (scripts/check_controls.py)" >&2
    "${PYTHON}" scripts/check_slos.py --write-prom \
      || echo "warning: homelab-slos.prom not written (scripts/check_slos.py)" >&2
    "${PYTHON}" scripts/check_secret_age.py --write-prom \
      || echo "warning: homelab-secret-age.prom not written (scripts/check_secret_age.py)" >&2
  fi
  run "${PYTHON}" scripts/prune_superseded_images.py "${stack}"
  announce "${stack}"
  ./scripts/record-applied.sh "${stack}"
}

# A copy of this script in a scratch tree where every step is a stub that logs
# its name and arguments, and fails when the case asks it to.
self_test() {
  local fail=0 T here s step want RC
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  T="$(cd "$(mktemp -d)" && pwd -P)"
  # shellcheck disable=SC2064  # T is fixed now and is what must be removed
  trap "rm -rf '${T}'" EXIT
  check() {
    if [[ "$2" == "$3" ]]; then printf '\033[0;32m  PASS\033[0m %s\n' "$1"
    else printf '\033[0;31m  FAIL\033[0m %s\n       got      %s\n       expected %s\n' "$1" "$2" "$3"; fail=1; fi
  }

  mkdir -p "${T}/bin" "${T}/scripts" "${T}/stacks/"{observability,sensitive,lab}
  cp "${here}/up.sh" "${T}/scripts/"
  # One stub for them all. Python is handed the script as its first argument;
  # the rest are known by the name they were called under.
  cat > "${T}/bin/docker" <<EOF
#!/usr/bin/env bash
name="\${0##*/}"
[[ "\${name}" == python ]] && { name="\${1##*/}"; shift; }
printf '%s\n' "\${name}\${*:+ \$*}" >> '${T}/log'
[[ "\${name}" == "\$(cat '${T}/fails' 2>/dev/null)" ]] && exit 3
exit 0
EOF
  chmod +x "${T}/bin/docker"
  cp "${T}/bin/docker" "${T}/bin/python"
  for s in seed-ha-http seed-actual-password ensure-textfile-dir reload-config record-applied; do
    cp "${T}/bin/docker" "${T}/scripts/${s}.sh"
  done
  printf 'services:\n  grafana:\n    image: x\n' > "${T}/stacks/observability/compose.yaml"
  cp "${T}/stacks/observability/compose.yaml" "${T}/stacks/lab/compose.yaml"
  printf 'services:\n  caddy:\n    image: x\n' > "${T}/stacks/sensitive/compose.yaml"

  up() {
    : > "${T}/log"
    RC=0
    PATH="${T}/bin:${PATH}" PYTHON=python "${T}/scripts/up.sh" "$@" > "${T}/out" 2> "${T}/err" || RC=$?
  }
  # Every step for a stack, in order: the fixture's own copy of the contract.
  steps() {
    [[ "$1" == sensitive ]] && printf '%s\n' seed-ha-http.sh seed-actual-password.sh
    printf '%s\n' "ensure-textfile-dir.sh $1" \
      "docker compose -f stacks/$1/compose.yaml up -d --build --remove-orphans" \
      "check_mounted_config.py --fix $1" "reload-config.sh $1" \
      "check_container_health.py $1" "check_alert_channels.py --files --live $1"
    [[ "$1" == observability ]] \
      && printf '%s --write-prom\n' check_controls.py check_slos.py check_secret_age.py
    printf '%s\n' "prune_superseded_images.py $1" "record-applied.sh $1"
  }

  for s in observability sensitive lab; do
    up "${s}"
    check "${s} deploys" "${RC}" 0
    check "  every step once, in order" "$(cat "${T}/log")" "$(steps "${s}")"
  done

  # Each fatal step, failed in turn: the log ends at it, so nothing after it
  # ran, the image prune and the record included.
  for s in observability sensitive; do
    while IFS= read -r step; do
      case "${step}" in *--write-prom) continue ;; esac
      printf '%s\n' "${step%% *}" > "${T}/fails"
      up "${s}"
      # awk reads to the end: an early exit can break the pipe under `steps`,
      # and pipefail then ends the whole self-test.
      want="$(steps "${s}" | awk -v last="${step}" '!past { print } $0 == last { past = 1 }')"
      check "${s}: a failed ${step%% *} fails the deploy" "$((RC != 0))" 1
      check "  and nothing after it runs" "$(cat "${T}/log")" "${want}"
    done < <(steps "${s}")
  done
  for step in check_controls.py check_slos.py check_secret_age.py; do
    printf '%s\n' "${step}" > "${T}/fails"
    up observability
    check "a failed ${step} does not fail the deploy" "${RC}" 0
    check "  it warns" "$(grep -c "^warning: .*(scripts/${step})" "${T}/err")" 1
    check "  and the rest still runs" "$(cat "${T}/log")" "$(steps observability)"
  done
  rm -f "${T}/fails"

  up observability
  check "the commands make echoed are printed" \
    "$(grep -cE '^(\./scripts/|docker compose |python scripts/)' "${T}/out")" 7
  check "no .env: the default address and port" \
    "$(grep -c 'https://10\.0\.99\.20:3000$' "${T}/out")" 1
  printf 'GRAFANA_PORT=1\nBIND_ADDR=192.0.2.7\nGRAFANA_PORT=44%%s3\n' > "${T}/stacks/observability/.env"
  up observability
  check "the .env's address and last port, a %s in it printed as it is" \
    "$(grep -c 'https://192\.0\.2\.7:44%s3$' "${T}/out")" 1
  up sensitive
  check "a stack with no Grafana prints no URL" "$(grep -c 'https://' "${T}/out")" 0
  check "  but says it is up" "$(grep -c 'up.*— sensitive$' "${T}/out")" 1

  up
  check "no stack is refused" "${RC}$(cat "${T}/log")" 1
  up nosuch
  check "an unknown stack is refused before anything runs" "${RC}$(cat "${T}/log")" 1
  return "${fail}"
}

if [[ "${1:-}" == "--self-test" ]]; then
  self_test
  exit $?
fi
[[ $# -eq 1 ]] || die "usage: scripts/up.sh STACK | --self-test"

cd "$(dirname "${BASH_SOURCE[0]}")/.."
[[ -f "stacks/$1/compose.yaml" ]] || die "no stacks/$1/compose.yaml"
deploy "$1"
