# tpl-win11-pro (911) and tpl-ws2025-eval (912): the bases for ADR-0029's six.
#
# Three discs per build, inside q35's two IDE slots plus one SATA:
#   ide2   the installer                  (on smaug-iso:iso/, checked daily)
#   ide0   virtio-win                     (on smaug-iso:iso/, checked daily) — Windows
#          ships no driver for virtio-scsi or virtio-net, and the guest agent
#          that tells Packer the address comes from this disc too
#   sata0  the answer disc, generated     (Autounattend.xml, bootstrap.ps1)
# ide3 does not exist on q35 (build-the-lab-domain.md §1), hence SATA.
#
# The last provisioner runs sysprep /generalize, so every clone takes a new
# machine SID at first boot. That, not rebuilding, is what lets a member join a
# domain whose two DCs were cloned from the same template (ADR-0074 part 3).

locals {
  # Microsoft's published generic installation key for Windows 11 Pro. It
  # selects the edition and activates nothing; the bought key is entered on
  # the guest. The evaluation image needs none. gitleaks reads it as a generic
  # API key; it is public by design, hence the inline allow.
  win11_generic_key = "VK7JG-NPHTM-C97JM-9MPGT-3V66T" # gitleaks:allow

  # The first-logon script: guest tools, then WinRM for Packer, which only
  # phoenix may reach (#846). A template only for the address.
  bootstrap = templatefile("${abspath(path.root)}/windows/scripts/bootstrap.ps1", {
    phoenix_address = var.phoenix_address
  })

  windows_answer_disc = {
    win11 = {
      "Autounattend.xml" = templatefile("${abspath(path.root)}/windows/autounattend.xml.pkrtpl", {
        image_name     = "Windows 11 Pro"
        product_key    = local.win11_generic_key
        driver_dir     = "w11"
        computer_name  = "TPL-WIN11"
        build_password = var.build_password
      })
      "bootstrap.ps1" = local.bootstrap
    }
    ws2025 = {
      "Autounattend.xml" = templatefile("${abspath(path.root)}/windows/autounattend.xml.pkrtpl", {
        # Desktop Experience, not Core (ADR-0029).
        image_name     = "Windows Server 2025 Standard Evaluation (Desktop Experience)"
        product_key    = ""
        driver_dir     = "2k25"
        computer_name  = "TPL-WS2025"
        build_password = var.build_password
      })
      "bootstrap.ps1" = local.bootstrap
    }
  }

  # "Press any key to boot from CD or DVD" lasts about five seconds, and when
  # it starts depends on how long OVMF spends on the empty system disk first,
  # which moves with the host's load. Three presses between seconds 3 and 5
  # missed it on 2026-10-07: 912 sat at "No bootable option or device was
  # found" with no disk written, and Packer waited out winrm_timeout. So press
  # once a second for thirty seconds instead, a window the prompt cannot fall
  # outside. A press after the CD has started is harmless: Windows Boot Manager
  # shows no menu for one entry, and Setup's pages are unattended.
  windows_boot_command = [join("", [for i in range(30) : "<spacebar><wait1s>"])]

  # phoenix's key, installed as the clones' only administrators' key by
  # openssh.ps1 (ADR-0077). Public; read at build time, never copied in here.
  phoenix_pubkey = trimspace(file(pathexpand(var.ssh_public_key_file)))

  unattend_oobe = templatefile("${abspath(path.root)}/windows/unattend-oobe.xml.pkrtpl", {
    build_password = var.build_password
  })

  # Each source's VMID, for wait-for-sysprep.sh, which runs on phoenix and asks
  # the API about the guest by number. The sources below read vm_id from here,
  # so there is one copy.
  vmids = {
    "win11-pro"   = 911
    "ws2025-eval" = 912
  }
}

