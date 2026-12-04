# ADR-0022: Expire the SSO deferral when the tier holds real data

**Status:** Accepted · 2026-09

> [!NOTE]
> **Trigger 2 fired in 2026-09, and the deferral was re-accepted rather than
> ended.**
> [ADR-0042](0042-terminate-the-remote-path-on-the-lab-and-route-it.md) opens a
> WireGuard path terminating on the lab, which takes ADR-0008's *no external
> exposure* premise — the thing this trigger makes testable. It is recorded as
> fired there rather than argued around, and re-accepted on the grounds this
> ADR provides for: nothing in the table below becomes reachable, the tier is
> unbuilt, and the two-users premise is unchanged. What did become externally
> reachable is the lab's own Grafana on `alexander`, which the table below
> already condemns as unable to carry a second factor in any edition.
> **Triggers 1 and 3 are untouched and keep their full force.** Nothing here is
> amended.
>
> **The disk-encryption choice below was made on 2026-09-27**, for `trinity`:
> LUKS on both disks, with the root's key sealed to the TPM —
> [ADR-0054](0054-encrypt-trinitys-disks-and-seal-the-root-key-to-the-tpm.md).
>
> **The table below has a seventh row, as of 2026-09-29: Miniflux, with no
> second factor.** It has no TOTP, and its passkeys are a second way to log
> in rather than a second step. Its route to a factor is OIDC, which is the
> identity provider again
> ([ADR-0057](0057-add-miniflux-to-the-sensitive-tier-with-its-fetcher-kept-off-winterfell.md)).
> The table is not edited.
>
> **And an eighth: Memos, with no second factor.** It has passwords and SSO
> and nothing between them
> ([ADR-0059](0059-add-memos-to-the-sensitive-tier-for-notes-and-keep-documentation-in-docs.md)).
>
> **And a ninth: Mealie, with no second factor.** It has OIDC and LDAP and no
> factor of its own
> ([ADR-0060](0060-add-mealie-to-the-sensitive-tier-as-recipes.md)). Its
> accounts count toward trigger 3 like any other account on the tier. The
> table is not edited.
>
> **And a tenth, the same day: linkding, with no second factor.** It offers
> OIDC or a trusted proxy header and nothing of its own, so its route is the
> identity provider too. Adding it fires none of the triggers below
> ([ADR-0061](0061-add-linkding-to-the-sensitive-tier-behind-one-factor.md)).
>
> **And an eleventh: Actual, with no second factor.** It has none short of
> OpenID, so it belongs in the table's "None" rows with Immich, AdGuard Home,
> Miniflux, Memos, Mealie and linkding
> ([ADR-0062](0062-add-actual-to-the-sensitive-tier.md)). The table is not
> edited.
>
> **And Wealthfolio, 2026-12-04, with no second factor.** One household
> password, and OIDC as its only route to more, so its route is the identity
> provider too. A password change does not end its sessions
> ([ADR-0177](0177-add-wealthfolio-to-the-sensitive-tier-for-investments.md)). The table is not edited.
>
> **Glance is left out of the table, as Homepage is.** It has no login, and
> it authenticates no household identity. Adding it fires none of the
> triggers below
> ([ADR-0098](0098-add-glance-as-the-operators-start-page-beside-homepage.md)).
>
> **Homepage is gone and the household's page is Glance's**
> ([ADR-0103](0103-retire-homepage-and-serve-the-household-page-from-glance.md)).
> It is left out of the table for the reason Homepage was: no login.
>
> **Trigger 1 fired on 2026-09-28, and the deferral was re-accepted on
> 2026-10-02.** Immich's first real photographs arrived on 2026-09-28, before
> the decision this ADR asks for. That decision is
> [ADR-0075](0075-re-accept-the-sso-deferral-once-the-tier-holds-real-data.md):
> no identity provider, with Immich named as the residual that matters. The
> floor below is met. TOTP is enrolled on Vaultwarden, Paperless-ngx and Home
> Assistant, and on Stirling-PDF, which joined the tier after this ADR. The factorless services are named in `security.md`, and the disk
> encryption is ADR-0054's. "The tier is unbuilt" in the first note was true
> when it was written. Triggers 2 and 3 keep their full force.

## Context

[ADR-0008](0008-place-services-by-data-trust.md) defers Authelia knowingly and
records why: two users, no external exposure, and *"per-application
authentication with TOTP is proportionate."* What it does not record is when the
deferral stops being the right answer. A deferral with no end condition and a
decision never to do the thing are the same document six months later, and by
then nobody remembers which one was meant.

The gap today is genuinely small, and it is worth being precise about why rather
than taking it on faith. **Grafana is the only authenticated service the estate
runs.** It has one account; anonymous access and sign-up are off and the password
comes from SOPS (`stacks/observability/compose.yaml`); and the Hicks tab reaches
`10.0.99.20` on `3000` and nothing else on that host, above a logged *Block
access to Winterfell*. Nothing untrusted reaches it at all.

