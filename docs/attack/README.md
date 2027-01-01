# ATT&CK coverage map

What the estate's detections are for, by MITRE ATT&CK technique, written from
the rules themselves
([ADR-0190](../adr/0190-write-the-attack-coverage-map-from-the-rules.md)).

- [`coverage.md`](coverage.md): the table, readable here.
- [`layer.json`](layer.json): the same, as an ATT&CK Navigator layer.
- [`enterprise-techniques.tsv`](enterprise-techniques.tsv): every current
  Enterprise technique of the ATT&CK release the map is checked against.

All three are written by `scripts/attack_layer.py`. Do not edit them.

## Opening the layer

In the [ATT&CK Navigator](https://mitre-attack.github.io/attack-navigator/),
choose *Open Existing Layer*, then *Upload from local* with `layer.json`, or
*Load from URL* with its raw GitHub URL on `main`. Techniques are coloured by
score, highest first in each tactic, and hovering one shows which rules,
atomics or exercises gave it the score.

## What a score means

| Score | Means | Evidence |
| --- | --- | --- |
| 1 | Configured | A rule names the technique, and nothing proves the rule fires |
| 2 | Proved in CI | A rule naming it fires on a replayed event (Wazuh, `stacks/soc/wazuh/ruleset/tests/`) or a fixture line (Loki, `stacks/*/loki/tests/`), or an Atomic Red Team test for it has every rule it expects replayed |
| 3 | Seen on the lab | A recorded exercise in [`docs/exercises/`](../exercises/README.md) lists it |

A 3 means a recorded exercise ran the technique and the exercises index does
not mark it "(not detected)"; the exercise's own record says what was seen. A
technique marked "(not detected)" scores nothing from that exercise. Some raise
no signal by their nature, such as offline password cracking (T1110.002),
which happens on the attacker.

A score is about evidence, not quality. A generic rule proved in CI scores the
same as a specific one, and a technique with no cell may still be seen by
Suricata or Zeek, which carry no technique IDs here. The map says what the
rules claim and what has been proved, nothing more.

## Where the techniques come from

- **Wazuh:** the `mitre` block of each rule in
  [`stacks/soc/wazuh/ruleset/rules/`](../../stacks/soc/wazuh/ruleset/rules),
  the Wazuh 5.0 ruleset `odin` runs. A technique counts only where none of its
  subtechniques is listed, so a rule for T1558.003 scores that cell alone.
- **Loki:** the `attack` annotation on a rule, comma-separated, in
  `stacks/*/loki/rules/*.rules.yaml`.
- **Atomics:** the `technique` of each test in
  [`atomics/catalogue.yaml`](../../atomics/catalogue.yaml)
  ([ADR-0189](../adr/0189-run-pinned-atomic-red-team-tests-and-assert-what-the-soc-raised.md)),
  counted only when every rule the test expects has a replay case tagged with
  its GUID. This is how a technique only a stock Wazuh rule catches is scored:
  stock rules are not in the ruleset above.
- **Exercises:** the *Techniques* column of the exercises index. A recovery
  drill's row is left out: its techniques are the damage it rehearses
  recovery from.

To map a rule, add the ID there and run `scripts/attack_layer.py`. CI runs
`--check` in *Validate configs*, which fails on a stale map and on an ID that
is not a current technique in `enterprise-techniques.tsv`.

## A new ATT&CK release

MITRE publishes two a year. `scripts/attack_layer.py --refresh <version>`
rewrites the technique list from MITRE's STIX bundle for that release, with
the bundle's sha256 in its header. Then run the script: an ID MITRE revoked or
deprecated fails, and the fix is the rule's mapping, in the same PR.

That sha256 records which bundle the list came from. A second,
`rows-sha256`, covers the list itself, and every run checks it, so a row added
to `enterprise-techniques.tsv` or changed there by hand fails. It catches an
edit, not a forgery: someone who recomputes the hash as well passes, because
`--check` does not fetch the bundle to compare. Nothing says when the list
falls behind MITRE's current release either; a refresh is a person's job.
