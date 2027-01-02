# Runbook: Build `gjallarhorn`, the durable Sliver team server

**Target:** a durable Sliver C2 team server on `gandalf`, VLAN 30, that dials
out over WireGuard to a disposable cloud redirector
([ADR-0214](../adr/0214-run-a-durable-sliver-team-server-behind-cloud-redirectors.md),
which amends [ADR-0095](../adr/0095-run-sliver-as-the-range-c2-on-the-attack-vm.md)):

| Name | VMID | Template | OS | VLAN 30 address |
| --- | --- | --- | --- | --- |
| `gjallarhorn` | 132 | 901 | Ubuntu 26.04 LTS | `10.0.30.33` |

It is the second Sliver server in the estate's design and the opposite of the
first. The in-range Sliver of ADR-0095 is disposable, belongs on `ragnarok`,
never leaves the estate, and exists for the SOC to catch. It was not installed
as of 2026-12-29
([`build-the-playground.md`](build-the-playground.md#the-c2-sliver-on-ragnarok)
puts it back). `gjallarhorn` is durable, keeps its state,
controls **external** training implants only, and reaches them over the
internet through a redirector it dials out to — so its traffic deliberately
does leave the estate, and it never beacons the lab domain
([ADR-0214](../adr/0214-run-a-durable-sliver-team-server-behind-cloud-redirectors.md)).
`gjallarhorn` is the standard spelling of ADR-0214's placeholder `thanatos`;
the ADR is a record and keeps the old name.

Commands are single lines, written for zsh. Run each where its heading says.
Nothing here opens an inbound hole on the house: the C2 channel is a tunnel
`gjallarhorn` establishes outbound over VLAN 30's already-open egress
([ADR-0014](../adr/0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md)),
so [ADR-0042](../adr/0042-terminate-the-remote-path-on-the-lab-and-route-it.md)'s
one sanctioned ingress is unchanged.

## 0. What is decided, and why

| What | Value | Why |
| --- | --- | --- |
| Guest | `gjallarhorn` (132, from 901) on `gandalf`, VLAN 30 (`vmbr0`) | ADR-0214. Beside `ragnarok` (130) and `fimbulwinter` (131) |
| Bridge | `vmbr0` only, **not** `vmbr1` | It drives external implants through the redirector, never the in-range targets, so the ADR-0095 SOC baseline does not drift |
| Address | `10.0.30.33`, static via cloud-init | A durable server with a Hicks-only console and a stable operator config wants a fixed address (as `fimbulwinter` does); an Ubuntu clone honours the cloud-init network, so no in-guest step |
| Size | 2 cores, 6 GiB, 40 GiB on `range` | A Sliver team server is light; the headroom is `gandalf`'s 64 GB |
| Power | On demand, tagged `c2`, `range`, `on-demand`; `on_boot` false, **not** snapshot-reverted | Durable state (operator config, profiles, listeners, loot) persists across reboots; it is powered on to develop or exercise, not 24/7 |
| Backup | Nightly to `golem`, in `ragnarok`'s job. **Decided 2027-01-01, not built yet**: [`back-up-the-attack-vm.md`](back-up-the-attack-vm.md) makes it | [ADR-0245](../adr/0245-back-up-gjallarhorn-beside-ragnarok.md). Until it runs, a lost guest is rebuilt with new values for both secrets (§9), and its loot and profiles are lost |
| Pool | None | The range uses no pool; `gandalf`'s token holds no pool grant (ADR-0116) |
| Secrets | `secrets/gjallarhorn.sops.yaml` — operator config and the WireGuard key. Its own key, one recipient, with no copy but the one the guest's backup will carry | Its own, never in `redteam-c2-infra`, never rendered to a tracked file (ADR-0214). No estate key opens it, and both values can be made again |
| Redirector | A disposable hourly VPS, IaC in `redteam-c2-infra`, one per exercise | Reached outbound; stood up for a session and destroyed after it, so no standing internet-exposed host between sessions |

## 1. The guest, from `phoenix`

1. Add `gjallarhorn`'s line to `tofu/identities.auto.tfvars`, beside
   `ragnarok`'s, with the MAC the example gives it (`BC:24:11:00:00:84`, the
   VMID in hex). No SMBIOS UUID. Then escrow the file again into
   `TOFU_GUEST_IDENTITIES`
   ([`provision-lab-guests.md`](provision-lab-guests.md)).
