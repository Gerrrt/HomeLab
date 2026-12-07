- **Atomic Red Team tests on the lab domain, with the alerts they must raise.**
  `atomics/catalogue.yaml` names seven tests by GUID (domain accounts, admin
  groups, domain controllers, trusts, a scheduled task, a Run key, a local
  account) and the Wazuh rules each must raise on `carbuncle`. The technique
  files are vendored unmodified at one upstream commit by
  `scripts/vendor-atomics.sh`, whose `--check` runs in CI.
  `scripts/atomic_plan.py` turns them into plain command lines and refuses
  anything with prerequisites; `ansible/atomics.yml` runs them and records
  each test's window in the guest's clock; `scripts/assert_atomics.py` reads
  `alerts.json` on `odin` and prints expected against raised, per test.
  Every expected rule has a replay case in
  `stacks/soc/wazuh/manager/tests/atomics.json`, and the replay harness now
  takes Sysmon events. The replay showed most expectations are generic,
  level-3 stock rules, which the first exercise will put a number on.
  Control `DET-04`,
  [ADR-0189](../adr/0189-run-pinned-atomic-red-team-tests-and-assert-what-the-soc-raised.md),
  [run-the-atomic-tests.md](../runbooks/run-the-atomic-tests.md).
