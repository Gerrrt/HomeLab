- **A false stale mount froze `trinity`'s sensitive stack, and the check
  that raised it is fixed.** At 03:42 UTC on 2026-12-02, just after
  `trinity` moved to `America/Los_Angeles`
  ([ADR-0167](../adr/0167-keep-trinity-on-house-time.md)), a converge
  `make up` recreated `immich-server` and then failed:
  `check_mounted_config.py` reported its `/etc/localtime` mount still stale
  after the recreate, so converge froze the stack
  ([ADR-0164](../adr/0164-freeze-a-stack-after-a-failed-deploy.md)) and
  applied nothing for about 37 hours. The mount was correct. In the image
  `/etc/localtime` is an absolute symlink to `Etc/UTC`, and the checker read
  it through `/proc/1/root`, where the kernel resolves an absolute link
  against the reader's root. So it compared the host's Los Angeles zone with
  the helper image's own UTC file. While the host was on UTC the two
  happened to match. The checker now follows the link inside the
  container's root, and its self-test mounts over a symlinked
  `/etc/localtime` to prove it. `DeployFrozen` stays until a person runs
  `make converge-unfreeze STACK=sensitive` on `trinity` with this fix on
  `main`.
