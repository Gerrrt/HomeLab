- **The DCs audit failed Kerberos service-ticket requests, so a Kerberoast
  against the honey account is caught.** [ADR-0188](../adr/0188-plant-a-honey-account-in-the-lab-domain.md)'s
  rule 100120 matches a 4769 "success or failure", but the DCs audited Kerberos
  Service Ticket Operations for Success only, so the refused request a real
  Kerberoast makes left no event. The lab's accounts are AES-only, and the
  common tools downgrade to RC4, which the KDC refuses with
  `KDC_ERR_ETYPE_NOSUPP` — a failed 4769 that was going unrecorded. *Lab - Audit
  Domain Controllers* now audits that subcategory for Success and Failure, and
  `verify.yml` checks it on each DC. Found on the lab when a roast from
  `ragnarok` listed `svc-veeam` but fired nothing.
  [ADR-0194](../adr/0194-audit-failed-kerberos-service-tickets-on-the-dcs.md).
  Needs a `--tags gpos` run on the DCs to take effect.
