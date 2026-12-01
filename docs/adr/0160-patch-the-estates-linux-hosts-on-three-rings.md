# ADR-0160: Patch the estate's Linux hosts on three rings

**Status:** Accepted · 2026-12

## Context

`SecurityUpdatesPending` (a week) and `RebootRequired` (three days) say when a
host has fallen behind. Nothing said how each host is meant to keep up.

- The Packer template, `heimdall` and `golem` each enable unattended-upgrades
  in their own runbook.
- The other hosts run whatever their installer left.

So whether a host may reboot itself at night had no written answer. For
`trinity`, which runs the family's services, the answer matters.

The obvious tool is an Ansible role, but `ansible/` configures the lab domain
from `phoenix` on VLAN 30. VLAN 30 is reachable from the trusted segments
and never reaches them ([`security.md`](../security.md)),
and opening a path into the house to push apt settings would trade a written
schedule for a new way in.

## Decision

**Each Debian-family host takes security updates unattended, on one of three
rings, written by `scripts/configure-patching.sh` run on the host itself.**

| Ring | Hosts | Updates | Reboots itself |
| --- | --- | --- | --- |
| 0 | `odin`, `phoenix` | daily 03:30 | at 04:00, if one is needed |
| 1 | the other Linux hosts | Thursday 03:30 | at 04:15, if one is needed |
| 2 | `trinity` | Sunday 04:00 | never; `RebootRequired` says when, and a person picks the window |

- **Security origins only:** `-security`, plus Ubuntu Pro's ESM pockets where
  Pro is attached. The packaged origin lists are cleared first, because apt
  appends to them and Debian's default also allows point releases.
- **Docker is left out of the unattended runs.** Docker Engine, containerd and
  the compose plugin are on unattended-upgrades' blacklist, because an engine
  upgrade restarts every container. They are upgraded by hand in the monthly
  window. This is a blacklist, not an `apt-mark hold`, so a plain
  `apt upgrade` still takes them.
- **`needrestart` restarts services itself.** It never restarts `dockerd` or
  `containerd`.
- **The script refuses a Proxmox host.** `Saruman` stays manual, after a
  backup.
- **The script refuses a host that is not in its table** unless `--ring` is
  given.

## Consequences

- The rings are staggered windows, not a gate. A bad update usually reaches
  the canaries before ring 1 and ring 1 before `trinity`, but nothing holds a
  later ring until an earlier one has run it for a set time. An update
  published on a Wednesday night reaches the canaries and ring 1 the same
  Thursday morning. Gating on tested package versions was not built: for a
  household estate, `trinity` never rebooting itself is the protection that
  matters.
- `trinity` never restarts itself. It can sit on a pending reboot until
  `RebootRequired` fires and someone acts.
- The schedule is in the repository. Each host only gets it when someone runs
  `configure-patching.sh --install` there, and `--check` says whether the host
  still matches.
- The appliances keep their vendor paths, and `heimdall` keeps its own:
  `morpheus`, `neo`, `smaug`, the iLO and the UPS card. The lab domain stays
  unpatched by
  [ADR-0137](0137-leave-the-lab-domain-unpatched-and-refresh-it-by-rebuild.md).
