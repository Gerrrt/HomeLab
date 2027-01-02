- **The range's web and API target is declared, and its staging rehearsed.**
  `nidhogg` (VMID 105, `172.30.30.105`, on `vmbr1` only) will run OWASP crAPI
  with Juice Shop beside it, item 3 of
  [ADR-0226](../adr/0226-order-the-red-team-additions-to-the-lab.md). It is in
  `tofu/` and not applied. `scripts/stage-web-target.sh` pushes Docker and eleven
  images from `phoenix` through `ragnarok`'s SSH, by the digests in
  `range/web-target/compose.yaml`, so the guest never leaves `vmbr1`. The rehearsal ran the script whole, in a cloud VM, against
  containers with no route out. Everything came up offline, and one user could
  read another's order, which is crAPI working as meant. The eleven containers
  used about 1.05 GiB, which answers ADR-0226's open question for a stand-in and
  not yet for the guest. The build is
  [`build-nidhogg.md`](../runbooks/build-nidhogg.md)
  ([#2414](https://github.com/Gerrrt/HomeLab/issues/2414)).
