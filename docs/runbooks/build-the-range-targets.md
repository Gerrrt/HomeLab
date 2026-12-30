# Runbook: Build the Defender-on Windows targets, `grendel` and `fafnir`

**Target:** two Windows targets on `gandalf`'s routeless internal bridge
`vmbr1`, with Microsoft Defender left on
([ADR-0215](../adr/0215-add-defender-on-windows-targets-on-gandalfs-no-egress-bridge.md)):

| Name | VMID | Template | OS | `vmbr1` address |
| --- | --- | --- | --- | --- |
| `grendel` | 103 | 911 | Windows 11 Pro | `172.30.30.103` |
| `fafnir` | 104 | 912 | Windows Server 2025 (eval) | `172.30.30.104` |

They are the attack surface the dev boxes feed: a loader built on `devbox-win`
([ADR-0216](../adr/0216-put-the-offensive-dev-vms-on-hicks-not-the-range.md)) is
thrown at a live, Defender-protected endpoint that nothing watches, so the only
feedback is Defender's own. They sit beside the hand-built Linux targets at
`172.30.30.100`–`.102` and, like them, have no route off `vmbr1`: a popped
target reaches nothing ([ADR-0014](../adr/0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md),
[ADR-0017](../adr/0017-buy-ifrit-for-iops-and-keep-the-range-disposable.md)).

Commands are single lines, written for zsh. Run each where its heading says.
Two Windows templates have to exist on `gandalf` first (§1), which is the long
part: each is a Windows Setup that runs for the better part of an hour.

> **Built 2026-12-20.** Templates 911 (33 min) and 912 (16 min) were built on
> `gandalf`, both targets applied in about ten minutes each, and both verified
> isolated with Defender on. The one thing that caught the run is in §2: the
> apply's agent wait does not end on `vmbr1` until the static address is set.

## 0. What is decided, and why

| What | Value | Why |
| --- | --- | --- |
| Guests | `grendel` (103, from 911) and `fafnir` (104, from 912) on `gandalf` | ADR-0215. A workstation and a server target |
| Bridge | `vmbr1` only, no estate leg | No egress, reachable only from `ragnarok` (ADR-0014) |
| Address | `172.30.30.103` / `.104`, static, no gateway, set in-guest | `vmbr1` runs no DHCP and a Windows clone honours no cloud-init network |
| Size | 2 cores; `grendel` 6 GiB / 64 GiB, `fafnir` 8 GiB / 60 GiB, on `range` | ADR-0215's 4–8 GiB; the templates' own disks |
| Power | On demand, tagged `target`, `windows`, `on-demand`; not `on_boot`, not backed up | Re-cloned from the template, not repaired (ADR-0017) |
| Defender | Left **on**. Signatures go stale with no egress; refresh is a deliberate, logged NIC move (§4) | That a payload meets a live endpoint defence is the whole point (ADR-0215) |
| Pool | None | The range uses no pool; `gandalf`'s token holds no pool grant (ADR-0116) |
| Local admin | The lab build password (`PKR_VAR_build_password`), not rotated | No ansible on a throwaway target; nothing joins it to the domain |

`grendel` and `fafnir` are Norse monsters, matching the range's other guests
(`ragnarok`, `fimbulwinter`). They are declared in `tofu/guests.tf` as
`module.range_target`, on `gandalf`'s aliased provider, from the same module
every guest here uses.

## 1. Templates 911 and 912 on `gandalf`, from `phoenix`

`gandalf` has had its own 911 and 912 since 2026-12-20, so this section is for a
rebuild. `Saruman`'s cannot be cloned here: a template belongs to one node.
Build them on `gandalf` the way 901 and 902
were ([`build-the-lab-templates.md`](build-the-lab-templates.md) §5,
[`build-fimbulwinter.md`](build-fimbulwinter.md) §1): the `gandalf` user, its CA
trusted on `phoenix`, and `gandalf.env` are already in place from those builds.

