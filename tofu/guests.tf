# Every guest this tree manages, and the pools that group them.
#
# ADR-0029's six domain guests (150-155), cloned from 911 and 912 and then
# configured by ansible/ (ADR-0077), and the second forest's one DC (158,
# ADR-0249), which this tree made. The six were built by hand first, for #414.
# #448 brings them here: they are imported once, so that `tofu destroy` can
# remove them, and are then rebuilt from the templates (build-the-lab-domain.md,
# "Rebuild from the pipeline").
#
# #2415's ixion (157), the domain's Linux member, in the same `lab-domain` pool
# and configured by the same playbook (ADR-0251).
#
# #920's on-demand dotfiles VMs (191-198), one per dotfiles OS layer, in the
# `dotfiles` pool (ADR-0090).
#
# #921's garuda (162), Defense's always-on analyst workstation, in the
# `analyst` pool (ADR-0091).
#
# #451's eden (141), the BloodHound guest, in the `bloodhound` pool
# (ADR-0081), and ADR-0216's dev workstations devbox-linux and devbox-win
# (171, 172), in the `dev` pool.
#
# On gandalf, through its provider alias and in no pool: the range's
# ragnarok (130), fimbulwinter (131) and gjallarhorn (132), ADR-0215's
# Windows targets grendel (103) and fafnir (104), and the web target nidhogg
# (105). Each block below says more.
#
# Beside them is the proof guest, declared only under -var proof=true. It
# exists to put a real secret, a cloud-init password, into real state, so the
# runbook can grep for it and find nothing.

resource "random_password" "proof" {
  count   = var.proof ? 1 : 0
  length  = 32
  special = false
}

