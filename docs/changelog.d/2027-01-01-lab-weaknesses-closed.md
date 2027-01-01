- **The lab domain's users and its six deliberate weaknesses are done
  ([#449](https://github.com/Gerrrt/HomeLab/issues/449)).** The population, the
  six switches and one recorded exercise for each are in place. A plain
  `verify.yml`, which fails if any of the six is on, passed on all six guests
  on 2026-12-29, after the last run. What the six showed:
  - **Kerberoasting** ([record](../exercises/2026-12-15-kerberoast.md)): 100120
    fired. The domain was issuing RC4 tickets and is now AES only.
  - **AS-REP roasting** ([record](../exercises/2026-12-23-asreproast.md)):
    100100, 100122 and 92652 fired.
  - **DCSync** ([record](../exercises/2026-12-23-dcsync.md)): 100105 and 100106
    fired.
  - **Resource-based constrained delegation**
    ([record](../exercises/2026-12-23-rbcd.md)): 100104 and 100124 fired.
  - **Constrained delegation**
    ([record](../exercises/2026-12-27-kerberos-only-cd-s4u2proxy-refused.md)):
    the KDC refused it, as the design intends, and Zeek saw the refusal. No
    Wazuh alert was read, because the manager was being moved to 5.0. The
    exercise index said 100102 had fired; that is corrected.
  - **Unconstrained delegation** ([record](../exercises/2026-12-28-ucd.md),
    #1479), which had no entry here until now: 100101 fired when the weakness
    was switched on, and nothing fired when it was used. `ragnarok` captured
    `bahamut`'s ticket and replicated the `krbtgt` key with it. Zeek recorded
    the replication and its true source.

  Four issues carry what the exercises left: an alert for replication from an
  address that is not a DC ([#2567](https://github.com/Gerrrt/HomeLab/issues/2567)),
  alerts for the steps before it
  ([#2568](https://github.com/Gerrrt/HomeLab/issues/2568)), the constrained
  delegation re-run on Wazuh 5.0
  ([#2569](https://github.com/Gerrrt/HomeLab/issues/2569)), and whether Domain
  Admins keep their network logon on members
  ([#2570](https://github.com/Gerrrt/HomeLab/issues/2570)), which
  [ADR-0142](../adr/0142-keep-domain-admins-network-logon-on-members-until-the-titan-exercises.md)
  left open until these were recorded.
