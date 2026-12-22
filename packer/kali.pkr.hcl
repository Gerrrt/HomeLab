# tpl-kali, VMID 902: the base for #421's attack VM. Below it, 910, the same
# build on Saruman for garuda (#921). `-only` picks one: kali.proxmox-iso.kali
# or kali.proxmox-iso.kali-saruman.
#
# BUILT on gandalf 2026-11-09, twice, each build smoke-tested (#790). It goes
# through gandalf's own API with gandalf's own token (gandalf.env, not
# phoenix.env), and its disk on `range`: build-the-lab-templates.md §5. The
# attack VM, ragnarok, is cloned from it by tofu/ and finished by
# scripts/finish-attack-vm.sh (ADR-0116).
#
# One of the three sources that use Packer's HTTP server, all of them Debian's
# installer: this, kali-saruman below and debian.pkr.hcl. Debian's installer
# reads a preseed from the install medium or from a URL, not from a second
# disc, so the seed is served from phoenix for the few seconds the installer
# fetches it. If phoenix's own firewall is on, it must admit the guest's DHCP
# address on the port below; build-the-lab-templates.md §5 says how.

source "proxmox-iso" "kali" {
  proxmox_url              = var.proxmox_url
  username                 = var.proxmox_token_id
  token                    = var.proxmox_token_secret
  insecure_skip_tls_verify = var.proxmox_insecure_skip_tls_verify
  node                     = var.kali_node

  vm_id                = 902
  vm_name              = "tpl-kali"
  template_name        = "tpl-kali"
  template_description = "Kali Linux, built by packer/kali.pkr.hcl on ${timestamp()}. Full clones only (ADR-0074)."
  tags                 = "template;linux"

  os              = "l26"
  machine         = "q35"
  bios            = "ovmf"
  cpu_type        = "host"
  cores           = 2
  sockets         = 1
  memory          = 4096
  scsi_controller = "virtio-scsi-single"
  qemu_agent      = true

  efi_config {
    efi_storage_pool = var.disk_storage
    efi_type         = "4m"
    # Off: Kali does not ship a Microsoft-signed shim for every kernel it
    # rolls, and a Secure Boot refusal on gandalf is a failure nobody watches.
    pre_enrolled_keys = false
  }

  disks {
    type         = "scsi"
    storage_pool = var.disk_storage
    disk_size    = "64G"
    format       = "raw"
    io_thread    = true
    discard      = true
    ssd          = true
  }

  # net0 only. The range NIC on vmbr1 (build-the-playground.md) is the clone's,
  # added when the attack VM is made from this template, not baked in here.
  network_adapters {
    model    = "virtio"
    bridge   = var.bridge
    firewall = false
  }

  boot_iso {
    type     = "ide"
    index    = "2"
    iso_file = var.kali_iso_file
    unmount  = true
  }

  http_content = {
    # The desktop is 902's alone (ADR-0209): ragnarok is reached over RDP from
    # Hicks. 910 passes nothing, and garuda installs its own (§5b).
    "/preseed.cfg" = templatefile("${abspath(path.root)}/kali/preseed.cfg.pkrtpl", {
      ssh_public_key = trimspace(file(pathexpand(var.ssh_public_key_file)))
      extra_packages = "kali-desktop-xfce xrdp xorgxrdp"
    })
  }
  http_port_min = 8800
  http_port_max = 8800

  cloud_init              = true
  cloud_init_storage_pool = var.disk_storage
  cloud_init_disk_type    = "ide"

  # Kali's EFI GRUB: drop to the prompt and boot the text installer's kernel
  # with the preseed URL, rather than drive the graphical menu.
  boot_wait = "10s"
  boot_command = [
    "c<wait3s>",
    "linux /install.amd/vmlinuz auto=true priority=critical ",
    "preseed/url=http://{{ .HTTPIP }}:{{ .HTTPPort }}/preseed.cfg ",
    "debian-installer/locale=en_US.UTF-8 keyboard-configuration/xkb-keymap=us ",
    "netcfg/get_hostname=tpl-kali netcfg/get_domain= ",
    "--- quiet<enter><wait3s>",
    "initrd /install.amd/initrd.gz<enter><wait3s>",
    "boot<enter>",
  ]

  communicator         = "ssh"
  ssh_username         = "packer"
  ssh_private_key_file = pathexpand(var.ssh_private_key_file)
  ssh_timeout          = "60m"
}