locals {
  proof_guests = var.proof ? {
    tofu-proof = {
      vm_id       = 998 # beside packer-smoke.sh's 999, outside every range in use
      template    = 901 # tpl-ubuntu-2604
      pool        = "proof"
      mac_address = "BC:24:11:00:09:98" # fixed only so the module's input is total
      smbios_uuid = null
      startup     = null
      cores       = 1
      memory_mib  = 2048
      disk_gib    = 32
      linux       = true
      on_boot     = false
      # `disposable` is what DisposableGuestOutlived reads (ADR-0071). A proof
      # guest left behind is exactly what that alert is for.
      tags     = ["disposable", "tofu"]
      password = random_password.proof[0].result
      username = "operator"
    }
  } : {}

  # ADR-0029's sizes and build-the-lab-domain.md §1's flags. Every value
  # below the template was read from the hand-built six's `qm config` on
  # 2026-10-06, so a rebuilt guest keeps what other things key on:
  #
  #   - the MAC, which morpheus's reservations are keyed by. That holds for
  #     the two DCs too, which first boot on DHCP before `base` makes the same
  #     address static (ADR-0077 decision 6);
  #   - the SMBIOS UUID. It does not carry the endpoints' bought Windows 11
  #     Pro activation, measured 2026-10-10 (build-the-lab-domain.md); it is
  #     kept so a rebuilt guest differs from the hand-built one in nothing
  #     that need not change;
  #   - the startup order: DCs before members, and none for the endpoints,
  #     which are on demand (ADR-0029's duty cycle). It is recorded here but
  #     set by root on Saruman, not by this tree: Proxmox wants Sys.Modify on
  #     `/` for it (modules/guest/main.tf). See `startup_orders` below.
  #
  # The MAC and the UUID come from var.guest_identities (variables.tf), not
  # this file.
  #
  # No password here. A Windows clone's comes from the template's build
  # password, which `base` rotates on its first run: to LAB_ADMIN_PASSWORD on
  # the DCs, and LAB_MEMBER_ADMIN_PASSWORD on the rest (ADR-0246).
  lab_domain = {
    for name, g in {
      bahamut   = { vm_id = 150, template = 912, memory_mib = 4096, disk_gib = 60, startup = 1 }
      leviathan = { vm_id = 151, template = 912, memory_mib = 4096, disk_gib = 60, startup = 2 }
      titan     = { vm_id = 152, template = 912, memory_mib = 6144, disk_gib = 80, startup = 3 }
      ramuh     = { vm_id = 153, template = 912, memory_mib = 6144, disk_gib = 80, startup = 4 }
      carbuncle = { vm_id = 154, template = 911, memory_mib = 4096, disk_gib = 64, startup = null }
      siren     = { vm_id = 155, template = 911, memory_mib = 4096, disk_gib = 64, startup = null }
      # The only DC of ivalice.internal (ADR-0249). Not a member of the domain above.
      zodiark = { vm_id = 158, template = 912, memory_mib = 4096, disk_gib = 60, startup = 5 }
    } :
    name => merge(g, {
      mac_address = var.guest_identities[name].mac_address
      smbios_uuid = var.guest_identities[name].smbios_uuid

      pool    = "lab-domain"
      cores   = try(g.cores, 2)
      linux   = false
      on_boot = g.startup != null
      # `lab-domain` on all seven, so no clone keeps its template's
      # `template;windows` (modules/guest/variables.tf). `on-demand` is what
      # the hand-built endpoints carry, and what an endpoint left running is
      # found by.
      # `backup` because golem holds all seven (ADR-0053), and
      # GuestNotInBackupJob reads the tag.
      tags     = concat(["lab-domain", "backup"], g.startup == null ? ["on-demand"] : [])
      password = null
      username = "operator" # unused: a Windows clone takes no cloud-init user
    })
  }

  # #2415's ixion (157), the domain's one Linux member (ADR-0251). A map of its
  # own, because `lab_domain` above is the six Windows guests: no cloud-init
  # user, no address, a UUID that is checked for. Ubuntu from 901, always on
  # like the servers it sits beside. Its address is static, eden's shape, and
  # its resolvers are the two DCs, because a domain member that asks morpheus
  # finds the DCs by a forwarder at best. In the `lab-domain` pool, so
  # phoenix's grant to read a host key through the guest agent already covers
  # it (scripts/lab-known-hosts.sh). Startup order 5 is after the DCs and the
  # members, and is set by root on Saruman, as theirs is.
  linux_members = {
    for name, g in {
      ixion = { vm_id = 157, template = 901, cores = 2, memory_mib = 4096, disk_gib = 32, startup = 5 }
    } :
    name => merge(g, {
      pool        = "lab-domain"
      mac_address = var.guest_identities[name].mac_address
      smbios_uuid = null
      linux       = true
      on_boot     = true
      tags        = ["lab-domain", "backup"]
      password    = null
      username    = "garnet"
      ipv4        = { address = "10.0.30.57/24", gateway = "10.0.30.1" }
      dns_servers = ["10.0.30.50", "10.0.30.51"]
    })
  }

  # #920's on-demand VMs, one per dotfiles OS layer (ADR-0090). Standalone,
  # not domain members: they test the dotfiles, not the domain. Each is booted
  # from its `clean` snapshot for a run and shut down after it, so `on-demand`
  # keeps HypervisorGuestStopped quiet (ADR-0079), and none boots with the
  # host. The MACs are fixed for morpheus's reservations, .91-.98, as the
  # domain's are, and come from var.guest_identities. No SMBIOS UUID:
  # dot-windows is an unactivated Windows 11, so there is no activation to
  # carry. Arch's Secure Boot is off, as its
  # template's is: Arch ships no Microsoft-signed shim, and Alpine's and
  # Gentoo's cloud images and NixOS boot without one too.
  dotfiles = {
    for name, g in {
      # dot-alpine is 16, not ADR-0090's 8: the dotfiles install filled 8 GiB,
      # and the disk was grown on Saruman to finish it. A disk cannot shrink,
      # so 8 here planned a change the apply would refuse.
      dot-debian   = { vm_id = 191, template = 903, cores = 2, memory_mib = 4096, disk_gib = 32, linux = true }
      dot-fedora   = { vm_id = 192, template = 904, cores = 2, memory_mib = 4096, disk_gib = 32, linux = true }
      dot-opensuse = { vm_id = 193, template = 905, cores = 2, memory_mib = 4096, disk_gib = 32, linux = true }
      dot-arch     = { vm_id = 194, template = 906, cores = 2, memory_mib = 4096, disk_gib = 32, linux = true, secure_boot = false }
      dot-alpine   = { vm_id = 195, template = 907, cores = 1, memory_mib = 1024, disk_gib = 16, linux = true, secure_boot = false }
      dot-gentoo   = { vm_id = 196, template = 908, cores = 4, memory_mib = 8192, disk_gib = 60, linux = true, secure_boot = false }
      dot-nixos    = { vm_id = 197, template = 909, cores = 2, memory_mib = 4096, disk_gib = 40, linux = true, secure_boot = false }
      dot-windows  = { vm_id = 198, template = 911, cores = 4, memory_mib = 8192, disk_gib = 64, linux = false, vga = "virtio" }
    } :
    name => merge(g, {
      pool        = "dotfiles"
      mac_address = var.guest_identities[name].mac_address
      smbios_uuid = var.guest_identities[name].smbios_uuid
      startup     = null
      on_boot     = false
      tags        = ["dotfiles", "on-demand"]
      password    = null
      # Not the module's `operator`: Debian ships a system group of that name
      # and Fedora a system user, so cloud-init's useradd failed on the first
      # apply (2026-10-08) and the guest had no login. `tester` is also the
      # Windows guest's bootstrap user (test-the-dotfiles-layers.md §3).
      username = "tester"
    })
  }

  # #921's analyst workstation (ADR-0091): Kali Purple without its SOC, and
  # the home of the dotfiles-Defense layer. Always on, so not `on-demand`:
  # HypervisorGuestStopped is meant to find it stopped (ADR-0079). Standalone,
  # not a domain member, so that whoever takes the domain does not also take
  # the case notes. No startup order: nothing waits for it, as it waits for
  # nothing. Secure Boot is off, as its template's is. `analyst`, not the
  # module's `operator`, for the reason the dotfiles VMs give above.
  analyst = {
    for name, g in {
      garuda = { vm_id = 162, template = 910, cores = 4, memory_mib = 8192, disk_gib = 120 }
    } :
    name => merge(g, {
      pool        = "analyst"
      mac_address = var.guest_identities[name].mac_address
      smbios_uuid = var.guest_identities[name].smbios_uuid
      startup     = null
      linux       = true
      on_boot     = true
      secure_boot = false
      tags        = ["analyst", "backup"] # golem holds it: the case notes are in no repository
      password    = null
      username    = "analyst"
    })
  }

  # #451's eden (141), BloodHound CE, ADR-0081's shape as
  # build-the-bloodhound-guest.md §0 tabulates it: the OS disk on local-lvm,
  # the HDD mirror, without the SSD flag; Postgres on a 32 GiB data disk on
  # large_data; a static .41, because the stack's certificate and the
  # analyst's browser name it; off between sessions. Built by hand first, and
  # brought here by #1443: imported once, then rebuilt from the pipeline,
  # which ADR-0081 allows because the graph is derived data and eden is not
  # backed up. `garnet`, not `operator`: the user alexander's operator logs in
  # as, with that key beside phoenix's (var.eden_operator_key_file).
  bloodhound = {
    for name, g in {
      # eden's OS disk is 48, not ADR-0081's 32: the hand-built guest was grown
      # to 48 on Saruman, and the operator keeps it at that size on the rebuild.
      eden = { vm_id = 141, template = 901, cores = 4, memory_mib = 8192, disk_gib = 48 }
    } :
    name => merge(g, {
      pool        = "bloodhound"
      mac_address = var.guest_identities[name].mac_address
      smbios_uuid = var.guest_identities[name].smbios_uuid
      startup     = null
      linux       = true
      on_boot     = false
      tags        = ["bloodhound", "on-demand"]
      password    = null
      username    = "garnet"
      datastore   = "local-lvm"
      os_disk_ssd = false
      data_disks  = [{ datastore = "large_data", size_gib = 32 }]
      ipv4        = { address = "10.0.30.41/24", gateway = "10.0.30.1" }
      dns_servers = ["10.0.30.1"]
      extra_keys  = [trimspace(file(pathexpand(var.eden_operator_key_file)))]
    })
  }

  # ADR-0216's offensive dev workstations, on Hicks (VLAN 50) and NOT the
  # range. The operator's GitHub credentials and work-in-progress live on
  # them, so they sit where a popped range target cannot reach them: morpheus
  # passes Hicks into ImaginationLAN but drops ImaginationLAN into Hicks
  # (docs/network.md, "Hicks"), so a dev box reaches a target while the target
  # reaches nothing back. They attach to vmbr2, Saruman's untagged VLAN-50
  # bridge fed by the orange wire from neo's ether8 (docs/network.md), so a
  # guest on it takes a Hicks DHCP lease with no VLAN tag of its own. The MACs
  # are fixed for morpheus's reservations, .30 and .31 below the pool, and come
  # from var.guest_identities. On-demand: brought up to develop and shut down
  # after, so HypervisorGuestStopped is meant to find them down (ADR-0079), and
  # no `backup` tag, because the work lives in git and the box is a rebuildable
  # environment, not the artefact. devbox-win carries Visual Studio, installed
  # in-guest after the clone (not this tree's to make); it runs VirtIO GPU as
  # dot-windows does (#1108). `gerrrt`, not the module's `operator`: Ubuntu
  # ships an `operator` system group, and cloud-init's useradd failed on it on
  # the dotfiles Linux guests (see `dotfiles` above). The operator's own
  # workstation keys go on devbox-linux beside phoenix's (var.dev_operator_key_files,
  # the eden shape) so a rebuild keeps the operator's SSH access instead of a hand
  # re-inject; devbox-win takes no cloud-init user, so build-the-dev-workstations.md
  # §3 places its keys instead and the module ignores extra_keys for it.
  dev_vms = {
    for name, g in {
      devbox-linux = { vm_id = 171, template = 901, cores = 4, memory_mib = 8192, disk_gib = 48, linux = true, username = "gerrrt" }
      devbox-win   = { vm_id = 172, template = 911, cores = 4, memory_mib = 16384, disk_gib = 96, linux = false, vga = "virtio" }
    } :
    name => merge(g, {
      pool        = "dev"
      mac_address = var.guest_identities[name].mac_address
      smbios_uuid = var.guest_identities[name].smbios_uuid
      startup     = null
      on_boot     = false
      bridge      = "vmbr2"
      tags        = ["dev", "on-demand"]
      password    = null
      username    = lookup(g, "username", "operator")
      extra_keys  = [for f in var.dev_operator_key_files : trimspace(file(pathexpand(f)))]
    })
  }

  guests = merge(local.lab_domain, local.linux_members, local.dotfiles, local.analyst, local.bloodhound, local.dev_vms, local.proof_guests)

  # A pool exists exactly while it groups a guest: it is derived from the
  # guests, not listed beside them, so the last guest leaving a pool takes the
  # pool with it, and a new pool name in a guest creates it.
  #
  # Proxmox deletes a pool's ACL when it deletes the pool. phoenix's
  # Pool.Allocate on /pool/<name> goes with it, and must be granted again on
  # Saruman before that pool can be recreated (provision-lab-guests.md §2).
  pools = toset([for g in values(local.guests) : g.pool])
}

