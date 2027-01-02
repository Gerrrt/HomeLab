# ADR-0226: Order the red-team additions to the lab

**Status:** Accepted · 2026-12

> **Renumbered to 0226 on 2026-12-22.** This landed as ADR-0225 in #2419,
> after #2409 had already taken that number for the weekly mutation score.
> #2419's checks had passed before #2409 merged, so nothing stopped it.
> `scripts/check_docs.py` caught it on `main`, and its rule, that the one that
> landed second renumbers, chose which moved. The decision is untouched. Text
> that predates the renumber, including #2419's own commit and description,
> calls it 0225.
>
> **Item 1's LAPS switch is corrected, 2026-12.** It is described below as one
> over-broad read right. LAPS passwords are encrypted, so a reader must also be
> in the group they are encrypted to.
> [ADR-0229](0229-manage-labadmin-with-laps-and-give-ramuh-a-gmsa-each-with-a-reader-switch.md)
> makes the switch a membership of that group.
>
> **Item 2's open question is settled, 2027-01.** A plain run removes the CA.
> [ADR-0248](0248-add-ad-cs-to-the-lab-domain-as-a-switch-and-remove-it-on-a-plain-run.md)
> says what that removes, and adds the guest.
>
> **Item 4 is built before item 2, 2027-01.** The domain-joined Linux host goes
> ahead of AD CS, the swap *Alternatives considered* names.
> [ADR-0245](0245-join-a-linux-host-to-the-lab-domain.md) is its decision.
>
> **Item 5 is built out of order and always on, 2027-01.** It is placed after
> items 2 and 4 below, and its DC is described as started on demand.
> [ADR-0249](0249-build-the-second-forest-as-one-dc-with-the-trust-as-a-switch.md)
> builds it before both, and keeps the DC running.

## Context

The owner is moving into red-team work and asked what to add to the lab for
it. Six additions are weighed here: AD CS with ESC1 to ESC8, a second domain
with a trust, a domain-joined Linux host, gMSA and LAPS, an EDR beyond
Defender, and a modern web or API target.

Four things already decided shape the answer:

- [ADR-0145](0145-run-no-ad-cs-in-the-lab-domain-so-no-ldaps-or-pkinit.md)
  excludes AD CS, and says what an AD CS exercise would need: a decision of
  its own, a member server, switchable templates, and a plain run that removes
  them.
- [ADR-0083](0083-give-the-lab-domain-its-deliberate-weaknesses-as-switchable-tags.md)
  makes every weakness a switch that is off by default, with `verify.yml` as
  the negative test.
- [ADR-0029](0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md)
  sizes the domain at six guests, and is reopened by a seventh.
- [ADR-0224](0224-accept-sarumans-hicks-leg-and-what-it-gives-a-lab-escape.md)
  is reopened if a range target, or a guest built from outside code, moves
  onto `Saruman`.

**Exercises already waiting.** One weakness has a recorded exercise, the
Kerberoast. Six do not: #1476, #1477, #1478, #1479, #1480 and #1781. Wazuh
rules 100122 to 100125 have fired only on replayed events, never on the lab.

**Room on the hosts**, as allotted to guests, not measured use:

| Host | Fitted | Always on | With what is usually started | Left |
| --- | --- | --- | --- | --- |
| `Saruman` | 128 GB | 68 GiB | 84 GiB, with both endpoints and `eden` | about 44 |
| `gandalf` | 64 GB | 20 GiB | about 45 GiB, with every guest on | about 19 |

"Left" is before the hypervisor's own use, and on `gandalf` before the ZFS
cache. Starting every on-demand guest on `Saruman` at once already asks for
more than 128 GB. Eight more 16 GB modules are bought for it and not fitted;
[ADR-0219](0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md)
needs part of that for `odin`'s move to Wazuh 5.0.

## Decision

**Finish the six waiting exercises, then add the items in the order below.**
This record sets the order and authorises no build. Each item gets its own ADR
or pull request.

| # | Addition | Memory | Licence | Teaches | Needs from the SOC |
| --- | --- | --- | --- | --- | --- |
| 1 | gMSA and LAPS | None | None | Who can read a managed password | Auditing of reads, and two rules |
| 2 | AD CS, ESC1 to ESC8 | 4 GiB, `Saruman` | Server evaluation, 180 days | Certificate abuse, PKINIT, relay to enrolment | CA auditing, template auditing, rules for issue and logon |
| 3 | Web and API target | 4 GiB, `gandalf` | Free, open source | API authorisation flaws, SSRF, token handling | Nothing, by design |
| 4 | Domain-joined Linux host | 2 to 4 GiB, `Saruman` | Free | Keytabs, ticket caches, SSSD, sudo granted from AD | A Linux agent, file and login rules |
| 5 | Second forest, with a trust | 4 GiB, or 8 with a member, `Saruman` | Server evaluation, 180 days | Trust enumeration, roasting across a trust, SID filtering | Agents and audit policy in the new forest |
| 6 | EDR beyond Defender | About 8 to 12 GiB on `gandalf`, or none for a cloud one | Free tiers are partial; see below | Evasion against behavioural detection | Its own console, kept out of Wazuh |

