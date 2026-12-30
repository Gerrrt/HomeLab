#!/bin/sh
#
# Hand the image's /bin/entrypoint its first admin password from a Docker
# secret. compose.yaml runs this in the image's place, in soc and in scratch.
#
# The image takes the password only as VELOCIRAPTOR_INITIAL_ADMIN_PASSWORD.
# Set in compose.yaml, that is in the container's configuration for good, and
# the socket proxy returns a container's whole environment to its client,
# Alloy. Exported here it is in this process alone, and only on a first start.
#
# It fails closed. With the variable unset, the image creates `admin` with the
# password "password", so a first start with no secret stops here instead.
#
# POSIX sh, because the image has no bash: BusyBox runs its own entrypoint too.

set -eu

config="${VELOCIRAPTOR_CONFIG_PATH:-/etc/velociraptor/server.config.yaml}"
secret=/run/secrets/velociraptor_initial_admin_password

# The image's own test for a first start. On every later one the account
# exists, and the secret is not read.
if [ ! -f "${config}" ]; then
  password=""
  if [ -r "${secret}" ]; then password="$(cat "${secret}")"; fi
  if [ -z "${password}" ]; then
    printf 'first start, but %s is missing, empty or unreadable: run make render\n' "${secret}" >&2
    exit 1
  fi
  export VELOCIRAPTOR_INITIAL_ADMIN_PASSWORD="${password}"
fi

# The image's own CMD.
exec /bin/sh /bin/entrypoint
