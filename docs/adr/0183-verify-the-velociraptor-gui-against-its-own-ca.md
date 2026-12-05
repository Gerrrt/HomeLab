# ADR-0183: Verify the Velociraptor GUI against its own CA

**Status:** Accepted · 2026-12 · builds on
[ADR-0030](0030-give-the-security-tooling-its-own-guest-and-its-own-stack.md) and
[ADR-0178](0178-work-toward-the-openssf-best-practices-silver-criteria.md)

## Context

Since #1139 the SOC stacks (`soc` on odin, `scratch` on diabolos) publish
Velociraptor's GUI only through Caddy, which answers Hicks's /24 and proxies
to `https://velociraptor:8889` on the compose network. The GUI serves a
certificate that Velociraptor's own internal CA signed, so Caddy proxied with
`tls_insecure_skip_verify`. Every login and every authenticated request
crossed that hop without the proxy checking who answered.

That one line was the reason two OpenSSF Best Practices Silver MUSTs read
Unmet in `.bestpractices.json`: `crypto_certificate_verification` (TLS clients
verify certificates by default) and `crypto_verification_private` (private
data goes only over a verified channel). The assurance case listed it under
*Where the case is weak*.

What the GUI presents was read from a config the pinned server image
generated on 2026-12-05: subject `CN=VelociraptorServer`, SAN
`DNS:VelociraptorServer`, issued by `Velociraptor CA`, one year long.
That is the frontend certificate, which the GUI reuses in self-signed mode.
The CA's certificate is `Client.ca_certificate` in `server.config.yaml`,
the same file that holds the CA's private key and the frontend's.

Three ways out were weighed: serve the GUI over plain HTTP inside the compose
network (`GUI.use_plain_http`), give the GUI a leaf from the estate's CA, or
verify the certificate it already serves.

## Decision

**Caddy verifies the GUI's certificate against Velociraptor's own CA, for
the name `VelociraptorServer`.** Both Caddyfiles use
`tls_trust_pool file /etc/caddy/tls/velociraptor-ca.pem` and
`tls_server_name VelociraptorServer`, as the Wazuh dashboard upstream
beside them already does with its own root.

- **The CA certificate reaches Caddy without the keys.** A one-shot service,
  `velociraptor-ca`, reads `server.config.yaml`, copies
  `Client.ca_certificate` and nothing else to
  `./velociraptor/etc/gui-ca.pem`, and exits. Caddy mounts that one file.
  It runs on every `up` and waits for the config on a first start, so a
  regenerated config (scratch's, after each investigation) is picked up
  without a step to remember. It runs as root with every capability dropped,
  a read-only root and no network, from the caddy image at caddy's digest, so
  nothing new is pinned.
- **Caddy waits for it** (`service_completed_successfully`), because Caddy
  will not start with a trust pool file missing. The wait is about a second
  once the config exists, not the indexer's two minutes that the MSI site
  must never wait on.
- **Not plain HTTP:** it trades the finding for a different one, credentials
  in clear on the bridge, and needs a hand edit of each live config, since
  `init.vql` is read only on a first start.
- **Not an estate leaf:** it needs the same hand edit of each live config
  (`GUI.tls_certificate_filename`) and a leaf carried to two guests, for a
  hop that never leaves the host.

Proved in this session against the pinned images: a Caddy with the right CA
reached the GUI (401 from its login), and the same Caddy with another
Velociraptor CA was refused with `x509: certificate signed by unknown
authority` (502). The one-shot, under its compose hardening, copied a
`0600 root:root` config's CA byte for byte.

## Consequences

- **The two Silver MUSTs can be answered Met** for the estate's own
  clients. The third-party exceptions the assurance case lists (the blackbox
  module for self-signed expiry probes, two Home Assistant integrations) stay
  listed: they are not ours to change, and the criterion's justification says
  so.
- **The GUI's certificate now has a deadline that shows.** It is one year
  long. Skipping verification hid its expiry on the GUI path; now an
  expired certificate is a 502 at Caddy, which is the right answer and a
  date to know. The fix is a renewed frontend certificate on the server, not
  a softer check here.
- **A changed CA is picked up on the next `up`,** not live. Caddy reads the
  trust pool when it starts; `make up` on the guest after a new config is
  enough.
- **The hardened boot and the Caddyfile check stand in a throwaway PEM** for
  `velociraptor-ca.pem`, as they do for the Wazuh root. They prove the path
  and the syntax; the verification itself was proved above and is proved
  again by the first GUI login after the deploy.
