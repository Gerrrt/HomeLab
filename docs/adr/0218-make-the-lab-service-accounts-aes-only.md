# ADR-0218: Make the lab's service accounts AES-only

**Status:** Accepted · 2026-12 · completes
[ADR-0194](0194-audit-failed-kerberos-service-ticket-requests-on-the-dcs.md)

## Context

[ADR-0194](0194-audit-failed-kerberos-service-ticket-requests-on-the-dcs.md)
turned on Failure auditing for Kerberos Service Ticket Operations so that an
RC4-downgrade Kerberoast against an **AES-only** account is caught as a refused
4769 and fires Wazuh rule 100120. Its reasoning rests on a premise stated as
fact: "the lab's accounts are AES-only — Server 2025's default and never
weakened." [`build-the-lab-domain.md`](../runbooks/build-the-lab-domain.md)
§5a says the same.

The Kerberoasting exercise of 2026-12-15
([`docs/exercises/2026-12-15-kerberoast.md`](../exercises/2026-12-15-kerberoast.md))
found the premise was never enforced. A roast that negotiated an AES ticket-
granting ticket — the `-no-rc4` path, needed because the tools' default RC4 TGT
was itself refused — came back with **RC4 service tickets** (`etype 23`) for
both `svc-sql` and `svc-veeam`, crackable with hashcat `-m 13100`, not the AES
(`-m 19700`) the lab was assumed to issue. The 4769 that fired 100120 confirmed
it from its own payload: `serviceAvailableKeys` listed RC4 beside the AES
suites, and `msDS-SupportedEncryptionTypes` read `0x0 (N/A)` on the account, the
service, and the DC.

Nothing in the build sets an encryption-type policy. No role writes
`msDS-SupportedEncryptionTypes`, no `DefaultDomainSupportedEncTypes` registry
value, and no Kerberos-encryption GPO; `roles/gpos` sets only audit policy. With
the attribute unset and no domain default narrowing it, the KDC offers RC4 for
service tickets. Server 2025 defaults clients and the krbtgt account to AES, but
that is not the same as refusing RC4 for a service principal — which is what
ADR-0194's detection story, and the runbook, had claimed.

ADR-0194's own *decision* is sound and unaffected: a refused RC4 4769 is still
the event rule 100120 needs, and auditing Failure still supplies it. What was
wrong was the premise that the refusal would happen at all. The honest choices
are to make the premise true, or to rewrite ADR-0194 and the runbook to admit
the lab is not AES-only. The estate's posture, and the point of the exercise, is
the former.

## Decision

**Every lab service account is AES-only.** The honey account
([ADR-0188](0188-plant-a-honey-account-in-the-lab-domain.md)) and each dedicated
weakness account ([ADR-0083](0083-give-the-lab-domain-its-deliberate-weaknesses-as-switchable-tags.md))
is created with `msDS-SupportedEncryptionTypes` = AES128 | AES256 (`0x18`, 24),
RC4 (`0x4`) deliberately unset.

- One group var, `lab_service_account_enctypes: 24`, is the single source of the
  value, read by `roles/honey_credentials`, `roles/weakness_kerberoast`,
  `roles/weakness_asreproast`, `roles/weakness_cd`, `roles/weakness_rbcd` and
  `roles/weakness_dcsync` through each account's `attributes.set`.
- `verify.yml` asserts, on the primary DC, that every service account that is
  present carries exactly that value — the honey on a plain run, each weakness
  account when its toggle is on.
- **Per-account, not a domain-wide policy.** The weakness model already keeps
  each primitive on a dedicated account that the toggle creates and deletes
  (ADR-0083), so the enforcement rides the same objects and leaves the
  population, the machine accounts and the krbtgt untouched. A domain-wide
  "allowed encryption types" GPO would narrow the whole directory to suit the
  service accounts — a larger blast radius than the exercise asks for, and one
  that changes how every client in the lab negotiates.
- **It completes ADR-0194, it does not revise it.** ADR-0194 chose the audit
  that records the refusal; this makes the refusal real. The runbook's §5a
  claim and ADR-0194's premise are now true rather than aspirational.

## Consequences

- A default-RC4 Kerberoast (`GetUserSPNs -request`, `nxc --kerberoasting`) is
  refused with `KDC_ERR_ETYPE_NOSUPP`, a failed 4769 that fires rule 100120 —
  the behaviour ADR-0194 documents and the lab did not have.
- A roast that negotiates AES (`GetUserSPNs -request -no-rc4`) returns an AES256
  service ticket (`$krb5tgs$18$`, hashcat `-m 19700`); the `svc-sql` crack
  teaches an AES workflow, and the `svc-veeam` honey stays uncrackable on its
  48-character password whichever etype is issued.
- `verify.yml` gains one assertion per present service account; a future role
  that creates a service account without the attribute reddens it.
- No rule or detection change. 100120 matches the 4769 by service name
  regardless of etype or outcome, and its CI replay cases already cover both.

## Alternatives considered

- **Accept RC4 and correct the docs.** Rewrite ADR-0194's premise and §5a to say
  the lab issues RC4. It is less work, but it abandons the AES-only posture the
  estate claims everywhere else and leaves ADR-0194's detection resting on a
  refusal that never happens — the detection would only ever fire on the TGT
  refusal, not the service-ticket one it was written for.
- **A domain-wide Kerberos encryption-types GPO.** Narrow
  "Network security: Configure encryption types allowed for Kerberos" to the AES
  suites for the whole domain. It models a real hardening and would be worth its
  own exercise, but it changes negotiation for every account and computer at
  once; the per-account attribute gets the exercise what it needs against the
  objects the weakness model already owns.
- **Only `svc-sql` and `svc-veeam`.** Enough for the Kerberoast exercise alone,
  but it would leave the other SPN-bearing accounts (`svc-web`, `svc-rbcd`) and
  the AS-REP target (`svc-backup`) issuing RC4, so "the lab's accounts are
  AES-only" would still be false for most of them. One shared value across all
  six costs nothing more and keeps the claim honest.
