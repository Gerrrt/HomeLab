#!/usr/bin/env bash
#
# Deploy stacks/media on smaug from the checkout this is run from: what
# `make up STACK=media` would be on a host that has make (ADR-0148).
#
#   scripts/smaug-up.sh              deploy, under the media stack's deploy lock
#   scripts/smaug-up.sh --self-test
#
# WHY NOT `make up`
#
# smaug is TrueNAS. It ships neither make nor sops, and the media stack has no
# secrets to render: every value in its .env is a plain host fact, by decision
# (#528, docs/security.md § Secrets). So the Makefile's render step has nothing
# to do here and could not run if it had. What is left of `make up` is four
# steps, and this is those four, in the same order:
#
#   1. the stack's .env, a copy of .env.example. It is gitignored, so writing it
#      is not drift, as .rendered/ is not on the other hosts. Rewritten only
#      when it differs, so a deploy that changes nothing touches nothing.
#   2. the one image built here, cdrip (ADR-0147). It is behind the `cd`
#      profile, so `up` below never builds it; building it on every deploy is
#      what makes a change to cdrip/ reach the next rip. The build cache makes
#      an unchanged one free.
#   3. `docker compose up -d --remove-orphans`, which recreates what changed.
#      With --force-recreate once, when a container of the project was created
#      from another directory: the stack ran from /mnt/erebor/apps/stack until
#      ADR-0148, and converge.sh only revives containers whose compose working
#      directory is this checkout's.
#   4. scripts/record-applied.sh media, last, so a record exists only for a
#      deploy that finished — the record converge.sh compares HEAD with.
#
# It is run by converge.sh, which already holds the deploy lock, so the lock
# below runs straight through. Run by hand, as root in the converge checkout,
# it waits for a converge in progress rather than recreating containers under
# it, as a hand `make up` does elsewhere.
set -euo pipefail

STACK="media"
PROJECT="media"

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
info() { printf '\033[0;34m--\033[0m %s\n' "$*"; }

deploy() {
  local dir
  local -a compose recreate=()
  dir="$(pwd -P)/stacks/${STACK}"
  compose=(docker compose --project-name "${PROJECT}" --project-directory "${dir}" -f "${dir}/compose.yaml")

  [[ -f "${dir}/compose.yaml" && -f "${dir}/.env.example" ]] \
    || die "no stacks/${STACK}/compose.yaml and .env.example under $(pwd -P) — run this from the converge checkout"

  if ! cmp -s "${dir}/.env.example" "${dir}/.env"; then
    info "writing stacks/${STACK}/.env from .env.example"
    cp -f "${dir}/.env.example" "${dir}/.env.new"
    mv -f "${dir}/.env.new" "${dir}/.env"
  fi

  info "building cdrip"
  "${compose[@]}" --profile cd build cdrip

  if docker ps -a --filter "label=com.docker.compose.project=${PROJECT}" \
       --filter "label=com.docker.compose.oneoff=False" \
       --format '{{.Label "com.docker.compose.project.working_dir"}}' \
     | grep -vxF -- "${dir}" | grep . >/dev/null; then
    info "containers of ${PROJECT} were created from another directory — recreating them from ${dir}"
    recreate=(--force-recreate)
  fi

  info "starting ${STACK}"
  "${compose[@]}" up -d --remove-orphans "${recreate[@]}"

  ./scripts/record-applied.sh "${STACK}"
}

