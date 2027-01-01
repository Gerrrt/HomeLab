- **Five checkers now check what their documents had claimed.** The 2026-12-21
  audit found them checking less, and the documents were corrected first. Each
  had an input that could shrink, or a pattern that could stop matching, and
  still pass.
  - `check_image_pins.py` reads every tracked Markdown file and shell script, a
    stack's README included. That found one `docker run` with no `--network`, the
    Vaultwarden hash command in
    [the sensitive stack's README](../../stacks/sensitive/README.md). It now has
    `--network none`.
  - `build_site.py` refuses to build if any of its three sources of host names
    is missing or yields none, or if a host table in `docs/network.md` has a
    header it does not read.
  - `check_slos.py` checks that a service's backup jobs are the ones that hold
    its data, by the host its probe names. Any backup job used to pass.
  - `check_docs.py` fails a counted-claim pattern that matches no document. Two
    matched none and are deleted.
  - `attack_layer.py` records a hash of the technique list's rows and checks it
    on every run, so a hand edit fails. Someone who recomputes the hash still
    passes.

  The runbook links for the lab's alerts, the sixth finding, are not done yet.
