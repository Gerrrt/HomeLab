#!/usr/bin/env bash
#
# Finish the range's attack VM, ragnarok, after tofu has made it on gandalf,
# and prove it does not forward (#421, build-the-playground.md §5, ADR-0116).
#
# WHAT TOFU MAKES (tofu/guests.tf, module.range_guest). A full clone of 902
# (tpl-kali) at VMID 130 on `range`, with:
#   net0  vmbr0, ImaginationLAN, DHCP. Its MAC is pinned, and morpheus holds
#         a reservation for it at 10.0.30.32 so that fimbulwinter's filter can
#         name it (ADR-0213).
#   net1  vmbr1, the range bridge, 172.30.30.10/24 and NO gateway.
# Both with the guest firewall flag off. Cloud-init user `kali`, phoenix's key and the operator's.
#
# WHAT THIS DOES, AFTER EVERY APPLY. It reads the config back, because the one
# thing a mistake there would break is the isolation. It starts the guest if it
# is stopped. Then, over SSH: /etc/sysctl.d/99-no-forward.conf,
# `sysctl --system`, then /etc/nftables.conf with ADR-0014's outbound scope
# (below), and §8 check three: both forwarding sysctls 0, no NAT in nft or
# legacy iptables, and nothing reached past the segment. Writing both files
# stays here rather than in cloud-init, because a cloud-init snippet would
# need tofu to upload it to gandalf over SSH, a second credential path
# (ADR-0116). Since
# ADR-0212 ragnarok is repaired in place and rebuilt only when wrecked, so
# this runs after an apply and again after a change to it, and is safe to
# rerun on a guest that has been in use.
#
# OUTBOUND SCOPE (ADR-0014, widened by ADR-0209). "Its own outbound scope is
# limited on the VM itself, to 10.0.30.0/24 and the target subnet." The table
# range_scope drops every new outbound connection except to those two, plus
# what the segment's own plumbing needs: DHCP's broadcast, link-local
# multicast (LLMNR and mDNS, which the range's layer-2 tooling speaks) and
# IPv6 link-local and multicast (neighbour discovery, DHCPv6, mitm6). Since
# ADR-0209 it also passes 80 and 443/tcp and 1337/udp to anywhere, for apt,
# a browser and HackTheBox's VPN, and anything through tun0 to the two
# networks that VPN routes. Replies to inbound connections, such as RDP, SSH
# or the C2 console from Hicks, are established and pass. The default route
# via 10.0.30.1 stays: the filter is the boundary, not a missing route.
#
# INBOUND (ADR-0209). ragnarok is a desktop now, with a password, reached
# over RDP. The table range_in accepts 3389 from Hicks (10.0.50.0/24) only,
# and drops SSH, RDP and Sliver's 31337 on tun0, so other players on the
# HackTheBox VPN cannot reach them. Everything else inbound is accepted, so a
# reverse shell reaches its listener. sshd gets a drop-in that turns
# passwords off: the console password opens the desktop, not SSH.
#
# RAW ETHERNET. The inet output hook sees only what the IP stack sends. A
# packet socket (AF_PACKET: nmap --send-eth, masscan, anything on libpcap's
# inject) skips it and writes frames straight to eth0. So a second table,
# range_scope_l2, sits on eth0's netdev egress hook, which both paths cross
# on their way to the wire. Frames the inet chain passed carry its mark and go
# out as they are, replies to Hicks included; that is how the IP stack keeps
# conntrack's verdict, which netdev has no view of. Anything unmarked is a
# packet socket's, and passes only as ARP or to the same destinations, else
# it is counted and dropped. The check proves it by sending such a frame to
# 1.1.1.1 and reading the counter.
#
# apt reaches Kali's mirrors on 80 and 443 without lifting anything
# (ADR-0209). Anything that needs another port out still means lifting both
# tables for the install and putting them back:
#   sudo nft delete table inet range_scope
#   sudo nft delete table netdev range_scope_l2   # ... install ...
#   sudo systemctl restart nftables               # or rerun this script
#
# BH-AUTOINGEST (ADR-0213). scripts/bh_autoingest.py is copied to
# ~kali/.local/bin/bh-autoingest and runs as kali's systemd user service,
# with lingering on so it runs without a desktop session. It uploads every
# zip that lands under a box's loot/bloodhound/ to fimbulwinter. It starts
# only once ~kali/.config/bh-autoingest/config exists. That file holds its
# BloodHound login for fimbulwinter and is written by hand when fimbulwinter
# is built, never by this script.
#
# HOST KEY. The SSH that reports §8 check three crosses VLAN 30, where ARP
# spoofing is expected (docs/security.md), so the key ragnarok presents is
# checked against one read through the guest agent, as ADR-0085 does for the
# lab domain: Proxmox reads /etc/ssh/ssh_host_ed25519_key.pub inside the
# guest, and phoenix asks Proxmox over verified TLS. Anything else answering
# for the lease is refused, so a PASS is ragnarok's own.
#
# WHAT IT NEEDS. gandalf.env sourced (PROXMOX_URL at 10.0.30.30, the
# phoenix@pve!builder token on gandalf), gandalf's CA in phoenix's trust store
# (build-the-lab-templates.md §5), curl, jq and ssh-keygen, and the token
# holding VM.GuestAgent.FileRead on /vms/130 alone (PhoenixHostKeys,
# build-the-playground.md §5). Destroying the VM drops that ACL, so it is
# checked first.
#
# Usage:
#   set -a; . ~/.config/proxmox/gandalf.env; set +a
#   scripts/finish-attack-vm.sh
set -euo pipefail

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
info() { printf '\033[0;34m--\033[0m %s\n' "$*"; }
ok() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }

