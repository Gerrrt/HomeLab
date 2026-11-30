# ADR-0151: Let whether a lab alert has gone unattended cross

**Status:** Accepted · 2026-11 · widens
[ADR-0088](0088-let-a-named-lab-services-health-cross-read-through-the-guest-agent.md),
as ADR-0088 widened
[ADR-0028](0028-let-guest-liveness-cross-but-not-guest-telemetry.md)

## Context

The lab's Prometheus on `alexander` evaluates its own rules and pages nobody.
[ADR-0020](0020-run-the-lab-stack-in-a-guest-with-its-own-prometheus.md) chose
that, on the ground that a lab Alertmanager's "entire output would be
notifications about a lab the operator is sitting in front of". ADR-0088 then
let one bit per named lab service cross, so that a *dead* lab service reaches
a phone. A lab service that is alive and reporting a problem still does not.

The audit of `alexander` on 2026-11-13 found that premise does not hold. Three
lab alerts were firing and nobody had seen them: `PbsJobFailed` for golem's
weekly verify had been firing for four and a half days, and two about `odin`'s
indexer for a day. Each was a real problem, each was in a rule the repository
wrote to catch exactly that, and each waited for someone to open the lab's
Grafana. The rules exist to be acted on, and nothing was telling anyone to act.

There were three ways to close it:

- **A lab Alertmanager, sending to a public ntfy topic.** This reverses
  ADR-0020. It is a second set of receivers in a second encrypted file, and it
  sends what each lab alert says to a third party over the internet.
- **A 99 → 30 pass** so the estate's Prometheus or Alertmanager can ask the
  lab's. ADR-0088 rejected the same pass for service health: a new path into
  the segment built to hold attackers.
- **One more bit through the guest agent,** on ADR-0088's terms.

## Decision

**Whether some warning or critical lab alert has been firing for six hours may
cross: one bit, read on the hypervisor through the guest agent by one fixed
command. Which alert, how many, and what any of them says stay in the lab.**

ADR-0088's table, extended once more:

| Crosses | Does not |
| --- | --- |
| Whether each named lab service is `running healthy` (ADR-0088) | Why it is not |
| **Whether a warning or critical lab alert has fired for six hours** | **Which alert, how many, their labels or their text** |

`scripts/collect-guest-service-state.sh` runs the command beside its service
checks, every five minutes, on `alexander` only:

```sh
docker exec lab-prometheus wget -q -T 10 -O - '<fixed URL>'
```

The URL is a constant in the script, already encoded. It asks the lab
Prometheus, on its own loopback, an instant query:

```promql
(count(ALERTS{alertstate="firing",severity=~"warning|critical"}
   and ALERTS{alertstate="firing",severity=~"warning|critical"} offset 6h)
 > bool 0) or vector(0)
```

That is 1 when an alert, matched on every label, is firing now and was firing
six hours ago, and 0 otherwise. The collector writes it as
`homelab_guest_lab_alerts_unattended`, and records the check's completion as
`homelab_guest_service_checked{service="lab-alerts"}`. The estate's
`LabAlertsUnattended` fires on 1 after fifteen minutes, at warning.

The reasons are ADR-0088's, and one more.

- **It is one bit, decided by a query the repository wrote.** The estate
  learns that the lab has a problem old enough to matter. It learns nothing
  about what the lab saw.
- **Nothing new is opened.** The same virtio channel, the same pass out of
  `Saruman`. The query runs inside `lab-prometheus` against its own loopback.
- **The six hours are the operator's attention, not the alert's.** A lab
  alert is for whoever is working in the lab, and most of them resolve while
  that person is there. One still firing six hours later has outlasted a
  session at the desk. The window is in the query rather than in the estate
  rule's `for`, because a `for` of six hours would forget a firing alert on
  the first unreadable answer and start again.

**The command runs as root inside the guest, and is fixed,** as ADR-0088's is.
It is built from constants in the script and nothing a guest said.

**The answer is hostile input.** The collector parses qm's JSON and then
Prometheus's reply inside it, in python, with the size capped before either is
read. It takes only a successful instant query with exactly one sample whose
value is the string `0` or `1`. Anything else, including a count, an error, no
sample or two, marks the check undone and writes no bit, so
`GuestServiceUnchecked` covers it. A lying `alexander` can say its alerts are
quiet when they are not, which is ADR-0088's accepted lie about its own
services, and no more.

## Consequences

- **An ignored lab alert reaches the phone.** `LabAlertsUnattended` is a
  warning, so it goes to `default`, the in-house ntfy, and repeats every twelve
  hours while it lasts, as warnings do. It is a prompt to open the lab's Grafana, not a page.
- **The notification says nothing about the lab.** The operator learns which
  alert from the lab, from Hicks or on `alexander`. That is the price of the
  bit, and it is the point of it.
- **A lab alert that flaps for six hours counts.** The query matches firing
  now and firing six hours ago, not firing throughout. An alert that resolved
  and returned in between has been a problem for six hours either way.
- **The lab's `info` alerts never cross.** Only `warning` and `critical` do.
  A lab rule whose severity is changed changes what reaches the phone, which
  is a change to `lab.rules.yaml` and reviewed there.
- **ADR-0020 stands.** The lab still has no Alertmanager and no receivers.
  This closes the gap ADR-0020 named for #257 by the route ADR-0088 already
  uses, not by giving the lab a voice of its own.
