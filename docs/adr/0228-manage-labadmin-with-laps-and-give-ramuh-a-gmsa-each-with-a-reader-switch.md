# ADR-0228: Manage labadmin with LAPS and give ramuh a gMSA, each with a reader switch

**Status:** Accepted · 2026-12 · adds to
[ADR-0083](0083-give-the-lab-domain-its-deliberate-weaknesses-as-switchable-tags.md)
(two more switches) and amends
[ADR-0226](0226-order-the-red-team-additions-to-the-lab.md) (what the LAPS
switch has to be)

## Context

[ADR-0226](0226-order-the-red-team-additions-to-the-lab.md) puts gMSA and LAPS
first of the red-team additions
([#2412](https://github.com/Gerrrt/HomeLab/issues/2412)). Both replace a
password somebody chose with one Windows manages, so the attack moves from
cracking a password to finding who may read it. The lab has neither, and its DCs
record no read of anything but replication.

Two facts about LAPS shape the design:

- **An encrypted password needs two things to be read.** The reader must hold
  the read right on the computer, and must be the
  [encryption principal](https://learn.microsoft.com/windows-server/identity/laps/laps-management-policy-settings#adpasswordencryptionprincipal)
  the endpoint encrypted to. ADR-0226 calls the switch "one over-broad read
  right". On its own that right returns a blob its holder cannot open.
- **The principal is one user or group**, and changing it takes effect only when
  the endpoint next encrypts a password. `carbuncle` and `siren` are off most of
  the time.

## Decision

**A plain run configures both correctly. One switch on each lets one more
account read the password.**

| | Correct, on a plain run | The switch, off by default |
| --- | --- | --- |
| LAPS | Manages `labadmin` on `carbuncle` and `siren`, encrypted. `LAPS Readers` holds the read right and is the encryption principal. Its only member is Domain Admins | `laps`: `svc-helpdesk` joins `LAPS Readers` |
| gMSA | `gmsa-task` runs an hourly task on `ramuh` and administers that server. Only `ramuh` may fetch its password | `gmsa`: `svc-deploy` may fetch it too |

- **Both switches follow ADR-0083.** `weakness_laps_state` and
  `weakness_gmsa_state` are `absent` by default, the two accounts share
  `LAB_WEAK_PASSWORD`, and `verify.yml` and the BloodHound path check
  ([ADR-0191](0191-diff-bloodhound-snapshots-against-the-weakness-tags.md))
  each prove both states. The correct halves have tags of their own,
  `laps_base` and `gmsa_base`.
- **LAPS manages `labadmin` only.** The pipeline sets the built-in
  Administrator's password, and LAPS would undo it.
- **The shared `labadmin` password ends.** `roles/endpoint_admin` left it to
  #449 to keep or drop. This is not hardening by reflex: LAPS is the thing the
  exercise attacks, and it cannot manage an account whose password is shared.
- **The LAPS policy is written on the endpoints**, in the registry root Microsoft
  keeps for local configuration, not by a GPO.
- **The DCs audit reads of both passwords.** `ds_audit` gains four read entries
  beside its four write entries. Wazuh rule 100129 alerts on a LAPS password read by anyone
  but `Administrator`, and 100130 on the gMSA's read by anything but `RAMUH$`.

## Alternatives considered

- **Point the encryption principal at the weak account.** It would work, but
  only after each endpoint is on and rotates, and switching it off needs the
  same again. Group membership changes at once.
- **Turn encryption off with the switch.** Then a read right alone is enough. It
  is a different and older weakness, and it also needs a rotation on each
  endpoint to take effect or to undo.
- **A GPO for the policy.** `roles/gpos` writes text files into SYSVOL; a LAPS
  GPO is a binary registry file. It would be new machinery for two machines.
- **Give the gMSA a real service.** Nothing in the lab needs one. A task is
  enough to have the account used, and its password fetched, every hour.

## Consequences

- **The schema change is permanent.** Only a forest rebuild removes the LAPS
  attributes.
- **`labadmin`'s password is no longer in `phoenix.env`.** It is read from the
  directory, and LAPS resets it 24 hours after it is used.
  `LAB_ENDPOINT_ADMIN_PASSWORD` is only the account's first password.
- **Switching off does not recall a password already read.** The LAPS one is
  reset by hand after an exercise. The gMSA's has no such command: it rotates
  after 30 days, or the account is deleted and made again. The runbook has both.
- **PingCastle no longer finds LAPS missing.** That acceptance leaves
  `ansible/pingcastle.json`, so the report fails if LAPS goes away.
- **The two rules join the ones to port to Wazuh 5.0**
  ([ADR-0219](0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md)).

Not yet proved, and to be settled by the first run on the lab:

- that `Update-LapsADSchema` works over the SSH key logon Ansible uses, which
  carries no network credentials;
- that a real read raises 4662 with the property set 100129 matches. The replay
  cases are built from Microsoft's documentation, which does not publish the
  LAPS attributes' own GUIDs;
- that an endpoint never reads its own stored password in normal use. If it
  does, 100129 will say so within the hour.
