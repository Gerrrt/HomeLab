- **Three causes behind the office wall's alerts on 2027-01-01 are dealt
  with in the repository.**
  - **A finished `docker compose run` no longer raises `ContainerGone`.** A
    one-off OpenCanary container, started from a working copy on `prometheus`
    and removed by design, would have warned for seven days. The rule now
    leaves out containers Compose labels `oneoff`.
  - **`dot-bazzite`, `dot-void` and `dot-freebsd` are documented.** They were
    made by hand on `Saruman` on 2026-12-31 at `10.0.30.87`–`.89`, so the
    network inventory failed on three addresses it did not know. They are now
    in `network.md`, `architecture.md`, the diagram and the dotfiles runbook,
    and `Saruman` counts twenty-six guests.
  - **`postgres:18.7` is pinned to the digest its tag now serves,** for
    BloodHound, Paperless and Miniflux. The old one was the drift that
    `digests.yml` reported, and that weekly check had not passed since
    2026-11-30, which left control SUP-01 unproven. It stays unproven until
    the check passes.
