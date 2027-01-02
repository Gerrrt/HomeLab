- **A second forest is written, and not built.** `ivalice.internal` is one domain
  controller, `zodiark`, with a forest trust to the lab domain that is a switch and
  off by default. [ADR-0249](../adr/0249-build-the-second-forest-as-one-dc-with-the-trust-as-a-switch.md)
  decides it ahead of the other additions in ADR-0226, and
  [`build-the-second-forest.md`](../runbooks/build-the-second-forest.md) builds it
  ([#2416](https://github.com/Gerrrt/HomeLab/issues/2416)).
  - **`second-forest.yml`** reuses the lab domain's roles with this forest's values,
    then has two switches: `trust`, and `roast` for the one account there to
    Kerberoast. The passwords must differ from the lab domain's, or it refuses to run.
  - **Wazuh rule 100138** alerts on a trust created, removed or changed, and is
    quiet when Windows changes a trust's password by itself. Rules 100132 and
    100133 now cover `zodiark` and `svc-ledger`, and 100134 covers `zodiark`.
    Rule 100106 was left alone:
    `zodiark` has no partner to replicate with, so a replication by it should alert.
  - **Not done here:** the guest, its scrape, its place on the kingdom map and the
    exercise across the trust. That the trust can be made over Ansible's SSH logon,
    and the fields Windows writes for it, are unproved until then.
