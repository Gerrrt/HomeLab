#!/usr/bin/env bash
#
# Print the SNMP device inventory as tab-separated records:
#
#   <ip>  <auth>  <device>  <version>  <secret-key-names>
#
# `version` is the SNMP version the device's auth block declares (2 or 3), and
# the last field is the comma-joined list of sops keys that credential needs:
# one community for v2c, an authentication and a privacy passphrase for v3.
#
# The device list must live in exactly one place. It is currently spread across
# five: prometheus/targets/snmp.yaml (the real one), generator.yaml's auths:
# block, render-config.sh's REQUIRED array, secrets/observability.example.yaml,
# and the auths the generator copies into snmp.yaml. Every new tool reads it
# from here instead of adding a sixth — scripts/snmp-generate.sh derives its -e
# flags from this output, so it is a reader, not a copy — and --check asserts
# that every device in it is in the other copies. One way only: an auth block
# or a key left behind by a device removed from the inventory is not caught.
#
# The secret key names are derived, not stored: auth_pfsense -> SNMP_COMMUNITY_PFSENSE,
# and for a v3 device auth_ilo -> SNMP_AUTHPASS_ILO,SNMP_PRIVPASS_ILO. Which of
# the two shapes applies is read out of the auth block in generator.yaml, the
# file the exporter itself reads (scripts/snmp-auth.sh, ADR-0036). That is
# what lets a fifth device be added, or a device moved to v3, without editing
# snmp-verify.sh or gen-secret.sh at all.
#
# Parsed with awk rather than PyYAML for the same reason image-for.sh is: this
# has to work before python or docker are guaranteed present, and the file's
# shape is already constrained by yamllint.
#
# Usage:
#   scripts/snmp-targets.sh            print the inventory
#   scripts/snmp-targets.sh --check    assert the other copies of the list agree
#                                      and that snmp.yaml's modules are what
#                                      generator.yaml generates (see below)

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGETS="${SNMP_TARGETS_FILE:-${REPO_ROOT}/stacks/observability/prometheus/targets/snmp.yaml}"
GENERATOR="${SNMP_GENERATOR_FILE:-${REPO_ROOT}/stacks/observability/snmp-exporter/generator.yaml}"
GENERATED="${SNMP_GENERATED_FILE:-${REPO_ROOT}/stacks/observability/snmp-exporter/snmp.yaml}"
RENDER="${REPO_ROOT}/scripts/render-config.sh"
EXAMPLE="${REPO_ROOT}/secrets/observability.example.yaml"

# shellcheck source=snmp-auth.sh
source "${REPO_ROOT}/scripts/snmp-auth.sh"

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

CHECK=0
[[ "${1:-}" == "--check" ]] && CHECK=1

[[ -f "${TARGETS}" ]] || die "no such targets file: ${TARGETS}"
[[ -f "${GENERATOR}" ]] || die "no such generator file: ${GENERATOR}"

# ---------------------------------------------------------------------------
# Parse
# ---------------------------------------------------------------------------
records="$(awk '
  /^- targets:/ {
    if (ip != "") print ip "\t" auth "\t" dev
    ip = ""; auth = ""; dev = ""
    if (match($0, /[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/)) ip = substr($0, RSTART, RLENGTH)
    next
  }
  /^[[:space:]]+auth:[[:space:]]/   { auth = $2 }
  /^[[:space:]]+device:[[:space:]]/ { dev  = $2 }
  END { if (ip != "") print ip "\t" auth "\t" dev }
' "${TARGETS}")"

[[ -n "${records}" ]] || die "no SNMP targets parsed out of ${TARGETS}"

inventory=""
while IFS=$'\t' read -r ip auth dev; do
  # A record missing a field means the file's shape changed under this parser.
  # Failing here is the whole point: silently dropping a device would mean a
  # rotation that verifies green with one device never contacted.
  [[ -n "${ip}" && -n "${auth}" && -n "${dev}" ]] \
    || die "incomplete target record in ${TARGETS} (ip='${ip}' auth='${auth}' device='${dev}')"

  # snmp_auth_read dies on a block that is missing or has no usable version,
  # and snmp_auth_keys on a label no variable name can be made from — so the
  # inventory cannot be printed for a device the exporter could not poll.
  snmp_auth_read "${auth}"
  keys="$(snmp_auth_keys "${auth}")"
  inventory+="${ip}"$'\t'"${auth}"$'\t'"${dev}"$'\t'"${SNMP_AUTH_VERSION}"$'\t'"${keys}"$'\n'
done <<< "${records}"

if ((! CHECK)); then
  printf '%s' "${inventory}"
  exit 0
fi

# ---------------------------------------------------------------------------
# --check: the other copies of the list must agree
#
# Offline: no decryption, no network, no docker. Safe for CI and for
# `make validate`.
# ---------------------------------------------------------------------------
failed=0
note() { printf '\033[0;31m  mismatch\033[0m %s\n' "$*" >&2; failed=1; }

# The field an auth block must hold for a given key, and the placeholder it
# must hold there. An unset variable renders the field with nothing after it,
# which render-config.sh's placeholder grep cannot catch because there is no
# placeholder left to find. That path fails open, so it is checked here — in
# generator.yaml, and again in the generated snmp.yaml, because the generator
# copies the auths block verbatim and a hand edit to one without the other is
# a config the exporter will poll with.
field_for() {
  case "$1" in
    SNMP_COMMUNITY_*) printf 'community' ;;
    SNMP_AUTHPASS_*)  printf 'password' ;;
    SNMP_PRIVPASS_*)  printf 'priv_password' ;;
    *) die "no auth field is known for key '$1'" ;;
  esac
}

