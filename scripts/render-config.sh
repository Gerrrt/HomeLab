#!/usr/bin/env bash
#
# Decrypt secrets and render the config files that cannot take environment
# variables at runtime, and the stack's .env. Beside snmp_exporter's config,
# the original case below, it writes Alertmanager's channel files, the trust
# bundles, the SOC's Wazuh credentials and the login probe's accounts, each
# for the stacks that have them.
#
# snmp_exporter reads its config once at startup and does no variable
# expansion, so the community strings have to be substituted into a real file.
# That file is written to a gitignored .rendered/ directory and is the only
# thing the container mounts — the tracked snmp.yaml keeps its ${PLACEHOLDERS}.
#
# Usage: scripts/render-config.sh [stack]      (default: observability)

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STACK="${1:-observability}"
STACK_DIR="${REPO_ROOT}/stacks/${STACK}"
# A stack that runs on two hosts with different secrets (ADR-0213: eden's and
# fimbulwinter's BloodHound) names the second host with INSTANCE. That picks
# secrets/<instance>.sops.yaml, with its own creation_rule and host key, and
# adds stacks/<stack>/instances/<instance>.env after .env.example, so its
# tunables override the stack's. Unset, both are the stack's own, as before.
INSTANCE="${INSTANCE:-${STACK}}"
SECRETS_FILE="${REPO_ROOT}/secrets/${INSTANCE}.sops.yaml"
INSTANCE_ENV=""
if [[ "${INSTANCE}" != "${STACK}" ]]; then
  INSTANCE_ENV="${REPO_ROOT}/stacks/${STACK}/instances/${INSTANCE}.env"
fi

# shellcheck source=secrets-env.sh
source "${REPO_ROOT}/scripts/secrets-env.sh"

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
info() { printf '\033[0;34m--\033[0m %s\n' "$*"; }

[[ -d "${STACK_DIR}" ]] || die "no such stack: ${STACK_DIR}"
[[ -z "${INSTANCE_ENV}" || -f "${INSTANCE_ENV}" ]] \
  || die "INSTANCE=${INSTANCE} has no stacks/${STACK}/instances/${INSTANCE}.env: an instance is declared by that file"

# ---------------------------------------------------------------------------
# Certificates must exist before anything mounts them
#
# compose.yaml bind-mounts files out of the gitignored certificates/ at
# the repository root. Docker does not fail on a missing bind-mount source — it
# creates a DIRECTORY. So a clean clone that skipped `make certs` starts a stack
# where Prometheus has a directory where its ca_file should be and Grafana has
# directories for its cert and key, and the first symptom is a TLS error inside
# a container rather than "you skipped a step". The quick start omitted `make
# certs` for long enough that this was the documented path (#69).
#
# Same reasoning as the ${RENDER_UID:?} guards in compose.yaml: the failure is
# silent, retried forever by `restart: unless-stopped`, and reads as a fault in
# something other than the step that was missed.
#
# The list is scraped from compose.yaml rather than repeated here so the two
# cannot drift — the same trick seed-validation-env.sh uses for the ${VAR:?}
# guards. Anchored on the mount-list item, short form (`- ../../certificates/
# x.pem:...`) or long form (`source: ../../certificates/x.pem`), not on the path
# fragment: two comments in compose.yaml contain the string "certificates/" and
# a looser pattern reports them as missing files. That exact mistake is recorded in the
# alertmanager url_file cross-check below, where a bare `secrets/[a-z_]+`
# matched this script's own header comment.
# ---------------------------------------------------------------------------
absent=()
clobbered=()
while read -r cert; do
  [[ -n "${cert}" ]] || continue
  [[ -f "${REPO_ROOT}/${cert}" && -s "${REPO_ROOT}/${cert}" ]] && continue
  # Split by kind, because the two need different fixes. -f is what separates
  # them: it is false for a directory where -e and -s are both true. gen-certs.sh
  # guards on -s, so against a Docker-created directory it reports "already
  # exists — pass --force" and --force does not help either. Telling someone to
  # run `make certs` without saying to remove the directories first walks them
  # straight into that.
  if [[ -d "${REPO_ROOT}/${cert}" ]]; then
    clobbered+=("${cert}")
  else
    absent+=("${cert}")
  fi
done < <(grep -oE '^[[:space:]]*(-|source:)[[:space:]]*\.\./\.\./certificates/[^:[:space:]]+' \
           "${STACK_DIR}/compose.yaml" 2>/dev/null \
         | sed 's|^[^.]*\.\./\.\./||' | sort -u)
