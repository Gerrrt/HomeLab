- **The docs match what `prometheus` runs.** A read-only audit of the host
  compared its units, containers, checkout and converge mode with the
  repository. These statements were false and are corrected:
  - `deploy-merged-changes.md` said a merge reaches `smaug` within the hour, or
    at once by hand. Code waits four hours there too
    ([ADR-0207](../adr/0207-hold-code-merges-before-a-host-runs-them.md)). The
    other passages that said so were corrected the same day, in
    [`2026-12-29-trinity-drift.md`](2026-12-29-trinity-drift.md).
  - `systemd/README.md` said converge installs report-only. Nothing sets that
    but a person, and `prometheus` and `trinity` both apply.
  - `systemd/README.md` said `homelab-host-firewall` was installed on
    `prometheus`. It is not, so `HostFirewallRefused` has nothing to read, and
    `docs/observability.md` now says so.
  - `docs/architecture.md` said the login-journey probe was off. It has run
    since 2026-12-01.
  - **Rebuilt the same day.** The running `probe` image dated from 2026-12-03
    and had Playwright 1.65.2, where the Dockerfile has had 1.66.1 since
    2026-12-20: nothing rebuilds it but a person
    ([`enable-the-login-journeys.md`](../runbooks/enable-the-login-journeys.md#after-a-change-merges)).
    On 1.66.1 every journey passed its first round.
  - **Still open.** The gate on `morpheus` is one comment behind the repository's, so
    `make firewall-gate ARGS=--check` fails until it is reinstalled.
