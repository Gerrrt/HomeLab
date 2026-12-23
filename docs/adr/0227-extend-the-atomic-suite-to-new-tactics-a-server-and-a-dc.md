# ADR-0227: Extend the atomic suite to new tactics, a server and a DC, with specific rules

**Status:** Accepted · 2026-12 · extends
[ADR-0189](0189-run-pinned-atomic-red-team-tests-and-assert-what-the-soc-raised.md)
and [ADR-0195](0195-let-an-atomic-test-run-its-prerequisite-check-but-never-the-fetch.md)

> **Renumbered to 0227 on 2026-12-23.** This landed as ADR-0225 in #2420,
> which was cut before #2409 and #2419 took 0225 and 0226 on `main` for the
> weekly mutation score and the red-team ordering. #2420's checks had passed
> before those merged, so nothing stopped it. `scripts/check_docs.py` would
> catch it on `main`, and its rule, that the one that lands last renumbers,
> moves this one. The decision is untouched. Text that predates the renumber,
> including #2420's own early commits and description, calls it 0225.

## Context

[ADR-0189](0189-run-pinned-atomic-red-team-tests-and-assert-what-the-soc-raised.md)
runs seven pinned Atomic Red Team tests, all on `carbuncle`, all **discovery**
or **persistence**, and each expecting a mostly-generic stock Wazuh rule
(92032/92036) with a `note` that says so. ADR-0189 itself named the gap: "a
local rule naming the domain-discovery commands … are follow-ups the first
exercise will price", and the two exercise records repeat that 92036 says
"net was run", not what was listed.

Two things were missing. First, whole ATT&CK tactics the SOC had never been
exercised against end to end: **credential access**, **lateral movement** and
**defence evasion**. Second, the suite only ever touched an endpoint, though
`ansible/roles/sysmon` installs Sysmon and the Wazuh agent on all six lab
hosts, so a member server and a domain controller were reachable the whole
time.

## Decision

**Add three tests to `atomics/catalogue.yaml`, one per new tactic, on a server
and a domain controller, each expecting a rule this lab wrote because the
stock set has none.**

| Tactic | Technique / GUID | Built-in `reg.exe` test | Host | Rule |
| --- | --- | --- | --- | --- |
| Credential access | T1003.002 `5c2571d0…` | save the SAM/SYSTEM/SECURITY hives | `titan` (member server) | `100126` |
| Defence evasion | T1112 `95b25212…` | turn off PowerShell logging | `titan` | `100127` |
| Lateral movement | T1021.001 `01d1c6c0…` | disable RDP Network Level Authentication | `bahamut` (primary DC) | `100128` |

- **Two on the server, one on the DC**, covering all three tactics. Each runs
  built-in `reg.exe` through `command_prompt`, declares no dependencies, and
  undoes itself in cleanup (deletes the saved hives / the logging values; sets
  `UserAuthentication` back to `1`). As with the existing `net … /domain`
  entries, a save of `HKLM\sam` as a local account may be refused, but the
  process still runs and Sysmon's event 1 is the signal.
- **Specific rules, authored where the stock set is generic.** The catalogue's
  `expect` is a numeric 4.x rule id, so the three new detections are rules
  `100126`–`100128` in `stacks/soc/wazuh/manager/rules/local_rules.xml`, each a
  child of the `windows` group — not a named stock parent, for the reason
  100120–100125 give — pinned by channel and event id and made specific by the
  `reg.exe` image and the command line. This is the pattern the repository
  already uses for the honey account and, in 5.0 Sigma, for the
  domain-discovery commands.
- **Mirrored to Wazuh 5.0.** `stacks/scratch` ([ADR-0219](0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md))
  gains the same three as Sigma rules (`homelab-reg-save-hive`,
  `homelab-powershell-logging-disabled`, `homelab-rdp-nla-disabled`) with
  their replay cases, so a scratch investigation raises what `odin` would.
- **The pinned commit is unchanged.** The three technique files vendor at the
  same `redcanaryco/atomic-red-team` commit as the existing seven, so those
  seven are byte-identical. `T1562.*` and `T1070.001` are absent at that
  commit, which is why defence evasion is T1112's Modify Registry test.
- **CI proves firing, the first run prices it.** As in ADR-0189, each expected
  rule has a replay case tagged with the test's GUID
  (`stacks/soc/wazuh/manager/tests/atomics.json` for 4.x,
  `stacks/scratch/wazuh/ruleset/tests/atomics.json` for 5.0), so
  `scripts/wazuh_rule_cases.py` and `scripts/wazuh5_ruleset.py` prove the rule
  fires on the event the test produces. The recorded expectation starts as the
  replay's; the first live run on the server and the DC prices the true one.
- **Still `DET-04`.** The control in `docs/controls.md` is tactic- and
  host-agnostic, so it is unchanged; the suite it describes is larger.

## Consequences

- The SOC is now exercised against five tactics, not two, and on a server and
  a domain controller, not only an endpoint. Adding a host is a catalogue
  entry: `ansible/atomics.yml` already runs across the whole domain and takes
  each host's steps from the catalogue.
- Three detections that name a behaviour — a credential hive save, logging
  turned off, RDP NLA disabled — rather than "a process ran". Each is a child
  of the `windows` group, so a Wazuh upgrade that changes how a Sysmon event-1
  event is grouped would surface in the Dependabot PR's replay before `odin`.
- The DC test weakens RDP (NLA off) for the length of the run and restores it
  in cleanup; the runbook lists the manual restore if cleanup is marked
  failed.
- No exercise record yet: one is written after the first live run, per
  ADR-0189.

## Alternatives considered

- **Reuse the best generic stock rule**, as the first seven do, and leave the
  specific detection to 5.0's Sigma only. It keeps the catalogue honest about
  the gap but adds no detection and leaves the 4.x SOC blind to the behaviour.
- **A destructive defence-evasion test** (clear the Security log, T1070.001),
  the classic with a specific stock detection (event 1102). It cannot be
  undone and would destroy the host's own audit trail — worse on a DC — so a
  reversible registry test was chosen, and the technique is absent at the
  pinned commit anyway.
- **Run the lateral-movement test from the endpoint against the DC** (`net use`
  to an admin share) instead of on the DC. It depends on reachability and
  credentials and raises only the generic `net` rule; disabling NLA on the DC
  itself is self-contained, reversible and specifically detected.
