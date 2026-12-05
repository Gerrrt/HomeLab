- **The two locally built images are now repeatable, and their packages are
  scanned.** `cdrip` and `probe` install their apt packages from the Debian or
  Ubuntu archive snapshot of the moment their pinned base was built, so one
  commit always installs the same versions, and a Dependabot bump of the base
  moves them together. `scripts/scan-images.sh` now builds every stack
  Dockerfile and scans the built image instead of the bare base
  ([ADR-0184](../adr/0184-install-built-images-packages-from-the-snapshot-their-base-names.md),
  amending [ADR-0147](../adr/0147-build-the-cd-ripper-on-smaug-from-debians-whipper.md)).
  The Silver criteria `build_repeatable` and `dependency_monitoring` now read
  Met in `.bestpractices.json`.
