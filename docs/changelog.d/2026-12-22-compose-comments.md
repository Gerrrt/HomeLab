- **The comments in `stacks/*/compose.yaml` stop stating what expires.** Every
  comment that gave a count, a date or a "not yet" was listed first, and 169
  were shortened or corrected, 25 of them false or contradicted elsewhere in
  the repository.
  Examples: `stacks/observability` said the stack had three bridges where it
  has six, and that the log flood of 2026-08-29 would fire again;
  `stacks/sensitive` said every other service in the estate runs as a non-root
  user; `stacks/soc` counted six agents where `garuda` makes seven.
  - **Comments only.** The parsed YAML of all ten files is the same before and
    after, so nothing is recreated.
  - **Where the measurements went.** The derivations of the memory limits in
    `stacks/observability` and `stacks/lab`, and what was measured of the
    hardened Wiki.js, are now sections of those stacks' READMEs. Readings
    recorded nowhere else went to the READMEs of `sensitive`, `soc`, `media`
    and `sensor`.
  - **Two README statements were wrong.** `stacks/sensitive/README.md` made the
    same non-root claim, and `stacks/soc/README.md` said to re-derive a limit
    from `container_memory_rss`, which that stack's own `compose.yaml` said
    the lab's Prometheus did not keep.