block_has() {
  # block_has <file> <auth> <field> <value>: the auth block holds exactly
  # `<field>: <value>`, and not a literal, and not another device's value.
  awk -v want="${2}:" -v field="${3}:" -v value="$4" '
    $1 == want                { inblock = 1; next }
    inblock && $1 == field    { found = ($2 == value); exit }
    inblock && /^  [^ ]/      { exit }
    inblock && /^[^[:space:]]/ { exit }
    END { exit(found ? 0 : 1) }
  ' "$1"
}

while IFS=$'\t' read -r ip auth dev version keys; do
  [[ -n "${ip}" ]] || continue

  snmp_auth_read "${auth}"
  if [[ "${version}" == "3" ]]; then
    # authPriv or nothing (ADR-0036). A v3 block that authenticates and then
    # sends the tables in clear has kept the cost of the move and given up
    # the benefit; a v3 block with no auth at all is v2c with more packets.
    [[ "${SNMP_AUTH_LEVEL}" == "authPriv" ]] \
      || note "${dev} (${ip}): ${auth} is version 3 with security_level '${SNMP_AUTH_LEVEL}'; ADR-0036 allows authPriv only"
    [[ -n "${SNMP_AUTH_USERNAME}" && "${SNMP_AUTH_USERNAME}" != "\${"* ]] \
      || note "${dev} (${ip}): ${auth} has no literal 'username:' — the USM user name is not a secret and belongs in generator.yaml"
    [[ "${SNMP_AUTH_AUTHPROTO}" =~ ^(MD5|SHA|SHA224|SHA256|SHA384|SHA512)$ ]] \
      || note "${dev} (${ip}): ${auth} has auth_protocol '${SNMP_AUTH_AUTHPROTO}'; snmp-exporter accepts MD5, SHA, SHA224, SHA256, SHA384 or SHA512"
    [[ "${SNMP_AUTH_PRIVPROTO}" =~ ^(DES|AES|AES192|AES256|AES192C|AES256C)$ ]] \
      || note "${dev} (${ip}): ${auth} has priv_protocol '${SNMP_AUTH_PRIVPROTO}'; snmp-exporter accepts DES, AES, AES192, AES192C, AES256 or AES256C"
    # A v3 block carries `community: ""` and nothing else there. The generator
    # fills every unset auth field from its defaults, and the default community
    # is `public` — so a v3 block with no community line at all comes out of
    # `make snmp-generate` as `community: public` beside the USM user, which
    # is exactly the string .gitleaks.toml's snmp-community-plaintext rule
    # exists to catch, and `make validate` goes red on the generated file. An
    # explicit empty string is marshalled with omitempty and the line is
    # dropped. Anything else here is a leftover from the v2c block, and a
    # leftover placeholder render-config.sh will demand a value for.
    [[ "${SNMP_AUTH_COMMUNITY}" == '""' || "${SNMP_AUTH_COMMUNITY}" == "''" ]] \
      || note "${dev} (${ip}): ${auth} is version 3 and its 'community:' is '${SNMP_AUTH_COMMUNITY:-<missing>}' — a v3 block carries community: \"\" (an explicit empty string), which stops the generator writing its 'public' default into snmp.yaml"
  else
    [[ -z "${SNMP_AUTH_PASSWORD}${SNMP_AUTH_PRIVPASS}" ]] \
      || note "${dev} (${ip}): ${auth} is version ${version} and carries v3 passphrase fields; either the version is wrong or the fields are leftovers"
  fi

  IFS=, read -ra key_list <<< "${keys}"
  for var in "${key_list[@]}"; do
    grep -q "^[[:space:]]*${var}$" "${RENDER}" \
      || note "${dev} (${ip}): ${var} is missing from the REQUIRED array in scripts/render-config.sh"
    grep -q "^${var}:" "${EXAMPLE}" \
      || note "${dev} (${ip}): ${var} is missing from secrets/observability.example.yaml"
    field="$(field_for "${var}")"
    block_has "${GENERATOR}" "${auth}" "${field}" "\${${var}}" \
      || note "${dev} (${ip}): generator.yaml has no '${auth}:' block with '${field}: \${${var}}'"
    if [[ -f "${GENERATED}" ]]; then
      block_has "${GENERATED}" "${auth}" "${field}" "\${${var}}" \
        || note "${dev} (${ip}): snmp.yaml has no '${auth}:' block with '${field}: \${${var}}' — generator.yaml was edited without 'make snmp-generate'"
    fi
  done
