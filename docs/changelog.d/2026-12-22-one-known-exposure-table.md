- **Known exposures are one table now, in
  [`security.md`](../security.md#known-exposure).** `SECURITY.md` held a second
  table and its own account of the switch, the disk and Loki's log volume, and
  the two copies drifted. The rows and the text are merged into `security.md`,
  and `SECURITY.md` keeps the reporting policy and a link. The README,
  `TRUST.md`, the assurance case, `.bestpractices.json`, the runbooks and
  `secrets/README.md` point at the one table.
  - **Corrected: the repository has a fork.** `SECURITY.md`'s row on the
    pre-purge objects said there were no forks and a network count of 0. There
    is one fork, created 2026-10-26, after the rewrite. Its only ref points at
    one of this repository's own post-rewrite commits, so no ref of it holds the
    old objects, though they resolve through its URL too. No changelog entry
    stated the wrong fact.
  - **The garbage collection has an issue**,
    [#2389](https://github.com/Gerrrt/HomeLab/issues/2389). It was requested
    from GitHub Support on 2026-08-26 and nothing tracked it but that row.
    Checked 2026-12-22: all four old commits still resolve.
  - **Corrected: [#858](https://github.com/Gerrrt/HomeLab/issues/858) is not
    the open work for the lab's ingest proxy.** `SECURITY.md`, `security.md`
    and `stacks/lab/README.md` cited it beside the residual that nothing pages
    if the proxy is bypassed. It closed on 2026-10-07 and made a crashed lab
    service page. The bypass is still unwatched, and the three `curl`s in the
    lab's README are the check.
  - The lab's exposure itself was already described as closed: the 2026-12-21
    entry "The core documents follow the estate again" did that. Its row now
    leads with the date, 2026-11-12.
