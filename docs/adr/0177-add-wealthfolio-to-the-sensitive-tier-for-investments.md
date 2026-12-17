# ADR-0177: Add Wealthfolio to the sensitive tier for investments, with its database encrypted and its cloud features off

**Status:** Accepted · 2026-12 · adds a service to the tier
[ADR-0008](0008-place-services-by-data-trust.md) created, a row to the classes
[ADR-0023](0023-keep-the-household-recovery-path-outside-the-estate.md) set and
the table [ADR-0022](0022-expire-the-sso-deferral-when-the-tier-holds-real-data.md)
keeps; decides [#2059](https://github.com/Gerrrt/HomeLab/issues/2059)

> [!NOTE]
> The MCP bullet of §7 is superseded by
> [ADR-0220](0220-turn-on-wealthfolios-mcp-server-for-the-households-own-tools.md):
> the MCP server is on, for tools on the household's own machines, with each
> token scoped and kept out of every third-party service. The rest of §7
> stands.
>
> **How the key reaches the file, measured 2026-12-04.** Compose refuses a
> secret sourced from the environment for a read-only service, so §3's file is
> written at start: the key arrives in the container's environment, the
> entrypoint writes it to a 0600 file on a tmpfs, unsets it and execs the
> server with `WF_SECRET_KEY_FILE`. The server process never holds it in its
> environment, and CI's smoke test checks that. The container's configuration
> and its init process still do, as step-ca's password does on this tier. The
> decision is unchanged.

## Context

[#2059](https://github.com/Gerrrt/HomeLab/issues/2059) proposed
[Wealthfolio](https://github.com/wealthfolio/wealthfolio), a local-first
investment tracker: accounts, holdings, buy and sell activity, dividends,
performance and net worth. It began as a desktop app. It now ships a web
edition as one image, a Rust server with the web UI built in, on SQLite. It is
AGPL-3.0.

**It is not a second budget.** [ADR-0062](0062-add-actual-to-the-sensitive-tier.md)
made Actual the household's budget, and the rule it quoted from #142 still
holds: running two budgets is how neither gets used. Wealthfolio has spending
and budget pages too, and they are not used here. What Actual does not do is
track holdings: a position, its cost basis, its price today, and what the
whole household is worth. That is the gap this fills.

**The placement is not in question.** ADR-0008's test is the trust of the data.
Account numbers, positions and net worth sit beside the budget and the
statements in Paperless-ngx. So it goes on VLAN 99, on `trinity`, behind Caddy.
Hicks already reaches Caddy's `443` under the 50→99 rule, so no rule is added.
This is an ADR because the roadmap requires one for every service beyond
ADR-0008's nine, and because four facts about the image change how it has to
be deployed.

Measured on `wealthfolio/wealthfolio:3.13.1`, pinned by digest, on 2026-12-04,
booted read-only with every capability dropped, `no-new-privileges` and
`--network none`. The source was read at the same tag.

- **User and filesystem.** The image declares `USER 1000:1000` and owns
  `/data`. It came up and answered with nothing written outside `/data`:
  `docker diff` was empty after a login and API reads.
- **What it keeps.** `/data/profiles.json`, a lock file, and one SQLite
  database per profile under `/data/profiles/<id>/`. The database is in WAL
  mode.
- **Network.** It boots and serves with `--network none`. `/api/v1/healthz`
  answers 200 without a session. The image has busybox `wget` and no `curl`.
- **It is never unclaimed.** It will not start without `WF_SECRET_KEY` (or
  `WF_SECRET_KEY_FILE`) and, when it listens on anything but loopback, without
  `WF_AUTH_PASSWORD_HASH`, an Argon2id hash. That closes the gap ADR-0062 had
  to close with a seed script: there is no first-run password page.
- **The database can be encrypted.** `WF_DB_REQUIRE_ENCRYPTION=true` creates
  the database encrypted under a key derived from `WF_SECRET_KEY`. The first
  bytes of the file were ciphertext, not `SQLite format 3`. The same secret
  also signs sessions and encrypts any stored provider API keys.
- **Sessions.** A session is a signed JWT in a cookie, 60 minutes by default,
  refreshed past half its life, so a device in use stays signed in. Nothing is
  stored on the server. **Logout only clears the cookie, and changing the
  password does not revoke a session:** a cookie issued before a change was
  accepted after it. Only rotating `WF_SECRET_KEY` revokes every session, and
  with an encrypted database that key also opens the data.
- **Rate limit.** Five logins per minute per peer address. The sixth got 429.
  Behind Caddy the peer is always Caddy, so the five are shared by the whole
  house.
- **Memory.** 15 MiB with an empty profile. This is not a load figure.
- **What it reaches by default.** Four keyless price providers are enabled on
  a new profile: Yahoo Finance, OpenFIGI, Börse Frankfurt and the US Treasury
  calculator, plus the custom scraper. The keyed ones are off. A broker sync
  scheduler starts every four hours and does nothing until someone signs in to
  Wealthfolio Connect. The server asks `wealthfolio.app/releases/…` for updates
  when the browser triggers it, unless the per-instance update setting is off.
- **Custom providers can target any host.** `validate_url` accepts any
  http(s) URL, and its comment says private networks are allowed on purpose.
  Addons have a private-address guard and custom providers do not. Any
  signed-in client could make `trinity` fetch from the firewall's admin UI,
  step-ca or `prometheus`. That is the property
  [ADR-0057](0057-add-miniflux-to-the-sensitive-tier-with-its-fetcher-kept-off-winterfell.md)
  kept Miniflux's fetcher away from, and here there is no flag for it.

## Decision

1. **Wealthfolio joins `stacks/sensitive` on `trinity`** in the tier's shape:
   `expose:` and no `ports:`, a site block at `wealthfolio.matrix.elysium` and
   an alias on Caddy, pinned by digest, `read_only`, `cap_drop: ALL`,
   `no-new-privileges`. It runs as the image's own user. Its healthcheck is
   `wget` against `/api/v1/healthz`. The memory ceiling starts at 512 MiB and
   is set again from a measurement with the household's real data. CI boots it
   under that hardening on every change, as it does Actual.

2. **No new firewall rule.** Hicks reaches it through Caddy's `443`.

3. **Two keys in `secrets/sensitive.sops.yaml`.**
   - `WEALTHFOLIO_SECRET_KEY`, 32 random bytes, handed to the container as a
     file through `WF_SECRET_KEY_FILE`, not in its environment.
   - `WEALTHFOLIO_PASSWORD_HASH`, the Argon2id hash. The password itself is
     kept only in the password manager. Compose interpolates `$`, so the
     render step must write the hash with each `$` doubled, and a test
     must prove a login with the real password works after render.

4. **The database is encrypted from the first start**
   (`WF_DB_REQUIRE_ENCRYPTION=true`). `trinity`'s disks are already encrypted
   ([ADR-0054](0054-encrypt-trinitys-disks-and-seal-the-root-key-to-the-tpm.md)).
   This also covers the copies that leave it: the nightly archive and every
   copy made from it. The price is that **`WEALTHFOLIO_SECRET_KEY` is now
   part of the data.** An archive without it cannot be restored. So the key
   is kept in the password manager as well as in SOPS, and a restore drill
   restores the archive and the key together.

5. **Outbound traffic is accepted and named, as Miniflux's was.** The four
   keyless providers stay on. `network.md` and `security.md` will name
   Wealthfolio as a second steady source of outbound HTTPS from VLAN 99.
   Keyed providers stay off, so no third party's API key is stored. The update
   check is turned off in Settings on the first start. That setting lives in
   the database, not in the environment, so it is a step in the runbook and
   not a line in `compose.yaml`.

6. **No custom providers.** The custom scraper reaches private addresses, and
   no setting turns that off. So this is a rule and not a setting: a custom
   provider is not created. A security that no built-in provider prices gets
   manual quotes. Wanting a custom provider means a new ADR. Only a signed-in
   client can create one, so the exposure is the one password. The rule is
   written in the stack README where a reviewer of the service will read it.

7. **The cloud features stay off**, for the same reason ADR-0062 refused bank
   sync. Each one hands the household's accounts, or access to them, to a
   third party, and turning one on is a decision with its own record.
   - **Wealthfolio Connect** (broker sync and device sync): never signed in.
     Activity comes in as CSV imports of the brokers' statements.
   - **The AI assistant**: no model provider key is entered.
   - **The MCP server**: `WF_MCP_ENABLED=false`, set explicitly rather than
     left to its default.
   - **Addons**: none installed. An addon is a second package manager outside
     `compose.yaml` and outside digest pinning, which is why Home Assistant
     Container was chosen over the add-on store.

8. **Sessions: 60 minutes, and a lost device is handled by rotating the
   key.** The default TTL stands. Revoking a signed-in device means a new
   `WEALTHFOLIO_SECRET_KEY`. With an encrypted database that is a planned
   operation: export, change the key, start on an empty volume, import. The
   stack README will have the steps, and the secrets template will say that
   changing the password signs nothing out.

9. **Backed up as a record, with the service stopped.** `wealthfolio-data`
   joins the nightly set with `./profiles.json` as its sentinel. The WAL
   means a copy taken while the service runs can be missing recent writes, so
   it is stopped like Actual.

10. **ADR-0023 class: Durable**, with Actual, Immich and Paperless-ngx. Most
    of it could be rebuilt from the statements in Paperless-ngx, but
    rebuilding years of lots and dividends by hand is a loss in practice.

11. **ADR-0022: no second factor.** Wealthfolio supports OIDC, which needs
    the identity provider ADR-0022 defers. It joins Actual in that table's
    "None" rows. When there is an IdP, OIDC is the way to add one.

## Consequences

- **The tier grows by one container, one volume and one name**, and the name
  needs a host override on `morpheus`.
- **One password and one session for the whole household**, as with Actual.
  Anyone with the password, or any signed-in device, can read and change
  every account.
- **One secret now carries both sessions and the data.** A lost
  `WEALTHFOLIO_SECRET_KEY` loses the database, not only the sign-ins. The
  password manager copy is the mitigation, and the restore drill is the test
  of it.
- **The login limit can be spent by anyone on Hicks.** Six bad attempts in a
  minute lock everyone out for that minute. Brute force against the password
  is capped for the whole house at the same rate.
- **Prices come from Yahoo Finance and three others** on Wealthfolio's
  schedule. If one stops answering, prices go stale and the Health Center
  shows it. Nothing else breaks.
- **Releases are frequent.** Renovate will open more update pull requests for
  this image than for most of the tier, and each one boots in CI under the
  hardening above.
- **Nothing is built yet.** This record decides. The service, the Caddy
  block, the SOPS keys, the backup sentinel, the pointer notes in ADR-0022
  and ADR-0023, and the current-state documents arrive in the pull request
  that implements #2059.
- **ADR-0008, ADR-0022 and ADR-0023 are not superseded.** ADR-0008's tier
  gains a service by its own test, and ADR-0022's and ADR-0023's tables each
  gain a row.
