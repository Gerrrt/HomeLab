# Hardware

A 32U open-frame rack, a firewall built from a refurbished mini PC, a
decommissioned enterprise server, and two laptops that were headed for a
landfill.

## Rack

**A four-post 32U open frame, set to 29" post to post.** Everything the estate
runs on is in it. [`move-into-the-32u-rack.md`](runbooks/records/move-into-the-32u-rack.md)
is how it was filled, and
[`current/rack-32u.svg`](diagrams/current/rack-32u.svg) draws the table below.

| U | Device | Powered by | Why here |
| --- | --- | --- | --- |
| U25–U32 | ViewSonic N1700W on an 8U VESA rack mount | PDU outlet 9, by its 12 V brick | The very top. The console's height frees the middle of the rack for air between machines. Light, so high is fine |
| U24 | 1U sliding keyboard and mouse shelf[^Drawer] | — | Directly under the screen, about 112 cm up. Front-mounted, 10.8" deep. It wobbles on its ear screws alone, so the KVM's shelf below it is mounted upside down with its flat top pressed against the drawer's underside, in place of the support rails the plan had |
| U23 | MT-VIKI 8-port KVM[^KVM], on a 1U vented shelf | PDU outlet 10 | Beside the console, so its console cables are short. Its lead sets reach the DL360 20 units down. The shelf is because the KVM is sold as a half-U device: its ears take two of a unit's three holes, unevenly spaced, so it sits off centre whichever pair is used. The shelf takes all three |
| U22 | Vented blank | — | Air over the CRS326. It is passive, and two S+RJ10s side by side need "additional cooling" ([MikroTik's guidance](https://help.mikrotik.com/docs/spaces/ROS/pages/240156916/S+RJ10+general+guidance)). `SwitchSfpModuleHot` alerts at 80 °C on either module |
| U21 | MikroTik CRS326-24G-2S+RM[^CRS326] (`neo`) | PDU outlet 4 | Core switching. SFP+ 1–2 hold two MikroTik S+RJ10s: `sfp-sfpplus1` is the 2.5G trunk to `morpheus`'s `igc0`, `sfp-sfpplus2` the modem ([ADR-0131](adr/0131-carry-the-wan-through-neos-sfp-cages-at-2-5g.md), [`network.md`](network.md#wan)) |
| U20 | 1U horizontal cable manager | — | Strain relief between switch and panel. A tugged hand-crimped WAN plug was the slow internet #914 traced (#923) |
| U19 | Jadol 24-port patch panel[^Panel] | — | Next to the switch, so its patch cords stay short. The house's in-wall runs reach it |
| U18 | Lenovo ThinkCentre M80q on a 1U Tiny mount[^Tinymount] (`gandalf`) | PDU outlet 8, by its brick | The offensive range (ADR-0007, ADR-0017), beside the other two 1-litre boxes. Proxmox VE 9 since 2026-11-07, on `neo`'s `ether20`. Always on (ADR-0125), and so is its attack VM (ADR-0209). Front-mounted, 6.6" deep, on support rails under its rear |
| U17 | *gap* | — | Keeps the range off the sensitive tier's box |
| U16 | HP ProDesk 600 G4 DM on a 1U tray[^ProDeskRackmount] (`trinity`) | PDU outlet 7, by its brick | The sensitive tier. Its 2 TB USB photo disk is strapped to the same tray |
| U15 | HP ProDesk 600 G4 Mini[^ProDesk] on a 1U tray (`morpheus`) | PDU outlet 6, by its brick | pfSense firewall |
| U14 | MokerLink 26-port managed switch[^MokerLink], used as a plain switch | UPS outlet group 3 | Feeds the two laptops below it from `neo`'s `ether2`. It was the main switch until 2026-11-05 and replaced the 5-port TP-Link TL-SG605 that sat here |
| U13 | *gap* | — | Air over `oracle` |
| U12 | 1U vented shelf: `oracle`, flat, lid closed | Its own cell; its charger on UPS outlet group 2 | One laptop per shelf. They do not fit side by side in 19" |
| U11 | *gap* | — | Air over `prometheus` |
| U10 | 1U vented shelf: `prometheus`, flat, lid closed | Its own cell; its charger on UPS outlet group 2 | |
| U5–U9 | Lenovo ThinkServer TS150 (`smaug`), on its side on a four-post shelf | PDU outlet 3 | Heavy, so low. 7" tall on its side, so 5U with its shelf, about 1.5" clear above |
| U4 | 10-outlet PDU[^PDU] | UPS outlet group 1 | Close to the UPS, so the cords are short |
| U3 | HPE ProLiant DL360 Gen9[^Shiva] (`Saruman`, BMC `shiva`) | PDU outlets 1–2 | Proxmox hypervisor. Heavy and deep (about 70 cm), so low, on its rails across all four posts |
| U1–U2 | APC Smart-UPS X 1500[^UPS] (`mjolnir`) | The wall | Heaviest, at the bottom, on 2U four-post rails: the ones it sat on in the 9U frame sagged |

Twenty-nine units are used and three are left as gaps (U11, U13, U17), so
there is no headroom for another server. If the rack runs out, a 1U LCD
console drawer in place of the screen, drawer and KVM gives back eight
units, or nine with a model that replaces the KVM too.

Everything on the PDU is on the UPS, so a mains cut longer than the pack stops
all of it at once. Who acts on the pack running out is
[ADR-0049](adr/0049-shut-down-on-the-ups-from-a-nut-server-on-the-firewall.md)
and [ADR-0107](adr/0107-subscribe-trinity-to-the-ups-and-bound-saruman-s-guest-stop.md):
`Saruman`, `smaug` and `trinity` halt on the signal, and `gandalf`, the console
and the KVM are left to the pack by decision. The card's low-battery duration
is 16 minutes, to cover `Saruman`'s bounded guest stop. The runtime at this load
is **not measured**: the card estimated 47 minutes at 21 % load, and the
sequence is accepted as configured, without a live test
([ADR-0121](adr/0121-accept-the-ups-shutdown-without-a-live-test.md)).

Off-rack: the eero Pro 6E units, distributed through the house, the cable
modem ([WAN](#wan)), and the office's wall display with `heimdall`
([Wall display](#wall-display)).
Both laptops ride a mains cut out on their own cells, so each cell is a
dependency of the mains-cut path and is watched as one: Alloy's node collector
exports `node_power_supply_*` from both, and `host.rules.yaml` alerts when the
shelf is off mains, when a cell falls below 80 % of its design capacity, when a
laptop reports no cell at all
([#454](https://github.com/Gerrrt/HomeLab/issues/454)), when a cell reads above
45 °C, and when a host on its cell has under thirty minutes left
([#532](https://github.com/Gerrrt/HomeLab/issues/532)). Each cell's runtime was
measured once, at one load: `prometheus` draws 2.72 Ah/h, about 2.5 hours from
a full pack; `oracle` 0.54 Ah/h, about 5.2 hours. Neither pack reports a moving
cell temperature: the Dell exports none, and the A1437 in `prometheus` returns
a constant. So the temperature alert is blind until a pack that measures is
fitted, and `HostBatteryTempNotMeasured` says so.

### The frame and the console

**The frame:** four-post, open, with adjustable depth reaching at least 30",
**set to 29" post to post**, the old 9U frame's depth, measured 2026-10-12.
The DL360's rails and the TP-Link's shelf already fitted that spacing. The
DL360 Gen9 is about 70 cm (27.5") deep, the deepest thing here, and its rails
need four posts. Open frame suits a fanless switch. Any four-post shelf bought
for it must fit a 29"-deep rack, which its listing states, and bolt to both
posts without forcing.

**Why not 18U:** the existing ViewSonic N1700W went into the rack rather
than a 1U LCD console drawer, chosen 2026-10-06. A VESA rack mount for a 17"
screen is 8U, and its keyboard and mouse need a 1U sliding shelf.

**The N1700W** is 431 × 414 × 172 mm (W × H × D) with its stand and 5.6 kg.
It takes VGA and DVI inputs, so it connects to the VGA KVM directly, and it
runs from an external 12 V brick on the PDU. 431 mm is inside a 19" rack's
opening, about 450 mm between the rails. It is VESA 100 × 100 mm, from its
manual's wall-mount section: the four holes sit under rubber plugs once the
stand's four screws are out. **The bare panel is 13" (about 330 mm) tall,
measured 2026-10-12**, so it fits the 8U (355.6 mm) mount with about an inch
to spare.

### Console and power maps

The KVM map is as built. Both maps are useful only to someone already standing
at the rack, the same reach as the cable colours [`security.md`](security.md)
publishes.

**The KVM counts in the power-up order** of
[`move-into-the-32u-rack.md`](runbooks/records/move-into-the-32u-rack.md) §7. The
hosts went in from the top port down in that order, so `morpheus`, the first
host brought up from the console, is on port 8. The switch selects port 1 at
power-on, which is empty: select 8 first.

| KVM port | Host | Why |
| --- | --- | --- |
| 8 | `morpheus`, U15 | First up; the console the house's DHCP depends on |
| 7 | `trinity`, U16 | Second up; where the passphrase prompt appears if the TPM does not unseal |
| 6 | `Saruman`, U3 | Third up; the iLO is the usual path and the KVM the fallback |
| 5 | `smaug`, U5–U9 | Racked, it lost the monitor it had in the media room; cabled from the TS150's rear VGA |
| 4 | `gandalf`, U18 | The range host; always on, attack VM included (ADR-0125, ADR-0209) |
| 1–3 | spare | |

**The PDU follows the rack from the bottom up, bricks at the far end.** It
is an unswitched strip, so the number is only a label, and the rule is that
a cord's outlet tells you its device. External bricks block their
neighbours, so they sit together at the high-numbered end.

| Outlet | Device |
| --- | --- |
| 1 | DL360, supply 1 |
| 2 | DL360, supply 2 |
| 3 | `smaug` |
| 4 | CRS326 |
| 5 | The CODA56's 12 V brick (the modem, outside the rack; [WAN](#wan)) |
| 6 | `morpheus`'s brick |
| 7 | `trinity`'s brick |
| 8 | `gandalf`'s brick |
| 9 | The N1700W's 12 V brick |
| 10 | KVM |

**Both laptops' chargers are on the UPS's own outlets, beside the MokerLink
that feeds them**, not on the PDU. The runbook's §1.7 counts them as 0 on
the PDU for the same reason: with both DL360 supplies on it the PDU is full,
and the laptops carry their own cells, so they need its outlets least. **The
DL360 has two supplies** (read 2026-12-22, `shiva`'s iLO over SNMP,
`cpqHeFltTolPowerSupply*`): bays 1 and 2, both HPE `720478-B21` 500 W,
condition OK, redundant. Outlet 5, the spare that
left, went to the cable modem on 2026-11-22.

**The UPS's outlet groups:** the PDU is on group 1, both laptops' chargers on
group 2, and the MokerLink on group 3. The card can switch and sequence each
group separately, so the PDU, and with it every host but the laptops, is one
group. All three groups are set alike:

- **No load shedding**, on time on battery, runtime remaining or overload.
- **A 90-second turn-off delay and a 0-second turn-on delay.** Nothing in the
  estate sends a turn-off: `morpheus`'s NUT only reads the card, and no write
  credential on it exists
  ([`shut-down-on-the-ups.md`](runbooks/shut-down-on-the-ups.md)).

Prometheus reads both tables from the card. `UpsOutletGroupLoadShedEnabled`
and `UpsOutletGroupDelayChanged` warn if a setting moves from the values
above. `UpsOutletGroupsUnread` warns if any of the three groups, or any column
those rules read, stops arriving. `UpsOutletGroupOff` pages if a group goes
off, **but in practice only for group 2.** Group 1 carries the firewall and
the core switch, and group 3 the MokerLink that is `prometheus`'s and
`oracle`'s only network. Either one off cuts the scrape or the way out before
the page can leave. For those two the warning is the external heartbeat going
quiet: `Watchdog`'s pings stop, and the cron-monitor alerts from outside
([`observability.md`](observability.md)).
[`shut-down-on-the-ups.md`](runbooks/shut-down-on-the-ups.md) still reads
them under *Before you start*, because shedding on group 1 would cut the PDU
before any host is told to halt.

**Rack ambient** is read by an APC AP9335T probe on the UPS card's universal
I/O port, at the bottom where the DL360 and the UPS sit, through the `apc_ups`
module. `ups.rules.yaml` alerts if the reading stops arriving, warns over 30 °C
and pages over 35 °C.

**The strip gives way to a switched, SNMP-managed PDU**, still on the purchase
table, so the four hosts without a BMC (`morpheus`, `trinity`, `gandalf`,
`smaug`) can be power-cycled without a walk to the rack. The outlet map above
is redrawn when it is placed. It is a management-plane device, so its segment
and hardening are an ADR before it is cabled.

**`smaug` lies on its side.** Upright, the TS150 is 15" tall, 7" wide and 17"
deep, and weighs about 20 lb with its drives. On its side it needs 5U with a
shelf under it. Its shelf is four-post, adjustable to 29", at least 17" deep
and rated for 50 lb or more; the light 1U vented shelves the laptops use are
not enough. It lies on a side with no vents.

**`trinity`'s USB photo disk** (the 2 TB drive below, which holds Immich's
originals) is strapped to `trinity`'s tray, so it cannot slide off or hang by
its cable.

**`gandalf`** is a refurbished Lenovo ThinkCentre M80q (machine type 11DN), a
1-litre Tiny chassis. Its Intel AMT, the name `ifrit`, is unconfigured and
disabled
([ADR-0106](adr/0106-name-the-range-host-gandalf-and-leave-ifrit-to-its-disabled-amt.md)),
and nothing answers on AMT's TCP ports
([`build-the-playground.md`](runbooks/build-the-playground.md) §1). Its fitted
parts, read from the running host:

- **Memory:** 64 GB, a matched 2 × 32 GB DDR4 kit running at 2933.
- **Range disk:** an Intel SSD DC S3520 960 GB (`SSDSC2BB960G7`) in the 2.5"
  bay, per
  [ADR-0096](adr/0096-fit-ifrits-range-disk-as-a-sata-ssd-in-the-tinys-bay.md).
  It is the single-disk ZFS pool `range`. It is a used datacenter drive.
  SMART on 2026-11-07 read wear 090 (10 % of its rated endurance used),
  about 254 TiB written, 49,071 power-on hours and 8 reallocated sectors,
  none pending. A rising reallocated count is the thing to watch.
- **Boot disk:** the 256 GB SK hynix NVMe it shipped with, ext4.
- **Network:** the one Intel I219-LM (`nic0`). The Wi-Fi card is disabled
  in firmware and does not enumerate. The I219's TSO and GSO are off, the
  usual workaround for its transmit hang
  ([`build-the-playground.md`](runbooks/build-the-playground.md) §2).

**A VGA card is in optional port 1**: Lenovo FRU `01AJ935` (also sold as
`5C50W00901`), ordered on 2026-10-14 from Amazon. It replaced the
DisplayPort card that `gandalf` shipped with in that slot, so `gandalf` plugs
straight into the VGA KVM: KVM port 4 shows `gandalf`'s console (read at the
rack 2026-12-22). The date it was fitted was not recorded. Lenovo's M80q
PSREF shows this slot with a VGA card fitted.

It runs from an external power brick, like the ProDesks, on PDU outlet 8.
Its port goes to the switch on ImaginationLAN (ADR-0014). The build is #421.

The rejected alternative to the screen, drawer and KVM was a 1U LCD console
drawer: a built-in screen, keyboard and touchpad, about $300–500. It would
have kept the rack at 18U, and some models replace the KVM too. It is the
move to make if the rack ever runs out of units.

**Both laptops lie in the rack with their lids closed**, which is safe only
because logind is told to ignore the lid. Its default *suspends* on lid
close, and that was the setting on both on 2026-10-06, with no
`HandleLidSwitch` set on `prometheus` or `oracle`: a closed lid would have
suspended the whole observability stack.
[`move-into-the-32u-rack.md`](runbooks/records/move-into-the-32u-rack.md) §1.4 sets
`HandleLidSwitch=ignore`, `HandleLidSwitchExternalPower=ignore` and
`HandleLidSwitchDocked=ignore` on both, proven with a closed lid before
either went onto its shelf. Nothing in this repository manages the setting,
so a rebuilt laptop needs it again.

## Compute

| Host | Hardware | CPU | RAM | Storage | OS |
| --- | --- | --- | --- | --- | --- |
| `morpheus` | HP ProDesk 600 G4 Mini | i5-8500T | 32 GB | 1 TB NVMe SSD | FreeBSD 16.0 (pfSense) |
| `Saruman` | HPE ProLiant DL360 Gen9 | 2× Xeon E5-2680 v3 (48 threads) | 256 GB | 2× 1 TB SATA HDD, RAID 1 (`pve`); 2× 960 GB SATA SSD, RAID 1, LVM-thin `large_data` | Proxmox VE 9 |
| `prometheus` | Apple MacBook Pro (2012, Retina 13") | Intel Core i5-3210M, 2.50 GHz | 8 GB | 256 GB SSD | Ubuntu Server 26.04 LTS |
| `oracle` | Dell Inspiron 15-3565 | AMD A6-9200 (2 cores) | 4 GB | 500 GB HDD | Ubuntu Server 26.04 LTS |
| `trinity` | HP ProDesk 600 G4 DM | i5-8500T | 32 GB | 512 GB NVMe SSD (LUKS2, TPM unlock) + 2 TB USB HDD (LUKS2, photos) | Ubuntu Server 26.04 LTS |
| `gandalf` | Lenovo ThinkCentre M80q (Tiny) | i7-10700T (8 cores) | 64 GB (2 × 32 GB DDR4 SO-DIMM, at 2933) | 256 GB NVMe SSD (boot) + 960 GB SATA SSD, ZFS `range` | Proxmox VE 9 |
| `smaug` | Lenovo ThinkServer TS150 | Xeon E3-1225 v6 (4 cores) | 32 GB ECC | 240 GB SATA SSD (boot) + 2× 18 TB ZFS mirror `erebor` | TrueNAS 25.10 |

The observability stack runs on a thirteen-year-old MacBook. It handles four
SNMP devices at a 60-second interval, eleven Alloy agents, and 30 days of metric
retention without complaint — which is a useful thing to know before spending
money on a monitoring host. Its RAM is soldered at 8 GB and it has no built-in
Ethernet, so it reaches the network over a USB NIC.

**`Saruman`'s 256 GB:** sixteen 16 GB dual-rank DDR4 RDIMMs, third-party, SK
hynix `HMA82GR7AFR8N-UH` (2Rx8 PC4-2400T-R) by a fitted stick's label on the
first eight and by the order on the second eight, fitted 2026-12-24. Each CPU
has slots 1, 2, 4, 5, 8, 9, 11 and 12 filled, two per memory channel, so 8 of
24 slots are empty. All sixteen run at 1866 MT/s, by `dmidecode` on 2026-12-24;
the first eight alone ran at 2133, the E5-2680 v3's limit. HPE's QuickSpecs
keep 2133 at two RDIMMs per channel only for HPE's own SmartMemory, which
these are not. A third per channel drops to 1600 even with SmartMemory, so
slots 3, 6, 7 and 10 stay empty.

`morpheus` has two wired interfaces: the onboard Intel I219-LM (`em0`, kept
unassigned and cable-free as the WAN's rollback) and an Intel I226-V 2.5 GbE
card on an M.2 B+M-key adapter[^I226] in the second M.2 slot (`igc0`: the
switch-management LAN, every VLAN and, as `igc0.2`, the WAN). The card is what
a restore onto other hardware depends on
([`restore-the-firewall.md`](runbooks/restore-the-firewall.md) §3).
[`check_versions.py`](../scripts/check_versions.py) compares the running pfSense
release every Wednesday with the claim in
[`enable-suricata.md`](runbooks/enable-suricata.md). The build is not
collected, so it is written here with its date: **pfSense CE 2.9.0-RELEASE**,
build `20260817-1836`, read 2026-11-23. Restoring the config needs a release at
least that new.

`oracle`'s disk is a 5400 rpm one, a single LVM volume group on a 462.7 GB
partition. The root volume is 250 GB and the rest is unallocated, kept for when
the off-host copies grow.

The OS column names the release line and not the point release, which changes
without an edit to this repository; `check_docs.py` rejects a third version
component. Each Linux host's running version is `node_os_info`'s `pretty_name`
label.

## Management

| Host | BMC | Address | Notes |
| --- | --- | --- | --- |
| `Saruman` | `shiva` — HPE iLO 4, firmware 2.82 | `10.0.30.10` | iLO Advanced licensed, on its dedicated port. Hardened per [ADR-0033](adr/0033-keep-the-ilo-on-the-lab-segment.md), polled over SNMPv3 authPriv per [ADR-0036](adr/0036-poll-the-ilo-and-the-ups-card-over-snmpv3-and-keep-the-firewall-on-bsnmpd.md). Settings below |

**`shiva`'s settings:**

- **Off:** IPMI-over-LAN, SSH, iLO Federation and its multicast discovery,
  SSDP, the unauthenticated XML reply (`/xmldata`) and SNMPv1.
- **On:** HTTPS, HTTP on `80`, the remote console, virtual media on `17988`,
  the serial CLI behind a login, and SNMPv3 (SHA, AES, user `prometheus`).
- `Administrator` is the only account, its credential is shared with nothing
  else, and every failed login is logged.
- Address, gateway and DNS come by DHCP, from a reservation; the clock from
  SNTP at `10.0.30.1`. `morpheus` blocks it from anything off the segment
  ([`network.md`](network.md#imaginationlan--vlan-30--lab)).
- The certificate is HPE's factory self-signed one, valid to 2031-01-13.

The BMC and the host it manages carry different names and different addresses:
`shiva` is the iLO, `Saruman` is the hypervisor at `10.0.30.20`. Earlier
revisions of this repository treated `shiva` as the hypervisor itself.

**`mjolnir`'s card is an AP9641 at `10.0.99.10`, on current firmware; the UPS's
own firmware is well behind APC's.** The card runs AOS 3.6.1.2 with the
Smart-UPS application 3.6.1.2 and boot monitor 2.1.0.3. The UPS runs
`UPS 09.8 (ID20)`, against 15.0 for that ID, and can't be updated with its
output on ([#1731](https://github.com/Gerrrt/HomeLab/issues/1731)).
[`update-the-ups-firmware.md`](runbooks/update-the-ups-firmware.md) is the
procedure for both.

- **Access:** HTTPS and SSH answer, HTTP is closed. From Hicks the firewall
  passes `desktop-02` alone to both
  ([`network.md`](network.md#hicks--vlan-50--trusted)). SSH stays on by the
  owner's decision. It offers only `ecdh-sha2-nistp256` and the finite-field
  group exchanges, with an `ecdsa-sha2-nistp256` host key, so a client
  restricted to curve25519 needs those named for the one command.
- **Certificate:** a leaf from the estate CA, for an RSA key made on the card.
  The `ups-ui` probe verifies it
  ([`generate-certificates.md`](runbooks/generate-certificates.md), *The APC card's leaf*).
- **Users:** `apc`, the administrator; `prometheus`, read-only; and the factory
  `device` and `readonly` accounts, both disabled. The `prometheus` SNMPv3 user
  is allowed from `10.0.99.20` (`prometheus`) and `10.0.99.1` (NUT on
  `morpheus`) only.
- **Input sensitivity is medium**, because distorted input was sending the UPS
  to battery. `UpsInputSensitivityChanged` warns if it moves.

## WAN

The link to the internet, outside the rack.

| Part | What | Notes |
| --- | --- | --- |
| Modem | Hitron CODA56, DOCSIS 3.1, owned[^modem] | A modem only: no router, no Wi-Fi. Its one 2.5G Ethernet port goes to an S+RJ10 in `neo`'s `sfp-sfpplus2` at 2.5GBASE-T, and from there to `morpheus` as VLAN 2 ([`network.md`](network.md#wan)) |
| Power | The CODA56's 12 V brick | PDU outlet 5, so on the UPS's group 1 with every host but the laptops ([the power map](#console-and-power-maps)) |

## Wall display

The wall dashboard, in the office, in the basement, outside the rack
([ADR-0119](adr/0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md),
[`build-heimdall.md`](runbooks/build-heimdall.md)).

| Part | What | Notes |
| --- | --- | --- |
| Screen | Changhong 40" 1080p LED television (2014) | On a SANUS single-stud tilt mount above the desk's monitors, about seven feet from the chair. A `kanshi` profile drives it at 1920 × 1080. **No HDMI-CEC**, so it stays on, and its Auto Sleep and Sleep timers must be Off (`build-heimdall.md` §5, §8) |
| `heimdall` | Raspberry Pi 5, 2 GB, 64 GB microSD | Behind the screen, on Hicks over Wi-Fi. Raspberry Pi OS 13 with its own desktop, Chromium in kiosk mode. Arrived 2026-11-16 |
| Power | Official 27 W USB-C supply for the Pi; the screen's own cord | Neither is on the UPS. Which outlet they reach is not yet settled: the office's right wall and alcove have none |

The Pi is driven from its HDMI port nearest the USB-C power port and forced to
1080p at boot (`build-heimdall.md` §5). It keeps no state and is rebuilt from
the runbook rather than backed up.

## Accessories

What each part is, its serial, where it is fitted, its warranty and any rule
still in force. How each was bought, tested and fitted is in
[`changelog.md`](changelog.md).

- 1U rackmount tray for the ProDesk Mini[^ProDeskRackmount]
- Sliding rails for the ProLiant[^Sliderail]
- 1U universal rack mount for the APC[^Rail], retired with the 9U frame: it
  sagged
- APCRBC115 replacement battery cartridge for the APC, fitted August 2026 and
  self-tested biweekly. APC rates it at three to five years, and
  `UpsBatteryPackAging` warns at three, in August 2029, from the card's *Last
  Battery Replacement*, the only record of the pack's age
- Two MikroTik S+RJ10 copper SFP+ modules, genuine (revision 3.17), in `neo`'s
  `sfp-sfpplus1` and `sfp-sfpplus2`, carrying the trunk to `morpheus` and the
  modem's link at 2.5GBASE-T
  ([ADR-0131](adr/0131-carry-the-wan-through-neos-sfp-cages-at-2-5g.md))
- USB-to-RJ45 serial console cable for the CRS326's console port: the way into
  `neo` when its UI and SSH are unreachable, which is the rollback case in
  [`swap-the-switch.md`](runbooks/records/swap-the-switch.md)
- APC AP9335T temperature probe, on the UPS card's universal I/O port
- 1U vented rack shelf, 4-post with square-hole mounting, last recorded in U14.
  Whether it stayed under the MokerLink there is not recorded
- **HP ProDesk 600 G4 DM**[^Trinity], `trinity` — i5-8500T, 32 GB, 512 GB SSD,
  the same model as `morpheus`. Serial **`MXL9243TVV`**, SKU
  **`4FZ41UT#ABA`**.
  - **One box with two jobs, not two boxes:** the sensitive tier's host, and
    the firewall's spare hardware in a disaster
    ([ADR-0034](adr/0034-run-the-sensitive-tier-on-the-prodesk-and-make-it-the-spare-hardware.md),
    [ADR-0038](adr/0038-name-the-nas-smaug-and-reserve-zion-for-the-box-that-does-not-exist.md)).
    The restore was rehearsed on it
    ([`restore-the-firewall.md`](runbooks/restore-the-firewall.md#rehearse-the-restore-on-the-spare)).
  - **Warranty to 2027-09-08**, through SquareTrade, as eBay Refurbished.
    Inside it a dead `trinity` has a claim behind it.
  - **The SSD is not HP's original:** a Timetec `35TT2280GEN3-512GB`, M.2.
  - **pfSense on this box needs `hint.iwm.0.disabled="1"`** in
    `/boot/loader.conf.local`. Its Intel Wireless-AC 9560 is CNVi, so the
    BIOS switch does not hide it, and FreeBSD's `iwm` panics the kernel.
  - Secure Boot and legacy boot are both off.
- Intel I226-V 2.5 GbE card on an M.2 B+M-key adapter (`8086:125c` rev 04,
  driver `igc`, MAC `02:26:26:xx:xx:xx`), bought for `trinity`'s second M.2
  slot to match the card in `morpheus`. **`trinity` has not seen it since
  2026-11-06**: it was on the bus until the power-off on 2026-11-03. A restore
  onto `trinity` needs it back, so that the LAN comes up as `igc0`. Its part
  number is unread. Not a USB NIC on purpose: that comes up as `ure0`.
- 2 TB USB portable hard drive, `trinity`'s photo disk: Immich's originals,
  LUKS2 with `ext4` inside
  ([ADR-0054](adr/0054-encrypt-trinitys-disks-and-seal-the-root-key-to-the-tpm.md)).
  Its enclosure (Seagate `0bc2:ab18`, *PS4 Game Drive*) passes no SMART
  through, so no rule can warn of its failure: a dying disk shows first as I/O
  errors and failed backup jobs. It has no mirror. The nightly encrypted copy
  on `oracle` protects it
  ([ADR-0064](adr/0064-copy-immichs-library-to-oracle-until-the-off-estate-copy-exists.md)),
  and there is no copy outside the house
  ([ADR-0122](adr/0122-drop-the-household-copy.md))
- **Lenovo ThinkServer TS150**, the NAS `smaug` — machine type-model
  `70UB000AUX`, serial `MJ05N4NK`, Xeon E3-1225 v6 (Intel HD P630, Quick Sync
  proven inside the Jellyfin container), four 3.5" bays.
  - **BIOS `S06KT81L`**, 2024-02-05, boot block `1.81`; embedded controller
    `S06CT01A`. `Configure SATA as [AHCI]` and `CSM [Disabled]` are what ZFS
    and TrueNAS want; check both after a flash.
  - **Memory must be DDR4 ECC unbuffered.** Read the two letters after the
    speed grade on the label: `EE` is right. `RA` or `RB` (registered) and `LD`
    (load-reduced) will not POST. `UA` or `UB` has no ECC, which
    [ADR-0040](adr/0040-run-truenas-on-smaug-and-keep-the-media-stack-in-this-repository.md)
    rules out. All four slots are filled at 32 GB. The ceiling is 64 GB, and
    reaching it means replacing all four modules.
  - **Intel AMT is off**: unprovisioned and disabled, where `shiva` is kept and
    hardened, because this box has the rack's KVM and no need of an
    out-of-band plane.
  - **Disks:** six chipset SATA ports (`00:17.0`). The Exos pair is on `ata1`
    and `ata2`, the optical drive on `ata5`, the boot SSD on `ata6`. The AVAGO
    MegaRAID SAS 9340-8i (`1000:005f`) the bays were first cabled to is out,
    and on the shelf with its breakout
    ([ADR-0052](adr/0052-cable-smaugs-pool-to-the-chipset-and-take-the-megaraid-out.md)).
  - **Optical drive:** a PLDS `DVD-RW DU8AESH`, `sr0`, read offset +6. It reads
    DVDs and CDs, not Blu-ray. MakeMKV and `cdrip` use it
    ([ADR-0114](adr/0114-rip-discs-on-smaug-with-makemkv-started-only-to-rip.md),
    [ADR-0147](adr/0147-build-the-cd-ripper-on-smaug-from-debians-whipper.md)).
  - **The fan on `AUX1_FAN`, in the 5.25" cage, is not optional**: it is the
    airflow over the drive bays.
  - Its power supply puts nothing on SATA pin 3, so the Power Disable trap in
    [`build-the-nas.md`](runbooks/build-the-nas.md) §1 does not apply.
- 2× Seagate Exos X20 18 TB (`ST18000NM003D`, firmware `SN03`), 3.5"
  SATA[^Exos], sold as new, delivered 2026-09-18.
  - **`ZVTBS4NL`** is in `smaug`'s mirror `erebor`. Assume no Seagate warranty:
    it was not looked up, and its pair had none.
  - **`ZVTBSDL3`** failed on 2026-09-19, about 27 hours into its life, with 850
    pending sectors on one head. It was wiped in part, returned and refunded.
    [`replace-the-nas-disk.md`](runbooks/replace-the-nas-disk.md) has the
    diagnosis.
- Seagate Exos X20 18 TB, `ST18000NM003D`[^Exos2], serial **`ZVTLQEZ7`**,
  firmware `SN06`, in `erebor` beside `ZVTBS4NL` since 2026-09-29. eBay
  Refurbished, with 0 hours on both SMART's and FARM's counters when it
  arrived. Seagate's lookup says to contact the place of purchase, so **the
  warranty is eBay's, serviced by Allstate**.
  - **Its extended self-test completed without error** at 28 power-on hours
    (`smartctl -l selftest`, read 2026-12-29), the only test in its log.
- **Intel DC S3520 240 GB**, 2.5" SATA SSD with power-loss protection, `smaug`'s
  boot disk — serial `PHDV706401TM240AGN`, firmware `N2010101`, on a
  5.25"-to-2.5" bracket in the optical bay.
  - **Used, with a history:** wearout 088, about 72 TiB written, and 509 unsafe
    shutdowns in 538 power cycles when it arrived.
  - **Four reallocated sectors**, recorded as its baseline in
    `scripts/render-smart-baselines.sh`. `SmartDriveBadSectors` fires on a
    fifth.
  - **Removing the mains counts as an unsafe shutdown; a clean shutdown left
    plugged in does not.** `SmartDriveUnsafeShutdownsGrowing` pages on any tick.
  - Its `/dev/sdX` letter moves between boots, so its series are keyed on the
    port, `pci-0000:00:17.0-ata-6`
    ([ADR-0066](adr/0066-key-smart-series-on-the-port-not-the-letter.md)).
- **2× Samsung SM863a 960 GB** (`MZ-7KM960N`), 2.5" SATA SSDs with power-loss
  protection[^SM863a] — `S3F3NX0K601487` in Bay 3 and `S3F3NX0K806107` in Bay 4
  of `Saruman`, firmware `GXM5304Q`. The serials are the iLO's reading, not the
  labels'.
  - They are the P440ar's logical drive 2, RAID 1, carrying the LVM-thin pool
    `large_data`.
  - **Measured at 4 KiB random write, queue depth 1:** 7,952 IOPS, against 741
    on the HDD mirror, which the controller's write cache is helping.
  - The iLO reports no wear for them. `collect-smart-state.sh` reads it through
    the controller, and `SmartDriveWearHigh` covers both.
- 2× HP 2.5" SFF drive tray, `651687-001`[^Caddy], one under each SM863a. A Gen9
  bay holds a drive only in a tray: the Gen8/Gen9 SmartDrive carrier, not the
  Gen10 or the 3.5" one. The part number is the listing's
- **MikroTik CRS326-24G-2S+RM**[^CRS326], `neo` — revision r2, serial
  `CD010CC8FC1F`, management MAC `48:8f:5a:xx:xx:xx`, 24 × 1 GbE and 2 × SFP+,
  bought used.
  - **Power:** a barrel jack marked `DC 10–28V`, fed by a MikroTik
    24HPOW[^24HPOW] (24 V, 2.5 A). **Not 48POW:** it has the same plug and puts
    48 V into that jack.
  - It runs RouterOS long-term, with TLS management and an SNMPv3 user
    ([ADR-0041](adr/0041-run-the-crs326-on-routeros-and-keep-neo-and-its-switch-lan.md));
    [`swap-the-switch.md`](runbooks/records/swap-the-switch.md) is the procedure.
- USB stick holding the pfSense installer, kept in the rack beside the KVM. It
  is the **Netgate Installer**, which downloads the release during the install,
  so it is useless without internet on the box's onboard port
- HP Smart Storage Battery 96W (`727258-B21`, spare part `815983-001`) in the
  ProLiant, fitted 2026-09-02. The Smart Array's cache ratio is set to 10 % read,
  90 % write; the iLO reads it as `0`, which is the iLO's blind spot
- A1437 battery cell for `prometheus`[^A1437], the pack for an `A1425`, fitted
  2026-09-18. A compatible cell, not an Apple part: 6.8 Ah and 11.4 V by design,
  6.889 Ah at one cycle. It exports no serial, so a changed design figure is the
  only proof of a swap
  ([`replace-the-laptop-cell.md`](runbooks/records/replace-the-laptop-cell.md))
- Dell M5Y1K 4-cell pack for `oracle`[^M5Y1K], 14.8 V and 40 Wh, fitted
  2026-09-29. A genuine Dell pack: `serial_number` `88`, `model_name`
  `DELL 7PY0D`. Dell also numbers it `VN3N0`, `WKRJ2`, `HD4J0`, `991XP` and
  `GXVJ3`. It sits behind a slide latch, so a swap needs no tools. A changed
  serial proves one; `cyclecount` always reads `0`, and no temperature is
  exported
- Three Samsung `M391A1G43EB1-CPB`[^Smaugmem], 8 GB DDR4-2133 ECC UDIMMs, in
  `smaug` beside the one it came with, the same part. 32 GB in all four slots at
  2133 MT/s. Lifetime warranty from Memory.NET. No MemTest86 pass is recorded;
  ECC with EDAC watching is the running check
- WD Elements Portable 5 TB, `WDBU6Y0050BBK-WESN`[^Elements], bus-powered: the
  estate's offsite medium
  ([ADR-0132](adr/0132-carry-the-offsite-copy-on-the-spare-drive.md)). It holds
  the newest backup set of each kind and no key, and is kept outside the house
  between visits. Its USB 3.0 Micro-B cable stays with it
- ViewSonic N1700W LCD, used as a rack console via the KVM
- RJ45 Cat6 in-line couplers[^Couplers]
- Cat6 patch cables[^Patchcables]

[^UPS]: [APC Smart-UPS](https://www.apc.com/us/en/product-range/61913-smart-ups/)
[^Shiva]: [HPE ProLiant DL360 Gen9](https://buy.hpe.com/us/en/servers/rack-servers/proliant-dl300-servers/proliant-dl360-server/p/1010026922)
[^ProDesk]: [HP ProDesk 600 G4 Mini](https://www.microcenter.com/product/692358/)
[^modem]: [Hitron CODA56](https://us.hitrontech.com/products/consumers/coda56/)
[^Trinity]: [HP ProDesk 600 G4 DM (listed as Micro), the refurbished unit that is `trinity`](https://www.ebay.com/itm/237046034784)
[^Exos]: [Seagate Exos X20 18TB SATA 6Gb/s 7200RPM Enterprise HDD ST18000NM003D 0HR Drives](https://www.ebay.com/itm/237056026029)
[^Exos2]: [Seagate Exos X20 18TB 7200 SATA 6Gb/s 3.5" Enterprise Hard Drive - ST18000NM003D, eBay Refurbished](https://www.ebay.com/itm/155636746868)
[^SM863a]: [Samsung SM863a 960 GB, MZ-7KM960N](https://www.ebay.com/itm/800210578217)
[^Elements]: [WD 5TB Elements Portable External Hard Drive, WDBU6Y0050BBK-WESN](https://www.amazon.com/dp/B07X41PWTY)
[^Smaugmem]: [Samsung M391A1G43EB1-CPB, 8 GB DDR4-2133 ECC UDIMM PC4-17000P-E dual rank x8](https://memory.net/product/m391a1g43eb1-cpb-samsung-1x-8gb-ddr4-2133-udimm-pc4-17000p-e-dual-rank-x8-module/)
[^Caddy]: [HP 2.5" SFF drive tray, 651687-001, for DL360/DL380/ML350 Gen8 and Gen9](https://www.ebay.com/itm/126297185368)
[^KVM]: [MT-VIKI 8-port rackmount KVM](https://a.co/d/2yQl4KH)
[^Panel]: [Jadol 24-port patch panel](https://a.co/d/izggRoK)
[^PDU]: [10-outlet 1U PDU](https://a.co/d/ibEygxZ)
[^Drawer]: [Electriduct 1U sliding keyboard tray, 10.8" deep](https://www.amazon.com/dp/B07RCYP32J)
[^Tinymount]: [Freejia 1U hinged rack mount for a ThinkCentre Tiny](https://www.amazon.com/dp/B0G4CZGRT7)
[^MokerLink]: [MokerLink 26-port managed switch](https://a.co/d/gaJvCKV)
[^CRS326]: [MikroTik CRS326-24G-2S+RM](https://www.ebay.com/itm/257688846446)
[^24HPOW]: [MikroTik 24HPOW, 24 V 2.5 A](https://mikrotik.com/product/24HPOW)
[^A1437]: [A1437 battery for the MacBook Pro 13" A1425 Retina](https://www.ebay.com/itm/356174101017)
[^M5Y1K]: [Dell M5Y1K 40 Wh 4-cell battery for the Inspiron 15 3000 series](https://www.ebay.com/itm/357495025211)
[^ProDeskRackmount]: [1U rackmount for ProDesk Mini](https://a.co/d/4d7klOL)
[^I226]: [Intel I226 2.5 GbE card on an M.2 B+M-key adapter](https://a.co/d/dJ4BD2N)
[^Sliderail]: [Sliding rails for ProLiant](https://a.co/d/5d4A4FO)
[^Rail]: [1U universal rack mount](https://a.co/d/6R0vjHz)
[^Couplers]: [Cat6 in-line couplers](https://a.co/d/gP3b948)
[^Patchcables]: [Cat6 patch cables](https://vetco.net/collections/cables-cat6-patch-cables)
