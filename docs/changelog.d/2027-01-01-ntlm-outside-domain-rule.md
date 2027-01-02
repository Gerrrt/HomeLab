- **Wazuh now has a rule for an NTLM relay landing in the lab domain.**
  `homelab-100134` fires on a network sign-in over NTLM (4624, logon type 3) to
  any of the domain's six hosts from an address that is none of theirs. The
  [2026-12-29 relay](../exercises/2026-12-29-ntlm-relay.md) landed on `titan`
  twice that way, as `BAHAMUT$` and as `AD\Administrator`, and raised nothing.
  The same rule sees a stolen password or hash used over NTLM from an attack
  box.
  - That exercise held that catching it needs a source baseline for each
    account. The six fixed addresses in `ansible/inventory/hosts.yaml` are
    enough for a relay run from outside the domain. One run from a host inside
    it is still unseen.
  - The custom decoder now also passes a 4624 that came over NTLM.
    `scripts/wazuh5_ruleset.py check` fails if the rule's addresses are not
    exactly the inventory's, or if it leaves out an account that 100121 and
    100133 do not watch.
  - It is proved on replayed events only. That nothing ordinary signs in this
    way is read from the repository (the six are managed over SSH and answer no
    RDP), not measured. Loading it on `odin` and firing it there is still to
    do. Refs #2433.