resource "proxmox_virtual_environment_pool" "this" {
  for_each = local.pools

  pool_id = each.key
  comment = "Managed by tofu/ (ADR-0076). Destroyed with the last guest in it."
}

module "guest" {
  source   = "./modules/guest"
  for_each = local.guests

  name       = each.key
  vm_id      = each.value.vm_id
  template   = each.value.template
  pool_id    = proxmox_virtual_environment_pool.this[each.value.pool].pool_id
  cores      = each.value.cores
  memory_mib = each.value.memory_mib
  disk_gib   = each.value.disk_gib
  linux      = each.value.linux
  on_boot    = each.value.on_boot
  tags       = each.value.tags
  password   = each.value.password
  username   = each.value.username
  # Absent means on: only a guest whose template has no Microsoft-signed shim
  # sets it.
  secure_boot = lookup(each.value, "secure_boot", true)
  # Absent means Proxmox's default. dot-windows runs VirtIO GPU (#1108).
  vga = lookup(each.value, "vga", null)
  # Absent means vmbr0, which every guest here had before. The dev VMs
  # (ADR-0216) are the first on another: vmbr2, Saruman's untagged VLAN-50
  # bridge for Hicks.
  bridge   = lookup(each.value, "bridge", "vmbr0")
  ssh_keys = each.value.linux ? concat([trimspace(file(pathexpand(var.ssh_public_key_file)))], lookup(each.value, "extra_keys", [])) : []
  # eden's shape (#1443). Absent means what every other guest has.
  datastore   = lookup(each.value, "datastore", "large_data")
  os_disk_ssd = lookup(each.value, "os_disk_ssd", true)
  data_disks  = lookup(each.value, "data_disks", [])
  ipv4        = lookup(each.value, "ipv4", null)
  dns_servers = lookup(each.value, "dns_servers", [])