done <<< "${inventory}"

# ---------------------------------------------------------------------------
# The modules: snmp.yaml is what generator.yaml generates
#
# The auth blocks above are not the only thing the generator copies. Each
# module's walk list, lookups, ignore overrides and dynamic filters land in
# snmp.yaml too, and nothing compared those: a walk added to generator.yaml and
# committed without `make snmp-generate` passed CI, and snmp.yaml is collapsed
# as generated on GitHub (it was -diff in .gitattributes until 2026-12) and
# ignored by yamllint, so review did not see a hand edit to it either (the
# changelog records one, written without the generator).
#
# Regenerating and diffing would be the full answer, and it cannot run here:
# the generator needs the vendor MIBs scripts/snmp-mibs.sh downloads, which are
# gitignored. So this compares what can be read off both files without a MIB,
# per module:
#
#   walk     generator.yaml's walk list against snmp.yaml's walk plus get. The
#            generator turns a scalar into a GET of its .0 and keeps tables as
#            walks; an OID under another walked OID is folded into it.
#   lookups  each `source_indexes -> lookup` pair against the lookups snmp.yaml's
#            metrics carry, both ways.
#   ignore   an override with `ignore: true` names no metric in snmp.yaml.
#   filters  the dynamic filters, which the generator copies verbatim.
#
# What it cannot see is anything the MIBs decide: which metrics a walk expands
# to, their types, enum values and regex_extracts.
# ---------------------------------------------------------------------------
module_digest() {
  # module_digest generator|generated <file>: one `<module> <kind> <value>`
  # line per fact, tab-separated, in a form the two files share.
  # The quote characters ride in as variables: a \x27 escape is not portable
  # across the awks this runs under (mawk on the CI runner, BSD awk on a Mac).
  awk -v shape="$1" -v quotes="[\"']" '
    function emit(kind, value) { print mod "\t" kind "\t" value }
    function flush_filter() {
      if (f_oid != "") emit("filter", f_oid "|" f_targets "|" f_values)
      f_oid = ""; f_targets = ""; f_values = ""; f_mode = ""
    }
    function flowlist(text,   out, n, i, parts, piece) {
      sub(/^[^[]*\[/, "", text); sub(/\].*$/, "", text)
      n = split(text, parts, ",")
      out = ""
      for (i = 1; i <= n; i++) {
        piece = parts[i]; gsub(/^[[:space:]]+|[[:space:]]+$/, "", piece); gsub("^" quotes "|" quotes "$", "", piece)
        out = out (out == "" ? "" : ",") piece
      }
      return out
    }
    function item(text) {
      sub(/^[[:space:]]*-[[:space:]]*/, "", text); gsub("^" quotes "|" quotes "$", "", text)
      return text
    }
    /^[[:space:]]*#/ { next }
    { sub(/[[:space:]]+#.*$/, "") }
    /^modules:/ { inmods = 1; next }
    /^[^[:space:]]/ { flush_filter(); inmods = 0; next }
    !inmods { next }
    /^  [A-Za-z0-9_]+:[[:space:]]*$/ {
      flush_filter(); mod = $1; sub(/:$/, "", mod); section = ""; next
    }
    /^    [A-Za-z_]+:/ { flush_filter(); section = $1; sub(/:$/, "", section); next }

    shape == "generator" && section == "walk" && /^      - / { emit("walk", item($0)); next }
    shape == "generator" && section == "lookups" && /source_indexes:/ { src = flowlist($0); next }
    shape == "generator" && section == "lookups" && /^        lookup:/ { emit("lookup", src ">" $2); next }
    shape == "generator" && section == "overrides" && /^      [A-Za-z0-9_]+:[[:space:]]*$/ {
      ov = $1; sub(/:$/, "", ov); next
    }
    shape == "generator" && section == "overrides" && /^        ignore:[[:space:]]*true/ { emit("ignore", ov); next }
    shape == "generator" && section == "filters" && /^      static:/ { emit("filter", "static"); next }
    shape == "generator" && section == "filters" && /- oid:/ { flush_filter(); f_oid = $NF; next }
    shape == "generator" && section == "filters" && /targets:/ { f_mode = "t"; next }
    shape == "generator" && section == "filters" && /values:/ { f_values = flowlist($0); f_mode = ""; next }
    shape == "generator" && section == "filters" && f_mode == "t" && /^[[:space:]]+- / {
      f_targets = f_targets (f_targets == "" ? "" : ",") item($0); next
    }

    shape == "generated" && (section == "walk" || section == "get") && /^    - / {
      oid = item($0); if (section == "get") sub(/\.0$/, "", oid); emit("walk", oid); next
    }
    shape == "generated" && section == "metrics" && /^    - name:/ { emit("metric", $3); inlk = 0; next }
    shape == "generated" && section == "metrics" && /^      lookups:/ { inlk = 1; next }
    shape == "generated" && section == "metrics" && /^      [A-Za-z_]+:/ { inlk = 0; next }
    shape == "generated" && inlk && /^      - labels:/ { labels = ""; next }
    shape == "generated" && inlk && /^        - / { labels = labels (labels == "" ? "" : ",") item($0); next }
    shape == "generated" && inlk && /^        labelname:/ { emit("lookup", labels ">" $2); next }
    shape == "generated" && section == "filters" && /^    - oid:/ { flush_filter(); f_oid = $NF; next }
    shape == "generated" && section == "filters" && /^      targets:/ { f_mode = "t"; next }
    shape == "generated" && section == "filters" && /^      values:/ { f_mode = "v"; next }
    shape == "generated" && section == "filters" && /^      - / {
      if (f_mode == "t") f_targets = f_targets (f_targets == "" ? "" : ",") item($0)
      if (f_mode == "v") f_values = f_values (f_values == "" ? "" : ",") item($0)
      next
    }
    END { flush_filter() }
  ' "$2" | sort -u
}

if [[ -f "${GENERATED}" ]]; then
  regen="generator.yaml was edited without 'make snmp-generate', or snmp.yaml by hand"
  want="$(module_digest generator "${GENERATOR}")"
  have="$(module_digest generated "${GENERATED}")"
  [[ -n "${want}" && -n "${have}" ]] \
    || die "no modules parsed out of $([[ -z "${want}" ]] && printf generator.yaml || printf snmp.yaml) — the parser no longer matches the file's shape"

  # A walk OID that sits under another walked OID in the same module is folded
  # into it by the generator, so it is not expected on its own.
  want_walks="$(awk -F'\t' '$2 == "walk" { print $1 "\t" $3 }' <<< "${want}" | awk -F'\t' '
    { mod[NR] = $1; oid[NR] = $2 }
    END {
      for (i = 1; i <= NR; i++) {
        covered = 0
        for (j = 1; j <= NR; j++)
          if (i != j && mod[i] == mod[j] && index(oid[i], oid[j] ".") == 1) covered = 1
        if (!covered) print mod[i] "\twalk\t" oid[i]
      }
    }' | sort -u)"
  want_rest="$(awk -F'\t' '$2 == "lookup" || $2 == "filter"' <<< "${want}" | sort -u)"
  have_rest="$(awk -F'\t' '$2 == "walk" || $2 == "lookup" || $2 == "filter"' <<< "${have}" | sort -u)"

  while IFS=$'\t' read -r mod kind value; do
    [[ -n "${mod}" ]] && note "${mod}: generator.yaml has ${kind} '${value}' and snmp.yaml does not — ${regen}"
  done < <(comm -23 <(printf '%s\n%s\n' "${want_walks}" "${want_rest}" | sort -u) <(printf '%s\n' "${have_rest}"))
  while IFS=$'\t' read -r mod kind value; do
    [[ -n "${mod}" ]] && note "${mod}: snmp.yaml has ${kind} '${value}' and generator.yaml does not — ${regen}"
  done < <(comm -13 <(printf '%s\n%s\n' "${want_walks}" "${want_rest}" | sort -u) <(printf '%s\n' "${have_rest}"))
  while IFS=$'\t' read -r mod _ name; do
    [[ -n "${mod}" ]] || continue
    grep -qxF "${mod}"$'\t'"metric"$'\t'"${name}" <<< "${have}" \
      && note "${mod}: generator.yaml ignores '${name}' and snmp.yaml still emits it — ${regen}"
  done < <(awk -F'\t' '$2 == "ignore"' <<< "${want}")
fi

((failed == 0)) || exit 1
printf 'snmp inventory consistent (%s devices)\n' "$(printf '%s' "${inventory}" | grep -c .)"
