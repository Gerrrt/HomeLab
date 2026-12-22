- **The dev workstations now keep the operator's own SSH keys across a
  rebuild.** `devbox-linux` reads the operator's workstation public keys from
  `var.dev_operator_key_files` (the `eden_operator_key_file` shape: files kept
  beside the credentials on `phoenix`, never in the repo) and cloud-init puts
  them on `gerrrt` beside `phoenix`'s own, so a rebuild no longer drops the
  access and needs no hand re-inject. `devbox-win` takes no cloud-init user, so
  a new runbook, [`build-the-dev-workstations.md`](../runbooks/build-the-dev-workstations.md),
  captures its SSH, RDP and scoped-firewall setup as the one per-rebuild step a
  Windows clone needs ([ADR-0216](../adr/0216-put-the-offensive-dev-vms-on-hicks-not-the-range.md)).
