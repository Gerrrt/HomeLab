- **Caddy now verifies Velociraptor's GUI instead of skipping the check.**
  The `soc` and `scratch` proxies to the GUI dropped `tls_insecure_skip_verify`
  for a trust pool holding Velociraptor's own CA certificate and the name
  `VelociraptorServer`. A new one-shot, `velociraptor-ca`, copies that one
  certificate out of `server.config.yaml` on each `up`, so Caddy never sees
  the CA's key ([ADR-0183](../adr/0183-verify-the-velociraptor-gui-against-its-own-ca.md)).
  The Silver criteria `crypto_certificate_verification` and
  `crypto_verification_private` now read Met in `.bestpractices.json`.
