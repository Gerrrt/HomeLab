- **The 2026-12-21 audit's three high findings are fixed.**
  - **The decoy's MSSQL and VNC secrets now get redacted.** The pinned
    OpenCanary's MSSQL module logs a SQL login's password as `"Password"`,
    and its VNC module logs `"VNC Client Response"` (crackable offline with
    the challenge logged beside it) and `"VNC Password"`. `docker.alloy`'s
    redaction matched only `"PASSWORD"`, `ARGS` and `NTLM`, so those three
    fields reached Loki as typed. A new stage blanks them.
    `scripts/check_decoy_redaction.sh` now feeds one event per
    secret-carrying field through that block on the pinned Alloy, in CI and
    in `make validate`, so the redaction is tested rather than asserted
    ([ADR-0187](../adr/0187-put-an-opencanary-decoy-on-the-management-segment.md)).
  - **[`restore-the-firewall.md`](../runbooks/restore-the-firewall.md) now
    restores the WAN on `igc0.2`.** It still had the WAN on `em0` and the
    trunk on switch port 1, as before the 2026-12-18 cutover. A restored
    config would not have brought the WAN up when cabled as written. The
    device table, the cabling step and the restore result now follow
    [`network.md`](../network.md). The 2026-09-27 rehearsal record stays as
    it was, with a note that it predates the cutover.
  - **The wiki's restore now runs from the Mac.** It piped the decrypted dump
    from `prometheus` straight into `docker exec` on `oracle`, which
    `prometheus`'s gated key refuses
    ([ADR-0204](../adr/0204-let-the-backup-keys-add-to-oracle-and-never-delete.md)).
    The stream now passes through the Mac's two sessions, as the TLS files
    already did.
