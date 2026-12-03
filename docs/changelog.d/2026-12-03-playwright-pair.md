- **Playwright 1.65.2 for the probe, image and library together.**
  Dependabot's #2019 moved the probe's base image to `v1.65.2-noble` alone,
  and its CI failed on the runner's self-test "the image's Playwright is the
  library's", as ADR-0163's note on Dependabot means it to: a library older
  than the browser it drives cannot be trusted to drive it. This bumps the
  image's digest-pinned `FROM` and the `playwright` library in
  `package.json` and its lockfile in one change, and supersedes #2019.