self_test() {
  local fail=0 T here
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  T="$(cd "$(mktemp -d)" && pwd -P)"
  # shellcheck disable=SC2064  # T is fixed now and is what must be removed
  trap "rm -rf '${T}'" EXIT
  check() {
    if [[ "$2" == "$3" ]]; then printf '\033[0;32m  PASS\033[0m %s\n' "$1"
    else printf '\033[0;31m  FAIL\033[0m %s\n       got      %s\n       expected %s\n' "$1" "$2" "$3"; fail=1; fi
  }
  # docker, as far as this script can tell: every call logged, `ps` answering
  # with the working directories in ${T}/wd, one per container.
  mkdir "${T}/bin"
  cat > "${T}/bin/docker" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> '${T}/docker.log'
[[ "\$1" == ps && -f '${T}/wd' ]] && cat '${T}/wd'
[[ -e '${T}/docker-fails' && "\$1" == compose ]] && exit 1
exit 0
EOF
  chmod +x "${T}/bin/docker"
  git -C "${T}" init -q -b main repo 2>/dev/null || git -C "${T}" init -q repo
  mkdir -p "${T}/repo/scripts" "${T}/repo/stacks/media"
  cp "${here}/smaug-up.sh" "${here}/record-applied.sh" "${here}/deploy-lock.sh" "${T}/repo/scripts/"
  printf 'services: {}\n' > "${T}/repo/stacks/media/compose.yaml"
  printf 'A=1\n' > "${T}/repo/stacks/media/.env.example"
  printf '.env\n' > "${T}/repo/.gitignore"
  git -C "${T}/repo" add -A
  git -C "${T}/repo" -c user.name=t -c user.email=t@t.invalid commit -q --no-gpg-sign -m fixture
  dir="${T}/repo/stacks/media"
  up() {
    : > "${T}/docker.log"
    set +e
    (cd "${T}/repo" && PATH="${T}/bin:${PATH}" TEXTFILE_DIR="${T}/none" env -u HOMELAB_DEPLOY_LOCK_HELD \
       ./scripts/smaug-up.sh >/dev/null 2>&1)
    RC=$?
    set -e
  }

  up
  check "deploys" "${RC}" 0
  check "  with .env copied from .env.example" "$(cat "${dir}/.env")" "A=1"
  check "  building cdrip, then starting the stack" \
    "$(grep -E ' (build|up) ' "${T}/docker.log" | sed 's/.* -f [^ ]* //')" \
    "$(printf -- '--profile cd build cdrip\nup -d --remove-orphans')"
  check "  as project media, from the checkout's directory" \
    "$(grep -c -- "--project-name media --project-directory ${dir} -f ${dir}/compose.yaml" "${T}/docker.log")" 2
  check "  and records what it applied" \
    "$(cd "${T}/repo" && ./scripts/record-applied.sh --read media)" "$(git -C "${T}/repo" rev-parse HEAD)"
  check "  without dirtying the tree" "$(git -C "${T}/repo" status --porcelain)" ""

  printf '%s\n' "${dir}" "/mnt/erebor/apps/stack" > "${T}/wd"
  up
  check "recreates containers created from another directory" \
    "$(grep -c -- 'up -d --remove-orphans --force-recreate' "${T}/docker.log")" 1
  printf '%s\n' "${dir}" > "${T}/wd"
  up
  check "does not when all are this checkout's" \
    "$(grep -c -- '--force-recreate' "${T}/docker.log")" 0

  git -C "${T}/repo" -c user.name=t -c user.email=t@t.invalid commit -q --no-gpg-sign --allow-empty -m next
  : > "${T}/docker-fails"
  up
  check "a failed compose is a failed deploy" "${RC}" 1
  check "  and records nothing new" \
    "$(cd "${T}/repo" && ./scripts/record-applied.sh --read media)" "$(git -C "${T}/repo" rev-parse HEAD~1)"
  return "${fail}"
}

if [[ "${1:-}" == "--self-test" ]]; then
  self_test
  exit $?
fi
[[ $# -eq 0 ]] || die "usage: scripts/smaug-up.sh [--self-test]"

cd "$(dirname "${BASH_SOURCE[0]}")/.."
# shellcheck source=deploy-lock.sh
source ./scripts/deploy-lock.sh
DEPLOY_LOCK_CMD="smaug-up.sh"
lock_rc=0
deploy_lock_acquire "${STACK}" "${HOMELAB_DEPLOY_LOCK_WAIT:-900}" || lock_rc=$?
((lock_rc == 0)) || exit "${lock_rc}"
deploy