2. Load the env, `phoenix.env` first:

   ```zsh
   cd ~/code/Gerrrt/HomeLab && umask 077 && set -a && . ~/.config/proxmox/phoenix.env && . ~/.config/proxmox/gandalf.env && set +a
   ```

3. Plan and apply the one guest. `gandalf`'s token already carries `SDN.Use` on
   `vmbr0`, so there is no per-bridge grant to add. Plan:

   ```zsh
   tofu -chdir=tofu plan -target='module.range_guest["gjallarhorn"]' -out=gjallarhorn.tfplan
   ```

   The plan must **add one VM and change nothing else**. The per-guest `on_boot`
   this change introduces leaves `ragnarok` and `fimbulwinter` at `true`, so
   neither 130 nor 131 may show as changed; if either does, stop.

   ```zsh
   tofu -chdir=tofu apply gjallarhorn.tfplan && rm tofu/gjallarhorn.tfplan
   ```

   The 901 clone takes its cloud-init network, so it comes up at `10.0.30.33`
   with the agent answering within a couple of minutes — no in-guest address
   step, unlike the Windows targets.
4. Confirm it is up, from `phoenix`:

   ```zsh
   ssh gerrrt@10.0.30.33 'hostnamectl --static && ip -4 addr show dev eth0 | grep inet'
   ```

## 2. Sliver on `gjallarhorn`

Install the team server as a durable service, on `gjallarhorn` over SSH from
`phoenix`.

1. Install Sliver's server binary from its pinned release (take the version and
   SHA-256 from `redteam-c2-infra`, which is the source of truth for the C2
   toolchain's pins — do not curl-pipe an unpinned installer):

   ```zsh
   ssh gerrrt@10.0.30.33 'sudo install -m0755 /dev/stdin /usr/local/bin/sliver-server < sliver-server_linux'
   ```

2. **Its age key and its secrets file, on `gjallarhorn`, before any secret is
   made.** The file has a rule of its own in `.sops.yaml`, filled in with a key
   made here. Never create it on `phoenix` or `prometheus`. Log in:

   ```zsh
   ssh gerrrt@10.0.30.33
   ```

   Install the tools and clone the repository. The guest has no push
   credential, and gets none:

   ```zsh
   sudo apt-get update && sudo apt-get install -y age git make curl
   ```

   ```zsh
   mkdir -p ~/code/Gerrrt && git clone https://github.com/Gerrrt/HomeLab.git ~/code/Gerrrt/HomeLab
   ```

   Install `sops` at the version and SHA-256 that
   [`scripts/prepare-bloodhound-guest.sh`](../../scripts/prepare-bloodhound-guest.sh)
   pins. Do not run that script here: it wants a data disk and installs Docker.

   ```zsh
   cd ~/code/Gerrrt/HomeLab && eval "$(grep -E '^SOPS_(VERSION|SHA256)=' scripts/prepare-bloodhound-guest.sh)" && curl -fsSLo /tmp/sops "https://github.com/getsops/sops/releases/download/v${SOPS_VERSION}/sops-v${SOPS_VERSION}.linux.amd64" && echo "${SOPS_SHA256}  /tmp/sops" | sha256sum -c - && sudo install -m 0755 /tmp/sops /usr/local/bin/sops && rm /tmp/sops
   ```

   Make the key and the file. `STACK` names the secrets file here; there is no
   `stacks/gjallarhorn`:

   ```zsh
   make secrets-init STACK=gjallarhorn
   ```

   That writes this host's public key over
   `REPLACE_WITH_GJALLARHORN_AGE_PUBLIC_KEY` in `.sops.yaml` and creates
   `secrets/gjallarhorn.sops.yaml` from
   [`secrets/gjallarhorn.example.yaml`](../../secrets/gjallarhorn.example.yaml).
   Check that one line changed, and that the file names that one key:

   ```zsh
   git diff .sops.yaml && grep 'recipient:' secrets/gjallarhorn.sops.yaml
   ```

   One `recipient:` line, the same key as the diff's. Two means the file was
   encrypted by another rule: delete it and stop. `secrets-init` also says to
   back the key up and to run `make up`. Do neither: the guest's own backup is the
   key's only copy, once it exists (§0), and this guest runs no stack.
