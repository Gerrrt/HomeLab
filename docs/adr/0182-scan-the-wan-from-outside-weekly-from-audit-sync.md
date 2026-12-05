# ADR-0182: Scan the WAN from outside every week, from the private audit-sync repository

**Status:** Accepted · 2026-12 · builds on
[ADR-0044](0044-answer-the-endpoint-with-dynamic-dns-from-morpheus.md) and
[ADR-0168](0168-hold-the-ledger-token-in-a-repository-nothing-else-writes.md)

## Context

The 2026-11-30 audit handoff planned a WAN self-scan for Q2. Every perimeter
check this repository has looks from inside: the firewall claims
(ADR-0129), the neighbour diff (ADR-0157), the pf rule hygiene
(ADR-0181) and the remote path's own tests. None of them sees the house the
way the internet does, so a port forward added by hand in pfSense, or a UPnP
mapping, would show up only if someone thought to look.

A scan from outside needs a host outside, and its target and its result are
both on [`security.md`](../security.md)'s withheld list: the dynamic DNS name
answers with the WAN address, and an open port is a weakness until it is
closed. The weekly audit's runner is public, so neither can go there. Three
places were weighed: a workflow in the private Gerrrt/audit-sync, a small
VPS, or no scan.

## Decision

**A weekly workflow in Gerrrt/audit-sync, `wan-scan.yml`, scans every TCP
port of the address the dynamic DNS name resolves to, from a GitHub-hosted
runner, and files or comments on one `wan-scan` issue in Gerrrt/Lemmiwinks
for any open port not on its expected list.** Chosen by the owner on
2026-12-05.

- **Where.** audit-sync already holds the Lemmiwinks issues token and keeps
  ADR-0168's rule: no deploy keys, no sync, no collaborators. Its logs are
  private. It costs nothing, where a VPS is one more host to patch.
- **What stays out of the log.** The name is a repository secret, so GitHub
  masks it. The resolved address is masked before anything could print it,
  and nmap writes only to the runner's temporary directory. The issue carries
  ports and the run's link, never the address. Nothing about it is written
  here.
- **When it fails.** On any unexpected open port; on a name that does not
  resolve, or resolves to a private or CGNAT address; and on nmap output with
  no scanned host in it, which is how a broken nmap run shows. Those checks
  are about the scan, not the house: with `-Pn`, nmap counts the address as
  up whether anything answers or not, so a green run proves the name pointed
  at a public address and every port was probed, not that the house replied. A clean run comments on an open issue
  and leaves closing it to the owner. No AI runs in the job.

## Consequences

- **TCP and IPv4 only.** WireGuard's UDP port answers nothing to an
  unauthenticated probe, so a UDP scan would read the same whether the
  tunnel is up or down; GitHub's hosted runners have no IPv6 route, and
  pfSense routes no IPv6 inward. An inbound UDP forward added by mistake is
  not seen.
- **A WAN that drops everything looks like a house that is off.** The job
  proves the name resolves to a public address, not that the house answered.
  The remote path's own use is what shows the endpoint is up.
- **Weekly, Mondays 05:41 UTC,** ahead of the weekly audit. A port opened on
  Tuesday is seen six days later at worst.
- **The expected list lives in audit-sync** as an optional secret, not here,
  for the same reason as the endpoint's port.
