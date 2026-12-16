- **Five sensitive-tier services lose the internet route they never used**
  (#2190, ADR-0199). step-ca, Actual, Paperless and Stirling-PDF each move off
  `sensitive` onto an internal network shared with Caddy alone, and Miniflux's
  database onto one shared with Miniflux alone (DIFFERENCE 17 and 16 in
  `compose.yaml`). Caddy carries its aliases on the CA's network too, because
  step-ca validates tls-alpn-01 by dialling each served name. Memos keeps its
  route instead: it fetches the page behind a link in a note for the preview
  card (`internal/linkmeta` in 26.11.3), so `services.yaml` now declares that.
  The privacy map's *Routes nothing needs* is down to `caddy`.
