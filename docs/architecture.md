# Architecture

## Network topology

Every segment terminates on pfSense. Nothing crosses from one segment to another
unless a rule on the firewall lets it, and what each segment can reach is
recorded per segment — the *Reaches* column in [`network.md`](network.md) — not
as a count of rules. [ADR-0013](adr/0013-segment-access-as-implemented.md)
explains why the count was the wrong description.

```mermaid
graph TB
    INET([Internet])
    GW[Cable modem<br/>Hitron CODA56]
    FW{{"morpheus<br/>pfSense · FreeBSD 16<br/>HP ProDesk 600 G4"}}
    SW[neo · MikroTik CRS326<br/>802.1Q trunk]

    INET --- GW
    GW ---|"WAN · VLAN 2"| SW
    FW ---|"trunk · 2.5G"| SW

    subgraph V99["VLAN 99 · Winterfell · Management"]
        MON["prometheus · 10.0.99.20<br/><b>observability stack</b>"]
        UPS["mjolnir · APC Smart-UPS"]
        WIKI["oracle · 10.0.99.30<br/><b>wiki</b> · off-host jobs"]
        TRIN["trinity · 10.0.99.40<br/><b>household tier</b>"]
    end

    subgraph V50["VLAN 50 · Hicks · Trusted"]
        WS["workstations · laptops · phones"]
    end

    subgraph V40["VLAN 40 · CasaBonita · Media"]
        TV["TV · consoles · streaming"]
        NAS["smaug · 10.0.40.30<br/><b>NAS</b> · media stack"]
    end

    subgraph V30["VLAN 30 · ImaginationLAN · Lab"]
        HV["Saruman · ProLiant DL360 Gen9<br/>Proxmox VE<br/>BMC: shiva"]
        RANGE["gandalf · 10.0.30.30<br/>Proxmox VE · the range"]
    end

    subgraph V20["VLAN 20 · Skids · IoT"]
        IOT["cameras · assistants · sensors"]
    end

    subgraph V10["VLAN 10 · Degens · Guest"]
        GUEST["guest devices"]
    end

    SW --- V99
    SW --- V50
    SW --- V40
    SW --- V30
    SW --- V20
    SW --- V10

    WS -.->|"named ports<br/>on management"| V99
    WS -.->|"all of the lab<br/>every port"| V30
    MON -.->|"SNMP · shiva, the iLO"| HV
    MON -.->|"SNMP · the switch"| SW
    MON -.->|"node_exporter · 9100"| NAS
    HV -.->|"its own agent's push"| MON
    RANGE -.->|"its own agent's push<br/>metrics only"| MON

    %% Fill is the patch-cable colour in the rack — see network.md, ADR-0009.
    %% A dashed border marks a terminal segment: nothing on it starts a
    %% connection to another segment. Grey is not a segment; it carries every VLAN.
    %% stroke-dasharray must be last on its line and space-separated — a comma
    %% is the property delimiter and would truncate the value.
    classDef vlan99 fill:#6e2c2c,stroke:#f85149,color:#fff
    classDef vlan50 fill:#7a3f12,stroke:#db6d28,color:#fff
    classDef vlan30 fill:#1f6f4a,stroke:#2ea043,color:#fff
    classDef infra  fill:#30363d,stroke:#8b949e,color:#e6edf3
    classDef vlan40 fill:#a87f00,stroke:#e3b341,color:#0d1117,stroke-dasharray: 6 4
    classDef vlan20 fill:#1f4e79,stroke:#388bfd,color:#fff,stroke-dasharray: 6 4
    classDef vlan10 fill:#4a3f7a,stroke:#a371f7,color:#fff,stroke-dasharray: 6 4

    class MON,UPS,WIKI,TRIN vlan99
    class WS vlan50
    class HV,RANGE vlan30
    class TV,NAS vlan40
    class IOT vlan20
    class GUEST vlan10
    class GW,FW,SW infra

    %% classDef is unreliable on subgraphs (mermaid-js/mermaid#1726), so the
    %% clusters are styled explicitly and the dash is applied to their inner
    %% nodes as well — the cue survives either way.
    style V99 fill:#161b22,stroke:#f85149,stroke-width:2px,color:#f85149
    style V50 fill:#161b22,stroke:#db6d28,stroke-width:2px,color:#db6d28
    style V30 fill:#161b22,stroke:#2ea043,stroke-width:2px,color:#2ea043
    style V40 fill:#161b22,stroke:#e3b341,stroke-width:2px,color:#e3b341,stroke-dasharray: 6 4
    style V20 fill:#161b22,stroke:#388bfd,stroke-width:2px,color:#388bfd,stroke-dasharray: 6 4
    style V10 fill:#161b22,stroke:#a371f7,stroke-width:2px,color:#a371f7,stroke-dasharray: 6 4
```