# tpl-kali-saruman, VMID 910: the base for garuda, Defense's analyst
# workstation (#921, ADR-0091). The same Kali and preseed as 902, without
# 902's desktop (ADR-0209), built on
# Saruman instead: a template belongs to the node it was built on, and 902
# stays gandalf's. Its ISO is pinned by name, the 2026.2 installer on smaug-iso
# that scripts/collect-iso-store-state.sh hashes. 902's is the same installer,
# on gandalf's own local, because gandalf cannot mount smaug-iso.
#
# Accepted as it is (audit 2026-12-21, F0513): this source repeats 902's
# nearly line for line, and its boot_command is debian.pkr.hcl's too. A fix
# to one copy has to be made in each; one source with per-build overrides
# is left undone, so the build does not change.

source "proxmox-iso" "kali-saruman" {
  proxmox_url              = var.proxmox_url
  username                 = var.proxmox_token_id
  token                    = var.proxmox_token_secret
  insecure_skip_tls_verify = var.proxmox_insecure_skip_tls_verify
  node                     = var.node

  vm_id                = 910
  vm_name              = "tpl-kali-saruman"
  template_name        = "tpl-kali-saruman"
  template_description = "Kali Linux, built by packer/kali.pkr.hcl on ${timestamp()}. Full clones only (ADR-0074)."
  tags                 = "template;linux"

  os              = "l26"
  machine         = "q35"
  bios            = "ovmf"
  cpu_type        = "host"
  cores           = 2
  sockets         = 1
  memory          = 4096
  scsi_controller = "virtio-scsi-single"
  qemu_agent      = true

  efi_config {
    efi_storage_pool = var.disk_storage
    efi_type         = "4m"
    # Off, as on 902: Kali does not ship a Microsoft-signed shim for every
    # kernel it rolls.
    pre_enrolled_keys = false
  }

  disks {
    type         = "scsi"
    storage_pool = var.disk_storage
    disk_size    = "64G"
    format       = "raw"
    io_thread    = true
    discard      = true
    ssd          = true
  }

  # net0 only, and no range NIC ever: garuda is on the defended side.
  network_adapters {
    model    = "virtio"
    bridge   = var.bridge
    firewall = false
  }

  boot_iso {
    type     = "ide"
    index    = "2"
    iso_file = var.kali_saruman_iso_file
    unmount  = true
  }

  http_content = {
    "/preseed.cfg" = templatefile("${abspath(path.root)}/kali/preseed.cfg.pkrtpl", {
      ssh_public_key = trimspace(file(pathexpand(var.ssh_public_key_file)))
      extra_packages = ""
    })
  }
  http_port_min = 8800
  http_port_max = 8800

  cloud_init              = true
  cloud_init_storage_pool = var.disk_storage
  cloud_init_disk_type    = "ide"

  # Debian's two fixes (debian.pkr.hcl), for the same installer on the same
  # host: the disk before the installer, and 20s for OVMF to fail the empty
  # disk before the `c` is typed.
  boot = "order=scsi0;ide2"

  # Kali's EFI GRUB: drop to the prompt and boot the text installer's kernel
  # with the preseed URL, rather than drive the graphical menu.
  boot_wait = "20s"
  boot_command = [
    "c<wait3s>",
    "linux /install.amd/vmlinuz auto=true priority=critical ",
    "preseed/url=http://{{ .HTTPIP }}:{{ .HTTPPort }}/preseed.cfg ",
    "debian-installer/locale=en_US.UTF-8 keyboard-configuration/xkb-keymap=us ",
    "netcfg/get_hostname=tpl-kali-saruman netcfg/get_domain= ",
    "--- quiet<enter><wait3s>",
    "initrd /install.amd/initrd.gz<enter><wait3s>",
    "boot<enter>",
  ]

  communicator         = "ssh"
  ssh_username         = "packer"
  ssh_private_key_file = pathexpand(var.ssh_private_key_file)
  ssh_timeout          = "60m"
}

