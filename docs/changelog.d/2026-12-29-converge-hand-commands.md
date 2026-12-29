- **`converge.sh` now prints commands `smaug` can run.** When code was held or
  the stack frozen, it told the reader to run `make converge-release`,
  `converge-freeze` or `converge-unfreeze`, on every host. `smaug` has no
  `make`. For the media stack it now prints the `scripts/converge.sh` line that
  [`converge-the-host.md`](../runbooks/converge-the-host.md#when-code-is-held)
  gives. What it does on any host is unchanged.
