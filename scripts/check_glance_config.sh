#!/usr/bin/env bash
#
# Validate stacks/sensitive/glance/ — glance.yml and the pages it includes —
# with the binary that will run it (ADR-0098, ADR-0100).
#
# Glance exits at start on a config it cannot parse, and `restart:
# unless-stopped` then retries it forever behind a healthcheck that never goes
# green — the shape of failure check_caddyfile.sh exists for, and the same
# answer: check the file before it lands, against the pinned image. Glance's
# own `config:validate` parses the YAML, substitutes the ${…} variables and
# initialises every widget, which is where a misspelt widget type or a bad
# property is refused. It does not run a custom-api template; those are only
# rendered against a live answer.
#
# The variables the config reads come from seed-validation-env.sh, the same
# placeholders `docker compose config` is checked with: the two credentials
# as strings, and the operator's lists as the smallest valid list of each
# kind, since they are substituted into YAML. Glance refuses a config that
# names an unset variable, so this also proves the files ask for nothing
# compose.yaml does not hand them. `--network none`: validation fetches
# nothing.
#
# Skips are recorded, not just printed, on the contract check_caddyfile.sh and
# scripts/validate.sh share: without docker there is nothing to run, and the
# caller counts the skip rather than reading exit 0 as a pass (#68).
#
# Usage: scripts/check_glance_config.sh [--skips-file PATH]
#        scripts/check_glance_config.sh --self-test
#
# --self-test runs the same validation against the real glance/ and against
# three copies of it, each broken one way: a misspelt widget type, a variable
# the seed does not set, and YAML that does not parse. The real tree must
# validate and each copy must not, so a check that stopped refusing anything
# fails here. It needs docker as the check does, and says SKIP without it,
# which self-tests.sh --require-all counts as a failure in CI.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKIPS_FILE=""
SELF_TEST=0
while (($#)); do
  case "$1" in
    --skips-file) SKIPS_FILE="${2:?--skips-file needs a path}"; shift ;;
    --self-test) SELF_TEST=1 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
  shift
done

pass() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
fail() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; }

STACK_DIR="${REPO_ROOT}/stacks/sensitive"
CONFIG_DIR="${STACK_DIR}/glance"

[[ -f "${CONFIG_DIR}/glance.yml" ]] || { fail "sensitive: glance/glance.yml is missing"; exit 1; }

if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
  if ((SELF_TEST)); then
    printf '\033[0;33m  SKIP\033[0m %s\n' "check_glance_config.sh --self-test: no docker daemon"
    exit 0
  fi
  msg="sensitive: no docker daemon — glance.yml unchecked"
  printf '\033[0;33m  SKIP\033[0m %s\n' "${msg}"
  [[ -n "${SKIPS_FILE}" ]] && printf '%s\n' "${msg}" >> "${SKIPS_FILE}"
  exit 0
fi

# The image this stack pins, never a floating tag — see scripts/image-for.sh.
image="$(COMPOSE_FILE="${STACK_DIR}/compose.yaml" "${REPO_ROOT}/scripts/image-for.sh" glance)"

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
env_file="${work}/env"
"${REPO_ROOT}/scripts/seed-validation-env.sh" "${env_file}" sensitive
# The seed is compose's .env, where Glance's lists are single-quoted so a
# " #" in them is not a comment. `docker run --env-file` is not compose's
# parser and would hand Glance the quotes too, so they are taken off here.
sed -i -E "s/^(GLANCE_[A-Z_]+)='(.*)'$/\1=\2/" "${env_file}"

# validate DIR: Glance's own config:validate over one glance/ tree.
# Backslash-continued for check_image_pins.py, as in check_caddyfile.sh. As the
# caller and read-only: the image would otherwise run as root over a mount of
# the checkout. The directory, so the pages' $include paths resolve.
validate() {
  docker run --rm --network none --user "$(id -u):$(id -g)" \
    --env-file "${env_file}" \
    -v "$1:/app/config:ro" \
    "${image}" config:validate
}

if ((SELF_TEST)); then
  failed=0
  # fixture NAME WANT EDIT: copy glance/, apply EDIT (a sed script, or empty)
  # to the copy's glance.yml, and expect validate to succeed (0) or not (1).
  fixture() {
    local name="$1" want="$2" edit="$3" dir="${work}/$RANDOM" got=0
    cp -R "${CONFIG_DIR}" "${dir}"
    if [[ -n "${edit}" ]]; then
      cp "${dir}/glance.yml" "${dir}/before"
      sed -i -E "${edit}" "${dir}/glance.yml"
      # An edit that matched nothing would test the real tree twice.
      if cmp -s "${dir}/before" "${dir}/glance.yml"; then
        fail "${name}: the edit changed nothing — the fixture is stale"
        failed=1
        return
      fi
    fi
    validate "${dir}" >/dev/null 2>&1 || got=1
    if ((got == want)); then
      pass "${name}"
    else
      fail "${name} (validate exited $([[ ${got} == 0 ]] && echo 0 || echo non-zero), expected $([[ ${want} == 0 ]] && echo 0 || echo non-zero))"
      failed=1
    fi
  }
  fixture "the real glance/ validates" 0 ""
  fixture "a misspelt widget type is refused" 1 "0,/type: custom-api$/s//type: custom-apii/"
  fixture "a variable the seed does not set is refused" 1 "0,/GLANCE_PROMETHEUS_TOKEN/s//GLANCE_NOT_SEEDED/"
  fixture "YAML that does not parse is refused" 1 "0,/^server:$/s//server: [/"
  exit "${failed}"
fi

if validate "${CONFIG_DIR}"; then
  pass "sensitive: glance/ validates against $(basename "${image%%@*}")"
else
  fail "sensitive: glance/ does not validate — see above"
  exit 1
fi
