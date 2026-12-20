# ADR-0221: Publish a curated user guide on GitHub Pages, not the docs tree and not a wiki

**Status:** Accepted · 2026-12

## Context

The repository is public and documents itself thoroughly, but only as a tree
of Markdown on GitHub. A reader who arrives without context has the README
and then a choice of about three hundred files. There is no page that walks
through the estate as a guide, and nothing at an address of its own.

Two cheap ways to get one were on the table, and both are wrong here.

**The GitHub wiki** is a second git repository beside this one. Nothing in
CI reads it, nothing checks it against the configuration, and a page there
can say anything for as long as nobody notices. Every rule this repository
keeps about documents, true current-state pages, records never rewritten,
counts checked against files, would stop at its edge. The repository's wiki
feature is on but has never held a page.

**Publishing `docs/` as it stands** would put the network inventory on a
site. `docs/network.md` is the authority for every host, address and segment,
and the repository publishes it on purpose, to a reader who came looking for
the source ([`docs/security.md`](../security.md#what-this-repository-deliberately-does-not-publish)
draws that line). A site is a different audience: it is indexed, linked and
read by whoever a search engine sends. The same facts carry further there,
and the owner's instruction for this site was explicit: no internal
addresses, no host names, no credentials.

## Decision

1. **The site's pages are their own Markdown, under `site/pages/`**, written
   for the site, in the order `site/nav.txt` gives. They describe the estate
   by role ("the monitoring stack", "the lab's hypervisor"), never by name,
   and link into the repository for the full record.
2. **`scripts/build_site.py` builds them** to static HTML with one stylesheet
   and no JavaScript. Its one dependency, markdown-it-py, is installed from
   `scripts/requirements-site.txt` with hashes, at the pins
   `requirements-mutation.txt` already carries.
3. **The build refuses to publish what the house keeps private.** It checks
   every file of its own output, the bytes that would be served, for any
   IPv4 address, an IPv6 unique-local or link-local address, a MAC address
   whole or truncated, a host or segment name, the internal DNS zone, and
   anything shaped like a credential. The host names are read at build time
   from the inventory tables in `docs/network.md` and `docs/hardware.md` and
   from the guests `tofu/guests.tf` declares (some range guests appear in no
   inventory table), so a host added there is refused on the site with no
   edit to the check. An
   unreadable inventory fails the build rather than passing against nothing.
4. **`.github/workflows/pages.yml` deploys it** to GitHub Pages with the
   official upload and deploy actions. A pull request that touches the
   pages, the builder or any file the names are read from runs the build and
   the check;
   a push to `main` builds and deploys.
5. **It is served at `homelab.g3rt.com`.** The subdomain alone is verified
   in the owner's account Pages settings, which protects it and its immediate
   subdomains from takeover, and HTTPS is enforced. The apex, `g3rt.com`, is
   the owner's portfolio, hosted elsewhere, and is where exercise write-ups
   are published; this site links there and does not duplicate them.
6. **The repository's wiki feature is turned off**, so there is one place for
   documentation and no empty wiki tab inviting a second.

## Consequences

- A new public surface exists. What it says is limited by the check in code,
  not by a reviewer's attention, and the check runs on the exact output.
- The check is a deny-list, so it catches what it knows to look for. A host
  described by an unusual nickname, or a detail about the house that is not
  an address or a name, would pass it. The pages are written by role to keep
  that risk small, and `site/` changes are reviewed like any other document.
- A host whose name is an ordinary word (several are) means the site cannot
  use that word. The one host named for its product is refused only in its
  own lower-case spelling, so the software can still be named.
- The site restates facts from the current-state documents in general terms.
  When one of those facts changes, `site/pages/` is one more place to grep.
- `pages.yml` adds two actions, so `actions.lock` must be regenerated with
  `gh actions-lock` before CI's lockfile step passes (ADR-0170).
- The custom domain, its verification and HTTPS enforcement are settings in
  GitHub and records at the DNS provider. They are not in this repository and
  CI cannot see them.

## Alternatives considered

- **The GitHub wiki.** Rejected above: outside every check this repository
  runs.
- **Publish `docs/` with MkDocs or Jekyll and redact on the way.** The
  redaction would have to rewrite the authority documents' tables and prose
  on every build, and a missed pattern would publish the inventory. Writing
  fewer pages for the site, and failing the build on any finding, is the
  smaller thing to get right.
- **A theme-based generator** (MkDocs Material, Docusaurus, Astro). Each
  brings a dependency tree to pin and keep current for nine pages of prose.
  One Markdown parser and a stylesheet are enough.
- **Host it with the portfolio on Cloudflare Pages.** It would split the
  build from the repository it documents and put a second provider's token
  in the loop. GitHub Pages deploys from the workflow's own short-lived token.