  mac_address = each.value.mac_address
  smbios_uuid = each.value.smbios_uuid
}

# The range, on gandalf (ADR-0017, ADR-0116). A separate module call, because
# a module instance has one provider and this one is gandalf's alias. The same
# module, so the clone, the EFI disk and the agent are what every guest here
# has. No pool: phoenix's token on gandalf holds no pool grant, and this keeps
# it so. Disks on the ZFS pool `range`.
#
# ragnarok (130), #421's attack VM, is the one guest with a leg on both
# bridges. net0 on vmbr0 takes a DHCP lease, held at 10.0.30.32 by morpheus's
# reservation since ADR-0213 so that fimbulwinter's filter can name it. Its
# MAC is pinned, which is what keeps the reservation through a rebuild. net1
# on vmbr1 is 172.30.30.10/24 with NO gateway. Forwarding off, no NAT and the
# outbound scope are not this tree's to make: scripts/finish-attack-vm.sh
# writes 99-no-forward.conf and the nftables scope (ADR-0014) and proves all
# three after every apply, over SSH checked against a host key read through the
# guest agent (ADR-0085). Secure Boot off, as tpl-kali's is. `kali`, the user
# the template and the script have always used. Always on, so not
# `on-demand`, and 6 cores and 12 GiB for the XFCE desktop tpl-kali carries
# for it (ADR-0209, which retired ADR-0125's stop timer). GuestStopped reports
# it when it is down.
#
# fimbulwinter (131), the range's BloodHound CE (ADR-0213), eden's shape on
# gandalf: from 901 built on gandalf, a 32 GiB data disk for Postgres, a static
# 10.0.30.31 because the stack's certificate and the browser name it, and
# always on, because ragnarok's watcher uploads whenever a box is worked.
# VLAN 30 only: not on vmbr1, where the targets could reach it. `garnet` with
# the operator's key beside phoenix's, as on eden.
#
# gjallarhorn (132), the durable Sliver team server (ADR-0214, which amends
# ADR-0095; renamed here from the ADR's placeholder `thanatos`). On VLAN 30
# like the others and NOT on vmbr1: it drives external implants through a
# disposable cloud redirector, never the in-range targets, so the SOC baseline
# ADR-0095 feeds stays intact. On demand, not always on, so on_boot is false
# and it is tagged `on-demand`; durable, so it is not snapshot-reverted and its
# state persists across reboots. Static 10.0.30.33, so the Hicks-only operator
# console and the operator config have a stable address. The outbound WireGuard
# tunnel to the redirector rides VLAN 30's already-open egress (ADR-0014), so no
# inbound hole opens on the house (ADR-0042 holds). Sliver, the tunnel and the
# per-exercise redirector are build-gjallarhorn.md's, not this tree's; here it
# is only the guest.
#
# nidhogg (105), the web and API target (ADR-0226 item 3, #2414): OWASP crAPI
# with Juice Shop beside it. A target, so its one NIC is on vmbr1 and it has
# NO gateway, like the Windows targets below; it is in this map and not theirs
# because it is a Linux clone, whose address cloud-init does set. phoenix's key
# reaches it only through ragnarok (`ssh -J`), which is how
# scripts/stage-web-target.sh brings in Docker and the images
# (build-nidhogg.md). On demand, unwatched and not backed up (ADR-0017).
#
# secure_boot is each guest's own, and must match its template's EFI disk: a
# clone keeps the template's whatever is declared here, so a mismatch shows only
# as a later plan that would swap the EFI disk for an empty one and reboot the
# guest. Off for 902 (Kali), on for 901 (Ubuntu). ragnarok also carries the
# operator's own key (var.ragnarok_operator_key_file) beside phoenix's.
locals {
  range_guests = {
    ragnarok = {
      vm_id          = 130
      on_boot        = true
      template       = 902
      bridge         = "vmbr0"
      secure_boot    = false
      cores          = 6
      memory_mib     = 12288
      disk_gib       = 64
      tags           = ["attack", "range"]
      username       = "kali"
      ssh_keys       = [trimspace(file(pathexpand(var.ssh_public_key_file))), trimspace(file(pathexpand(var.ragnarok_operator_key_file)))]
      extra_networks = [{ bridge = "vmbr1", ipv4_address = "172.30.30.10/24" }]
      data_disks     = []
      ipv4           = null
      dns_servers    = []
    }
    fimbulwinter = {
      vm_id          = 131
      on_boot        = true
      template       = 901
      bridge         = "vmbr0"
      secure_boot    = true
      cores          = 4
      memory_mib     = 8192
      disk_gib       = 32
      tags           = ["bloodhound", "range"]
      username       = "garnet"
      ssh_keys       = [trimspace(file(pathexpand(var.ssh_public_key_file))), trimspace(file(pathexpand(var.eden_operator_key_file)))]
      extra_networks = []
      data_disks     = [{ datastore = "range", size_gib = 32 }]
      ipv4           = { address = "10.0.30.31/24", gateway = "10.0.30.1" }
      dns_servers    = ["10.0.30.1"]
    }
    gjallarhorn = {
      vm_id          = 132
      on_boot        = false
      template       = 901
      bridge         = "vmbr0"
      secure_boot    = true
      cores          = 2
      memory_mib     = 6144
      disk_gib       = 40
      tags           = ["c2", "range", "on-demand"]
      username       = "gerrrt"
      ssh_keys       = [trimspace(file(pathexpand(var.ssh_public_key_file)))]
      extra_networks = []
      data_disks     = []
      ipv4           = { address = "10.0.30.33/24", gateway = "10.0.30.1" }
      dns_servers    = ["10.0.30.1"]
    }
    nidhogg = {
      vm_id          = 105
      on_boot        = false
      template       = 901
      bridge         = "vmbr1"
      secure_boot    = true
      cores          = 2
      memory_mib     = 4096
      disk_gib       = 40
      tags           = ["target", "linux", "on-demand"]
      username       = "gerrrt"
      ssh_keys       = [trimspace(file(pathexpand(var.ssh_public_key_file)))]
      extra_networks = []
      data_disks     = []
      ipv4           = { address = "172.30.30.105/24", gateway = null }
      dns_servers    = []
    }
  }

  # ADR-0215's Defender-on Windows targets, on gandalf's vmbr1 and nowhere
  # else. Clones of 911 (Windows 11 Pro) and 912 (Server 2025) with Microsoft
  # Defender left ON: a loader either beats a live endpoint defence or it does
  # not, and nothing watches the box, so the attacker noise never reaches the
  # SOC baseline the lab domain feeds (ADR-0215, ADR-0029). On vmbr1 only, the
  # portless routeless bridge the hand-built Linux targets (172.30.30.100-102)
  # already sit on: no egress, no route off it, reachable only from ragnarok
  # across the same bridge, so a popped target pivots nowhere (ADR-0014,
  # ADR-0017). On demand and not backed up, the range's disposable posture:
  # re-cloned from the template, not repaired (ADR-0017). vmbr1 runs no DHCP and
  # a Windows clone honours no cloud-init network, so each target's static
  # 172.30.30.<vmid> is set in-guest, not here (build-the-range-targets.md).
  # VMID is the last octet, 103 up, beside the Linux targets' 100-102. Named for
  # the monsters the range already names its guests after (ragnarok,
  # fimbulwinter).
  range_targets = {
    grendel = { vm_id = 103, template = 911, cores = 2, memory_mib = 6144, disk_gib = 64 }
    fafnir  = { vm_id = 104, template = 912, cores = 2, memory_mib = 8192, disk_gib = 60 }
  }
}

