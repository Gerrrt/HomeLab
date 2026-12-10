- **The weekly digest check is green again: the Alpine cloud image moved
  3.24.4-r0 → 3.25.0-r0.** `digests.yml` had been red on 2026-11-16,
  2026-11-23 and 2026-12-07, and nothing reported it. The `valkey` digest it
  flagged on 2026-12-07 was already re-pinned by Dependabot in #2176, which
  left the Alpine image as the only stale pin. It was re-pinned by the rule
  in `import-cloud-template.sh`: downloaded on Saruman, its `.asc` verified
  against key `F26A DFAD BAE7 02EF 7AF6 3745 9DA7 EF23 BFFC DF22`, the
  `.sha512` beside it matched, and the SHA-256 taken from the verified file.
  The template's description in `packer/alpine.pkr.hcl` now says 3.25. Not
  yet proven where it runs: the import and Packer build on Saruman, after
  which `dot-alpine` is rebuilt from the new `tpl-alpine` and the hardware
  and network documents' "Alpine Linux 3.24" for it changes to 3.25.
