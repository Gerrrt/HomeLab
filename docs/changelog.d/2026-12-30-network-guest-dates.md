- **Three lines of `network.md` catch up with the guests.** A read of both
  hypervisors on 2026-12-30 found every declared guest where
  [`network.md`](../network.md) puts it, and three statements behind.
  - The six domain guests were last rebuilt on 2026-12-09, in the first Phoenix
    drill ([`run-the-phoenix-drill.md`](../runbooks/run-the-phoenix-drill.md)).
    The page gave only 2026-10-07.
  - `ragnarok` was rebuilt on 2026-12-11. The page gave only its first build,
    2026-11-09.
  - `gjallarhorn` has no tunnel configured. The page read as if one came up
    whenever the guest did. Sliver runs there, and the tunnel waits for a
    redirector ([`build-gjallarhorn.md`](../runbooks/build-gjallarhorn.md) §3).