build {
  name = "kali"
  sources = [
    "source.proxmox-iso.kali",
    "source.proxmox-iso.kali-saruman",
  ]

  provisioner "shell" {
    execute_command = "sudo -E sh -eu '{{ .Path }}'"
    inline = [
      "apt-get update",
      "DEBIAN_FRONTEND=noninteractive apt-get -y install cloud-init qemu-guest-agent",
      "systemctl enable qemu-guest-agent",
      # #1127: a clone's first boot can come up with no cloud-init at all,
      # so no user, no key and the template's hostname. cloud-init is started
      # by its own generator, which links cloud-init.target into
      # multi-user.target at boot, and on garuda's first boot that generator
      # was cut off after ds-identify had found the NoCloud drive. Measured
      # on 2026-10-10, before this change: cloud-init did not run on 2 of 7
      # first boots of 910. On garuda's, sslh's generator (sslh comes with
      # kali-linux-headless) aborted beside it, with no /etc/sslh, and on
      # its second boot did not. What cuts the generator off is not proved,
      # so the fix is the two changes together, and they were proved together
      # (12 of 12 first boots with cloud-init after the rebuild); neither has
      # been shown to close it alone:
      #   - link cloud-init.target into multi-user.target here. This is the
      #     part that makes cloud-init start whatever cuts the generator off,
      #     because cloud-init no longer depends on the generator finishing.
      #     ds-identify then cannot switch cloud-init off, which nothing here
      #     needs: every clone gets a NoCloud drive (tofu/modules/guest,
      #     packer-smoke.sh);
      #   - mask sslh's generator, as systemd allows: a /dev/null link of the
      #     same name in /etc. It removes the abort seen beside the cut, which
      #     helps only if that abort is the cause; it is kept because nothing
      #     here uses sslh. The package stays, so the metapackages keep their
      #     dependency and nothing is autoremoved.
      "mkdir -p /etc/systemd/system-generators /etc/systemd/system/multi-user.target.wants",
      "ln -sf /dev/null /etc/systemd/system-generators/systemd-sslh-generator",
      "ln -sf /usr/lib/systemd/system/cloud-init.target /etc/systemd/system/multi-user.target.wants/cloud-init.target",
      "apt-get clean",
      # The preseed's eth0 DHCP stanza is the build's network only. Left in
      # the template, ifupdown raised it beside cloud-init's static stanza on
      # a static-only clone, dhcpcd got no lease on vmbr1, fell back to
      # 169.254.x.x and added `default dev eth0 scope link`: a target with a
      # default route, which build-the-playground.md §8 check four fails
      # (found 2026-11-09 on gandalf, a throwaway clone of 902). Every clone
      # gets a NoCloud drive, so cloud-init writes each NIC's stanza, DHCP
      # included. Removing the file does not take down the running build's
      # eth0. The installer's ens18 stanza in /etc/network/interfaces stays:
      # no ens18 exists on Kali (eth0 naming, see the preseed), so ifupdown
      # never raises it.
      "rm -f /etc/network/interfaces.d/eth0",
      "rm -f /etc/ssh/ssh_host_*",
      "cloud-init clean --logs --machine-id",
    ]
  }

  provisioner "shell" {
    execute_command = "sudo -E sh -eu '{{ .Path }}'"
    skip_clean      = true
    inline = [
      "rm -f /etc/sudoers.d/90-packer",
      "userdel -f -r packer || true",
    ]
  }
}
