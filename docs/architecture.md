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
cross a segment boundary, and [`network.md`](network.md)'s *Reaches* column is
the full list. Everything else is default deny:

- **Trusted workstations** reach management on a named list above a logged
  block, and all of the lab by a rule that says so
  ([ADR-0031](adr/0031-narrow-hicks-to-a-named-list-on-winterfell-and-leave-the-lab-open.md)).
- **The observability host** polls the iLO and the switch over SNMP and scrapes
  `smaug`'s `node_exporter`. The two lab hypervisors' own agents push to it,
  `gandalf`'s metrics only; no guest's does.
- **IoT, media and guest** are terminal outbound: nothing on them starts a
  connection to another segment. Inbound, management reaches named ports on IoT
  and media, the trusted segment named ports on media, and `trinity` the Hue
  bridge and the HomePods on IoT.
- **The switch LAN** (`10.7.7.0/24`, untagged), which the diagram cannot draw,
  blocks every VLAN and passes only DNS, NTP, the switch's syslog to the
  firewall and the internet
  ([ADR-0127](adr/0127-relay-neos-log-through-morpheus.md)). Winterfell reaches
  it only through named passes
  ([ADR-0025](adr/0025-close-the-switch-lan-to-winterfell.md)). The only IPv6 it
  passes is the anti-lockout rule's, to the firewall's own link-local address.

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
  and `auth.log`, then pushes to Loki and remote-writes to Prometheus. One
  `alloy/` directory is the source for every host — `config.alloy` (metrics) on every host,
  `logs.alloy` with it except on a metrics-only host like `gandalf` ([ADR-0126](adr/0126-monitor-gandalf-now-that-it-stays-on.md)),
  `docker.alloy` where there is a Docker socket, `syslog.alloy` only here — and
  `scripts/deploy-agent.sh` ships the right subset, in a container or as the
  native package; only the endpoint variables differ. An agent keeps the config
  and image of the last time that script ran against it: converge does not
  deploy agents, so after a change here a host can lag until someone re-runs it.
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
| `prometheus` (10.0.99.20) | 🔴 99 | [`stacks/observability`](../stacks/observability) | The estate's metrics, logs, alerts and dashboards, its Alloy agent, the ingest proxy and relay, and the decoy ([ADR-0187](adr/0187-put-an-opencanary-decoy-on-the-management-segment.md)). The renderer and the login probe run only when called |
| `Saruman` (10.0.30.20) | 🟢 30 | *(none — and none intended)* | Proxmox VE 9, hosting twenty-six guests. No Docker, by decision: it would rewrite the iptables its own firewall relies on ([ADR-0014](adr/0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md)). Alloy agent (native package) |
| `gandalf` (10.0.30.30) | 🟢 30 | *(none — and none intended)* | Proxmox VE 9, the offensive range, always on ([ADR-0125](adr/0125-keep-gandalf-on-and-stop-ragnarok-on-a-timer.md)). Its targets sit on the portless `vmbr1` ([`build-the-playground.md`](runbooks/build-the-playground.md), [`build-the-range-targets.md`](runbooks/build-the-range-targets.md)) |
| `alexander` (10.0.30.40) | 🟢 30 | [`stacks/lab`](../stacks/lab) | The lab's own Prometheus, Loki and Grafana, which never remote-write to VLAN 99 ([ADR-0020](adr/0020-run-the-lab-stack-in-a-guest-with-its-own-prometheus.md)). A guest on `Saruman`. Alloy agent (Docker) |
| `odin` (10.0.30.60) | 🟢 30 | [`stacks/soc`](../stacks/soc) | Wazuh and Velociraptor ([ADR-0030](adr/0030-give-the-security-tooling-its-own-guest-and-its-own-stack.md), [`build-the-soc-guest.md`](runbooks/build-the-soc-guest.md)). A guest on `Saruman`. Alloy agent (Docker), pushing to `alexander` |
| `fenrir` (10.0.30.90) | 🟢 30 | [`stacks/sensor`](../stacks/sensor) | Zeek on a `tc` mirror of the lab bridge ([ADR-0068](adr/0068-mirror-the-lab-bridge-to-zeek-with-tc-not-open-vswitch.md), [`build-the-sensor-guest.md`](runbooks/build-the-sensor-guest.md)). A guest on `Saruman`. Alloy agent (Docker), pushing to `alexander` |
| `eden` (10.0.30.41) | 🟢 30 | [`stacks/bloodhound`](../stacks/bloodhound) | BloodHound CE for the lab domain, off between sessions ([ADR-0081](adr/0081-run-bloodhound-ce-on-a-saruman-guest.md), [`build-the-bloodhound-guest.md`](runbooks/build-the-bloodhound-guest.md)). A guest on `Saruman`. Alloy agent (Docker) |
| `diabolos` (10.0.30.61) | 🟢 30 | [`stacks/scratch`](../stacks/scratch) | **Not built yet**, and destroyed after each use: a disposable copy of `stacks/soc` ([ADR-0071](adr/0071-run-disposable-investigations-on-a-guest-that-is-destroyed.md), [`run-a-scratch-investigation.md`](runbooks/run-a-scratch-investigation.md)). A guest on `Saruman`. No Alloy |
| `garuda` (10.0.30.62) | 🟢 30 | [`stacks/analyst`](../stacks/analyst) | The analyst workstation, Kali Purple without its SOC, always on ([ADR-0091](adr/0091-put-a-kali-purple-analyst-workstation-on-saruman.md), [`build-the-analyst-workstation.md`](runbooks/build-the-analyst-workstation.md)). A guest on `Saruman`. Alloy agent (Docker) |
| `dot-bazzite` (10.0.30.87) | 🟢 30 | *(none — a test machine)* | Bazzite 45 with KDE, from its live image, made by hand, not in `tofu/`. A dotfiles test guest on `Saruman` |
| `dot-void` (10.0.30.88) | 🟢 30 | *(none — a test machine)* | Void Linux (glibc), from its ROOTFS archive, made by hand, not in `tofu/`. A dotfiles test guest on `Saruman` |
| `dot-freebsd` (10.0.30.89) | 🟢 30 | *(none — a test machine)* | FreeBSD 15.2, from its cloud image, made by hand, not in `tofu/`. A dotfiles test guest on `Saruman` |
| `dot-debian` (10.0.30.91) | 🟢 30 | *(none — a test machine)* | Debian 13, from `tpl-debian-13` (903). A dotfiles test guest on `Saruman` |
| `dot-fedora` (10.0.30.92) | 🟢 30 | *(none — a test machine)* | Fedora Server 44, from `tpl-fedora-server` (904). A dotfiles test guest on `Saruman` |
| `dot-opensuse` (10.0.30.93) | 🟢 30 | *(none — a test machine)* | openSUSE Tumbleweed, from `tpl-opensuse-tw` (905). A dotfiles test guest on `Saruman` |
| `dot-arch` (10.0.30.94) | 🟢 30 | *(none — a test machine)* | Arch Linux, from `tpl-arch` (906), Secure Boot off. A dotfiles test guest on `Saruman` |
| `dot-alpine` (10.0.30.95) | 🟢 30 | *(none — a test machine)* | Alpine Linux 3.24, from `tpl-alpine` (907), Secure Boot off. A dotfiles test guest on `Saruman` |
| `dot-gentoo` (10.0.30.96) | 🟢 30 | *(none — a test machine)* | Gentoo Linux on the systemd profile, from `tpl-gentoo` (908), Secure Boot off. A dotfiles test guest on `Saruman` |
| `dot-nixos` (10.0.30.97) | 🟢 30 | *(none — a test machine)* | NixOS 26.11, from `tpl-nixos` (909), Secure Boot off. A dotfiles test guest on `Saruman` |
| `dot-windows` (10.0.30.98) | 🟢 30 | *(none — Windows)* | Windows 11 Pro, from `tpl-win11-pro` (911), unactivated. A dotfiles test guest on `Saruman` |
| `phoenix` (10.0.30.70) | 🟢 30 | *(none — a toolchain host, no Docker)* | The deployment host for `packer/`, `tofu/` and `ansible/`, and the WireGuard endpoint ([ADR-0043](adr/0043-keep-the-ca-on-prometheus-and-build-phoenix-as-the-deployment-host.md), [`build-the-jumpbox.md`](runbooks/build-the-jumpbox.md)). A guest on `Saruman`. Alloy agent (native package) |
| `golem` (10.0.30.80) | 🟢 30 | *(none — an appliance, no Docker)* | Proxmox Backup Server, its datastore on `smaug` over NFS ([ADR-0053](adr/0053-run-pbs-on-saruman-with-its-datastore-on-smaug-over-nfs.md), [`build-the-backup-guest.md`](runbooks/build-the-backup-guest.md)). A guest on `Saruman`. Alloy agent (native package) |
| `oracle` (10.0.99.30) | 🔴 99 | [`stacks/wiki`](../stacks/wiki) | The household wiki and its Postgres ([ADR-0011](adr/0011-keep-the-wiki-internal.md)), and the off-host backup copies ([ADR-0015](adr/0015-give-oracle-the-off-host-jobs.md)). Alloy agent (Docker) |
| `trinity` (10.0.99.40) | 🔴 99 | [`stacks/sensitive`](../stacks/sensitive) | The household's services and DNS filter, behind their own CA ([ADR-0034](adr/0034-run-the-sensitive-tier-on-the-prodesk-and-make-it-the-spare-hardware.md), [`build-the-sensitive-tier-host.md`](runbooks/build-the-sensitive-tier-host.md)). Alloy agent (Docker) |
| `smaug` (10.0.40.30) | 🟡 40 | [`stacks/media`](../stacks/media) | TrueNAS and the media tier ([ADR-0040](adr/0040-run-truenas-on-smaug-and-keep-the-media-stack-in-this-repository.md), [`build-the-nas.md`](runbooks/build-the-nas.md)). `prometheus` scrapes its `node_exporter` on `9100`; it pushes nothing and runs no Alloy |
| `bahamut` (10.0.30.50) | 🟢 30 | *(none — Windows)* | Windows Server 2025 domain controller, PDC emulator and DNS. Tier 0. Static, because members find a DC through DNS |
| `leviathan` (10.0.30.51) | 🟢 30 | *(none — Windows)* | Windows Server 2025, the second domain controller and DNS. Tier 0. Static, for the same reason |
| `titan` (10.0.30.52) | 🟢 30 | *(none — Windows)* | Windows Server 2025 file server, and the NTLM relay target: 2025 requires SMB signing outbound, not inbound. Tier 1 |
| `ramuh` (10.0.30.53) | 🟢 30 | *(none — Windows)* | Windows Server 2025 application server, for the service account that Kerberoasting roasts. The SQL service its SPN names is not installed. Tier 1 |
| `carbuncle` (10.0.30.54) | 🟢 30 | *(none — Windows)* | Windows 11 Pro endpoint, run per session. Tier 2 |
| `siren` (10.0.30.55) | 🟢 30 | *(none — Windows)* | Windows 11 Pro endpoint, run per session. Tier 2 |
| `ixion` (10.0.30.57) | 🟢 30 | *(none)* | **Not built yet**: Ubuntu, the domain's one Linux member, always on, for keytab, ticket cache and sudo exercises ([ADR-0251](adr/0251-join-a-linux-host-to-the-lab-domain.md)). Tier 1. No Alloy |
| `zodiark` (10.0.30.58) | 🟢 30 | *(none — Windows)* | **Not built yet**: Windows Server 2025, the one domain controller of a second forest, `ivalice.internal`, always on. Its trust with the lab domain is a switch, off by default ([ADR-0249](adr/0249-build-the-second-forest-as-one-dc-with-the-trust-as-a-switch.md)). A guest on `Saruman`. No Alloy |
| `fimbulwinter` (10.0.30.31) | 🟢 30 | [`stacks/bloodhound`](../stacks/bloodhound) | The range's own BloodHound CE, always on, open to Hicks and `ragnarok` alone. A guest on `gandalf` ([ADR-0213](adr/0213-give-the-range-its-own-bloodhound-guest-and-ship-zips-to-it.md), [`build-fimbulwinter.md`](runbooks/build-fimbulwinter.md)) |
| `ragnarok` (10.0.30.32) | 🟢 30 | *(none)* | The range's attack VM, a Kali desktop, always on, dual-homed with `172.30.30.10` on `vmbr1`. A guest on `gandalf` ([ADR-0209](adr/0209-keep-ragnarok-on-as-a-desktop-that-reaches-hackthebox.md)) |
| `gjallarhorn` (10.0.30.33) | 🟢 30 | *(none)* | A Sliver team server, on demand, dialling out to a disposable cloud redirector. A guest on `gandalf` ([ADR-0214](adr/0214-run-a-durable-sliver-team-server-behind-cloud-redirectors.md), [`build-gjallarhorn.md`](runbooks/build-gjallarhorn.md)) |
| `devbox-linux` (10.0.50.30) | Hicks, 50 | *(none)* | Offensive dev workstation, Ubuntu 26.04 LTS, on demand: a guest on `Saruman`'s VLAN-50 bridge `vmbr2`, so it sits on Hicks rather than the range ([ADR-0216](adr/0216-put-the-offensive-dev-vms-on-hicks-not-the-range.md)) |
| `devbox-win` (10.0.50.31) | Hicks, 50 | *(none)* | Its Windows 11 twin with Visual Studio, on demand, on the same bridge ([ADR-0216](adr/0216-put-the-offensive-dev-vms-on-hicks-not-the-range.md)) |
| `heimdall` (10.0.50.15) | Hicks, 50 | *(none)* | Raspberry Pi 5 in the office, in the basement, showing the wall dashboard ([`build-heimdall.md`](runbooks/build-heimdall.md)) |

