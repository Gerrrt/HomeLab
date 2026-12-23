- **CI runs each Python fixture suite once, and two jobs hold the ghcr.io scope.**
  - *Validate configs* ran the Python suites plain and then again under
    coverage.py. `self-tests.sh --shell-only` now runs the shell suites, and
    `check_coverage.py` is the Python suites' only run there. It prints each
    suite's fixture count, and still fails on a failed suite or a skipped
    fixture. `self-tests.sh` fails if `ci.yml` loses either step. With no
    flag it runs every suite, as `make validate` does.
  - `packages: read` moved from the whole of `ci.yml` to *Validate configs*
    and *Boot hardened services*, the two jobs that log in to ghcr.io. The
    required checks did not change.
