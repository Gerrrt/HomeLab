# Operating it

The estate is run so that the routine things happen without anyone
remembering them, and the unusual things fail loudly.

## How a merge reaches a host

Nobody deploys the observability stack, the household tier or the media
stack over SSH. Each of their hosts runs a timer that, every hour:

1. fetches `main`;
2. refuses it unless the tip commit carries GitHub's signature;
3. fast-forwards and runs the same `make up` a person would;
4. records what it deployed, and refuses to overwrite anything that was
   edited by hand on the host.

A host is installed in a dry mode that fetches, verifies and reports what it
*would* deploy without applying it. A runbook step turns application on.
Until then, a merge reaches that host only when someone runs `make up` there.

The wiki and the lab's own stacks have no such timer. They are deployed by
hand with `make up`, the wiki from a checkout whose signature is verified
first.

Two controls sit on top:

- **A hold.** New code waits a few hours before a host applies it, so a bad
  merge can be caught before it lands. `make converge-release` applies held
  code early, on purpose.
- **A freeze.** `make converge-freeze` stops a host applying anything until
  `make converge-unfreeze`. A failed deploy freezes the host by itself.

## The timers

Backups, configuration backups of the network devices, SNMP verification
and deployment itself are systemd timers, not chores. The alert rules that
come with them fire when a job has **stopped being run**, not only when one
failed, so a timer that silently disappears is noticed.

The checks that need a person, such as proving a backup key on removable
media still decrypts, have no timer. They get a deadline and an alert
instead.

## When an alert fires

Alerts route through one Alertmanager tree by severity. Every warning and
critical alert carries a `runbook_url`, and CI checks that the runbook and
the heading it names exist. Open the runbook first; its first step is the
first thing to do.

The runbooks are in
[`docs/runbooks/`](https://github.com/Gerrrt/HomeLab/tree/main/docs/runbooks).
One of them, the successor handover, is the front door for anyone who has to
run the estate without its builder: what it is, what to check on day one and
in what order, what fails soonest if nobody touches anything, and what can
safely be switched off.

## Keeping current

- **Dependabot** proposes image, action and package bumps weekly or
  monthly. An image bump changes only `compose.yaml`, or a built image's
  Dockerfile, because those are the only places a version may be written.
- **A weekly scan** checks every pinned image for fixable high and critical
  vulnerabilities, and keeps one issue open per affected image until a scan
  finds it clean. A finding that does not apply is answered with a VEX
  statement bound to one digest, which expires after 180 days.
- **The changelog** is folded together weekly from one file per entry, by a
  pull request a person merges.
