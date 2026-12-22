# Runbook: Build `gjallarhorn`, the durable Sliver team server

**Target:** a durable Sliver C2 team server on `gandalf`, VLAN 30, that dials
out over WireGuard to a disposable cloud redirector
([ADR-0214](../adr/0214-run-a-durable-sliver-team-server-behind-cloud-redirectors.md),
which amends [ADR-0095](../adr/0095-run-sliver-as-the-range-c2-on-the-attack-vm.md)):

| Name | VMID | Template | OS | VLAN 30 address |
| --- | --- | --- | --- | --- |
| `gjallarhorn` | 132 | 901 | Ubuntu 26.04 LTS | `10.0.30.33` |

It is the second Sliver server in the estate and the opposite of the first.
The in-range Sliver of ADR-0095 is disposable, runs on `ragnarok`, never leaves
the estate, and exists for the SOC to catch. `gjallarhorn` is durable, keeps its
state, controls **external** training implants only, and reaches them over the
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
| Backup | None, by decision: its state is accepted as losable (2026-12-22, ADR-0017's note) | A lost guest is rebuilt from this runbook with new values for both secrets (§9); its loot and profiles are lost. Unlike `ragnarok`, it has no PBS job ([ADR-0211](../adr/0211-back-up-ragnarok-for-the-work-in-its-home-directory.md)) |
| Pool | None | The range uses no pool; `gandalf`'s token holds no pool grant (ADR-0116) |
| Secrets | `secrets/gjallarhorn.sops.yaml` — operator config and the WireGuard key. Its own key, one recipient, no backup | Its own, never in `redteam-c2-infra`, never rendered to a tracked file (ADR-0214). No estate key opens it, and both values are made again if the guest is lost |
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
   back the key up and to run `make up`. Do neither: the key has no backup by
   decision (§0), and this guest runs no stack.
3. **Not yet done: the systemd service.** The server is meant to run as a
   dedicated unit so its state survives a reboot (Sliver ships
   `sliver-server daemon`; data under `/var/lib/sliver`), but no unit file is
   written here yet, and nothing below enables one. Until a step that writes
   the unit and runs `systemctl enable --now` lands, nothing here makes the
   server come back after a reboot. The one command this step has today makes
   the operator config, on `gjallarhorn`, into memory rather than onto the disk:

   ```zsh
   sudo sliver-server operator --name gerrrt --lhost 10.0.30.33 --permissions all --save /dev/shm/gerrrt.cfg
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
   through the firewall. Then:

   ```zsh
   ssh gerrrt@10.0.30.33 'sudo systemctl enable --now wg-quick@wg-c2'
   ```

3. Start the Sliver HTTPS listener bound to the tunnel address, so implants that
   hit the redirector's `:443` are forwarded down to it. The listener profile is
   `redteam-c2-infra`'s; it names the redirector's public host as the implant
   callback and the tunnel address as the bind.

**While the tunnel is up, the redirector can reach every port `gjallarhorn`
listens on**, `sshd` and the operator console included. Binding a listener to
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

## 4. The operator console, meant for Hicks only

[ADR-0214](../adr/0214-run-a-durable-sliver-team-server-behind-cloud-redirectors.md)
has the multiplayer gRPC console answer Hicks and nothing else, as `ragnarok`'s
RDP does (ADR-0209). **That fence is not built.** `morpheus` cannot supply it:
it never sees traffic between two hosts on VLAN 30, and it lets all of Hicks
into the lab. `ragnarok`'s is an nftables table on the guest, and `gjallarhorn`
had no firewall rules at all when read on 2026-12-22. Until it has one, the
console answers any host on VLAN 30, and the redirector while the tunnel is up.
What holds is Sliver's own check: a client certificate from the server's
authority and an operator token, both in `gerrrt.cfg`.

From the Hicks workstation, connect with the `gerrrt.cfg` operator config from §2.

## 5. Verify

1. **The guest is where it should be.** On demand, VLAN 30 only, no `vmbr1` leg,
   from `phoenix`:

   ```zsh
   ssh gandalf 'qm config 132 | grep -E "^(net|onboot|tags)"'
   ```

   `net0` is on `vmbr0`, there is no `net1`, `onboot` is 0, and the tags include
   `on-demand`.
2. **The tunnel is up and outbound.** On `gjallarhorn`:

   ```zsh
   ssh gerrrt@10.0.30.33 'sudo wg show wg-c2 && ip route get 1.1.1.1'
   ```

   `wg show` lists the redirector as the one peer with a recent handshake; the
   default route still leaves by VLAN 30, not the tunnel (only implant traffic
   rides it).
3. **It does not touch the estate's own network as C2.** `gjallarhorn` has no
   `vmbr1` leg and beacons nothing on VLAN 30; the lab-domain C2 stays the
   in-range Sliver of ADR-0095, so the SOC baseline is unchanged.
4. **An implant answers.** With the redirector up, deliver a test implant to an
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
redirector from `redteam-c2-infra` first. The durable state goes with the guest,
by design: it is not re-cloned from a template like the disposable targets.

## 9. Lost the guest, or its key

The age key has no backup, so a rebuilt `gjallarhorn` cannot open the committed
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
