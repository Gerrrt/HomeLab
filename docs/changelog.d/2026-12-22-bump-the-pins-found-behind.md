- **Five of the six pins the weekly check found behind are bumped, and Sysmon
  is held.** They are the ones
  [`2026-12-22-tool-version-pins.md`](2026-12-22-tool-version-pins.md) reported
  and did not move. The pins are not the installs: no template was rebuilt and
  no host or guest was touched.
  - **Alpine cloud image** 3.25.0-r0 to 3.25.1-r0, and **Gentoo**
    20261122T164601Z to 20261220T170102Z. Each SHA-256 was taken from a file
    whose publisher's signature verified, against the keys named in
    `import-cloud-template.sh`.
  - **windows_exporter** 0.31.8 to 0.32.2. The MSI matched the release's
    `sha256sums.txt`, and its product code was read from the MSI.
    - 0.32 renames many metrics. One that this repository reads changed:
      `windows_cpu_time_total` is now `windows_cpu_time_seconds_total`. The lab
      overview's CPU panel reads either, so it works before and after the
      guests move. No alert rule needed a change.
    - The nine enabled collectors all still exist.
  - **`sops`** 3.9.4 to 3.13.3 for new hosts, matching the release's checksums
    file. The two versions read and edited each other's files, comments
    included, and found the same recipients in `.sops.yaml`. A host already set
    up keeps its version until someone upgrades it.
  - **Go in `ci.yml`** 1.24 to 1.27. All CI builds with it is `age`.
  - **Sysmon stays at 15.22**, with 15.31 out. 15.3 (2026-12-09) is a rewrite in
    Rust, and Microsoft's notes for 15.31 say only that it fixes bugs. An
    upgrade swaps the driver on every guest, both domain controllers included,
    so it wants a trial on one guest first. Until then the weekly check stays
    red on it, and a rebuild or a new guest fails at the checksum, because
    Microsoft's one URL no longer serves 15.22.
