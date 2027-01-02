# tofu

[![host: phoenix](https://img.shields.io/badge/host-phoenix-30363d?style=plastic)](../docs/network.md#imaginationlan--vlan-30--lab)
[![VLAN 30: ImaginationLAN](https://img.shields.io/badge/VLAN%2030-ImaginationLAN-2ea043?style=plastic)](../docs/network.md#imaginationlan--vlan-30--lab)
[![OpenTofu](https://img.shields.io/badge/OpenTofu-FFDA18?style=plastic&logo=opentofu&logoColor=black)](https://opentofu.org)
[![Proxmox VE](https://img.shields.io/badge/Proxmox%20VE-E57000?style=plastic&logo=proxmox&logoColor=white)](https://www.proxmox.com/en/proxmox-virtual-environment)

The lab's guests, cloned from [`packer/`](../packer/README.md)'s templates
through `Saruman`'s API, and `gandalf`'s for the range's guests, from
`phoenix` ([ADR-0076]). How to run it is
[`provision-lab-guests.md`][runbook]. This page is the map.

```bash
set -a; . ~/.config/proxmox/phoenix.env; set +a
tofu -chdir=tofu init
tofu -chdir=tofu plan -out=next.tfplan
tofu -chdir=tofu apply next.tfplan && rm tofu/next.tfplan
```

## What is here

- `versions.tf` pins tofu, `bpg/proxmox` and `random`, and sets the local
  backend at `state/lab.tfstate`. `.terraform.lock.hcl` pins the providers'
  hashes and is committed.
- `encryption.tf` encrypts state and plans with a passphrase from
  `phoenix.env`, and refuses to write either unencrypted. It is
  self-contained, because CI copies it as it stands to prove it.
- `providers.tf` reads the endpoint and the token from the environment, so
  neither is ever written to state.
- `guests.tf` lists the guests. The pools are derived from them, so a pool
  lives exactly as long as a guest in it does. It holds ADR-0029's six domain
  guests (150–155) and the second forest's `zodiark` (158, [ADR-0249], not
  built yet), in the `lab-domain` pool, #920's on-demand dotfiles
  VMs (191–198, [ADR-0090]), in the `dotfiles` pool, #921's always-on
  analyst workstation `garuda` (162, [ADR-0091]), in the `analyst` pool,
  #451's BloodHound guest `eden` (141, [ADR-0081]), in the `bloodhound` pool,
  ADR-0216's offensive dev workstations `devbox-linux` and `devbox-win`
  (171, 172, [ADR-0216]), in the `dev` pool on `vmbr2`, and the proof
  guest, 998, only under `-var proof=true`. On `gandalf`,
  through the provider's `gandalf` alias, it holds the range's attack VM
  `ragnarok` (130, [ADR-0116]), its BloodHound guest `fimbulwinter` (131,
  [ADR-0213]) and the Sliver team server `gjallarhorn` (132, [ADR-0214]),
  in no pool, and on `vmbr1` the Defender-on Windows targets `grendel` (103)
  and `fafnir` (104, [ADR-0215]), the web target `nidhogg` (105,
  [`build-nidhogg.md`](../docs/runbooks/build-nidhogg.md)) and the trial EDR
  server `garm` (106, [ADR-0250]). `scripts/finish-attack-vm.sh`
  finishes and proves `ragnarok` after every apply.
- `identities.auto.tfvars` holds each guest's MAC and SMBIOS UUID. It exists
  only on `phoenix`, is gitignored, and is escrowed in
  `secrets/tofu.sops.yaml`; `identities.auto.tfvars.example` shows its shape.
  `docs/security.md` does not publish full MACs.
- `modules/guest/` makes one full clone, with the flags the hand-built guests
  have: q35, OVMF and an EFI disk, a TPM on Windows, and the MAC and SMBIOS UUID
  each guest is given. It leaves `startup` alone: setting it takes
  `Sys.Modify` on `/`, so root on `Saruman` sets it after an apply.

## Rules this tree keeps

- **State is never plaintext, and never tracked.** `enforced = true` refuses a
  plaintext write. `.gitignore`, `scripts/check-tracked-artefacts.sh` and the
  `tfstate-plaintext` rule in `.gitleaks.toml` each catch a state that got
  out. `scripts/check-tofu-state-encryption.sh --self-test` proves every one
  of those can fail.
- **Full clones only**, because `packer build -force` rebuilds a template at
  the same VMID (ADR-0074).
- **The `lab-domain` guests keep their MACs and SMBIOS UUIDs.** `morpheus`'s
  reservations are keyed by MAC. The UUID does not carry the endpoints'
  Windows activation (measured 2026-10-10); it is kept so a rebuilt guest
  differs in nothing that need not change.
  A rebuild is
  [`build-the-lab-domain.md`'s](../docs/runbooks/build-the-lab-domain.md#rebuild-from-the-pipeline),
  and it destroys and applies with a `-target` per domain guest, so the
  pool's grant survives and no other guest in `module.guest` goes with them.
- **CI proves that the tree parses and that the encryption holds. `phoenix`
  proves that it applies.** `scripts/lint.sh` runs `fmt -check` and
  `validate`, and `scripts/self-tests.sh` runs the encryption proof. Both use
  the image `stacks/observability/compose.yaml` pins. A change here is only
  finished once the runbook's §4 has passed against a real apply.

[ADR-0090]: ../docs/adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md
[ADR-0081]: ../docs/adr/0081-run-bloodhound-ce-on-a-saruman-guest.md
[ADR-0116]: ../docs/adr/0116-build-the-range-attack-vm-with-opentofu-and-prove-it-with-a-script.md
[ADR-0213]: ../docs/adr/0213-give-the-range-its-own-bloodhound-guest-and-ship-zips-to-it.md
[ADR-0214]: ../docs/adr/0214-run-a-durable-sliver-team-server-behind-cloud-redirectors.md
[ADR-0215]: ../docs/adr/0215-add-defender-on-windows-targets-on-gandalfs-no-egress-bridge.md
[ADR-0250]: ../docs/adr/0250-trial-elastic-defend-on-the-range-for-one-campaign.md
[ADR-0216]: ../docs/adr/0216-put-the-offensive-dev-vms-on-hicks-not-the-range.md
[ADR-0249]: ../docs/adr/0249-build-the-second-forest-as-one-dc-with-the-trust-as-a-switch.md
[ADR-0076]: ../docs/adr/0076-provision-lab-guests-with-opentofu-and-encrypt-its-state-from-the-first-apply.md
[runbook]: ../docs/runbooks/provision-lab-guests.md
