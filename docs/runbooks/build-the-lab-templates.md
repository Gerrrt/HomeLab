# Runbook: Build the lab's VM templates with Packer, from `phoenix`

**Target:** templates 901, 903–912 on `Saruman`, built from
`phoenix` through the Proxmox API. 902, Kali, is built on `gandalf`, the
range host, through `gandalf`'s own API (§5, first built 2026-11-09). `gandalf`
also has its own 901 ([`build-fimbulwinter.md`](build-fimbulwinter.md) §1), 911
and 912 ([`build-the-range-targets.md`](build-the-range-targets.md) §1), because
a template belongs to one node. 910 is the same Kali build on `Saruman`, for
`garuda` (§5b, [ADR-0091](../adr/0091-put-a-kali-purple-analyst-workstation-on-saruman.md)). 903 (Debian), 904 (Fedora), 905 (openSUSE
Tumbleweed), 906 (Arch), 907 (Alpine), 908 (Gentoo) and 909 (NixOS) are the
dotfiles OS layers' templates
([ADR-0090](../adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md),
[#920](https://github.com/Gerrrt/HomeLab/issues/920)), all seven new Linux
templates. 907 and 908 start from their projects' cloud images, not an
ISO: §4b.

**Time:** an evening the first time, most of it Windows Setup running
unattended. After that, a rebuild is one command per template and about forty
minutes of waiting for each Windows one.

**You will need:**

- a shell on `phoenix` as the user that owns `~/.config/proxmox/phoenix.env`;
- a root shell on `Saruman`, for §2 and §2b only;
- the installer ISOs already on `local:iso/`, which §2b copies onto
  `smaug-iso` and lists: `windows-server-2025-eval.iso` and the VirtIO disc
  from [`build-the-lab-domain.md`](build-the-lab-domain.md) §1, and the Ubuntu
  26.04 live-server ISO from
  [`build-the-lab-guest.md`](build-the-lab-guest.md) §1. Windows 11 is downloaded again as 26H2, because the
  March ISO's hash is no longer published. The Debian 13 netinst, the
  Fedora Server 44 netinst, the Tumbleweed NET ISO and the Arch ISO are
  fetched from their publishers in §2b;
- a machine that can SSH to `Saruman` as root, for §2b's install of the daily
  checksum run. `phoenix` cannot.

**Before this:** `phoenix`, built by
[`build-the-jumpbox.md`](build-the-jumpbox.md), with the token from its §4
working.

**After this:** [`LabWindowsEvaluationExpiring`](../../stacks/lab/prometheus/rules/lab.rules.yaml)
has an answer that is a command (§8), and #445's OpenTofu has templates to
clone.

This builds what
[ADR-0074](../adr/0074-build-the-lab-templates-with-packer-from-phoenix.md)
decided for [#440](https://github.com/Gerrrt/HomeLab/issues/440). The HCL is in
[`packer/`](../../packer/README.md).

---

## 0. What is decided, and why

| | Decision | Why this and not the obvious alternative |
| --- | --- | --- |
| Where it runs | `phoenix`, through the API on 8006 | It is the only host admitted to the hypervisor's API, and the only one meant to build machines (ADR-0043). There is no SSH to `Saruman` from here, and nothing in this runbook needs it |
| VMIDs | 901 Ubuntu, 902 Kali, 903 Debian, 904 Fedora, 905 openSUSE, 906 Arch, 907 Alpine, 908 Gentoo, 911 Windows 11 Pro, 912 Server 2025 eval. 909 NixOS. 910 Kali on `Saruman`, for `garuda` (§5b). 917 and 918 are 907's and 908's staging templates (§4b) | The 900s hold no address. Guests keep "VMID is the last octet" |
| Clones | **Full, never linked** | A rebuild runs `packer build -force`, which destroys the template at the same VMID. A linked clone would stop that, or break |
| Windows SID | `sysprep /generalize` as each build's last step | Every clone takes a new machine SID at first boot. Two DCs cloned from one template would otherwise share one, and a member whose SID matches a DC's cannot join |
| Windows RTC | `localtime=0`, set by `wait-for-sysprep.sh` once sysprep has stopped the VM | Proxmox presents an `ostype=win*` guest's RTC in `Saruman`'s local time (Pacific) unless told otherwise. The guests run on UTC and Windows reads the RTC in its own zone, so without it every clone boots 8 hours behind until w32time steps the clock, and Kerberos fails until then (#1868). A full clone copies the flag. Neither `bpg/proxmox` nor the Packer builder sets it |
| Answer files | On a generated CD (`cidata` for Ubuntu and Arch, `OEMDRV` for Fedora and openSUSE, `ANSWERS` for Windows) | Nothing has to listen on `phoenix`. The Debian installer, which both Kali and Debian use, is the exception: it cannot read a second disc, so its preseed is served over HTTP (§5) |
| Credential | `phoenix.env`, mode 600, not in git | `phoenix` holds no age key (ADR-0043), so a SOPS file is one it could not read |
| What a template holds | OS, VirtIO drivers, guest agent, cloud-init (Linux) | Addresses, names, joins and the licence gauge belong to the guest. They are #448's |

## 1. Packer, on `phoenix`

The release CI lints with, and nothing newer: `packer/versions.pkr.hcl` requires
`~> 1.16.0`, and HashiCorp's apt repository would install whatever is newest on
the day (ADR-0074). Take the `linux_amd64` zip and check it against the
`SHA256SUMS` published beside it, as `provision-lab-guests.md` §1 does for tofu:

```bash
sudo apt-get install -y curl jq unzip xorriso
V=$(sed -nE 's|.*image: hashicorp/packer:([0-9.]+)@.*|\1|p' ~/code/Gerrrt/HomeLab/stacks/observability/compose.yaml)   # the tag compose.yaml pins
[ -n "$V" ] \
  && cd /tmp \
  && curl -fsSLO "https://releases.hashicorp.com/packer/${V}/packer_${V}_linux_amd64.zip" \
  && curl -fsSLO "https://releases.hashicorp.com/packer/${V}/packer_${V}_SHA256SUMS" \
  && grep " packer_${V}_linux_amd64.zip$" "packer_${V}_SHA256SUMS" | sha256sum -c - \
  && unzip -o "packer_${V}_linux_amd64.zip" packer \
  && sudo install -m 755 packer /usr/local/bin/packer \
  && packer version
```

One chain, so a failed download or a checksum that does not match stops it
before anything is unpacked or installed.

- **`xorriso`** builds the answer discs. Without it Packer fails with "could
  not find a supported CD ISO creation command" after it has already created
  the VM.
- **`jq`** is for `scripts/packer-smoke.sh` in §6.
- **If `packer` came from apt before**, remove it and its repository, or the
  next `apt upgrade` puts a second, unpinned binary on `PATH`:
  `sudo apt-get remove -y packer && sudo rm -f /etc/apt/sources.list.d/hashicorp.list /usr/share/keyrings/hashicorp.gpg`.
  Then `command -v packer` should print `/usr/local/bin/packer`.
- **A bump** starts with Dependabot moving the `packer` image in
  `stacks/observability/compose.yaml`. `V=` above reads that tag, so it never
  lags; the bumps of 2026-11-08 left a literal `V=` two releases behind, and
  `phoenix` with them. `required_version` moves in the same PR for a new
  minor release, which fails `packer init` until it does. After the merge,
  rerun this block on `phoenix`, and the same for `tofu` in
  `provision-lab-guests.md` §1.

Then fetch the plugin `packer/versions.pkr.hcl` pins:

```bash
cd ~/code/Gerrrt/HomeLab && git pull && packer init packer/
```

## 2. What the token is missing, on `Saruman`

`PhoenixBuilder` as `build-the-jumpbox.md` §4 made it reaches `local` and
`local-lvm`, and every guest disk here is on `large_data`. Packer also asks the
guest agent for the address, which Proxmox VE 9 gates behind a privilege of
its own:

```bash
pveum acl modify /storage/large_data --users phoenix@pve --roles PhoenixBuilder
pveum role modify PhoenixBuilder --append 1 --privs "VM.GuestAgent.Audit"
```

Packer uploads each build's answer disc to `local` and deletes it at the
end, and deleting a volume is `Datastore.Allocate`. That privilege also
deletes any volume and edits a storage's configuration, and `PhoenixBuilder`
is granted on `large_data`, where the domain's disks live. So it goes in a
role of its own, granted on `local` alone. Without it every build leaves its
answer disc behind, and the Windows one carries the build password (found
2026-10-02, when the first Ubuntu build could not clean up):

```bash
pveum role add PhoenixIsoCleanup --privs "Datastore.Allocate"
pveum acl modify /storage/local --users phoenix@pve --roles PhoenixIsoCleanup
pveum acl list | grep phoenix
```

**Then make `phoenix` verify the API's certificate.** Packer and
`scripts/packer-smoke.sh` both check TLS, because the token travels in a header,
and a guest on VLAN 30 answering for `10.0.30.20` would collect it otherwise.
The attack VM shares that segment.

**First, check what `Saruman` actually serves.** Its API certificate should
be the one signed by the cluster's own CA. If
`/etc/pve/local/pveproxy-ssl.pem` exists, `pveproxy` serves that custom
certificate instead, and on 2026-10-02 it did: a hand-made one from
September 2025, issued by OpenSSL's placeholder `Internet Widgits Pty Ltd`
and naming only `10.0.0.208`, the host's address before it moved. On
`Saruman`:

```bash
echo | openssl s_client -connect 10.0.30.20:8006 2>/dev/null | openssl x509 -noout -issuer -ext subjectAltName
```

The issuer must be `PVE Cluster Manager CA`, and the names must include
`10.0.30.20`. If either is wrong, keep a copy of any custom certificate,
regenerate the node's own from `/etc/hosts` (check the host's line there
first, because this reads it), and stop serving the custom one. Restarting
`pveproxy` drops open web-UI sessions and touches no guest:

```bash
cp -a /etc/pve/local/pveproxy-ssl.pem /etc/pve/local/pveproxy-ssl.key /root/ 2>/dev/null; pvecm updatecerts --force && pvenode cert delete && systemctl restart pveproxy
```

**Then trust the cluster CA on `phoenix`.** It is public, so copying it
carries no secret; only the key beside it in `/etc/pve` is secret. `phoenix`
cannot SSH to `Saruman`, so relay it from a workstation that reaches both:

```bash
ssh saruman cat /etc/pve/pve-root-ca.pem | ssh phoenix 'cat > ~/saruman-pve-root-ca.crt'
```

On `phoenix`, the subject must be the same `PVE Cluster Manager CA` the
`s_client` line printed as issuer. Then install it and prove it with no
`-k`:

```bash
openssl x509 -in ~/saruman-pve-root-ca.crt -noout -subject -enddate
sudo install -m 0644 ~/saruman-pve-root-ca.crt /usr/local/share/ca-certificates/saruman-pve-root-ca.crt && sudo update-ca-certificates && rm -f ~/saruman-pve-root-ca.crt
set -a; . ~/.config/proxmox/phoenix.env; set +a
printf 'header = "Authorization: PVEAPIToken=%s=%s"\n' "${PROXMOX_TOKEN_ID}" "${PROXMOX_TOKEN_SECRET}" \
  | curl -K - -fsS "${PROXMOX_URL}/version"
```

A version, not `SSL certificate problem`. **Check this before a build, not
during one.** Packer checks the name before the chain, so a host serving the
wrong certificate *and* a `phoenix` without the CA shows only the name error,
and the second problem appears after the first is fixed.

That is ADR-0043's rule applied: **privileges are added to the role, and the
role is never granted at `/`**. If a build fails with
`Permission check failed (/…, Some.Privilege)`, add that privilege the same
way, rerun, and **write the privilege into this section** before closing the
terminal. That list is the token's scope, and nobody can argue about a scope
that was never written down.

Found on the first build (fill in):

| Privilege | Path | What asked for it |
| --- | --- | --- |
| `Datastore.AllocateSpace` (role) | `/storage/large_data` | every disk, EFI disk and TPM state |
| `VM.GuestAgent.Audit` | `/vms` | Packer's address lookup, `scripts/packer-smoke.sh` |
| `Datastore.Allocate` (`PhoenixIsoCleanup`, its own role) | `/storage/local` | deleting the answer disc a build uploaded. Not added to `PhoenixBuilder`, which would grant it on `large_data` too |
| `Datastore.Audit` (`PVEAuditor`, read-only) | `/storage/smaug-iso` | attaching the installers from the ISO store, §2b step 5 |

## 2b. The installers, on `smaug-iso`, on `Saruman`

`packer/variables.pkr.hcl` names the installers on `smaug-iso`, the ISO store
[ADR-0072](../adr/0072-put-the-iso-store-on-smaug-over-nfs-to-saruman-alone.md)
put on `erebor/iso`, and not on `local`. Kali is only a partial exception:
template 902 builds on `gandalf`, which the store does not admit, so 902's
installer is placed on `gandalf` (§5). Template 910's Kali build runs on
`Saruman` from `smaug-iso` like the rest, so its installer is on the store,
placed and checked in §2b below. The store's export trusts an
address, and Packer does not check an ISO it is handed from storage, so every
file on it is hashed once a day against the list in
[`scripts/collect-iso-store-state.sh`](../../scripts/collect-iso-store-state.sh),
and `IsoChecksumMismatch` pages if one changes. A build from the store is only
as trustworthy as that list, so the list is written here, once, with care.

1. **Copy them onto the share**, as root on `Saruman`. They were uploaded to
   `local` for `build-the-lab-domain.md` §1 (the Windows and VirtIO discs) and
   `build-the-lab-guest.md` §1 (the Ubuntu live-server ISO), and the copies
   there stay until a build from the store has worked:

   ```bash
   cd /var/lib/vz/template/iso && cp -n ubuntu-26.04.1-live-server-amd64.iso windows-server-2025-eval.iso /mnt/smaug-iso/template/iso/
   ```

   **Windows 11 is not copied, it is downloaded again.** The `windows-11.iso`
   on `local` is from March 2026, an earlier release whose hash Microsoft no
   longer publishes, so nothing outside this estate can vouch for it. Take
   the current English 64-bit ISO from Microsoft's Windows 11 download page
   in a browser. Upload it through the Proxmox UI to **`smaug-iso`**, then
   rename it on `Saruman` to the name the list and Packer use:

   ```bash
   cd /mnt/smaug-iso/template/iso && mv -n Win11_*English_x64*.iso windows-11-26h2.iso && sha256sum windows-11-26h2.iso
   ```

   The templates then carried a newer Windows than `carbuncle` and `siren`,
   which were built from the March ISO. That was expected, and it resolved
   when #448 re-cloned them from 911 on 2026-10-10.

   **The dotfiles installers are fetched straight onto the share** (#920).
   Nothing on `local` holds them, and the list carries the publishers' own
   hashes, so the file placed must be the published one:

   ```bash
   cd /mnt/smaug-iso/template/iso && \
     wget -nc https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/debian-13.7.0-amd64-netinst.iso && \
     wget -nc https://dl.fedoraproject.org/pub/fedora/linux/releases/44/Server/x86_64/iso/Fedora-Server-netinst-x86_64-44-1.7.iso && \
     wget -nc https://download.opensuse.org/tumbleweed/iso/openSUSE-Tumbleweed-NET-x86_64-Snapshot20261007-Media.iso && \
     wget -nc https://geo.mirror.pkgbuild.com/iso/2026.10.01/archlinux-2026.10.01-x86_64.iso && \
     wget -nc https://releases.nixos.org/nixos/26.05/nixos-26.05.11576.7c8764b7c7b0/nixos-minimal-26.05.11576.7c8764b7c7b0-x86_64-linux.iso && \
     wget -nc https://cdimage.kali.org/current/kali-linux-2026.2-installer-amd64.iso
   ```

   The last is template 910's Kali installer (§5b). Template 902's copy on
   `gandalf` is separate and is placed there in §5.

   Tumbleweed's snapshot ISOs leave the mirror within days, so the copy on
   the share is the only one of that snapshot. A rebuild that wants it again
   takes a newer snapshot under its own name ("Changing an ISO later",
   below), with its own signed `.sha256`.

   Once Debian's `current` moves past 13.7.0, the file is under
   `cdimage.debian.org/cdimage/archive/13.7.0/` instead, or take the new
   point release under its own name ("Changing an ISO later", below).

   The VirtIO disc is already there as `virtio-win-0.1.302.iso`, from
   `build-the-nas.md` §5b's test upload. If `local` holds a `virtio-win.iso`,
   compare the two with `sha256sum`. If they differ, the domain was built with
   another driver version, and that is worth knowing before the templates
   change it.

2. **Hash them, and check each hash against its publisher.** On `Saruman`:

   ```bash
   cd /mnt/smaug-iso/template/iso && sha256sum -- *.iso
   ```

   | ISO | Check against |
   | --- | --- |
   | `ubuntu-26.04.1-live-server-amd64.iso` | `SHA256SUMS` beside it on `releases.ubuntu.com`, signed by Ubuntu's CD image key |
   | `virtio-win-0.1.302.iso` | Fedora publishes no ISO hash, only MD5s of its RPMs. Download the same ISO from `fedorapeople.org` over HTTPS **on another host**, hash it there, and compare. That vouches for the copy through a second network path |
   | `windows-11-26h2.iso` | The SHA-256 table on Microsoft's Windows 11 download page, English 64-bit. The list carries Microsoft's value itself, so a download that differs reads `mismatch` |
   | `windows-server-2025-eval.iso` | Microsoft publishes none for the evaluation media. Compare it with the copy on `local`, and record that it is trusted from its download, not from a published hash |
   | `debian-13.7.0-amd64-netinst.iso` | `SHA256SUMS` beside it on `cdimage.debian.org`, signed by the Debian CD signing key `DF9B 9C49 EAA9 2984 3258 9D76 DA87 E80D 6294 BE9B` |
   | `Fedora-Server-netinst-x86_64-44-1.7.iso` | The release's `CHECKSUM` file beside it, clearsigned by Fedora 44's primary key `36F6 12DC F27F 7D1A 48A8 35E4 DBFC F71C 6D9F 90A6` |
   | `openSUSE-Tumbleweed-NET-x86_64-Snapshot20261007-Media.iso` | The `.sha256` beside it, with its `.sha256.asc` signed by the openSUSE Project Signing Key `AD48 5664 … 29B7 00A4`. Check that fingerprint against the key `build.opensuse.org` publishes for `openSUSE:Factory`, not only against the keys on the ISO |
   | `archlinux-2026.10.01-x86_64.iso` | `sha256sums.txt`, and the ISO's own detached `.sig` from the release key `3E80 CA1A … 5444 9A5C`, which is the fingerprint `archlinux.org/download` publishes. Fetch the key by WKD (`gpg --locate-external-key pierre@archlinux.org`) |
   | `nixos-minimal-26.05.11576.7c8764b7c7b0-x86_64-linux.iso` | NixOS publishes no signature for its ISOs, only a SHA-256 over HTTPS. Check that `channels.nixos.org`'s `latest-…iso.sha256` and the release's own `.sha256` on `releases.nixos.org` agree, and that the download matches both |
   | `kali-linux-2026.2-installer-amd64.iso` | `SHA256SUMS` on `cdimage.kali.org/current`, signed by the Kali Linux Archive Automatic Signing Key. Check that key's fingerprint against the one kali.org's download docs publish |

   **A hash that disagrees with its source does not go in the list.**
   Download the ISO again instead. Each line's comment in the list names
   what it was checked against, so the next reader knows how much to trust
   it. Where nothing outside this estate can vouch for a file, as with the
   evaluation media, the comment says that too.

3. **Write the list** into `EXPECTED` in
   `scripts/collect-iso-store-state.sh`, `sha256sum`'s own format, one line
   per ISO. Its self-test refuses a malformed line, and CI runs it. Commit it.

4. **Install the check**, from a machine that can SSH to `Saruman` as root.
   `phoenix` cannot:

   ```bash
   make install-agent-collectors AGENT=root@10.0.30.20 ARGS='--only iso-store-state'
   ```

   The installer starts one run straight away. That run reads every ISO, so
   it takes minutes, and the `.prom` appears when it finishes. Then:

   ```bash
   cat /var/lib/node_exporter/textfile_collector/iso-store-state.prom
   ```

   `homelab_iso_store_mounted` must be `1`, and every ISO must say
   `state="match"`. Any `unlisted` file is one step 3 missed.

5. **Let `phoenix` read the store, and nothing more.** Attaching an ISO needs
   `Datastore.Audit` on its storage. `PVEAuditor` carries that and no write
   privilege, so the only way onto the store stays root on `Saruman`:

   ```bash
   pveum acl modify /storage/smaug-iso --users phoenix@pve --roles PVEAuditor && pveum acl list | grep smaug-iso
   ```

6. **After the first build from the store works (§4),** remove the
   installers from `local`, the March `windows-11.iso` included. Two copies
   of an installer are two things to keep identical, and only one of them is
   checked. If an earlier copy put `windows-11.iso` on the share too, delete
   it there now: it is not on the list, so it reads `unlisted`.

**Changing an ISO later** is all six steps for that file, in the same
order: copy, hash, check it against its source, list, reinstall, build. What
the daily check says before the list is updated depends on the file's name:

- **A new name**, such as a new version, reads `unlisted`, and the name it
  replaces reads `missing`. Both are `IsoStoreUnexpected`, a warning.
- **The same name, overwritten**, reads `mismatch`, and `IsoChecksumMismatch`
  pages, critical. A deliberate replacement under the old name looks
  exactly like a tampered one, and that is intended. Put new versions under
  new names, as the ones here are, and this case is only ever tampering.

## 3. The build password, on `phoenix`

The Windows builds log in as the built-in Administrator to provision, and a
clone boots with the same password until
[`ansible/`](../../ansible/README.md)'s `base` role rotates it. Nothing outside
the console can use it in the meantime: a clone's only way in is OpenSSH,
key-only, admitting `phoenix` alone ([ADR-0077](../adr/0077-configure-the-lab-domain-with-ansible-from-phoenix.md)).
Add it to the file that already holds the token:

```bash
umask 077
printf 'PKR_VAR_build_password=%s\n' "$(openssl rand -base64 24 | tr -d '/+=' | cut -c1-20)"'Aa1!' \
  >> ~/.config/proxmox/phoenix.env
```

`packer/variables.pkr.hcl` refuses one shorter than 14 characters or holding
any of `< > & " '`, because it is pasted verbatim into two XML answer files.
Every build validates every variable, so the Linux builds need it set too.

## 4. Build

```bash
cd ~/code/Gerrrt/HomeLab
set -a; . ~/.config/proxmox/phoenix.env; set +a
packer build -only='ubuntu.*' packer/
packer build -only='windows.proxmox-iso.ws2025-eval' packer/
packer build -only='windows.proxmox-iso.win11-pro' packer/
packer build -only='fedora.*' packer/
packer build -only='debian.*' packer/   # after §5 step 1 admits port 8800
packer build -only='opensuse.*' packer/
packer build -only='arch.*' packer/
packer build -only='nixos.*' packer/
```

One at a time. Two Windows installers at once is the IOPS burst ADR-0029
budgets against, on the pool the domain's guests live on.

What each one does, so a stall can be placed:

- **Ubuntu** drops to GRUB's prompt and types the kernel line. Subiquity then
  finds `cidata`, installs unattended, and reboots. Packer waits for SSH as
  `packer` with `phoenix`'s key. `packer/ubuntu/prune.sh` purges the
  server seed's services no clone uses (VMware tools, ModemManager, snapd,
  thermald, multipath, iSCSI, kdump, udisks2), takes the installer's
  `autoinstall` off the kernel line, and fails the build if any of that is
  left. Packer then upgrades, turns off X11 forwarding, takes `lxd` out of
  cloud-init's default user groups, and wipes cloud-init's state, machine-id
  and host keys. `packer/ubuntu/no-initramfs-network.sh` then rebuilds every
  initramfs without networking, so a clone does not ask the lab's DHCP server
  for an address while it boots, and fails the build if one still has it. It
  prints a `dracut[E]` line for `dyn-netconf`, which is the omit working.
  It then deletes the `packer` user.
- **Fedora** picks "Install Fedora" from the GRUB menu, whose default is
  the media check. Anaconda finds `ks.cfg` on the `OEMDRV` disc by itself,
  installs Server unattended in text mode, and reboots. The rest is
  Ubuntu's: upgrade, wipe, delete `packer`.
- **Debian** is Kali's build with Debian's netinst (§5): GRUB's prompt, the
  kernel line with the preseed URL on `phoenix`'s port 8800, then the same
  wipe. It needs §5 step 1's firewall rule for the length of the build, and
  nothing else in §5, because it builds on `Saruman` from `smaug-iso`.
- **openSUSE** drops to the installer's GRUB prompt and boots linuxrc with
  `autoyast=label://OEMDRV/autoinst.xml`. YaST installs from the mirror
  unattended and reboots, and the rest is Ubuntu's. Tumbleweed's NET ISO is
  still YaST, not Agama; if a later snapshot switches, the profile and the
  boot line both change.
- **Arch** boots the live ISO with no boot command. The ISO's own cloud-init
  reads `cidata` and lets Packer in as root with `phoenix`'s key, and
  `packer/arch/install.sh` partitions, pacstraps and configures the disk.
  There is no build user to delete, because the build never ran in the
  installed system.
- **NixOS** boots the minimal ISO, which logs in at the console by itself.
  After 90 s the boot command types three things at that shell: `phoenix`'s
  key for root, the fixed `cloud_image_build_address` (the ISO runs no
  guest agent), and `systemctl start sshd`. Packer then runs
  `packer/nixos/install.sh`: partitioning, `nixos-generate-config` and
  `nixos-install` with `packer/nixos/configuration.nix`. The ISO's `nixos`
  channel is kept, because dotfiles-NixOS rebuilds from channels. It
  mounts with each filesystem's type named: the ISO had not loaded ext4, and
  `mount`'s own detection tried the root partition as FAT. It shares `.99`
  with §4b's builds, so do not run it beside them.
- **Alpine and Gentoo** are not in this list. They start from cloud images,
  not ISOs: §4b.
- **Windows** presses a key at "Press any key to boot from CD". Setup loads
  `vioscsi` and `NetKVM` from the VirtIO disc, installs, and logs in once as
  Administrator. `bootstrap.ps1` from the answer disc installs the guest
  tools, then opens WinRM over HTTPS on 5986, to `phoenix` alone. Packer
  finds the address through the agent,
  uploads the clone's answer file and `SetupComplete.cmd`, and runs sysprep.

**When a Windows build stalls at "Waiting for WinRM",** open the VM's console
in the Proxmox UI from Hicks:

- **"No bootable option or device was found" under "Press any key to boot
  from CD or DVD":** the boot command missed the prompt, so Setup never
  started. The VM shows no disk writes, and Packer would wait out its
  two-hour `winrm_timeout`. Stop the build with Ctrl-C, which deletes the VM,
  and run it again. Since #846 the boot command presses a key every second
  for thirty seconds, so this should not happen again; if it does, the
  prompt arrived later than that.
- **No disk to install to:** the driver paths missed. Check the VirtIO disc's
  folder names against `driver_dir` in `packer/windows.pkr.hcl`.
- **Sitting at the desktop with no network:** `NetKVM` did not load.
- **Desktop, network up, still no WinRM:** `bootstrap.ps1` failed. The copy
  on the `ANSWERS` drive has `phoenix`'s address filled in, so run it from
  there in a PowerShell window to see why.
- **WinRM listening, Packer still waiting:** the build is running somewhere
  other than `phoenix`. The `packer-winrm-https` rule admits `10.0.30.70`
  (`phoenix_address`) and nothing else.

**If sysprep fails,** `C:\Windows\System32\Sysprep\Panther\setuperr.log` names
the culprit. On Windows 11 it is almost always a Store app updated for
Administrator during the build, which `bootstrap.ps1` exists to prevent.

## 4b. Alpine and Gentoo, from their projects' cloud images

Neither has an installer to answer: Alpine's is typed at a console, and
Gentoo's is a stage3 compiled by hand. Both publish signed cloud-init images,
so the image is the install
([ADR-0090](../adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md)
decision 2).

1. **Import, as root on `Saruman`.** It downloads the image, refuses one whose
   SHA-256 differs from the pin in the script, and imports it unchanged as a
   staging template, 917 or 918:

   ```bash
   scripts/import-cloud-template.sh alpine --force
   scripts/import-cloud-template.sh gentoo --force
   ```

   A newer image is a new pin. Verify its signature first, against a key
   found off the image. The script's header names both keys and where to
   find them.

2. **Build, on `phoenix`, one at a time.** Both builds give their clone the
   same fixed address, `cloud_image_build_address` (`.99`), because neither
   image carries a guest agent to report one:

   ```bash
   packer build -force -only='alpine.*' packer/
   packer build -force -only='gentoo.*' packer/
   ```

   Packer generates a key for the session and puts it on the clone's
   cloud-init drive for the image's own default user (`alpine`, `gentoo`).
   It installs the agent and what the layer needs, deletes that user, and
   converts the result. Alpine takes about a minute. Gentoo takes about
   twelve: `emerge-webrsync`, then `git` and the agent from Gentoo's binary
   host.

What the first builds found (2026-10-09), so a stall can be placed:

- **The clone does not boot** ("No bootable option"): the builder's default
  SCSI controller is `lsi`, which OVMF cannot boot. The sources set
  `virtio-scsi-single`.
- **The smoke test treats it as Windows**: the builder writes `ostype other`
  unless told otherwise. The sources set `os = "l26"`.
- **`apk` or `emerge` cannot lock its database**: cloud-init is upgrading
  packages at first boot. The sources turn that off and wait for cloud-init.
- **Alpine: `DNS: transient error`**: with a static address, Alpine writes no
  `resolv.conf`. The build writes it.
- **Alpine: a `limine-efi-updater` trigger fails**: that is `apk upgrade` on
  this image. The build does not upgrade; a newer image is a new pin.
- **Gentoo is systemd**: its only cloud image uses the 23.0 systemd profile,
  while dotfiles-Gentoo defaults to OpenRC. `dot-gentoo` tests the layer on
  systemd.

## 5. Kali, on `gandalf` (and Debian's port, now)

Tracked as [#790](https://github.com/Gerrrt/HomeLab/issues/790). Not on `Saruman`: the attack VM lives on `gandalf`, and a template belongs to one
node. The preseed is served over Packer's HTTP server on port 8800 of
`phoenix`, because Debian's installer reads one from a URL or its own medium,
not from a second disc.

> **Ran 2026-11-09** ([#790](https://github.com/Gerrrt/HomeLab/issues/790),
> [#421](https://github.com/Gerrrt/HomeLab/issues/421)). The first build took
> 10 min 33 s and the `-force` rebuild 10 min 41 s. `packer-smoke.sh 902`
> passed after each. `gandalf`'s 10 s `boot_wait` was enough with no boot
> order, unlike 910 on `Saruman`. The clone `ragnarok` then read `running`
> with 0 failed units and no account expiring at the epoch, the check
> [#1196](https://github.com/Gerrrt/HomeLab/issues/1196) owed 902.

**902 carries `ragnarok`'s desktop** since [ADR-0209](../adr/0209-keep-ragnarok-on-as-a-desktop-that-reaches-hackthebox.md):
`kali-desktop-xfce`, `xrdp` and `xorgxrdp`, from the preseed's
`extra_packages`, which 910's build leaves empty. A 902 built before then has
no desktop, and `finish-attack-vm.sh` stops on a clone of it with *xrdp is not
installed*. Rebuild 902 with step 3 below, prove it with step 4, then remake
`ragnarok` ([`build-the-playground.md`](build-the-playground.md) §5). The
desktop adds to the build's ten minutes.

The preseed writes `/etc/network/interfaces.d/eth0`, a DHCP stanza, so the
build has a network. The build's first provisioner deletes it before
templating, so a clone's network is only what cloud-init writes from its
`ipconfigN`. A template built before that change still holds the stanza. A
static-only clone of one raises DHCP beside its static address, and with no
DHCP server dhcpcd adds a `169.254.x.x` address and a link-local default
route ([`build-the-playground.md`](build-the-playground.md) §8). Rebuild 902
and 910 with this section and §5b to clear it.

1. Admit the guest to that port on `phoenix` for the length of the build:
   `sudo ufw allow from 10.0.30.0/24 to any port 8800 proto tcp`. Afterwards,
   `sudo ufw delete allow from 10.0.30.0/24 to any port 8800 proto tcp`.
   Debian's build (§4) needs this step and no other here. `ufw` is
   default-deny on `phoenix`
   ([ADR-0117](../adr/0117-give-phoenix-a-key-only-sshd-and-a-default-deny-inbound-policy.md)),
   so without the rule the installer times out fetching its preseed. On
   2026-11-09, before that ADR, `ufw` was inactive and there was nothing to
   open.
2. Give `phoenix` a user on `gandalf`, and trust `gandalf`'s CA on
   `phoenix`, as §2 did for `Saruman`. Unless `gandalf` joins `Saruman` in a
   cluster, it is its own API with its own users, so `phoenix@pve` there is a
   second user with the same name, not the same one. `phoenix`'s 8006 rule is
   already in `gandalf`'s `host.fw`
   ([`build-the-playground.md`](build-the-playground.md) §4).

   **The `gandalf` half ran 2026-11-09**
   ([#421](https://github.com/Gerrrt/HomeLab/issues/421)). The certificate
   was already the node's own: issuer `PVE Cluster Manager CA`, names
   including `10.0.30.30`, and no custom `pveproxy-ssl.pem`. The roles are
   [`build-the-jumpbox.md`](build-the-jumpbox.md) §4's list plus §2's
   `VM.GuestAgent.Audit`. `Pool.Allocate` and `Pool.Audit` are left out,
   because they are for OpenTofu's pools on `Saruman` and nothing on `gandalf`
   is provisioned that way. The grants are narrower than `Saruman`'s:

   | Role | Path | Why |
   | --- | --- | --- |
   | `PhoenixBuilder` | `/vms` | creating and templating 902 |
   | `PhoenixBuilder` | `/storage/range` | the template's disks, on the range pool ([ADR-0096](../adr/0096-fit-ifrits-range-disk-as-a-sata-ssd-in-the-tinys-bay.md)) |
   | `PhoenixBuilder` | `/storage/local` | the installer ISO |
   | `PhoenixBuilder` | `/sdn/zones/localnetwork/vmbr0` | the build NIC |
   | `PhoenixBuilder` | `/sdn/zones/localnetwork/vmbr1` | `ragnarok`'s range NIC, which `tofu/` attaches ([ADR-0116](../adr/0116-build-the-range-attack-vm-with-opentofu-and-prove-it-with-a-script.md)) ([`build-the-playground.md`](build-the-playground.md) §5). Kept 2026-11-09 |
   | `PVEAuditor` | `/nodes/gandalf` | read-only. Lower case, as `pvesh get /nodes` prints it |

   Nothing is granted on `local-lvm`, because the range's disks stay off the
   M.2. The `vmbr1` row was first left out, on the grounds that a token
   that can attach guests to the range bridge is a token that can put one
   there. It was granted anyway the same night, and kept by decision: the
   attack VM is remade by one command, and the token already holds `/vms`
   on a host whose only purpose is the range, so the bridge adds little.
   §8 of the playground runbook is still what proves what is on `vmbr1`.
   Nothing is granted for `PhoenixIsoCleanup`: Kali's build serves its preseed
   over HTTP and uploads no answer disc, so there is nothing to delete, and
   `Datastore.Allocate` would also delete any volume on `local` and edit its
   configuration. It was granted on 2026-11-09 and revoked the same day, from
   review. `pveum acl list | grep phoenix` is the check.

   **What `gandalf` holds is not quite that table, as of the build.** A
   second paste of the grants, from an older draft of this step, ran on
   `gandalf` the same night. It granted the `vmbr1` row, and it granted
   `PhoenixIsoCleanup` on `/storage/local` again. The token's effective
   privileges, read through `/access/permissions` after the build, still
   held `Datastore.Allocate` there. It buys nothing here, so it was revoked
   again that night, and `/access/permissions` confirmed it:

   ```bash
   pveum acl delete /storage/local --users phoenix@pve --roles PhoenixIsoCleanup
   ```

   The revoke left the role itself defined on `gandalf`, with no ACL using
   it. The 2026-11-22 audit found it there. Nothing on the range uses it, so
   delete it too:

   ```bash
   pveum acl list | grep -c PhoenixIsoCleanup
   pveum role delete PhoenixIsoCleanup
   pveum role list | grep -c PhoenixIsoCleanup
   ```

   Both counts should be `0`. Deleted on `gandalf` 2026-11-22.

   That paste went first into a zsh on `phoenix`, where `pveum` does not
   exist, and the paste handling turned every space after the first line
   into a literal `\s`. Nothing ran there. Paste into the node's **Shell**
   in the web UI, or an SSH session from Hicks. The two builds, the two
   smoke tests and `make-attack-vm.sh` asked for nothing beyond the live
   set.

   **The token is made at the build, by the person at the terminal**, so
   its secret goes straight to `phoenix` and is never in a transcript. On
   `gandalf`:

   ```bash
   pveum user token add phoenix@pve builder --privsep 0
   ```

   On `phoenix`, keep it in a file of its own,
   `~/.config/proxmox/gandalf.env` (mode 0600), with `PROXMOX_URL`,
   `PROXMOX_TOKEN_ID` and `PROXMOX_TOKEN_SECRET` pointing at
   `https://10.0.30.30:8006/api2/json`. For this build, source
   `phoenix.env` first and `gandalf.env` after it. `phoenix.env` exports
   `PKR_VAR_build_password`, which every build validates (§3), even Kali's.
   `gandalf.env` then overrides the three API variables. Rewriting
   `phoenix.env` instead would point the next `Saruman` build at `gandalf`.

   ```bash
   set -a; . ~/.config/proxmox/phoenix.env; . ~/.config/proxmox/gandalf.env; set +a
   ```

   Then trust `gandalf`'s CA: relay
   `/etc/pve/pve-root-ca.pem` as §2 does, under the name
   `gandalf-pve-root-ca.crt`, and prove it with the same `curl`, without
   `-k`.
3. Build, naming **`gandalf`'s** storage. The ISO is the 2026.2 installer
   on `gandalf`'s `local`, put there 2026-11-09 and checked against the hash
   in `scripts/collect-iso-store-state.sh`. It is `kali_iso_file`'s default.
   `disk_storage` defaults to `large_data`, which is `Saruman`'s pool, and
   the disk creation fails without the override:

   ```bash
   set -a; . ~/.config/proxmox/phoenix.env; . ~/.config/proxmox/gandalf.env; set +a
   packer init packer/
   packer build -force -only='kali.proxmox-iso.kali' -var disk_storage=range packer/
   ```

4. Prove it on `gandalf`, as §6 does on `Saruman`:

   ```bash
   PROXMOX_NODE=gandalf scripts/packer-smoke.sh 902
   ```

   Then run §8's second `-force` build and smoke test, which is #790's
   acceptance.

## 5b. Kali on `Saruman`, for `garuda`

910 is §5's build with four things changed, all in `kali.pkr.hcl`'s
`kali-saruman` source: the node is `Saruman`, the ISO is on `smaug-iso`, the
boot waits 20s, as Debian's does, and the preseed's `extra_packages` is empty,
so 910 carries no desktop (unlike 902 — above). The preseed is the same file. It is
[#921](https://github.com/Gerrrt/HomeLab/issues/921)'s template, and a
template belongs to one node, so 902 stays `gandalf`'s
([ADR-0091](../adr/0091-put-a-kali-purple-analyst-workstation-on-saruman.md)).

1. Open port 8800 on `phoenix` for the build, as §5 step 1 says. Delete the
   rule afterwards.
2. Build, then prove it:

   ```bash
   set -a; . ~/.config/proxmox/phoenix.env; set +a
   packer init packer/
   packer build -force -only='kali.proxmox-iso.kali-saruman' packer/
   scripts/packer-smoke.sh 910
   ```

   The ISO is `kali-linux-2026.2-installer-amd64.iso`, the file
   `scripts/collect-iso-store-state.sh` already hashes. A newer Kali is a
   new file name there and in `kali_saruman_iso_file`, never an overwrite.
3. Run §8's second `-force` build and smoke test.

`garuda` is then cloned from it by
[`build-the-analyst-workstation.md`](build-the-analyst-workstation.md).

## 6. Prove each template

```bash
scripts/packer-smoke.sh 901
scripts/packer-smoke.sh 912
scripts/packer-smoke.sh 911
scripts/packer-smoke.sh 903
scripts/packer-smoke.sh 904
scripts/packer-smoke.sh 905
scripts/packer-smoke.sh 906
scripts/packer-smoke.sh 907
scripts/packer-smoke.sh 908
scripts/packer-smoke.sh 909
scripts/packer-smoke.sh 910
```

Each run makes a full clone at VMID 999. For Linux, it gives the clone user
`smoke`, `phoenix`'s key and DHCP through cloud-init, boots it, and waits for
the agent to report an address. It then checks the hostname, SSHes in, and
checks that the build's `packer` user is gone: the build deletes it with
`|| true`, so a failed delete does not fail the build. Where the clone booted through a systemd initramfs, it checks the journal
shows no DHCP before switch-root; a clone of a `901` built before
`no-initramfs-network.sh` fails there. Finally it destroys the clone.

A Windows clone runs specialize and OOBE first. Its guest agent is disabled in
the template, and `SetupComplete.cmd` starts it as its last step, so the
agent's first answer means first-boot setup has finished. Allow ten minutes.
The script then SSHes in as `Administrator` with `phoenix`'s key, because that
is how [`ansible/`](../../ansible/README.md) reaches every guest
([ADR-0077](../adr/0077-configure-the-lab-domain-with-ansible-from-phoenix.md)).
A Windows 11 build that fails this has usually failed to fetch the OpenSSH
capability over the build's egress; `openssh.ps1` throws in that case. Its
hostname is sysprep's random one, because `ansible/` sets the real name.

## 7. The SID check — what generalising was for

Two clones of the Server template, kept running:

```bash
scripts/packer-smoke.sh 912 --vmid 998 --name sid-a --keep
scripts/packer-smoke.sh 912 --vmid 999 --name sid-b --keep
```

In each one's console, log in as Administrator with the build password and
run:

```powershell
(New-Object System.Security.Principal.NTAccount('Administrator')).Translate([System.Security.Principal.SecurityIdentifier]).AccountDomainSid.Value
```

**The two must differ.** If they match, the build did not generalise, and the
template must not be used for the domain. Then destroy both clones: run
`qm destroy 998 --purge` and `qm destroy 999 --purge` on `Saruman`, or use
the UI.

## 8. Rebuild — the real test, and the answer to the licence alert

The acceptance test for #440 is building the same template twice. Repeat §4 with
`-force`, which destroys the template at its VMID first:

```bash
packer build -force -only='windows.proxmox-iso.ws2025-eval' packer/
scripts/packer-smoke.sh 912
```

Then do the same for 901 and 911.

**When `LabWindowsEvaluationExpiring` fires,** this is the first half of the
answer. Rebuild 912, then rebuild the server from it as `build-the-lab-domain.md`'s
'Rebuild from the pipeline' section describes (it replaces §1 and the install
half of §2). On build day, record the new guest's `slmgr /dlv`
rearm count there, per ADR-0029. Sysprep's generalise spends a rearm on the
image, so the count a clone reports is the one to write down. The template's
count is not.

## 9. Write it down

On the day of the first successful build:

- §2's table: every privilege the build asked for.
- `docs/changelog.md`: the build and smoke times, the SID pair from §7, and
  the second build from §8.
- `docs/roadmap.md`: mark #440 done. Close #440 with a link to that entry.

## 10. Take it out

In the Proxmox UI, or from `phoenix`, destroy VMIDs 901 and 903–912 (910, the
`garuda` Kali template on `Saruman`, included), and the staging templates 917
and 918, after the dotfiles guests
cloned from 903–909 if they go too
([`test-the-dotfiles-layers.md`](test-the-dotfiles-layers.md)). No guest
depends on a template once cloned, because every clone is full. Then remove
the `large_data` ACL and `VM.GuestAgent.Audit` from §2 if nothing else uses
them, the `smaug-iso` ACL from §2b, and `PKR_VAR_build_password` from
`phoenix.env`. The ISOs and their daily check stay: the store is ADR-0072's,
not this runbook's.
