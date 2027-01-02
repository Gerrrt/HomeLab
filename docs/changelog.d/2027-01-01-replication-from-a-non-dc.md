- **Directory replication from an address that is not a domain controller now
  has an alert** ([#2567](https://github.com/Gerrrt/HomeLab/issues/2567),
  [ADR-0252](../adr/0252-let-the-labs-loki-record-what-zeek-saw-for-prometheus-to-alert-on.md)).
  On 2026-12-29 `ragnarok` used `bahamut`'s own ticket to replicate the
  directory, and Wazuh's 100106 had to exempt it.
  - **How:** the lab's Loki counts `DRSGetNCChanges` in Zeek's `dce_rpc` log
    from any address but the two DCs', and records the count in the lab's
    Prometheus. `DirectoryReplicationFromNonDC` fires on it and holds for twelve
    hours, so an unattended one reaches the phone through `LabAlertsUnattended`.
  - **`LokiRulerSilent`** warns if that ruler stops, since the first rule is
    silent on every ordinary day.
  - **Another lab host's agent can neither raise it nor hide it.** The rules take
    the Zeek lines only from `fenrir`, and the count and heartbeat only from the
    ruler. `fenrir`'s own token is still trusted.
  - **The log does arrive.** On 2027-01-02, seven days of it on `alexander` held
    1,973 calls between the two DCs, one from `10.0.30.32`, and none from anyone
    else.
  - **Proved on the pinned images, not yet on the lab.** A throwaway Loki and
    Prometheus on the real configuration were sent one call from a DC and one
    from `10.0.30.32`. Only the second was recorded, and the alert fired.
    `alexander` still has to be deployed, and the exercise run again.
  - **Corrects the [2026-12-29 relay record](../exercises/2026-12-29-ntlm-relay.md)
    and its [entry](2026-12-29-ntlm-relay.md)**, which said Zeek's traffic logs
    never reach the SOC's Loki. That run looked in the estate's Loki on
    `prometheus`, which holds no Zeek log by design (ADR-0007). `fenrir` ships
    them to the lab's Loki on `alexander`, where the
    [2026-12-27 run](../exercises/2026-12-27-kerberos-only-cd-s4u2proxy-refused.md)
    read its `kerberos` log.
