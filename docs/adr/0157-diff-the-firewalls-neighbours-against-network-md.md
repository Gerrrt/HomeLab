# ADR-0157: Diff the firewall's neighbours against `network.md` every day

**Status:** Accepted · 2026-12

## Context

`docs/network.md` is the authority for hosts and addresses. `check_docs.py`
holds it to `snmp.yaml`, `architecture.md` and `hardware.md`, but nothing
holds it to the network itself. A device given a static address and never
written down, or a documented address now answered by different hardware,
stays invisible until someone reads `arp -an` on `morpheus` by hand. The
audit of 2026-11-13 found three pool leases it could not name.

What exists already:

- [ADR-0019](0019-read-device-joins-from-the-dhcp-server.md) ships Kea's lease
  events to Loki, and the unknown-device rules fire when a MAC Loki has not
  seen in seven days takes a lease. They see DHCP only. They do not see an
  address set statically, and they do not read the document.
- The job key reaches the firewall only through its gate
  ([ADR-0150](0150-hold-the-job-key-to-a-forced-command-on-the-firewall-and-off-trinity.md)), which
  answers named, read-only verbs.

The outside gap analysis recorded in the changelog on 2026-11-30 asked for an
asset discovery diff: CIS Controls 1 and 2, inventory of what is on the
network.

## Decision

**Add one read-only verb to the gate, `arp-table` (`arp -an`). A daily job on
`prometheus`, `network-inventory`, compares each segment's ARP neighbours
against that segment's table in `network.md` and the DHCP pools in
`config.xml`. It exits 1 on a neighbour that is undocumented or on
different hardware.**

- **Undocumented:** a neighbour outside every DHCP pool of its segment, at an
  address no row of that segment's table holds. A neighbour inside a pool is
  a lease, and the unknown-device rules already watch leases.
- **Different:** a neighbour at a documented address whose MAC OUI is not
  the row's. A row with no OUI matches any hardware.
- **Absent** is reported and never fails. An ARP entry expires after twenty
  minutes of silence, so a device that is off is not wrong.
- **What leaves the firewall.** `config.xml` is read through the existing
  `config-xml` verb and parsed in memory for its pool bounds. It is never
  written. The output goes to the journal and names segments, addresses and
  OUIs, never a full MAC, which is the line `network.md` itself draws
  ([`security.md`](../security.md#what-this-repository-deliberately-does-not-publish)).
- **No new alert.** The job runs through `run-scheduled.sh`, so a finding is
  a `ScheduledJobFailed`, as a `firewall-claims` finding is. In the controls
  catalogue it is `INV-02`.

## Alternatives considered

- **`nmap -sn` per VLAN from `prometheus`.** Declined. `prometheus` sits on
  Winterfell and reaches the other segments only on named ports, by design.
  Sweeping them would need firewall passes that exist for nothing else. The
  firewall already has every segment's neighbours.
- **A MAC allowlist in the repository.** Declined. `security.md` withholds
  full MACs, and the unknown-device rules hold no allowlist for that reason.
  This compares addresses and OUIs, which `network.md` already publishes.
- **The Kea lease file instead of ARP.** Declined. It holds leases, which
  are the pool, and the pool is the half already watched. ARP holds
  statics too.
- **A metric per segment and an alert of its own.** Declined. One finding
  is one document to fix, and `ScheduledJobFailed` names the job. The
  journal names the device.

## Consequences

- **The gate changes.** Until `make firewall-gate` installs the new one from
  a Hicks workstation, the gate refuses `arp-table`. The job then exits 2
  and `ScheduledJobFailed` fires with that reason. The timer is installed by
  `make install-timers`, so the two go in together.
- The first run will likely find rows `network.md` has never had. Each is
  either a row to add or a device to remove.
- Firmware and end-of-life versions, the other half of the analysis's
  inventory item, are not in this decision.
