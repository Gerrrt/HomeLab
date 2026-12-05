# ADR-0184: Install a built image's packages from the snapshot its base names, and scan what is built

**Status:** Accepted · 2026-12 · amends
[ADR-0147](0147-build-the-cd-ripper-on-smaug-from-debians-whipper.md)

## Context

Two images are built on their hosts rather than pulled: `cdrip` on smaug
(ADR-0147) and the login-journey `probe` (ADR-0163). Each `FROM` is pinned by
digest, but each Dockerfile ran a bare `apt-get update && apt-get install`,
so the packages it layered on the base were whatever the archive held on the
day of the build. ADR-0147 accepted that, and its consequences say what it
cost: two builds of one commit could differ, and the weekly CVE scan read
only the base's digest, so whipper, cdparanoia and libnss3-tools were never
scanned.

That was the reason two OpenSSF Best Practices Silver MUSTs read Unmet in
`.bestpractices.json`, the file ADR-0178 has answer every Silver criterion:
`build_repeatable` and `dependency_monitoring`.

Two facts, read from the pinned bases on 2026-12-05, make a cheap fix
possible:

- **Debian's official image names its own snapshot.** `debian:13-slim`'s
  `/etc/apt/sources.list.d/debian.sources` carries, above each `URIs:` line, a
  commented `http://snapshot.debian.org/archive/<archive>/<timestamp>` for the
  moment the image was built (`20261123T000000Z` for the current digest).
- **The Playwright base records when it was built.** Its
  `/var/lib/dpkg/status` was last written at 2026-12-01 21:18:43 UTC, and
  `snapshot.ubuntu.com` serves the Ubuntu archive at any such timestamp.

## Decision

**Each built image installs its packages from the archive snapshot of the
moment its pinned base was built, and the weekly CVE scan builds each
Dockerfile and scans the result.**

- **cdrip** turns the base's commented snapshot URLs into its only apt
  sources, and refuses to build if there are fewer than two.
- **probe** points Ubuntu's sources at
  `https://snapshot.ubuntu.com/ubuntu/<dpkg status time>/`, and leaves the
  base's nodesource list out of the install.
- Both write the snapshot sources to a scratch directory and pass them to apt
  with `-o Dir::Etc::SourceParts`, so the base's own files are untouched, and
  turn off `Check-Valid-Until`, since a snapshot's Release files outlive their
  validity window by design. apt still checks every signature.
- **The snapshot follows the base.** Nothing new is pinned and nothing needs
  its own bump: Dependabot's digest bump of the base moves the snapshot, so
  the packages move with the base the way ADR-0147 already expected.
- **`scripts/scan-images.sh` builds every Dockerfile under a stack**, saves
  the image and scans the tarball with trivy `--input`, in place of a remote
  scan of the bare base. A built image is reported as
  `built/<stack>/<dir>` at its image id. Because the build is repeatable, the
  scan is a statement about what the host built from the same commit. Every
  base must still be pinned by digest, and a failed build fails the run as a
  failed scan does.

Proved in this session: the probe image built from its snapshot and installed
`libnss3-tools 2:3.98-1ubuntu0.3`; trivy read the saved tarball and reported
its Ubuntu and Node.js packages. cdrip's source rewrite produced the two
snapshot URIs; the session's network blocks snapshot.debian.org, so its first
full build is the CVE scan's.

## Consequences

- **`build_repeatable` and `dependency_monitoring` can be answered Met.**
  Repeatable means the same packages at the same versions from the same
  commit, not bit for bit: file times inside the layers still differ.
- **A fix in the archive reaches the image only with a base bump.** A CVE
  fixed in whipper after the base was built is reported by the scan and stays
  until Dependabot moves the base digest, usually within weeks. Debian and
  Ubuntu rebuild their images often enough for that; if the scan shows a
  fixable finding that no base bump closes, the answer is to bump the base by
  hand, not to unpin the snapshot.
- **The builds depend on the snapshot services.** snapshot.debian.org is
  known to be slow. A build on smaug that cannot reach it fails rather than
  falling back to the live archive.
- **The base is no longer scanned on its own.** Its packages are inside the
  built image's scan, so a base finding is reported under
  `built/<stack>/<dir>`, not under the base's repository.
