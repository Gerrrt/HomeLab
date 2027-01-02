variable "proof" {
  type        = bool
  default     = false
  description = "Declare the proof guest, 998. On for the runbook's §4 proof, then off again, which destroys it and its pool."
}

variable "ssh_public_key_file" {
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
  description = "phoenix's key, the one ADR-0043 says the toolchain puts on every guest it builds. Same default as packer/."
}

variable "eden_operator_key_file" {
  type        = string
  default     = "~/.config/proxmox/eden-garnet.pub"
  description = "garnet's public key from alexander, which eden's operator logs in with beside phoenix's own (build-the-bloodhound-guest.md §1). A public key, but kept beside the credentials so the checkout stays the same on every host."
}

variable "ragnarok_operator_key_file" {
  type        = string
  default     = "~/.config/proxmox/dev-mac2.pub"
  description = "The operator's own workstation public key, which goes on ragnarok beside phoenix's, so a rebuild keeps their SSH access. A public key, kept beside the credentials as eden_operator_key_file is."
}

variable "dev_operator_key_files" {
  type        = list(string)
  default     = []
  description = "The dev operator's own workstation public keys (laptop, desktop), each a file on the host that runs tofu, kept beside the credentials as eden_operator_key_file is. They go on devbox-linux beside phoenix's own (ADR-0216), so a cloud-init rebuild keeps the operator's SSH access rather than the toolchain having to re-inject it by hand. Empty, the default, leaves the dev box trusting only phoenix. devbox-win takes no cloud-init user (a Windows clone), so its keys are placed by build-the-dev-workstations.md §3 instead, not from here."
}

# Each guest's MAC and, for the seven lab-domain guests, an SMBIOS UUID. Six of
# those are the ones the hand-built guests had, and zodiark's (ADR-0249) was made
# for it. They are not in this repository: docs/security.md's "What this
# repository deliberately does not publish" withholds full MACs, and a UUID is
# the same kind of hardware fingerprint. The working copy is
# tofu/identities.auto.tfvars on phoenix, gitignored and loaded automatically.
# The escrow copy is TOFU_GUEST_IDENTITIES in secrets/tofu.sops.yaml, written by
# phoenix as the state passphrase's is (provision-lab-guests.md §3).
# identities.auto.tfvars.example shows the shape. No default: a plan without
# the file fails, rather than inventing a MAC that orphans a reservation.
variable "guest_identities" {
  type = map(object({
    mac_address = string
    smbios_uuid = optional(string)
  }))

  nullable    = false
  description = "Every guest's MAC and optional SMBIOS UUID, keyed by guest name. From tofu/identities.auto.tfvars; escrowed in secrets/tofu.sops.yaml."

  # A domain guest missing its UUID would plan a change to one that exists,
  # and a plan that changes a guest is a stop (provision-lab-guests.md §5).
  # Refuse it here instead.
  validation {
    condition = alltrue([
      for name in ["bahamut", "leviathan", "titan", "ramuh", "carbuncle", "siren", "zodiark"] :
      try(var.guest_identities[name].smbios_uuid != null, false)
    ])

    error_message = "Each of the seven lab-domain guests needs its smbios_uuid in guest_identities, as tofu/identities.auto.tfvars.example shows."
  }
}

# gandalf's API, for the aliased provider (providers.tf, ADR-0116). No default:
# every plan reads gandalf as well as Saruman, so the two lines must be in
# phoenix.env and gandalf must be up. That cost was chosen over a second tree (#1443).
variable "gandalf_endpoint" {
  type        = string
  description = "https://10.0.30.30:8006/, from TF_VAR_gandalf_endpoint in phoenix.env."
}

variable "gandalf_api_token" {
  type        = string
  sensitive   = true
  description = "phoenix@pve!builder=<secret> on gandalf, from TF_VAR_gandalf_api_token in phoenix.env."
}
