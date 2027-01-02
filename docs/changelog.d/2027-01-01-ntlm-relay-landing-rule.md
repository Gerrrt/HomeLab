- **Wazuh now has a rule for an NTLM relay landing in the lab domain.**
  `homelab-100134` fires on a network sign-in (4624, type 3) over NTLM to any
  of the six domain machines, when a user comes from an address that is none of
  theirs, or a machine account from any address but its own. The
  [2026-12-29 relay](../exercises/2026-12-29-ntlm-relay.md) landed `BAHAMUT$`
  and `AD\Administrator` on `titan` from `ragnarok` and raised nothing; both are
  now replay cases.
  - **The baseline was already kept.** The exercise said this needed a
    per-account source baseline the lab did not have. The addresses in
    `ansible/inventory/hosts.yaml` are enough, because nothing outside the domain
    is meant to use NTLM: RDP is off and Ansible uses SSH keys. A scan from
    `garuda` that logs on is the known exception, and will raise it. The
    rule holds a copy, and `scripts/wazuh5_ruleset.py check` fails when it and
    the inventory disagree.
  - **A rule alone would not have fired.** The custom decoder dropped every 4624
    whose account did not start with `svc-`. It now also keeps those made over
    NTLM.
  - It is proved on replayed events only. It has still to be loaded on `odin` and
    seen on a repeat of the relay. Refs #2433.
  - `run-a-scratch-investigation.md` gave the rule and case counts of an earlier
    ruleset; they are current again.