NODE=gandalf
VMID=130
NAME=ragnarok
RANGE_ADDR=172.30.30.10/24
SSH_KEY="${SSH_KEY:-${HOME}/.ssh/id_ed25519}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[[ -f "${REPO_ROOT}/scripts/bh_autoingest.py" ]] || die "scripts/bh_autoingest.py is missing from ${REPO_ROOT}"

for v in PROXMOX_URL PROXMOX_TOKEN_ID PROXMOX_TOKEN_SECRET; do
  [[ -n "${!v:-}" ]] || die "${v} is unset — set -a; . ~/.config/proxmox/gandalf.env; set +a"
done
[[ "${PROXMOX_URL}" == *10.0.30.30* ]] || die "PROXMOX_URL is not gandalf's: source gandalf.env, not phoenix.env"
command -v curl >/dev/null || die "curl is required"
command -v jq >/dev/null || die "jq is required (apt install jq)"
command -v ssh-keygen >/dev/null || die "ssh-keygen is required"

# The token goes to curl on stdin, never as -H, as in packer-smoke.sh (#846).
api() {
  local method="$1" path="$2"; shift 2
  printf 'header = "Authorization: PVEAPIToken=%s=%s"\n' "${PROXMOX_TOKEN_ID}" "${PROXMOX_TOKEN_SECRET}" \
    | curl -K - -fsS -X "${method}" "$@" "${PROXMOX_URL}${path}"
}

wait_task() {
  local upid="$1"
  for _ in $(seq 1 360); do
    if [[ "$(api GET "/nodes/${NODE}/tasks/${upid}/status" | jq -r '.data.status')" == stopped ]]; then
      api GET "/nodes/${NODE}/tasks/${upid}/status" | jq -e '.data.exitstatus == "OK"' >/dev/null \
        || die "task ${upid} did not finish OK"
      return 0
    fi
    sleep 5
  done
  die "task ${upid} still running after 30 minutes"
}

api GET "/nodes/${NODE}/qemu/${VMID}/status/current" >/dev/null 2>&1 \
  || die "VMID ${VMID} does not exist on ${NODE}: tofu makes it (build-the-playground.md §5), then this runs"
# The host-key read needs FileRead on this VMID, and a destroy removes the
# VMID's ACLs, so a fresh apply of 130 needs the grant again. Stop here, not
# after waiting ten minutes for cloud-init.
api GET /access/permissions -G --data-urlencode "path=/vms/${VMID}" \
  | jq -e --arg p "/vms/${VMID}" '.data[$p]["VM.GuestAgent.FileRead"] == 1' >/dev/null \
  || die "${PROXMOX_TOKEN_ID} lacks VM.GuestAgent.FileRead on /vms/${VMID}. On ${NODE} as root:
  pveum acl modify /vms/${VMID} --users phoenix@pve --roles PhoenixBuilder,PhoenixHostKeys