# Reported with die's multi-line form rather than a heredoc: the repo's
# .editorconfig rejects tabs, and <<- strips only tabs. gen-certs.sh already
# reports its clobber guards this way.
if ((${#clobbered[@]})); then
  die "these are directories, not certificates:
$(printf '  %s\n' "${clobbered[@]}")

Docker creates a directory when a bind-mount source does not exist, so this is
what \`make up\` leaves behind when the certificates were never generated. They
have to be removed before the certificates can be issued: gen-certs.sh tests for
an existing certificate with -s, which is true of a directory, so it would
report \"already exists\" and refuse — and --force would not help either.

  rmdir ${clobbered[*]}

Then issue them — see docs/runbooks/generate-certificates.md."
fi

# The fix depends on which stack, because the estate's CA is issued HERE and
# every other stack's certificates arrive from somewhere else. One message
# naming `make certs ARGS=--ca` for all of them is how a second — or, on
# trinity, a third — certificate authority gets minted by someone following
# the error text (build-the-lab-guest.md §5 carries the warning; this is the
# message it warns about).
if ((${#absent[@]})); then
  case "${STACK}" in
    sensitive)
      die "compose.yaml mounts these certificates, which are missing or empty:
$(printf '  %s\n' "${absent[@]}")

Caddy verifies step-ca's ACME directory against the tier's own root (ADR-0037).
That file is written on this host from the bundle minted on the monitoring
host — do NOT run \`make certs ARGS=--ca\` here, which would mint a CA nothing
trusts:

  make tier-ca ARGS=\"--install certificates/tier-ca-bundle.tar\"

Full procedure in docs/runbooks/build-the-tier-ca.md." ;;
    observability)
      die "compose.yaml mounts these certificates, which are missing or empty:
$(printf '  %s\n' "${absent[@]}")

Grafana serves https from the leaf and Prometheus verifies it with the CA, so
the stack cannot start without them.

If ca.pem is listed and this is a REBUILT host, the CA already exists: restore
it from the offline medium (docs/runbooks/back-up-the-ca-key.md, \"Restoring on
a rebuilt host\") and do NOT run \`make certs ARGS=--ca\`, which mints a second
CA no client trusts. Only a first-ever build creates it:

  make certs ARGS=--ca

Then issue each leaf listed above:

  make certs ARGS=\"--host grafana.matrix.elysium --ip 10.0.99.20 --dns grafana\"
  make certs ARGS=\"--host speedtest.matrix.elysium --ip 10.0.99.20 --dns speedtest-tracker\"
  make certs ARGS=\"--host prometheus.matrix.elysium --ip 10.0.99.20 --dns caddy\"
  make certs ARGS=\"--host syslog.matrix.elysium --ip 10.0.99.20\"
  make certs ARGS=\"--host morpheus.matrix.elysium --ip 10.0.99.1 --client\"

The speedtest leaf serves speedtest-tracker's UI (#914), the prometheus leaf
the ingest proxy on 9090 and 3100 (#764), and the syslog leaf Alloy's TLS
syslog listener, which accepts only morpheus's client certificate (#1049,
docs/runbooks/ship-firewall-logs.md §1).

Full procedure in docs/runbooks/generate-certificates.md.

tier-ca.pem is different: it is the sensitive tier's root, which Alertmanager
and the blackbox exporter verify ntfy.matrix.elysium against (#136). It is
written on this host by \`make tier-ca ARGS=--mint\`, the step that minted it —
never by \`make certs\` (docs/runbooks/build-the-tier-ca.md)." ;;
    *)
      die "compose.yaml mounts these certificates, which are missing or empty:
$(printf '  %s\n' "${absent[@]}")

This stack's certificates are issued on the monitoring host and copied here —
do NOT run \`make certs ARGS=--ca\` on this host, which would mint a second CA.
See the stack's README and docs/runbooks/generate-certificates.md." ;;
  esac
fi
unset absent clobbered cert

# ---------------------------------------------------------------------------
# Runtime directories a service writes into must exist before compose runs
#
# The other half of the Docker behaviour above. stacks/sensitive bind-mounts
# ./consume, where scans are dropped for Paperless-ngx to ingest, and
# ./export, where its exporter writes — directories the repository deliberately
# does not track. Docker creates a missing bind-mount source as root:root 755,
# so a service running as the operator's uid (Paperless runs as RENDER_UID for
# exactly this reason) finds a directory it cannot write, and the first symptom
# is the consumer logging a permission error on a file it cannot delete, inside
# a container, on the first real scan. Retried forever, reads as a fault in
# something other than the step that was missed — the certificate argument,
# unchanged.
#
# Scraped from compose.yaml like the certificate list, anchored on the mount
# item, and gated on the repository's own opinion of the path: a source that
# is gitignored is a runtime directory and is created here, owned by whoever
# runs this script, which is the uid the container runs as. One that is NOT
# gitignored is a tracked path the checkout is missing, and creating a
# directory over it would hide exactly the Docker behaviour this block exists
# to pre-empt — so that dies instead. Asked with a trailing slash, because a
# directory-only pattern (`stacks/*/consume/`) cannot match a bare path that
# does not exist yet, and the whole point is that it does not exist yet.
# ---------------------------------------------------------------------------
untracked=()
while read -r src; do
  [[ -n "${src}" ]] || continue
  [[ -e "${STACK_DIR}/${src}" ]] && continue
  if git -C "${REPO_ROOT}" check-ignore -q "stacks/${STACK}/${src}/"; then
    # A gitignored source with a filename extension is a runtime FILE — written
    # by this script (the .rendered/* files) or by a compose profile (the certs
    # *.pem) before `make up` — not a directory to pre-create. Making it a
    # directory here is what broke the soc stack, the first with file bind
    # mounts: render then could not write internal_users.yml over the directory
    # it had just made. `?*.*` is "a dot that is not the first character", so a
    # dotdir like `.rendered` is still created, while `authd.pass`, `admin.pem`
    # and `internal_users.yml` are left to their producers.
    base="${src##*/}"
    if [[ "${base}" == ?*.* ]]; then
      continue
    fi
    info "creating stacks/${STACK}/${src}/ (runtime directory, gitignored)"
    mkdir -p "${STACK_DIR}/${src}"
  else
    untracked+=("stacks/${STACK}/${src}")
  fi
done < <(grep -oE '^[[:space:]]*-[[:space:]]*\./[^:]+:' "${STACK_DIR}/compose.yaml" 2>/dev/null \
         | sed 's|^[^.]*\./||; s|:$||' | sort -u)
if ((${#untracked[@]})); then
  die "compose.yaml mounts these paths, which the checkout does not have:
$(printf '  %s\n' "${untracked[@]}")

They are tracked by git, so a missing one means the checkout is incomplete —
\`git status\` will say what happened. Docker would silently create a directory
in their place, which is the failure this check exists to prevent."
fi
unset untracked src

# ---------------------------------------------------------------------------
# Trust bundles for the sensitive tier's clients of the estate's ingest proxy
#
# Glance and Home Assistant verify the proxy's leaf against the estate CA
# (#764), each through one bundle file. scripts/render-trust-bundles.sh has the
# reasoning, and why a changed bundle gets a new inode where everything else
# this script writes keeps its own. It decrypts nothing, which is why it is a
# script of its own: check_hardened_boot.sh needs the same bundle in CI.
# ---------------------------------------------------------------------------
if [[ "${STACK}" == sensitive ]]; then
  "${REPO_ROOT}/scripts/render-trust-bundles.sh" "${STACK_DIR}/.rendered" \
    | sed 's/^/-- trust bundle: /' \
    || die "could not write the trust bundles"
fi

# ---------------------------------------------------------------------------
# Decrypt. Keep the plaintext in a variable, never in a file.
#
# The decrypt-and-parse lives in scripts/secrets-env.sh because snmp-verify.sh
# needs the same values, and two copies of a hand-rolled YAML parser will
# eventually disagree about some edge case — at which point verification passes
# for a string that this script renders differently. Sourcing also drops the
# `export` this loop used to do: the secrets are read below via ${!var} in this
# process, and exporting them handed every child (mkdir, cat, grep, chmod, id)
# a copy of all four communities for no reason.
# ---------------------------------------------------------------------------
info "decrypting $(basename "${SECRETS_FILE}")"
load_secrets "${INSTANCE}"

# The two inputs whose presence decides what this stack needs. Declared here
# rather than beside the blocks that render them, because the required-key list
# below is built from whether they exist.
SNMP_SRC="${STACK_DIR}/snmp-exporter/snmp.yaml"
AM_CONFIG="${STACK_DIR}/alertmanager/alertmanager.yaml"

# ---------------------------------------------------------------------------
# What this stack requires
#
# Derived from the stack, not listed for one of them. Every render below is
# already guarded by `[[ -f ... ]]`, so the script has always coped with a
# stack that has no snmp-exporter — but this list was a flat array of all ten
# keys, which demanded four SNMP communities and four Alertmanager URLs from
# any stack at all. `make render STACK=lab` died on a lab that runs neither,
# naming secrets that stack has no use for.
#
# The Grafana half is read out of the stack's own compose.yaml: a ${VAR:?}
# guard IS the declaration that the service cannot start without it, so a
# second copy here could only ever drift from it. Same derivation
# seed-validation-env.sh uses against the same guards, for the same reason —
# and now literally the same one, scripts/compose-guards.sh, because two copies
# of a derivation described as "the same" is the drift this repository keeps
# fixing. It was grepped from the raw file here too, which read comments as
# YAML: a comment mentioning a guard sent this to SOPS for a key no stack has
# (#107).
#
# The four skipped names are the ones THIS script writes into .env further
# down — they are guarded in compose.yaml but they are not secrets, and asking
# SOPS for them would fail every render. A fifth, GLANCE_PODCAST_SHOWS, is also
# written here, reshaped from GLANCE_PODCASTS, so that source is required.
#
# When the flat array was replaced, this produced for `stacks/observability`
# the identical ten names it held, which is the property that made the change
# safe: the two Grafana keys come from its compose guards, and both
# conditionals below are true. Keys added since are required the same way.
# ---------------------------------------------------------------------------
# Command substitution rather than a process substitution feeding the loop: a
# process substitution's exit status is not the loop's, so compose-guards.sh
# failing would read here as "this stack requires nothing" and render a config
# missing every secret in it.
if ! GUARDS="$("${REPO_ROOT}/scripts/compose-guards.sh" "${STACK_DIR}/compose.yaml")"; then
  die "could not read the guards from ${STACK_DIR}/compose.yaml — see above"
fi

REQUIRED=()
while read -r var; do
  [[ -n "${var}" ]] || continue
  case "${var}" in
    RENDER_UID | RENDER_GID | LOG_READ_GID | DOCKER_GID) continue ;;
    # Guarded in compose.yaml but written by render-config.sh, reshaped
    # from GLANCE_PODCASTS: SOPS holds the source, so require that.
    GLANCE_PODCAST_SHOWS) var=GLANCE_PODCASTS ;;
  esac
  REQUIRED+=("${var}")
done <<< "${GUARDS}"

# The SNMP key names stay written out rather than derived from the
# placeholders in snmp.yaml, and that is deliberate. scripts/snmp-targets.sh
# --check asserts this array against the device inventory by grepping for each
# name on a line of its own — it is one of the five copies of the device list
# that check exists to hold together, and deriving it here would remove the
# copy rather than the drift, leaving --check asserting nothing. Keep the
# one-name-per-line shape.
#
# A device polled over SNMPv2c is one line, its community. A device moved to
# SNMPv3 (ADR-0036) is two: SNMP_AUTHPASS_<X> and SNMP_PRIVPASS_<X>, the
# passphrases its auth block in generator.yaml names. The user name is not a
# secret and is not rendered — it is a literal in generator.yaml.
if [[ -f "${SNMP_SRC}" ]]; then
  REQUIRED+=(
    SNMP_COMMUNITY_PFSENSE
    SNMP_AUTHPASS_APC
    SNMP_PRIVPASS_APC
    SNMP_AUTHPASS_ILO
    SNMP_PRIVPASS_ILO
    SNMP_AUTHPASS_NEO
    SNMP_PRIVPASS_NEO
  )
fi

# One entry per AM_CHANNELS entry below; the pairing is asserted after they are
# rendered, so a channel added there without a key here fails at deploy time.
if [[ -f "${AM_CONFIG}" ]]; then
  REQUIRED+=(
    ALERTMANAGER_WEBHOOK_URL
    ALERTMANAGER_URGENT_WEBHOOK_URL
    ALERTMANAGER_SECURITY_WEBHOOK_URL
    ALERTMANAGER_HEARTBEAT_URL
    ALERTMANAGER_URGENT_EXTERNAL_URL
    ALERTMANAGER_SECURITY_EXTERNAL_URL
    ALERTMANAGER_NTFY_TOKEN
  )
fi

# The SOC stack renders two files of its own (ADR-0030): the indexer's user
# database, which holds bcrypt hashes, and the manager's agent-enrolment
# password. Driven by the directory existing, the way SNMP_SRC and AM_CONFIG
# are above. The passwords the compose file interpolates are already in the
# list from its guards; these three are the ones that go into files instead.
#
# A stack on Wazuh 5.0 (stacks/scratch, ADR-0219) is told apart by its
# credentials/ directory: 5.0 takes its passwords as Docker secrets, one env
# file per component, rendered from the templates there, and needs neither a
# user database nor an enrolment password from us (the manager generates its
# own authd.pass). Its keys are the names in those templates.
WAZUH_DIR="${STACK_DIR}/wazuh"
WAZUH_CRED_DIR="${WAZUH_DIR}/credentials"
WAZUH5_KEYS=(
  WAZUH_INDEXER_ADMIN_PASSWORD
  WAZUH_INDEXER_KIBANASERVER_PASSWORD
  WAZUH_INDEXER_MANAGER_PASSWORD
  WAZUH_MANAGER_API_PASSWORD
  WAZUH_MANAGER_WUI_PASSWORD
)
if [[ -d "${WAZUH_CRED_DIR}" ]]; then
  REQUIRED+=("${WAZUH5_KEYS[@]}")
elif [[ -d "${WAZUH_DIR}" ]]; then
  REQUIRED+=(
    INDEXER_ADMIN_HASH
    DASHBOARD_PASSWORD_HASH
    WAZUH_REGISTRATION_PASSWORD
  )
fi

missing=()
for var in "${REQUIRED[@]}"; do
  [[ -n "${!var:-}" ]] || missing+=("${var}")
done
((${#missing[@]} == 0)) || die "missing keys in ${SECRETS_FILE}: ${missing[*]}"

# The ingest proxy's tokens (#182). Present is not enough. The Caddyfile
# compares the whole Authorization header against "Bearer <token>", so a short
# token is a guessable credential, and two equal tokens make two hosts one:
# revoking either revokes both, and the proxy's map refuses the duplicate key
# at start anyway. 32 characters is the floor, and
# `make gen-secret ARGS="--length 48 --count 4"` is what
# secrets/observability.example.yaml says to use.
ingest_tokens=()
for var in "${REQUIRED[@]}"; do
  # INGEST_TOKEN alone is a client's own copy (stacks/soc, stacks/sensor,
  # #834), held to the same floor as the proxy's.
  [[ "${var}" == INGEST_TOKEN || "${var}" == INGEST_TOKEN_* ]] || continue
  value="${!var}"
  ((${#value} >= 32)) || die "${var} in ${SECRETS_FILE} is ${#value} characters; the floor is 32 (make gen-secret ARGS=\"--length 48\")"
  for seen in "${ingest_tokens[@]}"; do
    [[ "${!seen}" != "${value}" ]] || die "${var} and ${seen} in ${SECRETS_FILE} are the same token; each client needs its own"
  done
  ingest_tokens+=("${var}")
done
unset value

# ---------------------------------------------------------------------------
# Render snmp.yaml
# ---------------------------------------------------------------------------
SNMP_OUT_DIR="${STACK_DIR}/snmp-exporter/.rendered"
if [[ -f "${SNMP_SRC}" ]]; then
  info "rendering snmp.yaml"
  mkdir -p "${SNMP_OUT_DIR}"
  chmod 700 "${SNMP_OUT_DIR}"

  # Substitution is done with bash parameter expansion rather than envsubst or
  # sed. envsubst lives in gettext-base, which is not guaranteed on a minimal
  # server install, and sed would mangle any community string containing / & or
  # a backslash. This also touches only the SNMP_* names in REQUIRED, so no
  # other ${...} sequence in 14k lines of OID definitions can be affected.
  #
  # bash 5.2 enables patsub_replacement by default, which makes an unescaped '&'
  # in the replacement expand to the matched text — so a community string
  # containing '&' would silently render as the placeholder it was meant to
  # replace. Disabling it makes the replacement literal. The redirect keeps this
  # a no-op on bash < 5.2, where the option does not exist.
  shopt -u patsub_replacement 2>/dev/null || true

  # The substitution list is derived from REQUIRED rather than repeated, so
  # adding a device means editing one list instead of two that silently drift.
  # The prefix filter is what makes that safe: a REQUIRED entry that is not an
  # SNMP credential has no ${...} placeholder in snmp.yaml, so substituting it
  # is a no-op. And a name in REQUIRED whose placeholder is misspelled in
  # snmp.yaml is still caught by the independent grep below.
  snmp_content="$(cat "${SNMP_SRC}")"
  for var in "${REQUIRED[@]}"; do
    [[ "${var}" == SNMP_* ]] || continue
    snmp_content="${snmp_content//\$\{${var}\}/${!var}}"
  done

  umask 077
  printf '%s\n' "${snmp_content}" > "${SNMP_OUT_DIR}/snmp.yaml"
  unset snmp_content
  chmod 600 "${SNMP_OUT_DIR}/snmp.yaml"

  # shellcheck disable=SC2016  # matching the literal text "${SNMP_..."
  if grep -q '\${SNMP_' "${SNMP_OUT_DIR}/snmp.yaml"; then
    die "unsubstituted placeholders remain in the rendered snmp.yaml"
  fi
fi

# ---------------------------------------------------------------------------
# Render the Alertmanager receiver URLs
#
# Alertmanager does not expand environment variables in its config. `url_file`
# is the supported mechanism, so each URL is written to a file that compose
# mounts read-only.
#
# One file per channel, driven by this list rather than three copies of the
# same four lines — the three receivers in alertmanager.yaml were three names
# for one URL until #66, and the shape that made that easy was a block written
# out once and never generalised. Adding a fourth channel is now one entry here
# plus one in REQUIRED above.
#
# The variable name is not derived from the filename (or vice versa): the
# default channel's variable predates the other two and is not
# ALERTMANAGER_DEFAULT_WEBHOOK_URL, and renaming a key in an encrypted file to
# suit a loop is a worse trade than writing the pair out.
#
# Since #136 the list carries two more URLs and one thing that is not a URL.
# The *_external_url pair is the ntfy.sh copy of the urgent and security
# channels, for a phone off the home network; ntfy_token is the bearer token
# the in-house receivers present, read through `credentials_file` rather than
# `url_file`. It is rendered by the same loop because it has the same needs —
# a 0600 file, no trailing newline — and the cross-check below reads both keys.
# ---------------------------------------------------------------------------
AM_CHANNELS=(
  "ALERTMANAGER_WEBHOOK_URL:webhook_url"
  "ALERTMANAGER_URGENT_WEBHOOK_URL:urgent_url"
  "ALERTMANAGER_SECURITY_WEBHOOK_URL:security_url"
  "ALERTMANAGER_HEARTBEAT_URL:heartbeat_url"
  "ALERTMANAGER_URGENT_EXTERNAL_URL:urgent_external_url"
  "ALERTMANAGER_SECURITY_EXTERNAL_URL:security_external_url"
  "ALERTMANAGER_NTFY_TOKEN:ntfy_token"
)
AM_OUT_DIR="${STACK_DIR}/alertmanager/.rendered"

# The ntfy.sh copies of urgent and security (#136) get the same rendering as
# the in-house topics. ntfy.sh cannot load the repository's template file, but
# it does run inline templates: `tpl=yes` with the title, message and priority
# templates as the t, m and p query parameters, executed against the JSON body.
# They are built here from stacks/sensitive/ntfy/templates/homelab.yml on
# every render, so there is one template and not a second, hand-kept copy in
# SOPS that drifts from it. SOPS holds the bare https://ntfy.sh/<topic>; any
# query already on it is replaced. Checked on ntfy.sh itself when this was
# written: a synthetic critical rendered as the in-house copy does, priority 5
# included. The query is about 2.4 KB, well inside any URL limit that matters.
NTFY_TEMPLATE="${REPO_ROOT}/stacks/sensitive/ntfy/templates/homelab.yml"
external_query() {
  python3 - "${NTFY_TEMPLATE}" <<'PY'
import sys, urllib.parse, yaml
t = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))
missing = [k for k in ("title", "message", "priority") if not t.get(k)]
if missing:
    sys.exit(f"{sys.argv[1]} has no {', '.join(missing)}")
print(urllib.parse.urlencode(
    {"tpl": "yes", "t": t["title"], "m": t["message"], "p": t["priority"]}), end="")
PY
}

if [[ -f "${AM_CONFIG}" ]]; then
  info "rendering ${#AM_CHANNELS[@]} alertmanager receiver URL(s)"
  mkdir -p "${AM_OUT_DIR}"
  chmod 700 "${AM_OUT_DIR}"
  ext_query=""
  for channel in "${AM_CHANNELS[@]}"; do
    var="${channel%%:*}"
    file="${channel##*:}"
    value="${!var}"
    if [[ "${file}" == *_external_url ]]; then
      if [[ -z "${ext_query}" ]]; then
        [[ -f "${NTFY_TEMPLATE}" ]] \
          || die "${NTFY_TEMPLATE#"${REPO_ROOT}/"} is missing; the ntfy.sh URLs are built from it"
        ext_query="$(external_query)" \
          || die "could not build the ntfy.sh template query from ${NTFY_TEMPLATE#"${REPO_ROOT}/"}"
      fi
      value="${value%%\?*}?${ext_query}"
    fi
    # No trailing newline: Alertmanager takes the file's whole content as the
    # URL, and a newline in a URL is a delivery error rather than a warning.
    printf '%s' "${value}" > "${AM_OUT_DIR}/${file}"
    chmod 600 "${AM_OUT_DIR}/${file}"
  done
  unset channel var file value ext_query

  # Every url_file (and credentials_file) alertmanager.yaml names must be one
  # this loop just wrote. A
  # url_file that does not exist is not a config error — Alertmanager reads it
  # at notify time, so the stack starts, amtool check-config passes, and the
  # first real alert is the thing that discovers the missing file. Adding a
  # receiver and forgetting AM_CHANNELS now fails here at deploy time instead.
  while read -r wanted; do
    [[ -f "${AM_OUT_DIR}/${wanted}" ]] \
      || die "alertmanager.yaml reads ${wanted}, which nothing in AM_CHANNELS renders"
  #
  # Anchored on `url_file:` rather than on the path fragment. A bare
  # `secrets/[a-z_]+` also matched `secrets/observability.sops.yaml` in this
  # file's own header comment, and reported the header as a missing channel.
  done < <(grep -oE '(url|credentials)_file:[[:space:]]*/etc/alertmanager/secrets/[a-z_]+' \
             "${AM_CONFIG}" \
           | sed 's|.*/||' | sort -u)
fi

# ---------------------------------------------------------------------------
# Wazuh 5.0's credentials (ADR-0219)
#
# Each value is checked against 5.0's rule for supplied passwords before it is
# written, because the component checks it only at its first start, and a
# refusal there is a container that exits naming the key: 12 to 64 characters,
# only A-Z a-z 0-9 and . , _ + : @ % ^ = ~ -, with at least one of each class
# and one symbol. gen-secret's output is letters and digits only, so it has no
# symbol and fails the last of those checks: add one from the set by hand, and
# not `!`, which the BloodHound examples append and this set refuses.
#
# The files are 0644 inside a 0700 directory, and that is measured, not loose.
# Each image reads /run/secrets/wazuh-credentials as root with every capability
# dropped but CHOWN, SETGID and SETUID, so root is held to file permissions: a
# 0600 file owned by the deploying user is refused ("it has to be a regular file
# that root can read"), and a 0644 one is read. Docker mounts the file itself,
# so the 0700 directory is what keeps the host's other users out.
# ---------------------------------------------------------------------------
if [[ -d "${WAZUH_CRED_DIR}" ]]; then
  for var in "${WAZUH5_KEYS[@]}"; do
    value="${!var}"
    ((${#value} >= 12 && ${#value} <= 64)) \
      || die "${var} in ${SECRETS_FILE} is ${#value} characters; Wazuh 5.0 takes 12 to 64"
    [[ "${value}" =~ ^[A-Za-z0-9.,_+:@%^=~-]+$ ]] \
      || die "${var} in ${SECRETS_FILE} has a character Wazuh 5.0 refuses; it takes only A-Z a-z 0-9 and . , _ + : @ % ^ = ~ -"
    [[ "${value}" =~ [A-Z] && "${value}" =~ [a-z] && "${value}" =~ [0-9] && "${value}" =~ [.,_+:@%^=~-] ]] \
      || die "${var} in ${SECRETS_FILE} needs an upper-case letter, a lower-case letter, a digit and one of . , _ + : @ % ^ = ~ -"
  done
  unset value
  info "rendering the Wazuh 5.0 credentials"
  cred_out="${WAZUH_CRED_DIR}/.rendered"
  mkdir -p "${cred_out}"
  chmod 700 "${cred_out}"
  shopt -u patsub_replacement 2>/dev/null || true
  for tmpl in "${WAZUH_CRED_DIR}"/*.env; do
    content="$(grep -v '^#' "${tmpl}")"
    for var in "${WAZUH5_KEYS[@]}"; do
      content="${content//\$\{${var}\}/${!var}}"
    done
    out="${cred_out}/$(basename "${tmpl}")"
    ( umask 077; printf '%s\n' "${content}" > "${out}" )
    chmod 644 "${out}"
    # shellcheck disable=SC2016  # matching the literal text "${"
    if grep -q '\${' "${out}"; then
      die "unsubstituted placeholders remain in ${out#"${REPO_ROOT}/"}"
    fi
  done
  unset content
elif [[ -d "${WAZUH_DIR}" ]]; then
  # Render the SOC stack's two files
  #
  # internal_users.yml is the indexer's user database and carries the bcrypt
  # hash of two passwords; the tracked copy keeps ${PLACEHOLDERS} for the same
  # reason snmp.yaml does. authd.pass is what an agent presents to enrol
  # (ossec.conf: <use_password>yes) — the manager reads the first line of the
  # file, and nothing else does. Both are 0600, like everything else rendered
  # here, and the containers that mount them run as this uid: the indexer image
  # runs as 1000, so the deploying user on odin must be uid 1000 — the first
  # user Ubuntu creates — or the indexer cannot read its own user database and
  # fails its healthcheck with a permission error two layers down.
  if [[ "$(id -u)" != "1000" ]]; then
    die "rendering ${STACK} as uid $(id -u): the indexer image runs as uid 1000 and
mounts the 0600 file this writes, so it has to be rendered by uid 1000. On odin
that is the first user the installer created; run this as that user."
  fi
  info "rendering internal_users.yml and authd.pass"
  for dir in "${WAZUH_DIR}/indexer/.rendered" "${WAZUH_DIR}/manager/.rendered"; do
    mkdir -p "${dir}"
    chmod 700 "${dir}"
  done
  shopt -u patsub_replacement 2>/dev/null || true
  users_content="$(cat "${WAZUH_DIR}/indexer/internal_users.yml")"
  for var in INDEXER_ADMIN_HASH DASHBOARD_PASSWORD_HASH; do
    users_content="${users_content//\$\{${var}\}/${!var}}"
  done
  umask 077
  printf '%s\n' "${users_content}" > "${WAZUH_DIR}/indexer/.rendered/internal_users.yml"
  unset users_content
  chmod 600 "${WAZUH_DIR}/indexer/.rendered/internal_users.yml"
  # shellcheck disable=SC2016  # matching the literal text "${"
  if grep -q '\${' "${WAZUH_DIR}/indexer/.rendered/internal_users.yml"; then
    die "unsubstituted placeholders remain in the rendered internal_users.yml"
  fi
  printf '%s\n' "${WAZUH_REGISTRATION_PASSWORD}" > "${WAZUH_DIR}/manager/.rendered/authd.pass"
  chmod 600 "${WAZUH_DIR}/manager/.rendered/authd.pass"
fi

# ---------------------------------------------------------------------------
# The login probe's accounts (ADR-0163), into probe/.rendered/credentials.json.
# Optional, unlike every block above: the probe stays off (its compose profile)
# until these keys exist, and a journey whose keys are absent is skipped. So
# nothing here is REQUIRED, and a render with none of them writes no file and
# removes a stale one. JSON, not an env_file: compose interpolates `$` in an
# env_file, and a password may hold one. docs/runbooks/enable-the-login-
# journeys.md names the keys.
PROBE_DIR="${STACK_DIR}/probe"
PROBE_KEYS=(
  PROBE_IMMICH_USER
  PROBE_IMMICH_PASSWORD
  PROBE_PAPERLESS_USER
  PROBE_PAPERLESS_PASSWORD
  PROBE_HA_USER
  PROBE_HA_PASSWORD
)
if [[ -d "${PROBE_DIR}" ]]; then
  mkdir -p "${PROBE_DIR}/.rendered"
  chmod 700 "${PROBE_DIR}/.rendered"
  present=()
  for var in "${PROBE_KEYS[@]}"; do
    [[ -n "${!var:-}" ]] && present+=("${var}")
  done
  if ((${#present[@]})); then
    info "rendering the probe's credentials (${#present[@]} key(s))"
    # The values go to python3 in its environment, never on a command line.
    (
      for var in "${present[@]}"; do export "${var?}"; done
      umask 077
      # Written to a temporary file beside it and renamed over it, so the
      # running probe, which re-reads it every round, never reads half a file.
      python3 -c 'import json, os, sys
path, keys = sys.argv[1], sys.argv[2:]
tmp = f"{path}.{os.getpid()}.tmp"
with open(tmp, "w") as f:
    json.dump({k: os.environ[k] for k in keys}, f)
os.replace(tmp, path)' \
        "${PROBE_DIR}/.rendered/credentials.json" "${present[@]}"
    )
  else
    rm -f "${PROBE_DIR}/.rendered/credentials.json"
  fi
fi

# ---------------------------------------------------------------------------
# Write .env for compose interpolation
#
# Only the values compose actually interpolates are written here. The SNMP
# communities go into the rendered snmp.yaml and the receiver URLs into their
# own files under alertmanager/.rendered; copying them into .env as well would
# spread the same secret across two files for no benefit.
# ---------------------------------------------------------------------------
# The union across stacks, not a per-stack list: a name absent from this
# stack's SOPS file is simply not written (the loop below skips unset names),
# so the estate's render never sees STEPCA_PASSWORD and the sensitive tier's
# never sees the Grafana values. A new `${VAR:?}` guard in any compose.yaml
# that names a SOPS value has to be added here, or render passes and `make up`
# then dies on the unset variable — the guard and this list are two copies of
# one fact, and scripts/seed-validation-env.sh is the third.
# scripts/check_compose_vars.py holds the three together in CI: #1566 added
# WALL_HA_TOKEN's guard and stand-in but not this line, and only trinity saw it.
COMPOSE_VARS=(
  GRAFANA_ADMIN_USER
  GRAFANA_ADMIN_PASSWORD
  GRAFANA_RENDERER_TOKEN
  SPEEDTEST_APP_KEY
  INGEST_TOKEN_ORACLE
  INGEST_TOKEN_TRINITY
  INGEST_TOKEN_SARUMAN
  INGEST_TOKEN_GANDALF
  INGEST_TOKEN_READER
  INGEST_TOKEN_ODIN
  INGEST_TOKEN_PHOENIX
  INGEST_TOKEN_FENRIR
  INGEST_TOKEN_GOLEM
  INGEST_TOKEN_EDEN
  INGEST_TOKEN_GARUDA
  INGEST_TOKEN_FIMBULWINTER
  INGEST_TOKEN
  GLANCE_PROMETHEUS_TOKEN
  WALL_HA_TOKEN
  HA_PROMETHEUS_AUTHORIZATION
  HA_MEDIATV_MAC
  MQTT_HA_PASSWORD
  MQTT_RING_PASSWORD
  STEPCA_PASSWORD
  ADGUARD_ADMIN_PASSWORD_HASH
  IMMICH_DB_PASSWORD
  PAPERLESS_SECRET_KEY
  PAPERLESS_DBPASS
  PAPERLESS_ADMIN_PASSWORD
  STIRLING_ADMIN_PASSWORD
  VAULTWARDEN_ADMIN_TOKEN
  LINKDING_SUPERUSER_PASSWORD
  WEALTHFOLIO_SECRET_KEY
  WEALTHFOLIO_PASSWORD_HASH
  GLANCE_MEALIE_TOKEN
  GLANCE_MINIFLUX_FEVER_KEY
  GLANCE_GOOGLE_API_KEY
  GLANCE_TSP_SHEET_ID
  GLANCE_GITHUB_TOKEN
  GLANCE_MARKETS
  GLANCE_BOOKMARKS
  GLANCE_VIDEO_TABS
  GLANCE_REDDIT_TABS
  GLANCE_TEAMS
  GLANCE_PODCASTS
  NTFY_ALERTMANAGER_PASSWORD_HASH
  NTFY_PHONE_PASSWORD_HASH
  NTFY_ALERTMANAGER_TOKEN
  NTFY_READER_PASSWORD_HASH
  NTFY_READER_TOKEN
  NTFY_TOPIC_ALERTS
  NTFY_TOPIC_URGENT
  NTFY_TOPIC_SECURITY
  MINIFLUX_DBPASS
  MINIFLUX_ADMIN_PASSWORD
  INDEXER_PASSWORD
  DASHBOARD_PASSWORD
  API_PASSWORD
  VELOCIRAPTOR_INITIAL_ADMIN_PASSWORD
  BLOODHOUND_DB_PASSWORD
  BLOODHOUND_ADMIN_PASSWORD
  BLOODHOUND_JWT_SIGNING_KEY
)
ENV_FILE="${STACK_DIR}/.env"
info "writing $(basename "${STACK_DIR}")/.env"

# A `$` in a value has to be written as `$$`, because compose interpolates .env
# values before the container ever sees them: `$NAME` and `${NAME}` inside a
# value are expanded against the environment, and an unset name becomes the
# empty string with a warning nobody reads at `make up`. Measured 2026-09-09
# with a bcrypt hash — `$2a$14$abcDEF/ghi` arrived in the container as
# `$2a$14/ghi`, the `$abcDEF` having been looked up as a variable and found
# unset. `$$` is compose's escape for a literal `$`, and it survives both the
# unquoted and the quoted forms of a .env value. ADGUARD_ADMIN_PASSWORD_HASH
# is the first value here guaranteed to carry one; the Grafana and step-ca
# passwords are free-form and were exposed to the same mangling silently.
# gen-secret.sh's alphabet excludes `$` for a different consumer, and that is
# why nothing had noticed. VAULTWARDEN_ADMIN_TOKEN is the second such value,
# an Argon2id PHC string of five `$`-delimited fields, and #131 measured the
# same mangling independently on compose v5.5.1: written raw it reached the
# container as `=19=65540,t=3,p=4` behind five "variable is not set" warnings.
#
# patsub_replacement is disabled (again — the snmp block above does it too,
# inside a conditional this stack may not enter) so the replacement is
# literal on bash 5.2, where an unescaped `&` in it would expand to the match.
shopt -u patsub_replacement 2>/dev/null || true
env_escape() { printf '%s' "${1//\$/\$\$}"; }

# .env is restricted BEFORE a secret goes into it, not after (#849). The chmod
# at the end used to be the only one, and for the lab and sensitive stacks —
# which do not enter the SNMP or Wazuh blocks that set a umask — a first render
# left the file 0644 while it was being written. The pre-chmod covers a .env
# that already exists at 0644, which a umask cannot.
#
# Here rather than at the top of the script: the bind-mount directories created
# near the top are read by containers running as other uids, and must not be
# 0700.
# The group that owns the Docker socket on THIS host, for docker-socket-proxy,
# which runs as 65534 and reaches the socket through it (measured 2026-11-30:
# non-root, read-only, /version answered and /archive still refused). Docker's
# gid is assigned at package install, so it differs between hosts and cannot be
# a default in compose.yaml. Read before the .env is opened, so a host with no
# socket stops here rather than writing half a file.
DOCKER_GID="$(stat -c '%g' /var/run/docker.sock 2>/dev/null)" \
  || die "no Docker socket at /var/run/docker.sock, so DOCKER_GID cannot be read — is Docker installed and running?"

umask 077
: > "${ENV_FILE}"
chmod 600 "${ENV_FILE}"
{
  echo "# Generated by scripts/render-config.sh — do not edit, do not commit."
  echo "# Non-sensitive defaults come from .env.example; secrets from SOPS."
  if [[ -f "${STACK_DIR}/.env.example" ]]; then
    grep -vE '^\s*#|^\s*$' "${STACK_DIR}/.env.example" || true
  fi
  # The instance's own values come after the stack's, and compose takes the
  # last of two lines with the same key.
  if [[ -n "${INSTANCE_ENV}" ]]; then
    echo "# Instance ${INSTANCE}: stacks/${STACK}/instances/${INSTANCE}.env"
    grep -vE '^\s*#|^\s*$' "${INSTANCE_ENV}" || true
  fi

  # The rendered secrets above are 0600 and owned by whoever ran this script.
  # The two containers that mount them (alertmanager, snmp-exporter) must run as
  # that same UID or they cannot read their own config. Hardcoding 65534 here is
  # what left snmp-exporter crash-looping on "permission denied" for two weeks —
  # silently, because `restart: unless-stopped` retries forever and a container
  # that is always restarting looks alive.
  printf 'RENDER_UID=%s\n' "$(id -u)"
  printf 'RENDER_GID=%s\n' "$(id -g)"

  # Alloy labels every log and metric it produces with constants.hostname,
  # which inside a container is the CONTAINER ID unless compose sets one.
  # Left alone, `host` is a 12-character hex string that changes every time the
  # container is recreated — so it identifies nothing, and each redeploy mints a
  # new label value and therefore a new Loki stream. Observed: two values for
  # one machine after a single restart, and `sum by (host)` in the auth and
  # system alert rules grouping by something meaningless.
  #
  # Written here rather than hardcoded in compose.yaml so that config.alloy and
  # the compose file stay identical on every monitored host, which is the
  # property ADR-0003 leans on.
  printf 'ALLOY_HOSTNAME=%s\n' "$(hostname)"

  # Alloy holds no capabilities since #188, so root inside it is subject to file
  # permissions like anyone else — and /var/log/auth.log and /var/log/syslog are
  # syslog:adm 0640, owned by neither. Joining the group that owns them is what
  # keeps the auth and syslog file sources in config.alloy readable; without it
  # they fail and most of security.rules.yaml goes quiet, which is the kind of
  # silence #62 and #63 were both about.
  #
  # Derived from the file rather than hardcoded to adm's 4, because compose.yaml
  # and config.alloy are deployed identically to every monitored host and the
  # owning group is a property of the host's distribution, not of this
  # repository. Falls back to 4 only if the file is absent, which on a host with
  # no syslog is the case where the source has nothing to read anyway.
  printf 'LOG_READ_GID=%s\n' "$(stat -c '%g' /var/log/syslog 2>/dev/null || echo 4)"
  printf 'DOCKER_GID=%s\n' "${DOCKER_GID}"
  # Glance's lists (ADR-0100) are JSON, where `#` is ordinary text — a
  # bookmark called "Daily #1" — but in an UNQUOTED .env value ` #` starts a
  # comment, and compose cut such a value off there (measured on compose
  # v5, 2026-10-21). So they are written single-quoted, which compose reads
  # literally: no comment, no interpolation, and therefore no `$$` either.
  # The one thing a single-quoted value cannot hold is a single quote, which
  # secrets/sensitive.example.yaml already forbids in them; refuse one here
  # rather than write a line compose would misread.
  for var in "${COMPOSE_VARS[@]}"; do
    [[ -n "${!var:-}" ]] || continue
    case "${var}" in
      GLANCE_MARKETS | GLANCE_BOOKMARKS | GLANCE_VIDEO_TABS | GLANCE_REDDIT_TABS | GLANCE_TEAMS)
        [[ "${!var}" != *"'"* ]] \
          || die "${var} contains a single quote, which its .env line cannot carry — remove it in SOPS"
        printf "%s='%s'\n" "${var}" "${!var}"
        ;;
      GLANCE_PODCASTS)
        # Listen shows each podcast as a card of its own, so the shows stay
        # apart instead of merging into one list of episodes. Glance can only
        # substitute a value, not reshape it, so the one-feed-per-show list
        # in SOPS ({"url","title","limit"}) becomes one rss widget per show
        # here, as GLANCE_PODCAST_SHOWS, and SOPS keeps the simpler shape.
        # The value goes to python3 in its environment, never on a command
        # line.
        [[ "${!var}" != *"'"* ]] \
          || die "${var} contains a single quote, which its .env line cannot carry — remove it in SOPS"
        shows="$(GLANCE_PODCASTS="${!var}" python3 -c 'import json, os
shows = [{"type": "rss", "title": p.get("title") or "Podcast", "cache": "1h",
          "limit": int(p.get("limit") or 3), "feeds": [{"url": p["url"]}]}
         for p in json.loads(os.environ["GLANCE_PODCASTS"])]
print(json.dumps(shows, separators=(",", ":")))')" \
          || die "GLANCE_PODCASTS is not a list of {\"url\",\"title\",\"limit\"} — fix it in SOPS"
        printf "GLANCE_PODCAST_SHOWS='%s'\n" "${shows}"
        ;;
      *) printf '%s=%s\n' "${var}" "$(env_escape "${!var}")" ;;
    esac
  done
} > "${ENV_FILE}"
chmod 600 "${ENV_FILE}"

info "done — ${STACK}${INSTANCE_ENV:+ (instance ${INSTANCE})} is ready to start"