module "range_guest" {
  source    = "./modules/guest"
  for_each  = local.range_guests
  providers = { proxmox = proxmox.gandalf }

  name           = each.key
  node           = "gandalf"
  datastore      = "range"
  bridge         = each.value.bridge
  vm_id          = each.value.vm_id
  template       = each.value.template
  cores          = each.value.cores
  memory_mib     = each.value.memory_mib
  disk_gib       = each.value.disk_gib
  linux          = true
  on_boot        = each.value.on_boot
  secure_boot    = each.value.secure_boot
  tags           = each.value.tags
  username       = each.value.username
  password       = null
  ssh_keys       = each.value.ssh_keys
  mac_address    = var.guest_identities[each.key].mac_address
  smbios_uuid    = var.guest_identities[each.key].smbios_uuid
  extra_networks = each.value.extra_networks
  data_disks     = each.value.data_disks
  ipv4           = each.value.ipv4
  dns_servers    = each.value.dns_servers
}

# ADR-0215's Defender-on Windows targets, on gandalf's vmbr1. The same module
# and provider as range_guest above, so the clone, EFI, TPM and agent are what
# every Windows guest here gets; Windows, so linux is false, Secure Boot stays
# on (911 and 912 carry Microsoft's shim) and the console is VirtIO GPU (#1108).
# net0 is on vmbr1, the portless routeless bridge, and nowhere else: no estate
# leg, so a popped target reaches nothing (ADR-0014). No pool, as the range
# never uses one (ADR-0116). The static 172.30.30.<vmid> is set in-guest, not
# written here: vmbr1 has no DHCP and a Windows clone honours no cloud-init
# network (build-the-range-targets.md). On demand and not backed up (ADR-0017).
module "range_target" {
  source    = "./modules/guest"
  for_each  = local.range_targets
  providers = { proxmox = proxmox.gandalf }

  name        = each.key
  node        = "gandalf"
  datastore   = "range"
  vm_id       = each.value.vm_id
  template    = each.value.template
  cores       = each.value.cores
  memory_mib  = each.value.memory_mib
  disk_gib    = each.value.disk_gib
  linux       = false
  on_boot     = false
  secure_boot = true
  vga         = "virtio"
  bridge      = "vmbr1"
  tags        = ["target", "windows", "on-demand"]
  username    = "operator" # unused: a Windows clone takes no cloud-init user
  password    = null
  ssh_keys    = []
  mac_address = var.guest_identities[each.key].mac_address
  smbios_uuid = var.guest_identities[each.key].smbios_uuid
}

output "startup_orders" {
  description = "What root on Saruman sets after an apply, one `qm set` per guest that boots with the host."
  value = {
    for name, g in local.guests : name => "qm set ${g.vm_id} --startup order=${g.startup},up=120,down=90"
    if g.startup != null
  }
}

output "proof_password" {
  description = "The secret the runbook greps the state for. Printed with -raw only."
  value       = var.proof ? random_password.proof[0].result : null
  sensitive   = true
}
