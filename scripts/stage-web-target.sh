#!/usr/bin/env bash
#
# Stage OWASP crAPI and Juice Shop onto nidhogg, the range's web and API
# target, which has no route to fetch them itself (#2414, ADR-0226 item 3,
# docs/runbooks/build-nidhogg.md).
#
# WHY FROM PHOENIX. nidhogg sits on gandalf's vmbr1 alone, from its first
# boot (ADR-0014, ADR-0017). phoenix has the internet and runs the same
# Ubuntu release as template 901. It reaches the guest with `ssh -J` through
# ragnarok: a channel ragnarok's sshd opens, not a packet it forwards, so
# ragnarok's forwarding stays off.
#
# NO DOCKER HERE OR ON RAGNAROK. Installing Docker turns IP forwarding on
# (build-the-playground.md §5). skopeo copies images with no daemon, and
# nothing vulnerable ever runs on phoenix: each image is a tar that passes
# through a scratch directory.
#
# THE PINS. The images are range/web-target/compose.yaml's, by digest. The
# compose file they run under is upstream's own, at the v1.1.6 commit below,
# refused if its SHA-256 differs. A target is never patched
# (build-the-playground.md §6), so nothing watches either for a newer release.
#
# PACKAGES. apt works out on phoenix what the guest lacks, from the guest's
# own dpkg status but with phoenix's keyring and Ubuntu's archive, so nothing
# the guest says decides what is trusted.
#
# Safe to rerun. Run it on a pristine guest only: after an exercise, revert to
# `clean` first.
#
# Usage (on phoenix, with skopeo installed):
#   scripts/stage-web-target.sh
set -euo pipefail

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
info() { printf '\033[0;34m--\033[0m %s\n' "$*"; }
ok() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }

ADDR=172.30.30.105
JUMP="${JUMP:-kali@10.0.30.32}"
GUEST="gerrrt@${ADDR}"

CRAPI_COMMIT=700f03d12a392d9e408260b4beae72ed02a4a1a4
COMPOSE_SHA256=dbcc43442d2c2a4cc572f232a714d522f0b9433cf69e8cc854e4c2e07c6b013f
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PINS="${REPO_ROOT}/range/web-target/compose.yaml"
SERVICES=(crapi-identity crapi-community crapi-workshop crapi-chatbot crapi-web api.mypremiumdealership.com
  mailhog postgresdb mongodb chromadb juice-shop)

for tool in skopeo curl sha256sum apt-get dpkg-query ssh tar; do
  command -v "${tool}" >/dev/null || die "${tool} is required"
done

# The host key is checked against the one the runbook reads through gandalf,
# so a wrong or missing known_hosts line stops here and asks nothing. No
# multiplexing: an open master connection would skip that check, the failure
# finish-attack-vm.sh met on phoenix.
guest() {
  ssh -J "${JUMP}" -o BatchMode=yes -o StrictHostKeyChecking=yes \
    -o ControlMaster=no -o ControlPath=none "${GUEST}" "$@"
}

work=$(mktemp -d /var/tmp/stage-web-target.XXXXXX)
trap 'rm -rf "${work}"' EXIT

info "the guest, and its isolation"
guest true || die "${GUEST} does not answer through ${JUMP} (build-nidhogg.md §3)"
routes=$(guest 'ip -4 route show default; ip -6 route show default')
[[ -z "${routes}" ]] || die "the guest has a default route, so it is not isolated: ${routes}"
ok "${ADDR} answers and has no default route"

info "the packages it lacks"
apt="${work}/apt"
mkdir -p "${apt}"/etc/apt/{apt.conf.d,preferences.d,sources.list.d} "${apt}"/state/lists/partial "${apt}"/cache/archives/partial
guest 'cat /var/lib/dpkg/status' > "${apt}/status"
# shellcheck disable=SC2016 # the guest expands it
codename=$(guest '. /etc/os-release && printf %s "$VERSION_CODENAME"')
[[ "${codename}" =~ ^[a-z]+$ ]] || die "the guest gave no Ubuntu codename"
cat > "${apt}/etc/apt/sources.list.d/ubuntu.sources" <<SOURCES
Types: deb
URIs: http://archive.ubuntu.com/ubuntu
Suites: ${codename} ${codename}-updates ${codename}-security
Components: main universe
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
SOURCES
apt_opts=(-o "Dir::Etc=${apt}/etc/apt" -o "Dir::State=${apt}/state" -o "Dir::State::status=${apt}/status"
  -o "Dir::Cache=${apt}/cache" -o APT::Architecture=amd64 -o APT::Architectures::=amd64 -o APT::Sandbox::User=)
