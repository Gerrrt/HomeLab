- **Ran purple-team exercise #1480 — classic (Kerberos-only) constrained
  delegation — against the lab domain, and it was refused where the design says
  it should be.** With `weakness_cd` enabled, `svc-web` was allowed to delegate
  to `CIFS/titan`; from `ragnarok` an impacket S4U chain requested a ticket as
  `Administrator`. S4U2Self was granted, but S4U2Proxy was refused with
  `KDC_ERR_BADOPTION`: because the account has no `TRUSTED_TO_AUTH_FOR_DELEGATION`
  ([ADR-0083](../adr/0083-give-the-lab-domain-its-deliberate-weaknesses-as-switchable-tags.md)),
  the S4U2Self ticket is non-forwardable and the KDC will not forward it. So the
  use rule 100124 had no granted S4U2Proxy to fire on — the enable tripwire
  100102 is what detects this weakness in practice — while Zeek on `fenrir`,
  queried through the `alexander` Loki, captured the whole exchange including the
  refusal, and Suricata stayed silent by design (intra-VLAN 30, never crossing
  the chokepoint). The constrained-delegation account was removed and `verify.yml`
  confirmed the toggle cleared on rollback. No detection gap — the refusal is the
  intended behaviour — so no follow-up issue; firing 100124 live would need the
  protocol-transition variant or a captured forwardable ticket, left for a later
  run. The [exercise record](../exercises/2026-12-27-kerberos-only-cd-s4u2proxy-refused.md)
  also notes that server-side Wazuh confirmation was unavailable during the run,
  the SOC manager being mid Wazuh-5 cutover.
