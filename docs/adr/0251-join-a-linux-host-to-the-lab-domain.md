# ADR-0251: Join a Linux host, `ixion`, to the lab domain

**Status:** Accepted · 2027-01 · amends the guest count in
[ADR-0029](0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md),
decision 1 of
[ADR-0077](0077-configure-the-lab-domain-with-ansible-from-phoenix.md) (the
inventory) and the order in
[ADR-0226](0226-order-the-red-team-additions-to-the-lab.md) · extends
[ADR-0083](0083-give-the-lab-domain-its-deliberate-weaknesses-as-switchable-tags.md)
and
[ADR-0092](0092-enrol-garuda-in-odins-soc-with-debian-packages-staged-on-odin.md)

## Context

Every guest in the lab domain runs Windows, so the lab teaches nothing about
Linux in Active Directory: keytabs, ticket caches, SSSD, and sudo granted from
a directory group. ADR-0226 lists a joined Linux host as its fourth addition,
after AD CS ([#2413](https://github.com/Gerrrt/HomeLab/issues/2413)), and
names taking the two the other way round as "the swap to make if CA work looks
too large to start on".
[#2415](https://github.com/Gerrrt/HomeLab/issues/2415) asks for the host, two
switches, and its enrolment in the SOC.

The pipeline, the SOC's decoder and its replay harness were all Windows-only.

## Decision

**Build `ixion` now, before AD CS: an always-on Ubuntu guest, joined by the
same pipeline, with two weaknesses that are off by default and a rule for the
use of each.**

1. **The guest.** VMID 157 at `10.0.30.57`, from template 901, 2 cores, 4 GiB,
   always on, in the `lab-domain` pool. Its address is static and its
   resolvers are the two DCs. It is one guest more than
   ADR-0029 sized, beside the CA host that
   [ADR-0248](0248-add-ad-cs-to-the-lab-domain-as-a-switch-and-remove-it-on-a-plain-run.md)
   adds.
2. **A group of its own in the inventory.** `linux_members` sits beside
   `lab_domain`, not inside it, because every play on `lab_domain` uses Windows
   modules. The playbook, the tags, `verify.yml` and the pinned host keys are
   shared.
3. **The join needs no CA.** `adcli` joins as `Administrator`, the one account
   rule 100125 expects, with the password on standard input. Its keys are AES
   only (ADR-0218). SSSD lets one group, `Engineering`, sign in, unprivileged,
   with a password over SSH. That is the exercises' foothold, and it is present
   in a plain run.
4. **Ticket caches are files in `/tmp`.** Ubuntu's default, pinned here because
   auditd can watch a file and the exercise is to steal one.
5. **Two switches**, in ADR-0083's model:

   | Tag | On | Off |
   | --- | --- | --- |
   | `keytab` | `svc-linux`, a Tier 1 account with the weak password, and its keytab at `/etc/lab/svc-linux.keytab`, mode 0644 | Deletes the file, then the account |
   | `sudo_group` | `Engineering` may run anything as root | Removes the rule |

   The keytab is a service account's and not the host's own. A host keytab
   made readable would put `ixion`'s machine identity in every exercise, and
   switching it off would not take it back. Deleting `svc-linux` does.
6. **auditd records, Wazuh decides.** Three audit rules, each with a key, and
   one Wazuh rule for each key:

   | Rule | Fires on |
   | --- | --- |
   | 100135 | A keytab opened in a domain account's session, refused or not |
   | 100136 | A ticket cache opened by someone other than its owner |
   | 100137 | A program started as root in a domain account's session |

   Each asks for a real sign-in by a domain account, read from the login uid,
   which `sudo` does not change. SSSD and `sshd` have none, so they are quiet.
   Rule 100133 now names `svc-linux` too, so using the stolen keytab against a
   Windows host is seen as well. The NTLM relay rule, 100134, does not list
   `ixion` among the machines NTLM may come from: nothing on it uses NTLM, and
   it is where the exercises start.
7. **Its own agent group.** `linux-members` carries the setting that reads
   auditd's log. Ansible installs both agents, where `garuda`'s are installed
   by hand (ADR-0092), because `ixion` is rebuilt with the domain.

## What was measured, and what was not

On 2027-01-01, with no access to the lab, the work was tried on throwaway
containers: a Samba domain controller, an Ubuntu member configured by these
roles, and the pinned Wazuh 5.0 manager and indexer.

- **The standard Wazuh decoder is enough.** The agent joins an event's records
  into one message, and the decoder keeps the key, the login uid, the program,
  the path and the outcome. No decoder was added.
- **A fresh 5.0 Linux agent enrols** with the token and the password, into the
  second group, and receives that group's file. Docker makes the group's
  directory as root, and the manager then cannot write to it, so the compose
  file hands it over with a `post_start` hook.
- **Both attacks work and are recorded**, and a plain sign-in raises nothing.
  `ls -l` on a keytab is recorded too, without a path, so no rule fires on it.
- **The message of the day runs programs as root inside the new session**, which
  rule 100137 would report at every sign-in. It is turned off.

Samba is not Server 2025, and a container is not the guest. Not proved until
`ixion` is built: the join to the real domain, the clock, the exporter's scrape,
and Velociraptor's package, which only `odin` can build. The two exercises
will say whether the rules fire on the lab.

## Alternatives considered

- **Wait for AD CS,** as ADR-0226 ordered. It would give `ixion` more to reach.
  It is also the largest item and not started, and nothing here depends on it.
- **The host's own keytab as the switch.** See decision 5.
- **`realmd`.** It wraps the same join and edits the SSSD and PAM files itself,
  which a role cannot then own.
- **Winbind.** It works, and it is not what an estate that joins Ubuntu to AD
  usually runs.
- **A custom decoder.** Planned for, and not needed.
- **Reading every execution in a domain session, not only root's.** Most of it
  would be the exercise's own typing.

## Consequences

- **The domain is one guest larger,** and `Saruman` has 4 GiB less to spare.
- **A forest rebuild makes `ixion` again too.** Its machine account goes with
  the forest.
- **A ticket outlives its switch.** Turning `keytab` off does not recall a
  ticket already issued, which lasts up to ten hours. After a `sudo_group`
  exercise `ixion`'s own keytab has been readable, and it has to be re-keyed.
  The runbook says how.
- **Root on `ixion` is not silent, but it is not contained either.** Root can
  stop auditd. Rule 100137 reports the program that does it.
- **Rule 100137 fires once per program.** A root shell raises many findings.
  That is accepted, because with the switches off it raises none.
- **Prometheus does not scrape `ixion` yet.** A target that does not answer
  raises `InstanceDown`, so the scrape is added once the guest is up.
