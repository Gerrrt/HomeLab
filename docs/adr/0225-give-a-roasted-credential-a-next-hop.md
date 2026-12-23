# ADR-0225: Give a roasted credential a next hop — six more weakness tags

**Status:** Accepted · 2026-12 · extends
[ADR-0083](0083-give-the-lab-domain-its-deliberate-weaknesses-as-switchable-tags.md)
(its six-weakness model, now sixteen) and stays within
[ADR-0029](0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md)
(no seventh guest; `ramuh` is the application server)

## Context

[ADR-0083](0083-give-the-lab-domain-its-deliberate-weaknesses-as-switchable-tags.md)
gave the lab domain nine deliberate weaknesses as switchable tags, each off
until asked for, each a single primitive the SOC can watch appear and go. The
entry primitive is `kerberoast`: crack `svc-sql`. But cracking it led nowhere.
Its SPN, `MSSQLSvc/ramuh.ad.matrix.elysium:1433`, named a service that was not
installed; `svc-web`'s `HTTP/web` SPN (from `cd`) named an IIS that was not
installed; and no ACL-abuse edge, local-admin membership or vulnerable GPO left
either account. `verify.yml` proved each primitive absent, and BloodHound's
`domain-users-to-domain-admins` query was empty in every state
([ADR-0191](0191-diff-bloodhound-snapshots-against-the-weakness-tags.md)).
There was a roast, and then a dead end — no "I cracked a credential, now what".

[#449](https://github.com/Gerrrt/HomeLab/issues/449) asked for the next hop.

## Decision

Add the next hop as six more tags in ADR-0083's model — one
`roles/weakness_<name>`, `weakness_<name>_state` defaulting to `absent`, both
directions idempotent, one tag in `lab-domain.yml`, identifiers in
`group_vars/all.yaml`, an assertion in `verify.yml`, an entry in
`stacks/bloodhound/paths.json` and a note in `pingcastle.json`:

| Tag | `present` makes | Teaches | Reaches |
| --- | --- | --- | --- |
| `mssql` | SQL Server Express on `ramuh`, service account `svc-sql`, TCP 1433, `svc-sql` a sysadmin | the roasted login is a real DB sysadmin (xp_cmdshell → code exec) | ramuh |
| `iis` | IIS on `ramuh`, app-pool identity `svc-web`, `useAppPoolCredentials` on | the `cd` S4U now lands on a real HTTP service | ramuh |
| `acl_genericall` | `svc-sql` → GenericAll over `svc-app`, a dedicated Tier-1 user with its own SPN | full control of a second roastable identity | Tier 1 |
| `acl_forcechange` | `svc-sql` → ForceChangePassword over `svc-ops` (new, Tier 1) | reset a peer's password | Tier 1 |
| `acl_writedacl` | `svc-sql` → WriteDACL on the domain head | rewrite the domain DACL → grant self the replication rights → DCSync | Tier 0 |
| `localadmin` | `svc-sql` in `ramuh`'s local Administrators | admin shell on a member → LSASS → more creds | member |

Decisions taken with the owner (2026-12-22): the two services run **under the
accounts you already crack** (`svc-sql`, `svc-web`), not under dedicated
service identities with only a login granted, so the roast's payoff is
tangible; the chain reaches **Tier 0**, through `acl_writedacl`; `ramuh` stays
at **6144 MiB** with the SQL buffer pool capped; IIS runs **on `ramuh`**, not a
new guest.

### Why `acl_writedacl` is not `dcsync`

[ADR-0083](0083-give-the-lab-domain-its-deliberate-weaknesses-as-individually-switchable-tags.md)'s
`dcsync` grants `svc-sync` the two replication extended rights directly.
`acl_writedacl` instead gives `svc-sql` the ability to grant *itself* those
rights by rewriting the domain DACL — the more realistic ACL-abuse lesson, and
the reason both tags earn their place. It survives SDProp because the
domain-root object is not AdminSDHolder-scrubbed.

### AdminSDHolder-safe by construction

Each ACL edge is one BloodHound edge and persists. The GenericAll and
ForceChangePassword targets (`svc-app`, `svc-ops`) are unprotected dedicated
users this lab owns; `acl_writedacl` lands on the domain head, whose custom
ACEs SDProp does not scrub. None targets a protected principal, so none is
silently removed within the hour.

### Ownership and the negative test

`mssql`, `iis`, `localadmin` and the three `acl_*` roles reference accounts
another tag owns (`svc-sql` from `kerberoast`, `svc-web` from `cd`). Each
**asserts its upstream account exists before enabling**, with a clear message,
rather than creating it — ownership stays with the owning tag (ADR-0078), and
`absent` removes only this role's own edge or service, never `svc-sql` or
`svc-web`. The two new dedicated accounts, `svc-ops` and `svc-app`, are owned
by their own roles and deleted on `absent`, like `svc-sync`, and carry the
AES-only enctype every lab service account does
([ADR-0218](0218-make-the-lab-service-accounts-aes-only.md)).

The invariant holds: with every tag off, a plain `lab-domain.yml` leaves all
six absent, and `verify.yml` is the per-primitive negative test. No single ACL
edge forms a Domain Users → Domain Admins path on its own, because its source
`svc-sql` is reachable only by cracking, which BloodHound does not model
(ADR-0191). The full chain — `kerberoast` + `mssql`/`localadmin` +
`acl_writedacl` — is the walk from roast to sysadmin/local-admin to WriteDACL
to DCSync to DA.

### The SQL installer

The two services add no RAM to `Saruman`: guests use dedicated memory with
`--balloon 0` (`tofu/modules/guest`), so `ramuh`'s 6144 MiB is committed
whether or not it runs SQL. The services consume `ramuh`'s in-guest headroom
only, which is why the buffer pool is capped at 1024 MB. SQL Server Express's
offline installer is pinned by version and sha256 in `group_vars/all.yaml` and
served from `odin`'s caddy alongside the SOC MSIs, the way `soc_agents` pins
its MSIs; `weakness_mssql` refuses to install until the pin is filled, exactly
as `soc_agents` refuses an unstaged MSI. Microsoft publishes no stable hash for the download and the small web
bootstrapper needs internet the lab segment does not have, so the owner stages
the full offline package once with `scripts/stage-sqlexpress.sh`, which prints
the sha256 to commit.

## Consequences

- `ramuh` now answers on 1433 and 80 from the lab segment when the tags are on,
  not 5985 alone; `docs/runbooks/build-the-lab-domain.md` §10 records it.
- The lab has sixteen weakness tags. ADR-0083's reopen clause covers this
  addition; this ADR is the record of it.
- Reconsider if the in-guest floor proves too tight under converge + SQL:
  bumping `ramuh` 6144→8192 is a one-line `tofu/guests.tf` edit costing
  +2048 MiB of `Saruman`'s ~20 GiB free. Not done now.
