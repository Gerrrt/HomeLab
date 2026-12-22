- **`gjallarhorn`'s secrets get a rule of their own, and the range's newest
  hosts get threat-model rows.** `build-gjallarhorn.md` put the Sliver operator
  config and the WireGuard key in `secrets/gjallarhorn.sops.yaml`, which no
  `.sops.yaml` rule claimed, so it would have been encrypted to the estate's
  keys. No such file was ever committed.
  - The rule is `fimbulwinter`'s shape: one recipient, the guest's own key, no
    backup. It holds a placeholder until `make secrets-init STACK=gjallarhorn`
    is run on the guest, and sops refuses to encrypt to one.
    `secrets/gjallarhorn.example.yaml` and two rows in
    `controls/credentials.yaml` go with it.
  - `check_sops_rules.py` now also takes its files from
    `secrets/*.example.yaml`. It knew only stacks and instances, and
    `gjallarhorn` is neither.
  - [`build-gjallarhorn.md`](../runbooks/build-gjallarhorn.md) makes the file on
    the guest instead of on `phoenix`, and gains publishing and lost-key steps.
    It said `morpheus` keeps the operator console to one Hicks workstation.
    `morpheus` never sees traffic inside VLAN 30, and the guest has no firewall
    rules, so it now says that fence is not built.
  - [`security.md`](../security.md) has rows for `gjallarhorn`, its redirector,
    and the Defender targets `grendel` and `fafnir`.
  - This corrects the note on
    [ADR-0017](../adr/0017-buy-ifrit-for-iops-and-keep-the-range-disposable.md)
    and
    [`2026-12-22-audit-decisions-docs.md`](2026-12-22-audit-decisions-docs.md)
    where they have a lost `gjallarhorn` rebuilt from its secrets file. A
    rebuilt Sliver server has a new certificate authority and refuses the old
    operator config, so both values are made again.
