# Runbook: Reprovision the dev workstations' operator access

**Target:** `devbox-linux` (171, `10.0.50.30`) and `devbox-win` (172,
`10.0.50.31`), the offensive dev workstations on Hicks (VLAN 50), on `Saruman`'s
`vmbr2` ([ADR-0216](../adr/0216-put-the-offensive-dev-vms-on-hicks-not-the-range.md)).

**Time:** about ten minutes. Nothing here installs an OS.

**You will need:** `phoenix` with the toolchain
([`provision-lab-guests.md`](provision-lab-guests.md)), root on `Saruman`, and
the operator's own workstation **public** keys (the laptop's and the desktop's)
to hand.

**Before this:** the clone itself, which
[`provision-lab-guests.md`](provision-lab-guests.md) covers (the `/pool/dev`
grant, the `vmbr2` SDN grant, the `identities.auto.tfvars` MAC lines, the
targeted `plan`/`apply`). This runbook is only the operator access that a clone
does **not** carry, and that a rebuild drops: the keys the operator logs in
with, and — on Windows — SSH, RDP and the firewall. Where a step is the same as
the general runbook, this one points there and keeps no second copy.

---

## 0. Why this is separate from the clone

The dev boxes are rebuildable by design — the work lives in git, not on the box
— so `devbox-*` carry no `backup` tag and are stood up and torn down at will. A
rebuild starts from the template, so anything injected into a live guest after
the clone is gone. The operator's own keys are exactly that, and before this
runbook existed they were hand-injected and lost on the next rebuild.

The two boxes fix it differently, because only one takes a cloud-init user:

| | How its keys persist | Where |
| --- | --- | --- |
| `devbox-linux` | cloud-init, from tofu | `var.dev_operator_key_files` → §2 |
| `devbox-win` | after the clone, by hand | this runbook, §3 |

A Windows clone takes no cloud-init user (`guests.tf` sets `ssh_keys = []` for
it), so tofu cannot place a key on it. §3 is the reproducible substitute: run it
once per rebuild.

## 1. Keep the public keys beside the credentials

Both boxes trust the **same** two workstation public keys. Keep each as a file on
`phoenix`, beside the other operator keys (`eden-garnet.pub`), so the checkout
stays the same on every host and no key material lands in the repo. Public keys
only — never a private key:

```zsh
ls -l ~/.config/proxmox/dev-*.pub
```

If they are not there yet, copy each workstation's `~/.ssh/<key>.pub` across to
`~/.config/proxmox/dev-laptop.pub` and `~/.config/proxmox/dev-desktop.pub` on
`phoenix`. One public key per file.

## 2. `devbox-linux` — bake the keys into cloud-init

Point `var.dev_operator_key_files` at those files. It defaults to empty, so
until it is set the box trusts only `phoenix`. The working copy on `phoenix` is
`tofu/identities.auto.tfvars` (gitignored, auto-loaded), the same file the MACs
live in — add one line:

```zsh
dev_operator_key_files = ["~/.config/proxmox/dev-laptop.pub", "~/.config/proxmox/dev-desktop.pub"]
```

Editing that file leaves the sops escrow a line behind until you re-run it
([`provision-lab-guests.md`](provision-lab-guests.md) §3); the box works
without it.

Then apply just the one guest. Load `phoenix`'s proxmox credentials with
`set -a` so they reach `tofu` as environment variables — a plain `source`
leaves them unexported and `tofu` cannot authenticate (a real snag, not a
nicety):

```zsh
cd /home/locke/code/Gerrrt/HomeLab && set -a; . ~/.config/proxmox/phoenix.env; set +a; tofu -chdir=tofu init -input=false && tofu -chdir=tofu plan -target='module.guest["devbox-linux"]'
```

The plan is an in-place change to that one guest — `0 to add, 1 to change, 0 to
destroy`. If it would destroy or replace the VM, or touch any other guest, stop.
Then re-run with `apply -auto-approve` in place of `plan`.

The apply reboots the guest to re-run cloud-init, and it comes back with a **new
SSH host key**, so the next login warns that the host identification changed.
Clear the old entry on every workstation that has reached it before:

```zsh
ssh-keygen -R 10.0.50.30
```

cloud-init rewrites `gerrrt`'s `authorized_keys` to `phoenix`'s key plus your
workstation keys on every build, so the access now survives a rebuild. Confirm:

```zsh
ssh gerrrt@10.0.50.30 'wc -l ~/.ssh/authorized_keys'
```

`phoenix` plus one line for each file in `dev_operator_key_files`.

## 3. `devbox-win` — place the keys, open SSH and RDP

Run this in the guest (an elevated PowerShell), once per rebuild. It is the same
set the clone cannot carry. Substitute your own workstation Hicks addresses in
the firewall scope; `10.0.50.0/24` is Hicks (`docs/network.md`).

Enable the SSH server and start it:

```powershell
Add-WindowsCapability -Online -Name OpenSSH.Server~~~~0.0.1.0; Set-Service sshd -StartupType Automatic; Start-Service sshd
```

Write the operator keys — the **same** public keys as §2, one per line — to the
administrators file, then lock it to `Administrators` and `SYSTEM` only (OpenSSH
on Windows refuses the file otherwise):

```powershell
notepad C:\ProgramData\ssh\administrators_authorized_keys
```

```powershell
icacls C:\ProgramData\ssh\administrators_authorized_keys /inheritance:r /grant 'Administrators:F' 'SYSTEM:F'
```

Turn on RDP with NLA:

```powershell
Set-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -Value 0; Set-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' -Name UserAuthentication -Value 1
```

Scope the firewall to your workstation(s) only — not the broad built-in groups.
Replace the addresses with your own:

```powershell
New-NetFirewallRule -DisplayName 'Lab SSH scoped' -Direction Inbound -Protocol TCP -LocalPort 22 -RemoteAddress 10.0.50.80,10.0.50.90,10.0.50.100 -Action Allow
```

```powershell
New-NetFirewallRule -DisplayName 'Lab RDP scoped' -Direction Inbound -Protocol TCP -LocalPort 3389 -RemoteAddress 10.0.50.80,10.0.50.90,10.0.50.100 -Action Allow
```

Set the `Administrator` password if the rebuild cleared it
(`net user Administrator *`). Visual Studio and the WinDbg/SDK debugging tools
are installed in-guest after the clone and are not this runbook's to place; see
the dev-range notes for the workload set.

Confirm from a workstation on Hicks:

```zsh
ssh Administrator@10.0.50.31 'hostname'
```

## 4. What a popped target still cannot reach

Nothing changes the one-way rule: morpheus passes Hicks into ImaginationLAN but
drops ImaginationLAN into Hicks (`docs/network.md`), so a dev box reaches a
range target while the target reaches nothing back. SSH and RDP here are open to
the operator's Hicks workstations only, which is why §3 scopes the rules by
address rather than leaving the built-in groups on.

---

## Record

| Date | What | Result |
| --- | --- | --- |
| 2026-12-21 | §2/§3 first written | `devbox-linux` keys moved from a live inject to `var.dev_operator_key_files`; `devbox-win` SSH/RDP/firewall captured as the per-rebuild step a Windows clone needs |
