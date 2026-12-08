# ADR-0196: Sweep two more ports per canary so the segment proof trips its alert

**Status:** Accepted · 2026-12

## Context

[ADR-0192](0192-prove-segmentation-with-packets-from-each-segment.md) has
`segment_proof.py probe` try one canary per segment and the firewall's own
addresses, and expects a run from Skids, Degens, CasaBonita or ImaginationLAN
to raise that segment's `*AttemptedLateralMovement` alert: blocked crossings
seen as well as stopped. The first full set, on 2026-12-07, raised only
`MediaAttemptedLateralMovement`
([#2157](https://github.com/Gerrrt/HomeLab/issues/2157)).

The rules explain it. Lab, Guest and Media drop any destination that is the
firewall's `.1`, so a run's 21 attempts at the firewall never count, and
leave six blocked canaries: about ten lines once a TCP SYN's retransmit is
counted, against a threshold of more than ten. Media went over; Lab and Guest
did not. The IoT rule does not drop the firewall's other addresses, yet it
did not fire either, so its first arm saw no more than ten distinct
destination:port pairs. The canaries are six; the attempts at the firewall on
ssh, http and https appear to leave no line, because the *Block SSH*,
*Block HTTP* and *Block HTTPS to pfSense* rows above the logged catch-all do
not log. That is read from the run, not from Loki.

ADR-0192 rejected scanning, because a sweep finds listeners without saying
which rule passed them and touches the decoy from Winterfell. A sweep that is
not judged, sent only from the four segments with an alert, to the canaries
it already tries, keeps both of those true.

## Decision

**A segment in `docs/segment-proof.json` may name its `lateral_alert`. A run
from that segment also tries every canary on another segment on each of
`sweep_ports`, 7 and 9, TCP. The sweep is not judged.**

- **Only from the four.** Skids, Degens, CasaBonita and ImaginationLAN name
  `IoT`, `Guest`, `Media` and `LabAttemptedLateralMovement`. Hicks and
  Winterfell name none and send no sweep, so the decoy on `prometheus` is
  never swept from Winterfell.
- **Not judged.** `assert` makes no row for a sweep attempt, so the counts
  stay what ADR-0192 defined. It names the alert each swept run should have
  raised and lists any sweep attempt that reached, for a person to read.
- **Held by `--check`.** It reads each named alert's threshold from
  `security.rules.yaml`, the lowest `> N` in its expression, and counts the
  canaries the claims say a run from that segment cannot reach. Six canaries
  on three ports each is eighteen attempts, at least one line each, and the
  check asks for more than the threshold with one canary's three to spare,
  so 13. One sweep port would leave 12 and is refused. It also refuses a
  sweep port that is a decoy port on a canary's host, or a canary's own port.
- **Ports 7 and 9.** Echo and discard: nothing on these hosts serves them,
  no decoy listens on them, and no pass names them.
- **A rule test holds the arithmetic.** `security.test.yaml` replays a Skids
  run at one line per attempt: with the sweep it fires, and without it, six
  pairs, it does not.

## Consequences

- A run from each of the four segments should raise its alert within about
  five minutes (`for: 5m`), and it resolves about ten minutes after the run.
  The runbook says so, and the record names which fired.
- A swept run takes about 24 s longer: twelve more blocked attempts at the
  2 s timeout.
- A canary added to the declaration raises every run's count, and a canary a
  new pass opens to a segment lowers it; `--check` catches the second.
- The rules are unchanged. Whether the firewall's ssh, http and https blocks
  should log is a separate question; a per-interface line count from Loki
  for the next run would settle what they do now.
- Refs [#2157](https://github.com/Gerrrt/HomeLab/issues/2157).

## Alternatives considered

- **Lower the rules' thresholds.** Skids' own devices reach 73 lines in ten
  minutes at three pairs on an ordinary hour; a threshold the proof crosses
  with six attempts would fire on the house.
- **Count the firewall's own addresses again.** They were left out because
  phones ask their gateway for NAT-PMP and UPnP on their own; that is noise
  the rules were built to drop.
- **Say the proof does not trip the alerts.** It would leave the alerts
  unexercised by anything but a real scan, which is what they exist for.
- **Run the probe twice.** It doubles the lines, but not the IoT rule's
  distinct pairs, so Skids would still not fire.
