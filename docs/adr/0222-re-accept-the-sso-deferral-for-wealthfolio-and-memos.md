# ADR-0222: Re-accept the SSO deferral for Wealthfolio and Memos

**Status:** Accepted · 2026-12 · adds to
[ADR-0075](0075-re-accept-the-sso-deferral-once-the-tier-holds-real-data.md)

## Context

[ADR-0075](0075-re-accept-the-sso-deferral-once-the-tier-holds-real-data.md)
re-accepted the deferral of an identity provider and named three things that
reopen it. The third is a factorless service starting to hold something
[ADR-0023](0023-keep-the-household-recovery-path-outside-the-estate.md)
classes as *Durable* or worse, other than Immich and Actual, which it
accepted by name.

Two services have met that condition since, and no record answered it:

- **Memos** has held the household's real notes since 2026-10-22
  ([ADR-0059](0059-add-memos-to-the-sensitive-tier-for-notes-and-keep-documentation-in-docs.md)).
  It offers passwords and SSO, and nothing between.
- **Wealthfolio** has held the household's investments since 2026-12-04.
  [ADR-0177](0177-add-wealthfolio-to-the-sensitive-tier-for-investments.md)
  classes it *Durable* and records that it has no second factor without an
  identity provider, but it does not answer ADR-0075's reopen condition. The
  audit of 2026-12-21 found the gap.

## Decision

**The deferral is re-accepted, and Wealthfolio and Memos join Immich and
Actual as the factorless services it accepts by name.** No identity provider
is stood up now. ADR-0075's reasons hold unchanged: the tier sits on
Winterfell, the only pass to it from another segment is Hicks to Caddy on
`443`, and a provider in front of it adds a login outage the household would
feel.

ADR-0075's other two reopen conditions keep their full force: anything on
`trinity` reachable from outside the house, and a third person with an
account. Its third condition now names four services. Any further
factorless service that comes to hold *Durable* data reopens it again, and
needs its own record.

When it is reopened, Pocket ID stays the first candidate, as ADR-0075's note
says.

## Consequences

- **One password is the whole of the login** to the household's investments
  and notes, as it already was for the budget and the photographs. Anyone
  with the password, or any device already signed in, can read and change
  them.
- `security.md`'s MFA paragraph already lists both as having no factor of
  their own; it now has a record behind that, not only a description.

## Alternatives considered

- **Stand up Pocket ID now, in front of Wealthfolio and Memos.** Both speak
  OIDC, so it would buy a factor. It is declined for the reason ADR-0075
  gives for Immich: the provider becomes a login dependency of the tier, to
  be run, backed up and restored with it, for a household of two on a
  segment the house alone reaches.
- **Leave the condition unanswered.** That is the state the audit found.
  ADR-0022's point, which ADR-0075 keeps, is that a trigger gets a decision
  rather than a wait.