apt-get "${apt_opts[@]}" -qq -o APT::Update::Error-Mode=any update
apt-get "${apt_opts[@]}" -qq -y --no-install-recommends --download-only install docker.io docker-compose-v2
shopt -s nullglob
debs=("${apt}"/cache/archives/*.deb)
if ((${#debs[@]})); then
  # shellcheck disable=SC2016 # the guest expands it
  tar -C "${apt}/cache/archives" -cf - "${debs[@]##*/}" \
    | guest 'set -e; d=$(mktemp -d); chmod 755 "$d"; tar -C "$d" -xf -; sudo DEBIAN_FRONTEND=noninteractive apt-get install -qq -y --no-install-recommends "$d"/*.deb >/dev/null; rm -rf "$d"'
fi
guest 'sudo docker compose version >/dev/null' || die "Docker did not install on the guest"
ok "${#debs[@]} packages installed"

info "the images"
stage_image() {
  local ref tagged tar
  ref="$(COMPOSE_FILE="${PINS}" "${REPO_ROOT}/scripts/image-for.sh" "$1")"
  tagged="${ref%%@*}"
  [[ "${ref}" == *@sha256:* ]] || die "$1 has no digest in ${PINS}"
  tar="${work}/$1.tar"
  # skopeo takes a tag or a digest, not both: fetch by digest, name by tag.
  skopeo copy -q --override-os linux --override-arch amd64 \
    "docker://${tagged%:*}@${ref##*@}" "docker-archive:${tar}:${tagged}"
  guest 'sudo docker load -q' < "${tar}"
  rm -f "${tar}"
}
# Three at a time. `wait -n` fails the run on the first image that fails.
running=0
for service in "${SERVICES[@]}"; do
  if ((running == 3)); then wait -n; running=$((running - 1)); fi
  stage_image "${service}" &
  running=$((running + 1))
done
while ((running)); do wait -n; running=$((running - 1)); done
ok "${#SERVICES[@]} images loaded"

info "the compose project"
mkdir "${work}/project"
curl -fsSLo "${work}/project/docker-compose.yml" \
  "https://raw.githubusercontent.com/OWASP/crAPI/${CRAPI_COMMIT}/deploy/docker/docker-compose.yml"
echo "${COMPOSE_SHA256}  ${work}/project/docker-compose.yml" | sha256sum -c --quiet - || die "crAPI's compose file is not the pinned one"
cat > "${work}/project/.env" <<ENV
LISTEN_IP=${ADDR}
ENV
# Without the digests: a loaded image carries no registry digest to match, and
# the one it was fetched by has already been checked.
sed 's/@sha256:[0-9a-f]*$//' "${PINS}" > "${work}/project/docker-compose.override.yml"
# A unit, not `restart:`, because only `compose up` honours crAPI's start
# order, and the guest is started on demand.
cat > "${work}/project/web-target.service" <<'UNIT'
[Unit]
Description=crAPI and Juice Shop, vulnerable on purpose
Requires=docker.service
After=docker.service network-online.target
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=/opt/web-target
ExecStart=/usr/bin/docker compose up -d --pull never --wait --wait-timeout 600
ExecStop=/usr/bin/docker compose stop
TimeoutStartSec=660

[Install]
WantedBy=multi-user.target
UNIT
tar -C "${work}/project" --owner=0 --group=0 -cf - . \
  | guest 'set -e; sudo mkdir -p /opt/web-target; sudo tar -C /opt/web-target --no-same-permissions -xf -
           sudo install -m 0644 /opt/web-target/web-target.service /etc/systemd/system/web-target.service
           sudo systemctl daemon-reload; sudo systemctl enable -q web-target; sudo systemctl restart web-target'
ok "every container is up, and every one with a health check is healthy"

info "reachable from ragnarok"
for port in 8888 8025 3000; do
  ssh -o BatchMode=yes -o StrictHostKeyChecking=yes -o ControlMaster=no -o ControlPath=none \
    "${JUMP}" "curl -fsS -m 10 -o /dev/null http://${ADDR}:${port}/" || die "port ${port} does not answer from ragnarok"
  ok "http://${ADDR}:${port}/"
done

info "memory, with every container running"
guest 'sudo docker stats --no-stream --format "table {{.Name}}\t{{.MemUsage}}\t{{.MemPerc}}"; free -m'
