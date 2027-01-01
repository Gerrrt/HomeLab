# Runbook: Run the Atomic Red Team tests on the lab, and see what the SOC raised

**Target:** the lab domain's hosts that `atomics/catalogue.yaml` names (today
`carbuncle`, the member server `titan` and the primary domain controller
`bahamut`), run from `phoenix`; the findings read on `odin`.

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

## 3. Read the findings on `odin`

Copy the timeline to `odin`. It holds hosts, rule names and times, and no
secret. The play writes one timeline per host that ran tests
(`atomics-<host>-<stamp>.json`), so copy each and run the check once per
timeline. Then, from the repository's checkout:

```zsh
python3 scripts/assert_atomics.py atomics-carbuncle-<stamp>.json
```

It reads the Wazuh 5.0 indexer's findings itself, through `docker exec` into
`soc-wazuh-indexer` with the admin certificate, from the run's first start to
an hour after its last end. It prints one row per test: expected rules, the
rules raised from that host inside the test's window, and a verdict. It exits
1 if anything expected is missing. Ours are named by their `sigma_id`
(`homelab-...`), stock rules as `<integration>/<rule id>`. A finding can name
another integration than the rule's own (`windows` for a `windows-sysmon`
rule), so a stock rule is matched by its id.

Findings stay in the indexer's data streams, so the check can be run any day
after the run, not only the same one.

## 4. Record it

Copy [`docs/exercises/TEMPLATE.md`](../exercises/TEMPLATE.md) to
`docs/exercises/YYYY-MM-DD-atomics.md`, paste the table under *Observed*, and
add the row to the exercises index. Each test's ATT&CK ID is in the table.
Describe the activity, not the payload: the table and the technique names are
enough.

A missed rule opens an issue. Before deciding the rule is wrong, check the
event reached the manager at all, in the Wazuh dashboard's events
(`wazuh-events-v5-*`) or on the guest's Sysmon log: a miss can be Sysmon's
config, the agent, or the event differing from the replay case.

## 5. Save it for the watch room

The kingdom map's watch room can play the run back
([ADR-0237](../adr/0237-play-finished-attack-runs-back-on-the-kingdom-map.md)).
On `odin`, give the command every timeline of the run at once, and a file to
write:

```zsh
python3 scripts/assert_atomics.py --save-replay ~/replay.json atomics-carbuncle-<stamp>.json atomics-titan-<stamp>.json atomics-bahamut-<stamp>.json
```

It prints the same table for the whole run and writes `~/replay.json`: each
test, its window, and the alert behind each expected rule. The file holds host,
test and rule names and times, and no address or secret.

In the pull request that records the exercise, add it to the top of `runs` in
`stacks/sensitive/kingdom/replays.json`. Give it an `about`, a `record` (the
exercise's path), and a `why` for each move in plain words. If a move was
missed, add a `gap` with its issue. `node scripts/test_kingdom.mjs` says what is
left out, and fails if the record does not name an alert the replay shows.

To fill the three screens beside the map, give every move a `screen`
([ADR-0243](../adr/0243-show-a-runs-commands-and-network-records-in-the-watch-room.md)):

- `ran`: each command, the machine it ran `on`, and what it `means` in one
  plain sentence. `python3 scripts/atomic_plan.py plan` prints the commands.
  Leave out any test marked `secret` and say so in `note`.
- `wire`: what Zeek recorded during the move, from
  `/srv/sensor-data/zeek/archive/` on `fenrir`. Write machine names in place of
  addresses, and leave out traffic that is not the move's.

Read every line before you commit it: this repository is public.

## Adding a test

1. Pick one from upstream's `atomics/<T>/<T>.yaml` that runs built-in
   commands with `command_prompt` and has no `dependencies`, or whose only
   dependency is a `command_prompt` check for something Windows ships. For
   that one, add `prereqs: check` to its entry (ADR-0195).
2. Add its entry to `atomics/catalogue.yaml`, with what you think it should
   raise.
3. `scripts/vendor-atomics.sh <commit>` to vendor its file, at the same commit
   as the others or a newer one for all.
4. Add a replay case to `stacks/soc/wazuh/ruleset/tests/atomics.json`, tagged
   with the test's GUID, for each expected rule.
5. Run `scripts/attack_layer.py` to rewrite `docs/attack/`, and commit it with
   the rest. The test is evidence in the ATT&CK coverage map, and the next step
   fails on a stale one.
6. Run `scripts/check_detection_config.sh`. If the rule you expected does not
   fire, the case says what does: that is the expectation to record. Then
   repeat step 5.
