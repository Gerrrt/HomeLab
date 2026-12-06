# ADR-0190: Write the ATT&CK coverage map from the rules, scored by what proves each one

**Status:** Accepted · 2026-12

## Context

"Which ATT&CK techniques would this estate notice?" had no answer short of
reading every rule file. The Wazuh rules in `local_rules.xml` carry
`<mitre><id>` tags, and nothing gathers them. The Loki security rules carry
none, though most plainly detect one technique. The exercises index lists
techniques by ID and is read by nobody but its author.

An ATT&CK Navigator layer is the usual answer: a JSON file the Navigator
draws as the ATT&CK matrix, one coloured cell per technique. A layer drawn by
hand is a claim nobody keeps true. It is written once, the rules change, and
the colours go on saying what the rules used to do. That is the drift
`gen_docs.py` exists to stop for the READMEs' tables.

There is also more than one kind of "covered". A rule can name a technique
and never have fired. It can fire on a replayed event in CI
([ADR-0155](0155-prove-detections-by-replay.md),
[ADR-0188](0188-plant-a-honey-account-in-the-lab-domain.md)). Or a recorded
exercise can show it seen on the lab. A map that colours all three the same
overstates the first.

## Decision

**`scripts/attack_layer.py` writes `docs/attack/layer.json`, a Navigator
layer, and `docs/attack/coverage.md`, the same as a table, from the rules.
Each technique is scored by its strongest evidence: 1 when a rule names it, 2
when a rule naming it is proved in CI, 3 when an exercise saw it. `--check`
runs in *Validate configs* and fails on a stale map, or on an ID that is not a
current technique.**

- **Sources.** Each `<mitre><id>` in `local_rules.xml`. A new `attack`
  annotation on Loki rules, comma-separated IDs, added to fifteen security
  rules. The *Techniques* column of the exercises index, less recovery drills,
  whose techniques are the damage they recover from.
- **Proved means a firing case.** A Wazuh rule is proved when a case in
  `stacks/soc/wazuh/manager/tests/*.json` expects it. A Loki rule is proved
  when a case in `stacks/*/loki/tests/*.test.yaml` expects it to fire. Both
  suites already run in CI.
- **Checked against ATT&CK itself.** `docs/attack/enterprise-techniques.tsv`
  lists every current Enterprise technique of one release, 20.1 today, with
  name and tactics. `--refresh <version>` writes it from MITRE's STIX bundle
  and records the bundle's sha256. An ID not in it fails, naming the rule, so
  a typo or a technique MITRE revoked cannot colour a cell that is not there.
- **Generated, never edited.** Both outputs say so at the top. `make docs`
  writes them beside the READMEs' tables, and `make docs-check` checks them.
  Nothing in them depends on the date.
- **The first map.** Fifteen techniques: ten proved in CI, five configured
  only. The five are the lab domain's weakness rules, 100100 to 100106, which
  have no replay cases yet (ADR-0188 left them as a follow-up). None are seen
  on the lab: no exercise against the domain is recorded yet.

## Consequences

- The coverage question has a page, and the page changes in the same PR as
  the rule. A rule that loses its replay case drops a score, visibly.
- The map is only as good as the mappings. A rule's `attack` annotation is a
  person's judgement of what the rule detects, reviewed like any other line.
  The ones added here are conservative: a blocked-connection burst is T1046,
  not lateral movement it did not see.
- Suricata and Zeek appear nowhere. Suricata's rules are the vendor's, and
  Zeek writes logs, not detections. Their coverage would need a mapping this
  repository does not own.
- The atomics of ADR-0189, once merged, are a fourth source to add: a
  technique tested by a catalogue entry whose expected rules are replayed.
- A new ATT&CK release is a `--refresh` and whatever the check then fails on,
  in one PR. Releases come about twice a year.

## Alternatives considered

- **A hand-drawn layer in the Navigator, saved to the repository.** Quick,
  and stale at the first rule change.
- **DeTT&CT.** It scores visibility and detection per data source, with its
  own YAML administration files. That is a second inventory of the rules to
  keep, for a lab whose rules fit in two files.
- **Validating IDs against the live MITRE site in CI.** It needs the network
  in every run, and the answer changes when MITRE publishes, not when this
  repository does. A pinned list moves only in a reviewed PR.
- **Labels rather than an annotation on Loki rules.** Labels group and route
  alerts in Alertmanager; a technique ID there would split groups for no
  routing gain. An annotation is carried and never matched.