(build-the-playground.md §5)"

# The one thing a mistake in tofu/guests.tf would break is the isolation, so
# read it back before anything else.
cfg="$(api GET "/nodes/${NODE}/qemu/${VMID}/config")"
jq -e '(.data.net1 | test("bridge=vmbr1")) and (.data.net0 | test("bridge=vmbr0"))
       and ((.data.ipconfig1 // "") | test("ip=172\\.30\\.30\\.10/24"))
       and ((.data.ipconfig1 // "") | test("gw") | not)' <<<"${cfg}" >/dev/null \
  || die "the config did not read back as written: $(jq -c '.data | {net0,net1,ipconfig0,ipconfig1}' <<<"${cfg}")"
ok "config reads back"

if [[ "$(api GET "/nodes/${NODE}/qemu/${VMID}/status/current" | jq -r '.data.status')" != running ]]; then
  info "starting"
  wait_task "$(api POST "/nodes/${NODE}/qemu/${VMID}/status/start" | jq -r '.data')"
fi

info "waiting for the guest agent to report the VLAN 30 lease"
addr=""
for _ in $(seq 1 60); do
  addr="$(api GET "/nodes/${NODE}/qemu/${VMID}/agent/network-get-interfaces" 2>/dev/null \
    | jq -r '[.data.result[]? | .["ip-addresses"][]? | select(."ip-address-type" == "ipv4")
              | ."ip-address" | select(startswith("10.0.30."))][0] // empty' || true)"
  [[ -n "${addr}" ]] && break
  sleep 10
done
[[ -n "${addr}" ]] || die "no 10.0.30.x address from the guest agent after 10 minutes"
ok "agent reports ${addr}"

# Read the host key once cloud-init has finished, not before: its first boot
# deletes the template's keys and makes new ones (ssh_deletekeys), and a key
# read in between would be the one about to go. boot-finished marks the end.
agent_read() {
  api GET "/nodes/${NODE}/qemu/${VMID}/agent/file-read" -G --data-urlencode "file=$1" 2>/dev/null \
    | jq -er '.data.content'
}
info "reading the host key through the guest agent (ADR-0085)"
for _ in $(seq 1 60); do
  agent_read /var/lib/cloud/instance/boot-finished >/dev/null && break
  sleep 10
done
agent_read /var/lib/cloud/instance/boot-finished >/dev/null \
  || die "cloud-init on ${NAME} has not finished after 10 minutes"
hostkey="$(agent_read /etc/ssh/ssh_host_ed25519_key.pub)" \
  || die "agent/file-read of ${NAME}'s host key failed"
read -r ktype kblob _ <<<"${hostkey}"
[[ "${ktype}" == ssh-ed25519 && "${kblob}" =~ ^[A-Za-z0-9+/]{68}$ ]] \
  || die "${NAME}'s /etc/ssh/ssh_host_ed25519_key.pub is not an ed25519 public key"
KNOWN_HOSTS="$(mktemp)"
trap 'rm -f "${KNOWN_HOSTS}"' EXIT
printf '%s %s %s\n' "${addr}" "${ktype}" "${kblob}" >"${KNOWN_HOSTS}"
ok "host key $(ssh-keygen -lf "${KNOWN_HOSTS}" | cut -d' ' -f2)"

# ControlPath=none: a multiplexed session (ControlMaster auto in a user's
# ssh_config) does no key exchange, so it would skip the check altogether,
# and a master opened earlier by an unchecked ssh would be trusted. Found on
# phoenix 2026-11-09, where a key that was not ragnarok's passed that way.
SSH=(ssh -i "${SSH_KEY}" -o BatchMode=yes -o StrictHostKeyChecking=yes
     -o UserKnownHostsFile="${KNOWN_HOSTS}" -o GlobalKnownHostsFile=/dev/null
     -o HostKeyAlgorithms=ssh-ed25519 -o ControlMaster=no -o ControlPath=none
     -o LogLevel=ERROR -o ConnectTimeout=10)
for _ in $(seq 1 18); do
  "${SSH[@]}" "kali@${addr}" true 2>/dev/null && break
  sleep 10
done
"${SSH[@]}" "kali@${addr}" true || die "kali@${addr} admitted no SSH login in three minutes"
ok "phoenix's key opens kali@${addr}, which presents the agent-read host key"

info "forwarding off, persistently (§5), then §8 check three"
"${SSH[@]}" "kali@${addr}" 'sudo sh -eu -s' <<'GUEST' || die "writing 99-no-forward.conf failed"
printf 'net.ipv4.ip_forward = 0\nnet.ipv6.conf.all.forwarding = 0\n' > /etc/sysctl.d/99-no-forward.conf
sysctl --system >/dev/null
GUEST
info "outbound scope (ADR-0014): /etc/nftables.conf, loaded now and at boot"
"${SSH[@]}" "kali@${addr}" 'sudo sh -eu -s' <<'GUEST' || die "writing the outbound scope failed"
cat > /etc/nftables.conf <<'NFT'
#!/usr/sbin/nft -f
# Written by scripts/finish-attack-vm.sh: ragnarok's outbound scope (ADR-0014,
# widened by ADR-0209) and its inbound rules (range_in, ADR-0209). apt works
# through the scope. For anything else, lift it by deleting both scope tables
# (inet range_scope and netdev range_scope_l2), and restore it with
# `systemctl restart nftables`.
table inet range_scope
delete table inet range_scope
table inet range_scope {
  chain output {
    type filter hook output priority filter; policy drop;
    # The mark tells range_scope_l2 this left through here. Set on every
    # packet, but only the ones accepted below ever reach eth0.
    meta mark set 0x00000014
    oifname "lo" accept
    ct state established,related accept
    ip daddr { 10.0.30.0/24, 172.30.30.0/24 } accept
    ip daddr 255.255.255.255 udp dport 67 accept
    ip daddr 224.0.0.0/24 accept
    ip6 daddr { fe80::/10, ff02::/16 } accept
    # ADR-0209: apt, a browser and HackTheBox's TCP VPN profile, its UDP
    # profile, and the lab networks its VPN routes through tun0.
    oifname "eth0" tcp dport { 80, 443 } accept
    oifname "eth0" udp dport 1337 accept
    oifname "tun0" ip daddr { 10.10.0.0/16, 10.129.0.0/16 } accept
  }
}
# ADR-0209: RDP from Hicks only, and nothing of the VM's own on the VPN.
table inet range_in
delete table inet range_in
table inet range_in {
  chain input {
    type filter hook input priority filter; policy accept;
    iifname "tun0" tcp dport { 22, 3389, 31337 } drop
    tcp dport 3389 ip saddr != 10.0.50.0/24 drop
    tcp dport 3389 meta nfproto ipv6 drop
  }
}
# Packet sockets (AF_PACKET) never cross the chain above. eth0's egress hook
# sees what they send as well as what the IP stack sends.
table netdev range_scope_l2
delete table netdev range_scope_l2
table netdev range_scope_l2 {
  counter out_of_scope { }
  chain egress {
    type filter hook egress device "eth0" priority filter; policy drop;
    meta mark 0x00000014 accept
    ether type arp accept
    ip daddr { 10.0.30.0/24, 172.30.30.0/24, 224.0.0.0/24, 255.255.255.255 } accept
    ip6 daddr { fe80::/10, ff02::/16 } accept
    counter name "out_of_scope" drop
  }
}
NFT
nft -c -f /etc/nftables.conf
nft -f /etc/nftables.conf
systemctl enable nftables >/dev/null 2>&1
GUEST
info "SSH keys only, and xrdp on (ADR-0209)"
"${SSH[@]}" "kali@${addr}" 'sudo sh -eu -s' <<'GUEST' || die "writing the sshd drop-in or starting xrdp failed"
cat > /etc/ssh/sshd_config.d/10-ragnarok.conf <<'SSHD'
# Written by scripts/finish-attack-vm.sh (ADR-0209). kali has a console
# password for the desktop; SSH stays on keys.
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
SSHD
sshd -t
systemctl reload ssh
command -v xrdp >/dev/null || { echo "xrdp is not installed: rebuild tpl-kali (build-the-lab-templates.md §5)"; exit 1; }
systemctl enable --now xrdp >/dev/null 2>&1
GUEST
info "bh-autoingest, kali's user service (ADR-0213)"
"${SSH[@]}" "kali@${addr}" 'sudo sh -eu -s' <<'GUEST' || die "installing bh-autoingest's packages or lingering failed"
command -v inotifywait >/dev/null && command -v notify-send >/dev/null \
  || DEBIAN_FRONTEND=noninteractive apt-get install -y -q inotify-tools libnotify-bin >/dev/null
loginctl enable-linger kali
GUEST
"${SSH[@]}" "kali@${addr}" 'install -d -m 755 ~/.local/bin && cat > ~/.local/bin/bh-autoingest && chmod 755 ~/.local/bin/bh-autoingest' \
  <"${REPO_ROOT}/scripts/bh_autoingest.py" || die "copying bh_autoingest.py to ${NAME} failed"
bh="$("${SSH[@]}" "kali@${addr}" 'sh -eu -s' <<'GUEST'
install -d -m 755 ~/.config/systemd/user
install -d -m 700 ~/.config/bh-autoingest
cat > ~/.config/systemd/user/bh-autoingest.service <<'UNIT'
# Written by scripts/finish-attack-vm.sh (ADR-0213).
[Unit]
Description=Upload BloodHound collector zips to fimbulwinter (ADR-0213)
ConditionPathExists=%h/.config/bh-autoingest/config

[Service]
ExecStart=%h/.local/bin/bh-autoingest
Restart=on-failure
RestartSec=30

[Install]
WantedBy=default.target
UNIT
export XDG_RUNTIME_DIR="/run/user/$(id -u)"
systemctl --user daemon-reload
systemctl --user enable bh-autoingest >/dev/null 2>&1
systemctl --user restart bh-autoingest
~/.local/bin/bh-autoingest --self-test >/dev/null && echo "self-test passed"
if [ -f ~/.config/bh-autoingest/config ]; then echo "bh-autoingest $(systemctl --user is-active bh-autoingest)"; else echo "bh-autoingest waiting for its config"; fi
GUEST
)" || die "installing bh-autoingest on ${NAME} failed: ${bh:-no output}"
grep -qx 'self-test passed' <<<"${bh}" || die "bh-autoingest's self-test failed on ${NAME}"
if grep -qx 'bh-autoingest waiting for its config' <<<"${bh}"; then
  info "bh-autoingest is installed and waits for ~kali/.config/bh-autoingest/config (ADR-0213)"
else
  grep -qx 'bh-autoingest active' <<<"${bh}" || die "bh-autoingest is not running: journalctl --user -u bh-autoingest on ${NAME}"
  ok "bh-autoingest is running and uploads to fimbulwinter (ADR-0213)"
fi

# Each "no ... NAT" line is printed only after its read succeeded, so a failed
# read cannot pass for an empty table. Kali's iptables is the nft one, so
# legacy tables are read with iptables-legacy, and only if the kernel has a
# legacy nat table at all: /proc/net/ip{,6}_tables_names lists them.
out="$("${SSH[@]}" "kali@${addr}" 'sudo sh -eu -s' <<'GUEST'
sysctl net.ipv4.ip_forward net.ipv6.conf.all.forwarding
rs="$(nft list ruleset)" || { echo "nft list ruleset failed"; exit 1; }
if printf '%s\n' "$rs" | grep -Eiq 'masquerade|snat'; then echo "nft has NAT"; else echo "no NAT"; fi
legacy=""
for fam in ip ip6; do
  grep -qsx nat "/proc/net/${fam}_tables_names" || continue
  cmd="iptables-legacy"; [ "$fam" = ip6 ] && cmd="ip6tables-legacy"
  rules="$("$cmd" -t nat -S)" || { echo "$cmd -t nat -S failed"; exit 1; }
  printf '%s\n' "$rules" | grep -Eq -- '-j (MASQUERADE|SNAT)' && legacy=1
done
if [ -n "$legacy" ]; then echo "legacy NAT present"; else echo "no legacy NAT"; fi
# The scope, as loaded and as it will load at boot. Then the proof: the
# default route still points out, so a refused send ("Operation not
# permitted") can only be the filter, while a timeout would be the internet
# being down and proves nothing. The gateway is the control: the filter must
# let it out, whether or not it answers.
echo "nftables $(systemctl is-enabled nftables 2>/dev/null || echo disabled)"
chain="$(nft list chain inet range_scope output 2>/dev/null)" || chain=""
if printf '%s\n' "$chain" | grep -q 'policy drop;'; then echo "scope policy drop"; else echo "scope missing"; fi
# The send is made from Python, not ping: Kali's iputils (20250605) reports
# a send the filter refused as plain packet loss and drops the error, while
# Python raises the kernel's EPERM. UDP to the discard port, because the
# scope is by address and the protocol does not matter. The gateway ping
# after it stays for the raw probe below: it resolves the gateway's MAC.
send() { python3 -c 'import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
try:
    s.sendto(b"range-scope-probe", (sys.argv[1], 9))
    print("sent")
except PermissionError:
    print("refused")
except OSError as e:
    print("error", e.errno)' "$1"; }
if [ "$(send 1.1.1.1)" = refused ]; then echo "egress refused"; else echo "egress not refused"; fi
if [ "$(send 10.0.30.1)" = sent ]; then echo "segment allowed"; else echo "segment refused"; fi
vpn() { python3 -c 'import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
try:
    s.sendto(b"range-scope-probe", (sys.argv[1], 1337))
    print("sent")
except PermissionError:
    print("refused")
except OSError as e:
    print("error", e.errno)' "$1"; }
if [ "$(vpn 1.1.1.1)" = sent ]; then echo "vpn port allowed"; else echo "vpn port refused"; fi
inp="$(nft list chain inet range_in input 2>/dev/null)" || inp=""
if printf '%s\n' "$inp" | grep -q '3389'; then echo "range_in loaded"; else echo "range_in missing"; fi
# Lowercased: Kali's sshd -T (2026-12) prints keywords as written, e.g.
# `PasswordAuthentication no`, where Debian's prints them lowercase.
sshd -T | tr '[:upper:]' '[:lower:]' | grep -E '^(passwordauthentication|kbdinteractiveauthentication) '
echo "xrdp $(systemctl is-active xrdp 2>/dev/null || echo inactive)"
ping -n -c1 -W2 10.0.30.1 >/dev/null 2>&1 || true
# Raw Ethernet, which the ping cannot test: one ICMP echo to 1.1.1.1 written
# to eth0 through a packet socket, addressed to the gateway's MAC the ping
# above just resolved. The send may fail with ENOBUFS once the egress hook
# drops it, which is why the counter, not the send, is the verdict.
l2="$(nft list chain netdev range_scope_l2 egress 2>/dev/null)" || l2=""
if printf '%s\n' "$l2" | grep -q 'policy drop;'; then echo "l2 scope policy drop"; else echo "l2 scope missing"; fi
count() { nft list counter netdev range_scope_l2 out_of_scope 2>/dev/null | sed -n 's/.*packets \([0-9][0-9]*\).*/\1/p'; }
c0="$(count)"
python3 - <<'PY' || true
import re, socket, struct, subprocess

def csum(b):
    if len(b) % 2:
        b += b"\0"
    s = sum(struct.unpack("!%dH" % (len(b) // 2), b))
    s = (s >> 16) + (s & 0xFFFF)
    s += s >> 16
    return ~s & 0xFFFF

def run(*a):
    return subprocess.run(a, capture_output=True, text=True).stdout

mac = re.search(r"lladdr ([0-9a-f:]{17})", run("ip", "neigh", "show", "10.0.30.1", "dev", "eth0"))
src_ip = re.search(r"inet ([0-9.]+)/", run("ip", "-4", "-o", "addr", "show", "dev", "eth0")).group(1)
dst_mac = bytes.fromhex((mac.group(1) if mac else "ff:ff:ff:ff:ff:ff").replace(":", ""))
icmp = struct.pack("!BBHHH", 8, 0, 0, 0x5241, 1) + b"range-scope-probe"
icmp = icmp[:2] + struct.pack("!H", csum(icmp)) + icmp[4:]
ip = struct.pack("!BBHHHBBH4s4s", 0x45, 0, 20 + len(icmp), 0, 0, 64, 1, 0,
                 socket.inet_aton(src_ip), socket.inet_aton("1.1.1.1"))
ip = ip[:10] + struct.pack("!H", csum(ip)) + ip[12:]
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW)
s.bind(("eth0", 0))
try:
    s.send(dst_mac + s.getsockname()[4] + b"\x08\x00" + ip + icmp)
except OSError:
    pass
PY
c1="$(count)"
if [ -n "$c0" ] && [ -n "$c1" ] && [ "$c1" -gt "$c0" ]; then echo "raw egress refused"; else echo "raw egress not refused"; fi
ip -br addr
ip route
GUEST
)" || die "§8 check three did not run to the end on ${NAME}: ${out:-no output}"
printf '%s\n' "${out}"
grep -qx 'net.ipv4.ip_forward = 0' <<<"${out}" || die "ip_forward is not 0"
grep -qx 'net.ipv6.conf.all.forwarding = 0' <<<"${out}" || die "IPv6 forwarding is not 0"
grep -qx 'no NAT' <<<"${out}" || die "nft has a NAT rule"
grep -qx 'no legacy NAT' <<<"${out}" || die "a legacy nat table has a MASQUERADE or SNAT rule"
grep -q "${RANGE_ADDR%/*}/24" <<<"${out}" || die "${RANGE_ADDR} is not on any interface"
[[ "$(grep -c '^default' <<<"${out}")" == 1 ]] || die "expected exactly one default route"
grep -q '^default via 10\.0\.30\.1 ' <<<"${out}" || die "the default route is not via 10.0.30.1"
ok "no forwarding, no NAT, one default route via 10.0.30.1, ${RANGE_ADDR} on the range"
grep -qx 'nftables enabled' <<<"${out}" || die "nftables.service is not enabled, so the scope would not survive a reboot"
grep -qx 'scope policy drop' <<<"${out}" || die "the range_scope output chain is not loaded with policy drop"
grep -qx 'egress refused' <<<"${out}" || die "a send to 1.1.1.1 was not refused by the filter: the outbound scope does not hold"
grep -qx 'segment allowed' <<<"${out}" || die "the filter refused 10.0.30.1: the scope cuts off the segment it exists to allow"
grep -qx 'l2 scope policy drop' <<<"${out}" || die "the range_scope_l2 egress chain on eth0 is not loaded with policy drop"
grep -qx 'raw egress refused' <<<"${out}" || die "a raw Ethernet frame to 1.1.1.1 was not dropped at eth0's egress: packet sockets escape the scope"
ok "outbound scope: 10.0.30.0/24, 172.30.30.0/24, 80/443 and the VPN port; 1.1.1.1:9 refused by the IP stack and at eth0's egress, persistent (ADR-0014, ADR-0209)"
grep -qx 'vpn port allowed' <<<"${out}" || die "the filter refused 1337/udp: HackTheBox's VPN cannot connect (ADR-0209)"
grep -qx 'range_in loaded' <<<"${out}" || die "the range_in input chain is not loaded: RDP is open to the whole segment"
grep -qx 'passwordauthentication no' <<<"${out}" || die "sshd still takes passwords"
grep -qx 'kbdinteractiveauthentication no' <<<"${out}" || die "sshd still takes keyboard-interactive logins"
grep -qx 'xrdp active' <<<"${out}" || die "xrdp is not running"
ok "RDP from Hicks only, nothing on tun0, SSH on keys, xrdp running (ADR-0209)"

printf '\n\033[0;32m%s is up at %s and %s\033[0m\n' "${NAME}" "${addr}" "${RANGE_ADDR%/*}"
