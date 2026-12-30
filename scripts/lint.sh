#!/usr/bin/env bash
#
# The list of linters, in one place, for all three callers.
#
# It lived in three: the lint job in .github/workflows/ci.yml, the lint section
# of scripts/validate.sh, and the Makefile's `lint` target — and all three
# disagreed. CI ran `yamllint --strict`; the other two left warnings as
# warnings, so a warning passed `make validate` and failed the pull request that
# followed. actionlint and editorconfig-checker were GitHub Actions, which meant
# they could not be run here at all: two linters whose first and only feedback
# was a red build. That is #68.
#
# Same fix as scripts/seed-validation-env.sh — one script, every caller calls
# it. The self-check at the bottom asserts the callers really do call it,
# because one definition only helps for as long as nothing routes around it.
#
# Every linter here runs at a version this repository pins (#848). actionlint,
# editorconfig-checker, zizmor, markdownlint-cli2, shellcheck, packer and tofu
# run from images pinned in stacks/observability/compose.yaml behind the `lint`
# profile, for the same reason `archiver` and `gitleaks` are there: an image
# this repository runs must be one Dependabot bumps and `make pin-digests` can
# re-digest (#65). markdownlint-cli2 and shellcheck were the last two to move:
# they ran from `npx --yes` and the runner's apt package, so the version that
# judged a pull request was whatever npm or Ubuntu served that day.
#
# yamllint publishes no image of its own, so it runs from `pipx run --spec`,
# with the version read from scripts/requirements-lint.txt, which Dependabot's
# pip entry for /scripts bumps.
#
# ansible-lint is on the pipx side too, and not by preference. The only images of it
# on Docker Hub are third-party rebuilds without upstream's version numbers, and
# scripts/pin-digests.sh resolves Docker Hub alone, so the upstream ghcr.io image
# could not be digest-pinned here. Its version is pinned instead in
# ansible/requirements-lint.txt, which Dependabot's pip entry for /ansible bumps
# — the same "one place, and the bot edits it" rule, kept by a different file.
#
# Usage:
#   scripts/lint.sh                       every linter; an unreachable one SKIPs
#   scripts/lint.sh --require-all         an unreachable linter FAILs (CI)
#   scripts/lint.sh --skips-file <path>   append one line per skip
#   scripts/lint.sh --only a,b            only the named linters (the
#                                         run_linter names below)
#   scripts/lint.sh --also <path>         add one untracked file to the file
#                                         lists the shell and editorconfig
#                                         linters get (both list tracked files)
#
# --only is for fast feedback on one edited file
# (.claude/hooks/lint-edited.sh), never a gate: it also leaves out the
# whole-tree checks at the end (conflict markers, image metadata, fixture
# suites, callers), so a clean --only run says nothing about the tree. CI
# never passes it.
#
# --require-all is the asymmetry that matters: a local run may honestly skip a
# linter it cannot reach, CI may not, because a linter skipped there is one
# nobody will ever run.
#
# WHAT EACH LINTER LOOKS AT, AND WHY THAT IS NOT OBVIOUS
#
# Three of these decide their own file list, and none of them reads .gitignore.
# That only matters because a workstation has trees a CI checkout does not —
# rendered config, certificates, backups, and another session's git worktree
# under .claude/worktrees/, which is an entire second copy of this repository.
# A linter that walks the tree finds all of it and fails locally for a change
# that is clean, while CI stays green. Green where nothing runs and red where
# everything does is the wrong way round, and it is how a check stops being
# read.
#
# So, measured rather than assumed:
#
#   - yamllint walks `.`, so its exclusions live in .yamllint.yaml
#   - markdownlint-cli2 globs `**/*.md`, which DOES match dot directories, so
#     its exclusions live in .markdownlint-cli2.yaml
#   - shellcheck is handed a `git ls-files '*.sh'` list built below, so it sees
#     tracked scripts and nothing else
#   - ruff walks `.` but honours .gitignore, which already names every one of
#     those trees. Verified with --show-files: the tracked .py files and
#     nothing else, with worktrees present
#   - packer is handed packer/ — one directory, cannot wander
#   - tofu is handed tofu/, the same way
#   - ansible-lint is handed ansible/ and told it is the project directory, so
#     it reads ansible/requirements.yml and installs the collections into
#     ansible/.ansible/ (gitignored, and excluded from yamllint above). Its
#     rule set is ansible/.ansible-lint's profile, not the version's default
#   - actionlint reads only <repo root>/.github/workflows. Verified with
#     -verbose: it lints 2 files with a worktree present, not 4
#   - editorconfig-checker is handed a `git ls-files` list built below, so it
#     sees tracked files and nothing else
#
# The last of those is the shape to copy when this comes up again: a list built
# from git cannot drift, whereas the first two carry a list of exclusions that
# has to be extended by hand every time a new ignored directory appears.
#
# --skips-file follows seed-validation-env.sh's contract: the caller owns the
# path and its lifetime. scripts/validate.sh passes an mktemp it removes on exit
# and adds the line count to its SKIPPED counter. Without it a skip here would
# be invisible there, and validate.sh would sign off with an unqualified "all
# checks passed" over a linter that never ran.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${REPO_ROOT}" || exit 1

