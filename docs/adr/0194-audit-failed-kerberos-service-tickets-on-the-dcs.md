# ADR-0194: Audit failed Kerberos service-ticket requests on the DCs

**Status:** Accepted · 2026-12

## Context

[ADR-0188](0188-plant-a-honey-account-in-the-lab-domain.md) planted the honey
account `svc-veeam` and gave it Wazuh rule 100120, which fires on a 4769 (a
Kerberos service ticket) naming the account, "success or failure". Its replay
test proves the rule against both: one case is a granted ticket (status `0x0`),
another a refused one (status `0xe`, `KDC_ERR_ETYPE_NOSUPP`).

The live DCs could never produce that second event. ADR-0188 added Failure
auditing to Kerberos Authentication Service and Credential Validation, but left
**Kerberos Service Ticket Operations** at Success only, as it had been
since #1077. A 4769 is written only when the KDC grants the ticket.

The gap showed on the lab on 2026-12-06. A Kerberoast from `ragnarok`
(`impacket-GetUserSPNs -request`) listed `svc-veeam` and its SPN, then asked
the KDC for the ticket. The lab's accounts are AES-only — Server 2025's default
and never weakened — and impacket's kerberoast path requests RC4 to get a
crackable hash. The KDC refused with `KDC_ERR_ETYPE_NOSUPP`. That refusal is a
*failed* 4769, which Success-only auditing does not record, so rule 100120 saw
nothing. The sign-in test fired rule 100121 at the same time, which confirmed
the DC → agent → manager → alert path was healthy; only the event was missing.

A ticket requested in a way the KDC grants (`impacket-getST`, which negotiates
AES) logged a Success 4769 and fired 100120, which proved the rule end-to-end
but not the realistic attack: the common Kerberoast tools downgrade to RC4, and
against an AES-only account that is exactly the refused request that was going
unaudited.

## Decision

**The DCs audit Kerberos Service Ticket Operations for Success and Failure, not
Success only.** One line in `roles/gpos`'s *Lab - Audit Domain Controllers*
policy changes from `Success,,1` to `Success and Failure,,3`, and `verify.yml`
asserts the subcategory audits Failure on each DC, beside the two ADR-0188
already checks.

- **No rule change.** Rule 100120 already matches a 4769 by service name
  regardless of outcome, and its replay case for the `0xe` refusal already
  passes in CI. The only thing missing was the event; this supplies it.
- **It completes ADR-0188's "success or failure", it does not revise it.** That
  decision chose which Kerberos subcategories audit Failure and omitted this
  one; the omission is the bug, found by running the attack it was meant to
  catch.

## Consequences

- An RC4-downgrade Kerberoast against an AES-only account — the usual tool
  behaviour in this lab — now raises rule 100120 from the refused 4769, where
  before it raised nothing.
- More 4769 Failure events on the DCs. A service ticket is refused for reasons
  other than a roast (an expired or unknown SPN, an etype mismatch from a
  misconfigured client), so this subcategory is noisier than the two ADR-0188
  turned on. In a lab of six guests and one authentication generator that is a
  handful a day; rule 100120 is scoped to `svc-veeam` alone, so the alert
  itself does not get noisier.
- `build-the-lab-domain.md` §5a's proof command (`GetUserSPNs -request`) now
  works against the AES-only honey account: its refused request is the 4769
  that fires 100120.

## Alternatives considered

- **Leave the audit alone and change the proof to `getST`.** It fires 100120
  with a granted AES ticket, but it does not exercise the attack the lab sees —
  a tool that downgrades to RC4 — which would keep slipping past unrecorded.
- **Enable RC4 on the honey account**, so `GetUserSPNs -request` gets a Success
  4769. It weakens the account's crypto to suit a tool's default, against the
  estate's AES-only posture, and for no gain the audit change does not already
  give.
- **Audit this subcategory for Failure on the members too.** The honey account
  lives in the domain and its tickets are issued by the DCs; the member servers
  issue none, so Failure there would add events and catch nothing new.
