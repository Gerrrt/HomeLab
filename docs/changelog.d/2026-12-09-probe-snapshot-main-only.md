- **The probe image builds again.** From 2026-12-09 the *Validate configs*
  check failed on `main` while building the login-journey probe: the
  `snapshot.ubuntu.com` mirror it installs certutil from
  ([ADR-0184](../adr/0184-install-built-images-packages-from-the-snapshot-their-base-names.md))
  answered `503 Service Unavailable` on some index fetches, most often
  universe's large `Packages` file, and `apt-get update --error-on=any`
  stopped the build. The probe's
  [Dockerfile](../../stacks/observability/probe/Dockerfile) now reads only
  `main` from `noble`, `noble-updates` and `noble-security`, where
  `libnss3-tools` and its dependencies live, so an update makes 6 requests
  where it made 20, and apt retries a failed one up to five times. The
  snapshot, and so the installed `libnss3-tools 2:3.98-1ubuntu0.3`, are
  unchanged.
