- **The Makefile is an index again, and the deploy recipe has a test.** It was
  71 KB, 63% of it comment. Each comment is now one line that names the script,
  ADR or issue holding the story, and the file is 32 KB. No recipe changed
  what it does.
  - The `_up` recipe, 105 lines that nothing tested, is `scripts/up.sh`. Its
    `--self-test` holds the order of the steps, and that a failed one ends the
    deploy before the image prune and the applied record. `make -n up` now
    prints that one call, not the steps inside it.
  - Six copies of the "VAR is required" guard are one `require` macro. The
    guards in `secrets-get`, `converge-freeze`, `qga-resync` and
    `install-agent-collectors` say or check something else, and stay.
