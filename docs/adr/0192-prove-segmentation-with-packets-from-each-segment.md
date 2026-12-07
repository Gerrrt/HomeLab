# ADR-0192: Prove segmentation with packets sent from each segment, judged against the firewall claims

**Status:** Accepted · 2026-12

## Context

Segmentation is this estate's first control
([ADR-0002](0002-vlan-segmentation-strategy.md)), and what it claims is
checked carefully, but only on paper. `docs/firewall-claims.yaml` says which
segments each segment reaches and which of the firewall's own addresses it
reaches on ssh, http and https. `scripts/check_firewall_claims.py` derives
those answers from the running ruleset every day and fails on a difference
([ADR-0026](0026-check-the-documents-where-the-truth-is.md),
[ADR-0129](0129-close-the-firewalls-own-addresses-and-take-passwords-off-its-ssh.md)).

That is a proof about the rules as a parser reads them. Several faults leave
it true and the house open: a VLAN interface assigned to the wrong segment, a
switch port on the wrong PVID, a rule pf evaluates differently from the
parser, or a host with a leg on two segments. None of them is in `pfctl -sr`.
Nothing in the repository has ever sent a packet from one segment to another
to see what happens.

## Decision

**`scripts/segment_proof.py probe` runs on a host on one segment and tries one
listener in every segment (a canary, in `docs/segment-proof.json`) and the
firewall's own address on every segment on ssh, http and https.
`segment_proof.py assert` judges a set of runs, one per segment, against
`docs/firewall-claims.yaml` plus the named and host-scoped passes the
declaration lists. It runs by hand, not on a timer, and its result is recorded
as a changelog entry.**

- **The probe reads no expectations.** It writes what happened to each attempt
  (`connected`, `reset`, `silent`, `unreachable`, or `replied` for a ping) and
  nothing else, so a wrong expectation cannot make it report a pass. It is
  standard library only, so a laptop joined to the guest or IoT Wi-Fi runs it
  as it is.
- **A reset counts as reaching.** The ruleset blocks rather than rejects on
  these ports, so a reset means a network stack answered.
- **Blocked needs a control.** Silence from a canary is also what a canary
  that is down looks like. A blocked result counts only when some run in the
  same set reached that canary; otherwise it is `unproved`, and `--strict`
  fails on it. Each canary is chosen so a run that is expected to reach it
  exists: its own segment, or a pass `network.md` records.
- **Canaries are never decoy ports.** `--check` reads the OpenCanary service's
  published ports and refuses a canary on one, and holds every canary and
  gateway to a row in `docs/network.md` and every claims interface to a
  segment. The self-test runs `--check` on the repository's own files.
- **The prober's address is kept only when a pass names it.** Every such
  address is already in `network.md`; an ordinary laptop's lease is not
  needed and is not written down.

## Alternatives considered

- **A timer on the always-on hosts.** `oracle`, `phoenix` and `heimdall` sit
  on Winterfell, ImaginationLAN and Hicks, so three of seven segments could
  probe themselves daily. The three terminal segments, which matter most,
  have no host of ours, and a daily run from the lab would raise
  `LabAttemptedLateralMovement` every day and teach everyone to ignore it.
  Revisit once a quarterly manual run has shown what it costs.
- **Scan whole subnets with nmap.** It would find more listeners and prove
  less: an open port nobody expected says nothing about which rule passed it,
  and a sweep from Winterfell touches the decoy. One known listener per
  segment answers the question the claims file asks.
- **Derive expectations inside the probe.** That would put PyYAML on every
  laptop and let one wrong declaration produce matching expectations and
  results in the same run.

## Consequences

- A run from Skids, Degens, CasaBonita or ImaginationLAN crosses more than ten
  destination:port pairs and should raise that segment's
  `*AttemptedLateralMovement` alert. The runbook records whether it did: the
  alert firing is the second half of the proof, that blocked crossings are
  seen as well as stopped.
- UDP is not tested, because a dropped and an unanswered datagram look the
  same. Nor is the WAN address, which is not published, nor any port but the
  canary's. Narrow passes stay the claims file's to prove.
- A pass added to or removed from a canary's host changes the expectation
  only through `firewall-claims.yaml` or the declaration. A new pass to a
  canary port needs a `named_from` or `host_scoped_from` entry in the same
  change as the `network.md` row that records it.
- No control is added to `controls/controls.yaml` yet. A manual run is not
  evidence the catalogue can watch; after the first recorded run, a control
  with its own evidence is a separate decision.
- Refs [#2134](https://github.com/Gerrrt/HomeLab/issues/2134).
