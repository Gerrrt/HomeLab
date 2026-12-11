- **Guests on Degens reach each other: tested.** From two guest Wi-Fi
  devices on 2026-12-11, a page served on one loaded on the other, and ping
  answered at TTL 64, directly rather than through `morpheus`. The bridged
  eeros do not isolate clients. `network.md`, `security.md` and
  `enable-suricata.md` said isolation was set but untested; they now say there
  is none. Refs Gerrrt/Lemmiwinks#408.
