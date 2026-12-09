- **Correction to "The probe image builds again" (2026-12-09).** Reading
  only `main` from the Ubuntu snapshot was not enough: *Validate configs*
  failed the same way on #2183 a few hours later, and apt's own
  `Acquire::Retries` did not carry the build through the snapshot's 503s.
  The probe's [Dockerfile](../../stacks/observability/probe/Dockerfile) now
  runs a failed `apt-get update` or `install` again, up to five times, 20 s
  longer apart each time; apt keeps the index files it already has, so each
  try fetches only what is missing. `scripts/test_probe_trust.sh` builds with
  plain progress and prints the last 60 lines when the build fails, so the
  next failure names apt's own error instead of only "the probe image did
  not build".
