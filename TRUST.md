# Trust

What this estate claims about itself, and where you can watch each claim
being proven. The repository is public; the house is not. So this page says
plainly which proofs anyone can see and which only the house can.

[![CI](https://github.com/Gerrrt/HomeLab/actions/workflows/ci.yml/badge.svg)](https://github.com/Gerrrt/HomeLab/actions/workflows/ci.yml)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/Gerrrt/HomeLab/badge)](https://scorecard.dev/viewer/?uri=github.com/Gerrrt/HomeLab)
[![OpenSSF Best Practices](https://www.bestpractices.dev/projects/17454/badge)](https://www.bestpractices.dev/projects/17454)

## How to read it

Every control is a row of [`controls/controls.yaml`](controls/controls.yaml)
([ADR-0154](docs/adr/0154-keep-a-controls-catalogue-joined-to-existing-evidence.md)),
which names the evidence that proves it. CI fails if a control names evidence
that does not exist, or if a scheduled job or workflow backs no control.
Where a control is proven decides what you can see:

- **Public, every merge.** A required check, run on every pull request by
  the workflow the table links. `main` takes nothing that failed it, and
  each workflow's runs are public. The CI badge above shows `ci.yml` alone.
- **Public, weekly.** A scheduled GitHub workflow. Its badge in the table is
  live, and its runs are public.
- **Inside the house.** A timer on a host, or a proof a person makes there.
  It reports `homelab_control_last_proven_timestamp_seconds` and
  `homelab_control_proven` to a Prometheus that is not reachable from
  outside, so this page cannot show its freshness, and does not pretend to.
  What it can show is that the job, its window and its alert are all in this
  repository.

A control is as public as its least public piece of evidence.

## The controls

<!-- BEGIN controls table: written by scripts/check_controls.py --write; edit controls/controls.yaml -->

| Control | Claim | Where it is proven |
| --- | --- | --- |
| ACC-01 | Every credential the estate holds is in one inventory that says where it is kept, what it grants and how it changes, and nothing is merged that adds a secret it does not name. | Public, every merge: [ci.yml](https://github.com/Gerrrt/HomeLab/actions/workflows/ci.yml) |
| CHG-02 | Nothing merges to main without passing lint, config validation, hardened boots, the secret scan and the close-keyword check. | Public, every merge: [ci.yml](https://github.com/Gerrrt/HomeLab/actions/workflows/ci.yml), [close-keywords.yml](https://github.com/Gerrrt/HomeLab/actions/workflows/close-keywords.yml) |
| CHG-03 | A pull request that changes a merge gate, Claude's rules, a secret or infrastructure that converges onto hosts merges only after the owner reads it and labels it human-read, and a later push takes the label off. | Public, every merge: [close-keywords.yml](https://github.com/Gerrrt/HomeLab/actions/workflows/close-keywords.yml) |
| CHG-04 | No pull request lowers the line coverage the Python self-tests reach under scripts/ below its recorded floor, file by file. | Public, every merge: [ci.yml](https://github.com/Gerrrt/HomeLab/actions/workflows/ci.yml) |
| DET-01 | Every Loki alert rule fires on its fixture lines and stays quiet on a near-miss, and Zeek writes the JA4 a replayed capture should produce. | Public, every merge: [ci.yml](https://github.com/Gerrrt/HomeLab/actions/workflows/ci.yml) |
| DET-02 | The decoy on the management segment is configured to answer on nine service ports, and its alert rule raises a critical alert naming the source on fixture lines for a bare connection to telnet, SSH or MySQL, or a login or request on any of the other six. | Public, every merge: [ci.yml](https://github.com/Gerrrt/HomeLab/actions/workflows/ci.yml) |
| DET-03 | A Kerberos ticket for the lab domain's honey account, or any sign-in or password tried as it, raises a level-12 Wazuh alert, proved on replayed events in the pinned manager. | Public, every merge: [ci.yml](https://github.com/Gerrrt/HomeLab/actions/workflows/ci.yml) |
| DET-04 | Each Atomic Red Team test the lab runs is vendored unmodified and sha256-pinned, and every Wazuh rule it is expected to raise fires on replayed copies of its events in the pinned manager. | Public, every merge: [ci.yml](https://github.com/Gerrrt/HomeLab/actions/workflows/ci.yml) |
| SUP-04 | Every pinned image whose publisher signs it with Sigstore was signed by the publisher's own release workflow. | Public, every merge: [ci.yml](https://github.com/Gerrrt/HomeLab/actions/workflows/ci.yml) |
| DOC-01 | One area of the repository is pruned of stale and duplicate text every week. | Public, weekly: [![weekly-audit.yml](https://github.com/Gerrrt/HomeLab/actions/workflows/weekly-audit.yml/badge.svg)](https://github.com/Gerrrt/HomeLab/actions/workflows/weekly-audit.yml) |
| INV-03 | Every documented OS and firmware release line that has a public lifecycle is read against its end of life every week. | Public, weekly: [![eol-watch.yml](https://github.com/Gerrrt/HomeLab/actions/workflows/eol-watch.yml/badge.svg)](https://github.com/Gerrrt/HomeLab/actions/workflows/eol-watch.yml) |
| SUP-01 | Pinned image digests and the live ruleset on main are checked for drift every week. | Public, weekly: [![digests.yml](https://github.com/Gerrrt/HomeLab/actions/workflows/digests.yml/badge.svg)](https://github.com/Gerrrt/HomeLab/actions/workflows/digests.yml) |
| SUP-02 | The repository's supply-chain practice is scored against OpenSSF Scorecard every week. | Public, weekly: [![scorecard.yml](https://github.com/Gerrrt/HomeLab/actions/workflows/scorecard.yml/badge.svg)](https://github.com/Gerrrt/HomeLab/actions/workflows/scorecard.yml) |
| SUP-03 | The household wiki's pinned release is checked against upstream advisories every week. | Public, weekly: [![wiki-watch.yml](https://github.com/Gerrrt/HomeLab/actions/workflows/wiki-watch.yml/badge.svg)](https://github.com/Gerrrt/HomeLab/actions/workflows/wiki-watch.yml) |
| VUL-03 | Every pinned image is scanned for known vulnerabilities every week. | Public, weekly: [![cve-scan.yml](https://github.com/Gerrrt/HomeLab/actions/workflows/cve-scan.yml/badge.svg)](https://github.com/Gerrrt/HomeLab/actions/workflows/cve-scan.yml) |
| AUD-01 | Every scheduled workflow is watched, so an audit that stopped running is noticed. | Inside the house: its freshness in Prometheus |
| BKP-01 | The estate's Docker volumes are archived every week. | Inside the house: its freshness in Prometheus |
| BKP-02 | The media tier's state on the NAS is archived and verified every week. | Inside the house: its freshness in Prometheus |
| BKP-03 | The household wiki is backed up every day. | Inside the house: its freshness in Prometheus |
| BKP-04 | The firewall's and the switch's configurations are exported, encrypted and copied off-host every day. | Inside the house: its freshness in Prometheus |
| BKP-05 | The sensitive tier's volumes and the photo library are backed up every night. | Inside the house: its freshness in Prometheus |
| BKP-06 | Every backup set is re-read and verified after it is written. | Inside the house: its freshness in Prometheus |
| BKP-07 | An offsite copy of the backups is made at least every 90 days. | Inside the house: its freshness in Prometheus |
| BKP-08 | The newest volume set is restored into scratch volumes and proved to hold data from before it was taken, by a person, monthly: RestoreDrillMissed fires 36 days after the last drill that passed, and the control counts as proven for 70. | Inside the house: its freshness in Prometheus |
| CFG-01 | Grafana's dashboards are the ones in the repository. | Inside the house: its freshness in Prometheus |
| CFG-02 | Every firewall claim in docs/firewall-claims.yaml holds on the live firewall. | Inside the house: its freshness in Prometheus |
| CFG-03 | Every running container holds the ports and networks it was created with. | Inside the house: its freshness in Prometheus |
| CFG-04 | The live ruleset is read every 15 minutes for rules written in pfSense's UI that a rule above makes unreachable, which PfRuleShadowed names, and every rule's matches are counted, so one unused for a month is seen. | Inside the house: its freshness in Prometheus |
| CHG-01 | The monitoring host and trinity each run main as signed by GitHub and passed by CI, within hours of the merge. | Inside the house: its freshness in Prometheus |
| HW-01 | SMART health of the monitoring host's, the firewall's and trinity's disks is read every day. | Inside the house: its freshness in Prometheus |
| INV-01 | The documented OS versions are checked against what the hosts report every week. | Inside the house: its freshness in Prometheus |
| INV-02 | Every device the firewall sees outside a DHCP pool is in network.md, on the hardware network.md names. | Inside the house: its freshness in Prometheus |
| KEY-01 | The certificate authority's key backup is proven restorable at least every 90 days. | Inside the house: its freshness in Prometheus |
| LOG-01 | No log alert rule is blind to a host whose logs it should match. | Inside the house: its freshness in Prometheus |
| MON-01 | Every SNMP device answers to its credential every week, a community or an SNMPv3 user. | Inside the house: its freshness in Prometheus |
| MON-02 | The firewall's uplinks, the DDNS record, the UPS and certificate expiry are read every 15 minutes. | Inside the house: its freshness in Prometheus |
| MON-03 | Every Alertmanager silence is visible with its start and end. | Inside the house: its freshness in Prometheus |
| REC-01 | The lab domain is rebuilt from the repository alone, timed, at least once a quarter, and the run is recorded in the Phoenix drill runbook. | Inside the house: its freshness in Prometheus |
| VUL-01 | Pending package updates and required reboots are measured every day on the monitoring host and the firewall. | Inside the house: its freshness in Prometheus |

39 controls: 9 proven on every merge, 6 by a public weekly workflow, 24 inside the house.

<!-- END controls table -->

## What is not claimed

- **Known exposure and accepted residuals** are in
  [`docs/security.md`](docs/security.md#known-exposure), each with its status.
- **Jobs that prove nothing**, and why, are at the foot of
  [`docs/controls.md`](docs/controls.md#not-controls).
- **What this repository withholds** on purpose, such as full MAC addresses
  and the WAN address, is set by
  [`docs/security.md`](docs/security.md#what-this-repository-deliberately-does-not-publish).
  A control's evidence may live on a host for that reason.

## Check it yourself

From a clone, with nothing but Python and PyYAML:

```bash
python3 scripts/check_controls.py
```

That run fails if any control here names evidence that does not exist, and
if this page's table no longer matches the catalogue.
