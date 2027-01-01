- **Wazuh now has a rule for a cracked lab service account being used.**
  `homelab-100133` fires on a network or RDP sign-in (4624) as any weakness
  tag's `svc-` account from an address other than `ramuh`'s, the only server
  that runs services as them. The
  [2026-12-15 Kerberoast](../exercises/2026-12-15-kerberoast.md) accepted that
  sign-in as a quiet gap. On Wazuh 4.x a stock rule, 92652, caught an NTLM one
  on [2026-12-23](../exercises/2026-12-23-asreproast.md); nothing in the lab's
  5.0 ruleset replaced it. The custom decoder now also passes a 4624 whose
  account starts with `svc-`, and `scripts/wazuh5_ruleset.py check` fails if a
  weakness account in `group_vars/all.yaml` is missing from the rule. It is
  proved on replayed events only.
  - The exercise's other two open points already had answers, both on 4.x. A
    ticket for `svc-sql` alone raises 100123, seen on the lab on
    [2026-12-23](../exercises/2026-12-23-rc4-kerberoast-refusal.md). 100103,
    the SPN being added, fired on the lab on 2026-10-08, as
    [#1077](https://github.com/Gerrrt/HomeLab/issues/1077) records. A re-run on
    5.0 has still to show all three. Refs #2324.
  - The exercises index named the wrong rule for the refused RC4 Kerberoast: it
    is 100131, not 100129. `build-the-lab-domain.md` no longer says 100123 is
    the only weakness-use rule seen on the lab.