That stops being the shape of the problem the moment ADR-0008's sensitive tier
exists. [#102](https://github.com/Gerrrt/HomeLab/issues/102) puts Vaultwarden,
Immich, Paperless-ngx and Home Assistant on Winterfell — by ADR-0008's own trust
argument, the four things in the estate most worth a second factor, which is
exactly why the argument for deferring gets weaker as the build gets closer
rather than staying where it was.

**The premise that does not survive checking is the third one.** ADR-0008 offered
per-application TOTP *in place of* SSO. Read against the services that actually
authenticate a person, that substitute exists for half of them:

| Service | Its own second factor |
| --- | --- |
| Vaultwarden | TOTP and WebAuthn, built in |
| Paperless-ngx | TOTP and WebAuthn, through `django-allauth` |
| Home Assistant | TOTP, built in |
| Immich | **None.** Upstream has declined it repeatedly and points at OAuth — which in this house means Authelia or Authentik |
| Grafana OSS | **None, in any edition.** "Grafana and the Grafana Cloud portal currently do not include built-in support for multi-factor authentication"; the documented route is an external identity provider |
| AdGuard Home | **None.** One admin account, password only |

ntfy and Homepage are left out of that table because neither authenticates a
household identity — ntfy has basic auth on a topic, Homepage has no login at
all.

Two things follow, and both cut against the deferral as written. **For Grafana
and Immich an identity provider is not a heavier alternative to per-application
TOTP — it is the only route to a second factor there is.** And Grafana is the one
of the six that is deployed *today*, so the substitute ADR-0008 named has never
existed in this estate. The line it points at in `security.md` is not a gap
awaiting a decision; for the only service it currently describes, it is a
standing property.

AdGuard Home is the third, and its data is easy to under-rate. Under
[ADR-0010](0010-keep-the-resolver-on-the-gateway.md) Unbound forwards to it, so
its query log is the whole household's browsing history — without per-client
attribution, which is the one mitigation, and which ADR-0010 arrived at for
unrelated reasons.

Finally, `SECURITY.md` records the monitoring host's unencrypted disk and swap as
an accepted residual, measured on `prometheus`. **The mini PC is not bought**, so
full-disk encryption there is a build-time choice rather than a retrofit — and a
password vault behind one factor on an unencrypted disk is a different bet from a
metrics dashboard behind one factor on the same disk. The two decisions belong in
the same sitting, which is the observation
[#103](https://github.com/Gerrrt/HomeLab/issues/103) was filed on.

## Decision

**The deferral stands, and it now ends on a stated condition.** ADR-0008 is
neither superseded nor amended — [ADR-0001](0001-record-architecture-decisions.md)
keeps it immutable, and its SSO paragraph gets a forward pointer to this document
and nothing else. Everything it decided about placement holds.

**The expiry is a state, not a date.** Nothing about this risk is driven by the
calendar, so a date would be arbitrary, and an arbitrary date is a deadline
everyone learns to move. Three triggers, whichever comes first:

1. **The sensitive tier holds real data** — the first real credential in
   Vaultwarden, the first real photo in Immich, or the first real document in
   Paperless-ngx. Seeded test entries do not count. Deciding *before* the data
   arrives rather than after is the whole point.
2. **Any of it becomes reachable from outside the house**, by any means,
   including a VPN terminating on 99. This is ADR-0008's *no external exposure*
   premise made testable.
3. **A third person gets an account on any of it.** ADR-0008's *two users*
   premise, likewise. That ADR already says the household growing should force a
   revisit; this makes it a trigger rather than an aspiration.

**Expiry means a decision gets recorded, not that Authelia gets deployed.** At
the first trigger, a new ADR either stands an identity provider up or re-accepts
the deferral with its reasons. Re-accepting is a legitimate outcome — it is what
happened here once already. What this document removes is the third option, which
is arriving at the same place by never looking.

**Three things are due before #102's tier holds anything.** They are the floor
the deferral rests on, and none of them is automatic:

- **TOTP enrolled at first login on Vaultwarden, Paperless-ngx and Home
  Assistant.** This is precisely what ADR-0008 claims is in place of SSO, and all
  three ship with it off.
- **Immich and AdGuard Home named in `security.md` as unable to carry a factor
  at all**, rather than folded into a single line about MFA that reads as uniform
  and is not.
- **The mini PC's disk encryption decided at build time**, on #102, rather than
  inherited from `prometheus` by default. Recorded here; not decided here.

**Grafana does not wait for the tier and its gap does not close on this
timetable.** No edition of Grafana OSS can carry a second factor, so its only
path is the same identity provider, and until one exists "no MFA" is true of it
permanently rather than pending. `docs/security.md` now says that instead of
implying otherwise.

## Consequences

- **#102 cannot be finished without meeting the floor or explicitly declining
  it.** A deferral with a trigger is something a reader can check the estate
  against; one without is a sentence.
- **The decision now lands before hardware is bought rather than after data is
  loaded.** Authelia in front of Immich is a compose-file change on a box with
  nothing on it. The same change under a live photo library and a working vault
  is a migration, a re-enrolment and a household outage.
- **"No MFA on the internal services" turns out not to be one gap.** Three
  services can close it themselves today and three cannot close it at all. The
  single line in `security.md` flattened the distinction that decides the answer,
  and the flattening is what made the deferral look cheaper than it is.
- **The cost of Authelia is unchanged and still real.** It puts one container in
  the authentication path of everything, and its failure is a house-wide login
  outage that looks like every service breaking at once — the same shape of
  failure ADR-0010 declined for DNS, for the same reason. That is why this ADR
  sets a trigger rather than mandating an identity provider now.
- **The unencrypted disk and single-factor auth compound, and the compounding is
  new.** `SECURITY.md` accepts plaintext at rest on `prometheus` on the strength
  of a threat model that excludes physical access to the rack. That exclusion was
  written when the most valuable thing on the disk was 30 days of metrics. The
  mini PC is the last moment the disk half of that bet is cheap to change.
- **Some of the estate will re-accept the deferral, and should.** ntfy, Homepage
  and the whole streaming tier hold nothing whose exposure costs anything, and an
  identity provider in front of a page of links is exactly the operational weight
  ADR-0008 was right about.
- Nothing here changes a rule, a container or a byte of configuration. It is a
  condition written down, which is the smallest possible artefact and the one the
  deferral was missing.
