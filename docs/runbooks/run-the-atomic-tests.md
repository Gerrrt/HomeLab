# Runbook: Run the Atomic Red Team tests on the lab, and see what the SOC raised

**Target:** the lab domain's hosts that `atomics/catalogue.yaml` names (today
`carbuncle`, the member server `titan` and the primary domain controller
`bahamut`), run from `phoenix`; the alerts read on `odin`.

**Time:** about two minutes of tests, then a few minutes to read and record.

**You will need:** a shell on `phoenix` with `phoenix.env` exported, as for
`lab-domain.yml`, and a shell on `odin`.

This is
[ADR-0189](../adr/0189-run-pinned-atomic-red-team-tests-and-assert-what-the-soc-raised.md).
The rules:

- **Only the lab domain.** The tests run only on hosts in `ansible/`'s
  inventory, which holds the lab domain's six and nothing else.
- **Only what the plan checked.** The playbook runs the command lines
  `scripts/atomic_plan.py` makes from the vendored, sha256-pinned files. A
  hand-edited file or a test with prerequisites stops the plan, unless its
  catalogue entry says `prereqs: check`: then only the prerequisite's check
  runs on the host first, and a test whose check fails is recorded as not run
  ([ADR-0195](../adr/0195-let-an-atomic-test-run-its-prerequisite-check-but-never-the-fetch.md)).
- **No silence.** Nothing is silenced for a run: the alerts are what is being
  tested.

---

## 1. See what would run

```bash
cd ansible
ansible-playbook atomics.yml --check
```

It prints each host's tests by technique and name, and changes nothing.

## 2. Run them

```bash
ansible-playbook atomics.yml
```

Each test's commands run as `cmd.exe /c <line>` as the local Administrator,
then its cleanup, then a five-second gap. A command that fails is recorded in
the timeline, not fatal. `net ... /domain` as a local account may be refused
by the DC, and the process Sysmon sees is the same.

The last task prints where the timeline is, under `~/atomics-runs/`, and the
command for step 3.

**Check that cleanup ran.** The timeline marks `cleanup_failed` per test. If
any is `true`, remove by hand on the guest what the test left: on `carbuncle`,
the scheduled task `spawn`, the `Atomic Red Team` value under
`HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\Run` for Administrator, or the
local account `T1136.001_CMD`; on `titan`, the saved hive files `sam`,
`system` and `security` under Administrator's `%temp%`, and the three
`Enable*` values under
`HKCU\Software\Policies\Microsoft\Windows\PowerShell\*`; on `bahamut`, set
`UserAuthentication` back to `1` under
`HKLM\...\Terminal Server\WinStations\RDP-Tcp` to re-enable NLA.

## 3. Read the alerts on `odin`

Copy the timeline to `odin`. It holds hosts, rule ids and times, and no
secret. The play writes one timeline per host that ran tests
(`atomics-<host>-<stamp>.json`), so copy each and run the pipe once per
timeline. Then, from the repository's checkout:

```bash
docker exec soc-wazuh-manager cat /var/ossec/logs/alerts/alerts.json \
  | python3 scripts/assert_atomics.py atomics-carbuncle-<stamp>.json -
```

It prints one row per test: expected rules, the rules raised from that host
inside the test's window, and a verdict. It exits 1 if anything expected is
missing.

Run it the same day: `alerts.json` is the current day's file, and the manager
rotates it at midnight UTC. For a run that crossed midnight, pipe in the
rotated file as well.

## 4. Record it

Copy [`docs/exercises/TEMPLATE.md`](../exercises/TEMPLATE.md) to
`docs/exercises/YYYY-MM-DD-atomics.md`, paste the table under *Observed*, and
add the row to the exercises index. Each test's ATT&CK ID is in the table.
Describe the activity, not the payload: the table and the technique names are
enough.

A missed rule opens an issue. Before deciding the rule is wrong, check the
event reached the manager at all, in the Wazuh dashboard's archives or on the
guest's Sysmon log: a miss can be Sysmon's config, the agent, or the parent
process differing from the replay case.

## Adding a test

1. Pick one from upstream's `atomics/<T>/<T>.yaml` that runs built-in
   commands with `command_prompt` and has no `dependencies`, or whose only
   dependency is a `command_prompt` check for something Windows ships. For
   that one, add `prereqs: check` to its entry (ADR-0195).
2. Add its entry to `atomics/catalogue.yaml`, with what you think it should
   raise.
3. `scripts/vendor-atomics.sh <commit>` to vendor its file, at the same commit
   as the others or a newer one for all.
4. Add a replay case to `stacks/soc/wazuh/manager/tests/atomics.json`, tagged
   with the test's GUID, for each expected rule, and run
   `scripts/check_detection_config.sh`. If the rule you expected does not
   fire, the case says what does: that is the expectation to record.
