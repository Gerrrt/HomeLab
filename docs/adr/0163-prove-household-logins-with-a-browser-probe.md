# ADR-0163: Prove household logins with a browser probe

**Status:** Accepted · 2026-12

## Context

Each household service has a blackbox probe, and since
[ADR-0162](0162-hold-household-services-to-objectives-from-their-probes.md)
an availability objective measured from it. A probe asks one URL for a 2xx.
That is not a person using the service. Immich can serve its login page with
its database unreachable, Paperless can answer while every login fails, and
Home Assistant's front end loads before its auth does.

The outside gap analysis recorded in the changelog on 2026-11-30 asked for
login journeys: a real browser logging in to Immich, Paperless and Home
Assistant on a schedule, recording pass and latency. Another session working
on this repository the same night proposed the interface below and will add
its wall and Glance render checks as journeys of their own.

## Decision

**A `probe` service in the observability stack runs each journey in
`probe/journeys/` every 15 minutes in Chromium, and writes
`homelab_journey_success`, `homelab_journey_duration_seconds` and
`homelab_journey_last_run_timestamp_seconds` per journey to the textfile
collector. It ships off, behind the `journeys` profile, and is turned on by
[`enable-the-login-journeys.md`](../runbooks/enable-the-login-journeys.md)
once its accounts exist.**

- **A journey is a module**, `async ({ page, env }) => {}`. It returns when
  the journey worked and throws when it did not. The runner times it, gives
  each journey a fresh browser context, and applies a 60-second timeout.
- **Trust is real.** The household sites are served on the tier CA's ACME
  leaves. Chromium reads trust from an NSS database, not from a PEM, so the
  runner builds one in its tmpfs at start with `certutil` and adds the
  mounted `tier-ca.pem`. Certificate errors are not ignored, unlike in the
  Grafana renderer, which ignores them because it only renders Grafana. A
  leaf that does not verify fails the journey. CI proves it on every pull
  request with `scripts/test_probe_trust.sh`. That script builds the service
  as compose defines it, hardening included, and serves a page signed by a
  throwaway CA. The journey must pass with that CA mounted, and must fail with
  `ERR_CERT_AUTHORITY_INVALID` with another.
- **Built, not pulled**, for ADR-0147's reason. The Playwright image carries
  the browsers but neither the `playwright` library nor `certutil`.
  `probe/Dockerfile` adds `libnss3-tools`, and the library at the image's own
  version from `package-lock.json`. Dependabot watches both, the base as
  `docker` and the library as `npm`, as ADR-0147 asks of a built image. They
  must be the same Playwright release, and `runner.mjs --self-test` fails
  when they are not.
- **Credentials are optional, per journey.** `render-config.sh` writes
  `probe/.rendered/credentials.json` from the `PROBE_*` keys in
  `secrets/observability.sops.yaml` when they exist, and writes nothing when
  none do. A journey whose keys are absent is skipped, never failed. JSON,
  not an env file, because compose interpolates `$` in an env file.
- **Least privilege.** Each account is a non-admin one made for the probe,
  with nothing of the household's shared to it.
- **Hardened like the renderer.** It has no capabilities, a read-only root,
  `/tmp` on a tmpfs and no-new-privileges, and runs as the operator, because
  the textfile directory is the operator's and the file must be 0644 for
  Alloy. It joins a bridge of its own and shares nothing with the stack.

## Alternatives considered

- **Ignoring certificate errors, as the renderer does.** Declined. The
  renderer talks to Grafana on its own network. A journey that cannot tell a
  household site's real certificate from any other proves less than the
  blackbox probe it is meant to go beyond.
- **A systemd timer running `docker compose run`.** Declined. Every round
  would pay Chromium's start-up and a container start, and nothing in the
  estate runs a one-shot container that way.
- **Credentials through `COMPOSE_VARS` and `${VAR:?}` guards.**
  `check_compose_vars.py` requires every such key to exist in SOPS. Using
  them would block this change until the accounts exist, and would make
  `make up` fail on a host where they do not.
- **A healthcheck.** None. `check_compose_health.py` runs a healthcheck
  inside the service's `image:`, and a built service has none, as with
  `cdrip`. Liveness is in the data instead:
  `homelab_journey_last_run_timestamp_seconds` stops moving if the runner
  hangs.

## Consequences

- Nothing runs until the steps in the runbook are done. The journeys'
  selectors were written against the apps' current login pages and have not
  run against these instances; the runbook's first run is that check.
- No alert yet. Once a journey has a few weeks of history, it can become a
  second SLI in `slo/slos.yaml`, and a stale
  `homelab_journey_last_run_timestamp_seconds` a staleness alert. Both are
  left until there is data to set them by.
- The image is large (Playwright's Ubuntu base), so `cve-scan.yml` will read
  more packages.
