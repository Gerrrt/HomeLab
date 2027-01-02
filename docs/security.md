# Security

The lab is a security project, so the interesting question is not "is it
secure" but "what is it defending against, and what is it knowingly not."
How each answer was reached is in [`changelog.md`](changelog.md).

## Threat model

What this network is actually built to survive:

| Threat | Control |
| --- | --- |
| A compromised IoT device pivoting to a workstation | VLAN 20 is terminal, and closed to the firewall past its own gateway's services. Blocked probes log and raise `IoTAttemptedLateralMovement` ([`network.md`](network.md#skids--vlan-20--iot)) |
| A guest on the Wi-Fi enumerating the LAN | VLAN 10 is terminal and closed the same way, and raises `GuestAttemptedLateralMovement`. Between guests there is no control: accepted, below ([`network.md`](network.md#degens--vlan-10--guest)) |
| A smart TV's firmware phoning somewhere unexpected | VLAN 40 is terminal **outward**: it reaches the internet and starts nothing into another segment. Blocked attempts raise `MediaAttemptedLateralMovement` ([`network.md`](network.md#casabonita--vlan-40--media)) |
| A corporate laptop carrying something in from outside | On VLAN 50, but logged blocks above every Hicks pass stop the `WORK_PC` alias from reaching Winterfell, the switch LAN and ImaginationLAN. `smaug`'s login pages stay in reach ([`network.md`](network.md#hicks--vlan-50--trusted)) |
| A lab VM escaping into the house | VLAN 30 is reachable *from* trusted and never *to* it. Blocks raise `LabAttemptedLateralMovement`, and a tripwire logs what gets past them. A breakout into the hypervisor is another matter: accepted, below |
| A lost or stolen tunnel peer | **Accepted.** A peer is a device with a key and no second factor. The firewall bounds it to the lab ([ADR-0042](adr/0042-terminate-the-remote-path-on-the-lab-and-route-it.md)); revoking one is a [`wg0.conf` edit](runbooks/open-the-remote-path.md#rollback) |
| An attacker on the lab segment reaching the hypervisor's BMC | **Accepted.** `shiva` stays on VLAN 30 by decision, hardened and cut off from the internet ([ADR-0033](adr/0033-keep-the-ilo-on-the-lab-segment.md)). See [*Known exposure*](#known-exposure) |
| An attacker on the lab segment reaching the hypervisor's management plane | **Closed at the host, and watched.** `Saruman`'s firewall admits Hicks and the deployment host only, `sshd` takes keys only and `root@pam` has a TOTP factor ([`harden-saruman.md`](runbooks/harden-saruman.md)) |
| Someone on the lab segment reaching the domain's configuration path | **Scoped, key-only, and accepted for `phoenix` itself.** Each domain guest's `22` admits `phoenix` alone, by one key ([ADR-0077](adr/0077-configure-the-lab-domain-with-ansible-from-phoenix.md)) |
| Someone on the lab segment logging in to `phoenix` | **Key-only, and fenced.** `ufw` admits `22` from Hicks and the tunnel's peers only, and no key can forward through it ([ADR-0117](adr/0117-give-phoenix-a-key-only-sshd-and-a-default-deny-inbound-policy.md)) |
| Someone on the lab segment logging in to the sensor | **Closed at `sshd`.** `fenrir` sees every frame on the lab bridge. Its `sshd` is key-only for one user, with no root login ([`build-the-sensor-guest.md`](runbooks/build-the-sensor-guest.md) §3) |
| Someone who takes the sensor reaching beyond its traffic | **Accepted: it also carries the operator's dotfiles tooling and Claude.** Whoever takes it gets what those are signed in to ([`build-the-sensor-guest.md`](runbooks/build-the-sensor-guest.md) §0). `ApplianceCheckFailed` names drift past the allowed logins, units, sources and listeners. It pages no one and catches accidents only: root on `fenrir` can make it read clean |
| Someone on the lab segment logging in to `alexander` | **Closed at `sshd`.** It holds the lab's only age key. `sshd` is key-only, to named machines, with no root login ([`build-the-lab-guest.md`](runbooks/build-the-lab-guest.md) §2) |
| Someone on the lab segment logging in to `odin` | **Closed at `sshd`.** It holds the SOC's CA key and its own age key. `sshd` is key-only, with no root login ([`build-the-soc-guest.md`](runbooks/build-the-soc-guest.md) §2) |
| Someone on the lab segment logging in to `golem` | **Key-only `sshd`, a TOTP factor on `root@pam`, and a host firewall** that admits `Saruman` and Hicks ([`build-the-backup-guest.md`](runbooks/build-the-backup-guest.md) §2), and will admit `gandalf` to `8007` alone once [`back-up-the-attack-vm.md`](runbooks/back-up-the-attack-vm.md) §3 has run |
| Someone on the lab segment reading the domain's metrics | **Scoped, unauthenticated, and accepted.** `windows_exporter` on `9182` admits `alexander` alone ([`build-the-lab-domain.md`](runbooks/build-the-lab-domain.md) §7) |
| Someone on the lab segment fetching a Velociraptor client package | **Scoped by address, and accepted.** `odin`'s Caddy serves the agent packages to the six domain guests, the address kept for the second forest's `zodiark` ([ADR-0249](adr/0249-build-the-second-forest-as-one-dc-with-the-trust-as-a-switch.md)) and `garuda` ([ADR-0092](adr/0092-enrol-garuda-in-odins-soc-with-debian-packages-staged-on-odin.md)) |
| Someone with one of the lab's two forests reaching into the other | **Closed by default.** There is no trust, no forwarder and no shared password unless an exercise switches the trust on, and then Windows' SID filtering stays on. `verify.yml` proves the trust is gone afterwards ([ADR-0249](adr/0249-build-the-second-forest-as-one-dc-with-the-trust-as-a-switch.md)). The second forest is not built yet |
| An OpenVAS plugin on `garuda` reaching a non-target | **Fenced at layer 2.** The scanner's one route is a macvlan whose egress hook drops every frame, ARP and raw included, to anything but the six ([ADR-0093](adr/0093-run-openvas-on-garuda-on-demand-scoped-to-the-domain-by-nftables.md)) |
| Someone on the lab segment logging in to `garuda` | **Closed at `sshd`.** Keys only, from Hicks and `phoenix` alone, forwarding nothing. It holds no GitHub write credential ([`build-the-analyst-workstation.md`](runbooks/build-the-analyst-workstation.md) §4) |
| Someone on the lab segment reaching the SOC's web UIs | **Scoped by address, and accepted.** Caddy answers Hicks and refuses everyone else, WireGuard peers included, and verifies both hops behind it ([ADR-0183](adr/0183-verify-the-velociraptor-gui-against-its-own-ca.md)) |
| Someone on the lab segment reaching `eden`'s SSH | **Key-only, unfenced, and accepted.** `eden` holds the map of the weak domain's attack paths. `garnet` takes two keys, the operator's and `phoenix`'s |
| Someone on the lab segment reaching the lab's Grafana or BloodHound, or a detonation reaching `diabolos`'s UIs | **Scoped by address, as the SOC's are**, and as `diabolos`'s will be once built. Each answers Hicks only; `fimbulwinter`'s BloodHound adds `ragnarok`, for uploads ([ADR-0213](adr/0213-give-the-range-its-own-bloodhound-guest-and-ship-zips-to-it.md)) |
| The attack VM calling home, or someone on HackTheBox's VPN reaching it | **Narrowed on the VM, and accepted.** `ragnarok`'s nftables allows web ports and HackTheBox's VPN out, and RDP from Hicks in ([ADR-0209](adr/0209-keep-ragnarok-on-as-a-desktop-that-reaches-hackthebox.md)) |
| A range target with a path out | It has none. `gandalf`'s targets sit on a bridge with no physical port, in a subnet the firewall does not route, with no default route ([ADR-0014](adr/0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md)) |
| A rooted range target reaching `gandalf` itself | **Dropped at `vmbr1`, before the host firewall.** A netdev table drops every frame the bridge passes up, ARP included. The host holds no estate credential ([`build-the-playground.md`](runbooks/build-the-playground.md) §2) |
| `grendel` or `fafnir` rooted, which is what they are for | **Contained by `vmbr1`, and unwatched by decision.** Nothing collects from either, and neither joins a domain ([ADR-0215](adr/0215-add-defender-on-windows-targets-on-gandalfs-no-egress-bridge.md)) |
| `nidhogg` rooted, once it is built | **Contained by `vmbr1`, and unwatched by decision**, as those two are. It is outside code, vulnerable on purpose, and its images are pushed in so that it never has a route out ([`build-nidhogg.md`](runbooks/build-nidhogg.md)) |
| Someone on the lab segment reaching `gjallarhorn`, or taking it over | **Fenced on the guest.** Its nftables admits `sshd` from Hicks and `phoenix` and the console from Hicks. `sshd` is key-only, the console certificate-only ([`build-gjallarhorn.md`](runbooks/build-gjallarhorn.md) §4) |
| Someone taking over `gjallarhorn`'s redirector | **Disposable, and holding nothing of the estate's.** The guest admits one port from it. No tunnel has tested those rules yet ([ADR-0214](adr/0214-run-a-durable-sliver-team-server-behind-cloud-redirectors.md)) |
| Someone on Winterfell or Hicks logging in to `trinity` | **Key-only `sshd`; no host firewall by decision.** Two keys: Hicks's and the operator's laptop's ([`build-the-sensitive-tier-host.md`](runbooks/build-the-sensitive-tier-host.md) §3) |
| Someone on Winterfell or Hicks logging in to `prometheus` | **Key-only `sshd`; a host firewall in log mode since 2026-12-29, not yet enforcing** ([ADR-0203](adr/0203-fence-prometheus-with-an-nftables-table-of-its-own.md)). Until it enforces, every host on VLAN 99 still reaches every published port |
| A login on `prometheus`, `trinity` or `oracle` staying in or taking a key | **Watched by kernel audit rules**, installed on each host by hand: `HostCredentialTouched` pages and `HostPersistenceChanged` warns ([ADR-0208](adr/0208-audit-the-key-hosts-into-loki.md)) |
| Someone on Hicks or Winterfell logging in to `smaug` | **Key-only `sshd`**, reached by `prometheus` as the read-only `frodo` and by `desktop-02` as the administrator `gerrrt` ([ADR-0138](adr/0138-keep-gerrrt-as-smaugs-administrator-account.md)) |
| Someone who holds `prometheus` or `trinity` deleting the copies on `oracle` | **Closed at `oracle`.** Both backup keys are pinned to a gate with no verb that deletes; `BackupGateRefusedRequest` fires on anything else ([ADR-0204](adr/0204-let-the-backup-keys-add-to-oracle-and-never-delete.md)) |
| Someone who takes the owner's GitHub account running code in the house | **Held for four hours, with a page.** A merge that reaches anything a deploy runs waits on each host, and is released only from a shell there ([ADR-0207](adr/0207-hold-code-merges-before-a-host-runs-them.md)) |
| Someone with the trusted Wi-Fi key quietly joining | `UnknownDeviceOnTrustedSegment` fires the first time a MAC takes a lease on VLAN 50 in seven days ([ADR-0019](adr/0019-read-device-joins-from-the-dhcp-server.md)) |
| Losing visibility of a failure | <!-- GEN count:alert-rules -->257 alert rules<!-- /GEN -->, 30 days of metrics and logs |
| Someone on a reachable VLAN silencing an alert to hide a failure | Alertmanager binds to `127.0.0.1` and shares a Docker network with neither published app; silences are made on `prometheus` itself |
| Mains power loss | **The rack and the monitoring path stay up**, and three hosts halt before the pack empties ([ADR-0049](adr/0049-shut-down-on-the-ups-from-a-nut-server-on-the-firewall.md)). Accepted without a live test, below |
| The estate being down while the person who runs it is unavailable | **Documentation, yes; data, no copy outside the house, by decision** ([ADR-0023](adr/0023-keep-the-household-recovery-path-outside-the-estate.md), [ADR-0122](adr/0122-drop-the-household-copy.md)) |

What those rows leave open, each accepted on the terms given:

- **Guests reach each other.** The bridged eeros do not isolate clients and the
  wired guests share an unmanaged switch. A guest can reach only other guests,
  and neither device can be made to isolate them.
- **A guest that takes `Saruman`'s root is one bridge from VLAN 50.** The host
  has a Hicks leg for the dev VMs, past the firewall
  ([ADR-0224](adr/0224-accept-sarumans-hicks-leg-and-what-it-gives-a-lab-escape.md)).
  Whether it holds an address on that bridge is not yet read off it.
- **Tunnel peers are revoked by hand**, which stops being proportionate beyond
  two or three devices.
- **`Saruman`'s firewall can be stopped, and that pages**, through
  `PveFirewallDisabled` and `PveFirewallPolicyAccept`.
- **An address on VLAN 30 can be spoofed**, because the firewall never sees
  traffic inside a segment. So the lab's address lists narrow who reaches a
  login page and do not replace it, Hicks in them is a whole `/24`, and anyone
  there can offer a key to `fenrir`, `alexander`, `odin` or `eden`.
- **Whoever owns `phoenix` owns the lab domain.** Its Proxmox token already gave
  that. The domain's host keys are not pinned, because a rebuild replaces them.
- **Whoever owns `alexander` reads every domain gauge**: the hosts' shape, with
  no write API.
- **A Velociraptor package carries the enrolment nonce.** Whoever fetches one
  can enrol a rogue client, which is noise in the client list.
- **The default user on `tofu/`'s Linux guests has `NOPASSWD` sudo**, `eden`'s
  `garnet` and `gjallarhorn`'s `gerrrt` among them. `garuda`'s asks for a password.
- **`gandalf`'s old root key was replaced, not revoked.** If it was ever a deploy
  key, removing it is a step on GitHub.
- **Anything speaking HTTPS on `ragnarok` can call out.** It holds no estate
  credentials and forwards nothing, which `finish-attack-vm.sh` proves.
- **A dumped range target gives up the lab's Windows build password.** It is
  also a fresh domain clone's Administrator password until rotation. Refreshing
  Defender's signatures puts the target on VLAN 30 with open egress, and nothing
  enforces a re-clone first or the move back
  ([`build-the-range-targets.md`](runbooks/build-the-range-targets.md) §4).
- **Nothing alerts if `gjallarhorn`'s table is unloaded**, and a rebuilt guest
  has none until §4 is run. Whoever takes the guest holds its implants, loot and
  tunnel key. Destroying the redirector between sessions is a step nothing checks.
- **Agent sessions on `gjallarhorn` are accepted**, by the owner on 2026-12-29.
  Claude Code's login is stored on the guest, so whoever takes the guest takes
  that login too. It has no managed-settings file like `phoenix`'s, and needs none.
- **`ufw` would not help `trinity` or `prometheus`**: Docker's rules run ahead
  of it. `prometheus`'s own fence is started by hand
  ([`restore-the-stack.md`](runbooks/restore-the-stack.md#fence-the-host)). Agent
  sessions run on `trinity` as the operator
  ([ADR-0123](adr/0123-keep-agent-sessions-on-trinity.md)).
- **Root can unload the audit rules**, nothing alerts when a host's audit lines
  stop, and a host has none until its step is run
  ([`respond-to-a-security-alert.md`](runbooks/respond-to-a-security-alert.md#install-the-audit-rules)).
- **`smaug` has three ways to root.** `gerrrt`'s key and password together; a
  merge to `main`, which converges as root
  ([ADR-0148](adr/0148-converge-smaug-from-a-root-owned-checkout-on-the-pool.md));
  and `ClaudeCode2`, an API key with no expiry that the UI allowlist limits to
  Hicks ([ADR-0139](adr/0139-keep-the-mcp-servers-api-key-on-smaug.md)).
- **A held backup key can still fill `oracle`'s disk**, and **a merge nobody looks
  at in four hours runs**. `ansible/` and `tofu/` are not held, because only a
  person on `phoenix` runs them.
- **The UPS shutdown has never been proved**
  ([ADR-0121](adr/0121-accept-the-ups-shutdown-without-a-live-test.md)).
  `Saruman`, `smaug` and `trinity` halt first and `morpheus` last; `gandalf`, the
  console and `neo` are left to the pack
  ([ADR-0107](adr/0107-subscribe-trinity-to-the-ups-and-bound-saruman-s-guest-stop.md)).
  The pack's runtime is the card's own estimate, and neither laptop cell reports
  a moving temperature.

What it explicitly does **not** defend against: a determined attacker with
physical access to the rack, a supply-chain compromise in an upstream container
image, or a vulnerability in pfSense itself. There is no egress filtering by
domain or by port
([ADR-0014](adr/0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md)
says why not for the lab, and the reason generalises), and no MFA on the
internal services.

**The MFA gap is a standing property, re-accepted three times.**
[ADR-0022](adr/0022-expire-the-sso-deferral-when-the-tier-holds-real-data.md) set
three triggers for ending the single sign-on deferral. Reachability from outside
the house fired and was re-accepted
([ADR-0042](adr/0042-terminate-the-remote-path-on-the-lab-and-route-it.md)): the
tunnel reaches the lab only, though that includes the lab's Grafana. Real data in
the tier fired and was re-accepted
([ADR-0075](adr/0075-re-accept-the-sso-deferral-once-the-tier-holds-real-data.md)),
and so were Memos and Wealthfolio
([ADR-0222](adr/0222-re-accept-the-sso-deferral-for-wealthfolio-and-memos.md)). A
third account holder still ends it, and so does any outside reach to the tier.

- **TOTP is enrolled** on Home Assistant, Stirling-PDF, Vaultwarden and
  Paperless-ngx.
- **No factor of their own:** Grafana, Immich, AdGuard Home, Miniflux, Memos,
  Mealie, linkding, Actual and Wealthfolio. Immich, Actual, Memos and
  Wealthfolio are the named residuals. In the last and in Actual, a password
  change does not end a signed-in session. This closes when an identity provider
  exists and not before.

**Nothing the household needs in an emergency may have the estate on its only
route** ([ADR-0023](adr/0023-keep-the-household-recovery-path-outside-the-estate.md)).
**The residual is the whole house**: the photographs, documents and budget are on
`trinity` and, encrypted, on `oracle`, in the same room, so a fire, flood or theft
that takes the rack takes every copy
([*What backs Immich up*](../stacks/sensitive/README.md#what-backs-immich-up-and-what-does-not-yet)).
Accepted by the operator.

**The estate's own backup sets do leave the house, on a drive that holds no key**
([ADR-0132](adr/0132-carry-the-offsite-copy-on-the-spare-drive.md)). Losing that
drive discloses ciphertext only. The key medium may still hold older sets until
its holder deletes them, so losing it adds the firewall's rule bodies and WAN
address, the device password hashes and `grafana.db` to what the key alone means:
rotating every credential here. Accepted.

**Intrusion detection runs on Skids and Degens**, one Suricata process per
interface on `morpheus`, the only device that sees those segments
([ADR-0006](adr/0006-detect-at-the-chokepoint.md),
[`enable-suricata.md`](runbooks/enable-suricata.md)). Its limits:

- **It is alert-only** until a fortnight of understood alerts on each, and probably
  for good on VLAN 20, where a block could take out a camera or the alarm hub.
- **It sees plaintext only**, and on two segments. The rest are unwatched.
- **Alive is not the same as inspecting.** `SuricataStopped` proves the process
  runs. `SuricataLogsStopped` needs nine hours of silence on both interfaces, so
  it cannot see one going quiet. Only the runbook's test alert proves detection.
- **It does not log protocols, and never sees the lab.** Zeek on `fenrir` does
  both, but its logs stay on `alexander`. The estate sees only that the mirror and
  the guest's services run (`ZeekMirrorInactive`, `GuestServiceUnhealthy`)
  ([ADR-0068](adr/0068-mirror-the-lab-bridge-to-zeek-with-tc-not-open-vswitch.md)).

**Device joins are read from the DHCP server**, so a static address never appears,
nor which access point was used. A phone rotating its private MAC reads as a new
device, accepted because filtering it would blind the rule to an intruder.

## Segmentation

Default deny holds for **Switch LAN**, **Winterfell (99)**,
**ImaginationLAN (30)**, **CasaBonita (40)**, **Skids (20)** and
**Degens (10)**. Each blocks every other segment explicitly before its egress
rule, and the narrow exceptions that exist are listed in
[`network.md`](network.md).

**It does not hold for Hicks (50)**, by decision
([ADR-0031](adr/0031-narrow-hicks-to-a-named-list-on-winterfell-and-leave-the-lab-open.md)).
Hicks reaches management on a named list above a logged block, and all of
ImaginationLAN by a rule that says so, until there is a list of what a
workstation needs in the lab. Two deviations are left in place: the lab rule is
TCP-only, with the catch-all carrying the rest, and the DNS and NTP passes to
`10.0.99.1` carry nothing.

**The switch LAN** passes DNS, NTP, `neo`'s syslog and the internet. Winterfell
reaches it only as SNMP from `10.0.99.20` and `api-ssl` from `trinity`'s Home
Assistant
([ADR-0025](adr/0025-close-the-switch-lan-to-winterfell.md),
[ADR-0111](adr/0111-read-the-switch-from-home-assistant-over-api-ssl.md)).

**The claims are proved, not reviewed.** `make check-firewall` diffs
[`firewall-claims.yaml`](firewall-claims.yaml) against the live ruleset every
day, and `make check-docs` holds this section to the same file
([ADR-0026](adr/0026-check-the-documents-where-the-truth-is.md)). That cannot see
a VLAN interface on the wrong segment, a wrong PVID or a host on two segments, so
`segment_proof.py` sends packets from each segment, by hand
([ADR-0192](adr/0192-prove-segmentation-with-packets-from-each-segment.md),
[`prove-the-segmentation.md`](runbooks/prove-the-segmentation.md)). A restore from
a firewall backup older than 2026-09-01 silently drops the tripwires below; the
restore runbook checks for them.

**The firewall's own addresses are closed to every segment**, on every port but
its own gateway's services
([ADR-0129](adr/0129-close-the-firewalls-own-addresses-and-take-passwords-off-its-ssh.md)).
The exceptions: the admin UI and `sshd` at `10.0.99.1` to Hicks, `sshd` and SNMP
there to `prometheus`, NUT to the UPS subscribers, and pfSense's anti-lockout rule
on the switch LAN, kept as the way back in. `sshd` takes keys only, and the
console at the rack is the one place a password opens it. The key the jobs on
`prometheus` use runs one forced command there
([ADR-0150](adr/0150-hold-the-job-key-to-a-forced-command-on-the-firewall-and-off-trinity.md)).

**pfSense terminates IPv6 at the WAN and routes none of it inside.** The estate is
addressed in RFC1918 IPv4 by decision, and this paragraph is that decision: no
VLAN interface has a global v6 address, and neither `radvd` nor `dhcpd6` runs.

**The eeros on Hicks and Degens do offer IPv6 on their own layer 2.** As Thread
border routers they advertise a ULA prefix and a route into the Thread mesh, and
no default route. No firewall rule sees it and `pfctl` cannot check it. Whether
they may keep doing it, and whether the mesh also reaches Skids, is
[#1554](https://github.com/Gerrrt/HomeLab/issues/1554).

### What reaches into the terminal segments

IoT, media and guest get internet and nothing more: that is about what they
*initiate*. More-trusted hosts reach in on the passes
[`network.md`](network.md) lists. These carry a residual, each accepted:

- **`prometheus` to `smaug`'s `9100` and `heimdall`'s.** `node_exporter` is
  unauthenticated and has no write API, so it discloses the host's shape. On
  CasaBonita the televisions and consoles reach it too. `heimdall`'s own
  `nftables` admits `prometheus` alone, and the Pi holds no credentials
  ([ADR-0119](adr/0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md)).
- **`prometheus` to `smaug`'s `22`**, to pull backups as a read-only user. Its key
  reads a directory that holds Jellyfin's, Audiobookshelf's and Navidrome's
  password hashes, and lives on the host that already holds the estate's age
  identity ([ADR-0045](adr/0045-pull-jellyfins-state-from-a-snapshot-over-ssh.md)).
- **`prometheus` to `smaug`'s `8096`**, to probe Jellyfin
  ([ADR-0240](adr/0240-probe-jellyfin-from-prometheus-through-one-pass.md)).
  In use since 2026-12-31. The row names a port, so it opens Jellyfin's whole
  interface and not only its health path. Jellyfin has its own login, and Hicks and
  CasaBonita already reach the port.
- **Hicks to `smaug`'s `445`**, which writes. A workstation holding `samwise`'s
  password can delete or encrypt the library
  ([ADR-0051](adr/0051-let-hicks-workstations-mount-the-media-share-as-a-user-of-their-own.md)).
  The library is replaceable, and nightly snapshots an SMB client cannot touch
  are kept for two weeks. The televisions' `bilbo` is read-only
  ([ADR-0134](adr/0134-make-the-televisions-smb-user-read-only-on-the-media-share.md)).
- **Hicks to `smaug`'s `5800`**, MakeMKV, which has **no login**. Whoever reaches
  it reads the disc in the drive and writes into `erebor/media/rips` and no other
  folder. The control is time: between sessions nothing listens. A container left
  running is the failure to watch for, and
  [`rip-a-disc.md`](runbooks/rip-a-disc.md) ends every session with its removal
  ([ADR-0114](adr/0114-rip-discs-on-smaug-with-makemkv-started-only-to-rip.md)).
- **`Saruman` to `smaug`'s NFS ISO store**, where the export trusts an address
  ([ADR-0072](adr/0072-put-the-iso-store-on-smaug-over-nfs-to-saruman-alone.md)).
  Anything that took it could replace an installer. A daily hash pages
  `IsoChecksumMismatch`, so the gap is up to a day, and a template built inside
  that day is the one to suspect.
- **`golem` to its PBS datastore**, on the same trust
  ([ADR-0053](adr/0053-run-pbs-on-saruman-with-its-datastore-on-smaug-over-nfs.md)).
  Backups are encrypted before they leave `Saruman`, and fourteen daily snapshots
  cover a destroyed datastore.
- **`trinity` to the television**
  ([ADR-0097](adr/0097-reach-the-lg-tv-from-home-assistant-and-wake-it-across-the-vlan.md)).
  Home Assistant does not verify the TV's certificate. A compromised TV can make
  it send a blind websocket `GET` anywhere `trinity` reaches, accepted while
  nothing there acts on an anonymous `GET`.
- **`trinity` to the Hue bridge and the HomePods**, outbound only
  ([ADR-0035](adr/0035-scope-the-99-to-20-rule-to-the-hue-bridge.md),
  [ADR-0099](adr/0099-control-the-homepods-from-home-assistant-and-leave-their-audio-out.md)),
  and **`prometheus` to the eight eeros**, ICMP echo only
  ([ADR-0112](adr/0112-probe-the-eeros-by-icmp-from-prometheus.md)).

**Everything else `smaug` listens on is open to CasaBonita**, because the firewall
never sees traffic inside a segment. Accepted while the televisions share it; the
alternative puts every stream through the firewall. What stands in place of a
rule ([`build-the-nas.md`](runbooks/build-the-nas.md) §6.13):

- `22` offers `publickey` alone, and `80` and `443` answer Hicks' addresses only.
- `139` and `445` want an SMB login, and `111` and `2049` name two lab addresses
  as clients. A host here cannot complete a connection as either.
- The media services have their own logins, but for MakeMKV while it runs.

### The tripwires, and what they cannot see

Four rules, one on each terminal interface and one on ImaginationLAN, sit below
the blocks and above egress, and `pass` and log anything bound for an internal
prefix or `fc00::/7`. They read zero while the design holds, and one line fires
`TerminalSegmentReachedInternalNetwork` or `LabSegmentReachedInternalNetwork`. The
lab's leaves out the WireGuard peers on purpose, because it reaches them through
the firewall.

**On CasaBonita that is the only control watching**, with the segment's logged
blocks. `smaug` ships no logs and Suricata does not run there, so anything it does
that stays on the segment or goes straight to the internet is not merely
unalerted, it is unrecorded. **No alert can say so**: an absence rule needs an
expected volume, and here it is zero, so silence is the design working.

### Who can write to the metric and log stores

Prometheus and Loki listen on loopback. The published address is an ingest proxy
([ADR-0067](adr/0067-authenticate-the-ingest-ports-with-a-token-per-client.md)):

- an agent token, one per host, may push and do nothing else;
- the reader token may query, and GET Alertmanager's alert list
  ([ADR-0202](adr/0202-let-the-reader-token-read-alertmanagers-alert-list.md));
- the admin API, the lifecycle endpoints and Loki's delete API are refused to
  every token.

A relay behind it sets `host` and `instance` to the token's own host and drops
other jobs' series, so a credential vouches for the data it carries
([ADR-0149](adr/0149-bind-each-ingest-token-to-its-host-through-a-relay.md)).
Both ports serve TLS that every client verifies
([ADR-0086](adr/0086-serve-the-ingest-ports-over-tls-under-the-estate-ca.md)).
`IngestAuthNotEnforced` pages if a request with no token gets anything but a 401,
and `IngestRelayDroppingSeries` says when the relay refuses a series.

**The lab's stores on `alexander` are held the same way**, on `9443` and `13100`,
with tokens of the lab's own: a lab host never holds an estate token. One
residual: **nothing pages if that proxy is bypassed**, because the lab has no
blackbox exporter and no Alertmanager
([ADR-0020](adr/0020-run-the-lab-stack-in-a-guest-with-its-own-prometheus.md)).
The check is the three `curl`s in
[`stacks/lab/README.md`](../stacks/lab/README.md), re-run after any change to its
Caddyfile.

## Secrets

- Credentials are encrypted with [SOPS](https://github.com/getsops/sops) + age
  and committed in encrypted form. See [`secrets/README.md`](../secrets/README.md).
- The private key lives at `~/.config/sops/age/keys.txt` on `prometheus`, the
  host that deploys the estate's stacks, and is never in the repository. That
  host's disk is not encrypted; see
  [below](#everything-above-sits-on-an-unencrypted-disk).
- That key is the single point of failure for every encrypted secret here, so it
  is copied off the host. `make secrets-verify-backup KEY=<copy>` checks a copy
  decrypts. The check is optional and nothing alerts on it
  ([ADR-0120](adr/0120-drop-the-age-key-proof-deadline.md),
  [`back-up-the-age-key.md`](runbooks/back-up-the-age-key.md)).
- **The backups `prometheus` writes are encrypted to keys it does not hold**
  ([ADR-0206](adr/0206-encrypt-the-backups-to-keys-no-host-holds.md)): the
  operator's on `desktop-02` and one on the offline medium. A restore or the
  monthly drill brings the operator's key to `/dev/shm` for one run and shreds it.
  **Residuals:** sets written before the change open with `prometheus`'s key
  until retention ages them out; `prometheus` still sees each backup's plaintext
  as it passes; `trinity`'s own sets stay on `trinity`'s key; and the old
  passphrase for `tofu/`'s state opens the copies in `golem`'s older backups.
- `scripts/render-config.sh` decrypts at deploy time into gitignored files.
  Nothing writes a plaintext secret into a tracked path.
- `make secrets-edit` hardens `$EDITOR` first, so the editor cannot leave the
  plaintext in an undo file, swap file or backup that sops does not shred.
- CI runs `gitleaks` with rules for SNMP communities, inline Grafana passwords,
  PEM private keys, age secret keys and unencrypted OpenTofu state. It separately
  asserts that every `secrets/*.sops.yaml` is encrypted, and that no state, plan
  or `.terraform/` is tracked.
- **`phoenix` is a secret-bearing host, and holds no age key.** Its secrets are
  mode 600 and owned by its operator:
  - the Proxmox tokens for `Saruman` and `gandalf`, scoped to named paths and
    never `/`. Whoever holds one can create and destroy guests
    ([ADR-0074](adr/0074-build-the-lab-templates-with-packer-from-phoenix.md));
  - the Windows build password and the lab domain's, Domain Admin's among them
    ([`build-the-lab-domain.md`](runbooks/build-the-lab-domain.md));
  - the passphrase for `tofu/`'s encrypted state, which holds every guest's
    cloud-init password. `scripts/check-tofu-state-encryption.sh` proves the
    encryption, and the escrow opens with neither `phoenix`'s nor `prometheus`'s
    keys
    ([ADR-0076](adr/0076-provision-lab-guests-with-opentofu-and-encrypt-its-state-from-the-first-apply.md)).

  Its nightly backup carries all of them, encrypted on `Saruman` with a key whose
  holders already reach everything `phoenix` holds
  ([ADR-0143](adr/0143-back-up-phoenix-for-its-opentofu-state.md)).
- **Agent sessions on `phoenix` are accepted, and launch no MCP server**
  ([ADR-0144](adr/0144-allow-agent-sessions-on-phoenix-and-launch-no-mcp-servers-there.md)).
  A session has all of the reach above. A root-owned managed-settings file stops
  it from running a package fetched at launch.
- **`prometheus` trusts the sensitive tier's root for alert delivery and one probe**
  ([ADR-0037](adr/0037-give-the-sensitive-tier-its-own-root-and-issue-beneath-it-over-acme.md)).
  The token goes in a header, never `?auth=`, because Caddy logs the URL. The
  `urgent` and `security` channels also keep ntfy.sh topics, where the name alone
  is the credential.
- **Home Assistant keeps its device credentials outside SOPS, by necessity.** Its
  pairing flows write them to the `home-assistant-config` volume, so the encrypted
  volume archive carries live credentials, as `grafana-data` does.
  [ADR-0035](adr/0035-scope-the-99-to-20-rule-to-the-hue-bridge.md) records what
  would retire it.
- **The media tier has no secrets file at all**
  ([#528](https://github.com/Gerrrt/HomeLab/issues/528)). Jellyfin,
  Audiobookshelf and Navidrome create their own admins and keep hashes; the
  plaintext is in the operator's password manager. A service there taking a
  credential from outside would retire that. Recovering an admin is in
  [`stacks/media/README.md`](../stacks/media/README.md).
- **Each lab stack has a key and a `.sops.yaml` rule of its own**, so no lab guest
  opens the estate's secrets or another guest's. These have no backup of their own,
  on purpose:
  - `diabolos`: key, secrets and data are destroyed together. The rule's
    placeholder is permanent in git, and `secrets/scratch.sops.yaml` is gitignored
    ([ADR-0071](adr/0071-run-disposable-investigations-on-a-guest-that-is-destroyed.md));
  - `gjallarhorn`: a rebuilt server refuses the old operator config, and the
    tunnel's key is made again. Its rule has held the guest's own key since
    2026-12-23. The guest's nightly backup, decided and not built yet, will carry
    this key, Sliver's certificate authority and any loot, encrypted on `gandalf`.
    Retention counts backups, not age, so they stay until someone removes them
    ([ADR-0245](adr/0245-back-up-gjallarhorn-beside-ragnarok.md));
  - `eden`, `fimbulwinter` and `garuda`: everything the key guards can be
    re-issued. `eden`'s graph never leaves the guest
    ([ADR-0081](adr/0081-run-bloodhound-ce-on-a-saruman-guest.md)).

## Known exposure

This is the one record of what has been exposed and what is accepted;
[`SECURITY.md`](../SECURITY.md) holds the reporting policy and links here.
This repository previously committed real credentials. Anything ever pushed to a
public repository must be treated as compromised.

| What | Status |
| --- | --- |
| A used server arrived with Intel AMT enabled on the factory-default credential | **Closed 2026-09-16, before `smaug` carried anything** ([#413](https://github.com/Gerrrt/HomeLab/issues/413)): given a password, unprovisioned, then disabled. A second-hand device arrives carrying whatever its last owner left on it |
| SNMP community committed in plaintext in `snmp.yaml`, shared across firewall, switch, UPS and BMC | **Rotated on all four devices and purged from history.** Only the firewall still answers a community, and a new one ([#85](https://github.com/Gerrrt/HomeLab/issues/85)). The old string must still be treated as public |
| The pfSense and MokerLink SNMP communities, in local Claude Code session transcripts | Found 2026-09-21, redacted in place, never committed or off the host. **The firewall's is deliberately not rotated**, because its poll never leaves Winterfell. The MokerLink's retired with the hardware |
| Grafana `admin`/`admin` with anonymous Admin access enabled, in the compose file | Fixed: anonymous auth off, password from SOPS |
| Passphrase-encrypted TLS private keys under `certificates/`, added in `efb2632` and deleted in `647d90a` | Purged from history and superseded by a new CA. Treat the old keys as compromised wherever they were trusted, and re-point anything that trusted the old CA ([runbook](runbooks/generate-certificates.md)) |
| Decrypted secrets in editor undo files, written by `make secrets-edit` | Found 2026-08-20 on `prometheus`: three live communities, mode 664. Shredded, and the editor is now hardened first. They never left the host, so they were not rotated on that basis |
| Alertmanager webhook URL and the MokerLink SNMP community, in a local Claude Code session transcript | Found 2026-08-20 and redacted; never committed or synced. The webhook topic was rotated. The community **retired 2026-11-05**, when the CRS326 replaced the switch ([#444](https://github.com/Gerrrt/HomeLab/issues/444)) |
| Pre-purge objects still served by GitHub after the history rewrite | **Pending**, checked 2026-12-22, on [#2389](https://github.com/Gerrrt/HomeLab/issues/2389): old pull requests still reference them. Both credentials were rotated before the rewrite ([how to re-check](runbooks/purge-git-history.md#afterwards)) |
| The iLO Advanced licence key, as a label on a Prometheus series | Found by the 2026-12-21 audit; never committed. The `ilo` module no longer walks that subtree ([#2357](https://github.com/Gerrrt/HomeLab/issues/2357)). Samples already stored age out at Prometheus's 30-day retention, and encrypted backups hold them until those rotate |
| Alertmanager published on `0.0.0.0`, letting anyone who could reach it silence an alert | Fixed 2026-08-30: `9093` binds to `127.0.0.1` ([ADR-0012](adr/0012-publish-only-ports-with-an-off-host-consumer.md)) |
| Prometheus and Loki published on `0.0.0.0` with no authentication | Fixed: a token per client, over TLS ([#182](https://github.com/Gerrrt/HomeLab/issues/182)). **One thing remains, deliberately:** loopback is unauthenticated, because a local user there already holds the SOPS key |
| The lab's Prometheus and Loki published to VLAN 30 with no authentication | **Closed 2026-11-12** the same way ([#834](https://github.com/Gerrrt/HomeLab/issues/834)). **One residual:** nothing pages if the lab's proxy is bypassed; see [*Segmentation*](#who-can-write-to-the-metric-and-log-stores) |
| The monitoring host's disk and swap are unencrypted | **Accepted residual, not a fix in progress**; see [below](#everything-above-sits-on-an-unencrypted-disk) |
| Loki's log volume has no size ceiling | **Accepted residual, not a fix in progress**; see [below](#loki-has-no-size-ceiling-and-rate-limits-would-not-give-it-one). `HostDiskWillFillIn24h` is the control |
| The hypervisor's BMC shares a broadcast domain with the attack VM | **Accepted residual, not a fix in progress**; see [below](#the-bmc-stays-on-the-lab-segment) |
| `smaug` ships no logs, and no absence rule can say so | **Accepted residual, not a fix in progress** ([#255](https://github.com/Gerrrt/HomeLab/issues/255)); see [below](#smaug-ships-no-logs) |
| Sysmon drops events at every boot of the two Windows 11 lab guests | **Being narrowed**, on [#2426](https://github.com/Gerrrt/HomeLab/issues/2426). Lost image loads and registry events have no second record. Security event 4688 is meant to cover the lost process creations, and that is not measured yet ([ADR-0247](adr/0247-audit-process-creation-where-sysmon-drops-it-at-boot.md)) |

A row that is still pending links the issue that tracks it. The procedures are in
[`rotate-snmp-community.md`](runbooks/rotate-snmp-community.md) and
[`purge-git-history.md`](runbooks/purge-git-history.md).

### The BMC stays on the lab segment

`shiva`, the iLO 4 at `10.0.30.10`, shares ImaginationLAN with `gandalf`'s attack
VM. [ADR-0033](adr/0033-keep-the-ilo-on-the-lab-segment.md) keeps it there on
purpose: a compromise there costs the lab, and on Winterfell it would sit beside
the firewall's admin UI. The controls are its own hardening
([`hardware.md`](hardware.md#management)), a credential shared with nothing in the
house, a block on its outbound internet, and the lab tripwire. The residual also
covers the operator's own tunnel peers, and nobody else's.

### `smaug` ships no logs

[ADR-0016](adr/0016-open-casabonita-inward-and-keep-it-terminal-outward.md) lets
nothing on CasaBonita initiate upward, and Loki has no pull. So `prometheus`
scrapes `smaug`, its SMART attributes included
([ADR-0047](adr/0047-collect-smaug-smart-through-a-root-cron-and-the-textfile-collector.md)),
and its logs and patch state go nowhere. It is the one host whose compromise is
invisible. **Collecting the logs costs more than the gap**: it would be the first
upward path in the estate, and would put write access to the log store on the
segment assumed to be compromised already.

### The history scan has no exceptions

CI scans the working tree and the full history, and both must be clean with no
ignore file. A history scan that passes is the evidence the purge worked. It
allowlists the `.sops.yaml` and `.example.yaml` files directly under `secrets/`.
`scripts/check-sops-encrypted.sh --history` reads every `*.sops.yaml` blob ever
committed instead ([#1417](https://github.com/Gerrrt/HomeLab/issues/1417)); **no
history check reads the `.example.yaml` files**. Gitignored paths are allowlisted
only for the working tree, in `.gitleaks-worktree.toml`.

### Everything above sits on an unencrypted disk

`prometheus` has no LUKS anywhere: the root filesystem, `/boot`, the EFI partition
and the 4 GiB `/swap.img` are all plain. So the age private key and the rendered
artefacts under `.rendered/` and `.env`, which are plaintext by design, are
protected by nothing but mode 600. Permissions mean nothing to a disk read on
another machine.

No container on `prometheus`, `trinity` or `oracle` may page out, once
`make install-host-units` has put `docker-.scope.d/10-homelab-no-swap.conf` in
place. `install-host-units.sh --check` fails on each while a running
container still may. Compose's `memswap_limit` equal to `mem_limit` is not enough
by itself: the next `systemctl daemon-reload` undoes it. Until the drop-in,
containers did page out, among them Grafana and `probe`, which holds the login
probe's credentials, so their older pages may still be in `/swap.img`. The host's
own processes swap freely.

This is accepted, not scheduled: the threat model excludes physical access to the
rack, and full-disk encryption on a headless host needs a passphrase nobody is
present to type after a power cut, or a key on the same machine. It raises the
severity of anything that leaves plaintext on that disk.

### Loki has no size ceiling, and rate limits would not give it one

Prometheus has a byte ceiling. Loki has only `retention_period: 720h`, because it
has no size-based retention to configure
([#189](https://github.com/Gerrrt/HomeLab/issues/189)). Any rate limit loose enough
not to drop real logs is loose enough to fill the disk within days. What bounds it
is **who can write**: the agents on `oracle`, `trinity` and `Saruman`, each with
its own token. A compromise of one could still fill the disk, until its line in
the ingest proxy's Caddyfile is revoked. `HostDiskWillFillIn24h` is the whole
control, and `stacks/observability/prometheus/tests/host.test.yaml` tests it.

### Why SNMPv2c is still a weak point

The firewall is still polled with SNMPv2c, which sends the community in
cleartext. `bsnmpd` is the only daemon that serves the pf MIB, and pfSense writes
no v3 user for it
([ADR-0036](adr/0036-poll-the-ilo-and-the-ups-card-over-snmpv3-and-keep-the-firewall-on-bsnmpd.md)).
The iLO, the UPS card and the switch are polled over v3 authPriv and answer no
community. No two devices share a credential, and SNMP is reachable only from the
monitoring host.

The remaining community reads the firewall's complete state table and interface
topology, so it is a credential. It rides on Winterfell only, where anything that
can sniff is already beside the firewall's admin UI.

### The switch's management UI is HTTPS only

`neo` serves its UI at `https://10.7.7.2/` with a leaf from the estate's CA, and
plain `www` is disabled
([ADR-0041](adr/0041-run-the-crs326-on-routeros-and-keep-neo-and-its-switch-lan.md)).
What is left is the leaf's lifetime: 825 days from 2026-10-05, the switch cannot
renew it, and nothing pages for its expiry. The date is in
[`schedule-maintenance.md`](runbooks/schedule-maintenance.md) and
[`successor-handover.md`](runbooks/successor-handover.md) instead.

### Home Assistant reads the switch without verifying it

Home Assistant on `trinity` reads `neo` over `api-ssl`, as a user that cannot
write and cannot see the SNMPv3 passphrases
([ADR-0111](adr/0111-read-the-switch-from-home-assistant-over-api-ssl.md)).
**The residual is that the integration encrypts and does not authenticate.** Its
*Verify SSL certificate* option checks nothing, so whatever answers on `10.7.7.2`
gets the password. To answer there, an attacker must already own `morpheus`, `neo`
or a host on Winterfell, and would get a read-only login that works from
`10.0.99.40` only. The certificate is verified once, by hand, at setup
([`connect-the-switch-to-home-assistant.md`](runbooks/connect-the-switch-to-home-assistant.md)
§5). An integration release whose option verifies reopens this.

## Hardening applied to the stack

Across all ten stacks, <!-- GEN count:root-services -->25 services<!-- /GEN -->
that stay running do so as root, each with every capability dropped except the
ones it adds back. MakeMKV also starts as root, only while a disc is ripped.
`HARDENING_EXEMPT` in `scripts/check_compose_health.py` gives the reason for each
exception in any stack, and every image is pinned to an exact version and digest.

**What the observability stack's services get**, and CI boots them with:

- **A non-root uid**, but for Alloy and speedtest-tracker, whose init needs root
  before it drops to the operator's uid.
- **No capabilities**: `cap_drop: [ALL]` and `no-new-privileges`. Caddy adds
  `NET_BIND_SERVICE` back, and speedtest-tracker the six its init needs.
- **A read-only root filesystem and a real init**, but for speedtest-tracker.
- **A chosen `pids_limit`, and a memory limit** but for the services behind a
  profile other than `probe`. None may swap: a systemd drop-in on the host holds
  that, not compose alone
  (see [above](#everything-above-sits-on-an-unencrypted-disk)).

**What is published.** Alertmanager, Prometheus, Loki and the Alloy debug UI bind
to `127.0.0.1` only, and `snmp-exporter` is not published at all
([ADR-0012](adr/0012-publish-only-ports-with-an-off-host-consumer.md)). Grafana has
no anonymous access and no sign-up, and Loki's delete API is off.

**Networks.** The stack is split across six Docker networks, so neither published
app shares one with Alertmanager or the socket proxy
([architecture.md](architecture.md#networks-inside-the-stack)). The lab stack is
split the same way.

**The Docker socket is held by a proxy, not by Alloy.** Anything that can talk to
the Docker API can become root on the host, and `:ro` on the socket does not stop
that. Alloy reaches it through `docker-socket-proxy`, which permits the few reads
Alloy needs and refuses everything else. **This moves the trust boundary rather
than removing it**: the proxy is now the container to look at.

- It runs the repository's own
  [`haproxy.cfg`](../stacks/observability/docker-socket-proxy/haproxy.cfg),
  because the image's own rule also allows reading files out of any container.
- `/rootfs/run` is masked in every Alloy, since its read-only mount of `/` would
  otherwise carry the socket past the proxy.
- No other service may share the proxy's network, because an allowed read returns
  a container's whole environment. CI checks all three.
- `oracle`'s proxy is started by `deploy-agent.sh`, so no compose check reads it,
  and its network is not internal, because Alloy pushes through it.

**Alloy runs as uid 0 with no capabilities**, so it obeys file permissions like
any other user and cannot read the age key. Its groups let it read the host's
logs and, through `/rootfs`, whatever the operator's group may read, the 0640 TLS
keys under `certificates/` among them.

**What leaves the house on purpose:**

- **Outbound probes**: TCP connects to two public resolvers. Nothing is sent.
- **speedtest-tracker**, every 30 minutes. Its `/prometheus` and
  `/api/healthcheck` answer without a login, and the first discloses the ISP's
  name and the latest result.
- **Miniflux polls its feeds.** It may not fetch inward:
  `FETCHER_ALLOW_PRIVATE_NETWORKS=0` is the only thing between a feed URL and the
  rest of Winterfell
  ([ADR-0057](adr/0057-add-miniflux-to-the-sensitive-tier-with-its-fetcher-kept-off-winterfell.md)).
- **Wealthfolio fetches prices from `trinity`, and its custom providers are not
  used** ([ADR-0177](adr/0177-add-wealthfolio-to-the-sensitive-tier-for-investments.md)).
  One would accept any URL, private addresses included. Only a signed-in client
  could create it, so the exposure is the one household password. Its MCP server
  takes a scoped, expiring token per tool
  ([ADR-0220](adr/0220-turn-on-wealthfolios-mcp-server-for-the-households-own-tools.md)).
- **Mealie fetches the page a user pastes**, and refuses private addresses unless
  `HTTP_ALLOW_LIST` names one. **Memos** fetches the page behind a link in a note.
  **Glance** fetches a fixed list.
- **The wall sends the next event's location to Waze**, and only from calendars
  someone has labelled `wall_commute`.
- **Off:** Grafana's and Stirling-PDF's telemetry and update checks, and
  Stirling-PDF's heap dump, which would put a document on a disk
  ([ADR-0063](adr/0063-add-stirling-pdf-to-the-sensitive-tier-and-keep-its-documents-in-memory.md)).

**Three pages on `trinity` have no login, by decision.** Anything that reaches
`trinity:443` can read them:

- **Glance** shows the names of firing alerts. Its credentials each read one
  thing, except Mealie's `glance` user, whose token can edit the household's
  recipes and plans
  ([ADR-0146](adr/0146-let-glance-read-mealies-meal-plan-with-a-user-of-its-own.md)).
- **The wall page** answers fixed queries written in the Caddyfile. The caller
  picks a name, never a query, and only GET and HEAD are served
  ([ADR-0119](adr/0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md)). It
  shows the same map as the kingdom page, below, and which machines need
  attention ([ADR-0244](adr/0244-lay-the-wall-out-around-the-kingdom-map.md)). Its
  household half shows whether the doors are open, whether the alarm is set,
  whether anyone is home (never who), and the family's schedule for the coming
  week, with each event's title, time and location, the open to-do items and the
  packages to collect. No entity ID names a person
  ([ADR-0223](adr/0223-publish-home-assistant-entity-ids-that-name-no-person.md)).
  Home Assistant has no read-only role, so whoever can read that Caddy's
  environment, already root there, holds a token that can operate the house.
- **The kingdom map** answers fixed queries the same way, with no household half
  ([ADR-0235](adr/0235-draw-the-lab-as-a-read-only-map-on-a-name-of-its-own.md)).
  It shows every machine's name and what it is for, whether it is on, what
  depends on what, and the names of firing alerts. Its watch room replays
  finished attack runs from a file in this repository, so it also shows which
  attacks went unnoticed. Those results are already public in `docs/exercises/`
  ([ADR-0237](adr/0237-play-finished-attack-runs-back-on-the-kingdom-map.md)).
  It shows some of each run's commands and network records too, with names for
  addresses and any command that can carry a password left out
  ([ADR-0243](adr/0243-show-a-runs-commands-and-network-records-in-the-watch-room.md)).

**Inside the sensitive tier, what has no password is fenced by network:**

- The MQTT broker, which carries the alarm's arming commands, is joined by Home
  Assistant and ring-mqtt alone, each held to its own user and topics. ring-mqtt
  is community code holding a Ring refresh token, which can be revoked in Ring's
  Control Center
  ([ADR-0104](adr/0104-bring-the-ring-alarm-into-home-assistant-through-ring-mqtt.md)).
- Immich's machine learning decodes images with no authentication, and its queue
  and Paperless's obey any client, deletes included. Each shares an internal
  network with its own application alone
  ([#978](https://github.com/Gerrrt/HomeLab/issues/978),
  [#1377](https://github.com/Gerrrt/HomeLab/issues/1377)).
- step-ca, Actual, Paperless, Stirling-PDF and Miniflux's database have no route
  out ([#2190](https://github.com/Gerrrt/HomeLab/issues/2190)).

**What is built or run by name.** Every workflow is locked by
`.github/workflows/actions.lock`, which pins each action to a commit, and CI fails
a stale lockfile
([ADR-0170](adr/0170-lock-every-workflows-actions-in-actions-lock.md)). Three
images are built from tracked Dockerfiles, `cdrip`, `probe` and `opencanary`. Their
bases are pinned by digest and what they install is pinned too, so a fix lands
only with a bump
([ADR-0184](adr/0184-install-built-images-packages-from-the-snapshot-their-base-names.md)).

### Image signatures

A digest proves the bytes have not changed, not who built them. For the
publishers that sign keylessly with Sigstore, CI verifies the pinned digest
against the workflow that `stacks/image-signers.yaml` names, so an unsigned digest
cannot merge
([ADR-0161](adr/0161-verify-the-signer-of-every-signed-image-in-ci.md)). The other
images are unsigned, and Stirling-PDF's key signature is not verified.

### OpenSSF Scorecard

`.github/workflows/scorecard.yml` scores the repository weekly. Two checks score
low by construction, because one maintainer merges their own PRs: Code-Review and
Branch-Protection. A drop in any other check is worth reading.

### OpenSSF Best Practices badge

The repository holds the passing badge, as
[project 17454](https://www.bestpractices.dev/projects/17454)
([ADR-0171](adr/0171-hold-the-repository-to-the-openssf-best-practices-passing-criteria.md)).
[`.bestpractices.json`](../.bestpractices.json) answers each criterion with its
evidence, and a change that makes an answer untrue changes it in the same pull
request. The site fills only unknown answers from the file: to find ones that have
changed, open the edit page with `?reanalyze=1` on its URL. Silver is not held yet
([ADR-0178](adr/0178-work-toward-the-openssf-best-practices-silver-criteria.md));
the file marks the four MUSTs still Unmet. The argument that the security
requirements are met is [`assurance-case.md`](assurance-case.md).

### The controls catalogue

[`controls.md`](controls.md) lists each control this estate claims and what proves
it, generated from `controls/controls.yaml`
([ADR-0154](adr/0154-keep-a-controls-catalogue-joined-to-existing-evidence.md)).
CI fails when a control names evidence that does not exist.

### ATT&CK coverage

[`attack/coverage.md`](attack/coverage.md) lists the ATT&CK techniques the
detections are for, each scored by its best evidence
([ADR-0190](adr/0190-write-the-attack-coverage-map-from-the-rules.md)).

### Configuration assessment and vulnerability detection

The SOC's Wazuh manager runs both on each enrolled agent. `WazuhScaScoreRegressed`
and `WazuhSevereVulnerabilitiesRose` watch for change, not level, because the
domain is built to carry weaknesses. The second leaves out its Windows guests,
unpatched by decision
([ADR-0137](adr/0137-leave-the-lab-domain-unpatched-and-refresh-it-by-rebuild.md)).
Neither pages. Only counts leave the SOC: which check fails and which CVE is open
stay in the indexer.

### A writable directory inside Alloy's read scope

Every collector's `.prom` file lands in `/var/lib/node_exporter/textfile_collector`
on the host, which has to be world-readable for Alloy to see it. Nothing secret is
written there. What it creates is a path from *write access as the deploying user
or root* to *arbitrary metric names and label values in Prometheus*. Anyone who
can write there can already run the jobs, so this adds no privilege.

### The weekly audit cannot read its own token

`.github/workflows/weekly-audit.yml` runs Claude in a job that holds
`CLAUDE_CODE_OAUTH_TOKEN`, and whatever that job prints is public.

- **The token is stripped from every command Claude starts**, and deny rules
  refuse reads of `/proc`, `/sys` and the other places that hold it on disk.
- **The sandbox fails closed**, and a step with no AI in it fails the job unless
  the transcript shows the sandbox blocking a planted command.
- **Nothing it edited runs beside a secret**, and its own token is read-only
  ([ADR-0231](adr/0231-let-the-weekly-audit-prune-one-area-in-place-of-a-ledger.md)).
  The job with the write token runs `scripts/check-audit-patch.sh` from `main`
  before it applies the patch, and nothing from the tree after.
- **Nothing is published until gitleaks has read it**
  ([ADR-0174](adr/0174-scan-the-audits-transcript-before-it-publishes.md)), after
  it first reports a token planted for it.

A finding that would publish a weakness goes to `docs/audit/FINDINGS.md` as a
`private` row that says only `Lemmiwinks#N`, an issue in a private repository
([ADR-0165](adr/0165-track-private-audit-findings-in-lemmiwinks.md)). A workflow
with no AI in it opens the issue from the private Gerrrt/audit-sync
([ADR-0166](adr/0166-open-pending-private-findings-from-lemmiwinks.md)). Its
token could merge a green pull request here, so it is held in a repository only
its owner writes to, and a leaked one is revoked at once
([ADR-0168](adr/0168-hold-the-ledger-token-in-a-repository-nothing-else-writes.md)).

### A risky pull request waits for the owner to read it

Claude acts through the owner's token, so GitHub cannot tell the two apart. A pull
request that changes a merge gate, Claude's rules, a secret, `ansible/` or `tofu/`
fails the required check *Human read* until the owner adds the `human-read` label,
and a push takes the label off again
([ADR-0175](adr/0175-hold-risky-pull-requests-for-the-owners-human-read-label.md)).
A pull request can still edit the job or report the check itself; only a check
from outside Actions, or a separate account for Claude, would close that. Claude
is barred from the label by a rule, not a permission.

### The WAN is scanned from outside every week

A workflow in the private Gerrrt/audit-sync scans every TCP port of the WAN
address weekly, and files an issue in Lemmiwinks for any open port it does not
expect ([ADR-0182](adr/0182-scan-the-wan-from-outside-weekly-from-audit-sync.md)).
The name, the address and the result stay there, for the reasons below.
It sees TCP over IPv4 only, so an inbound UDP forward would pass it, and a WAN that
drops everything reads the same as a house that is off.

## What this repository deliberately does not publish

A complete fingerprint of a house is not published. Withheld on purpose:

- **Full MAC addresses.** Truncated to the OUI, which keeps the vendor and drops
  the unique identifier. Full MACs enable device tracking and, on some networks,
  access control bypass. This is also why the unknown-device rules hold no
  allowlist. The lab guests' MACs, and the domain guests' SMBIOS UUIDs, are read
  by `tofu/` from a gitignored file on `phoenix` and escrowed in
  `secrets/tofu.sops.yaml`. Git history still holds the ones once committed in
  `tofu/guests.tf`.
- **Owner-linked device names.** Personal devices are listed by role
  (`laptop-01`) rather than by person, and a child's bedroom is not labelled.
- **Camera-to-room mapping.** Knowing there are nine cameras is fine. Knowing
  which one covers which door is a physical-security detail.
- **The WAN address**, firewall rule bodies, and Wi-Fi configuration.
- **The WireGuard endpoint and its listen port**: a repository that withholds the
  WAN address and then publishes the port a VPN answers on has withheld nothing.
  The design, the peer subnet and the rules are published
  ([ADR-0042](adr/0042-terminate-the-remote-path-on-the-lab-and-route-it.md));
  where to send a packet is not. That includes **the dynamic DNS hostname, its
  provider, the account and the update token**
  ([ADR-0044](adr/0044-answer-the-endpoint-with-dynamic-dns-from-morpheus.md)),
  because naming the provider narrows the search for the name to one zone.
- **Anything in an image besides its pixels.** EXIF from a phone photo carries a
  GPS fix and the camera's serial, and a draw.io PNG carries the whole editable
  diagram. `scripts/check_image_metadata.py`, run by `lint.sh`, fails a tracked
  PNG with any chunk a renderer does not need or bytes after its end marker, and a
  JPEG with EXIF, XMP, IPTC or a comment. SVG is neither checked nor refused, so a
  drawn SVG is read by eye before it is committed. Git history still holds two
  older diagrams with their source embedded, naming devices by room.

**Rack patch-cable colours are published**, and that is a deliberate exception. It
is the same *shape* of information as the camera-to-room mapping but not the same
*reach*: a room mapping is useful remotely, and a cable colour only to someone
already standing at the rack. It tells a maintainer a great deal. See
[ADR-0009](adr/0009-colour-vlans-by-cable-not-by-trust.md).

**The SSH login allow-list, the accounts and the key names are published**, and
that is accepted, not missed. `SshLoginOutsideExpectedSet` lists every (host, user,
source) that may log in without paging, which tells an attacker which logins will
not alert. It stays, for three reasons. Git history already holds it. The scripts
and units the hosts run name the same accounts, and cannot be withheld without
templating every one. And the logins are held by more than the list: the jobs' and
backup keys each run one forced command, and most of the rest need an admin
workstation and the operator's key. Every login outside the list still pages.
