- **Scratch runs Wazuh 5.0, the first step of moving the SOC to it.**
  [ADR-0219](../adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md)
  decides that 5.0 is a re-platform, not an upgrade: new paths, Sigma rules in
  the indexer, no Filebeat and no cert-generator image. It goes in phases, each
  proved on the disposable `diabolos` stack first, and `odin` stays on 4.14
  until `Saruman`'s RAM is in, because an empty 5.0 install already holds 102
  shards. `stacks/scratch` now runs 5.0.0 with its own vendored 5.0 cert tool
  (`scripts/wazuh5-certs-mint.sh`), five passwords rendered as Docker secrets
  and checked against 5.0's rule, measured capabilities and a read-only
  dashboard. Dependabot holds the `wazuh/*` major for both stacks, and the
  scratch runbook covers 5.0's data directories, certificates and enrolment.
  Refs [#1176](https://github.com/Gerrrt/HomeLab/issues/1176).