1. Put the three discs on `gandalf`'s `local`. `gandalf` cannot mount
   `smaug-iso`, so each is staged there as the Kali and Ubuntu ISOs were. The
   Windows installers are not plain `wget` URLs — the Windows 11 26H2 and Server
   2025 evaluation ISOs come from Microsoft's download pages, so fetch them to
   your Mac and copy them across. The VirtIO disc has a stable URL. In
   `gandalf`'s web UI **Shell**, as root, the VirtIO disc:

   ```zsh
   wget -q -P /var/lib/vz/template/iso https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/archive-virtio/virtio-win-0.1.302-1/virtio-win-0.1.302.iso
   ```

   From the Mac, the two Windows ISOs once they are downloaded, named exactly as
   the packer variables expect:

   ```zsh
   scp ~/Downloads/windows-11-26h2.iso root@10.0.30.30:/var/lib/vz/template/iso/windows-11-26h2.iso
   ```

   ```zsh
   scp ~/Downloads/windows-server-2025-eval.iso root@10.0.30.30:/var/lib/vz/template/iso/windows-server-2025-eval.iso
   ```

   Verify each against the hash `scripts/collect-iso-store-state.sh` holds for
   it (the same files `Saruman` builds from —
   [`build-the-lab-templates.md`](build-the-lab-templates.md) §1 gives each
   one's source of truth; Server 2025's eval media has no published hash and is
   trusted from its download). In `gandalf`'s **Shell**:

   ```zsh
   sha256sum /var/lib/vz/template/iso/windows-11-26h2.iso /var/lib/vz/template/iso/windows-server-2025-eval.iso /var/lib/vz/template/iso/virtio-win-0.1.302.iso
   ```

   Delete and refetch any file whose hash disagrees with its source. A hash that
   disagrees does not get built from.
2. On `phoenix`, load both env files, `phoenix.env` first (it exports
   `PKR_VAR_build_password`, which every Windows build validates;
   `gandalf.env` then overrides only the API):

   ```zsh
   set -a; . ~/.config/proxmox/phoenix.env; . ~/.config/proxmox/gandalf.env; set +a
   ```

3. Build 911, then 912 — **one at a time**, never both: two Windows installers
   at once is the IOPS burst ADR-0029 keeps the range clear of. Each names
   `gandalf`, the `range` pool and `gandalf`'s copies of the discs:

   ```zsh
   cd ~/code/Gerrrt/HomeLab && packer build -only='windows.proxmox-iso.win11-pro' -var node=gandalf -var disk_storage=range -var win11_iso_file=local:iso/windows-11-26h2.iso -var virtio_iso_file=local:iso/virtio-win-0.1.302.iso packer/
   ```

   ```zsh
   packer build -only='windows.proxmox-iso.ws2025-eval' -var node=gandalf -var disk_storage=range -var ws2025_iso_file=local:iso/windows-server-2025-eval.iso -var virtio_iso_file=local:iso/virtio-win-0.1.302.iso packer/
   ```

   Each ends by waiting through `gandalf`'s API for sysprep to power the guest
   off, then converts it to a template. As with the Ubuntu build
   ([`build-fimbulwinter.md`](build-fimbulwinter.md) §1), the generated answer
   disc Packer uploaded to `local` cannot be deleted by `gandalf`'s token
   (`403 Permission check failed (/storage/local, Datastore.Allocate)`), which
   is by decision. The template is already made. Remove the leftover seed by
   hand, using the `packer<digits>.iso` name the build printed, as root in
   `gandalf`'s **Shell**:

   ```zsh
   pvesm list local --content iso | grep packer
   ```

   ```zsh
   pvesm free local:iso/packerNNNNNNNNNN.iso
   ```

4. Prove each:

   ```zsh
   PROXMOX_NODE=gandalf scripts/packer-smoke.sh 911
   ```

   ```zsh
   PROXMOX_NODE=gandalf scripts/packer-smoke.sh 912
   ```

## 2. The guests, from `phoenix`

