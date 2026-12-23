# Runbook: Swap neo for the CRS326

**Target:** `neo` at `10.7.7.2` — the MokerLink 26-port managed switch at U9 of
the 9U rack, replaced by the MikroTik CRS326-24G-2S+RM at U21 of the 32U rack
**Time:** about two hours at the bench, then a 30–60 minute window with the house
offline, then a pass over the documents
**You will need:** physical access to the rack, a workstation on Hicks, the age
key on the monitoring host, and the estate CA at `certificates/ca.pem`

[ADR-0041](../../adr/0041-run-the-crs326-on-routeros-and-keep-neo-and-its-switch-lan.md)
decided what the new switch is and how it is configured; this is how it gets
there. The switch is replaced for one property — a TLS management interface, so
the read-write admin credential stops crossing the wire in clear through the
device it protects — and
[#84](https://github.com/Gerrrt/HomeLab/issues/84)'s un-deletable SNMP community
closes with it, because it leaves with the firmware.

**`neo` carries every VLAN.** Phase 2 takes the whole house offline: no
internet, no wireless, no televisions, no cameras. Schedule it outside working
hours and share it with another rack visit rather than giving it its own.

**Do Phase 1 completely before booking the window.** Everything except the
cabling can be done on a bench with the switch on a desk, and the entire point
of the split is that the window is cabling and verification, not configuration.

> [!NOTE]
> **Executed.** Phase 1 at the bench on 2026-10-05; Phase 2 on 2026-11-05, in
> the window of the move into the 32U rack
> ([`move-into-the-32u-rack.md`](move-into-the-32u-rack.md)); Phase 3 in the
> pull request that moved the scrape to SNMPv3, 2026-11-07
> ([#444](https://github.com/Gerrrt/HomeLab/issues/444)). It stays as the
> procedure for the next switch, and as the record of what each step was for.
> Read [`changelog.md`](../../changelog.md) for what the window found.

---

## Read this part first

**Three ways this locks you out. Two of them are silent.**

1. **The firewall pass names port 80.** [`network.md`](../../network.md) records
   the switch LAN as blocked apart from `10.7.7.2:80`. Disable plain `www` on
   the switch before widening that rule to `443` and you have a switch that is
   up, correctly configured and unreachable from the workstation you are
   standing at. **Widen first, prove the new UI, close `80` last.**
2. **Bridge VLAN filtering is one commit from a dead trunk.** On RouterOS the
   config that decides which ports carry which tags is the config the management
   path rides on. This is why ADR-0041 keeps the untagged `10.7.7.0/24` link
   from `morpheus`'s `igc0` to the trunk port, `sfp-sfpplus1` since 2026-12-18
   (port 1 before it): no tag has to be right on either end. It
   still rides that port's PVID, frame admission and the switch-LAN VLAN's
   membership, so a commit that touches those can cut it too; the serial
   console is the way back in that depends on none of it. Do not put
   management on a tagged VLAN "while you are in there".
3. **A used RouterOS device arrives with its last owner's configuration**,
   users and all — the same lesson `security.md` records for `smaug`'s Intel
   AMT, where a second-hand server arrived with the factory default still set on
   a management plane nobody thought to look at. Reset it before it touches the
   network, not after.

**Silence Alertmanager before Phase 2.** Pulling the core switch is
indistinguishable from the estate burning down, and the alerts are real ones
that page a real person.

---

## Phase 1 — at the bench, before any window

Nothing here touches the running estate. The switch is on a desk, on its own
cable to a laptop.

### 1.1 Capture the MokerLink first, while it is still running

This is the step that makes the window recoverable, and it is the one most
easily skipped because the new switch is the interesting object.

**Export the MokerLink's running configuration and write down its full port map
— every port, its VLAN membership, tagged or untagged, and what is plugged into
it.** No document in this repository records the map. `architecture.md` has the
topology and `network.md` has the addresses; neither has a per-port map, so if
you unplug 26 cables without one, the house comes back wrong and you will be
diagnosing it at midnight with no switch to compare against.

**One port is written down, and the capture is worth checking against it.**
`smaug` is on **port 15**, untagged VLAN 40, PVID 40 — read off the switch on
2026-09-17 and recorded in [`build-the-nas.md`](../build-the-nas.md) §0.2b, which
is the step that put it there. The wiki's `infrastructure/switching` page
carries dated readings of the whole map and is the authority for it, which is
why the map is not copied in here
([ADR-0026](../../adr/0026-check-the-documents-where-the-truth-is.md)). Neither
record substitutes for reading the live switch — but a capture that disagrees
with either is worth a second look before 26 cables come out.

**Count the copper.** The MokerLink has 26 copper ports; the CRS326 has 24 ×
RJ45 plus 2 × SFP+, which do not take an RJ45 patch lead. If more than 24 copper
ports are actually populated, **an SFP+ copper module is a purchase**, and by
[`roadmap.md`](../../roadmap.md)'s own rule the PR that buys it edits *Everything
still to buy* in the same commit. Establish this now, not at the rack.

Nothing in the estate uses PoE, so there is no powered-port shortfall to plan
around.

### 1.2 Intake

Confirm the OS and version it booted, the serial and the management MAC:

```text
/system/resource/print
/system/routerboard/print
/interface/print
```

Check the box for rack ears and a power supply — it is a used listing. **This
model is DC-only**: a `DC 10–28V` barrel jack and no AC inlet, so "a power
supply" means MikroTik's 24 V adapter, and the unit bought for this swap
arrived without one (2026-09-23); a 24HPOW was delivered for it on
2026-09-26. A 48 V MikroTik adapter has the same plug
and is outside the jack's range. **These
facts go into [`hardware.md`](../../hardware.md)**, replacing its "go here when
the bench steps are done" line, and that edit can land on its own before the
window.

### 1.3 Reset, then RouterOS

Boot RouterOS, not SwOS. ADR-0041 records why at length; briefly, SwOS serves
HTTP only and speaks SNMP v1 and v2c only, which is both of the firmware limits
this purchase exists to escape.

**Get it onto v7 long-term first.** The commands here use v7's syntax, and
the unit bought for this swap arrived on 6.48.6, which is end of life. With no
internet at the bench, download the ARM `.npk` files on the workstation and
drop them into WebFig's *Files*, at `192.168.88.1` from a static address on
that subnet. Go to the last 6.49 first, then to v7, rebooting after each, then
run `/system/routerboard/upgrade` and reboot once more. Ask the update server
which v7 is long-term rather than guessing from the download page:
`curl https://upgrade.mikrotik.com/routeros/NEWESTa7.long-term`. The switch
has 16 MB of flash. If an upload reports not enough space, the fallback is
Netinstall, which has no macOS build.

Wipe whatever the last owner left. This also removes `192.168.88.1`, so
reconnect with WinBox's *Neighbors* tab, by MAC:

```text
/system/reset-configuration no-defaults=yes skip-backup=yes
```

Then set a unique admin password, from the password manager, and record where it
lives in [`controls/credentials.yaml`](../../../controls/credentials.yaml) alongside the others.

Switch off the features a switch never uses. Keep `scheduler`, which the log
heartbeat needs, and name it: device-mode survives
`/system/reset-configuration`, so a used switch may arrive with it off, and
the update changes only what it lists:

```text
/system/device-mode/update scheduler=yes socks=no fetch=no pptp=no l2tp=no bandwidth-test=no sniffer=no ipsec=no romon=no proxy=no hotspot=no smb=no email=no zerotier=no
```

The command waits for a press of the reset button, within five minutes. Tap it
with a paperclip and let go; the switch reboots and applies the change. If
the countdown reaches zero, the change is cancelled and nothing is applied.
`/system/device-mode/print` then shows each one as `no`.

### 1.4 The certificate

Issue the leaf from **the estate's CA**, not the sensitive tier's — the tier's
root issues seven-day leaves over ACME for `trinity` and a switch cannot ask for
a renewal ([ADR-0037](../../adr/0037-give-the-sensitive-tier-its-own-root-and-issue-beneath-it-over-acme.md),
[`generate-certificates.md`](../generate-certificates.md)). Run it **from the main
checkout on the monitoring host**, not from a worktree, so it lands in the
`certificates/` the live stack uses:

```bash
make certs ARGS="--host neo.matrix.elysium --ip 10.7.7.2"
```

Both SANs matter: the name for normal use, the address because it is the
break-glass form when `morpheus` is the thing you are diagnosing. That produces
`certificates/neo.matrix.elysium.pem` and `certificates/neo.matrix.elysium-key.pem`.

Upload both to the switch and import them, then bind `www-ssl`. **Leave plain
`www` enabled for now** — it is closed in Phase 2, after the firewall rule moves
and the new UI is proven:

```text
/certificate/import file-name=neo.matrix.elysium.pem
/certificate/import file-name=neo.matrix.elysium-key.pem
/ip/service/set www-ssl certificate=neo.matrix.elysium disabled=no
```

Confirm the browser trusts it without a warning. If it does not, the leaf is
wrong or the CA is not installed on the workstation — fix that here, where there
is no outage running.

**RouterOS 7.23 also puts a `reverse-proxy` service on `443`, enabled.** With
it on, the HTTPS login page loads without a warning and WebFig then sits on
"Connecting" while plain `http` works (2026-10-05). Disable it, along with the
other services that a reset to no defaults leaves on and nothing here uses:

```text
/ip/service/disable reverse-proxy,ftp,telnet,api,api-ssl
```

That leaves `ssh`, `winbox` (the way back in by MAC), `www` until Phase 2 and
`www-ssl`. `api-ssl` is turned back on later, for Home Assistant alone, by
[`connect-the-switch-to-home-assistant.md`](../connect-the-switch-to-home-assistant.md)
([ADR-0111](../../adr/0111-read-the-switch-from-home-assistant-over-api-ssl.md)).
Do that after the swap, not here. A reset switch has nothing to take time from on the bench and
keeps whatever date it last had, so set the clock by hand in UTC with
`/system/clock/set`.

### 1.5 SNMPv3, and no v2c

Follow §4 of [`rotate-snmp-community.md`](../rotate-snmp-community.md) for the
passphrases and for the five repository files that change. RouterOS configures
v3 users under `/snmp/community` with `security=private`, which reads oddly if
you are expecting a separate user table.

**Nothing the MokerLink held is carried across.** `security.md` records that the
MokerLink's SNMP community leaked into a local session transcript on 2026-08-20
and was *deliberately not rotated*, because rotating it meant repeating the
residual — the firmware would not persist the deletion of the old one. That
reasoning expires with the hardware, but only if the value does too. Generate
the v3 passphrases fresh (`make gen-secret ARGS=--snmp` for the shape, §4.1 of
[`rotate-snmp-community.md`](../rotate-snmp-community.md) for the procedure) and
derive nothing from the community the old switch used. A leaked credential that
migrates onto its replacement has survived the swap that was meant to retire it.

Restrict the agent to the scraper at `10.0.99.20` — the switch has address-based
access control and the MokerLink did not, so this is a control the estate gains
rather than one it carries across. **Configure no v2c community at all**, not
even a fresh one: ADR-0041 decision 4 turns v2c off. RouterOS ships a default
`public` row that cannot be removed, so disable it with
`/snmp community disable [find name=public]` and check that
`/snmp community print` shows it disabled. Prove it with `snmp-verify.sh` pointed at the bench address before
the switch is ever racked; that proof is what closes #84, and doing it here
means the window does not have to.

### 1.6 The port map, and mirroring stays off

Build the bridge and its VLAN membership from the map captured in §1.1. Keep the
management path untagged on the trunk, `sfp-sfpplus1`, and give `sfp-sfpplus2`
the WAN's PVID 2, as [`network.md`](../../network.md#wan) has them. Since
2026-12-18 the switch carries the house's internet: a map that misses the cage
the modem is in drops it.

**Do not configure port mirroring.** The capability is why the CRS326 met #444's
criteria, and [ADR-0006](../../adr/0006-detect-at-the-chokepoint.md) decided the
sensor belongs on `morpheus` at the chokepoint with the switch's mirroring
disabled and available on demand. Buying a device that can mirror was never a
decision to mirror.

---

## Phase 2 — the window

House offline. Alertmanager silenced. The MokerLink stays on the bench, cabled
and powered, until Phase 3 passes.

1. **Widen the firewall pass to `443`** — the rule in `network.md` that admits
   `10.7.7.2:80`. Both ports open for the duration of the window. On
   `morpheus` it is *Allow HTTP to LAN Switch* on the Hicks interface, read
   from `pfctl -sr` on 2026-10-05. Copy it beside itself with the destination
   port set to HTTPS, rather than editing it.
2. Rack the CRS326 (U21 of the 32U rack; it was racked there on 2026-10-12). Move the two S+RJ10s across with it.
   Cat6 from `morpheus`'s `igc0` to the S+RJ10 in **`sfp-sfpplus1`**, the
   trunk, and the modem's to the one in **`sfp-sfpplus2`**, the WAN. Until
   2026-12-18 the trunk was port 1 and the modem went to `morpheus` directly.
3. Move the patch leads, following the §1.1 map.
4. Verify **from the address before the name**: `https://10.7.7.2/` reaches the
   UI and the certificate validates. `neo.matrix.elysium` depends on Unbound on
   `morpheus`, which depends on the switch you have just replaced.
5. Walk the VLANs: internet, wireless, a camera on Skids, a host on VLAN 99, the
   lab on VLAN 30.
6. Confirm the SNMP scrape is up: `up{job="snmp"}` for `10.7.7.2` is `1`, over
   v3 once the repository half is applied. There is no `switch-ui` probe to
   check. It was removed on 2026-09-06, as the comment in
   [`blackbox.yaml`](../../../stacks/observability/prometheus/targets/blackbox.yaml)
   records, and the UI is proven by step 4.
7. **Only now**, disable plain `www` on the switch and narrow the firewall rule
   from `80` to `443`: delete the HTTP original and keep the HTTPS copy. Prove
   the UI again afterwards.
8. **Delete *Allow blackbox probe from Prometheus to Switch*** on the Winterfell
   interface. It passes `10.0.99.20 → 10.7.7.2:80`. The comment in
   [`blackbox.yaml`](../../../stacks/observability/prometheus/targets/blackbox.yaml)
   says that rule was dropped and no probe uses it, but `pfctl -sr` on
   `morpheus` still listed it on 2026-10-05. Once `www` is off it reaches
   nothing. Leave *Allow SNMP from Prometheus to Switch* beside it.

If any of 4–6 fails and is not fixed within the window's budget, roll back: the
MokerLink goes back into the rack, the patch leads go back by the same map, and the
firewall rule goes back to `80`. A failed swap that is reverted is a short
outage; a failed swap that is debugged live is not.

---

## Phase 3 — the documents and the configuration

This is where the estate stops describing a MokerLink. None of it is urgent, and
all of it is the point.

- [`network.md`](../../network.md) — the LAN row, the `10.7.7.2` notes, the
  `[^MokerLink]` footnote, and the Hicks rule that now names `443`. **Rewrite
  the note explaining why the switch LAN exists**: it currently says the UI
  "will not bind to a tagged interface", which was the MokerLink's limit and is
  not the CRS326's. Left as written, the next reader correctly concludes the LAN
  can go, and removes the way back in. ADR-0041 has the replacement reasoning.
- [`hardware.md`](../../hardware.md) — the Rack table, and the CRS326 entry
  moves from *still moving* to on-hand with its serial and MAC.
- [`architecture.md`](../../architecture.md) — the mermaid node label.
- `generator.yaml`'s `mokerlink` module and `auth_mokerlink`,
  `prometheus/targets/snmp.yaml`, and the switch block in
  `network.rules.yaml`. **Do not carry the port references across unchecked**:
  this is a 24 + 2 device replacing a 26-port one, so `ifIndex` and `ifName`
  change, and any rule or dashboard panel naming a port needs re-deriving.
- **No `switch-ui` probe, and none is added.** An earlier draft of this list
  said to move it from `http` to `https`. There was nothing to move: both
  probes were removed on 2026-09-06, when the switch LAN was closed to VLAN 99
  apart from SNMP. `prometheus/targets/blackbox.yaml` records why, and bringing
  one back would need a new `10.0.99.20 → 10.7.7.2:443` pass, which is a
  segmentation decision. Decided 2026-09-23 to leave it out: the SNMP scrape
  already watches the switch. The cost is that the leaf's expiry pages nobody,
  so this phase adds a dated row for it to
  [`successor-handover.md`](../successor-handover.md#what-fails-soonest-if-nobody-touches-anything).
- `SNMP_COMMUNITY_MOKERLINK` in `secrets/observability.sops.yaml` has no
  consumer once v2c is off, and its name is a misnomer the moment `neo` is a
  MikroTik. Retiring it touches `observability.example.yaml`,
  `render-config.sh`, `verify-key-backup.sh` and `generator.yaml`. **Run
  `make render` and `make reload` from the main checkout**, never a worktree —
  render writes into the tree it runs from, and a worktree render produces a
  file no container mounts.
- `snmp-verify.sh`'s GETBULK `WARN` becomes a `FAIL` again, now that the device
  it excused is gone.
- `snmp-walk.sh` exists because the MokerLink locks up under normal polling. If
  the CRS326 does not, the script is a workaround for a device nobody owns —
  delete it on that evidence, not on the assumption.
- [`security.md`](../../security.md#known-exposure) — the GETBULK and plain-HTTP
  residuals close. It is the accepted-residual record, so they close with the
  date and the proof, not by deletion.
- [`roadmap.md`](../../roadmap.md) — the #84 and #444 entries leave it, and
  what the swap found goes to [`changelog.md`](../../changelog.md) under the
  day's date.

Close [#84](https://github.com/Gerrrt/HomeLab/issues/84) on `snmp-verify.sh`
clean over GET **and** GETBULK, against the new device and against the old
community. Then close
[#444](https://github.com/Gerrrt/HomeLab/issues/444).

---

## Restoring neo from its nightly export

`make backup-switch` takes neo's `/export` daily at about 09:45, encrypts it to
the same recipients as the firewall's export, and keeps thirty here and on
`oracle`. To list them, on both sides:

```bash
make backup-switch ARGS=--list
```

If `prometheus` is gone, fetch the newest from `oracle` into a checkout on a
machine that holds an age key:

```bash
ssh atropos@10.0.99.30 homelab-backup-gate list backups/switch
```

```bash
mkdir -p backups/switch && ssh atropos@10.0.99.30 homelab-backup-gate get backups/switch config-<STAMP>.sops.yaml > backups/switch/config-<STAMP>.sops.yaml
```

The list is newest last. These are the verbs of `oracle`'s gate, which lists
and reads but never deletes
([ADR-0204](../../adr/0204-let-the-backup-keys-add-to-oracle-and-never-delete.md)).

Decrypt it to RAM, not to disk, readable by you alone:

```bash
(umask 077; sops --decrypt --input-type yaml --output-type binary backups/switch/config-<STAMP>.sops.yaml > /dev/shm/neo.rsc)
```

Bring the switch to the state §1.3 leaves it in: RouterOS 7 long-term and
`reset-configuration no-defaults=yes`. Import the leaf certificate and its
key first, under the name `neo.matrix.elysium`, as §1.4 does: the export's
`www-ssl` and `api-ssl` lines name it, and fail to import without it. Then
upload `neo.rsc` through WinBox's *Files*, and import it:

```text
/import file-name=neo.rsc
```

The import turns VLAN filtering on part-way through, so a WinBox session by MAC
may drop. The import carries on. Reconnect from the switch LAN at `10.7.7.2`,
check the import reported `Script file loaded and executed successfully`
(in `/log/print` if the session dropped),
then delete `/dev/shm/neo.rsc` on the workstation.

The export leaves out three more things. Put them back by hand:

- **Users.** The groups come back with the import, the users do not. Add
  `gerrrt` with the address list from [`network.md`](../../network.md), and
  `homeassistant` as
  [`connect-the-switch-to-home-assistant.md`](../connect-the-switch-to-home-assistant.md)
  §3 sets it. Add `backup` with address `10.7.7.1/32` and `prometheus`'s public
  jobs key (`/user/ssh-keys/add user=backup key="<~/.ssh/id_ed25519_jobs.pub>"`,
  [ADR-0152](../../adr/0152-give-prometheuss-jobs-a-key-of-their-own.md),
  which RouterOS 7.24 takes; on a release that refuses it, upload the file and
  use `/user/ssh-keys/import`). The reset brings the default `admin` back,
  enabled: once `gerrrt` logs in, run `/user/disable admin`.
- **The SNMPv3 passphrases.** The `prometheus` community comes back without
  them. Set the values the repository's secrets already hold, the way §1.5
  and [`rotate-snmp-community.md`](../rotate-snmp-community.md) §4 set them, not
  fresh ones, then run `make snmp-verify`.
- **Device-mode.** It is not configuration, so it is not in the export. If
  `/system/device-mode/print` shows the features on, set it again (§1.3). It
  needs the reset button.

Then run `make backup-switch` once by hand, which proves the `backup` login
end to end.

## Also required

- The MokerLink leaves the estate carrying a community that cannot be deleted,
  that is known to have leaked, and an admin password that has crossed the wire
  in clear for its whole life. Wipe what can be wiped and do not re-home it onto
  anything that matters.
- The leaf is good for 825 days and the switch cannot renew it. Put the expiry
  in the diary — [`schedule-maintenance.md`](../schedule-maintenance.md) is where
  the estate's dated obligations live.
