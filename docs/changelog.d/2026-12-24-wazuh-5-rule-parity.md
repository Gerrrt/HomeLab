- **The Wazuh 5.0 ruleset catches up with `odin`'s: seven more of soc's
  rules are ported, so every soc rule that raises an alert now has a 5.0
  twin.** They are the weaknesses being used, 100122 to 100125 and 100131
  (AS-REP roasting, Kerberoasting, S4U delegation, machine account quota
  abuse, the RC4 downgrade), and the LAPS and gMSA password reads, 100129 and
  100130. They landed in soc after phase 2 of
  [ADR-0219](../adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md)
  had made its copy, and the cutover cannot leave them behind
  ([#1176](https://github.com/Gerrrt/HomeLab/issues/1176)).
  - **The standard Windows decoder drops what these rules read.** It keeps
    no pre-authentication type, status, encryption type or delegated
    services for 4768 and 4769, nothing of 4741's privileges, and no
    EventData at all for 4662. The custom decoder, `homelab-ad`, now re-reads
    those events and writes the fields into `event.reason`, as it already did
    for the directory events. A 4662 passes it only when it names DCSync's,
    the LAPS password's or the gMSA password's right.
  - **soc's `weakness-use.json` and `managed-passwords.json` cases are
    mirrored** into `stacks/scratch/wazuh/ruleset/tests/`, so
    `wazuh5_ruleset.py check` fails when either copy changes alone. The
    Kerberoast case in `honey-credentials.json` now expects
    `homelab-100123`, as soc's does.
  - **Proved on 5.0.0:** all 89 replay cases pass through the indexer's
    logtest, and `load` promoted the 24 rules to the custom space.
  - **One more regex the rule engine reads differently:** `[^; \t-]` never
    matched and `[^-; ]` does, so a literal `-` goes first in a class.
