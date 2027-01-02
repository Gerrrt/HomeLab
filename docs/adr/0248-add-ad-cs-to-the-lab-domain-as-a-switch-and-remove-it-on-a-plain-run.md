# ADR-0248: Add AD CS to the lab domain as a switch, and remove it on a plain run

**Status:** Accepted · 2027-01 · amends
[ADR-0145](0145-run-no-ad-cs-in-the-lab-domain-so-no-ldaps-or-pkinit.md) (a CA
may exist while its switch is on),
[ADR-0029](0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md) (a
seventh guest) and
[ADR-0226](0226-order-the-red-team-additions-to-the-lab.md) (how item 2 is
built), and adds to
[ADR-0083](0083-give-the-lab-domain-its-deliberate-weaknesses-as-switchable-tags.md)
(the CA's switch, and one for each ESC path that works)

## Context

[ADR-0226](0226-order-the-red-team-additions-to-the-lab.md) puts AD CS, with
ESC1 to ESC8, second of the red-team additions
([#2413](https://github.com/Gerrrt/HomeLab/issues/2413)).
[ADR-0145](0145-run-no-ad-cs-in-the-lab-domain-so-no-ldaps-or-pkinit.md) allows
no CA until a decision like this one exists, and asks for three things: a member
server for the CA, switchable templates, and a plain run that removes them.

ADR-0226 left one question open. A plain run can remove the CA and everything it
left behind, or keep a hardened CA and prove a narrower claim. Four facts bear
on it:

- **Uninstalling a CA does not remove it from the domain.** Microsoft's
  [decommissioning guide](https://learn.microsoft.com/troubleshoot/windows-server/certificates-and-public-key-infrastructure-pki/decommission-enterprise-certification-authority-and-remove-objects)
  says only the enrollment service object goes. The CA's other directory
  objects, its certificate in `NTAuthCertificates`, the templates, the DCs'
  certificates, and the CA's own key and database all stay.
- **A certificate logs on only if its issuer is in NTAuth.** The KDC
  [checks that store](https://learn.microsoft.com/windows/security/identity-protection/smart-cards/smart-card-certificate-requirements-and-enumeration),
  and each machine keeps
  [a copy in its registry](https://learn.microsoft.com/troubleshoot/windows-server/certificates-and-public-key-infrastructure-pki/import-third-party-ca-to-enterprise-ntauth-store),
  which a Group Policy refresh updates.
- **Whoever administers the CA's host can take its key**, and with it forge a
  certificate for any account. The host is Tier 0 while the CA is installed.
- **DCs enforce strong certificate mapping.** Microsoft
  [turned it on in February 2025](https://learn.microsoft.com/intune/whats-new/in-development#notices),
  with a way back only until September 2025. A certificate has to carry the SID
  of the account it logs on as.

## Decision

**The CA is itself a switch, off by default. A plain run removes it and every
trace of it listed below.**

`weakness_adcs_state` is `absent` unless asked for, under the tag `adcs`. Every
ESC switch refuses to turn on while the CA is absent. `verify.yml` keeps
ADR-0145's check, *no enrollment service and no NTAuth CA*, and holds it to the
toggle as it does every other weakness.

### What `absent` removes

| Where | What goes |
| --- | --- |
| The CA's host | The role services, then the private key, the CA certificate and the database, which an uninstall leaves. Then a reboot |
| The directory, from the PDC emulator | The enrollment service if it is still there, the AIA, CDP and Certification Authorities entries, the CA's certificate in `NTAuthCertificates`, and every certificate template |
| Both DCs | Certificates this CA issued, the one LDAPS is still serving, and the registry copy of NTAuth |
| Every other domain machine | The CA's root certificate, and the registry copy of NTAuth |

- **Removing every template is safe only because this is the forest's one CA.**
  Microsoft's guide gives the same condition. The next install creates the
  shipped templates again.
- **The directory half does not need the CA's host.** It has to work with that
  guest off, broken or destroyed, or a failed exercise could leave a trusted CA
  behind.
- **Deleting a DC's certificate may not stop LDAPS.** AD DS can go on serving
  the one it has loaded. So each DC is told to load its certificates again,
  through the
  [`renewServerCertificate`](https://learn.microsoft.com/troubleshoot/windows-server/active-directory/enable-ldap-over-ssl-3rd-certification-authority#improvements)
  operation. If that does not drop a certificate that has no replacement, the
  DCs restart, one at a time.
- **`verify.yml` checks each row**, not only the two objects it reads today. For
  LDAPS it opens a new TLS connection to `636` on each DC, which has to fail. An
  empty certificate store does not prove that.

An exercise therefore ends when its CA does. Each install makes a new key, so a
certificate issued under an earlier one, or that CA's stolen key, no longer logs
on once the DCs' copies of NTAuth are clear.

### The seventh guest

| Name | Role | OS | vCPU | RAM | Disk | Address | Duty |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `cerberus` | Enterprise root CA, and web enrollment for ESC8. Tier 0 while the CA is installed | Windows Server 2025 Standard, evaluation | 2 | 4 GiB | 60 GiB | `10.0.30.56`, DHCP + reservation | on demand |

It is VMID 156 on `Saruman`, cloned from template 912 after
[#2367](https://github.com/Gerrrt/HomeLab/issues/2367) rebuilds it, and tagged
`on-demand`
([ADR-0079](0079-tag-on-demand-guests-and-leave-them-out-of-the-stopped-guest-alert.md)).

- **It is not one of `members`.** It gets an inventory group and a `lab_role` of
  its own, `ca`. [#2612](https://github.com/Gerrrt/HomeLab/pull/2612), open as
  this is written, makes `Tier 1 Admins` administer every host in `members`. On
  the CA that would be a standing path from Tier 1 to Domain Admin. The separate
  role also keeps the alerts scoped to `dc|member` quiet while it is off. The
  two licence-clock rules have to add `ca`.
- **Its local Administrator has a password of its own.** `base` sets one password
  on every guest that is not a DC, so the hash taken from any member would open
  the CA's host, and its key, whatever group it is in. #2612 separates the
  members' password from the DCs', and `cerberus` takes neither. The playbook
  refuses to run if the CA's password is empty or matches any other lab
  password.
- **It gets an OU of its own under `Servers`**, so it inherits *Deny Tier 0
  Logon on Members* and can carry its own audit policy.
- **Installing the CA needs Enterprise Admin rights, used on the network only.**
  Ansible reaches the guest as its local Administrator, with no network
  credentials. The role supplies the domain credential for network use alone,
  through `become` with `netcredentials_only`, so no Enterprise Admin logs on to
  `cerberus` and the denial stays whole.

### Each path is proved before it gets a switch

The CA lands first, with no ESC switch. Each path is then tried by hand on the
live domain, from a snapshot of all seven guests, and all seven are rolled back
together. A path that works gets a switch. One that does not is recorded as
blocked, with the control that blocked it, and gets none.

| Path | What the switch would change | Expected |
| --- | --- | --- |
| ESC1, ESC2, ESC3 | Adds templates of the lab's own. The shipped ones are never edited | Works. ESC1's request must also carry the target's SID |
| ESC4, ESC5, ESC7 | Gives one weak account rights over a template, a PKI object or the CA | Works |
| ESC6 | Sets `EDITF_ATTRIBUTESUBJECTALTNAME2` on the CA | Blocked by strong mapping |
| ESC8 | Adds web enrollment with Extended Protection off | Blocked as shipped, works with the switch on |

The *Expected* column is ADR-0226's reading of published research, not a result.

**Strong mapping is never weakened to make a path work.** That is a different
weakness, on the DCs, and would be a decision of its own.

### What the SOC records

- ***Certification Services*, success and failure**, in an audit GPO on the CA's
  OU. `titan` and `ramuh` never raise these events, so their policy does not
  change.
- **The CA's own audit filter, at 127.** Microsoft's
  [auditing guide](https://learn.microsoft.com/windows-server/identity/ad-cs/secure-delegate-audit-certification-authority#configure-ca-auditing)
  says the policy and the filter are both needed, and that the service must
  restart.
- **Writes to templates and PKI objects.** `ds_audit` gains entries in the
  Configuration partition. It covers only the domain partition today.
- **Rules for a certificate requested and issued** (4886, 4887), **a template
  changed** (5136) **and a logon by certificate** (4768). They are written from
  events captured during the proof runs, not from documentation, which does not
  settle whether 4886 and 4887 show the name that was asked for.

### BloodHound

Two baselines are taken
([ADR-0191](0191-diff-bloodhound-snapshots-against-the-weakness-tags.md)). One
has the CA absent after a teardown, and has to match today's. The other has the
CA present and every ESC switch off, and shows what a CA alone adds. The new
questions and tags go in `stacks/bloodhound/paths.json`.

### The order of the work

1. #2367 rebuilds the templates.
2. The guest, the CA's role with its teardown, and `verify.yml`'s checks.
3. The auditing.
4. The proof of each path, on the lab.
5. The rules, and a switch for each path that worked.
6. A recorded exercise for each switch, and the BloodHound baselines.

## Alternatives considered

- **Keep a hardened CA and switch only the ESC paths.** This is closer to a real
  estate, and everyday enrollment would give the SOC a baseline. But PKINIT and
  shadow credentials would work on every plain run, `verify.yml` could claim
  less, and a forged certificate would outlive its exercise unless someone
  revoked it. It would supersede ADR-0145, not amend it.
- **Put the CA on a DC or on `ramuh`.** Neither needs a new guest. On a DC,
  every install and removal would reboot Tier 0. On `ramuh`, a Tier 1 server
  with weaknesses of its own (`localadmin`, `mssql`, `iis`) would hold a Tier 0
  key.
- **Roll back snapshots in place of a teardown.** It is simpler, and the proof
  runs do it. But it takes all seven guests back together, loses what they
  logged, and proves nothing about the directory on a domain nobody
  snapshotted.
- **Switch all eight paths at once.** ADR-0226 expects one to be blocked. A
  switch that does nothing would still pass a check that only reads settings.

## Consequences

- **Nothing changes on merge.** The domain runs no CA, and ADR-0145's check and
  its list of expected events still hold whenever the switch is off.
- **While the switch is on, ADR-0145's consequences do not hold.** DCs can get
  certificates, so LDAPS answers on `636`, and PKINIT and shadow credentials
  work. So does relay to enrollment, once ESC8 is on. A path to Domain Admin
  found in that state is not a failure of the negative test, which is a plain
  run.
- **Each session costs an install and a removal**, with a reboot, and needs
  `cerberus` on. A plain run of the whole playbook needs it on as well, as it
  does the two endpoints.
- **The logon rule will be simpler than a real one.** With no everyday
  enrollment, any logon by certificate is suspicious here. An estate that runs a
  CA could not use that rule unchanged.
- **A third kind of server carries the evaluation clock**, and 4 GiB more is
  allotted on `Saruman` while `cerberus` runs.

Not yet proved, and to be settled by the work above:

- every row of the ESC table;
- that the install works with a network-only credential;
- that the DCs enroll on their own once a CA exists;
- that `renewServerCertificate` is enough to stop LDAPS, without a restart;
- that a CA installs cleanly after a teardown that removed every template;
- that 4 GiB is enough for the CA with web enrollment.
