- **The offensive dev workstations land on Hicks, not the range.** `devbox-linux`
  (VMID 171, Ubuntu 26.04) and `devbox-win` (VMID 172, Windows 11 + Visual Studio)
  join `tofu/` as two on-demand guests on `Saruman`, attached to a new untagged
  VLAN-50 bridge `vmbr2` fed by an orange wire from `neo`'s `ether8` into
  `eno3`. They sit on Hicks (`10.0.50.30`/`.31`) so the operator's GitHub
  credentials live where a popped range target cannot reach them: Hicks reaches
  ImaginationLAN while ImaginationLAN cannot reach Hicks
  ([ADR-0216](../adr/0216-put-the-offensive-dev-vms-on-hicks-not-the-range.md)).
  The module gained a `bridge` input for it, defaulting to `vmbr0` so every
  other guest's plan is unchanged.
