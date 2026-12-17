# ADR-0220: Turn on Wealthfolio's MCP server for the household's own tools

**Status:** Accepted · 2026-12 · supersedes the MCP bullet of
[ADR-0177](0177-add-wealthfolio-to-the-sensitive-tier-for-investments.md) §7

## Context

[ADR-0177](0177-add-wealthfolio-to-the-sensitive-tier-for-investments.md) §7
kept Wealthfolio's cloud features off, the MCP server among them, set
explicitly with `WF_MCP_ENABLED=false`. Its reason was ADR-0062's for refusing
bank sync: each of those features hands the household's accounts, or access to
them, to a third party, so turning one on is a decision with its own record.
This is that record for the MCP server alone.

**What wants it.** StonkSmith already pulls every brokerage account through
SnapTrade each night. Its `stonksmithdb wealthfolio --push`
([Gerrrt/StonkSmith#315](https://github.com/Gerrrt/StonkSmith/pull/315))
writes each account's snapshot into Wealthfolio through Wealthfolio's own MCP
tools, so the dashboard is current the morning after a sync and nobody imports
a CSV by hand. Today that is a monthly job of exports, a rules file in Dropbox
and an import per account. StonkSmith runs on Garrett's Mac and reaches
`wealthfolio.matrix.elysium` through Caddy's `443`, as a browser on the same
machine does.

**What the server is.** Read from the source at the pinned tag, `3.13.1`,
and measured on the pinned digest on 2026-12-17, booted with this stack's
environment (read-only, every capability dropped, encrypted database, MCP on
and the `Host` pinned):

- With the right `Host` and no token, `/mcp` answered 401. With a token made
  through the signed-in settings API it answered 200; the same token with
  `Host` set to the container's address or another name got 403. After the
  token was deleted, the next call got 401 at once.
- `/api/v1/healthz` still answered 200, the database file still began with
  ciphertext, and nothing was written outside `/data`.

From the source:

- **`/mcp` is mounted only when `WF_MCP_ENABLED` is true.** With it false the
  route does not exist.
- **It refuses to start with MCP on and no authentication on a non-loopback
  address**, and there is no `WF_AUTH_REQUIRED=false` escape for it. This
  stack always has `WF_AUTH_PASSWORD_HASH`, so the guard is met, not bypassed.
- **Every call needs a Personal Access Token**, sent as a bearer. Tokens are
  created only from the signed-in web UI (*Settings › AI agent access*), so
  minting one takes the household password. A token is shown once; the server
  keeps only its SHA-256 hash, in the encrypted database. A token carries the
  scopes chosen when it is made (for example `accounts:read`,
  `holdings:write`), may carry an expiry, and can be revoked there.
- **Tool calls are audited by default** (`WF_MCP_AUDIT_ENABLED`, default
  true) into the same database. The write and import tools reduce row content
  to a count before it is logged, and the token is logged by fingerprint.
- **`WF_MCP_ALLOWED_HOSTS` pins the `Host` header** accepted on `/mcp`. Unset,
  the check is off and the token is the only gate. Set, a request naming any
  other host is refused.
- **Nothing in it talks to a third party.** The MCP server answers whoever
  holds a token; it does not call out. The third party ADR-0177 §7 was guarding
  against is whatever client a token is given to.

## Decision

**Turn the MCP server on, for clients that run on the household's own
machines and nowhere else.**

1. **`WF_MCP_ENABLED: "true"`** in `stacks/sensitive/compose.yaml`.

2. **`WF_MCP_ALLOWED_HOSTS: wealthfolio.matrix.elysium`.** Caddy passes the
   client's `Host` through, so the one name the tier serves it under is the
   one name `/mcp` answers to.

3. **`WF_MCP_AUDIT_ENABLED: "true"`**, set rather than left to its default,
   as ADR-0177 did for `WF_MCP_ENABLED`. An agent's writes leave a record in
   the app, and switching that off is a change to this file a reviewer sees.

4. **A token is for a tool that runs on a household machine.** StonkSmith on
   the Mac is the first. A token is never entered into a hosted AI assistant,
   a cloud agent or any service outside the house: that would hand the
   accounts to a third party, which is exactly what §7 still forbids. Doing
   that means a new ADR.

5. **Each token gets the scopes its tool needs and no more, and an expiry.**
   StonkSmith's push needs Accounts (read), Holdings & value (read) and
   Holdings (write), and Market data (write) only for a fund Wealthfolio
   cannot price itself. A token is named after its tool and machine, so the
   audit log and the token list say whose it is. It lives in that machine's
   keyring, not in a file in a repository.

6. **No network change.** The Mac already reaches Caddy's `443` to use the web
   UI (Hicks does under the 50→99 rule), and `/mcp` is a path on that same
   site.

7. **The rest of §7 stands.** Wealthfolio Connect stays signed out, the AI
   assistant gets no provider key, and no addon is installed.

## Consequences

- **A token is a second way in besides the password.** Whoever holds it can
  do what its scopes allow, from any device that reaches Caddy, without the password.
  Scopes, the expiry and revocation in *Settings › AI agent access* are the
  controls. A lost Mac means revoking its token there; unlike a session, a
  token can be revoked without rotating `WEALTHFOLIO_SECRET_KEY`.
- **A write token can change the record.** A snapshot replaces what
  Wealthfolio holds on its date. The audit log and the nightly archive are how
  a bad push is found and undone.
- **The monthly CSV run can shrink.** The SnapTrade accounts can come in by
  push. The four accounts SnapTrade does not reach still come in by hand.
- **The audit log grows in the database.** It is in the encrypted volume and
  in the nightly archive. Purging it is a button in the same settings page.
- **CI boots it with MCP on.** The hardened boot already sets the password
  hash, so the start-up guard is satisfied there too.

## Alternatives considered

- **Keep MCP off and import CSVs.** That is what runs today, and it needs a
  person every month. The data already leaves the brokers through SnapTrade
  to StonkSmith; the push only moves it from the Mac to `trinity` inside the
  house.
- **Leave `WF_MCP_ALLOWED_HOSTS` unset.** The upstream default, and safe by
  the token alone. Pinning costs one line and refuses a request that reached
  the container under any other name, such as by its bare address.
- **Run the push from `trinity`.** StonkSmith's SnapTrade keys and its
  keyring live on the Mac. Moving them onto the tier is a larger change for no
  gain.
