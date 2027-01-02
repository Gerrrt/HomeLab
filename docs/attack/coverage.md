# ATT&CK coverage

<!-- Written by scripts/attack_layer.py from the rules. Do not edit: change a rule's
     mitre ids or `attack` annotation, or atomics/catalogue.yaml, then run the
     script (ADR-0190). -->

Against Enterprise ATT&CK 20.1. What a score means, and how to open
[`layer.json`](layer.json) in the Navigator, is in [README.md](README.md).

41 techniques: 0 configured, 20 proved in CI, 21 seen on the lab.

| Technique | Name | Tactics | Score | Evidence |
| --- | --- | --- | --- | --- |
| T1003.002 | Security Account Manager | credential-access | 3 | Wazuh homelab-reg-save-hive, proved in CI<br>atomic 5c2571d0, proved in CI<br>exercise 2026-12-31, seen on the lab<br>exercise 2026-12-29, seen on the lab<br>exercise 2026-12-23, seen on the lab |
| T1003.006 | DCSync | credential-access | 3 | Wazuh homelab-100105, proved in CI<br>Wazuh homelab-100106, proved in CI<br>exercise 2026-12-28, seen on the lab<br>exercise 2026-12-23, seen on the lab |
| T1018 | Remote System Discovery | discovery | 3 | Wazuh homelab-net-domain-discovery, proved in CI<br>Wazuh homelab-nltest-domain-trusts, proved in CI<br>atomic 5843529a, proved in CI<br>exercise 2026-12-31, seen on the lab<br>exercise 2026-12-08, seen on the lab<br>exercise 2026-12-07, seen on the lab |
| T1021.001 | Remote Desktop Protocol | lateral-movement | 3 | Wazuh homelab-rdp-nla-disabled, proved in CI<br>atomic 01d1c6c0, proved in CI<br>exercise 2026-12-31, seen on the lab |
| T1021.002 | SMB/Windows Admin Shares | lateral-movement | 3 | exercise 2026-12-29, seen on the lab |
| T1021.004 | SSH | lateral-movement | 2 | Loki SshLoginFromUnexpectedSubnet, proved in CI<br>Loki SshLoginOutsideExpectedSet, proved in CI |
| T1046 | Network Service Discovery | discovery | 2 | Loki IoTAttemptedLateralMovement, proved in CI<br>Loki GuestAttemptedLateralMovement, proved in CI<br>Loki LabAttemptedLateralMovement, proved in CI<br>Loki MediaAttemptedLateralMovement, proved in CI<br>Loki DecoyTouched, proved in CI |
| T1053.003 | Cron | execution, persistence, privilege-escalation | 2 | Loki HostPersistenceChanged, proved in CI |
| T1053.005 | Scheduled Task | execution, persistence, privilege-escalation | 3 | atomic 42f53695, proved in CI<br>exercise 2026-12-31, seen on the lab<br>exercise 2026-12-08, seen on the lab<br>exercise 2026-12-07, seen on the lab |
| T1069.002 | Domain Groups | discovery | 3 | Wazuh homelab-net-domain-discovery, proved in CI<br>atomic dd66d77d, proved in CI<br>exercise 2026-12-31, seen on the lab<br>exercise 2026-12-08, seen on the lab<br>exercise 2026-12-07, seen on the lab |
| T1078 | Valid Accounts | stealth, persistence, privilege-escalation, initial-access | 2 | Loki SshLoginOutsideExpectedSet, proved in CI<br>Loki SwitchLoginFromUnexpectedSource, proved in CI |
| T1078.002 | Domain Accounts | stealth, persistence, privilege-escalation, initial-access | 3 | Wazuh homelab-100121, proved in CI<br>Wazuh homelab-100133, proved in CI<br>Wazuh homelab-100134, proved in CI<br>exercise 2027-01-01, seen on the lab<br>exercise 2026-12-23, seen on the lab<br>exercise 2026-12-23, seen on the lab |
| T1087.002 | Domain Account | discovery | 3 | Wazuh homelab-net-domain-discovery, proved in CI<br>atomic 6fbc9e68, proved in CI<br>exercise 2026-12-31, seen on the lab<br>exercise 2026-12-28, seen on the lab<br>exercise 2026-12-23, seen on the lab<br>exercise 2026-12-08, seen on the lab<br>exercise 2026-12-07, seen on the lab |
| T1098 | Account Manipulation | persistence, privilege-escalation | 3 | exercise 2026-12-28, seen on the lab |
| T1098.004 | SSH Authorized Keys | persistence, privilege-escalation | 2 | Loki HostCredentialTouched, proved in CI |
| T1105 | Ingress Tool Transfer | command-and-control | 2 | Wazuh homelab-temp-executable-dropped, proved in CI |
| T1110 | Brute Force | credential-access | 2 | Wazuh homelab-100121, proved in CI<br>Loki SshBruteForce, proved in CI<br>Loki SshBruteForceSevere, proved in CI |
| T1112 | Modify Registry | defense-impairment, persistence | 3 | Wazuh homelab-powershell-logging-disabled, proved in CI<br>atomic 95b25212, proved in CI<br>exercise 2026-12-31, seen on the lab |
| T1134 | Access Token Manipulation | stealth, privilege-escalation | 2 | Wazuh homelab-100104, proved in CI |
| T1136 | Create Account | persistence | 2 | Wazuh homelab-user-created, proved in CI |
| T1136.001 | Local Account | persistence | 3 | Wazuh homelab-net-user-add, proved in CI<br>Loki NewUserOrGroupCreated, proved in CI<br>Loki HostPersistenceChanged, proved in CI<br>atomic 6657864e, proved in CI<br>exercise 2026-12-31, seen on the lab<br>exercise 2026-12-08, seen on the lab<br>exercise 2026-12-07, seen on the lab |
| T1136.002 | Domain Account | persistence | 2 | Wazuh homelab-100125, proved in CI<br>Wazuh homelab-net-user-add, proved in CI |
| T1187 | Forced Authentication | credential-access | 3 | Wazuh homelab-100132, proved in CI<br>exercise 2026-12-29, seen on the lab<br>exercise 2026-12-28, seen on the lab |
| T1200 | Hardware Additions | initial-access | 2 | Loki UnknownDeviceOnTrustedSegment, proved in CI<br>Loki UnknownDeviceOnManagementSegment, proved in CI |
| T1222 | File and Directory Permissions Modification | defense-impairment | 2 | Wazuh homelab-100105, proved in CI |
| T1482 | Domain Trust Discovery | discovery | 3 | Wazuh homelab-nltest-domain-trusts, proved in CI<br>atomic 2e22641d, proved in CI<br>exercise 2026-12-31, seen on the lab<br>exercise 2026-12-08, seen on the lab |
| T1484.002 | Trust Modification | defense-impairment, privilege-escalation | 2 | Wazuh homelab-100138, proved in CI |
| T1543.002 | Systemd Service | persistence, privilege-escalation | 2 | Loki HostPersistenceChanged, proved in CI |
| T1547.001 | Registry Run Keys / Startup Folder | persistence, privilege-escalation | 3 | atomic e55be3fd, proved in CI<br>exercise 2026-12-31, seen on the lab<br>exercise 2026-12-08, seen on the lab<br>exercise 2026-12-07, seen on the lab |
| T1548.003 | Sudo and Sudo Caching | privilege-escalation | 2 | Wazuh homelab-100137, proved in CI<br>Loki SudoFailure, proved in CI<br>Loki HostCredentialTouched, proved in CI |
| T1550.003 | Pass the Ticket | lateral-movement | 3 | exercise 2026-12-28, seen on the lab<br>exercise 2026-12-23, seen on the lab |
| T1552.001 | Credentials In Files | credential-access | 2 | Wazuh homelab-100135, proved in CI |
| T1552.004 | Private Keys | credential-access | 2 | Loki HostCredentialTouched, proved in CI |
| T1555 | Credentials from Password Stores | credential-access | 3 | Wazuh homelab-100129, proved in CI<br>Wazuh homelab-100130, proved in CI<br>exercise 2027-01-01, seen on the lab |
| T1557 | Adversary-in-the-Middle | credential-access, collection | 3 | Wazuh homelab-100134, proved in CI<br>exercise 2026-12-29, seen on the lab |
| T1557.002 | ARP Cache Poisoning | credential-access, collection | 2 | Loki FirewallAddressClaimed, proved in CI |
| T1558 | Steal or Forge Kerberos Tickets | credential-access | 3 | Wazuh homelab-100101, proved in CI<br>Wazuh homelab-100102, proved in CI<br>Wazuh homelab-100124, proved in CI<br>exercise 2026-12-28, seen on the lab |
| T1558.003 | Kerberoasting | credential-access | 3 | Wazuh homelab-100103, proved in CI<br>Wazuh homelab-100120, proved in CI<br>Wazuh homelab-100123, proved in CI<br>Wazuh homelab-100131, proved in CI<br>exercise 2027-01-01, seen on the lab<br>exercise 2026-12-23, seen on the lab<br>exercise 2026-12-15, seen on the lab |
| T1558.004 | AS-REP Roasting | credential-access | 3 | Wazuh homelab-100100, proved in CI<br>Wazuh homelab-100122, proved in CI<br>exercise 2026-12-23, seen on the lab |
| T1558.005 | Ccache Files | credential-access | 2 | Wazuh homelab-100136, proved in CI |
| T1574.006 | Dynamic Linker Hijacking | stealth, execution | 2 | Loki HostPersistenceChanged, proved in CI |