REQUIRE_ALL=0
SKIPS_FILE=""
ONLY=""
ALSO=""
while (($#)); do
  case "$1" in
    --require-all) REQUIRE_ALL=1 ;;
    --skips-file)  SKIPS_FILE="${2:?--skips-file needs a path}"; shift ;;
    --only)        ONLY=",${2:?--only needs a comma-separated list of linters},"; shift ;;
    --also)        ALSO="${2:?--also needs a path}"; shift ;;
    *) printf 'unknown argument: %s\n' "$1" >&2; exit 2 ;;
  esac
  shift
done

FAILED=0
SKIPPED=0
pass() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
fail() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; FAILED=1; }
skip() {
  printf '\033[0;33m  SKIP\033[0m %s\n' "$*"
  SKIPPED=$((SKIPPED + 1))
  [[ -n "${SKIPS_FILE}" ]] && printf '%s\n' "$*" >> "${SKIPS_FILE}"
  return 0
}

have() { command -v "$1" >/dev/null 2>&1; }
have_docker() { have docker && docker info >/dev/null 2>&1; }

# Resolve a linter to the command that runs it.
#
# yamllint, markdownlint-cli2 and shellcheck were all reported as "not
# installed" on a host where CI ran them successfully every push — because CI
# invokes them through `pipx run` and `npx --yes`, and validate.sh only probed
# for a globally installed binary and gave up. Two red CI runs were spent on
# defects a local run could have caught, and reported as passing instead.
#
# That fix preferred a binary on PATH and fell back to the runner CI used. #848
# turned the order round: the pinned runner comes first, everywhere. A binary
# on PATH is whatever version that machine happens to have, and on a GitHub
# runner the preinstalled yamllint and shellcheck would have outranked every
# pin. A PATH binary is now only the last resort of a local run, and is
# reported as unpinned when it is used. --require-all (CI) never takes it.
#
# Sets an array rather than returning a string to word-split: the docker forms
# embed ${REPO_ROOT}, and word-splitting a path is how that breaks on the first
# directory with a space in it.
RUNNER=()
UNPINNED=0
runner_for() {
  RUNNER=()
  UNPINNED=0
  pinned_runner_for "$1" && return 0
  if ! ((REQUIRE_ALL)) && have "$1"; then
    RUNNER=("$1")
    UNPINNED=1
    return 0
  fi
  return 1
}