1. Add `grendel`'s and `fafnir`'s lines to `tofu/identities.auto.tfvars`, beside
   `ragnarok`'s, with the MACs the example gives them (`BC:24:11:00:00:67` and
   `:68`, the VMID in hex). No SMBIOS UUID: a target carries no bought Windows
   activation to keep stable across a rebuild. Then escrow the file again into
   `TOFU_GUEST_IDENTITIES` ([`provision-lab-guests.md`](provision-lab-guests.md)).
2. Load the env, `phoenix.env` first:

   ```zsh
   cd ~/code/Gerrrt/HomeLab && umask 077 && set -a && . ~/.config/proxmox/phoenix.env && . ~/.config/proxmox/gandalf.env && set +a
   ```

3. Plan and apply the two targets. `gandalf`'s token already carries `SDN.Use`
   on `vmbr1` ([`build-the-lab-templates.md`](build-the-lab-templates.md) §5's
   grant table), so there is no per-bridge grant to add as there was for the dev
   boxes' `vmbr2`. Plan each:

   ```zsh
   tofu -chdir=tofu plan -target='module.range_target["grendel"]' -target='module.range_target["fafnir"]' -out=targets.tfplan
   ```

   The plan must **create** two VMs and touch nothing else.
   `module.range_guest["ragnarok"]`, `["fimbulwinter"]` and `["gjallarhorn"]`
   must not appear: this pull request adds a sibling local and leaves theirs
   untouched. If the plan would replace 130, 131 or 132, stop.

   ```zsh
   tofu -chdir=tofu apply targets.tfplan && rm tofu/targets.tfplan
   ```

   The clone of a Windows template runs specialize and OOBE before its agent
   answers, so each apply waits a few minutes, as `devbox-win` did.

   > On `vmbr1` that wait does not end on its own. The guest module gates on the
   > agent reporting a routable address, and `vmbr1` has no DHCP, so the apply
   > sits at *still creating* even after the agent is answering (about nine
   > minutes in) and would taint the guest when it times out around fifteen. Set
   > each target's static address (§3) **while the apply is still waiting** — the
   > moment the agent reports it, the apply completes. Run §3 as soon as the
   > agents are up, in a second shell, not after the apply returns.

## 3. The static address, in-guest on each target

`vmbr1` has no DHCP and a Windows clone takes no cloud-init network, so each
target comes up on `vmbr1` with no address. Set the static one through the guest
agent, as root in `gandalf`'s web UI **Shell**. `grendel`:

```zsh
qm guest exec 103 -- powershell -NoProfile -Command "New-NetIPAddress -InterfaceAlias Ethernet -IPAddress 172.30.30.103 -PrefixLength 24"
```

`fafnir`:

```zsh
qm guest exec 104 -- powershell -NoProfile -Command "New-NetIPAddress -InterfaceAlias Ethernet -IPAddress 172.30.30.104 -PrefixLength 24"
```

No default gateway and no DNS, by design: the target must have no route off the
bridge. Confirm each took the address:

```zsh
qm guest exec 103 -- powershell -NoProfile -Command "Get-NetIPAddress -AddressFamily IPv4 | Where-Object IPAddress -like '172.30.30.*' | Select-Object IPAddress"
```

If the adapter is not named `Ethernet`, read its name first with
`qm guest exec 103 -- powershell -NoProfile -Command "Get-NetAdapter | Select-Object Name"`
and substitute it.

## 4. Defender posture, and refreshing signatures

Defender is left exactly as the template ships it: on. Confirm it is running
and note that real-time protection is enabled, as root in `gandalf`'s **Shell**:

```zsh
qm guest exec 103 -- powershell -NoProfile -Command "Get-MpComputerStatus | Select-Object AMRunningMode,RealTimeProtectionEnabled,AntivirusSignatureLastUpdated"
```

