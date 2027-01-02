# ADR-0246: Deny Domain Admins network logon on members, and give the servers a Tier 1 group

**Status:** Accepted · 2027-01 · supersedes
[ADR-0142](0142-keep-domain-admins-network-logon-on-members-until-the-titan-exercises.md)
· extends
[ADR-0136](0136-deny-the-domains-own-admins-the-console-on-members.md)

## Context

[ADR-0136](0136-deny-the-domains-own-admins-the-console-on-members.md) refuses
Domain and Enterprise Admins the console and RDP on members.
[ADR-0142](0142-keep-domain-admins-network-logon-on-members-until-the-titan-exercises.md)
kept their network logon until three exercises against `titan` were recorded,
and set a precondition for closing it: a Tier 1 group that administers the
servers. All three are recorded:

| Exercise | Reached `titan` as | Result |
| --- | --- | --- |
| [Resource-based constrained delegation](../exercises/2026-12-23-rbcd.md) (#1478) | `AD\Administrator` | SAM and LSA secrets read |
| [Constrained delegation](../exercises/2026-12-27-kerberos-only-cd-s4u2proxy-refused.md) (#1480) | nobody: the KDC refused the ticket | nothing |
| [NTLM relay](../exercises/2026-12-29-ntlm-relay.md) (#1781) | `AD\Administrator`, and `BAHAMUT$` | SAM read, and a share read |

So the gap is real, and the baseline ADR-0142 waited for exists. Ansible does
not need the right: it reaches a member as that member's local Administrator
([ADR-0140](0140-correct-why-adr-0136-leaves-domain-admins-network-logon.md)).
[Microsoft's guidance](https://learn.microsoft.com/windows-server/identity/ad-ds/plan/security-best-practices/appendix-f--securing-domain-admins-groups-in-active-directory)
is the same denial, on every member server and workstation.

The constrained delegation re-run
([#2569](https://github.com/Gerrrt/HomeLab/issues/2569)) is still open, and it
impersonates an administrator to `titan`. The three rules it has to prove,
`homelab-100102`, `homelab-100123` and `homelab-100124`, all read events a DC
writes before `titan` is contacted.

Giving `t1-admin` real rights exposes a second problem. A rebuild created all
three tier admins with one password, so `t1-admin`'s hash, taken from `titan`,
would also open a DC as `t0-admin`, a Domain Admin.

Review of this change found a third, older and wider. `roles/base` set the local
Administrator of all four members from `LAB_ADMIN_PASSWORD`, which is
`AD\Administrator`'s. Every member's SAM held the domain Administrator's hash, so
both SAM reads above were already a way to a DC, whoever may log on where.

## Decision

**Domain and Enterprise Admins are refused network logon on members.** All
three rights in *Deny Tier 0 Logon on Members* now name Tier 0 Admins, Domain
Admins and Enterprise Admins. The GPO's links are unchanged, so the DCs are
untouched.

**`Tier 1 Admins` administers `titan` and `ramuh`.** `roles/tiers` makes the
group with `t1-admin` in it, and `roles/tier1_admin` adds it to both servers'
local Administrators. It runs before `roles/gpos`, which refuses to write the
denial while the group is missing or empty. The endpoints get no such group:
they have `labadmin`, managed by LAPS.

**`t0-admin` has a password of its own**, `LAB_TIER0_ADMIN_PASSWORD`.

**The members' local Administrator has one too**, `LAB_MEMBER_ADMIN_PASSWORD`.
The DCs keep `LAB_ADMIN_PASSWORD`, because promotion makes `bahamut`'s local
Administrator the domain's. `lab-domain.yml` refuses to start unless the domain,
member, Tier 0 and lower-tier passwords are all set and all different.

**It is merged before #2569 is recorded and applied after.** Nothing applies
`ansible/` by itself, so the merge changes no guest. The denial cannot suppress
the re-run's alerts, but it would stop an impersonated `Administrator` at
`titan`, and the re-run should differ from the first run in as little as
possible.

## Alternatives considered

- **Keep the network logon.** The lab stays as easy to exploit as it was, and
  the recorded runs repeat exactly. But the credential that owns the forest can
  still land on the host built to be compromised, and that landing looks like
  any other logon. §5 built the tiers so that it would not.
- **Deny it, with a weakness tag that gives it back.** An exercise that needs an
  administrator on `titan` has `t1-admin`, so the switch would add a role, a
  check and two expectation files for a case already covered.
- **Take Domain Admins out of the local Administrators groups.** Microsoft
  advises against it, for recovery, and a Domain Admin could still log on as a
  user.

## Consequences

- **A Domain Admin arriving at a member is a 4625 there**, whether over SMB,
  WMI, SSH, a relay or a delegated ticket. It is recorded and forwarded. No
  Wazuh rule is scoped to it.
- **Exercises against `titan` that need an administrator land as `t1-admin`.**
  The recorded RBCD and relay runs, repeated as `Administrator`, now end in
  that 4625. The DC-side alerts are the same either way.
- **`titan` is still a relay target.** SMB signing stays as shipped, so
  [ADR-0029](0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md)
  holds.
- **BloodHound shows both groups.** It does not model a denied logon right, so
  Domain Admins keep their `AdminTo` edges, and `Tier 1 Admins` gains one to
  each server. No query in `stacks/bloodhound/paths.json` expects otherwise.
- **Until it is applied, a plain `verify.yml` fails**, on the new checks and by
  name.
- **`AD\Administrator`'s password counts as read.** The exercises dumped it with
  `titan`'s SAM. It is reset when the members' is split from it, which waits for
  nothing and is the first part of the runbook's §5 steps.
- **What stays open.** The four members share one local Administrator password, so
  a hash from one opens the others, endpoints and servers alike. LAPS would
  close that, and `roles/laps_policy` says why it leaves the account alone. Batch and service logon are not denied, though Microsoft
  lists both. `t1-admin` and `t2-admin` still share a password on a rebuild;
  `t2-admin` administers nothing. The live accounts date from the hand build and
  are never reset by the role, so whether `t0-admin` and `t1-admin` differ there
  is settled by resetting `t0-admin`, which the runbook's §5 includes.