3. **The durable service, then the operator config against it.** Set up
   on the live guest on 2026-12-23. The installed unit matches the one below,
   and the service came back by itself after a reboot on 2026-12-29. On a
   rebuilt guest, run these on `gjallarhorn`.

   Sliver keeps its certificate authority under its root directory
   (`$SLIVER_ROOT_DIR`, else the running user's `~/.sliver`), and an operator
   config carries a client certificate signed by that CA. So the service and the
   `operator` command must share one user **and** one root directory, or the
   server refuses the console login. Pin both to a dedicated `sliver` user and
   `/var/lib/sliver`, and enable the service first so it mints the CA the
   operator config is then cut from.

   A dedicated unprivileged user, so a flaw in the server process yields that
   account and not root:

   ```zsh
   sudo useradd --system --home-dir /var/lib/sliver --shell /usr/sbin/nologin sliver
   ```

   The unit. `daemon` binds the multiplayer console listener itself, and
   `StartPersistentJobs` replays saved listeners on start, so the HTTPS implant
   job of §3 returns after a reboot. The sandbox mirrors
   `redteam-c2-infra`'s `sliver_teamserver` unit, adapted because the binary is
   in `/usr/local/bin` and the state in `/var/lib/sliver`:

   ```zsh
   sudo tee /etc/systemd/system/sliver.service >/dev/null <<'UNIT'
   [Unit]
   Description=Sliver C2 team server (gjallarhorn)
   Documentation=https://github.com/Gerrrt/HomeLab/blob/main/docs/runbooks/build-gjallarhorn.md
   After=network-online.target
   Wants=network-online.target

   [Service]
   User=sliver
   Group=sliver
   Environment=SLIVER_ROOT_DIR=/var/lib/sliver
   StateDirectory=sliver
   StateDirectoryMode=0700
   ExecStart=/usr/local/bin/sliver-server daemon --lhost 10.0.30.33 --lport 31337
   Restart=on-failure
   RestartSec=5
   NoNewPrivileges=true
   ProtectSystem=strict
   ProtectHome=true
   PrivateTmp=true
   ReadWritePaths=/var/lib/sliver

   [Install]
   WantedBy=multi-user.target
   UNIT
   ```

   `StateDirectory=sliver` creates `/var/lib/sliver` owned by `sliver` at `0700`
   and keeps it writable under `ProtectSystem=strict`. Binding to `10.0.30.33`
   on `31337` is what §4's Hicks rule admits; `network-online.target` makes the
   address exist before the bind. Enable it, and confirm it is listening:

   ```zsh
   sudo systemctl daemon-reload && sudo systemctl enable --now sliver.service
   ```

   ```zsh
   systemctl is-active sliver.service && sudo ss -ltn 'sport = :31337'
   ```

   `active`, and a listener on `10.0.30.33:31337`. Then cut the operator config
   as the **same** user and root directory, so it matches the CA the service
   just made:

   ```zsh
   sudo -u sliver env SLIVER_ROOT_DIR=/var/lib/sliver /usr/local/bin/sliver-server operator --name gerrrt --lhost 10.0.30.33 --permissions all --save /dev/shm/gerrrt.cfg
   ```

   `gerrrt.cfg` is an operator credential: whoever holds it controls the server.
   Keep it out of the repo.
4. Record it in the secrets file, on `gjallarhorn`:

   ```zsh
   cd ~/code/Gerrrt/HomeLab && make secrets-edit STACK=gjallarhorn
   ```

   In vi, replace the `change-me` line under `SLIVER_OPERATOR_CONFIG: |` with
   `:r !sudo cat /dev/shm/gerrrt.cfg`, and indent the line it reads by two
   spaces. `WIREGUARD_PRIVATE_KEY` waits for §3. Copy `gerrrt.cfg` to the Hicks
   workstation that runs the console, then delete it here:

   ```zsh
   sudo rm /dev/shm/gerrrt.cfg
   ```

## 3. The outbound tunnel and the disposable redirector

The redirector is `redteam-c2-infra`'s to define and stand up; its exact
Terraform is in that repo. The estate side is only that `gjallarhorn` dials the
tunnel out and runs its HTTPS implant listener bound to the tunnel address.

1. In `redteam-c2-infra`, `terraform apply` the redirector for this exercise
   (DigitalOcean recommended, Vultr an alternative — ADR-0214). It returns the
   redirector's public IP and its WireGuard public key, and listens on public
   `:443`, forwarding to the tunnel.
2. On `gjallarhorn`, bring up a WireGuard interface that dials the redirector.
   A key pair has been in `/etc/wireguard` since 2026-12-21, as `priv` and `pub`,
   both root's alone. Use it, or make one there if they are missing:

   ```zsh
   sudo sh -c 'umask 077; cd /etc/wireguard && test ! -e priv && wg genkey | tee priv | wg pubkey > pub'
   ```

   Record the private key with `make secrets-edit STACK=gjallarhorn`, as §2 did
   the operator config: in vi, `:r !sudo cat /etc/wireguard/priv`, joined onto
   the `WIREGUARD_PRIVATE_KEY:` line. Then write `/etc/wireguard/wg-c2.conf` with the redirector as the single peer:
   its public key, `Endpoint <redirector-public-ip>:51820`, the tunnel
   `AllowedIPs`, and `PersistentKeepalive 25` so the outbound tunnel stays up
   through the firewall. Keep the name `wg-c2`, though `redteam-c2-infra`'s
   example says `wg0`: §4's fence admits the implant listener by that name, and
   nothing on any other. **Load §4's fence before the tunnel first comes up.**

   Clear any older tunnel first. A `wg0` raised by hand was still up on
   2026-12-22, and it holds the address and route `wg-c2` needs. On
   `gjallarhorn`:

   ```zsh
   ip -br link show type wireguard
   ```

   If that lists `wg0`, remove it. The keys in `/etc/wireguard` stay:

   ```zsh
   sudo ip link delete wg0
   ```

   Then, from `phoenix`:

   ```zsh
   ssh gerrrt@10.0.30.33 'sudo systemctl enable --now wg-quick@wg-c2'
   ```

3. Start the Sliver HTTPS listener bound to the tunnel address, on `8443`, so
   implants that hit the redirector's `:443` are forwarded down to it. The listener profile is
   `redteam-c2-infra`'s; it names the redirector's public host as the implant
   callback and the tunnel address as the bind.

**Without §4's fence, the redirector can reach every port `gjallarhorn` listens
on while the tunnel is up**, `sshd` and the operator console included. Binding a listener to
`10.0.30.33` does not prevent it: Linux accepts a packet for any of its own
addresses on any interface. The guest forwards nothing
(`net.ipv4.ip_forward` is 0), so the redirector reaches no other host on VLAN 30
through it. Leave forwarding off.

The tunnel is **outbound** over VLAN 30's open egress, so no `rdr` and no
inbound rule is added to `morpheus`. A `172.31.0.0/24` remote-access peer
(ADR-0042) is a different path in the other direction; do not confuse the two.

### Publish the encrypted file

Once both values are in, carry the ciphertext and the one changed line of
`.sops.yaml` to a checkout that can push. On the Mac, on a branch cut from the
same `main` the guest has:

```zsh
scp -p gerrrt@10.0.30.33:code/Gerrrt/HomeLab/secrets/gjallarhorn.sops.yaml secrets/ && scp -p gerrrt@10.0.30.33:code/Gerrrt/HomeLab/.sops.yaml .sops.yaml
```

```zsh
git diff .sops.yaml && ./scripts/check-sops-encrypted.sh && python3 scripts/check_sops_rules.py
```

The diff is exactly one line, the `gjallarhorn` rule's key. Commit both files in
one pull request; it waits for `human-read`. After it merges, on `gjallarhorn`:

```zsh
cd ~/code/Gerrrt/HomeLab && git fetch && git show origin/main:secrets/gjallarhorn.sops.yaml | cmp - secrets/gjallarhorn.sops.yaml && echo same
```

Only when that prints `same` is the ciphertext safely on `main`. Then the local
copies can give way to it:

```zsh
git checkout .sops.yaml && rm secrets/gjallarhorn.sops.yaml && git pull --ff-only
```

## 4. The fence, and the operator console behind it

[ADR-0214](../adr/0214-run-a-durable-sliver-team-server-behind-cloud-redirectors.md)
has the multiplayer gRPC console answer Hicks and nothing else, as `ragnarok`'s
RDP does (ADR-0209). `morpheus` cannot supply that: it never sees traffic
between two hosts on VLAN 30, and it lets all of Hicks into the lab. So it is an
nftables table on the guest, as `ragnarok`'s `range_in` is.
**It was applied on 2026-12-22, loads at boot, and passed step 2's tests before
and after a reboot.** Its `wg-c2` rules have not been tested against a real
tunnel: §5 step 4 does that. A rebuilt guest has no fence until this section is
run on it. Without one, the console answers any host on VLAN 30, and the
redirector while the tunnel is up, and what holds is Sliver's own check: a
client certificate from the server's authority and an operator token, both in
`gerrrt.cfg`.

`range_in` accepts by default, because a reverse shell has to reach `ragnarok`.
Nothing unplanned has to reach `gjallarhorn`, so this table drops by default:

| From | Admitted | Why |
| --- | --- | --- |
| Hicks, `10.0.50.0/24` | `22/tcp`, `31337/tcp` | The operator's shell, and Sliver's console |
| `phoenix`, `10.0.30.70` | `22/tcp` | This runbook's commands |
| The redirector, on `wg-c2` | `8443/tcp` over IPv4 | The implant listener. The port is `redteam-c2-infra`'s `teamserver_listener_port`; change both together |
| Anything arriving on `eth0` | ping, and IPv6 neighbour discovery | Diagnosis. Ping is from any address, so Hicks can too. No other IPv6 is admitted, router advertisements included |

Nothing else needs in. The guest has no exporter that anything scrapes,
Proxmox's guest agent does not use the network, and the WireGuard tunnel is
dialled from here, so its packets come back as replies. A remote-access peer
(`172.31.0.0/24`) is refused, and goes through `phoenix`.

Write the ruleset, on `gjallarhorn`:

```zsh
sudo tee /etc/nftables.conf >/dev/null <<'NFT'
#!/usr/sbin/nft -f
# gjallarhorn's fence (ADR-0214): docs/runbooks/build-gjallarhorn.md section 4.
table inet c2_in
delete table inet c2_in
table inet c2_in {
  chain input {
    type filter hook input priority filter; policy drop;
    iif "lo" accept
    ct state established,related accept
    ct state invalid drop
    # The redirector: the implant listener's port, and nothing else.
    iifname "wg-c2" meta nfproto ipv4 tcp dport 8443 accept
    iifname "wg-c2" drop
    # VLAN 30's leg. Each accept names eth0, so a tunnel under any other
    # name is admitted to nothing.
    iifname "eth0" ip saddr 10.0.50.0/24 tcp dport { 22, 31337 } accept
    iifname "eth0" ip saddr 10.0.30.70 tcp dport 22 accept
    iifname "eth0" icmp type echo-request accept
    iifname "eth0" ip6 hoplimit 255 icmpv6 type { nd-neighbor-solicit, nd-neighbor-advert } accept
  }
  # It routes for nobody, whatever ip_forward says.
  chain forward {
    type filter hook forward priority filter; policy drop;
  }
}
NFT
```

1. Check it, then load it:

   ```zsh
   sudo nft -c -f /etc/nftables.conf && sudo nft -f /etc/nftables.conf && sudo nft list table inet c2_in
   ```

   It is live now, but not yet at boot. Keep this session open until step 3.
2. Test it from three places. Each command but the `nc` one prints one number: `0` is
   connected, `1` is refused because nothing listens there (or the guest is
   off), and `124` is no answer in five seconds, which is the fence. A failed
   `ssh` prints `255`.

   From a Mac on Hicks, a new login, not one that shares an old connection:

   ```zsh
   ssh -o ControlPath=none gerrrt@10.0.30.33 true; echo $?
   ```

   From `phoenix`, the same command. Both print `0`.

   From the same Mac, the console:

   ```zsh
   nc -vz -G 5 10.0.30.33 31337
   ```

   `succeeded`, or `Connection refused` while no Sliver server is running:
   either means the fence let Hicks through. `Operation timed out` means it did
   not, so stop and check the Hicks rule.

   From `alexander`, another host on VLAN 30, `sshd` and then the console:

   ```zsh
   timeout 5 bash -c '</dev/tcp/10.0.30.33/22'; echo $?
   ```

   ```zsh
   timeout 5 bash -c '</dev/tcp/10.0.30.33/31337'; echo $?
   ```

   Both print `124`. `sshd` is listening, so that is the fence and not an absent
   service. With the guest up, a `0` or a `1` means the packet got through: stop,
   the fence is not holding. Before the fence, `alexander` gets `0` on `22`.

   If a login from Hicks or `phoenix` fails, reboot the guest from the Mac
   (`phoenix` cannot reach `gandalf` over SSH) with `ssh gandalf 'qm reboot 132'`. It comes back without the ruleset, until
   step 3 has enabled it at boot. After that, turn it off through the guest
   agent, which needs no network:

   ```zsh
   ssh gandalf 'qm guest exec 132 -- systemctl disable --now nftables.service'
   ```

3. Only when all of those hold, have it load at boot, then reboot once and
   repeat step 2:

   ```zsh
   sudo systemctl enable nftables.service
   ```

   ```zsh
   sudo reboot
   ```

4. On a rebuilt guest, correct the date at the top of this section, and check
   that the `gjallarhorn` and redirector rows in
   [`security.md`](../security.md) still hold.

The fence goes by address, so it does not stop a host on VLAN 30 that forges
`phoenix`'s or a Hicks address. Keys and Sliver's certificate still hold there.

To take it off, `sudo systemctl disable --now nftables.service`, which also
clears the loaded rules.

From the Hicks workstation, connect with the `gerrrt.cfg` operator config from §2.

## 5. Verify

1. **The guest is where it should be.** On demand, VLAN 30 only, no `vmbr1` leg,
   from the Mac:

   ```zsh
   ssh gandalf 'qm config 132 | grep -E "^(net|onboot|tags)"'
   ```

   `net0` is on `vmbr0`, there is no `net1`, `onboot` is 0, and the tags include
   `on-demand`.
2. **The team server runs as its own user and survives a reboot.** On
   `gjallarhorn`:

   ```zsh
   systemctl is-enabled sliver.service && systemctl show -p User -p MainPID sliver.service && sudo ss -ltn 'sport = :31337'
   ```

   `enabled`, `User=sliver`, a non-zero `MainPID`, and a listener on
   `10.0.30.33:31337`. The console answers from `gerrrt.cfg` because the config
   and the daemon share one CA under `/var/lib/sliver` (§2).
3. **The tunnel is up and outbound.** On `gjallarhorn`:

   ```zsh
   ssh gerrrt@10.0.30.33 'sudo wg show wg-c2 && ip route get 1.1.1.1'
   ```

   `wg show` lists the redirector as the one peer with a recent handshake; the
   default route still leaves by VLAN 30, not the tunnel (only implant traffic
   rides it).
4. **It does not touch the estate's own network as C2.** `gjallarhorn` has no
   `vmbr1` leg and beacons nothing on VLAN 30; the lab-domain C2 stays the
   in-range Sliver of ADR-0095, so the SOC baseline is unchanged.
5. **The fence holds.** It is loaded, and will be at boot, on `gjallarhorn`:

   ```zsh
   systemctl is-enabled nftables.service; sudo nft list chain inet c2_in input | grep -c 'policy drop'
   ```

   `enabled` and `1`. From `alexander`, another VLAN 30 host, `sshd` does not
   answer:

   ```zsh
   timeout 5 bash -c '</dev/tcp/10.0.30.33/22'; echo $?
   ```

   `124`, a timeout. `0` is an open port and `1` a refusal by the guest itself;
   either means the fence is not holding. With the tunnel up, from the
   redirector, the same test against the tunnel address (`10.99.0.1` in
   `redteam-c2-infra`) prints `124` on `22` and on `31337`, and `0` on `8443`
   once the listener is started.
6. **An implant answers.** With the redirector up, deliver a test implant to an
   authorized external training target; it calls the redirector's `:443` and
   appears in the console. Lab, authorized-training and HackTheBox traffic only
   (ADR-0214) — never paid client work.

## 6. Per exercise: the redirector up and down

The redirector is not a standing host. Stand it up for a session and destroy it
after, from `redteam-c2-infra`:

- Up: `terraform apply` the redirector, then bring `wg-c2` up on `gjallarhorn`
  (§3) and start the listener.
- Down: stop the listener and `wg-c2`, then `terraform destroy` the redirector
  so no internet-exposed host is left between sessions.

`gjallarhorn` itself stays as it is between exercises — durable, powered off on
demand, its state intact.

## 7. Write it down

- `docs/network.md`: the `gjallarhorn` row and the range narrative are current.
- `docs/architecture.md`: the `gandalf` row names it.
- A changelog entry in `docs/changelog.d/`.
- If you add a *Built* banner here, say what happened: the build date and
  anything that differed.

## 8. Take it out

`tofu destroy -target='module.range_guest["gjallarhorn"]'` from `phoenix`, then
remove the `gjallarhorn` entry from `tofu/guests.tf` and its identity line in the
same pull request. In that pull request, also delete
`secrets/gjallarhorn.sops.yaml`, `secrets/gjallarhorn.example.yaml`, the
`gjallarhorn` rule in `.sops.yaml` and its two rows in
`controls/credentials.yaml`: `check_sops_rules.py` fails a rule that matches no
file, and `check_credentials.py` a row whose key is gone. Destroy any live
redirector from `redteam-c2-infra` first.

The state on the guest goes with it, but its backups do not
([ADR-0245](../adr/0245-back-up-gjallarhorn-beside-ragnarok.md)): they keep the
certificate authority, the loot and the guest's keys. Nothing expires them: the
prune job counts backups, not age, so once new ones stop, the last ones stay
until someone removes them. If
[`back-up-the-attack-vm.md`](back-up-the-attack-vm.md) has been run, take 132
out of the job on `gandalf`:

```zsh
ssh gandalf 'pvesh set /cluster/backup/range-nightly --vmid 130'
```

Then, in `golem`'s web UI, *Datastore → erebor → Content*, choose the `range`
namespace and remove the group `vm/132`. `gandalf`'s token cannot delete it. This
is permanent, so first restore anything worth keeping. The TrueNAS snapshots of
`erebor/pbs` still hold the chunks until they age out.

## 9. Lost the guest, or its key

Which half to follow depends on why:

- **The guest is lost or broken, nothing suggests anyone got into it, and it has
  a backup:** *Restore its state*.
- **Anything else:** *Rebuild with new values*. That is a guest or a key that may
  have been taken, or a guest with no backup, which is every case until
  [`back-up-the-attack-vm.md`](back-up-the-attack-vm.md) has been run.

### Restore its state

Not yet tested: there has been no backup to restore. It puts Sliver's state and
the guest's age key back on a new guest, so the `gerrrt.cfg` on Hicks and the
committed secrets file both still work.

1. Rebuild the guest: §1, then in §2 only the Sliver binary (the same version the
   lost server ran), the tools, the clone and `sops`, the `sliver` user and the
   unit. Do not run `make secrets-init`, do not start `sliver.service`, and do
   not cut a new operator config. Then load §4's fence.
2. Take the two things needed out of the backup, as root on `gandalf`. Use the
   command line: the web UI's *File Restore* gives a VM's directory only as a ZIP,
   which leaves out symlinks. Log in with `ssh gandalf`, and keep this one shell
   for all of step 2. Both results are credentials, so they go in a directory only
   root can read:

   ```bash
   umask 077 && mkdir -p /root/gj-restore && cd /root/gj-restore
   ```

   Give the tool the storage's own token, fingerprint and key:

   ```bash
   export PBS_REPOSITORY='gandalf@pbs!gandalf@10.0.30.80:erebor' PBS_PASSWORD="$(cat /etc/pve/priv/storage/golem.pw)" PBS_FINGERPRINT="$(awk '/^pbs: golem$/ {f=1; next} /^[a-z]+:/ {f=0} f && $1 == "fingerprint" {print $2}' /etc/pve/storage.cfg)"
   ```

   List the backups, and pick the last one from before the loss:

   ```bash
   pvesm list golem --vmid 132
   ```

   Set it, without the `golem:backup/` in front:

   ```bash
   SNAP='vm/132/<time>'
   ```

   Find the root partition. Start at `/`, then go down into the disk's `.img.fidx`
   and its `part`, one level at a time, until a listing shows `var` and `home`:

   ```bash
   proxmox-file-restore list "$SNAP" / --ns range --keyfile /etc/pve/priv/storage/golem.enc
   ```

   Set that path. It looks like this, but the number may differ:

   ```bash
   ROOT='/drive-scsi0.img.fidx/part/1'
   ```

   Sliver's state, as a tar, which keeps owners, modes and symlinks:

   ```bash
   proxmox-file-restore extract "$SNAP" "$ROOT/var/lib/sliver" - --format tar --zstd true --ns range --keyfile /etc/pve/priv/storage/golem.enc > sliver.tar.zst
   ```

   And the age key:

   ```bash
   proxmox-file-restore extract "$SNAP" "$ROOT/home/gerrrt/.config/sops/age/keys.txt" - --ns range --keyfile /etc/pve/priv/storage/golem.enc > keys.txt
   ```

   Neither may be empty:

   ```bash
   ls -l /root/gj-restore
   ```

3. Send them to the guest from the Mac. The guest's fence refuses `gandalf`, and
   `-3` passes them through the Mac without writing them to its disk:

   ```zsh
   scp -3 gandalf:/root/gj-restore/sliver.tar.zst gandalf:/root/gj-restore/keys.txt gerrrt@10.0.30.33:
   ```

4. On `gjallarhorn`, put the age key back:

   ```zsh
   install -d -m 0700 ~/.config/sops/age && install -m 0600 ~/keys.txt ~/.config/sops/age/keys.txt && rm ~/keys.txt
   ```

   Then look at how the archive's paths start:

   ```zsh
   sudo apt-get install -y zstd && tar --zstd -tf ~/sliver.tar.zst | head
   ```

   If they start with `sliver/`, extract it into `/var/lib`. If they start with
   something else, change `-C` so the files land in `/var/lib/sliver` itself:

   ```zsh
   sudo tar --zstd -xpf ~/sliver.tar.zst -C /var/lib && sudo chown -R sliver:sliver /var/lib/sliver && sudo chmod 0700 /var/lib/sliver && rm ~/sliver.tar.zst
   ```

5. Start it, and check it is listening:

   ```zsh
   sudo systemctl daemon-reload && sudo systemctl enable --now sliver.service && sudo ss -ltn 'sport = :31337'
   ```

   Connect from Hicks with the **old** `gerrrt.cfg`. If it logs in and the
   profiles are there, the restore worked. If it is refused, the certificate
   authority did not come back: check the paths in step 4 before making new
   values.
6. The tunnel needs a key too. §3 makes a new one with the next redirector, so
   the old one does not have to come back.
7. Delete both copies from `gandalf`, from the Mac:

   ```zsh
   ssh gandalf 'rm -r /root/gj-restore'
   ```

### Rebuild with new values

If the guest may have been compromised, never restore its certificate authority,
its keys or the whole VM. Loot may be taken from a backup with *File Restore*,
and is untrusted: a backup taken after the compromise carries what was planted.

Without its old age key, a rebuilt `gjallarhorn` cannot open the committed
file. Nothing in it is worth opening: the rebuilt server has a new certificate
authority and an empty operator database, so it refuses the old `gerrrt.cfg`,
and the WireGuard key's only peer was a redirector that is gone. If the key may
have been taken rather than lost, destroy any live redirector first.

`make secrets-init` writes a key only over the placeholder, so reset the rule and
the file first. On the new guest, after §2's installs:

```zsh
cd ~/code/Gerrrt/HomeLab && sed -i '/path_regex: secrets\/gjallarhorn/,/age1/ s|age1[a-z0-9]*|REPLACE_WITH_GJALLARHORN_AGE_PUBLIC_KEY|' .sops.yaml && git diff .sops.yaml
```

The diff must be exactly one line, the `gjallarhorn` rule's key. If it is more,
`git checkout .sops.yaml` and make the edit by hand. Then:

```zsh
rm secrets/gjallarhorn.sops.yaml && make secrets-init STACK=gjallarhorn
```

Fill it with new values (§2, §3) and publish it as §3 does.