source "proxmox-iso" "win11-pro" {
  proxmox_url              = var.proxmox_url
  username                 = var.proxmox_token_id
  token                    = var.proxmox_token_secret
  insecure_skip_tls_verify = var.proxmox_insecure_skip_tls_verify
  node                     = var.node

  vm_id                = local.vmids["win11-pro"]
  vm_name              = "tpl-win11-pro"
  template_name        = "tpl-win11-pro"
  template_description = "Windows 11 Pro, sysprep-generalised, built by packer/windows.pkr.hcl on ${timestamp()}. Full clones only (ADR-0074)."
  tags                 = "template;windows"

  # build-the-lab-domain.md §1's shape, which is ADR-0029's.
  os              = "win11"
  machine         = "q35"
  bios            = "ovmf"
  cpu_type        = "host"
  cores           = 2
  sockets         = 1
  memory          = 4096
  scsi_controller = "virtio-scsi-single"
  qemu_agent      = true

  efi_config {
    efi_storage_pool  = var.disk_storage
    efi_type          = "4m"
    pre_enrolled_keys = true
  }

  tpm_config {
    tpm_storage_pool = var.disk_storage
    tpm_version      = "v2.0"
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

  network_adapters {
    model    = "virtio"
    bridge   = var.bridge
    firewall = false
  }

  boot_iso {
    type     = "ide"
    index    = "2"
    iso_file = var.win11_iso_file
    unmount  = true
  }

  additional_iso_files {
    type     = "ide"
    index    = "0"
    iso_file = var.virtio_iso_file
    unmount  = true
  }

  additional_iso_files {
    type             = "sata"
    index            = "0"
    iso_storage_pool = var.iso_storage
    cd_label         = "ANSWERS"
    cd_content       = local.windows_answer_disc.win11
    unmount          = true
  }

  # OVMF shows "Press any key to boot from CD or DVD" for a few seconds.
  # The system disk, then the installer: the VirtIO and answer discs are not
  # bootable, and OVMF trying them first is what made the Ubuntu build miss
  # its boot prompt (packer/ubuntu.pkr.hcl). See local.windows_boot_command
  # for how the prompt is caught.
  boot         = "order=scsi0;ide2"
  boot_wait    = "1s"
  boot_command = local.windows_boot_command

  # HTTPS on 5986, admitting phoenix alone (bootstrap.ps1). The certificate
  # is one bootstrap.ps1 made a minute earlier, so there is nothing to verify
  # it against: winrm_insecure. TLS keeps the build password from a passive
  # listener on VLAN 30; it does not stop one in the middle (#846).
  communicator   = "winrm"
  winrm_username = "Administrator"
  winrm_password = var.build_password
  winrm_use_ssl  = true
  winrm_insecure = true
  winrm_timeout  = "2h"
}

# Accepted as it is (audit 2026-12-21, F0524): this source differs from the
# one above in about five values, and the connection and guest-shape lines
# recur in every template here. A shared change is made in each file; one
# base source with per-build overrides is left undone, so the build does not
# change.
source "proxmox-iso" "ws2025-eval" {
  proxmox_url              = var.proxmox_url
  username                 = var.proxmox_token_id
  token                    = var.proxmox_token_secret
  insecure_skip_tls_verify = var.proxmox_insecure_skip_tls_verify
  node                     = var.node

  vm_id                = local.vmids["ws2025-eval"]
  vm_name              = "tpl-ws2025-eval"
  template_name        = "tpl-ws2025-eval"
  template_description = "Windows Server 2025 Standard evaluation (Desktop Experience), sysprep-generalised, built by packer/windows.pkr.hcl on ${timestamp()}. Full clones only (ADR-0074)."
  tags                 = "template;windows"

  os              = "win11"
  machine         = "q35"
  bios            = "ovmf"
  cpu_type        = "host"
  cores           = 2
  sockets         = 1
  memory          = 4096
  scsi_controller = "virtio-scsi-single"
  qemu_agent      = true

  efi_config {
    efi_storage_pool  = var.disk_storage
    efi_type          = "4m"
    pre_enrolled_keys = true
  }

  tpm_config {
    tpm_storage_pool = var.disk_storage
    tpm_version      = "v2.0"
  }

  # 60G is the smallest of ADR-0029's server disks; titan and ramuh grow
  # theirs to 80G on the clone.
  disks {
    type         = "scsi"
    storage_pool = var.disk_storage
    disk_size    = "60G"
    format       = "raw"
    io_thread    = true
    discard      = true
    ssd          = true
  }

  network_adapters {
    model    = "virtio"
    bridge   = var.bridge
    firewall = false
  }

  boot_iso {
    type     = "ide"
    index    = "2"
    iso_file = var.ws2025_iso_file
    unmount  = true
  }

  additional_iso_files {
    type     = "ide"
    index    = "0"
    iso_file = var.virtio_iso_file
    unmount  = true
  }

  additional_iso_files {
    type             = "sata"
    index            = "0"
    iso_storage_pool = var.iso_storage
    cd_label         = "ANSWERS"
    cd_content       = local.windows_answer_disc.ws2025
    unmount          = true
  }

  # The system disk, then the installer, and the prompt caught the same way
  # as win11-pro above.
  boot         = "order=scsi0;ide2"
  boot_wait    = "1s"
  boot_command = local.windows_boot_command

  # HTTPS, as win11-pro above.
  communicator   = "winrm"
  winrm_username = "Administrator"
  winrm_password = var.build_password
  winrm_use_ssl  = true
  winrm_insecure = true
  winrm_timeout  = "2h"
}

build {
  name = "windows"
  sources = [
    "source.proxmox-iso.win11-pro",
    "source.proxmox-iso.ws2025-eval",
  ]

  # The answer file for the clone's OOBE, and the script that closes WinRM on
  # the clone once that OOBE is done. Neither is needed during the build, so
  # they are uploaded here rather than carried on the answer disc.
  provisioner "file" {
    content     = local.unattend_oobe
    destination = "C:/Windows/Panther/unattend-oobe.xml"
  }

  provisioner "file" {
    source      = "${abspath(path.root)}/windows/scripts/SetupComplete.cmd"
    destination = "C:/Windows/Setup/Scripts/SetupComplete.cmd"
  }

  # OpenSSH for the clones, keyed to phoenix: the transport #448's Ansible uses
  # once SetupComplete.cmd has closed WinRM (ADR-0077 decision 2).
  #
  # Elevated, meaning run as a scheduled task under Administrator rather than
  # in the WinRM session. Windows 11 ships OpenSSH Server as a capability to
  # download, and Add-WindowsCapability fetches it through Windows Update,
  # which refuses a remote (network-logon) session: the first 911 build
  # failed "Add-WindowsCapability : Access is denied" (2026-10-03). Server
  # 2025 has it installed already, which is why 912 never asked.
  provisioner "powershell" {
    script            = "${abspath(path.root)}/windows/scripts/openssh.ps1"
    elevated_user     = "Administrator"
    elevated_password = var.build_password
    environment_vars = [
      "PHOENIX_PUBKEY=${local.phoenix_pubkey}",
      "PHOENIX_ADDRESS=${var.phoenix_address}",
    ]
  }

  # Last on the guest. Starts sysprep as a scheduled task with /shutdown and
  # returns, because generalising uninstalls the network adapter and Windows
  # then kills everything this WinRM session started, sysprep included
  # (2026-10-02, twice). skip_clean because the provisioner's own cleanup is
  # one more WinRM upload, and the network may already be going.
  provisioner "powershell" {
    script     = "${abspath(path.root)}/windows/scripts/sysprep.ps1"
    skip_clean = true
  }

  # Then, on phoenix: wait through the API for the guest to power itself off,
  # which is sysprep saying it has finished. The builder converts it after.
  #
  # The token secret is NOT in environment_vars. shell-local writes those inline
  # into its `/bin/sh -c '<vars> <script>'` command line, so the secret sat in
  # /proc/<pid>/cmdline, readable by any user on phoenix, for the whole sysprep
  # wait (seen in `ps` during the #448 rebuild's 912 build). The script inherits
  # PROXMOX_TOKEN_SECRET from packer's own environment instead, which is where
  # var.proxmox_token_secret's default reads it from: phoenix.env, exported.
  # Proved on phoenix with a null build: with it listed, the value was on one
  # process's argv; without it, on none, and the script still received it.
  provisioner "shell-local" {
    script = "${abspath(path.root)}/windows/scripts/wait-for-sysprep.sh"
    environment_vars = [
      "PROXMOX_URL=${var.proxmox_url}",
      "PROXMOX_TOKEN_ID=${var.proxmox_token_id}",
      "NODE=${var.node}",
      "VMID=${local.vmids[source.name]}",
    ]
  }
}