What several rows share:

- **The dotfiles guests** (`dot-*`) test the OS layers of the
  [dotgibson dotfiles](https://github.com/dotgibson/dotfiles-core). Each is
  tagged `on-demand`, off between runs, and rolled back to its `clean` snapshot
  before one. None is scraped, backed up or a domain member
  ([ADR-0090](adr/0090-test-the-dotfiles-os-layers-on-on-demand-saruman-guests.md),
  [`test-the-dotfiles-layers.md`](runbooks/test-the-dotfiles-layers.md)).
- **The six Windows machines** from `bahamut` to `siren` are the
  `ad.matrix.elysium` domain, guests on `Saruman`. `alexander` scrapes them on
  `9182`; they push nothing
  ([ADR-0029](adr/0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md),
  [`build-the-lab-domain.md`](runbooks/build-the-lab-domain.md)).
- **Nothing on `Saruman` pushes to VLAN 99** except `Saruman` itself: its
  guests' agents push to `alexander`.

One directory per stack, not one per service. A stack is the unit that gets
deployed together; a second host means a second directory under `stacks/`, not a
re-shard of everything. Reasoning in
[ADR-0004](adr/0004-one-compose-stack-per-host.md).

## Ports

| Service | Port | Bound to | Notes |
| --- | --- | --- | --- |
| Grafana | 3000 | `${BIND_ADDR}` | The main UI meant to be opened by a human — `https://`, on a lab-CA certificate a browser will warn about until you trust `certificates/ca.pem` |
| speedtest-tracker | 443 | `${BIND_ADDR}` | Published on the host as `SPEEDTEST_PORT`, 8443 by default. The speed-test UI, `https://` on its own lab-CA leaf, behind the app's login. `/prometheus` and `/api/healthcheck` answer without it ([security.md](security.md#hardening-applied-to-the-stack)) |
| Caddy (ingest proxy) | 9090 | `${INGEST_BIND_ADDR}` | Where the off-host agents remote-write, and Glance and Home Assistant query. `https://` on a lab-CA leaf, a bearer token per client and a path allowlist per role ([ADR-0067](adr/0067-authenticate-the-ingest-ports-with-a-token-per-client.md)) |
| Caddy (ingest proxy) | 3100 | `${INGEST_BIND_ADDR}` | Where the same agents push logs, `gandalf`'s excepted, as it is metrics-only; `https://` on the same leaf. Loki's delete API is refused to every token |
| Prometheus | 9090 | `127.0.0.1` | Unauthenticated, so loopback only; off-host clients come through the ingest proxy |
| Loki | 3100 | `127.0.0.1` | Unauthenticated, so loopback only; off-host clients come through the ingest proxy |
| Alertmanager | 9093 | `127.0.0.1` | Nothing off-host uses it; silences are made on this host, with `amtool` or `curl` over loopback |
| Alloy | 12345 | `127.0.0.1` | Debug UI, deliberately not exposed |
| Alloy syslog (TLS) | 6514/tcp | `${INGEST_BIND_ADDR}` | The network syslog receiver, and its only port. `morpheus`'s client certificate is required and pinned, and lines from an address `syslog.alloy` does not name are dropped. No UDP: its source can be forged (#1049) |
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

<!-- BEGIN GENERATED networks:observability (make docs; edit the sources, not this block) -->
| Network | Members | Route out |
| --- | --- | --- |
| `observability` | `alertmanager`, `alloy`, `blackbox-exporter`, `caddy`, `ingest-relay`, `loki`, `prometheus`, `snmp-exporter` | yes |
| `grafana` | `grafana`, `loki`, `prometheus`, `renderer` | yes |
| `speedtest` | `prometheus`, `speedtest-tracker` | yes |
| `probe` | `probe` | yes |
| `decoy` | `opencanary` | yes |
| `socket-proxy` | `alloy`, `docker-socket-proxy` | no, internal |
<!-- END GENERATED networks:observability -->

- `observability` is the core: scrapes, pushes, the ingest proxy's upstreams,
  Loki's ruler and blackbox's probe of Alertmanager. Pushes go through the relay
  ([ADR-0149](adr/0149-bind-each-ingest-token-to-its-host-through-a-relay.md)).
- `grafana` holds Grafana's two datasources and the screenshot renderer, which
  calls Grafana back.
- `speedtest` is Prometheus's scrape of `/prometheus` on port 80.
- `probe` has no peer in the stack. The login, wall and Glance journeys reach
  `trinity`'s Caddy by name through the host; it sits behind the
  `journeys` profile, so `make up` does not start it, and it has run on
  `prometheus` since 2026-12-01
  ([ADR-0163](adr/0163-prove-household-logins-with-a-browser-probe.md)).
- `decoy` has none either: the one container built to be attacked cannot reach
  Loki, Prometheus or the socket proxy
  ([ADR-0187](adr/0187-put-an-opencanary-decoy-on-the-management-segment.md)).
- `socket-proxy` carries Alloy's Docker API reads.

Grafana has no Alertmanager datasource. What is firing shows in each
dashboard's alert table, which reads Prometheus's `ALERTS` series. Loki's
delete API is off, so Grafana's network reaches Loki's queries and pushes
only. `stacks/observability/compose.yaml` states each member's peer beside
the `networks:` block.

`alexander`'s lab stack is split the same way, across three bridges. Grafana
and the lab's ingest proxy, the two services published off that host, share
none with the socket proxy or Alloy.

<!-- BEGIN GENERATED networks:lab (make docs; edit the sources, not this block) -->
| Network | Members | Route out |
| --- | --- | --- |
| `lab` | `alloy`, `loki`, `prometheus` | yes |
| `grafana` | `caddy`, `grafana`, `ingest-relay`, `loki`, `prometheus` | yes |
| `socket-proxy` | `alloy`, `docker-socket-proxy` | no, internal |
<!-- END GENERATED networks:lab -->

- `lab` carries Alloy's pushes and Prometheus's scrape of Alloy.
- `grafana` holds Grafana's two datasources, Prometheus's scrapes of Grafana and
  the relay, the ingest proxy's upstreams, and the relay's writes.
- `socket-proxy` carries Alloy's Docker API reads.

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
is the deployed one.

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
