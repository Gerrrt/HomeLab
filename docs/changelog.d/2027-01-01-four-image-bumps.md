- **Four image bumps taken ahead of Dependabot, for #2599.** Of the images
  the CVE issue lists, these were the only ones with a newer release on
  2027-01-01. Each old and new digest was scanned with the pinned Trivy and
  the weekly scan's filters.
  - Actual 27.1.0 clears all 48 of its findings, the CRITICAL included:
    upstream now updates the Alpine base's packages at build time and drops
    node-gyp from the image.
  - zizmor 1.34.0 clears all 8. Its two VEX statements named the old digest,
    and the new one has nothing for them to cover, so they are deleted.
  - speedtest-tracker 1.19.0 clears both of its findings.
  - ntfy 2.41.0 clears none: it still carries the same BusyBox CVE. It is taken
    for its own security fixes, among them a message template that could
    exhaust the server's memory.

  Glance's VEX statement is deleted too. It named a digest no longer pinned,
  so it was not being applied. The other images on the issue wait on an
  upstream release, and the issue stays open for them.
