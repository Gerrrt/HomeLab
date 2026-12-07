# ADR-0191: Snapshot BloodHound's answers by name, diff them between collections, and assert the weakness tags

**Status:** Accepted · 2026-12

## Context

The lab domain's weaknesses are tags, each off until asked for
([ADR-0083](0083-give-the-lab-domain-its-deliberate-weaknesses-as-switchable-tags.md)).
`verify.yml` proves each primitive absent, one at a time. It cannot prove the
*graph* is clean: that with every tag off nothing leads to Domain Admins, and
that a tag, once on, adds the attack surface it is meant to and nothing else.
`ansible/README.md` names a BloodHound collection with the tags off as that
check ([#451](https://github.com/Gerrrt/HomeLab/issues/451)).

BloodHound CE runs on `eden`
([ADR-0081](0081-run-bloodhound-ce-on-a-saruman-guest.md)), and a collection
is uploaded through its UI. What it shows is read by eye and forgotten. The
next collection replaces it, and nothing records whether the graph changed.

## Decision

**`scripts/bloodhound_paths.py` asks BloodHound CE's API a fixed set of
Cypher questions from `stacks/bloodhound/paths.json` and writes the answers
as sorted lines, by name. `diff` compares two snapshots. `assert` checks one
against the tag states it was taken in. Snapshots stay on the workstation.**

- **The questions** are the ones each weakness changes: Kerberoastable users,
  AS-REP-roastable users, computers with unconstrained delegation, DCSync
  edges to the domain, and delegation edges to computers. A sixth asks for
  any path from Domain Users to Domain Admins. Each is a plain Cypher query,
  not BloodHound's internal edge list, so it reads the same on the next
  release.
- **Names, never object IDs.** A node is `Kind NAME`, an edge `SRC -[Kind]->
  DST`, using BloodHound's labels. A domain rebuilt by the Phoenix drill gets
  new SIDs and the same names, so its snapshot diffs cleanly against the one
  before.
- **What each tag adds** is in `paths.json`: `kerberoast` adds `svc-sql` to
  the Kerberoastable users, `dcsync` adds a DCSync edge from `svc-sync`, and
  so on for six tags. The honey account (ADR-0188) is present by default and
  always Kerberoastable. `unsigned_ldap`, `maq` and `spooler` are listed as
  not in the graph, with the reason for each. The script's self-test, in CI,
  fails if an account or computer named there is not the one
  `group_vars/all.yaml` gives the role.
- **Domain Users to Domain Admins stays empty in every state.** Every
  weakness here needs a cracked password or a coerced ticket, which
  BloodHound does not draw as an edge. A path there is a finding, or an edge
  that is not an attack step and a reason to narrow the query.
- **Signed requests.** An API token made in the UI, exported for one shell
  as `BH_TOKEN_ID` and `BH_TOKEN_KEY`, signs each request with the HMAC
  chain BloodHound documents. The key is never sent and never written.
- **On the Hicks workstation**, where the UI is used: the stack's Caddy
  answers 10.0.50.0/24 only. Like the graph, a snapshot is a map of the lab's
  weaknesses, so it is not committed and does not go to VLAN 99. What goes in
  the exercise record is the table `assert` prints.
- **Standard library only**, so the Mac's system Python runs it. The
  self-test drives a stand-in BloodHound over HTTP, which checks the
  signature on every request.

## Consequences

- The proof #451 asked for becomes a command with a verdict: collect with the
  tags off, snapshot, assert. Switching a tag on, collecting again and
  running `diff` shows exactly what the tag did to the graph.
- None of it has run against the real server. The queries follow
  BloodHound's documented Cypher subset for 9.10, and the response shape
  follows its API reference. The first run on `eden` is what proves them. A
  query BloodHound rejects fails the snapshot with the server's error, not
  an empty answer.
- How BloodHound answers a query with no results (a 404 with its own error
  body, or an empty 200) is handled either way. A 404 without that body
  fails, since it means the URL is wrong.
- A new weakness tag needs a line in `paths.json`, or `assert` never looks
  for it. The self-test checks that the names agree, not that every tag is
  listed. `verify.yml` remains the per-primitive check.

## Alternatives considered

- **Computing paths from SharpHound's JSON offline.** It would need
  BloodHound's post-processing re-implemented (DCSync from two rights,
  delegation, ACL inheritance) and kept in step with it. Asking the server
  that already does it is the honest version.
- **BloodHound's saved queries in the UI.** They live in the stack's
  Postgres, which is not backed up (ADR-0081), and give a picture, not a diff.
- **Committing the snapshots.** The weakness accounts are named in this
  repository already, but a snapshot is the whole map, including whatever
  real finding the first run turns up. It stays where the graph is.