With no egress, `AntivirusSignatureLastUpdated` will fall behind. For most
evasion practice that is fine — the engine and its behavioural defences are the
target, not a signature race. **When a specific test needs current signatures,**
move the NIC to `vmbr0` long enough to update, then return it to `vmbr1`. This
is a deliberate, logged step, never a standing connection. As root in
`gandalf`'s **Shell** (`qm` is not on `phoenix`), move `grendel`'s NIC to
`vmbr0`. Change only the bridge: `qm set` replaces the whole option, and a value
without the MAC makes Proxmox mint a new one, which the next `tofu plan` reads
as drift against the MAC `tofu/guests.tf` pins
([`build-the-playground.md`](build-the-playground.md) §4 has the same warning):

```zsh
cur=$(qm config 103 | sed -n 's/^net0: //p'); qm set 103 --net0 "$(printf '%s' "$cur" | sed 's/bridge=vmbr1/bridge=vmbr0/')"
```

In the guest, give it a temporary DHCP lease, update, then re-seal:

```zsh
qm guest exec 103 -- powershell -NoProfile -Command "Set-NetIPInterface -InterfaceAlias Ethernet -Dhcp Enabled; Update-MpSignature"
```

Return the NIC to `vmbr1` and restore the static address (§3) the moment the
update finishes:

```zsh
cur=$(qm config 103 | sed -n 's/^net0: //p'); qm set 103 --net0 "$(printf '%s' "$cur" | sed 's/bridge=vmbr0/bridge=vmbr1/')"
qm config 103 | grep '^net0:'
```

The line it prints must carry the same `virtio=<MAC>` as before the move, with
`bridge=vmbr1`.

Leaving a target on `vmbr0` is the one way its isolation fails (ADR-0014), so
treat the move as a round trip you finish in one sitting.

## 5. Verify

1. **Isolation.** Two sides: `ragnarok`, the one host that shares `vmbr1`, can
   reach the targets at layer 2, and the targets reach nothing off the bridge.
   From `ragnarok`:

   ```zsh
   ping -c 2 172.30.30.103 && ping -c 2 172.30.30.104
   ```

   A target fresh from the template sits on Windows Firewall's **Public**
   profile, which blocks ICMPv4 echo, so by default this is 100% loss even
   though the target is up and `ragnarok` resolves its MAC — expected, not a
   fault. If a test wants the ping to answer, enable the rule per target and
   leave it off otherwise (the blocked echo is a realistic target posture), as
   root in `gandalf`'s **Shell**:

   ```zsh
   qm guest exec 103 -- powershell -NoProfile -Command "Enable-NetFirewallRule -Name FPS-ICMP4-ERQ-In"
   ```

   The isolation that matters is the other direction: the target can reach
   nothing off the bridge — confirm it has no default route, as root in
   `gandalf`'s **Shell**:

   ```zsh
   qm guest exec 103 -- powershell -NoProfile -Command "Get-NetRoute -DestinationPrefix 0.0.0.0/0 -ErrorAction SilentlyContinue"
   ```

   It prints nothing: a target with no default route has nowhere to beacon.
2. **Defender is live.** §4's `Get-MpComputerStatus` shows
   `RealTimeProtectionEnabled : True`. Drop EICAR into a folder and watch it be
   quarantined if you want the engine's own proof.
3. **A loader lands or does not.** From `devbox-win`, build a test payload and
   deliver it to the target over the bridge (RDP from `ragnarok`, or a share).
   Defender's verdict is the only feedback, which is the point.

## 6. Write it down

- Replace this runbook's intro note, if you add a *Built* banner, with what
  happened: the template build times, anything that differed.
- `docs/network.md`: the `grendel` and `fafnir` rows lose any *planned* note.
- `docs/architecture.md`: the `gandalf` row's target count is current.
- A changelog entry in `docs/changelog.d/`.

## 7. Take it out

`tofu destroy -target='module.range_target["grendel"]' -target='module.range_target["fafnir"]'`
from `phoenix`, then remove the `range_targets` entries from `tofu/guests.tf` and
the two identity lines in the same pull request. Nothing is lost: a target is
re-cloned from its template, which is the range's disposable posture (ADR-0017).
