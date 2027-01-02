# ADR-0249: Build the second forest as one DC, with the trust as a switch

**Status:** Accepted · 2027-01 · amends
[ADR-0029](0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md)
(a seventh guest) and
[ADR-0226](0226-order-the-red-team-additions-to-the-lab.md) (built out of order,
and always on), and adds to
[ADR-0083](0083-give-the-lab-domain-its-deliberate-weaknesses-as-switchable-tags.md)
(two more switches)

## Context

[ADR-0226](0226-order-the-red-team-additions-to-the-lab.md) lists six red-team
additions. The fifth is a second forest with a trust
([#2416](https://github.com/Gerrrt/HomeLab/issues/2416)): with one forest, the
lab cannot practise trust enumeration, roasting across a trust or what SID
filtering stops, and nothing there has shown whether the SOC would see them. That
record also chose the shape, a separate forest and not a child domain, because a
child domain's admin can reach the forest root and would leave a standing path to
Domain Admin with every switch off.

It said to fit `Saruman`'s bought memory first, which
[was done on 2026-12-24](../changelog.d/2026-12-24-saruman-256-gb.md), and it put
AD CS ([#2413](https://github.com/Gerrrt/HomeLab/issues/2413)) and the Linux host
([#2415](https://github.com/Gerrrt/HomeLab/issues/2415)) ahead, because both give
the trust more to reach. Neither is built.

## Decision

**One always-on DC in a forest of its own. The trust is a switch, and so is the
one account there to roast. Both are absent by default.**

| | Value |
| --- | --- |
| DC | `zodiark`, `10.0.30.58`, VMID 158, from template 912, 4 GiB and 60 GiB |
| Forest | `ivalice.internal`, NetBIOS name `IVALICE` |
| Trust | `forest_trust_state`: a two-way forest trust with Windows' default SID filtering |
| Roastable account | `second_forest_roast_state`: `svc-ledger`, with an SPN and a weak password |

- **Built now.** The trust's own exercises need neither #2413 nor #2415. Those
  two find the trust already there.
- **Always on.** A DC that is off most of the time drops its agents, its clock
  and its evaluation metric, and each would then need an exception. 4 GiB is
  cheap on 256 GB.
- **The name is the one ADR-0029 kept in reserve.** `.internal` is reserved from
  delegation, and nothing about the name suggests it belongs to
  `ad.matrix.elysium`.
- **Each forest forwards the other's zone only while the trust is on.** The
  conditional forwarders are made and removed by the same switch. `morpheus` is
  not changed, and no delegation is added, as ADR-0029 requires.
- **The two forests share no password.** With one Administrator password for
  both, either forest's hash would open the other with no trust at all.
  `second-forest.yml` refuses to run while any two match.
- **It has its own inventory group and playbook.** `second_forest` is beside
  `lab_domain`, never inside it, so no play of `lab-domain.yml` reaches
  `zodiark`. `second-forest.yml` reuses the same roles with that group's values.
- **The machine account quota is 0 and the spooler is off**, as on the lab
  domain's DCs
  ([ADR-0141](0141-switch-three-of-the-dcs-shipped-defaults-and-keep-dsheuristics.md)).
  Otherwise the forest would offer a way in that no switch here controls.

**Detection comes with it.**

- `zodiark` runs the same Wazuh, Velociraptor and Sysmon as the other DCs, under
  the same DC audit policy. Both forests now also audit writes to a trust's
  `trustAttributes`.
- **Rule 100138** alerts on a trust created, removed or changed, and on a direct
  write of `trustAttributes`. It leaves out one thing: the change Windows records
  as `ANONYMOUS LOGON` when it rotates a trust's password by itself.
- **Rule 100106 is not extended.** It lists the accounts that may replicate the
  directory. `zodiark` is the only DC of its forest, so it has nobody to
  replicate with, and a replication by it is worth an alert. Listing it in advance
  would hide exactly that. It is added on the day that forest gets a second DC.

## Alternatives considered

- **A DC and a member, 8 GiB.** The member would give the far side a server to
  attack. Nothing planned needs it yet, and it can be added later.
- **On demand, as ADR-0226 had it.** It saves 4 GiB that is not needed, for the
  exceptions described above.
- **A one-way trust.** Smaller, but it allows only half the exercises. Two-way is
  also what a merger usually leaves behind.
- **Permanent forwarders.** Simpler, but each forest could then look up the
  other's DCs at all times. With them in the switch, a plain run proves the two
  are strangers.
- **Unbound on `morpheus` answering for both zones.** It would put the lab's
  names on the house's resolver, which ADR-0029 refused.
- **A switch that relaxes SID filtering.** A later exercise may want one. The
  first should show what the default stops.

## Consequences

- **A second evaluation clock.** `zodiark` is on the 180-day Server evaluation.
  The existing expiry alert covers it. Rebuilding it is one guest and needs no
  second DC to hold roles meanwhile.
- **Three more secrets in `phoenix.env`**: `LAB_FOREST2_ADMIN_PASSWORD`,
  `LAB_FOREST2_DSRM_PASSWORD` and `LAB_FOREST2_WEAK_PASSWORD`.
- **The trust touches the lab domain.** It is the one play of `second-forest.yml`
  that runs on `bahamut`. Each end can be removed with the other DC off, so a
  lost `zodiark` cannot leave the lab domain holding a trust.
- **Exercises run in the lab domain see a new neighbour.** `zodiark` is on the
  same segment, trust or no trust, so a scan or a capture there will include it.
- **Left out on purpose:** the OpenVAS scan's scope, and PingCastle and
  BloodHound runs against the new forest. Each has an accepted baseline of its
  own. `verify.yml` is what proves this forest's switches are off.
- **Reopened by:** a second DC or a member in `ivalice.internal`; a third forest;
  or an exercise that needs SID filtering relaxed.

Not yet proved, and to be settled on the lab:

- that the trust can be created over the SSH key logon Ansible uses, with
  credentials given explicitly for both forests. The fallback is to create each
  end on its own DC with a one-time password;
- the fields Windows writes in event 4707, and the service name in the referral
  ticket `bahamut` issues. The replay cases are built from Microsoft's
  documentation;
- that a ticket for `svc-ledger` asked for across the trust is AES, as
  [ADR-0218](0218-make-the-lab-service-accounts-aes-only.md)
  has it inside one forest.
