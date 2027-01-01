# Exercises

One file per purple-team exercise against the lab domain: what was run,
what the estate was expected to see, what it actually saw, and what changed
because of it. The point is the gap between *expected* and *observed*. An
exercise that finds no gap is still worth a file, because it proves a
detection works on a date.

## The rules

- **One exercise, one file**, named `YYYY-MM-DD-short-name.md`, copied from
  [`TEMPLATE.md`](TEMPLATE.md).
- **An exercise file is a record.** Like [`changelog.md`](../changelog.md), it
  is never rewritten after the day. A re-run is a new file that links the
  earlier one, so the history shows a detection being fixed, not just the end
  state.
- **Every technique carries its MITRE ATT&CK ID**, so exercises can be searched
  by technique and coverage can be counted.
- **Only inside the lab.** Every target is on the lab domain or the range
  ([ADR-0007](../adr/0007-defensive-estate-and-offensive-range.md),
  [ADR-0014](../adr/0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md)).
  Nothing here is run against the household tiers or anything outside the
  house.
- **Describe the activity, not the payload.** Name the technique and the tool
  and say what was done. No working exploit code, no captured credentials or
  hashes, no tokens. This repository is public, and
  [`security.md`](../security.md#what-this-repository-deliberately-does-not-publish)
  applies here as everywhere.
- **A missed or weak detection opens an issue.** The issue is the follow-up;
  the exercise file links it.

## Recovery drills

A restore drill is an exercise too, and it follows the same rules with two
differences. It runs where the data lives, not on the lab domain, and touches
only scratch copies. Its techniques are the impacts it rehearses recovery from
(T1485, T1486, T1490), and the checks it runs are its expected detections.

## Game days

A game day is an exercise too
([ADR-0200](../adr/0200-run-a-quarterly-game-day-against-the-pages-and-their-runbooks.md)).
It breaks one thing on the monitoring or household hosts from
[`gamedays/catalogue.yaml`](../../gamedays/catalogue.yaml), and what it
scores is the page reaching a phone and the runbook getting the responder
back, each against a budget in minutes. Its file is named
`YYYY-MM-DD-gameday-gd-NN.md`, and its results table is what
`scripts/gameday.py report` prints from the run's timed record
([`run-a-game-day.md`](../runbooks/run-a-game-day.md)). It has no ATT&CK
technique; the Techniques column names the scenario instead.

## Where the evidence comes from

| Source | Lives on | What it sees |
| --- | --- | --- |
| Wazuh | `odin` ([`stacks/soc`](../../stacks/soc)) | Agent alerts from the domain's hosts, Sysmon included |
| Velociraptor | `odin` ([`stacks/soc`](../../stacks/soc)) | Endpoint state, collected on demand |
| Zeek | `fenrir` ([`stacks/sensor`](../../stacks/sensor)) | Network metadata from the mirrored lab bridge |
| Suricata | `morpheus` | Alerts at the firewall, the chokepoint ([ADR-0006](../adr/0006-detect-at-the-chokepoint.md)) |
| Loki and Grafana | `alexander` ([`stacks/lab`](../../stacks/lab)) | The lab's logs, searchable by time window |

## Index

Newest first. Add a row with each new file.

| Date | Exercise | Techniques | Result |
| --- | --- | --- | --- |
| 2027-01-01 | [LAPS and gMSA over-read, the first live run of the 4662 read rules](2027-01-01-laps-gmsa-read.md) | T1555 | Both read rules fired live on Wazuh 5.0, each naming the over-privileged reader and each carve-out quiet: 100129 (`svc-helpdesk` read CARBUNCLE's LAPS-managed admin password, `Administrator` quiet) and 100130 (`svc-deploy` read `gmsa-task`'s managed password, `RAMUH$` quiet). First lab confirmation of both, previously replay-only, and the first exercise of the read-audit path. Closes #2412 |
| 2027-01-01 | [First game day, GD-03: the prober stopped on purpose](2027-01-01-gameday-gd-03.md) | None: game day GD-03 | Both budgets met: paged about 5 minutes after the stop, resolved about 5 minutes after the page. The runbooks did not say what to type, fixed with this record |
| 2027-01-01 | [Kerberoast re-run — the two accepted gaps closed, and 100103 checked on 5.0](2027-01-01-kerberoast-rerun.md) | T1558.003; T1078.002 | All three target rules fired live on Wazuh 5.0, within 4–7 s: 100103 (SPN added), 100123 (a roast scoped to `svc-sql` as `acooper`, with 100120 correctly quiet) and 100133 (signing in as the cracked `svc-sql` from `ragnarok`). The roast ticket was AES256, not the RC4 of the original run. Closes #2324; the two gaps 2026-12-15 accepted are both detected now |
| 2026-12-31 | [All ten Atomic Red Team tests, the first run on Wazuh 5.0](2026-12-31-atomics.md) | T1003.002, T1112, T1087.002, T1069.002, T1018, T1482, T1053.005, T1547.001, T1136.001, T1021.001 | 10 of 10 tests raised every expected finding, in 0.8 to 9.6 seconds. The script first called two of them missed, a naming mismatch fixed with this record |
| 2026-12-29 | [NTLM relay into titan on shipped SMB-signing defaults](2026-12-29-ntlm-relay.md) | T1187; T1557; T1003.002; T1021.002 | `titan` relayable on its shipped `RequireSecuritySignature=False` (no weakness tag by design, ADR-0029). Both landings driven: a coerced `BAHAMUT$` read the Finance decoy (user session), and a forced-NTLM `AD\Administrator` dumped the SAM (admin session) — bearing out ADR-0142. No Wazuh alert: the 4624 landing matches no rule above level 0 (100121 is honey-scoped to `svc-veeam`), so it is absent from the alerts index — member-side relay detection is a gap (#2433). Zeek on `fenrir` caught the whole relay, down to the SAM-dump scratch file, but its traffic logs are not shipped to the SOC's Loki — a telemetry-visibility gap found this run. Suricata blind by design |
| 2026-12-28 | [Unconstrained delegation on RAMUH, end to end to DCSync](2026-12-28-ucd.md) | T1087.002; T1098; T1187; T1558; T1550.003; T1003.006 | Full chain to a `krbtgt` DCSync proven despite Credential Guard (the machine-key relay path never touched LSASS). Enable caught by 100101 (first lab confirmation); the entire use path is a detection gap — 100106 negates DC-account DCSync and 100124 covers only constrained S4U, so the non-DC `DRSGetNCChanges` that Zeek recorded raised no alert. Fix is a non-DC-source replication rule (follow-up) |
| 2026-12-27 | [Kerberos-only constrained delegation, refused at S4U2Proxy](2026-12-27-kerberos-only-cd-s4u2proxy-refused.md) | T1558 (not detected) | S4U2Self was granted but S4U2Proxy was refused with `KDC_ERR_BADOPTION` — classic Kerberos-only CD (no `TRUSTED_TO_AUTH_FOR_DELEGATION`) mints a non-forwardable ticket the KDC will not forward, so the use rule 100124 had no granted S4U2Proxy to match. Zeek on `fenrir` (queried through the `alexander` Loki) captured the whole S4U exchange including the error, so the technique is marked *(not detected)*, not unseen; Suricata blind by design (the intra-VLAN chokepoint boundary). No Wazuh alert was read, 100102 at enable included: the manager was mid 5.x cutover. The re-run is [#2569](https://github.com/Gerrrt/HomeLab/issues/2569). Rolled back clean; no detection gap to fix (the refusal is the design) |
| 2026-12-23 | [Resource-based constrained delegation, write to SAM in one hop](2026-12-23-rbcd.md) | T1087.002; T1550.003; T1003.002 | 100104 (attribute write) and 100124 (S4U2Proxy) both fired — first lab confirmation of 100124; the BloodHound `AllowedToAct` edge appeared and cleared on teardown; Zeek saw the S4U chain and SMB read on fenrir, Suricata blind by design (the intra-VLAN chokepoint boundary); no issue opened |
| 2026-12-23 | [DCSync from a non-DC account, and the chokepoint it never crosses](2026-12-23-dcsync.md) | T1003.006; T1078.002 | 100105 (grant) and 100106 (replication) both fired — first lab confirmation of 100106; Zeek saw the DRSUAPI flow on fenrir, Suricata blind by design (the intra-VLAN chokepoint boundary), no issue opened |
| 2026-12-23 | [RC4-downgrade Kerberoast and the refused-ticket gap](2026-12-23-rc4-kerberoast-refusal.md) | T1558.003 | 100123 fired on the granted AES tickets for svc-sql and svc-rbcd (first lab confirmation); the refused RC4 run named no account, so rule 100131 was added to catch it |
| 2026-12-23 | [AS-REP roasting the lab domain](2026-12-23-asreproast.md) | T1558.004; T1078.002; T1110.002 (not detected) | All three phases detected: 100100 (config), 100122 (the roast, first lab confirmation) and 92652 (the reuse); Zeek corroborated both on fenrir. The run sheet's predicted gaps were already covered by 100122 |
| 2026-12-15 | [Kerberoasting the lab domain, with the AES-only premise under test](2026-12-15-kerberoast.md) | T1558.003; T1110.002, T1078.002 (not detected) | Chain proven and Wazuh 100120 fired; the lab was issuing RC4, now enforced AES-only (ADR-0218) |
| 2026-12-08 | [Atomic Red Team re-run, with T1482 on nltest](2026-12-08-atomics-rerun-nltest.md) | T1087.002, T1069.002, T1018, T1482, T1053.005, T1547.001, T1136.001 | 7 of 7 tests raised every expected alert |
| 2026-12-07 | [First Atomic Red Team run on carbuncle](2026-12-07-first-atomics-run.md) | T1087.002, T1069.002, T1018, T1053.005, T1547.001, T1136.001 | 6 of 7 tests raised every expected alert; the seventh did not run (#2160) |
| 2026-12-07 | [BloodHound baseline with every weakness tag off](2026-12-07-bloodhound-all-tags-off-baseline.md) | None scored: a graph assertion, no detection examined (the collection's IDs are in the record) | All checks passed after narrowing the path query |
| 2026-12-04 | [First restore drill of the observability volume set](2026-12-04-first-restore-drill.md) | T1485, T1486, T1490 (recovery) | All checks passed |
