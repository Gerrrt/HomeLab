# Security policy

This repository documents and configures a private home network. It is not a
product and has no users other than its owner, so "supported versions" does not
really apply — `main` is the only branch that means anything, and it is what the
lab runs.

What *is* useful here is a clear answer to two questions: what to do if you spot
a problem, and what is already known.

## Reporting something

If you find a misconfiguration, a leaked credential, or a weakness in what is
published here, please report it privately rather than opening a public issue:

- **GitHub Security Advisories** — [open a draft advisory](https://github.com/Gerrrt/HomeLab/security/advisories/new)
  (preferred; it stays private until fixed)
- Failing that, a GitHub issue *without* details, asking for a contact.

Please do not open a public issue containing a working credential, a capture, or
anything that would let someone else reach the network before it can be fixed.

This is a personal project, so there is no SLA. Realistically: acknowledgement
within a few days, and credential exposure treated as urgent.

### What happens after a report

The maintainer ([`GOVERNANCE.md`](GOVERNANCE.md)) handles every report, in
this order:

1. **Acknowledge** on the advisory, within a few days.
2. **Triage.** Reproduce it against `main` from the repository, never by
   probing the house. Decide whether it is real, how far it reaches, and
   whether a credential is exposed. If it is not a vulnerability, say why on
   the advisory and close it.
3. **Contain first when a credential is out.** Rotate the credential on the
   device or service before anything else, because a value that was public
   stays public. If it is in git history, follow
   [`purge-git-history.md`](docs/runbooks/records/purge-git-history.md) after the
   rotation, not instead of it.
4. **Fix in private.** Work on the advisory's temporary private fork, never
   on a branch of this public repository, whose commits would show the
   weakness before it is fixed. The fix goes through the same required
   checks as any change.
5. **Publish.** Publish the advisory once the fix is live on the hosts it
   affects, and request a CVE through it if one applies.
6. **Credit** the reporter in the advisory and in the exposure's row (step 7),
   unless they asked not to be named.
7. **Record it.** Add or update a row in
   [*Known exposure*](docs/security.md#known-exposure), and a changelog entry
   in [`docs/changelog.d/`](docs/changelog.d/README.md). If the weakness is
   accepted rather than fixed, the row says so and why.

### Please don't

The lab is a home network, not a bug bounty target. Scanning, probing or
attempting to reach any host described in `docs/network.md` is unwelcome and not
authorised. Everything worth reviewing is in this repository — review the
configuration, not the running system.

## Known exposure

Every known exposure, fixed or accepted, is a row in one table in
[`docs/security.md`](docs/security.md#known-exposure), with its status, its date
and the reason where it is accepted. This file does not restate it.

## What this repository will not contain

Some things are left out on purpose, so their absence is not mistaken for an
oversight: full MAC addresses, owner-linked device names, which camera covers
which door, the WAN address and the WireGuard endpoint, among others. The list,
and the reason for each, is set by
[`docs/security.md`](docs/security.md#what-this-repository-deliberately-does-not-publish);
this file does not restate it. Secrets are SOPS + age encrypted, and the
private key never enters the repository: see
[`secrets/README.md`](secrets/README.md).

## Controls in CI

Every pull request and every push to `main` runs:

- **`gitleaks`** over the working tree *and* full history, with rules for SNMP
  communities, inline Grafana passwords, PEM private keys and age secret keys.
- An assertion that every `secrets/*.sops.yaml` is genuinely encrypted, which
  needs no ability to decrypt.
- An assertion that no rendered or decrypted artefact — `.env`, `.rendered/`,
  `.purge-secrets.txt` — is ever a tracked file.
- Verification that every container image is pinned by **tag *and* digest**, so a
  moved tag cannot silently change what is deployed.
- Verification that every image any script, recipe, workflow step or runbook
  runs is resolved from `compose.yaml`, so a container cannot be started from an
  image the digest check never saw.

See [`docs/security.md`](docs/security.md) for the threat model and segmentation
rationale.
