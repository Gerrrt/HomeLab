- **A Wazuh rule now catches the RC4-downgrade Kerberoast the earlier rules
  missed.** New rule 100131 fires on a 4769 the KDC refuses for its encryption
  type (`0xe`) with the ticket encryption type `0xffffffff` — an RC4
  service-ticket request that the AES-only domain
  ([ADR-0218](../adr/0218-make-the-lab-service-accounts-aes-only.md)) refuses, the
  default of `GetUserSPNs` and Rubeus without `-no-rc4`. The
  [2026-12-23 exercise](../exercises/2026-12-23-rc4-kerberoast-refusal.md) ran
  the real attack: 100123 fired on the granted AES tickets for `svc-sql` and
  `svc-rbcd` (its first confirmation on the lab), but the refused RC4 run raised
  nothing. The DC logs the refusal, but with the service and target names
  empty, so 100123 and 100120 — which key on the service name — cannot fire; a
  `<field>` never matches a dropped field, and `KdcExtraLogLevel` is not needed.
  This corrects the
  [2026-12-22 weakness-use entry](2026-12-22-weakness-use-rules.md), whose
  replay case gave the refused 4769 a service name it does not carry in reality
  and expected 100123; the case now carries the real empty-name event and
  expects 100131.