# Every container below runs with --network none except tofu's. A linter reads
# files and prints, and on a fork PR the files are the author's. A linter with
# a parsing bug should then have nothing to reach. Triage of the linter images'
# CVEs had been saying "no network" while every runner had a network (#1001,
# #1013). tofu keeps one, --network bridge, because `init` fetches the
# providers that `validate` needs, and the three tofu calls share this runner.
# scripts/check_image_pins.py fails a docker run that does not state its
# --network, so a new one cannot quietly take Docker's default (#1178).
pinned_runner_for() {
  local tool="$1" img
  case "${tool}" in
    yamllint)
      # Same shape as ansible-lint below: the pin file is the only place the
      # version is written.
      if have pipx; then
        RUNNER=(pipx run --spec "$(grep -E '^yamllint==' scripts/requirements-lint.txt)" yamllint)
        return 0
      fi ;;
    markdownlint-cli2)
      # The entrypoint IS markdownlint-cli2, and with no arguments it reads its
      # globs from .markdownlint-cli2.yaml at the mount root. --user only so the
      # uid matches the checkout's owner; it writes nothing.
      if have_docker; then
        img="$(./scripts/image-for.sh markdownlint-cli2)"
        RUNNER=(docker run --rm --network none --user "$(id -u):$(id -g)" -v "${REPO_ROOT}:/workdir:ro" -w /workdir "${img}")
        return 0
      fi ;;
    shellcheck)
      # The entrypoint IS shellcheck. Handed relative paths from the caller,
      # which is why the working directory is the mount.
      if have_docker; then
        img="$(./scripts/image-for.sh shellcheck)"
        RUNNER=(docker run --rm --network none -v "${REPO_ROOT}:/mnt:ro" -w /mnt "${img}")
        return 0
      fi ;;
    ansible-lint)
      # The spec is read from the pin file rather than written here, so that
      # file stays the only place the version appears. requirements.txt goes in
      # as a constraint, so the syntax check runs on the ansible-core phoenix
      # runs, not on whichever one ansible-lint's own range would resolve to.
      #
      # pipx picks uv as its backend when it finds one, and that backend refuses
      # a -c in --pip-args: ansible-lint then failed without linting anything.
      # So there the same two pins go to the uv pipx chose, by uv's own flag.
      # A pipx too old to know the variable has only the pip backend.
      if have pipx; then
        local uv=""
        if [[ "$(pipx environment --value PIPX_RESOLVED_BACKEND 2>/dev/null)" == uv ]]; then
          uv="$(pipx environment --value PIPX_UV_BINARY 2>/dev/null)" || uv=""
        fi
        if [[ -n "${uv}" ]]; then
          RUNNER=("${uv}" tool run --constraints "${REPO_ROOT}/ansible/requirements.txt"
                  --from "$(grep -E '^ansible-lint==' ansible/requirements-lint.txt)" ansible-lint)
          return 0
        fi
        RUNNER=(pipx run --pip-args="-c ${REPO_ROOT}/ansible/requirements.txt"
                --spec "$(grep -E '^ansible-lint==' ansible/requirements-lint.txt)" ansible-lint)
        return 0
      fi ;;
    ruff)
      # Same route as ansible-lint, and the pin file is again the only place
      # the version appears (#853).
      if have pipx; then
        RUNNER=(pipx run --spec "$(grep -E '^ruff==' scripts/requirements-lint.txt)" ruff)
        return 0
      fi ;;
    actionlint)
      # No --user: this image's entrypoint IS actionlint and it already drops to
      # USER guest. It locates .github/workflows by walking up to the .git
      # directory, which is why the whole repository is mounted.
      if have_docker; then
        img="$(./scripts/image-for.sh actionlint)"
        RUNNER=(docker run --rm --network none -v "${REPO_ROOT}:/repo" -w /repo "${img}")
        return 0
      fi ;;
    zizmor)
      # Entrypoint is zizmor. --offline is passed by the caller below, so the
      # audits that would query GitHub (and want a token) are skipped and the
      # result does not depend on the network (#839).
      if have_docker; then
        img="$(./scripts/image-for.sh zizmor)"
        RUNNER=(docker run --rm --network none -v "${REPO_ROOT}:/repo:ro" -w /repo "${img}")
        return 0
      fi ;;
    editorconfig-checker)
      # The binary is named after the image reference because this image sets
      # Cmd and not Entrypoint: anything appended would replace the binary
      # rather than be passed to it.
      #
      # No --user, deliberately: running as another uid steps outside the path
      # upstream tests, and the checker writes nothing.
      #
      # This image installs git and marks /check a safe.directory so that the
      # checker can list files itself. That is no longer relied on — the list is
      # built on the host and passed in at the call site below, for the reason
      # recorded there. The mount is still the whole repository, because
      # .editorconfig, .editorconfig-checker.json and every file being checked
      # all have to be visible from inside it.
      if have_docker; then
        img="$(./scripts/image-for.sh editorconfig-checker)"
        RUNNER=(docker run --rm --network none -v "${REPO_ROOT}:/check" -w /check "${img}" editorconfig-checker)
        return 0
      fi ;;
    packer)
      # The entrypoint IS packer. --user so that `fmt` on a workstation could
      # never leave a root-owned file behind, although -check writes nothing.
      # Neither call below needs a plugin or a Proxmox: `fmt` is pure syntax,
      # and `validate -syntax-only` stops before plugins are loaded (ADR-0074).
      if have_docker; then
        img="$(./scripts/image-for.sh packer)"
        RUNNER=(docker run --rm --network none --user "$(id -u):$(id -g)" -e HOME=/tmp -v "${REPO_ROOT}:/repo" -w /repo "${img}")
        return 0
      fi ;;
    tofu)
      # Same shape as packer, but on --network bridge: `init` below downloads the
      # providers. The entrypoint IS tofu, and --user so that the provider cache
      # `init` writes under tofu/.terraform/ (gitignored) is not root-owned on a
      # workstation. That cache outlives the run, so the linters that walk the
      # tree exclude it (.markdownlint-cli2.yaml, .yamllint.yaml).
      # In a Claude Code cloud VM, outbound HTTPS goes through a proxy whose CA
      # the image does not trust (x509: unknown authority on the registry), so
      # hand the container the host's bundle. Only there: a workstation's
      # SSL_CERT_FILE could be a partial bundle, and nothing there needs this.
      if have_docker; then
        img="$(./scripts/image-for.sh tofu)"
        local ca=()
        if [[ "${CLAUDE_CODE_REMOTE:-}" == true && -r "${SSL_CERT_FILE:-}" ]]; then
          ca=(-e SSL_CERT_FILE=/etc/ssl/host-ca.crt -v "${SSL_CERT_FILE}:/etc/ssl/host-ca.crt:ro")
        fi
        RUNNER=(docker run --network bridge --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -e TF_IN_AUTOMATION=1 ${ca[@]+"${ca[@]}"} -v "${REPO_ROOT}:/repo" -w /repo "${img}")
        return 0
      fi ;;
  esac
  return 1
}

