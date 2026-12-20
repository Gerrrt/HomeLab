# About this site

This site is built from the repository and deployed by GitHub Actions to
GitHub Pages. Its pages live in the repository beside everything else; there
is no wiki, and no copy anywhere that can drift from the source.

## How it is built

- The pages are Markdown under `site/pages/`, in the order `site/nav.txt`
  lists them.
- `scripts/build_site.py` renders them to plain HTML with one stylesheet: no
  theme, no JavaScript, and one Markdown parser installed from a hash-pinned
  requirements file.
- The `Pages` workflow builds the site on every pull request that touches
  it, so a broken page fails before it merges, and deploys it on every push
  to `main`.

## What it refuses to publish

The build checks its own output, the exact files that would be served, and
fails if any of them contains:

- an IPv4 address, or an IPv6 unique-local or link-local address;
- a MAC address, whole or truncated to the vendor prefix;
- a host or segment name, read at build time from the inventory tables in
  `docs/network.md` and `docs/hardware.md` and from the lab guests the
  OpenTofu configuration declares, so a host added there is refused here
  without anyone editing the check;
- the internal DNS zone;
- anything shaped like a credential: a private key, an age secret key, a
  GitHub, Slack or AWS token, or a password or token assigned a value.

If the inventory cannot be read, the check fails rather than passing against
an empty list. A page that needs to say something the check refuses belongs
in the repository's own documents, not here.

## Adding a page

1. Write it as Markdown under `site/pages/`, starting with a level-one heading,
   which becomes its title.
2. Add its path to `site/nav.txt`, where its place in the list is its place
   in the sidebar.
3. Link other pages by their `.md` path; the build rewrites the links.
4. Build it locally:

```sh
python3 -m pip install --require-hashes --no-deps --target /tmp/site-deps -r scripts/requirements-site.txt
PYTHONPATH=/tmp/site-deps python3 scripts/build_site.py
python3 -m http.server --directory _site
```

The build prints `PASS` and writes `_site/`, or prints each finding with its
file and line and writes nothing.
