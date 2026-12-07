# ADR-0189: Run pinned Atomic Red Team tests on the lab, and assert what the SOC raised

**Status:** Accepted · 2026-12

## Context

The detections are now proved on replayed events: the Loki rules since
[ADR-0155](0155-prove-detections-by-replay.md), the honey-account Wazuh rules
since [ADR-0188](0188-plant-a-honey-account-in-the-lab-domain.md). A replayed
event proves a rule against the fields someone *thought* an attack produces.
It does not prove the attack produces them, that the agent ships them, or that
the stock Wazuh rules, which do most of the work on the endpoints, see the
things an intruder does first.

Exercises in `docs/exercises/` were meant to close that gap, and none against
the lab domain has been recorded, partly because each would start from a blank
page: what to run, what to expect, how to tell afterwards which alert came
from which step.

Atomic Red Team is Red Canary's library of small, single-technique tests,
each a YAML entry keyed by ATT&CK ID with a command, a cleanup and a stable
GUID. It is MIT-licensed, maintained, and the usual vocabulary for "run
technique X and see whether you notice".

## Decision

**`atomics/catalogue.yaml` names seven Atomic Red Team tests by GUID and the
Wazuh rules each must raise on `carbuncle`. The technique files are vendored
unmodified at one upstream commit. `ansible/atomics.yml` runs the tests and
records when each ran; `scripts/assert_atomics.py` reads the manager's alerts
on `odin` and says, per test, whether every expected rule fired. CI proves
each expected rule against a replayed copy of the test's events.**

- **Vendored, not fetched at run time.** `scripts/vendor-atomics.sh` copies
  each technique file the catalogue names, and upstream's licence, from one
  commit into `atomics/vendor/`, with a `NOTICE` and a `VENDORED` that records
  the commit and each file's sha256. `--check` re-fetches that commit and
  diffs, in CI beside the ja4 and Sysmon checks. A change to what runs on a
  lab endpoint as its administrator is a reviewed diff, the reasoning of
  [ADR-0080](0080-record-the-lab-domain-with-sysmon-and-capture-on-demand-with-pktmon.md) for the Sysmon config.
- **The seven** are the first things an intruder on a domain endpoint does:
  domain accounts (T1087.002), privileged groups (T1069.002), domain
  controllers (T1018), trusts (T1482), a scheduled task (T1053.005), a Run key
  (T1547.001) and a local account (T1136.001). Each runs built-in Windows
  commands only: nothing is downloaded and nothing Defender should stop. The
  three that change anything have upstream's own cleanup.
- **`scripts/atomic_plan.py` is the only reader of upstream's YAML.** It finds
  each GUID, refuses a test that is not for Windows, that has prerequisites
  (they download or install), whose executor is not `command_prompt`, or that
  leaves an input unfilled, and checks each file's sha256 against `VENDORED`.
  It hands the playbook plain command lines, so the playbook interprets
  nothing.
- **Random where upstream's default is public.** An input set to `@random` in
  the catalogue gets a fresh value at plan time that is never written down,
  and the playbook hides that step's output. T1136.001's password is one: the
  account it makes is real for as long as the test runs.
- **Each command runs as `cmd.exe /c <line>`**, which is what stock rule 92032
  looks for in the parent command line. The rules expected are the ones the
  pinned manager raised on replayed copies of each test's events, recorded in
  `stacks/soc/wazuh/manager/tests/atomics.json`, and several are generic:
  92036 says "net.exe was run from a shell", not "the domain's admins were
  listed". The catalogue says so beside each, and the gap is the point of
  recording it.
- **Windows in the guest's clock.** The playbook reads the guest's UTC time
  before a test's first command and after its last, and waits five seconds
  between tests. `assert_atomics.py` counts an alert for a test only when it
  is from that host and its event time (`win.system.systemTime`) is inside
  that window, so cleanup and delivery delay cannot be credited to the wrong
  test. It prints a Markdown table for the exercise record and exits 1 on a
  miss.
- **The check in CI.** `atomic_plan.py --check`, in
  `check_detection_config.sh`, fails unless every expected rule has a replay
  case tagged with the test's GUID, and a case for a test the catalogue does
  not run fails too. The cases replay with the others through
  `scripts/wazuh_rule_cases.py`, which now takes Sysmon events as well as the
  Security log's.
- **In the controls catalogue** this is `DET-04`.

## Consequences

- An exercise against the lab domain is one playbook run and one pipe on
  `odin`, and its record starts from a table of expected against seen.
- What CI proves is the rules on the events; what proves the events is the
  first run on the lab, recorded in `docs/exercises/`. Until then the
  expectations are the replay's, and the first run may well find that Sysmon,
  the agent or the run's own parent process differs from what was assumed.
- The stock rules carry most of the expectations, so a Wazuh upgrade that
  renumbers or narrows one fails the replay in the Dependabot PR that bumps
  the manager, before it reaches `odin`.
- Most expectations are level 3 and generic. That is a finding about the
  detection, not about this design: a local rule naming the domain-discovery
  commands, or auditing Other Object Access for 4698 on the endpoints, are
  follow-ups the first exercise will price.
- The vendored files hold every test for each technique, not only the seven
  chosen, because they are kept byte for byte. Only the GUIDs in the catalogue
  run, and only through the plan's checks.
- A new test is a catalogue entry, a re-vendor and a replay case, in one PR.

## Alternatives considered

- **Invoke-AtomicRedTeam on the endpoint.** Upstream's PowerShell runner, and
  the common way to run these. It would put a module and the whole atomics
  tree on the guest, fetch prerequisites at run time, and leave the record of
  what ran in the guest. Plain command lines from a checked plan keep what
  runs reviewable and the record on the controller.
- **Fetch the atomics at run time from upstream's master.** Simpler, and what
  runs would change without a diff.
- **Caldera or another adversary-emulation platform.** A server, agents and a
  planner, for seven commands. Worth it when the lab wants chained operations;
  the catalogue's GUIDs carry over.
- **Assert on alert arrival time instead of event time.** The manager's
  timestamp moves with agent buffering, and a cleanup's alert could land in
  the next test's window.
