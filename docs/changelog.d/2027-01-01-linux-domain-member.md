- **The lab domain's first Linux member is written, and not built yet.**
  [ADR-0251](../adr/0251-join-a-linux-host-to-the-lab-domain.md) puts `ixion`,
  an Ubuntu guest at `10.0.30.57`, ahead of AD CS in ADR-0226's order. The
  pipeline that builds the domain now has a Linux half: the guest in `tofu/`, its
  join, SSSD, auditd and both SOC agents in `ansible/`, and a second play in
  `verify.yml`. Two weaknesses come with it, off by default: `keytab`, a service
  account's keytab any user can read, and `sudo_group`, root for a directory
  group.
  - **Three Wazuh rules**, 100135 to 100137, alert on a keytab read, a ticket
    cache read by someone else, and root in a domain account's session. Rule
    100133 now names `svc-linux`. The replay harness builds Linux audit events as
    well as Windows ones, and every case passes on the pinned engine.
  - **Tried on containers, not on the lab.** The roles joined a throwaway Samba
    domain and enrolled in a throwaway Wazuh 5.0 manager, and both attacks were
    run and recorded there. Two faults were found that way. Docker makes a second
    agent group's directory as root, so the manager could not serve that group. A
    refused enrolment token leaves the agent installed with no manager, which a
    second run would not have repaired.
  - **Left:** build it, scrape it, and record one exercise for each switch
    ([#2415](https://github.com/Gerrrt/HomeLab/issues/2415)).