Every segment reaches the internet, though not every host on it: `shiva`, the
iLO, reaches nothing off its own segment. The dotted lines are the paths that
cross a segment boundary. Trusted workstations reach management on a named list — SSH
to every host, the firewall's UI, DNS, NTP, ping, the wiki, Grafana and the UPS
card — above a logged block that drops the rest, and reach all of the lab by a
rule that says so ([ADR-0031](adr/0031-narrow-hicks-to-a-named-list-on-winterfell-and-leave-the-lab-open.md), decided
under [#228](https://github.com/Gerrrt/HomeLab/issues/228)). The
observability host polls the iLO and the switch over SNMP; the switch has a
return-path rule, and the iLO's replies ride pf state alone since the rule that
duplicated it was deleted on 2026-09-09
([ADR-0033](adr/0033-keep-the-ilo-on-the-lab-segment.md)). It also scrapes
`smaug`'s `node_exporter`, and the two lab hypervisors' own agents push to it,
`gandalf`'s metrics only; no guest's does. Everything else is default deny.
IoT, media and guest are terminal outbound: nothing on them starts a
connection to another segment. Inbound they are not all closed — management
reaches named ports on IoT and media, the trusted segment reaches named ports
on media, and `trinity` reaches the Hue bridge and the HomePods on IoT — and
[`network.md`](network.md)'s *Reaches* column is the list. One path the diagram cannot
draw: the switch is plumbing here, not a segment, but its management address
sits on the untagged LAN (`10.7.7.0/24`). Since 2026-09-02 that interface
blocks every VLAN and passes only DNS, NTP, the switch's syslog to the
firewall itself, and the internet
([#229](https://github.com/Gerrrt/HomeLab/issues/229),
[ADR-0127](adr/0127-relay-neos-log-through-morpheus.md)), and since 2026-09-06
Winterfell reaches it only through named passes
([ADR-0025](adr/0025-close-the-switch-lan-to-winterfell.md)). Since
2026-11-30 it reaches nothing else on the firewall itself, and its stock
*Default allow LAN IPv6 to any* rule is disabled. The only IPv6 it passes is
the anti-lockout rule's ssh, http and https to the firewall's own link-local
address.

Segment colour is the patch-cable colour in the rack, so the diagram and the
hardware can be read against each other. A dashed border marks a terminal
segment. Grey is not a segment: the gateway, firewall and switch carry every
VLAN at once. Reasoning in
[ADR-0009](adr/0009-colour-vlans-by-cable-not-by-trust.md).

The diagram draws a host where it says something about its segment, not every
host. The full device inventory is in [`network.md`](network.md); the reasoning behind
the split is in [`security.md`](security.md).

## Observability data flow

```mermaid
graph LR
    subgraph Sources["Monitored estate"]
        direction TB
        PF["morpheus<br/>pfSense"]
        UPSD["mjolnir<br/>APC UPS"]
        SWD["neo<br/>switch"]
        ILO["shiva<br/>iLO"]
        AGENTS["oracle · trinity · Saruman · gandalf<br/>Alloy agents"]
        NODEX["smaug · heimdall<br/>node_exporter"]
    end

    subgraph Stack["prometheus · 10.0.99.20 · one compose stack"]
        direction TB
        SNMP["snmp-exporter<br/>:9116"]
        INGEST["ingest proxy · relay<br/>:9090 · :3100 · TLS · a token each"]
        ALLOY["Alloy<br/>this host · syslog in"]
        PROM[("Prometheus<br/>:9090 · 30d")]
        LOKI[("Loki<br/>:3100 · 30d")]
        AM["Alertmanager<br/>:9093"]
        GRAF["Grafana<br/>:3000 · https"]
    end

    OUT([Webhook<br/>notification])

    PF -->|SNMP v2c| SNMP
    UPSD -->|SNMP v3| SNMP
    SWD -->|SNMP v3| SNMP
    ILO -->|SNMP v3| SNMP
    PF -->|syslog 6514/tcp TLS| ALLOY
    AGENTS -->|remote_write · push| INGEST
    INGEST --> PROM
    INGEST --> LOKI
    NODEX -->|scrape :9100| PROM

    SNMP -->|scrape /snmp| PROM
    ALLOY -->|remote_write| PROM
    ALLOY -->|push| LOKI
    PROM -->|alerts| AM
    AM --> OUT
    PROM --> GRAF
    LOKI --> GRAF

    %% Deliberately outside the VLAN palette — this diagram is about data
    %% paths, not segments, and reusing a cable colour here would read as a
    %% claim about which segment a component is on. Grey means the same thing
    %% in both diagrams: plumbing. No dashes — that means "terminal" now.
    classDef store fill:#1b3a3f,stroke:#39c5cf,color:#e6edf3,stroke-width:2px
    classDef agent fill:#30363d,stroke:#8b949e,color:#e6edf3,stroke-width:2px
    class PROM,LOKI store
    class SNMP,ALLOY,AGENTS,INGEST,NODEX agent
```

Three collection paths, because the estate has three kinds of device:

- **Things that run an agent.** Linux hosts get a Grafana Alloy agent, which
  gathers node metrics, cAdvisor container metrics, the systemd journal, syslog
  and `auth.log`, then pushes to Loki and remote-writes to Prometheus. The same
  `alloy/` directory runs everywhere — `config.alloy` (metrics) on every host,
  `logs.alloy` with it except on a metrics-only host like `gandalf` ([ADR-0126](adr/0126-monitor-gandalf-now-that-it-stays-on.md)),
  `docker.alloy` where there is a Docker socket, `syslog.alloy` only here — and
  `scripts/deploy-agent.sh` ships the right subset, in a container or as the
  native package; only the endpoint variables differ.
- **Things that cannot.** The firewall, switch, UPS and BMC are polled over SNMP
  through `snmp-exporter`, which Prometheus scrapes as a proxy.
- **Things that are scraped.** `smaug`, an appliance that takes no agent, and
  `heimdall`, the wall display, run `node_exporter`, and Prometheus scrapes it
  on `9100` through a firewall pass from the monitoring host to that one port.

Remote-write rather than scrape for agents means a new host appears in
Prometheus as soon as its agent starts — no target list to edit, no firewall
hole from the monitoring VLAN into the monitored one. The agents off this host
reach Prometheus and Loki through the ingest proxy, never directly
([Ports](#ports)). The two scraped hosts are the exceptions, each with its own
pass.

## Host and stack mapping

| Host | VLAN | Stack | Contents |
| --- | --- | --- | --- |
| `prometheus` (10.0.99.20) | 🔴 99 | [`stacks/observability`](../stacks/observability) | Prometheus, Alertmanager, Loki, Grafana, snmp-exporter, blackbox-exporter, speedtest-tracker, docker-socket-proxy, Alloy, Caddy as `ingest-proxy` in front of Prometheus and Loki ([#182](https://github.com/Gerrrt/HomeLab/issues/182)) with the ingest relay that binds each token to its host ([ADR-0149](adr/0149-bind-each-ingest-token-to-its-host-through-a-relay.md)), and the OpenCanary decoy ([ADR-0187](adr/0187-put-an-opencanary-decoy-on-the-management-segment.md)); the screenshot renderer and the login-journey probe sit behind compose profiles and run only when called |
| `Saruman` (10.0.30.20) | 🟢 30 | *(none — and none intended)* | Proxmox VE 9, hosting twenty-three guests: `alexander`, built 2026-09-05 ([#262](https://github.com/Gerrrt/HomeLab/issues/262)); `phoenix`, built 2026-09-20 ([#436](https://github.com/Gerrrt/HomeLab/issues/436)); `odin`, built 2026-09-27 for the security tooling (ADR-0030); `fenrir`, built 2026-09-30 as the Zeek sensor ([#437](https://github.com/Gerrrt/HomeLab/issues/437)); `golem`, built 2026-10-03 as the backup server ([#485](https://github.com/Gerrrt/HomeLab/issues/485)); `eden`, built 2026-10-07 as the BloodHound guest ([#451](https://github.com/Gerrrt/HomeLab/issues/451)), off between sessions; `garuda`, built 2026-10-10 as the analyst workstation ([#921](https://github.com/Gerrrt/HomeLab/issues/921)); and ADR-0029's six-machine domain, built by hand 2026-09-24 to 2026-09-25 ([#414](https://github.com/Gerrrt/HomeLab/issues/414)), of which `carbuncle` and `siren` run per session; and all eight of [ADR-0090](adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md)'s on-demand dotfiles test VMs, `dot-debian`, `dot-fedora` and `dot-windows`, built 2026-10-08, and `dot-opensuse`, `dot-arch`, `dot-alpine`, `dot-gentoo` and `dot-nixos`, built 2026-10-09 ([#920](https://github.com/Gerrrt/HomeLab/issues/920)); and [ADR-0216](adr/0216-put-the-offensive-dev-vms-on-hicks-not-the-range.md)'s two offensive dev workstations, `devbox-linux` and `devbox-win`, added 2026-12-18 on a VLAN-50 bridge (`vmbr2`) so they sit on Hicks rather than this segment. Alloy agent (native package). It runs no compose stack by decision, not by omission: Docker would rewrite the iptables its own firewall relies on ([ADR-0014](adr/0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md)), which is why the agent here is the native package and why `stacks/lab` runs in a guest |
| `gandalf` (10.0.30.30) | 🟢 30 | *(none — and none intended)* | Proxmox VE 9, the range host, installed 2026-11-07 ([#421](https://github.com/Gerrrt/HomeLab/issues/421)). The attack VM `ragnarok` (VMID 130), declared in [`tofu/`](../tofu/README.md) on `gandalf`'s aliased provider and finished by [`scripts/finish-attack-vm.sh`](../scripts/finish-attack-vm.sh) ([ADR-0116](adr/0116-build-the-range-attack-vm-with-opentofu-and-prove-it-with-a-script.md)), from template 902 and dual-homed: a DHCP lease on VLAN 30, and `172.30.30.10` on `vmbr1`. Three hand-built Linux targets, VMIDs 100–102 on `vmbr1` only, made 2026-11-10; the list is [`build-the-playground.md`](runbooks/build-the-playground.md) §6's. Two Defender-on Windows targets join them on `vmbr1`, `grendel` (103, Windows 11 Pro) and `fafnir` (104, Server 2025), declared in [`tofu/`](../tofu/README.md) on `gandalf`'s provider and built by [`build-the-range-targets.md`](runbooks/build-the-range-targets.md) with Microsoft Defender left on, so a loader meets a live endpoint defence nothing watches ([ADR-0215](adr/0215-add-defender-on-windows-targets-on-gandalfs-no-egress-bridge.md)). Guest disks go on the ZFS pool `range`, targets go on the portless `vmbr1`, and it stays on ([ADR-0125](adr/0125-keep-gandalf-on-and-stop-ragnarok-on-a-timer.md)). So does `ragnarok`, an XFCE desktop reached over RDP from Hicks, whose outbound scope passes the web and HackTheBox's VPN ([ADR-0209](adr/0209-keep-ragnarok-on-as-a-desktop-that-reaches-hackthebox.md); [ADR-0017](adr/0017-buy-ifrit-for-iops-and-keep-the-range-disposable.md), [ADR-0106](adr/0106-name-the-range-host-gandalf-and-leave-ifrit-to-its-disabled-amt.md)) `fimbulwinter`, VMID 131 at `10.0.30.31`, joins it (built 2026-12-15): an always-on BloodHound CE guest from template 901 running [`stacks/bloodhound`](../stacks/bloodhound) as its own instance, whose Caddy admits Hicks and `ragnarok` alone, so that `ragnarok`'s collections load as they are written ([ADR-0213](adr/0213-give-the-range-its-own-bloodhound-guest-and-ship-zips-to-it.md), [`build-fimbulwinter.md`](runbooks/build-fimbulwinter.md)). `gjallarhorn`, VMID 132 at `10.0.30.33`, joins them on demand: a durable Sliver team server from template 901 on VLAN 30 only, which dials out over WireGuard to a disposable cloud redirector so its external implants answer with no inbound hole on the house, and controls only off-estate training targets so the lab-domain SOC baseline does not drift ([ADR-0214](adr/0214-run-a-durable-sliver-team-server-behind-cloud-redirectors.md), [`build-gjallarhorn.md`](runbooks/build-gjallarhorn.md)) |
| `alexander` (10.0.30.40) | 🟢 30 | [`stacks/lab`](../stacks/lab) | Prometheus, Loki, Grafana, Alloy and its Docker socket proxy, and Caddy as the ingest proxy in front of the first two ([#834](https://github.com/Gerrrt/HomeLab/issues/834)) with the ingest relay that binds each lab token to its guest ([ADR-0149](adr/0149-bind-each-ingest-token-to-its-host-through-a-relay.md)), on three Docker networks ([Networks inside the stack](#networks-inside-the-stack)) — the lab's own observability, which never remote-writes to VLAN 99 ([ADR-0007](adr/0007-defensive-estate-and-offensive-range.md), [ADR-0020](adr/0020-run-the-lab-stack-in-a-guest-with-its-own-prometheus.md)). A guest on `Saruman`, not the hypervisor; Alloy agent (Docker) |
| `odin` (10.0.30.60) | 🟢 30 | [`stacks/soc`](../stacks/soc) | Wazuh (indexer, manager, dashboard), Velociraptor and Alloy: the security half of ADR-0007, placed by [ADR-0030](adr/0030-give-the-security-tooling-its-own-guest-and-its-own-stack.md) on a second guest on `Saruman` because `alexander`'s 8 GiB cannot hold both. Built 2026-09-27 by [`build-the-soc-guest.md`](runbooks/build-the-soc-guest.md), the stack authored and CI-validated ahead of the guest the way `stacks/lab` was ahead of `alexander` ([#266](https://github.com/Gerrrt/HomeLab/issues/266), [#267](https://github.com/Gerrrt/HomeLab/issues/267)); since [#448](https://github.com/Gerrrt/HomeLab/issues/448) the lab pipeline installs both agents on the six domain machines with `ansible/roles/soc_agents`, not by GPO. Its helpers are a one-shot that copies Velociraptor's GUI CA for Caddy, a Caddy that serves the agent installers and fronts the two web UIs, and a Docker socket proxy. Its Alloy pushes to `alexander`, never to VLAN 99: the guest's node and container telemetry, the indexer's health, and the manager and posture state from the textfile collectors; `alexander`'s Prometheus also scrapes Velociraptor's metrics on `8003`. Alloy agent (Docker) |
| `fenrir` (10.0.30.90) | 🟢 30 | [`stacks/sensor`](../stacks/sensor) | Zeek on a `tc` mirror of `Saruman`'s lab bridge, so that the domain's east-west traffic, which crosses no router and so never reaches Suricata on `morpheus`, is observed at all ([#437](https://github.com/Gerrrt/HomeLab/issues/437), [ADR-0068](adr/0068-mirror-the-lab-bridge-to-zeek-with-tc-not-open-vswitch.md)). A guest on `Saruman`, VMID 190, with a second NIC alone on the port-less `vmbr1` that receives only the mirror's copies. Its logs go to `alexander`, never to VLAN 99; whether the mirror is delivering is answered on the hypervisor by `homelab_zeek_mirror_active`. Built 2026-09-30 by [`build-the-sensor-guest.md`](runbooks/build-the-sensor-guest.md), and proved by rebooting `Saruman` with the mirror's timer disabled: the gauge fell to 0 and `ZeekMirrorInactive` fired. Alloy agent (Docker) |
| `eden` (10.0.30.41) | 🟢 30 | [`stacks/bloodhound`](../stacks/bloodhound) | Off between sessions: BloodHound CE over one Postgres that holds its graph too, for attack-path analysis of `ad.matrix.elysium` — which path to Domain Admin exists, so that `odin`, `fenrir` and Sysmon can be asked whether they saw it ([#451](https://github.com/Gerrrt/HomeLab/issues/451), [ADR-0081](adr/0081-run-bloodhound-ce-on-a-saruman-guest.md)). A guest on `Saruman`, VMID 141, tagged `on-demand` so that its being off is not an alert (ADR-0079), and in no backup job: the graph is one collection run from rebuilt. Its UI is TLS on a leaf from the estate's CA, reached from Hicks; the collector's upload is intra-segment, so it adds no firewall rule. The graph is a map of the lab's weaknesses and never leaves the segment; its Alloy pushes the guest's own telemetry to `alexander`. Built 2026-10-07 by [`build-the-bloodhound-guest.md`](runbooks/build-the-bloodhound-guest.md), a full clone of template 901. Alloy agent (Docker) |
| `diabolos` (10.0.30.61) | 🟢 30 | [`stacks/scratch`](../stacks/scratch) | **Not built yet**, and torn down between investigations: a DISPOSABLE copy of `stacks/soc` (Velociraptor on soc's digest; Wazuh on 5.0, where 5.0 is proved before `odin` moves, [ADR-0219](adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md)) for detonations and one-off questions, so that noise never spends `odin`'s shard budget or enters its record ([#438](https://github.com/Gerrrt/HomeLab/issues/438), [ADR-0071](adr/0071-run-disposable-investigations-on-a-guest-that-is-destroyed.md)). A guest on `Saruman`, VMID 161, created with the Proxmox tag `disposable`; the hypervisor's guest-state collector reports the tag and the guest's age, and `DisposableGuestOutlived` fires on the estate when it has existed for a fortnight, running or stopped. No Alloy, no scrape, no backup and no committed secrets: its age key and `secrets/scratch.sops.yaml` are made on the guest and destroyed with it. Built and destroyed by [`run-a-scratch-investigation.md`](runbooks/run-a-scratch-investigation.md) |
| `garuda` (10.0.30.62) | 🟢 30 | [`stacks/analyst`](../stacks/analyst) | Defense's analyst workstation: Kali Purple **without its SOC**, a seat for working the alerts `odin` raises, with CyberChef, Wireshark, and the [`dotfiles-Defense`](https://github.com/dotgibson/dotfiles-Defense) layer on `dotfiles-Debian` ([#921](https://github.com/Gerrrt/HomeLab/issues/921), [ADR-0091](adr/0091-put-a-kali-purple-analyst-workstation-on-saruman.md)). Purple's SIEM and sensor daemons stay off, because Wazuh, Zeek and Suricata already run; Defense's own `siemup` lab comes up for an exercise only. A guest on `Saruman`, VMID 162, cloned by `tofu/` from template 910 into the `analyst` pool, **always on** and not tagged `on-demand`, so a stopped `garuda` is an alert (ADR-0079), and in `golem`'s backup job, because its case notes are in no repository. Standalone, not a domain member: whoever takes the domain must not also take the notes. SSH is key-only from Hicks and `phoenix`, `sudo` asks, and it holds no GitHub write credential. Its stack is the collector alone, pushing to `alexander`. It is enrolled in `odin`'s Wazuh and Velociraptor from Debian packages staged on `odin` ([ADR-0092](adr/0092-enrol-garuda-in-odins-soc-with-debian-packages-staged-on-odin.md)); OpenVAS runs on demand and scans the domain's six only, fenced at layer 2 by an nftables `netdev` egress hook on `scan0`, the scanner's own macvlan in its own network namespace ([ADR-0093](adr/0093-run-openvas-on-garuda-on-demand-scoped-to-the-domain-by-nftables.md), [`scan-the-lab-with-openvas.md`](runbooks/scan-the-lab-with-openvas.md)). Built 2026-10-10 by [`build-the-analyst-workstation.md`](runbooks/build-the-analyst-workstation.md), a full clone of template 910. Alloy agent (Docker) |
| `dot-debian` (10.0.30.91) | 🟢 30 | *(none — a test machine)* | Built 2026-10-08. Debian 13 (trixie), cloned from `tpl-debian-13` (903), where a release of the [dotgibson dotfiles](https://github.com/dotgibson/dotfiles-core)' Debian layer is bootstrapped on a real install. A guest on `Saruman`, VMID 191, tagged `on-demand` (ADR-0079) and off between runs, rolled back to its `clean` snapshot before each one ([#920](https://github.com/Gerrrt/HomeLab/issues/920), [ADR-0090](adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md), [`test-the-dotfiles-layers.md`](runbooks/test-the-dotfiles-layers.md)). Standalone, not a domain member. No scrape, no backup: it is rebuilt from its template, and runs no Alloy |
| `dot-fedora` (10.0.30.92) | 🟢 30 | *(none — a test machine)* | Built 2026-10-08. Fedora Server 44, cloned from `tpl-fedora-server` (904), for the dotfiles' Fedora layer. A guest on `Saruman`, VMID 192, tagged `on-demand` (ADR-0079) and off between runs, rolled back to its `clean` snapshot before each one ([#920](https://github.com/Gerrrt/HomeLab/issues/920), [ADR-0090](adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md), [`test-the-dotfiles-layers.md`](runbooks/test-the-dotfiles-layers.md)). Standalone, not a domain member. No scrape, no backup: it is rebuilt from its template, and runs no Alloy |
| `dot-opensuse` (10.0.30.93) | 🟢 30 | *(none — a test machine)* | Built 2026-10-09. openSUSE Tumbleweed, cloned from `tpl-opensuse-tw` (905), for the dotfiles' openSUSE layer. A guest on `Saruman`, VMID 193, tagged `on-demand` (ADR-0079) and off between runs, rolled back to its `clean` snapshot before each one ([#920](https://github.com/Gerrrt/HomeLab/issues/920), [ADR-0090](adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md), [`test-the-dotfiles-layers.md`](runbooks/test-the-dotfiles-layers.md)). Standalone, not a domain member. No scrape, no backup: it is rebuilt from its template, and runs no Alloy |
| `dot-arch` (10.0.30.94) | 🟢 30 | *(none — a test machine)* | Built 2026-10-09. Arch Linux, cloned from `tpl-arch` (906), for the dotfiles' Arch layer. Secure Boot is off, as Arch ships no Microsoft-signed shim. A guest on `Saruman`, VMID 194, tagged `on-demand` (ADR-0079) and off between runs, rolled back to its `clean` snapshot before each one ([#920](https://github.com/Gerrrt/HomeLab/issues/920), [ADR-0090](adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md), [`test-the-dotfiles-layers.md`](runbooks/test-the-dotfiles-layers.md)). Standalone, not a domain member. No scrape, no backup: it is rebuilt from its template, and runs no Alloy |
| `dot-alpine` (10.0.30.95) | 🟢 30 | *(none — a test machine)* | Built 2026-10-09. Alpine Linux 3.24, cloned from `tpl-alpine` (907), which Packer made from Alpine's own signed cloud image, for the dotfiles' Alpine layer. Secure Boot is off. A guest on `Saruman`, VMID 195, tagged `on-demand` (ADR-0079) and off between runs, rolled back to its `clean` snapshot before each one ([#920](https://github.com/Gerrrt/HomeLab/issues/920), [ADR-0090](adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md), [`test-the-dotfiles-layers.md`](runbooks/test-the-dotfiles-layers.md)). Standalone, not a domain member. No scrape, no backup: it is rebuilt from its template, and runs no Alloy |
| `dot-gentoo` (10.0.30.96) | 🟢 30 | *(none — a test machine)* | Built 2026-10-09. Gentoo Linux on the 23.0 systemd profile, cloned from `tpl-gentoo` (908), which Packer made from Gentoo's own signed cloud image, for the dotfiles' Gentoo layer (whose default is OpenRC). Secure Boot is off. A guest on `Saruman`, VMID 196, tagged `on-demand` (ADR-0079) and off between runs, rolled back to its `clean` snapshot before each one ([#920](https://github.com/Gerrrt/HomeLab/issues/920), [ADR-0090](adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md), [`test-the-dotfiles-layers.md`](runbooks/test-the-dotfiles-layers.md)). Standalone, not a domain member. No scrape, no backup: it is rebuilt from its template, and runs no Alloy |
| `dot-nixos` (10.0.30.97) | 🟢 30 | *(none — a test machine)* | Built 2026-10-09. NixOS 26.05, cloned from `tpl-nixos` (909), which Packer installed from the minimal ISO with a committed `configuration.nix`, for the dotfiles' NixOS layer. Secure Boot is off. A guest on `Saruman`, VMID 197, tagged `on-demand` (ADR-0079) and off between runs, rolled back to its `clean` snapshot before each one ([#920](https://github.com/Gerrrt/HomeLab/issues/920), [ADR-0090](adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md), [`test-the-dotfiles-layers.md`](runbooks/test-the-dotfiles-layers.md)). Standalone, not a domain member. No scrape, no backup: it is rebuilt from its template, and runs no Alloy |
| `dot-windows` (10.0.30.98) | 🟢 30 | *(none — Windows)* | Built 2026-10-08. Windows 11 Pro, cloned from `tpl-win11-pro` (911) and left unactivated, for the dotfiles' Windows layer. A guest on `Saruman`, VMID 198, tagged `on-demand` (ADR-0079) and off between runs, rolled back to its `clean` snapshot before each one ([#920](https://github.com/Gerrrt/HomeLab/issues/920), [ADR-0090](adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md), [`test-the-dotfiles-layers.md`](runbooks/test-the-dotfiles-layers.md)). Standalone, not a domain member. No scrape, no backup: it is rebuilt from its template, and runs no Alloy |
| `phoenix` (10.0.30.70) | 🟢 30 | *(none — a toolchain host, no Docker)* | The deployment host, built 2026-09-20: a Proxmox API token, an SSH key and a checkout, so that the Packer, OpenTofu and Ansible work after [#436](https://github.com/Gerrrt/HomeLab/issues/436) has somewhere to run from. A guest on `Saruman`, placed by [ADR-0043](adr/0043-keep-the-ca-on-prometheus-and-build-phoenix-as-the-deployment-host.md), which also decides that the estate's CA key stays on `prometheus` and does not follow the toolchain here. It holds no age key and runs no continuous convergence (what it configures, it configures on demand, below); it is the WireGuard endpoint of [ADR-0042](adr/0042-terminate-the-remote-path-on-the-lab-and-route-it.md), built 2026-09-22 ([#442](https://github.com/Gerrrt/HomeLab/issues/442)); the one thing it is meant to reach that no other guest does is `8006` on `Saruman`, by a single host-firewall rule — written 2026-09-20, when [#566](https://github.com/Gerrrt/HomeLab/issues/566) enabled the firewall the build had found disabled and narrowed the `local_network` alias that was admitting the whole segment underneath it. Its Alloy pushes to `alexander`, never to VLAN 99; the build is [`build-the-jumpbox.md`](runbooks/build-the-jumpbox.md). The first toolchain on it is [`packer/`](../packer/README.md), the lab's VM templates at VMIDs 901–912, with 903–909 for the dotfiles OS layers ([ADR-0090](adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md)) ([ADR-0074](adr/0074-build-the-lab-templates-with-packer-from-phoenix.md), [`build-the-lab-templates.md`](runbooks/build-the-lab-templates.md)). The second is [`ansible/`](../ansible/README.md), which configures ADR-0029's six over SSH and touches nothing else ([ADR-0077](adr/0077-configure-the-lab-domain-with-ansible-from-phoenix.md), [#448](https://github.com/Gerrrt/HomeLab/issues/448)). Its own way in is decided by [ADR-0117](adr/0117-give-phoenix-a-key-only-sshd-and-a-default-deny-inbound-policy.md): `sshd` takes keys only, and `ufw` admits `22` from Hicks and the tunnel's peers, the tunnel's port, and `8800` from VLAN 30 for the length of a Debian or Kali template build. Applied on the host 2026-11-19 ([#1496](https://github.com/Gerrrt/HomeLab/issues/1496)). Alloy agent (native package, `scripts/deploy-agent.sh`) |
| `golem` (10.0.30.80) | 🟢 30 | *(none — an appliance, no Docker)* | Proxmox Backup Server 4.2, built 2026-10-03 by [`build-the-backup-guest.md`](runbooks/build-the-backup-guest.md) ([#485](https://github.com/Gerrrt/HomeLab/issues/485)): the lab's backups, placed by [ADR-0053](adr/0053-run-pbs-on-saruman-with-its-datastore-on-smaug-over-nfs.md). A guest on `Saruman`, VMID 180, whose only datastore, `erebor`, is `smaug`'s `erebor/pbs` over NFSv4 through one `2049` pass, with `atime` on because garbage collection depends on it, and the mountpoint made immutable so an unmounted share cannot fill the OS disk. Every backup is encrypted on `Saruman` before it leaves, with a key made on `Saruman` and copied, on 2026-10-03, into `secrets/lab.sops.yaml` and onto paper (the runbook's §7), so a lost `Saruman` does not take the backups' readability with it; `Saruman` writes through a token that can back up and cannot prune. PBS prunes (7 daily, 4 weekly, 3 monthly), collects garbage on Saturdays and verifies on Sundays; TrueNAS keeps fourteen daily snapshots of the dataset as the copy PBS cannot prune. The nightly job takes `odin`, `garuda`, `phoenix` and the domain's six, the guests tagged `backup`, `phoenix` for its OpenTofu state since [ADR-0143](adr/0143-back-up-phoenix-for-its-opentofu-state.md); `alexander`, `fenrir` and `golem` itself are rebuilt from this repository and stay out, and so does `eden`, whose graph is one collection run from rebuilt (the runbook's §8). `scripts/collect-pbs-task-state.py` publishes every job's last outcome, the snapshots' verify state and when a disk image was last restored hourly, and eight rules in `stacks/lab` read them; the first nightly run, 2026-10-03, was verified the next morning. Its Alloy pushes to `alexander`, never to VLAN 99, since 2026-10-03. Alloy agent (native package, `scripts/deploy-agent.sh`) |
| `oracle` (10.0.99.30) | 🔴 99 | [`stacks/wiki`](../stacks/wiki) | The Lemmiwinks wiki and its Postgres, since 2025-11-12 ([ADR-0011](adr/0011-keep-the-wiki-internal.md)), hand-run containers until [#251](https://github.com/Gerrrt/HomeLab/issues/251) wrote them down as a stack deployed by hand from `main`, as `smaug`'s was until [ADR-0148](adr/0148-converge-smaug-from-a-root-owned-checkout-on-the-pool.md). **Cut over 2026-10-07** ([#847](https://github.com/Gerrrt/HomeLab/issues/847), [ADR-0082](adr/0082-serve-the-wiki-over-tls-and-deploy-it-from-a-verified-checkout.md)): deployed by hand from a checkout whose signature is verified first, and served over https from a Caddy on a leaf from the estate's CA, with port 80 only redirecting ([`stacks/wiki/README.md`](../stacks/wiki/README.md#tls)); its database is pulled to `prometheus` nightly as a `pg_dump` (`make backup-wiki`, [ADR-0065](adr/0065-pull-the-wikis-database-to-prometheus-as-a-dump.md)); Alloy agent (Docker, `scripts/deploy-agent.sh`); the off-host copies of the firewall export (`make backup-firewall`), of the weekly volume sets (`make backup`, [#535](https://github.com/Gerrrt/HomeLab/issues/535)) of the media tier's state pulled off `smaug` (`make backup-nas`, [ADR-0045](adr/0045-pull-jellyfins-state-from-a-snapshot-over-ssh.md)), and of `trinity`'s nightly sensitive-tier volume sets and Immich's library ([ADR-0064](adr/0064-copy-immichs-library-to-oracle-until-the-off-estate-copy-exists.md)). The estate's host for small off-host jobs — [ADR-0015](adr/0015-give-oracle-the-off-host-jobs.md) |
| `trinity` (10.0.99.40) | 🔴 99 | [`stacks/sensitive`](../stacks/sensitive) | ADR-0008's sensitive tier on the ProDesk 600 G4 of [ADR-0034](adr/0034-run-the-sensitive-tier-on-the-prodesk-and-make-it-the-spare-hardware.md). **Built and deployed 2026-09-28** ([#404](https://github.com/Gerrrt/HomeLab/issues/404), [`build-the-sensitive-tier-host.md`](runbooks/build-the-sensitive-tier-host.md)): Ubuntu 26.04 with both disks LUKS-encrypted and the root unlocked by the TPM ([ADR-0054](adr/0054-encrypt-trinitys-disks-and-seal-the-root-key-to-the-tpm.md)), all twelve containers healthy, and since that day AdGuard is the one forwarder behind `morpheus`'s resolver ([ADR-0055](adr/0055-forward-to-adguard-alone.md)). Since 2026-11-20 it is a NUT secondary of `morpheus`, on `10.0.99.1:3493`, and halts first when the UPS runs low ([ADR-0107](adr/0107-subscribe-trinity-to-the-ups-and-bound-saruman-s-guest-stop.md)). Holding real data since 2026-09-28, Immich's first 615 photographs, which passed the #404 step 10 gate while most of it was open. The library is copied nightly to `oracle`, off-host and not off-estate ([ADR-0064](adr/0064-copy-immichs-library-to-oracle-until-the-off-estate-copy-exists.md)), and there is no copy outside the house by decision ([ADR-0122](adr/0122-drop-the-household-copy.md)). The stack: Caddy as the published HTTPS port and step-ca issuing beneath the tier's own root rather than the estate's, which is left untouched ([#129](https://github.com/Gerrrt/HomeLab/issues/129), [#130](https://github.com/Gerrrt/HomeLab/issues/130), [ADR-0037](adr/0037-give-the-sensitive-tier-its-own-root-and-issue-beneath-it-over-acme.md)), with AdGuard Home behind Caddy and publishing 53 to the firewall's forwarder alone ([#135](https://github.com/Gerrrt/HomeLab/issues/135), [ADR-0010](adr/0010-keep-the-resolver-on-the-gateway.md)); Home Assistant ([#134](https://github.com/Gerrrt/HomeLab/issues/134)), Immich — four containers behind Caddy with a memory limit on each ([#132](https://github.com/Gerrrt/HomeLab/issues/132)) — Paperless-ngx with a Postgres and a Valkey of its own ([#133](https://github.com/Gerrrt/HomeLab/issues/133)) and Vaultwarden ([#131](https://github.com/Gerrrt/HomeLab/issues/131)) run beside them, with the household's address `home.matrix.elysium` ([#137](https://github.com/Gerrrt/HomeLab/issues/137)) — Homepage until [ADR-0103](adr/0103-retire-homepage-and-serve-the-household-page-from-glance.md) made it a page of Glance's, and Glance's start page since [ADR-0217](adr/0217-retire-the-household-and-garrett-pages-from-glance.md) retired that page. ntfy ([#136](https://github.com/Gerrrt/HomeLab/issues/136)) is the in-house receiver for Alertmanager's three real channels, **deployed and cut over 2026-09-29** by [`verify-the-alert-path.md`](runbooks/verify-the-alert-path.md#cutting-over-to-the-in-house-ntfy), with `urgent` and `security` also sent to ntfy.sh for a phone away from home. Miniflux, a feed reader with a Postgres of its own, is the tier's first service beyond ADR-0008's nine, **deployed 2026-09-29** ([#147](https://github.com/Gerrrt/HomeLab/issues/147), [ADR-0057](adr/0057-add-miniflux-to-the-sensitive-tier-with-its-fetcher-kept-off-winterfell.md)): the first container here to reach outward on a timer, with its fetcher refused every private address. Memos, the household's notes, is the second, decided by [ADR-0059](adr/0059-add-memos-to-the-sensitive-tier-for-notes-and-keep-documentation-in-docs.md) ([#145](https://github.com/Gerrrt/HomeLab/issues/145)) and deployed behind Caddy the same day, all sixteen containers healthy after that `make up`. Miniflux holds no real data; Memos holds the household's first real notes since 2026-10-22, with the nightly volume set on `oracle` its only copy off the host. Mealie, the household's recipes at `recipes.matrix.elysium`, is the third, **deployed 2026-09-29** ([#146](https://github.com/Gerrrt/HomeLab/issues/146), [ADR-0060](adr/0060-add-mealie-to-the-sensitive-tier-as-recipes.md)), behind the same Caddy with no new rule, its URL import refused every private address. linkding, a bookmark manager, is the fourth, **deployed 2026-09-29** ([#144](https://github.com/Gerrrt/HomeLab/issues/144), [ADR-0061](adr/0061-add-linkding-to-the-sensitive-tier-behind-one-factor.md)). Actual ([#142](https://github.com/Gerrrt/HomeLab/issues/142)), the household's budget, is the fifth beyond ADR-0008's nine, **deployed 2026-09-29** ([ADR-0062](adr/0062-add-actual-to-the-sensitive-tier.md)), claimed from SOPS before its first start. The gate it waited on for real data, #404 step 10's off-estate copy, was dropped by [ADR-0122](adr/0122-drop-the-household-copy.md); its copies are the tier's nightly encrypted volume sets, on the host and on `oracle`. Stirling-PDF, the household's PDF editor at `pdf.matrix.elysium`, is the sixth, **deployed 2026-09-29** ([#143](https://github.com/Gerrrt/HomeLab/issues/143), [ADR-0063](adr/0063-add-stirling-pdf-to-the-sensitive-tier-and-keep-its-documents-in-memory.md)): its documents live on a tmpfs and never reach a disk. Wealthfolio, the household's investments and net worth at `wealthfolio.matrix.elysium`, is the seventh, decided by [ADR-0177](adr/0177-add-wealthfolio-to-the-sensitive-tier-for-investments.md) **deployed 2026-12-04** ([#2059](https://github.com/Gerrrt/HomeLab/issues/2059)): one password, its database encrypted under a key kept with the backups, and Wealthfolio Connect, the AI assistant, addons and custom price providers off. Its MCP server is on since [ADR-0220](adr/0220-turn-on-wealthfolios-mcp-server-for-the-households-own-tools.md), for the household's own tools, each call behind a scoped token made from the signed-in UI. Glance, the operator's browser start page at `start.matrix.elysium`, is **deployed 2026-10-21** ([#1223](https://github.com/Gerrrt/HomeLab/issues/1223), [ADR-0098](adr/0098-add-glance-as-the-operators-start-page-beside-homepage.md)): the estate's alerts, probes and targets read from `prometheus` with the reader token, and feeds read from a Miniflux user of its own. Since [ADR-0100](adr/0100-grow-glance-into-a-homelab-page-and-keep-the-operators-lists-in-sops.md) it has a page per subject — Home, Read, Listen, Watch, Sports, Markets, Homelab, Network & Storage and Maintenance — the estate's read from `prometheus`, and the operator's own lists come from SOPS. It also answers at `home.matrix.elysium`, the household's address, since [ADR-0217](adr/0217-retire-the-household-and-garrett-pages-from-glance.md) retired the Household page that took over from Homepage under [ADR-0103](adr/0103-retire-homepage-and-serve-the-household-page-from-glance.md). The office wall page, static files under `wall/` that Caddy serves at `wall.matrix.elysium` with fourteen fixed Prometheus questions, Alertmanager's alert list ([ADR-0202](adr/0202-let-the-reader-token-read-alertmanagers-alert-list.md)) and twenty Home Assistant entities behind it (most of them template sensors from its own `wall_*.yaml` packages), is **deployed 2026-11-17** for `heimdall`'s kiosk ([ADR-0119](adr/0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md)), with its host override on `morpheus` and a blackbox probe, `wall`. Mosquitto and ring-mqtt bring the Ring Alarm into Home Assistant, the broker on an internal network that only those two join, **deployed 2026-10-22** ([ADR-0104](adr/0104-bring-the-ring-alarm-into-home-assistant-through-ring-mqtt.md)). Alloy agent (Docker, `scripts/deploy-agent.sh`), pushing to `prometheus` like `oracle`'s |
| `smaug` (10.0.40.30) | 🟡 40 | [`stacks/media`](../stacks/media) | [ADR-0008](adr/0008-place-services-by-data-trust.md)'s media tier on the ThinkServer TS150 of [#413](https://github.com/Gerrrt/HomeLab/issues/413), placed and addressed by [ADR-0016](adr/0016-open-casabonita-inward-and-keep-it-terminal-outward.md) and running TrueNAS rather than Ubuntu Server by [ADR-0040](adr/0040-run-truenas-on-smaug-and-keep-the-media-stack-in-this-repository.md). **Built, pooled and deployed**: TrueNAS on its boot SSD, the static above since 2026-09-16, its inbound rules verified in position (four that day; [`network.md`](network.md#casabonita--vlan-40--media) counts them now), the mirror `erebor` since 2026-09-18 and this stack running on it since 2026-09-19 — from a copy of the compose file on the pool, brought up with `docker compose` under TrueNAS's own Docker ([`build-the-nas.md`](runbooks/build-the-nas.md) §6). Jellyfin, publishing 8096 to the segment because the televisions reach it natively and no firewall rule is involved at all ([#138](https://github.com/Gerrrt/HomeLab/issues/138)); and Audiobookshelf on 13378, **deployed 2026-09-29**, whose clients are phones on Hicks and which therefore brought a fifth inbound rule by ADR-0050's count, the seventh to exist ([#140](https://github.com/Gerrrt/HomeLab/issues/140), [ADR-0050](adr/0050-add-audiobookshelf-to-the-media-tier-behind-a-fifth-hicks-pass.md)). And Navidrome on 4533 for music, **deployed 2026-09-30** on the same terms, whose Hicks pass was created 2026-09-22, ahead of the service and of Audiobookshelf's ([#141](https://github.com/Gerrrt/HomeLab/issues/141)). The `media` share gets a Hicks pass on `445` for workstations, used by a second SMB user, `samwise`, so the televisions' `bilbo` stays theirs; it was **created on 2026-09-23** ([#523](https://github.com/Gerrrt/HomeLab/issues/523), [ADR-0051](adr/0051-let-hicks-workstations-mount-the-media-share-as-a-user-of-their-own.md)). Scraped by `prometheus` on `9100`; it pushes nothing, and runs no Alloy — the estate's first scraped host, and the reason [#256](https://github.com/Gerrrt/HomeLab/issues/256) was more than a line of YAML. That issue settled the fork TrueNAS opened in it: `node_exporter`, as a digest-pinned container in this stack rather than TrueNAS's own endpoint, so the existing `99 → 40:9100` pass, the `host-overview` dashboard and seven rules in `host.rules.yaml` all keep working unchanged. MakeMKV, the disc ripper, is in the file behind the compose profile `rip` and is **deployed 2026-11-28**: it reads this host's DVD-RW and writes only into `erebor/media/rips`, runs only while someone is ripping, and is reached from Hicks on `5800` through a pass §6.11 created ([ADR-0114](adr/0114-rip-discs-on-smaug-with-makemkv-started-only-to-rip.md)). `cdrip`, whipper for audio CDs, reads the same drive behind the profile `cd`, as a one-shot run from the shell with no port, and is one of the estate's three images built rather than pulled, with `prometheus`'s decoy and login probe ([ADR-0147](adr/0147-build-the-cd-ripper-on-smaug-from-debians-whipper.md)). The stack converges on `main` hourly from a root-owned checkout on the pool, run by TrueNAS's cron ([ADR-0148](adr/0148-converge-smaug-from-a-root-owned-checkout-on-the-pool.md), [`converge-the-host.md`](runbooks/converge-the-host.md)). The `node` job and `prometheus/targets/node.yaml` are live, and the target with them since 2026-09-19, once the exporter answered from the pool. SMART reaches the same scrape by [ADR-0047](adr/0047-collect-smaug-smart-through-a-root-cron-and-the-textfile-collector.md): a root cron job in TrueNAS's UI runs the estate's collector and the exporter serves the file — still no agent, still nothing initiating from 40 — and patch state is deliberately not collected on an appliance ([#483](https://github.com/Gerrrt/HomeLab/issues/483)) |
| `bahamut` (10.0.30.50) | 🟢 30 | *(none — Windows)* | Windows Server 2025 domain controller, PDC emulator and DNS for `ad.matrix.elysium` — Tier 0. Static, because every member finds a DC through DNS and the DCs *are* the DNS. Built by hand 2026-09-24 to 2026-09-25 ([#414](https://github.com/Gerrrt/HomeLab/issues/414)), rebuilt from the templates on 2026-10-07 ([#448](https://github.com/Gerrrt/HomeLab/issues/448)), and promoted for `ad.matrix.elysium`. Scraped by `alexander` on `9182`; it pushes nothing, and runs no Alloy ([ADR-0029](adr/0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md)) |
| `leviathan` (10.0.30.51) | 🟢 30 | *(none — Windows)* | Windows Server 2025 second domain controller and DNS — Tier 0. Static, for the same reason. Built by hand 2026-09-24 to 2026-09-25 ([#414](https://github.com/Gerrrt/HomeLab/issues/414)), rebuilt from the templates on 2026-10-07 ([#448](https://github.com/Gerrrt/HomeLab/issues/448)), and promoted for `ad.matrix.elysium`. Scraped by `alexander` on `9182`; it pushes nothing, and runs no Alloy ([ADR-0029](adr/0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md)) |
| `titan` (10.0.30.52) | 🟢 30 | *(none — Windows)* | Windows Server 2025 file and member server — the shares, and the NTLM relay target that only exists because 2025 requires outbound SMB signing and not inbound — Tier 1. Built by hand 2026-09-24 to 2026-09-25 ([#414](https://github.com/Gerrrt/HomeLab/issues/414)), rebuilt from the templates on 2026-10-07 ([#448](https://github.com/Gerrrt/HomeLab/issues/448)), and joined to `ad.matrix.elysium`. Scraped by `alexander` on `9182`; it pushes nothing, and runs no Alloy ([ADR-0029](adr/0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md)) |
| `ramuh` (10.0.30.53) | 🟢 30 | *(none — Windows)* | Windows Server 2025 application server — the service account whose SPN names a SQL service here, so Kerberoasting has something to roast; the service itself is not installed, as the roast needs only the SPN — Tier 1. Built by hand 2026-09-24 to 2026-09-25 ([#414](https://github.com/Gerrrt/HomeLab/issues/414)), rebuilt from the templates on 2026-10-07 ([#448](https://github.com/Gerrrt/HomeLab/issues/448)), and joined to `ad.matrix.elysium`. Scraped by `alexander` on `9182`; it pushes nothing, and runs no Alloy ([ADR-0029](adr/0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md)) |
| `carbuncle` (10.0.30.54) | 🟢 30 | *(none — Windows)* | Windows 11 Pro endpoint — Tier 2, installed and activated on a purchased key (reported 2026-09-26). Runs per session, not continuously. Joined to `ad.matrix.elysium` by [`build-the-lab-domain.md`](runbooks/build-the-lab-domain.md) ([#414](https://github.com/Gerrrt/HomeLab/issues/414)). Scraped by `alexander` on `9182`; it pushes nothing, and runs no Alloy ([ADR-0029](adr/0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md)) |
| `siren` (10.0.30.55) | 🟢 30 | *(none — Windows)* | Windows 11 Pro endpoint — Tier 2, installed and activated on a purchased key (reported 2026-09-26). Runs per session, not continuously. Joined to `ad.matrix.elysium` by [`build-the-lab-domain.md`](runbooks/build-the-lab-domain.md) ([#414](https://github.com/Gerrrt/HomeLab/issues/414)). Scraped by `alexander` on `9182`; it pushes nothing, and runs no Alloy ([ADR-0029](adr/0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md)) |
| `fimbulwinter` (10.0.30.31) | 🟢 30 | [`stacks/bloodhound`](../stacks/bloodhound) | The range's own BloodHound CE, always on: a guest on `gandalf`, VMID 131, from template 901, whose Caddy admits Hicks and `ragnarok` alone so that `ragnarok`'s collections load as they are written. Built 2026-12-15 by [`build-fimbulwinter.md`](runbooks/build-fimbulwinter.md) ([ADR-0213](adr/0213-give-the-range-its-own-bloodhound-guest-and-ship-zips-to-it.md)) |
| `ragnarok` (10.0.30.32) | 🟢 30 | *(none)* | The range's attack VM, Kali Linux Rolling, VMID 130 on `gandalf`: an XFCE desktop reached over RDP from Hicks, dual-homed with `172.30.30.10` on `vmbr1`, and always on ([ADR-0116](adr/0116-build-the-range-attack-vm-with-opentofu-and-prove-it-with-a-script.md), [ADR-0209](adr/0209-keep-ragnarok-on-as-a-desktop-that-reaches-hackthebox.md)) |
| `gjallarhorn` (10.0.30.33) | 🟢 30 | *(none)* | A durable Sliver team server on demand, VMID 132 on `gandalf` from template 901, dialling out over WireGuard to a disposable cloud redirector ([ADR-0214](adr/0214-run-a-durable-sliver-team-server-behind-cloud-redirectors.md), [`build-gjallarhorn.md`](runbooks/build-gjallarhorn.md)) |
| `devbox-linux` (10.0.50.30) | Hicks, 50 | *(none)* | Offensive dev workstation, Ubuntu 26.04 LTS, on demand: a guest on `Saruman`'s VLAN-50 bridge `vmbr2`, so it sits on Hicks rather than the range ([ADR-0216](adr/0216-put-the-offensive-dev-vms-on-hicks-not-the-range.md)) |
| `devbox-win` (10.0.50.31) | Hicks, 50 | *(none)* | Its Windows 11 twin with Visual Studio, on demand, on the same bridge ([ADR-0216](adr/0216-put-the-offensive-dev-vms-on-hicks-not-the-range.md)) |
| `heimdall` (10.0.50.15) | Hicks, 50 | *(none)* | Raspberry Pi 5 in the basement showing the wall dashboard ([`build-heimdall.md`](runbooks/build-heimdall.md)) |

One directory per stack, not one per service. A stack is the unit that gets
deployed together; a second host means a second directory under `stacks/`, not a
re-shard of everything. Reasoning in
[ADR-0004](adr/0004-one-compose-stack-per-host.md).

## Ports

| Service | Port | Bound to | Notes |
| --- | --- | --- | --- |
| Grafana | 3000 | `${BIND_ADDR}` | The main UI meant to be opened by a human — `https://`, on a lab-CA certificate a browser will warn about until you trust `certificates/ca.pem` |
| speedtest-tracker | 443 | `${BIND_ADDR}` | Published on the host as `SPEEDTEST_PORT`, 8443 by default. The speed-test history UI (#914), `https://` on its own lab-CA leaf, behind the app's login. `/prometheus` and `/api/healthcheck` answer without it — see [security.md](security.md#hardening-applied-to-the-stack). Prometheus scrapes port 80 on the `speedtest` network instead |
| Caddy (ingest proxy) | 9090 | `${INGEST_BIND_ADDR}` | Where the agents on `oracle`, `trinity`, `Saruman` and `gandalf` remote-write, and where Glance and Home Assistant query. `https://` on a lab-CA leaf every client verifies ([ADR-0086](adr/0086-serve-the-ingest-ports-over-tls-under-the-estate-ca.md)), a bearer token per client, and a path allowlist per role; see [ADR-0067](adr/0067-authenticate-the-ingest-ports-with-a-token-per-client.md) |
| Caddy (ingest proxy) | 3100 | `${INGEST_BIND_ADDR}` | Where the same agents push logs, `gandalf`'s excepted, as it is metrics-only; `https://` on the same leaf. Loki's delete API is refused to every token |
| Prometheus | 9090 | `127.0.0.1` | Unauthenticated, so loopback only; off-host clients come through the ingest proxy |
| Loki | 3100 | `127.0.0.1` | Unauthenticated, so loopback only; off-host clients come through the ingest proxy |
| Alertmanager | 9093 | `127.0.0.1` | Nothing off-host uses it; silences are made on this host, with `amtool` or `curl` over loopback |
| Alloy | 12345 | `127.0.0.1` | Debug UI, deliberately not exposed |
| Alloy syslog (TLS) | 6514/tcp | `${INGEST_BIND_ADDR}` | The network syslog receiver, and its only port. morpheus's own client certificate is required and pinned, so no other certificate passes, and lines from any address `syslog.alloy` does not name are dropped (#844). The UDP listener on 1514, with 514 mapped to it, was removed: a UDP source can be forged from VLAN 99 (#1049) |
| OpenCanary decoy | 21 | `${INGEST_BIND_ADDR}` | FTP decoy. Nothing uses it: a login attempt is the alert `DecoyTouched` (a bare connect logs only on telnet 23, SSH 2222 and MySQL 3306) ([ADR-0187](adr/0187-put-an-opencanary-decoy-on-the-management-segment.md)) |
| OpenCanary decoy | 23 | `${INGEST_BIND_ADDR}` | Telnet decoy, as 21 |
| OpenCanary decoy | 80 | `${INGEST_BIND_ADDR}` | Web login decoy, as 21 |
| OpenCanary decoy | 1433 | `${INGEST_BIND_ADDR}` | MSSQL decoy, as 21 |
| OpenCanary decoy | 2222 | `${INGEST_BIND_ADDR}` | SSH decoy, as 21; the real `sshd` is on 22 |
| OpenCanary decoy | 3306 | `${INGEST_BIND_ADDR}` | MySQL decoy, as 21 |
| OpenCanary decoy | 3389 | `${INGEST_BIND_ADDR}` | RDP decoy, as 21 |
| OpenCanary decoy | 5900 | `${INGEST_BIND_ADDR}` | VNC decoy, as 21 |
| OpenCanary decoy | 6379 | `${INGEST_BIND_ADDR}` | Redis decoy, as 21 |
| snmp-exporter | 9116 | *compose network only* (`observability`) | Never published to a host interface |
| blackbox-exporter | 9115 | *compose network only* (`observability`) | Never published — an open prober is an SSRF primitive |
| docker-socket-proxy | 2375 | *compose network only* (`socket-proxy`) | Never published, and its network is internal and shared with Alloy alone — it holds the Docker socket, and an open one is root on this host |

A port is published only when something off this host uses it
([ADR-0012](adr/0012-publish-only-ports-with-an-off-host-consumer.md)). The
decoy's nine are the one kind published for no legitimate consumer at all,
which is what makes a connection to one an alert
([ADR-0187](adr/0187-put-an-opencanary-decoy-on-the-management-segment.md)). Grafana
and speedtest-tracker are opened in a browser from Hicks, the syslog receiver takes pushes from
`morpheus`, and the ingest proxy takes metrics and logs from the Alloy agents
on `oracle`, `trinity` and `Saruman`, and metrics alone from `gandalf`'s. Alertmanager has no such client, so it
binds to `127.0.0.1`; silences are made on this host, over loopback.

### Networks inside the stack

The stack is split across six Docker bridges, so each service shares a
network only with the peers it talks to. The two apps published to Hicks,
Grafana and speedtest-tracker, share none with Alertmanager or the socket
proxy.

| Network | Members | Why |
| --- | --- | --- |
| `observability` | prometheus, alertmanager, loki, ingest proxy, ingest relay, snmp-exporter, blackbox-exporter, alloy | The core: scrapes, pushes, the ingest proxy's upstreams (the relay for pushes, [ADR-0149](adr/0149-bind-each-ingest-token-to-its-host-through-a-relay.md)), Loki's ruler and blackbox's probe of Alertmanager |
| `grafana` | grafana, prometheus, loki, renderer | Grafana's two datasources, and the screenshot renderer, which calls Grafana back |
| `speedtest` | speedtest-tracker, prometheus | Prometheus's scrape of `/prometheus` on port 80 |
| `probe` | probe | None in the stack. The login journeys, and the wall and Glance render journeys, reach trinity's Caddy by name through the host, as blackbox does; off behind the `journeys` profile until its accounts exist ([ADR-0163](adr/0163-prove-household-logins-with-a-browser-probe.md)) |
| `decoy` | opencanary | None in the stack: the one container built to be attacked shares a bridge with nothing, so it cannot reach Loki, Prometheus or the socket proxy ([ADR-0187](adr/0187-put-an-opencanary-decoy-on-the-management-segment.md)) |
| `socket-proxy` | docker-socket-proxy, alloy | Internal, with no route out. Alloy's Docker API reads, as on `oracle` |

Grafana has no Alertmanager datasource. What is firing shows in each
dashboard's alert table, which reads Prometheus's `ALERTS` series. Loki's
delete API is off, so Grafana's network reaches Loki's queries and pushes
only. `stacks/observability/compose.yaml` states each member's peer beside
the `networks:` block.

`alexander`'s lab stack is split the same way, across three bridges. Grafana
and the lab's ingest proxy, the two services published off that host, share
none with the socket proxy or Alloy.

| Network | Members | Why |
| --- | --- | --- |
| `lab` | prometheus, loki, alloy | Alloy's pushes and Prometheus's scrape of Alloy |
| `grafana` | grafana, prometheus, loki, ingest proxy, ingest relay | Grafana's two datasources, Prometheus's scrapes of Grafana and the relay, the ingest proxy's upstreams (the relay for pushes, [ADR-0149](adr/0149-bind-each-ingest-token-to-its-host-through-a-relay.md)), and the relay's writes |
| `socket-proxy` | docker-socket-proxy, alloy | Internal, with no route out. Alloy's Docker API reads |

The lab's Loki has its delete API off too. `stacks/lab/compose.yaml` states
each member's peer beside its `networks:` block.

A published port must also say what a client has to prove before it is served
([ADR-0067](adr/0067-authenticate-the-ingest-ports-with-a-token-per-client.md)).
Grafana and speedtest-tracker want a login. The ingest proxy wants a bearer token: one per agent,
which can push and do nothing else, and one reader token, which can query and
read Alertmanager's alert list
([ADR-0202](adr/0202-let-the-reader-token-read-alertmanagers-alert-list.md)),
and do nothing else. Neither role reaches Prometheus's admin API or Loki's delete
API. Prometheus and Loki themselves authenticate nothing, so they are published
on `127.0.0.1` only. That keeps the host's own timers and the runbooks'
`curl localhost:9090` working, and a local user on this host is past anything
a token could stop anyway.

`BIND_ADDR` governs Grafana and speedtest-tracker, and it is `10.0.99.20`, the
host's VLAN 99 address. It is set in `stacks/observability/.env.example` —
`.env` is regenerated from that file on every `make up`, so the committed value
is the deployed one. Until 2026-12 it was `0.0.0.0`. That changed nothing while
the host has one interface, already on VLAN 99, but an interface added later
would have carried both UIs with it.

`INGEST_BIND_ADDR` is the proxy's, and it is `10.0.99.20`, never a wildcard.
Docker cannot publish `0.0.0.0:9090` while Prometheus holds `127.0.0.1:9090`,
because a wildcard bind covers loopback.

## Reference diagrams

The Mermaid diagrams above render inline, diff as text, and cannot drift out
of sync with the repo without a visible change. The SVG below is the detailed
drawing, and it is text too.

- [Current network diagram](diagrams/current/network.svg) — the physical and
  logical drawing: rack, firewall, switch, and every addressed host by
  segment, in the rack colours. It is hand-written SVG, so it diffs as text
  and is edited in the same pull request as the `network.md` row it restates
  ([`diagrams/README.md`](diagrams/README.md)). Where the two disagree,
  [`network.md`](network.md) is right.
- [Previous topology export](diagrams/previous/matrix_elysium.png), 2025 —
  its editable source was lost, so it could never be corrected, and it
  predates the rack colour scheme, the household tier, the NAS and the lab
  guests. Kept for comparison.
- [Older topology](diagrams/previous/Network_Diagram.png)
