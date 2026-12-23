#!/usr/bin/env bash
#
# Prepare a BloodHound guest cloned from template 901: the data disk, Docker,
# age, sops, git, make and the checkout. It is build-the-bloodhound-guest.md
# §2's data disk and §3's installs, as one file, for build-fimbulwinter.md §4.
#
# WHY A FILE. Those sections are multi-line blocks, and the operator's terminal
# mangles a pasted multi-line block. A file copied to the guest and run with one
# line does not.
#
# Run it on the guest, as the deploy user, through sudo:
#
#   sudo bash prepare-bloodhound-guest.sh
#
# It is safe to run again: each step checks whether it is already done. It stops
# at the first failure and says which step it was.
#
# WHAT IT DOES NOT DO. It does not run `make secrets-init` or anything after it,
# and it never runs `make validate`, which pulls about 38 GB and filled eden's
# OS disk on 2026-11-13 (build-the-bloodhound-guest.md §3).

set -euo pipefail

DATA=/srv/bloodhound-data
LABEL=bloodhound-data
# What a new host installs. A host already set up keeps the sops it has until
# someone upgrades it: 3.9.4 and 3.13.3 read and edit each other's files, measured
# 2026-12-22. This is the one place the estate's sops version is kept:
# build-the-sensitive-tier-host.md, build-the-bloodhound-guest.md and
# build-the-analyst-workstation.md read these two lines rather than repeating them. SOPS_SHA256 is the linux.amd64 binary's
# line in the release's own sops-v<version>.checksums.txt, copied here, so a
# download is held to a hash this repository records and not to a checksum
# file fetched from the same place as the binary. That file covers the bare
# binary and not the .deb, so the binary is what is installed. Change both
# lines together. scripts/check_tool_versions.py says weekly when upstream has
# a newer release.
SOPS_VERSION=3.13.3
SOPS_SHA256=e5bec3346a873ae91d871550f3e698c1aad962aff462a080e40f25fde17fef6b
REPO_URL=https://github.com/Gerrrt/HomeLab.git

step() { printf '\n-- %s\n' "$*"; }
die() { printf 'prepare-bloodhound-guest: %s\n' "$*" >&2; exit 1; }

[[ ${EUID} -eq 0 ]] || die "run it with sudo"
OWNER="${SUDO_USER:-}"
[[ -n ${OWNER} && ${OWNER} != root ]] || die "run it with sudo from the deploy user, not as root"
OWNER_HOME="$(getent passwd "${OWNER}" | cut -d: -f6)"

step "cloud-init has finished"
cloud-init status --wait >/dev/null || die "cloud-init did not finish: cloud-init status --long"

step "the data disk at ${DATA}"
if findmnt -n "${DATA}" >/dev/null; then
  echo "already mounted"
else
  if ! blkid -L "${LABEL}" >/dev/null 2>&1; then
    # The disk with no partitions, no filesystem and no mountpoint. Both of
    # fimbulwinter's disks are 32 GB, so size cannot tell them apart; being
    # blank can.
    mapfile -t blank < <(
      lsblk -dn -o NAME,TYPE | awk '$2 == "disk" {print $1}' | while read -r d; do
        [[ $(lsblk -n -o NAME "/dev/${d}" | wc -l) -eq 1 ]] || continue
        [[ -z $(blkid -o value -s TYPE "/dev/${d}" 2>/dev/null) ]] || continue
        echo "${d}"
      done
    )
    [[ ${#blank[@]} -eq 1 ]] || die "expected one blank disk, found ${#blank[@]}: ${blank[*]:-none} (lsblk -o NAME,SIZE,TYPE,MOUNTPOINT)"
    dev="/dev/${blank[0]}"
    echo "partitioning ${dev}"
    parted -s "${dev}" mklabel gpt mkpart "${LABEL}" ext4 0% 100%
    udevadm settle
    mkfs.ext4 -q -L "${LABEL}" "${dev}1"
  fi
  uuid="$(blkid -L "${LABEL}" | xargs blkid -s UUID -o value)"
  if [[ ! -d ${DATA} ]]; then
    mkdir -p "${DATA}"
    # The guard: unmounted, nothing can be created under the mountpoint, so
    # the stack fails to start instead of filling / (build-the-soc-guest.md).
    chattr +i "${DATA}"
  fi
  grep -q "UUID=${uuid} " /etc/fstab \
    || echo "UUID=${uuid} ${DATA} ext4 defaults,nofail,x-systemd.device-timeout=30s 0 2" >> /etc/fstab
  systemctl daemon-reload
  mount "${DATA}"
fi
install -d -m 0700 -o 999 -g 999 "${DATA}/postgres"
install -d -m 0750 -o 0 -g 0 "${DATA}/work"
df -h "${DATA}"

step "Docker, git, make and age"
if command -v docker >/dev/null; then
  echo "docker already installed"
else
  apt-get update -q
  apt-get install -y -q ca-certificates curl git make age
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  codename="$(sed -n 's/^VERSION_CODENAME=//p' /etc/os-release)"
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu ${codename} stable" \
    > /etc/apt/sources.list.d/docker.list
  # Before Docker, on purpose: overlay2, so Alloy's cAdvisor can read the
  # image store (build-the-lab-guest.md §3).
  install -d -m 0755 /etc/docker
  [[ -s /etc/docker/daemon.json ]] || echo '{ "features": { "containerd-snapshotter": false } }' > /etc/docker/daemon.json
  apt-get update -q
  apt-get install -y -q docker-ce docker-ce-cli containerd.io docker-compose-plugin
fi
for p in git make age; do command -v "${p}" >/dev/null || apt-get install -y -q "${p}"; done
usermod -aG docker "${OWNER}"
driver="$(docker info --format '{{.Driver}}')"
echo "storage driver: ${driver}"
[[ ${driver} == overlay2 ]] || die "Docker's storage driver is ${driver}, not overlay2"

step "sops ${SOPS_VERSION}"
if [[ "$(sops --version 2>/dev/null | head -1)" == *"${SOPS_VERSION}"* ]]; then
  echo "already installed"
else
  tmp="$(mktemp -d)"
  trap 'rm -rf "${tmp}"' EXIT
  base="https://github.com/getsops/sops/releases/download/v${SOPS_VERSION}"
  curl -fsSL -o "${tmp}/sops-v${SOPS_VERSION}.linux.amd64" "${base}/sops-v${SOPS_VERSION}.linux.amd64"
  (cd "${tmp}" && printf '%s  %s\n' "${SOPS_SHA256}" "sops-v${SOPS_VERSION}.linux.amd64" | sha256sum -c -) \
    || die "sops-v${SOPS_VERSION}.linux.amd64 is not the sha256 this script pins (SOPS_SHA256); not installing it"
  install -m 0755 "${tmp}/sops-v${SOPS_VERSION}.linux.amd64" /usr/local/bin/sops
fi
sops --version | head -1

step "the checkout at ${OWNER_HOME}/code/Gerrrt/HomeLab"
if [[ -d ${OWNER_HOME}/code/Gerrrt/HomeLab/.git ]]; then
  echo "already cloned"
else
  sudo -u "${OWNER}" mkdir -p "${OWNER_HOME}/code/Gerrrt"
  sudo -u "${OWNER}" git clone -q "${REPO_URL}" "${OWNER_HOME}/code/Gerrrt/HomeLab"
fi

printf '\nprepare-bloodhound-guest: done. Log out and back in, so %s is in the docker group.\n' "${OWNER}"
