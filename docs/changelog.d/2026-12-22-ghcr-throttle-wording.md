- **Image pulls in CI retry on ghcr.io's other rate-limit message.** *Validate
  configs* failed on an unrelated pull request because ghcr.io refused a pull
  with `retry-after: 972.27µs, allowed: 44000/minute` and no `toomanyrequests`,
  the one word the retries in `check_gosu_skip.sh` and
  `check_compose_health.py` looked for. Both now also retry on a `retry-after:`
  followed by `allowed: N/minute`, with the same pauses. A missing tag or a bad
  digest still fails on the first attempt, and both self-tests cover each case.
