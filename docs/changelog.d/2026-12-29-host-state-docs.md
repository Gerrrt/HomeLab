- **The docs match what `prometheus` runs.** A read-only audit of the host
  compared its units, containers, checkout and converge mode with the
  repository. These statements were false and are corrected:
  - Eight passages in five runbooks and `stacks/media/README.md` said a merge
    deploys within the hour, or that `make converge` deploys it now. Since
    [ADR-0207](../adr/0207-hold-code-merges-before-a-host-runs-them.md) code
    waits four hours, and a converge run by hand waits too; only a release
    skips the hold.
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
