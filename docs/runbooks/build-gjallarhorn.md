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
| Backup | None, by decision: its state is accepted as losable (2026-12-22, ADR-0017's note) | A lost guest is rebuilt from this runbook and `secrets/gjallarhorn.sops.yaml`; loot and profiles made since are lost. Unlike `ragnarok`, it has no PBS job ([ADR-0211](../adr/0211-back-up-ragnarok-for-the-work-in-its-home-directory.md)) |
| Pool | None | The range uses no pool; `gandalf`'s token holds no pool grant (ADR-0116) |
| Secrets | `secrets/gjallarhorn.sops.yaml` — operator config and the WireGuard key | Its own, never in `redteam-c2-infra`, never rendered to a tracked file (ADR-0214) |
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

2. **Not yet done: the systemd service.** The server is meant to run as a
   dedicated unit so its state survives a reboot (Sliver ships
   `sliver-server daemon`; data under `/var/lib/sliver`), but no unit file is
   written here yet, and nothing below enables one. Until a step that writes
   the unit and runs `systemctl enable --now` lands, nothing here makes the
   server come back after a reboot. The one command this step has today makes
   the operator config:

   ```zsh
   ssh gerrrt@10.0.30.33 'sudo sliver-server operator --name gerrrt --lhost 10.0.30.33 --save /tmp/gerrrt.cfg'
   ```

   Keep `gerrrt.cfg` out of the repo: it is an operator credential. Fold it into
   `secrets/gjallarhorn.sops.yaml` (below), and copy it to the Hicks workstation
   that runs the console.
3. Record the server's secrets in `secrets/gjallarhorn.sops.yaml` on `phoenix` —
   the operator config and, once §3 generates it, the WireGuard private key.
   This file is encrypted with the estate's age recipients and is never rendered
   to a tracked path; `redteam-c2-infra` never carries it.

## 3. The outbound tunnel and the disposable redirector

The redirector is `redteam-c2-infra`'s to define and stand up; its exact
Terraform is in that repo. The estate side is only that `gjallarhorn` dials the
tunnel out and runs its HTTPS implant listener bound to the tunnel address.

1. In `redteam-c2-infra`, `terraform apply` the redirector for this exercise
   (DigitalOcean recommended, Vultr an alternative — ADR-0214). It returns the
   redirector's public IP and its WireGuard public key, and listens on public
   `:443`, forwarding to the tunnel.
2. On `gjallarhorn`, bring up a WireGuard interface that dials the redirector.
   Generate the key pair, put the private key in `secrets/gjallarhorn.sops.yaml`,
   and write `/etc/wireguard/wg-c2.conf` with the redirector as the single peer:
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

The tunnel is **outbound** over VLAN 30's open egress, so no `rdr` and no
inbound rule is added to `morpheus`. A `172.31.0.0/24` remote-access peer
(ADR-0042) is a different path in the other direction; do not confuse the two.

## 4. The operator console, Hicks only

The multiplayer gRPC console answers Hicks and nothing else, as `ragnarok`'s RDP
does (ADR-0209). Bind the operator listener to `10.0.30.33` and let `morpheus`'s
VLAN-30 policy admit the Hicks workstation alone to it; it is never exposed to
the range or the internet. From the Hicks workstation, connect with the
`gerrrt.cfg` operator config from §2.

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
same pull request, and delete `secrets/gjallarhorn.sops.yaml`. Destroy any live
redirector from `redteam-c2-infra` first. The durable state goes with the guest,
by design: it is not re-cloned from a template like the disposable targets.
