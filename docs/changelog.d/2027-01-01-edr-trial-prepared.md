- **The EDR trial is decided and its build is staged.** [ADR-0246](../adr/0246-trial-elastic-defend-on-the-range-for-one-campaign.md)
  chooses Elastic Defend, self-hosted, for item 6 of
  [ADR-0226](../adr/0226-order-the-red-team-additions-to-the-lab.md)'s order: a
  new on-demand guest `garm` (106) on `gandalf`'s routeless `vmbr1` runs the
  stack, the two Defender-on targets `grendel` and `fafnir` enrol the agent, and
  their alerts are read in Kibana, never the SOC. LimaCharlie and a cloud
  Defender were declined because they would give the targets a route out and
  reopen [ADR-0215](../adr/0215-add-defender-on-windows-targets-on-gandalfs-no-egress-bridge.md);
  a self-hosted server on `vmbr1` does not, so ADR-0215 stands, with one
  recorded, time-limited exception: Defender is controlled on both targets for
  the campaign and rolled back after. `garm` is declared in `tofu/` (reusing the
  per-guest `bridge` field added for `nidhogg`) and built by the new
  [`trial-an-edr-on-the-range.md`](../runbooks/trial-an-edr-on-the-range.md),
  which runs one chain in two rounds, Detect then Prevent, behind five preflight
  gates and a verdict fixed before the run. Nothing is bought, and `garm` is
  destroyed unless the verdict is keep. Refs #2417
