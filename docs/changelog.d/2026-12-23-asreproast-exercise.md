- **The AS-REP roasting exercise (#1476) ran on the lab, and the estate caught
  all three phases.** Disabling pre-auth on `svc-backup` raised Wazuh 100100;
  the roast from `ragnarok` (impacket `GetNPUsers`) raised 100122 — its first
  confirmation on the lab — and reuse of the cracked credential against the DC
  raised 92652. Zeek on `fenrir` logged the AS-REP and the NTLM reuse; Suricata
  saw nothing, as expected for intra-VLAN-30 traffic that never crosses the
  chokepoint. The AS-REP came back AES256 (etype 18), confirming the AES-only
  domain ([ADR-0218](../adr/0218-make-the-lab-service-accounts-aes-only.md)) end
  to end. The [exercise record](../exercises/2026-12-23-asreproast.md) keeps the
  run sheet's wrong prediction — that the roast and reuse would be quiet gaps —
  and explains it: 100122 was absent from the behind-`main` checkout the sheet
  was drafted against. `T1558.004` moves to *seen on the lab* in
  [coverage](../attack/coverage.md), with `T1078.002` alongside it.
