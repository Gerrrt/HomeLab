- **A durable Sliver team server, `gjallarhorn`, joins the range.** `gjallarhorn`
  (VMID 132) is declared in `tofu/` as a third `gandalf` range guest at
  `10.0.30.33` on VLAN 30 — Ubuntu from template 901, 2 cores / 6 GiB, on demand
  rather than always on (the range guests gained a per-guest `on_boot`, which
  stays true for `ragnarok` and `fimbulwinter`). Unlike the disposable in-range
  Sliver of [ADR-0095](../adr/0095-run-sliver-as-the-range-c2-on-the-attack-vm.md),
  it keeps its state and controls external training implants only: it dials out
  over WireGuard to a disposable cloud redirector on VLAN 30's already-open
  egress, so implants reach the redirector's public `:443` and no inbound hole
  opens on the house ([ADR-0214](../adr/0214-run-a-durable-sliver-team-server-behind-cloud-redirectors.md)).
  Named here from ADR-0214's placeholder `thanatos`. The guest is in `tofu/`; the
  Sliver install, the tunnel and the per-exercise redirector (IaC in
  `redteam-c2-infra`) are
  [`build-gjallarhorn.md`](../runbooks/build-gjallarhorn.md).
