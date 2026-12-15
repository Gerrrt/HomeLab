# ADR-0215: Add Defender-on Windows targets on `gandalf`'s no-egress bridge

**Status:** Accepted · 2026-12

## Context

The offensive range needs Windows targets that fight back. The lab domain's
endpoints (`carbuncle`, `siren`) exist to be *watched*: they feed the SOC, and
the whole point of the lab domain is whether a detection fires
([ADR-0029](0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md)).
Practising loader, AMSI and injection evasion against those would pollute that
baseline with attacker noise the SOC is not meant to be modelling.

What is wanted instead is the opposite of a watched box: a Windows target with
Microsoft Defender turned on and nothing watching it, so a loader either lands
or it does not, and the only feedback is Defender's own. That belongs where the
deliberately vulnerable targets already live — `gandalf`'s routeless internal
bridge — not on the estate network the SOC observes.

`gandalf` has exactly the right place for it.
[ADR-0017](0017-buy-ifrit-for-iops-and-keep-the-range-disposable.md) and
[ADR-0014](0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md)
gave the range a second bridge, `vmbr1` (`172.30.30.0/24`), with no physical
port and no route anywhere; a netdev ingress table drops every frame to the
host (`security.md`). The existing Linux targets (`172.30.30.100`–`102`) sit
there. Windows targets join them.

## Decision

**Clone Windows 11 Pro (template 911) and Windows Server 2025 (template 912)
onto `gandalf`'s `vmbr1`, VMIDs 103 and up, with Defender left on.**

- **On `vmbr1` only.** No egress, no route to the estate, reachable only from
  `ragnarok` across the same routeless bridge. A target that is popped can
  reach nothing — the containment the Linux targets already rely on.
- **Defender stays enabled.** That is the feature, not an oversight. These
  boxes exist so a payload meets a live endpoint defence.
- **On demand, 4–8 GiB each.** Powered up for a session and off between. They
  are not always-on and are not backed up: a target is cheap to re-clone from
  its template, which is the range's disposable posture
  (ADR-0017).
- **Stale signatures are accepted as the default.** With no egress, Defender's
  signature feed goes stale. For most evasion practice that is fine — the
  engine and its behavioural defences are what a loader has to beat, and
  "Defender present, baseline engine" is a fair target. When a specific test
  needs current signatures, move the NIC to `vmbr0` (VLAN 30, egress open by
  ADR-0014) long enough to update, then return it to `vmbr1`. That move is a
  deliberate, logged step in the target's runbook, not a standing connection.

## Consequences

- **The SOC baseline is untouched.** These targets are off the estate network
  and feed nothing, so attacker activity against them never reaches the lab
  domain's detections. The watched boxes stay clean; the unwatched boxes take
  the abuse.
- **No new egress or inbound exposure.** `vmbr1` routes nowhere and drops
  frames to the host, so a Windows target with Defender beaconing out simply
  cannot — the bridge gives it nowhere to go. The only deliberate exception is
  the manual, temporary NIC move to refresh signatures.
- **A popped Windows target cannot pivot.** Same as the Linux targets: no route
  off `vmbr1`, so compromise is contained to the bridge.
- **Licensing is the operator's to track.** The Windows 11 Pro keys are the
  lab's (ADR-0029); Server 2025 runs under its evaluation terms, re-cloned when
  the evaluation lapses, as the lab's servers are.
- **This is authored ahead of the build.** The guests in `tofu/`, the template
  clones and the Defender-signature-refresh step come in the pull request that
  builds them, with an explicit runbook. The counts and host rows in
  `network.md` and `hardware.md` get their current-state updates then.
- **This decision is reopened** if a Windows target is ever asked to sit on the
  estate network or to feed the SOC — at which point it is a lab-domain
  endpoint under ADR-0029, not a range target.
