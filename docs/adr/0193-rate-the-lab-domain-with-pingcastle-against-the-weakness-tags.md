# ADR-0193: Rate the lab domain with PingCastle, and hold each report to the weakness tags

**Status:** Accepted · 2026-12

## Context

The lab domain carries its weaknesses as tags, each off until asked for
([ADR-0083](0083-give-the-lab-domain-its-deliberate-weaknesses-as-switchable-tags.md)).
`verify.yml` proves each primitive absent one at a time, and the BloodHound
path diff
([#2133](https://github.com/Gerrrt/HomeLab/pull/2133), in review) asks the authorization graph. Neither rates the domain's configuration as a
whole: password and Kerberos policy, delegation, LDAP signing, the spooler on
the DCs, stale objects, and the few hundred other settings an AD audit looks
at. What the domain looks like with every tag off has never been written
down, so nothing would notice a role that leaves a weakness behind, or a
default that a Windows build changed.

PingCastle is the usual tool for that. Its health check needs only a domain
account, reads the directory and SYSVOL, and writes a scored XML report
against a published rule list. The open-source edition may be used internally
without a licence (Non-Profit OSL 3.0).

## Decision

**`ansible/pingcastle.yml` runs one PingCastle health check on the PDC, from
a release pinned by sha256 in `ansible/pingcastle.json`, fetches the XML
report to `phoenix`, and removes everything it copied.
`scripts/pingcastle_report.py assert` holds a report to that file: each tag
that is on must raise the rules it lists, and every rule raised must be
explained by a tag that is on or accepted with a reason.**

- **Phoenix downloads, the DC does not.** `get_url` refuses a file whose
  digest differs, and the DC checks the digest again before unpacking.
- **Every finding is deliberate or written down.** `accepted` in
  `pingcastle.json` starts empty. The first run with the tags off lists every
  rule. Each is either fixed in the role that owns it or accepted with its
  reason, in a pull request. An acceptance whose rule stops appearing fails
  too, so the list cannot outlive what it excuses.
- **Mapped only where the rule list is plain.** Six tags have a rule whose
  published title names what the tag does: `asreproast`, `ucd`, `spooler`,
  `maq`, `unsigned_ldap` and the honey account. The other four are listed as
  `not_rated` with the reason. `diff` between a run with a tag off and one
  with it on shows what the tag really raises, and that is how a mapping gets
  added.
- **Rule IDs and scores only.** The report's rationale text names accounts.
  It stays in the XML on `phoenix` and in no output this script writes.
- **The tags' states are given, not read.** The person who ran the playbook
  says which tags were on. Honey is on unless named as absent.

## Alternatives considered

- **Purple Knight.** It rates much the same, but it is not open source and
  is downloaded through a registration form, which a pinned URL and digest
  cannot follow.
- **A scheduled run.** The domain changes only when a playbook runs, so a
  run after each tag change, by hand, answers the same question without a
  standing job on a DC.
- **Run it on an endpoint as a domain user.** That would be closer to how an
  attacker sees the domain. But the members are reached as their local
  Administrator, which cannot read the directory, so it would need a domain
  password on the command line. On the PDC, as `AD\Administrator`, it needs
  none.

## Consequences

- The first run will fail by design, listing every rule raised on the clean
  domain. The pull request that accepts or fixes them is the first record of
  what the lab domain looks like to an auditor.
- The probes PingCastle makes for LDAP signing and the spooler can raise
  Wazuh alerts on the DCs during the run. That is expected and is not a
  finding.
- A new PingCastle release is a deliberate edit to `pingcastle.json`'s
  version, URL and digest, like the Sysmon and exporter pins.
- `ansible/` changes, so the pull request needs `human-read`.
- Refs [#2136](https://github.com/Gerrrt/HomeLab/issues/2136).