# "markdownlint-cli2 unavailable" with no hint sends the reader to a search
# engine. Say what to install.
hint_for() {
  case "$1" in
    yamllint|ansible-lint|ruff) printf 'install pipx' ;;
    *)                          printf 'needs a docker daemon' ;;
  esac
}

run_linter() {
  local tool="$1"; shift
  [[ -z "${ONLY}" || "${ONLY}" == *",${tool},"* ]] || return 0
  if ! runner_for "${tool}"; then
    if ((REQUIRE_ALL)); then
      fail "${tool} is unreachable, and this run requires every linter"
    else
      skip "${tool} unavailable ($(hint_for "${tool}"))"
    fi
    return 0
  fi
  # Output is captured and printed only on failure, rather than validate.sh's
  # run-quietly-then-re-run-verbosely pattern: two of these pull an image, and
  # paying that twice just to see the message is a poor trade.
  local out rc=0
  out="$("${RUNNER[@]}" "$@" 2>&1)" || rc=$?
  # LINT_FAIL_ON: a pattern that fails a run exiting 0. For a tool that only
  # warns about the one thing it was invoked to refuse; see tofu init below.
  if ((rc == 0)) && [[ -n "${LINT_FAIL_ON:-}" ]] && grep -qF -- "${LINT_FAIL_ON}" <<<"${out}"; then
    rc=1
  fi
  if ((rc == 0)); then
    if ((UNPINNED)); then
      pass "${tool} (a local binary, NOT the pinned version: $(hint_for "${tool}") to run that)"
    else
      pass "${tool}"
    fi
  else
    printf '%s\n' "${out}"
    fail "${tool}"
  fi
}

