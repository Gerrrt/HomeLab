- **The lab's service accounts are AES-only now, not just by assumption.** The
  first Kerberoasting exercise against the lab AD
  ([`docs/exercises/2026-12-15-kerberoast.md`](../exercises/2026-12-15-kerberoast.md),
  T1558.003) proved the attack chain end to end and raised Wazuh rule 100120 on
  the honey account — but found the service tickets came back **RC4**, not AES.
  [ADR-0194](../adr/0194-audit-failed-kerberos-service-ticket-requests-on-the-dcs.md)'s
  premise that "the lab's accounts are AES-only" was never enforced by any role.
  [ADR-0218](../adr/0218-make-the-lab-service-accounts-aes-only.md) fixes it:
  `roles/honey_credentials` and the five weakness roles that create accounts now
  set `msDS-SupportedEncryptionTypes` to AES128 | AES256 (`0x18`) from one shared
  `lab_service_account_enctypes` var, and `verify.yml` asserts it on every
  present service account. A default-RC4 roast is now refused as the failed 4769
  that fires 100120, and an AES roast returns an AES hash — making ADR-0194's
  premise and `build-the-lab-domain.md` §5a true in fact.
