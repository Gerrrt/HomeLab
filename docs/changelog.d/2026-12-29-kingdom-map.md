- **The kingdom map is built, and waits for its name.** A new page for
  `trinity`'s Caddy, `kingdom.matrix.elysium`, draws every machine in the lab as
  a building with a word under it: on, off, asleep, cut off, not answering, not
  watched or unknown. Selecting one shows what it is, what it depends on and what
  is firing on it. It is read-only and has no login, like the wall page, and it
  uses the wall's fixed-question proxy: eight Prometheus questions and
  Alertmanager's alert list, each written out in the Caddyfile
  ([ADR-0235](../adr/0235-draw-the-lab-as-a-read-only-map-on-a-name-of-its-own.md)).
  - `scripts/check_wall_proxy.sh` holds both sites to the same rules, and first
    runs `scripts/test_kingdom.mjs`, which tries each kind of outage on made-up
    answers. No case may show a building as on without a fresh answer.
  - Nothing answers at the name until `kingdom` is added to `trinity`'s host
    override on `morpheus`. The steps are in the stack's README, *The kingdom
    map*. The outside probe of the page follows once it is live.