# ---------------------------------------------------------------------------
# The list. This is the only copy of it.
# ---------------------------------------------------------------------------
# --strict is the point of the exercise: without it yamllint exits 0 on a
# warning, which is how a clean `make validate` and a red CI run came to
# describe the same tree (#68).
run_linter yamllint --strict .
# No arguments: the globs live in .markdownlint-cli2.yaml.
run_linter markdownlint-cli2
# Every tracked shell script, not just scripts/*.sh: the packer installers,
# the gvm netns helper and the sensitive stack's smoke tests were never linted.
# Listed on the host for the reason editorconfig-checker's list is (below), so
# a worktree or a gitignored tree cannot change what it sees. A directory with a
# VENDORED marker is upstream code pinned by sha256 and checked by its
# vendor-*.sh --check; linting it would fail on code this repository must not
# edit. Only a tracked marker counts: an untracked VENDORED file in a working
# copy would otherwise drop a tracked script here and not in CI. An empty list
# is a failure, not a pass.
#
# --also: a file a session has just written and not yet added to git. The two
# linters that are handed `git ls-files` lists would otherwise never see it
# (.claude/hooks/lint-edited.sh). Only an existing file inside the repository
# that git does not track is added; anything else is ignored.
also_untracked=0
if [[ -n "${ALSO}" && -f "${ALSO}" && "${ALSO}" != /* && "${ALSO}" != ../* ]] \
   && have git && ! git ls-files --error-unmatch -- "${ALSO}" >/dev/null 2>&1; then
  also_untracked=1
fi

sh_files=()
if have git; then
  declare -A vendored=()
  while IFS= read -r -d '' f; do
    vendored["$(dirname "${f}")"]=1
  done < <(git ls-files -z -- 'VENDORED' '*/VENDORED')
  while IFS= read -r -d '' f; do
    [[ -e "${f}" ]] || continue
    [[ -n "${vendored["$(dirname "${f}")"]:-}" ]] && continue
    sh_files+=("${f}")
  done < <(git ls-files -z -- '*.sh')
fi
((also_untracked)) && [[ "${ALSO}" == *.sh ]] && sh_files+=("${ALSO}")
if ((${#sh_files[@]})); then
  run_linter shellcheck "${sh_files[@]}"
else
  fail "shellcheck: git listed no shell scripts to check"
fi
# Two calls, one tool, as with packer: check is what the code does (#853), and
# format is how it is laid out (#938). Both read ruff.toml. --diff so a failure
# shows the fix, and `ruff format scripts/` applies it.
run_linter ruff check .
run_linter ruff format --check --diff .
# No arguments: actionlint finds the workflows from the repository root.
run_linter actionlint
run_linter zizmor --offline .github/workflows
# packer/ (ADR-0074). Two calls, one tool: fmt is the layout, validate is
# whether the HCL means anything. A real build is proved on phoenix, not here.
run_linter packer fmt -check -diff -recursive packer/
run_linter packer validate -syntax-only packer/
# tofu/ (ADR-0076). Unlike packer, validate needs the providers' schemas, so
# init runs first and downloads them: -backend=false so no state and no
# passphrase is involved, and -lockfile=readonly so a provider that does not
# match the committed .terraform.lock.hcl fails here instead of being quietly
# re-pinned. Whether the state is encrypted is not a lint question; that is
# scripts/check-tofu-state-encryption.sh --self-test, in self-tests.sh.
#
# -lockfile=readonly does not fail on a lock that disagrees with versions.tf: it
# prints "Changes to the provider selections were detected, but not saved" and
# exits 0. Dependabot's first provider bump (#961) left the lock that way, with
# constraints still on the old version and one zh: hash missing, and merged
# green. So that warning is a failure here. The fix for a red bump is
# `tofu -chdir=tofu init -upgrade -backend=false`, committed onto its PR.
run_linter tofu fmt -check -diff -recursive tofu/
LINT_FAIL_ON='Changes to the provider selections were detected' \
  run_linter tofu -chdir=tofu init -backend=false -input=false -lockfile=readonly
run_linter tofu -chdir=tofu validate
# ansible/ (ADR-0077). Includes ansible-playbook's own syntax check, which needs
# the pinned collections — hence --project-dir, which makes ansible-lint install
# ansible/requirements.yml before it looks. Proved against the guests on
# phoenix, not here: CI has no route to VLAN 30.
#
# Galaxy fallback. ansible-lint fetches those collections from
# galaxy.ansible.com, so a Galaxy outage reds every pull request's Lint, whatever
# it changes: on 2026-12-27 Galaxy answered 503 for hours and held three pull
# requests that touched no Ansible. So the collections go into the directory
# ansible-lint installs into before it runs, from Galaxy when it answers and
# otherwise from each collection's own GitHub repository at the tag that names
# the pinned version, with nothing else fetched (--no-deps: the three pins are
# the whole set). ansible-lint then finds every pin satisfied and asks Galaxy
# nothing. The fallback is checked: each collection must report exactly the
# version ansible/requirements.yml pins, or the fallback fails and so does Lint.
# A tag can be moved where a Galaxy release cannot be republished, which is why
# Galaxy is tried first and the fallback says, every time, that it ran.
ansible_collections_prefetch() {
  [[ -z "${ONLY}" || "${ONLY}" == *",ansible-lint,"* ]] || return 0
  have pipx || return 0
  local dest=ansible/.ansible/collections spec pins name ver got
  spec="$(grep -E '^ansible-core==' ansible/requirements.txt)" || return 0
  # No --pip-args, so this one runs on either pipx backend as it is.
  local galaxy=(pipx run --spec "${spec}" ansible-galaxy collection)
  if "${galaxy[@]}" install -r ansible/requirements.yml -p "${dest}" >/dev/null 2>&1; then
    return 0
  fi
  # name and version pairs, read from the pin file so it stays the only copy.
  pins="$(awk '/^[[:space:]]*- name:/ {n=$3} /^[[:space:]]*version:/ {gsub(/"/, "", $2); print n, $2}' ansible/requirements.yml)"
  [[ -n "${pins}" ]] || { fail "Galaxy fallback: read no pins from ansible/requirements.yml"; return 0; }
  while read -r name ver; do
    if ! "${galaxy[@]}" install --no-deps --force -p "${dest}" \
        "git+https://github.com/ansible-collections/${name}.git,${ver}" >/dev/null 2>&1; then
      fail "Galaxy fallback: ${name} ${ver} did not install from GitHub"
      return 0
    fi
    got="$(sed -n 's/.*"version": *"\([^"]*\)".*/\1/p' \
      "${dest}/ansible_collections/${name%%.*}/${name#*.}/MANIFEST.json" 2>/dev/null | head -n 1)"
    if [[ "${got}" != "${ver}" ]]; then
      fail "Galaxy fallback: ${name} from GitHub reports ${got:-no version}, not ${ver}"
      return 0
    fi
  done <<<"${pins}"
  pass "Galaxy did not answer: the pinned collections came from their GitHub tags instead"
}
ansible_collections_prefetch
run_linter ansible-lint --project-dir ansible ansible/
# The file list is built here rather than left to the checker, which is the one
# linter in this list that decides for itself what to look at.
#
# Given no arguments it lists files with `git ls-files`, and inside the
# container that call fails silently. A git worktree's .git is a *file* holding
# a path to a gitdir outside the bind mount, so git answers "not a git
# repository" and the checker falls back to walking the filesystem — picking up
# the gitignored backups/, certificates/, .venv/ and .rendered/ trees that exist
# on a workstation and not in a CI checkout. `make validate` then failed on the
# deploy host, where `make up` had rendered the Alertmanager URLs, and passed in
# CI, which never renders. Green where nothing runs and red where everything
# does is the wrong way round, and a validate that is red for a reason the
# operator learns to dismiss is worse than one that does not run.
#
# Listing on the host fixes every caller at once: the host's git resolves a
# worktree, and the checker is handed the same tracked files whether it runs
# from the image or from a local binary. Nothing can substitute a different set
# without saying so. -z because a tracked path may contain a space, and the
# existence test because a tracked file deleted from the working tree makes the
# checker panic with a Go stack trace instead of reporting anything.
ec_files=()
if have git; then
  while IFS= read -r -d '' f; do
    [[ -e "${f}" ]] && ec_files+=("${f}")
  done < <(git ls-files -z)
fi
((also_untracked)) && ec_files+=("${ALSO}")
if ((${#ec_files[@]})); then
  run_linter editorconfig-checker "${ec_files[@]}"
else
  # Not a skip: a skip says the linter could not be reached. This says it could,
  # and there is no trustworthy answer to what it should check — which is the
  # state the checker used to paper over by walking the tree.
  fail "editorconfig-checker: git listed no files to check"
fi

# Merge-conflict markers. Two reached main in two days, both in
# docs/changelog.md, which check_docs.py does not read (#1524's, removed by
# #1535; #1544's). Both were the base line of a zdiff3 hunk, `||||||| <sha>`: a
# resolution that removes <<<<<<<, ======= and >>>>>>> and keeps the middle
# section ships it. No linter above looks for these.
#
# git grep on the host, so it reads tracked files only, for the reason
# editorconfig-checker's list is built here, and it needs no image or pipx: it
# can never be the check that skips. A marker is the seven characters at the
# start of a line followed by a space (git writes the branch or sha there) or by
# nothing. ======= is not matched: alone on a line it is also a Markdown setext
# underline, and a hunk cannot be resolved halfway without leaving one of the
# other three behind.
#
# --text, not -I: -I goes by attributes as well as content, so it also skips a
# text file that .gitattributes marks binary or -diff (snmp-exporter/snmp.yaml
# was, until 2026-12). The only binaries tracked are PNGs; one matching would
# fail loudly, where -I fails silently. git grep exits 1 for no match and above 1 for
# an error, which must not read as a pass.
# A --only run stops before the whole-tree checks (see Usage); the matching fi
# is after the callers' self-check.
if [[ -z "${ONLY}" ]]; then
if have git; then
  grep_rc=0
  markers="$(git grep -n --text -E '^(<<<<<<<|\|\|\|\|\|\|\||>>>>>>>)( |$)')" || grep_rc=$?
  if ((grep_rc > 1)); then
    fail "merge-conflict markers: git grep failed (exit ${grep_rc})"
  elif [[ -n "${markers}" ]]; then
    printf '%s\n' "${markers}" | sed 's/^/        /'
    fail "merge-conflict markers in tracked files"
  else
    pass "no merge-conflict markers"
  fi
else
  fail "merge-conflict markers: git is not available to list the files"
fi

# Image metadata. The repository is public, and an image can carry more than
# it shows: EXIF GPS and serials in a photo, a draw.io diagram's whole source
# in a PNG text chunk, or megabytes appended after IEND. Two tracked PNGs had
# the last two until 2026-11-29. scripts/check_image_metadata.py allows only
# the chunks a renderer needs; its header has the list and why. Standard
# library only, so it needs no image or pipx, and only python3 can make it
# skip.
if have python3; then
  if image_out="$(python3 scripts/check_image_metadata.py 2>&1)"; then
    pass "no tracked image carries metadata"
  else
    printf '%s\n' "${image_out}" | sed 's/^/        /'
    fail "a tracked image carries metadata"
  fi
elif ((REQUIRE_ALL)); then
  fail "image metadata: python3 is unreachable, and this run requires every linter"
else
  skip "image metadata unchecked (needs python3)"
fi

# Every checker has a fixture suite, or an entry saying why not. A checker
# never shown a bad input has not been shown to fail, and self-tests.sh treats
# a checker with no suite as nothing to run. scripts/check_negative_fixtures.sh
# says why the exemptions are a list that only shrinks. Bash and git only, so
# nothing makes it skip.
if nf_out="$(./scripts/check_negative_fixtures.sh 2>&1)"; then
  pass "every checker has a fixture suite or a stated exemption"
else
  printf '%s\n' "${nf_out}" | sed 's/^/        /'
  fail "a checker has no fixture suite and no stated exemption"
fi

# ---------------------------------------------------------------------------
# Self-check: the three callers must actually be callers
# ---------------------------------------------------------------------------
# One list only removes the drift for as long as nothing routes around it, and
# routing around it is easy and looks perfectly reasonable: adding
# `- name: mylinter` / `run: npx mylinter` to the lint job is precisely how the
# five-step list this replaced came to exist. So the lint job may contain a
# checkout and this script and nothing else, the Makefile target may contain
# this script and nothing else, and validate.sh must call it.
# seed-validation-env.sh asserts against compose.yaml for the same reason; this
# asserts against its callers.
#
# Three greps rather than a Python checker: this must never become the check
# that skips because python3 is missing, and asserting the *absence* of anything
# but one exact line needs no YAML semantics. If it ever needs them, promote it
# to scripts/check_lint_callers.py.
callers_ok=1

job="$(awk '/^  lint:/ {i=1; next} i && /^  [^[:space:]]/ {i=0} i' \
       .github/workflows/ci.yml)"
if [[ -z "${job}" ]]; then
  fail "no lint job in .github/workflows/ci.yml — CI is not running these linters"
  callers_ok=0
else
  stray="$(printf '%s\n' "${job}" \
    | grep -E '^[[:space:]]*(-[[:space:]]*)?(run|uses):' \
    | grep -vE '^[[:space:]]*-[[:space:]]*uses:[[:space:]]*actions/checkout@' \
    | grep -vE '^[[:space:]]*run:[[:space:]]*\./scripts/lint\.sh --require-all[[:space:]]*$' \
    || true)"
  if [[ -n "${stray}" ]]; then
    fail "ci.yml's lint job runs something this script does not know about:"
    printf '%s\n' "${stray}" | sed 's/^[[:space:]]*/        /'
    printf '        Add the linter to %s instead — CI has to call it.\n' \
      "${BASH_SOURCE[0]}"
    callers_ok=0
  fi
fi

recipe="$(awk '/^lint:/ {i=1; next} i && /^[^\t]/ {i=0} i' Makefile \
          | grep -v '^[[:space:]]*$' || true)"
if [[ "${recipe}" != $'\t./scripts/lint.sh' ]]; then
  fail "the Makefile's lint target does not delegate to this script:"
  printf '%s\n' "${recipe}" | sed 's/^/        /'
  callers_ok=0
fi

if ! grep -q 'scripts/lint\.sh' scripts/validate.sh; then
  fail "scripts/validate.sh does not call this script — make validate would lint nothing"
  callers_ok=0
fi

((callers_ok)) && pass "ci.yml, the Makefile and validate.sh all delegate here"
fi

# ---------------------------------------------------------------------------
# When a caller passed --skips-file it owns the summary: validate.sh folds these
# skips into its own count and prints one, and two summaries is one too many.
if [[ -z "${SKIPS_FILE}" ]]; then
  printf '\n'
  if ((FAILED)); then
    printf '\033[0;31mlint failed\033[0m\n'
  elif ((SKIPPED)); then
    printf '\033[0;32mlint passed\033[0m \033[0;33m(%d skipped — NOT run)\033[0m\n' \
      "${SKIPPED}"
  else
    printf '\033[0;32mlint passed\033[0m\n'
  fi
fi

exit "${FAILED}"
