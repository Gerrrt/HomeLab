- **CI's vendored-file downloads retry a brief upstream error.** On 2026-12-27
  one HTTP 503 from GitHub, on one Atomic Red Team file, failed *Validate
  configs* on `main`. Converge refuses a commit whose CI failed, so
  `converge-sensitive` on trinity failed 8 times in a row, until 00:28 PST the
  next day. `vendor-atomics.sh`, `vendor-ja4.sh` and `vendor-sysmon-config.sh`
  now pass `--retry 3` to curl. It retries timeouts, 408, 429 and 5xx answers,
  not a 404, so a file that is gone upstream still fails at once.