Every size is a proposal, taken from the lab's existing guests or, for items 3
and 6, estimated. None has been measured. Items 2, 4 and 5 together add 10 to
16 GiB to `Saruman`, which fits today. Fit the bought memory before item 5,
because `odin` needs its share first.

The order puts free work first, then the widest gap. Item 1 costs nothing and
builds the read auditing that item 2 reuses. Item 2 covers the largest
technique family the lab lacks. Item 3 depends on nothing else, so it can move
to any slot. Items 4 and 5 give more once 1 and 2 exist, because managed
passwords and certificates are then reachable from Linux and across the trust.
Item 6 costs the most and has the weakest free options.

### 1. gMSA and LAPS

- **Cost.** No guest. Windows LAPS is
  [built into Windows](https://learn.microsoft.com/windows-server/identity/laps/laps-overview),
  and the domain's functional level already allows it to encrypt passwords.
  A gMSA needs
  [one KDS root key](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/group-managed-service-accounts/group-managed-service-accounts/manage-group-managed-service-accounts).
- **Teaches.** Finding who may read a managed password, reading it, and using
  it. The switch is one over-broad read right on each. The correct
  configuration is the default state.
- **SOC.** `ds_audit` audits attribute writes only, so a read of either
  password logs nothing today. It needs read-audit entries and rules on event
  4662. Rule 100123 skips service names ending in `$`, which is right for a
  gMSA, whose password is not worth cracking.
- **Watch for.** LAPS extends the schema, and a schema change is not undone;
  only a forest rebuild clears it. LAPS should manage `labadmin` on the two
  endpoints and nothing else, because the pipeline sets the built-in
  Administrator's password itself. That ends the shared `labadmin` password,
  which `roles/endpoint_admin` leaves to #449 to keep or drop.

### 2. AD CS, ESC1 to ESC8

- **Cost.** One member server for the CA. AD CS is a role of Windows Server,
  with no licence of its own.
- **Teaches.** The eight are not equal exercises on Server 2025:

  | Paths | On this domain |
  | --- | --- |
  | ESC1, ESC2, ESC3 | Template settings. ESC1's request must also carry the target's SID, because DCs now enforce strong certificate mapping |
  | ESC4, ESC5, ESC7 | Access rights on a template, on a PKI object, and on the CA |
  | ESC6 | [Broken on patched DCs](https://specterops.io/blog/2022/11/09/certificates-and-pwnage-and-patches-oh-my/) unless the SID check is also got round |
  | ESC8 | Relay to web enrolment. Server 2025 [turns on Extended Protection](https://msrc.microsoft.com/blog/2024/12/mitigating-ntlm-relay-attacks-by-default) for AD CS, so this switch must turn a shipped default off |

  This comes from published research, not from this domain. The build ADR
  proves each path before it gets a switch.
- **SOC.** The most work of the six. The member audit policy lacks
  *Certification Services*. The CA has
  [an audit filter of its own](https://learn.microsoft.com/windows-server/identity/ad-cs/secure-delegate-audit-certification-authority)
  to set. `ds_audit` covers the domain partition, and templates live in the
  Configuration partition. Rules are then needed for certificates requested
  and issued (4886, 4887), for template changes, and for a logon by
  certificate (4768).
- **Watch for.** A CA changes the baseline even with every switch off. Under
  the default templates, DCs enrol for certificates of their own, and PKINIT
  and shadow credentials start to work. ADR-0145's check, *no enrolment
  service and no NTAuth CA*, would then fail by design. The build ADR has to
  choose between a plain run that removes the CA, its directory objects and
  the DCs' certificates, and one that keeps a hardened CA and proves a
  narrower claim. ADR-0145 asks for the first. BloodHound's baseline
  ([ADR-0191](0191-diff-bloodhound-snapshots-against-the-weakness-tags.md))
  has to be taken again either way.

### 3. A modern web or API target

- **Cost.** One Linux guest on `gandalf`'s `vmbr1`.
  [OWASP crAPI](https://github.com/OWASP/crAPI) is Apache-2.0. Its compose
  file sets limits of about 1.8 GiB, not counting two containers that have
  none. [Juice Shop](https://github.com/juice-shop/juice-shop) is MIT and can
  share the guest.
- **Teaches.** Broken object and function authorisation, SSRF and token
  flaws, in a target made of several services. The three Linux targets there
  now are older and teach none of this.
- **SOC.** Nothing. `vmbr1` is unwatched by design. Watching a web attack
  would be a different exercise, with its own decision.
- **Watch for.** It is outside code, deliberately vulnerable, so it stays off
  `Saruman`. `vmbr1` has no route out, so its images are staged in.

### 4. A domain-joined Linux host

- **Cost.** One guest, cloned from the Linux template 901.
- **Teaches.** Stealing a keytab or a ticket cache, reading SSSD's cached
  secrets, and moving between Linux and AD. The switches would be a readable
  keytab and a broad sudo rule granted to an AD group.
- **SOC.** `garuda`'s agent packages
  ([ADR-0092](0092-enrol-garuda-in-odins-soc-with-debian-packages-staged-on-odin.md))
  serve it. It needs its own agent group, rules for keytab and cache access,
  and Linux audit logging. Rule 100125 allows only `Administrator` to join a
  computer, so a join by any other account raises an alert.
- **Watch for.** The lab's domain pipeline is Windows only. This is its first
  Linux member.

### 5. A second domain, with a trust

- **Cost.** One DC, started on demand. A member server doubles it, and gives
  the far side something to attack.
- **Teaches.** Enumerating a trust, roasting across it, foreign group
  membership, and what SID filtering stops.
- **Shape: a separate forest with a forest trust, not a child
  domain.** A forest is the security boundary and a domain is not. An admin of
  a child domain can reach the forest root, so a child would leave a standing
  path to Domain Admin with every switch off. A forest trust filters SIDs by
  default, and it can be a switch.
- **SOC.** Agents, audit policy and `ds_audit` entries in the new forest, and
  a rule for a trust being made or changed. Rule 100106 names `BAHAMUT$` and
  `LEVIATHAN$` as the only accounts that may replicate, so a new DC that
  replicates has to be added.
- **Watch for.** Name resolution between the forests, and a second evaluation
  clock to watch.

### 6. An EDR beyond Defender

- **Cost**, from vendor pages read on 2026-12-22:

  | Option | Licence | Limit |
  | --- | --- | --- |
  | Elastic Defend, self-hosted | Free tier | Malware prevention only; [behaviour and ransomware protection need a paid tier](https://www.elastic.co/docs/solutions/security/configure-elastic-defend/configure-an-integration-policy-for-elastic-defend) |
  | LimaCharlie, cloud | [Free for two sensors](https://limacharlie.io/pricing), then about $3 an endpoint a month | Needs internet; telemetry leaves the lab |
  | Defender for Business servers, cloud | [About $3 a server a month](https://learn.microsoft.com/en-us/defender-business/mdb-faq), on top of a base plan | Needs internet; same vendor as today's Defender |

- **Teaches.** Working against process, memory and behaviour detection rather
  than signatures. That is what a red team meets on real estates.
- **SOC.** Read alerts in the EDR's own console. Feeding them to Wazuh would
  reopen
  [ADR-0215](0215-add-defender-on-windows-targets-on-gandalfs-no-egress-bridge.md),
  which keeps `grendel` and `fafnir` unwatched.
- **Watch for.** Those two targets have no way out, so a cloud EDR also
  reopens ADR-0215. A self-hosted server on `vmbr1` does not, but fits only
  with other guests off. The plan is one time-limited campaign on a trial,
  with nothing bought until it has shown its worth.

## Alternatives considered

- **AD CS first.** It teaches the most. Item 1 is free, short, and builds
  auditing that AD CS needs, so going second costs little.
- **The Linux host before AD CS.** It is cheaper and simpler. It is the swap
  to make if CA work looks too large to start on.
- **Everything at once.** The new rules would arrive together with no
  baseline between them, and a failed negative test would have several
  suspects.
- **Nothing new.** The six waiting exercises are real work, and come first in
  any order. They do not cover certificates, trusts, Linux or web.

## Consequences

- **Accepted ADRs change only as items are built.** Items 2, 4 and 5 each add
  a guest, which is a change to ADR-0029. Item 2 also changes ADR-0145. A
  cloud EDR changes ADR-0215. Each build ADR names what it changes, and the
  notes go in then.
- **New servers wait for #2367.** It rebuilds templates 911 and 912, so a
  clone starts with a full 180 days.
- **Rules may be written twice.** ADR-0219 moves the SOC to Wazuh 5.0. Any
  rule written before the cutover has to be ported.

Not confirmed, and to be checked before the item that depends on it:

- which of ESC1 to ESC8 work on this domain as patched;
- how much memory a self-hosted Elastic server needs, since no official
  minimum was found;
- current EDR prices and trial terms;
- crAPI's real memory use with all its containers running.
