# Security policy

This repository documents and configures a private home network. It is not a
product and has no users other than its owner, so "supported versions" does not
really apply — `main` is the only branch that means anything, and it is what the
lab runs.

What *is* useful here is a clear answer to two questions: what to do if you spot
a problem, and what is already known.

## Reporting something

If you find a misconfiguration, a leaked credential, or a weakness in what is
published here, please report it privately rather than opening a public issue:

- **GitHub Security Advisories** — [open a draft advisory](https://github.com/Gerrrt/HomeLab/security/advisories/new)
  (preferred; it stays private until fixed)
- Failing that, a GitHub issue *without* details, asking for a contact.

Please do not open a public issue containing a working credential, a capture, or
anything that would let someone else reach the network before it can be fixed.

This is a personal project, so there is no SLA. Realistically: acknowledgement
within a few days, and credential exposure treated as urgent.

### What happens after a report

The maintainer ([`GOVERNANCE.md`](GOVERNANCE.md)) handles every report, in
this order:

1. **Acknowledge** on the advisory, within a few days.
2. **Triage.** Reproduce it against `main` from the repository, never by
   probing the house. Decide whether it is real, how far it reaches, and
   whether a credential is exposed. If it is not a vulnerability, say why on
   the advisory and close it.
3. **Contain first when a credential is out.** Rotate the credential on the
   device or service before anything else, because a value that was public
   stays public. If it is in git history, follow
   [`purge-git-history.md`](docs/runbooks/purge-git-history.md) after the
   rotation, not instead of it.
4. **Fix in private.** Work on the advisory's temporary private fork, never
   on a branch of this public repository, whose commits would show the
   weakness before it is fixed. The fix goes through the same required
   checks as any change.
5. **Publish.** Publish the advisory once the fix is live on the hosts it
   affects, and request a CVE through it if one applies.
6. **Credit** the reporter in the advisory and in the *Known exposure* row,
   unless they asked not to be named.
7. **Record it.** Add or update a row in *Known exposure* below, and a
   changelog entry in [`docs/changelog.d/`](docs/changelog.d/README.md). If
   the weakness is accepted rather than fixed, the row says so and why.

### Please don't

The lab is a home network, not a bug bounty target. Scanning, probing or
attempting to reach any host described in `docs/network.md` is unwelcome and not
authorised. Everything worth reviewing is in this repository — review the
configuration, not the running system.

## Known exposure

Documented rather than quietly fixed, because a known and written-down exposure
is a very different thing from an overlooked one. Full detail in
[`docs/security.md`](docs/security.md).

| What | Status |
| --- | --- |
| A used server arrived with Intel AMT enabled on the factory-default credential | Found 2026-09-16 on `smaug`, the ThinkServer TS150 of [#413](https://github.com/Gerrrt/HomeLab/issues/413), during the pre-build firmware pass: the MEBx accepted Intel's default `admin`, so no password had ever been set, and `Manageability Feature Selection` read `Enabled`. The ME network name and domain were blank, which is evidence it had never been provisioned rather than proof. **Closed the same day and before the host carried anything**: a new ME password, `Unconfigure Network Access` → `Full Unprovision` while the feature was still enabled, then the feature disabled, verified by the `<CTRL-P>` prompt no longer being offered at boot. Disabled rather than hardened, unlike `shiva` under [ADR-0033](docs/adr/0033-keep-the-ilo-on-the-lab-segment.md): that BMC serves a headless hypervisor in a rack, where a remote console earns its keep; this is a tower with a monitor beside it, and an out-of-band plane on the segment with the televisions buys it nothing. The general lesson is the one [`hardware.md`](docs/hardware.md) already records for the CRS326 — a second-hand device arrives carrying whatever its last owner left on it, and the management plane is the part nobody thinks to look at. |
| SNMP community committed in plaintext, shared across firewall, switch, UPS and BMC | Removed from `HEAD` and replaced with four distinct per-device SOPS-encrypted values. Rotated on all four devices; each answers to its own new community. The firewall, the UPS and the BMC additionally refuse the old one — and **neither the BMC nor the UPS card answers a community at all any more**, both being polled over SNMPv3 authPriv with SNMPv1 switched off and the former community proved refused, the BMC on 2026-09-20 and the card on 2026-09-21 ([#85](https://github.com/Gerrrt/HomeLab/issues/85)). Two of the four values this row is about are therefore retired rather than rotated. **The switch's copy closed on 2026-11-05 by the hardware leaving, not by a measurement:** the MokerLink served GETBULK to any short community without checking, so whether it still held this original string was never measured, and the CRS326 that replaced it has no enabled v2c community. The 2026-11-07 refusal test below is of the later per-device value, not this one — see below. The original shared string has been purged from git history, though it must still be treated as public — it was reachable in a public repository and cannot be un-seen. |
| The pfSense and MokerLink SNMP communities, in local Claude Code session transcripts | Found 2026-09-21, at the moment it happened: a command inspecting one auth block printed the whole of `snmp-exporter/.rendered/snmp.yaml`, whose redaction covered the `password` fields and not the `community` ones, putting both live v2c values into this repository's session transcript and a cached tool-result file. A value-level sweep of `~/.claude/projects` found them in a third file as well — a session from an unrelated project, which predates 2026-09-21 and makes the exposure older than the command that revealed it. All three were redacted in place and set to mode 600, and a re-sweep finds nothing. Never committed, never synced, never off the host. **Deliberately not rotated.** The MokerLink's value retires with the hardware within days, on the reasoning the row below already sets out; the firewall's stays, its blast radius being what the *SNMPv2c* section of [`docs/security.md`](docs/security.md) describes for a poll that never leaves Winterfell. The two SNMPv3 devices were unaffected — their four passphrases were checked individually against every file under `~/.claude/projects` and appear in none. |
| Grafana `admin`/`admin` with anonymous Admin access enabled | Fixed — anonymous auth off, password from SOPS |
| Passphrase-encrypted TLS private keys under `certificates/` | Removed from `HEAD` and purged from history. A new CA and leaf have been generated with [`scripts/gen-certs.sh`](scripts/gen-certs.sh); the old keys are superseded and should be treated as compromised wherever they were ever trusted. |
| Decrypted secrets in editor undo files, written by `make secrets-edit` | Found 2026-08-20: three files under `~/.local/state/nvim/undodir/` holding the live pfSense, APC and iLO SNMP communities in plaintext, mode 664. Shredded. `make secrets-edit` now hardens `$EDITOR` before handing it plaintext, so it cannot recur. Never committed and never left the host, so those three communities were not rotated on that basis. |
| Alertmanager webhook URL and the MokerLink SNMP community, in a local Claude Code session transcript | Found 2026-08-20 by a value-level sweep of the host. Redacted in place; mode 600, never committed or synced. The webhook topic was rotated — on the public ntfy instance the topic name *is* the credential, there is nothing to revoke — and delivery re-verified end to end. The switch community deliberately was not: rotating it means the `neo` residual below all over again. **That reasoning is spent, and this value now retires with the hardware.** The overwrite it was afraid of was done on 2026-09-12 and persisted, and the MokerLink is being replaced by a switch commissioned with SNMP v2c off entirely — so what retires this community is not a fresh community but the absence of one. The thing that must not be carried across is any value the MokerLink held, passphrases included. **Retired 2026-11-05**, when the CRS326 replaced it with no enabled v2c community and v3 passphrases generated fresh ([#444](https://github.com/Gerrrt/HomeLab/issues/444)); the switch section below the table has the proof. |
| Pre-purge objects still served by GitHub after the history rewrite | The 2026-08-19 rewrite (`021d2b6`) removed both secrets above from every *reachable* commit, but GitHub still serves the orphaned objects by SHA. Verified 2026-08-26: `647d90a`, `21afcad`, `efb2632` and `ee3d443` all still resolve through the API, and the tree at `21afcad` still lists `certificates/Gandalf.Gondor.Lab/ca-key.pem` and `cert-key.pem`. Re-checked 2026-12-21: all four still resolve. Garbage collection requested from GitHub Support on 2026-08-26 — **still pending**, with no answer recorded since; this is the [purge runbook](docs/runbooks/purge-git-history.md)'s *Afterwards* step, and it is the last one outstanding. The repository has no forks and a network count of 0, so nothing else is perpetuating them. Both credentials were rotated *before* the rewrite, so this changes nothing about their status: the old keys and the old community remain superseded and must still be treated as public. Re-check with `gh api repos/Gerrrt/HomeLab/commits/647d90a --jq .sha` — a `404` means GitHub has collected them. |
| Alertmanager published on `0.0.0.0`, letting anyone who could reach it silence an alert | Fixed 2026-08-30 — 9093 now binds to `127.0.0.1` ([#70](https://github.com/Gerrrt/HomeLab/issues/70), [ADR-0012](docs/adr/0012-publish-only-ports-with-an-off-host-consumer.md)). This was the sharpest of the three because a silence switches off monitoring and the record of it lives in the system being switched off. Nothing off-host ever used the port: silences are reached through Grafana, which proxies Alertmanager over the compose network behind a login, so closing it cost no capability. |
| Prometheus and Loki published on `0.0.0.0` with no authentication | Fixed — [#182](https://github.com/Gerrrt/HomeLab/issues/182), [ADR-0067](docs/adr/0067-authenticate-the-ingest-ports-with-a-token-per-client.md). Until then anything that could route to `10.0.99.20:9090` or `:3100` could read every metric and log line, inject metrics through the remote-write receiver, and delete log ranges through Loki's delete API, with firewall default-deny as the whole control. Prometheus and Loki now publish on `127.0.0.1` only. The host's address on both ports is an ingest proxy that serves a push to one token per agent (`oracle`, `trinity` and `Saruman`, and `gandalf` for metrics only), a query to one reader token (Glance, Home Assistant, the deploy script's arrival check), and the admin and delete APIs to nobody. `IngestAuthNotEnforced` pages if the published address ever answers a token-less request with anything but the proxy's 401. The tokens no longer cross the wire in cleartext: both ports serve TLS under the estate CA, and every client verifies it ([#764](https://github.com/Gerrrt/HomeLab/issues/764), [ADR-0086](docs/adr/0086-serve-the-ingest-ports-over-tls-under-the-estate-ca.md)). **One thing remains, deliberately:** loopback is unauthenticated, because a local user on the monitoring host already holds the SOPS key. The firewall still narrows who can try: Winterfell (99) itself and `Saruman`'s one pass from `10.0.30.20`. |
| The lab's Prometheus and Loki published to VLAN 30 with no authentication | Fixed — [#834](https://github.com/Gerrrt/HomeLab/issues/834), rolled out by `stacks/lab/README.md`'s ordered steps. `alexander` published both to the segment that exists to hold attackers (#436, 2026-09). Anything on it could `POST /-/quit`, forge series and delete log ranges in the lab's evidence store. They are now on `127.0.0.1`, behind `stacks/lab/Caddyfile`: one token per lab agent and a reader token, all the lab's own and never the estate's. The tokens no longer cross VLAN 30 in plain HTTP: the proxy serves TLS under the estate CA on `9443` and `13100`, and the plain `9090` and `3100` were closed on 2026-11-12 ([#1430](https://github.com/Gerrrt/HomeLab/issues/1430)). **One residual:** nothing pages if the proxy is bypassed, because the lab has no Alertmanager (ADR-0020, [#858](https://github.com/Gerrrt/HomeLab/issues/858)). |
| The monitoring host's disk and swap are unencrypted | **Accepted residual, not a fix in progress** — see below. |
| Loki's log volume has no size ceiling | **Accepted residual, not a fix in progress** — see below. Prometheus has a byte ceiling since [#184](https://github.com/Gerrrt/HomeLab/issues/184); Loki has no size-based retention to set, only time. `HostDiskWillFillIn24h` is the control. |
| The hypervisor's BMC shares a broadcast domain with the attack VM | **Accepted residual, not a fix in progress.** `shiva`, the iLO 4 at `10.0.30.10` on firmware 2.82, sits on ImaginationLAN, the segment [ADR-0014](docs/adr/0014-put-ifrit-on-imaginationlan-and-give-the-targets-no-route.md) gives to `gandalf`'s Kali VM, and a BMC does not get patched the way a guest does. [ADR-0033](docs/adr/0033-keep-the-ilo-on-the-lab-segment.md) keeps it there on purpose: the iLO is part of the estate under attack, and a BMC compromise in the lab costs the lab. Moving it to Winterfell would put an end-of-line BMC beside the firewall's admin UI and open three more ports on the Hicks list to reach its console. Controls: the BMC's own hardening (IPMI-over-LAN and unused services off, a credential shared with nothing in the house), and the lab tripwire — anything the BMC initiates toward another segment is a logged pass and a `LabSegmentReachedInternalNetwork` alert. Both done 2026-09-09: IPMI-over-LAN, SSH and iLO Federation off on the BMC, its account's credential shared with nothing in the house, its security log read for a baseline; and the `10.0.30.10 → 10.0.99.20/udp` "return path" rule deleted from `morpheus` — it had been evaluated 7.4 million times and matched zero packets, because pf state carries the scrape's replies, and it was the BMC's only path to the monitoring host's syslog listener. The scrape failed once at the reload and has been clean since; the lab interface now passes nothing across a segment except `Saruman`'s two agent ports. Re-read 2026-09-22, when [ADR-0042](docs/adr/0042-terminate-the-remote-path-on-the-lab-and-route-it.md)'s tunnel changed who can be on this segment: the residual was written against an attacker the operator starts on purpose, and it now also covers a remote peer — the operator's own devices, keyed and pinned to a `/32`, behind the same tripwire. It stands on the same reasoning; a peer that is not the operator's is ADR-0022's third trigger, not a widening of this row. Re-read 2026-11-13 over Redfish: the 2026-09-09 settings held, and the control had been weaker than this row described, because the tripwire watches the other segments and not the internet. A second local account with every privilege was deleted; the unauthenticated XML reply, SSDP and Federation's multicast discovery were turned off; the clock now comes from SNTP and every failed login is logged; and a block on `morpheus`, in place and tested by traffic since 2026-11-29, takes away the outbound internet the BMC had through its DHCP gateway. Detail in [`docs/hardware.md`](docs/hardware.md#management). |
| `smaug` ships no logs, and no absence rule can say so | **Accepted residual, not a fix in progress.** [ADR-0016](docs/adr/0016-open-casabonita-inward-and-keep-it-terminal-outward.md) reverses the monitoring direction for CasaBonita (40) so that nothing on that segment initiates upward: `prometheus` scrapes `10.0.40.30` over `99 → 40:9100`, and `smaug` runs no Alloy agent. Loki has no pull — ingest is a push or it is nothing — so the NAS ships no logs. Its SMART attributes went the same way until [ADR-0047](docs/adr/0047-collect-smaug-smart-through-a-root-cron-and-the-textfile-collector.md) put them under the scrape — a root cron job on the host writes a textfile the exporter serves, nothing initiating from 40 — and its patch state is deliberately not collected, an appliance having no `apt` to ask ([#483](https://github.com/Gerrrt/HomeLab/issues/483)). It is the one host in the estate whose compromise is invisible: Prometheus shows it alive and busy, and nothing shows what it did — on the segment whose stated assumption is that everything on it is already compromised. That is already true with nothing deployed on it: the blind spot is a property of the direction rather than of what runs there, and Jellyfin's network-facing indexer will land on a host that was invisible before it arrived. **Collecting the logs costs more than the gap.** A `40 → 99:3100` rule would be the first upward path in the estate, and it would put an agent token, which is write access to the log store, on the one segment whose stated assumption is that everything on it is already compromised. The ingest ports are authenticated since #182; that makes the token the thing a compromise of `smaug` would take, and it does not make handing one over cheaper. What still watches the segment is the `igc0.40` tripwire and nothing else — Suricata runs on Skids and Degens, not on 40. **No new alert is warranted, and that is the second half of this row.** `TerminalSegmentReachedInternalNetwork` fires on a `pass` from a terminal VLAN toward `30`, `50`, `99` or the switch LAN, which catches a compromise *leaving*; anything that stays on CasaBonita or egresses to the internet leaves no record at all, and a rule cannot be written against a record that does not exist. Decided under [#255](https://github.com/Gerrrt/HomeLab/issues/255); the detail is in [`docs/security.md`](docs/security.md). |

**The switch was the honest gap, and it closed on 2026-11-05** with the
hardware that caused it ([#444](https://github.com/Gerrrt/HomeLab/issues/444),
[ADR-0041](docs/adr/0041-run-the-crs326-on-routeros-and-keep-neo-and-its-switch-lan.md)).
`neo` (10.7.7.2) was a MokerLink 26-port managed switch until that day. Its
firmware did not persist a deletion from the SNMP community table, dropped its
agent on every attempt, and — measured 2026-09-12 — did not check the community
on GETBULK at all when the string was sixteen characters or fewer: any such
string was served a full walk of every table, from any host that could reach
UDP/161. Every earlier sighting of `public`, `private` or the old community
"still accepted" was that GETBULK answer. Over GET, after the stale rows were
overwritten on 2026-09-12, `public`, `private` and a junk string were refused,
and the previous community's row stayed unmeasured: that string was not to
hand. It was accepted as a residual bounded by the pfSense rule
that lets only `10.0.99.20` reach UDP/161 on the switch, with the replacement as
the fix.

The replacement is a MikroTik CRS326-24G-2S+RM on RouterOS 7.24.7, under the
same name and address. It has no enabled v2c community (RouterOS's default
`public` row cannot be removed, so it is there and disabled): SNMP is v3 authPriv for
one user, `prometheus` (SHA/AES), and the agent answers only `10.0.99.20`. The
passphrases were generated fresh at the bench on 2026-10-05; nothing the
MokerLink held was carried across, so the community that leaked on 2026-08-20
(above, in the table) did not survive the swap. **The proof, 2026-11-07:**
`scripts/snmp-verify.sh` passes `neo` over v3, and the device refuses a short
and a long junk community over both GET and GETBULK and refuses `public` and
`private`. The retired community is refused too: from `10.0.99.20`, the
pre-cutover `snmp-verify.sh` on `main`, which reads the old community from
the sops file rather than from a prompt, got no answer from `neo`, while the
same switch returned a 121-row SNMPv3 walk of its forwarding table that
minute. A GETBULK answer to a junk community is now `FAIL` in
that script rather than `WARN`, because no device on the estate needs the
exception any more. The MokerLink is back in the rack at U14 as a plain
switch for the two laptops on Winterfell. Nothing polls it, and `10.7.7.2`
now routes to `neo`. It was factory-reset before it went back in, which
cleared the old community from it, and its SNMP agent is off (reported by the
owner on 2026-11-07).

What is still open is tracked on the issue its row links, or in the row
itself where it has none, as the pending garbage collection does. The
procedures are in [`docs/runbooks/rotate-snmp-community.md`](docs/runbooks/rotate-snmp-community.md)
and [`docs/runbooks/purge-git-history.md`](docs/runbooks/purge-git-history.md).

There is no `.gitleaksignore`. There was one, enumerating nine historical
findings so the full-history scan stayed meaningful; the purge removed what it
acknowledged, so it was deleted. CI now scans the whole history with no
exceptions, which is the only way to know the purge worked — an ignore file
large enough to cover real findings can also hide new ones.

The unencrypted disk is a different kind of entry from the rest of that table.
The others each happened once and have a date; this one is a standing property
of the host. Measured on `prometheus` (10.0.99.20): `/dev/mapper` holds only
`control` and the LVM logical volume, so there is no LUKS anywhere — the root
filesystem is plain ext4 on LVM — and `/swap.img` is 4 GiB, unencrypted, on that
same filesystem.

The observability containers no longer page into it. Since
[#114](https://github.com/Gerrrt/HomeLab/issues/114) every service in the default profile sets
`memswap_limit` equal to its `mem_limit`, which disables container swap
outright (the services behind a profile, the login probe among them, set neither); the default is twice `mem_limit`, so adding memory limits without it
would have made this entry worse rather than better. The disk itself is
unchanged, and so is this row's status.

So `~/.config/sops/age/keys.txt` and the rendered artefacts under
`stacks/observability/snmp-exporter/.rendered/`,
`stacks/observability/alertmanager/.rendered/` and
`stacks/observability/.env` — which hold plaintext by design — are all mode 600
and owned by `robo`, and file permissions are the only thing protecting them.

Which makes anything that can ignore file permissions worth naming. Until
2026-08-31 the Alloy container was one: uid 0, every capability, and `/` mounted
read-only, so it could read the age key outright. It now holds no capabilities
and cannot ([#188](https://github.com/Gerrrt/HomeLab/issues/188)). The Docker
socket it mounted was the remaining path — that API can start a container with
`/` mounted read-write — and it is no longer mounted into Alloy at all: an
allowlisting proxy holds it and refuses `POST`
([#193](https://github.com/Gerrrt/HomeLab/issues/193)). That moves the boundary
rather than removing it, and the proxy is now the container to look at.
Permissions mean nothing to someone holding the disk.

This is accepted rather than tracked as work. The threat model in
[`docs/security.md`](docs/security.md) already excludes an attacker with
physical access to the rack, and this is that same exclusion stated at the
filesystem level: recycled hardware, a home lab, and full-disk encryption on a
headless host that must boot unattended after a power cut is a trade with its
own failure mode. It is written down because the undo-file row above
was only serious *because* of this — an undo file at mode 664 on an encrypted
disk is a much smaller problem, and the two facts are easy to lose track of
separately.

### Loki has no size ceiling, and rate limits would not give it one

`--storage.tsdb.retention.size=12GB` bounds Prometheus. Loki has
`retention_period: 720h` and no size equivalent, because Loki has no
size-based retention to configure — so it is the only store on this disk
bounded by time alone
([#189](https://github.com/Gerrrt/HomeLab/issues/189)).

**Rate limits are the obvious response and they do not solve it.** The lab
produces roughly 0.012 MB/s of logs, so even a deliberately tight 0.5 MB/s
`ingestion_rate_mb` is 40x headroom — and 0.5 MB/s still fills 59 GiB inside a
day and a half. Any limit loose enough not to drop real logs is loose enough to
fill the disk. There is no clean number, which is why one has not been picked.

What actually bounds this is **who can write**, not how fast, and since
[#182](https://github.com/Gerrrt/HomeLab/issues/182) that is authentication:
the push endpoint behind `10.0.99.20:3100` takes an agent token, and there are
three, one each for `oracle`, `trinity` and `Saruman`; `gandalf`'s token pushes
metrics only and is refused here. The volume is bounded
by trust in those three hosts rather than in every host that can route to the
port. A compromise of one of them could still fill the disk, and revoking its
line in the ingest proxy's Caddyfile is what stops it.

The measured position, so a later reader can tell drift from noise:
`loki-data` was 461 MB on 2026-08-31 and 549 MB on 2026-09-04 — about 22 MB a
day against 53 GiB free, which is years rather than months. Nothing here is
urgent; it is unbounded, which is a different property from close.

`HostDiskWillFillIn24h` is the whole control if that ever changes, so it is no
longer an untested rule: `stacks/observability/prometheus/tests/host.test.yaml` asserts it fires on a
disk that is filling, and stays quiet both on one that is full but stable and on
one that is filling with room to spare. That file was added with this residual
and for it — a residual is only as good as the control it leans on, and that
control had no test at all.

## What this repository will not contain

Some things are left out on purpose, so their absence is not mistaken for an
oversight: full MAC addresses, owner-linked device names, which camera covers
which door, the WAN address and the WireGuard endpoint, among others. The list,
and the reason for each, is set by
[`docs/security.md`](docs/security.md#what-this-repository-deliberately-does-not-publish);
this file does not restate it. Secrets are SOPS + age encrypted, and the
private key never enters the repository: see
[`secrets/README.md`](secrets/README.md).

## Controls in CI

Every pull request and every push to `main` runs:

- **`gitleaks`** over the working tree *and* full history, with rules for SNMP
  communities, inline Grafana passwords, PEM private keys and age secret keys.
- An assertion that every `secrets/*.sops.yaml` is genuinely encrypted, which
  needs no ability to decrypt.
- An assertion that no rendered or decrypted artefact — `.env`, `.rendered/`,
  `.purge-secrets.txt` — is ever a tracked file.
- Verification that every container image is pinned by **tag *and* digest**, so a
  moved tag cannot silently change what is deployed.
- Verification that every image any script, recipe, workflow step or runbook
  runs is resolved from `compose.yaml`, so a container cannot be started from an
  image the digest check never saw.

See [`docs/security.md`](docs/security.md) for the threat model and segmentation
rationale.
