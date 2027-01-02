# ADR-0247: Audit process creation where Sysmon drops it at boot

**Status:** Accepted · 2027-01 · adds to
[ADR-0080](0080-record-the-lab-domain-with-sysmon-and-capture-on-demand-with-pktmon.md)
(a second record of process creation, on the two Windows 11 guests)

## Context

Sysmon's driver loads early in the boot and queues what it sees until its
service starts reading. On `carbuncle` and `siren` that queue, 50,000 events,
fills first. Every boot in their logs lost events: typically about 70 process
creations, 2,000 image loads and 26,000 to 39,000 registry events
([#2426](https://github.com/Gerrrt/HomeLab/issues/2426)). Sysmon 15.31 loses as
many as 15.22 did. The four servers have logged no such loss.

A lost event never reaches the Sysmon channel, so Wazuh cannot alert on it, and
what starts with Windows is where persistence hides.

Nothing else recorded those processes. No audit policy in the lab turned on
*Process Creation* (Security event 4688), and the two Windows 11 guests had no
audit GPO at all.

The config may not be able to fix it. Third-party descriptions of Sysmon, the
[TrustedSec community guide](https://github.com/trustedsec/SysmonCommunityGuide/blob/master/chapters/Sysmon.md)
among them, put the filtering in the service, which is after the queue.
Microsoft's documentation does not say, and lists no setting for the queue's
size. None of this has been tested here.

## Decision

**A GPO on `OU=Workstations` audits process creation. Garrett chose this on
2027-01-01 over recording the gap and leaving it.**

- **`Lab - Audit Workstations`** carries the 12 subcategories Windows audits by
  default, plus *Process Creation*. It has to carry the defaults, because an
  advanced audit policy replaces the basic one outright.
- **No command line in the event.** That is a separate registry policy, which
  `roles/gpos` cannot write today, and it would copy every command line, secrets
  included, into a second log. Sysmon has the command line for every process it
  does not drop.
- **The servers stay as they are.** They have shown no loss to make up for. If
  one starts dropping events, it gets the same line in its own audit policy.
- **No alert on a dropped event.** A rule on event 255 would fire at every boot
  of both guests. The only drops seen away from a boot, one on each guest on
  2026-12-10, came minutes before a Windows Update restart. A drop with no boot
  and no update near it would be a reason to look again.
- **The vendored Sysmon config does not change.** Whether removing its registry
  section would stop the loss is a test on `carbuncle`
  ([runbook](../runbooks/measure-sysmon-boot-drops.md)), not a decision made here.

## Consequences

- 4688 names the process, its parent and the account. It has no hash and no
  command line, so it says that something ran at boot, not all that it did.
- No detection rule reads 4688. It is there to search.
- Lost image loads and registry events are still lost, with no second record.
- Whether 4688 itself starts early enough in the boot is not known until the
  runbook measures it. If it does not, the gap is only partly covered.
- The Security log on both guests fills faster, by an amount not yet measured.

## Alternatives considered

- **Record the gap and change nothing.** Cheapest, but the lost processes would
  stay invisible when Windows can record them itself.
- **Process creation on all six guests.** More log volume on four guests with
  nothing missing.
- **Trim the config's registry rules.** It would mean leaving the vendored file
  (ADR-0080), and if filtering comes after the queue it changes nothing.
