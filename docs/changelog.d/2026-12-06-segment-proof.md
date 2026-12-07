- **A probe that proves segmentation with packets, and a runbook to run it
  from every segment.** `scripts/segment_proof.py probe` runs on a host on one
  segment and tries one listener per segment, from
  `docs/segment-proof.json`, and the firewall's own address on every segment
  on ssh, http and https. It records only what happened, and needs only the
  standard library. `assert` judges a set of runs against
  `docs/firewall-claims.yaml` and the named passes the declaration lists, and
  counts a blocked result only when another run reached the same listener.
  `--check`, run by its self-test, holds every canary to `network.md` and
  keeps them off the decoy's ports.
  [ADR-0192](../adr/0192-prove-segmentation-with-packets-from-each-segment.md),
  [`prove-the-segmentation.md`](../runbooks/prove-the-segmentation.md).
  Not yet run; [#2134](https://github.com/Gerrrt/HomeLab/issues/2134) stays
  open until the first full set is recorded.
