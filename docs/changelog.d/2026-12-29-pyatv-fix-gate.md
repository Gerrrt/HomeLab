- **`pyatv_scan_guard` now waits on the upstream bug, not on one pull
  request.** Its retirement
  ([#1393](https://github.com/Gerrrt/HomeLab/issues/1393)) was gated on
  postlund/pyatv#2930, which was closed unmerged on 2026-12-01. The bug,
  postlund/pyatv#2929, is still open, so the roadmap, the runbook table and
  the package's comment name that instead. Checked on `trinity` on
  2026-12-29, under Home Assistant 2026.12.4: `firebase_messaging` is 0.4.5 and `pyatv`
  0.18.0, the versions the two patches are written for, and neither guard
  logged a mismatch at any of the six starts in the container's log. Ring
  events were still arriving. The pyatv patch has nothing to act on until the
  HomePods are added
  ([#1226](https://github.com/Gerrrt/HomeLab/issues/1226)).
