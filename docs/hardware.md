# Hardware

A 32U open-frame rack, a firewall built from a refurbished mini PC, a
decommissioned enterprise server, and two laptops that were headed for a
landfill.

## Rack

**A four-post 32U open frame, set to 29" post to post**, moved into on
2026-11-06 ([#919](https://github.com/Gerrrt/HomeLab/issues/919)) by
[`move-into-the-32u-rack.md`](runbooks/move-into-the-32u-rack.md). Everything
the estate runs on is in it: the hosts that sat on a shelf beside the old 9U
frame (`trinity`, `prometheus`, `oracle`), the NAS `smaug` from the media room,
the console, and `gandalf`. It went in as planned, unit for unit, with two
changes read back on 2026-11-07: the MokerLink that the CRS326 replaced took
the TP-Link's place at U14, and the keyboard drawer has no support rails (the
U23 shelf, mounted upside down, holds its underside).
[`current/rack-32u.svg`](diagrams/current/rack-32u.svg) draws the table
below.

| U | Device | Powered by | Why here |
| --- | --- | --- | --- |
| U25–U32 | ViewSonic N1700W on an 8U VESA rack mount | PDU outlet 9, by its 12 V brick | The very top. The console's height frees the middle of the rack for air between machines. Light, so high is fine |
| U24 | 1U sliding keyboard and mouse shelf[^Drawer] | — | Directly under the screen, about 112 cm up. Front-mounted, 10.8" deep. It wobbles on its ear screws alone, so the KVM's shelf below it is mounted upside down with its flat top pressed against the drawer's underside, in place of the support rails the plan had |
| U23 | MT-VIKI 8-port KVM[^KVM], on a 1U vented shelf | PDU outlet 10 | Beside the console, so its console cables are short. Its lead sets reach the DL360 20 units down. The shelf is because the KVM is sold as a half-U device: its ears take two of a unit's three holes, unevenly spaced, so it sits off centre whichever pair is used. The shelf takes all three |
| U22 | Vented blank | — | Air over the CRS326. It is passive, and two S+RJ10s side by side need "additional cooling" ([MikroTik's guidance](https://help.mikrotik.com/docs/spaces/ROS/pages/240156916/S+RJ10+general+guidance)) on the 2.5G WAN ([ADR-0131](adr/0131-carry-the-wan-through-neos-sfp-cages-at-2-5g.md)). The two modules' temperatures are scraped and alerted on (`SwitchSfpModuleHot`, 80 °C). They read 60 °C and 63 °C carrying the WAN on 2026-12-18, no warmer than idle |
| U21 | MikroTik CRS326-24G-2S+RM[^CRS326] (`neo`) | PDU outlet 4 | Core switching, in place of the MokerLink[^MokerLink] that was at U9 of the 9U frame ([#444](https://github.com/Gerrrt/HomeLab/issues/444)). SFP+ 1–2 hold two MikroTik S+RJ10s and carry the 2.5G path decided by [ADR-0131](adr/0131-carry-the-wan-through-neos-sfp-cages-at-2-5g.md), since 2026-12-18 ([#1691](https://github.com/Gerrrt/HomeLab/issues/1691)): `sfp-sfpplus1` is the trunk to `morpheus`'s `igc0`, `sfp-sfpplus2` the modem ([`network.md`](network.md#wan)) |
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

The *Powered by* column was added on 2026-09-20 and read at the rack that day
([#574](https://github.com/Gerrrt/HomeLab/issues/574)): everything on the PDU
is on the UPS, so a mains cut longer than the pack stops all of it at once,
and until that day nothing in this repository said which hosts that was. The
UPS's model is read off the card as `upsIdentModel` and was in no document
before then either. Who acts on the pack running out — and who does not — is
[ADR-0049](adr/0049-shut-down-on-the-ups-from-a-nut-server-on-the-firewall.md),
and the runtime the pack actually gives at this load is **not measured**: the
card claimed 47 minutes at 21 % load on 2026-09-20, and that estimate stands
([ADR-0121](adr/0121-accept-the-ups-shutdown-without-a-live-test.md)). Since the
move, `trinity`, `gandalf` and the console are on the PDU too, and `smaug` is on
it directly rather than by the long cord to the media room it had until
2026-11-06.
[ADR-0107](adr/0107-subscribe-trinity-to-the-ups-and-bound-saruman-s-guest-stop.md)
makes `trinity` a third host that halts on the signal: the runbook's step
4b, applied on 2026-11-20. The card's low-battery duration was raised to 16
minutes the same day, to cover `Saruman`'s bounded guest stop. The sequence
is accepted as configured, without a live test
([ADR-0121](adr/0121-accept-the-ups-shutdown-without-a-live-test.md)). `gandalf`, the console and the KVM are left to
the pack by decision.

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
([#532](https://github.com/Gerrrt/HomeLab/issues/532)). `prometheus`'s cell was
replaced on 2026-09-18 and reads 101 % of its design capacity at one cycle;
`oracle`'s read 72 % and was replaced on 2026-09-29 by a Dell M5Y1K, which
reads 100 % — its design figure, not yet a learned one
([#531](https://github.com/Gerrrt/HomeLab/issues/531)). Each runtime was
measured once, on one day at one load: `prometheus` 2.72 Ah/h at the stack's
load, about 2.5 hours from a full pack (2026-09-19); `oracle` 0.54 Ah/h,
about 5.2 hours (2026-09-29). Neither pack reports a moving cell temperature — the Dell exports
none, and the A1437 fitted to `prometheus` returns a constant — so the
temperature alert is blind until a pack that measures is fitted, and
`HostBatteryTempNotMeasured` says so.

### The frame and the console

**How it came to be this rack.** The 9U frame had no free unit: `trinity` and
both laptops sat on a shelf beside it, the console's screen, keyboard and
mouse were loose, and there was no room for a cable manager or for an air gap
over the CRS326. The replacement was planned at 27U on 2026-10-06 (#918),
bought at 32U on 2026-10-09, built on 2026-10-11, and re-laid out on
2026-10-12: rather than leave the five extra units spare above the screen, the
console took the top of the rack, `smaug` came into it, and the spare units
went between machines as air. The CRS326 was racked at U21 on 2026-10-12, the
drawer and `gandalf`'s mount on 2026-10-15, and the rest went in on 2026-11-06.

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

Decided 2026-10-15. The PDU was cabled to match in the #919 move on
2026-11-06; the KVM was not, and its map below is as built, read back on
2026-11-07. Neither map existed before: the move runbook asked for the KVM's
to be written down at the rack. Both
are useful only to someone already standing at it, the same reach as the
cable colours [`security.md`](security.md) publishes.

**The KVM counts in the power-up order** of
[`move-into-the-32u-rack.md`](runbooks/move-into-the-32u-rack.md) §7. The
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

**The UPS's outlet groups, read at the rack on 2026-11-07:** the PDU is on
group 1, both laptops' chargers on group 2, and the MokerLink on group 3. The
Smart-UPS X's card can switch and sequence each group separately, so the PDU
— and with it every host but the laptops — is one group. **All three groups'
settings were read on 2026-11-24**, at the card and over SNMP:

- **No load shedding on any group.** Shedding on time on battery, on runtime
  remaining and on overload is disabled outright. The two thresholds sit at
  32767 seconds and 0 seconds, the far ends of their ranges.
- **A 90-second turn-off delay and a 0-second turn-on delay on each group.**
  The turn-off delay is how long the hosts would have after a turn-off
  command before their outlets go off. Nothing in the estate sends one:
  `morpheus`'s NUT only reads the card, and no write credential on it exists
  ([`shut-down-on-the-ups.md`](runbooks/shut-down-on-the-ups.md)). The
  switch-off on 2026-10-29 was given by hand at the UPS card, and the groups
  went off 90 seconds after it.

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

**Two more decisions of 2026-10-16.** The UPS's AP9641 card gets an APC
AP9335T temperature probe, for rack ambient at the bottom where the DL360 and
the UPS sit. **It is bought and plugged into the card's universal I/O port**,
recorded 2026-11-23, and the `apc_ups` module walks the card's
`uioSensorStatusTable` for it, so it is read on the SNMP job that already polls
the card; `ups.rules.yaml` raises an alert if that table comes back empty, warns over
30 °C and pages over 35 °C. It read 22 °C on its first scrape. The
second decision is still on the purchase table: the strip gives way to a
**switched, SNMP-managed PDU**, so the four hosts without a BMC (`morpheus`,
`trinity`, `gandalf`, `smaug`) can be power-cycled without a walk to the rack.
The outlet map above is the strip's and is redrawn when that PDU is placed;
a switched PDU is a management-plane device, and which segment it sits on
and how it is hardened is an ADR before it is cabled.

**`smaug` on its side, measured 2026-10-12.** Upright, the TS150 is 15"
tall, 7" wide and 17" deep, and weighs about 20 lb with its drives. On its
side the 7" becomes its height: 4U is exactly 7.00", so with a shelf tray
under it, it needs 5U, which leaves about 1.5" above it. The 15" goes across
the rack, inside the 450 mm opening. Its shelf is four-post, adjustable to
29", at least 17" deep, and rated for 50 lb or more; the light 1U vented
shelves the laptops use are not enough. It lies on a side with no vents.
Racking it on 2026-11-06 retired the long cord to the media room, and its
network lead now goes straight to the switch instead of over the house run
that carried it.

**`trinity`'s USB photo disk** (the 2 TB drive below, which holds Immich's
originals) sits on `trinity`'s tray beside it, decided 2026-10-12, strapped
down so it cannot slide off or hang by its cable.

**`gandalf` was bought on 2026-10-05:** eBay item 800466163205, "Lenovo
ThinkCentre M80q Micro i7-10700T 2GHz 8GB 256GB SSD", refurbished. It is a
1-litre Tiny chassis, so 1U, racked at U18 on 2026-11-06. Proxmox VE 9 was
installed on 2026-11-07 as the node `gandalf`. The box's Intel AMT, the name
`ifrit`, was unconfigured and left disabled at the same sitting
([ADR-0106](adr/0106-name-the-range-host-gandalf-and-leave-ifrit-to-its-disabled-amt.md)).
A reachability probe from `morpheus` on 2026-11-22 found nothing answering
on AMT's TCP ports at `10.0.30.30`
([`build-the-playground.md`](runbooks/build-the-playground.md) §1). That
backs up the firmware setting, which remains the evidence that AMT is
disabled.
The Windows it shipped with was never set up. Its fitted parts, read from the
running host on 2026-11-07 (machine type 11DN, BIOS `M2WKT5AA`):

- **Memory:** 64 GB since 2026-12-18, a matched 2 × 32 GB DDR4 kit bought on
  2026-12-14 for the offensive dev range, running at 2933 (the Compute table
  below). On 2026-11-07 it was 32 GB, the socketed total ADR-0017 asked for,
  as a mixed pair rather than one kit: one Samsung `M471A2K43CB1-CTD` and one
  Crucial `CT16G4SFD8266`, both 16 GB DDR4-2666, so both ran at 2666.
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
[`move-into-the-32u-rack.md`](runbooks/move-into-the-32u-rack.md) §1.4 sets
`HandleLidSwitch=ignore`, `HandleLidSwitchExternalPower=ignore` and
`HandleLidSwitchDocked=ignore` on both, proven with a closed lid before
either went onto its shelf. Nothing in this repository manages the setting,
so a rebuilt laptop needs it again.

## Compute

| Host | Hardware | CPU | RAM | Storage | OS |
| --- | --- | --- | --- | --- | --- |
| `morpheus` | HP ProDesk 600 G4 Mini | i5-8500T | 32 GB | 1 TB NVMe SSD | FreeBSD 16.0 (pfSense) |
| `Saruman` | HPE ProLiant DL360 Gen9 | 2× Xeon E5-2680 v3 (48 threads) | 128 GB | 2× 1 TB SATA HDD, RAID 1 (`pve`); 2× 960 GB SATA SSD, RAID 1, LVM-thin `large_data` | Proxmox VE 9 |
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

**`Saruman`'s 128 GB, as its iLO reports it (read 2026-10-13):** eight 16 GB
DDR4 RDIMMs, dual-rank, rated 2400. The maker reads *UNKNOWN* and HPE
SmartMemory is not set, so they are third-party. They sit in slots 1, 4, 9
and 12 of each CPU, one per memory channel, so 16 of 24 slots are empty.
**Eight more are bought and waiting to be fitted**
([ADR-0219](adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md)),
which takes it to 256 GB with every channel populated alike. That is
headroom, decided 2026-10-13. It does not contradict
[ADR-0007](adr/0007-defensive-estate-and-offensive-range.md)'s finding that
storage, not compute, is its constraint. Match a fitted stick's label, which
the iLO does not report. At two per channel, third-party RDIMMs can train a
step slower, so read the iLO's memory page after fitting. **Read again on
2026-11-07, after the move:** still eight modules, all healthy, 128 GB. The
eight more were deferred and not fitted in the move. **They run at
2133 MT/s, not 2400** (`dmidecode -t memory`, *Configured Memory Speed*,
2026-12-14): the E5-2680 v3 supports DDR4 to 2133, so 2400 is the sticks'
rating, which is what the iLO's page shows. Per HPE's QuickSpecs a v3 CPU keeps
2133 at two RDIMMs per channel and drops to 1600 at three, so the eight more
cost no speed and the third slot of each channel stays empty. `dmidecode`
reads *Part Number: NOT AVAILABLE*; a fitted stick's label, read the same day,
is SK hynix `HMA82GR7AFR8N-UH`, 16 GB 2Rx8 PC4-2400T-R (date code 1716).

`morpheus` has two wired interfaces, and the second is not part of the model:
the onboard Intel I219-LM (`em0`, the WAN until 2026-12-18, kept unassigned
and cable-free as the rollback) and an Intel I226-V 2.5 GbE card on
an M.2 B+M-key adapter[^I226] in the G4's second M.2 slot (`igc0`, the
switch-management LAN, every VLAN and, as `igc0.2`, the WAN). The card is what a restore onto other
hardware depends on —
[`restore-the-firewall.md`](runbooks/restore-the-firewall.md) §3 — and it was
recorded as a USB NIC in four documents until 2026-09-09, when the box was
read directly: `pciconf` shows it on a PCIe root port, and the only USB device
is the Wi-Fi module's Bluetooth half. The table records the release line
only, as [`check_docs.py`](../scripts/check_docs.py) requires. The running
release is collected, but not into this table: the SNMP scrape carries
pfSense's `sysDescr`, and [`check_versions.py`](../scripts/check_versions.py)
compares it every Wednesday with the one prose claim of it, in
[`enable-suricata.md`](runbooks/enable-suricata.md). The build is not
collected, so it is written here with its date: **pfSense CE 2.9.0-RELEASE**,
build `20260817-1836`, from `/etc/version` on 2026-09-09 and the same on
2026-11-23. Restoring the config
needs a release at least that new
([`restore-the-firewall.md`](runbooks/restore-the-firewall.md) §3).

`oracle` was previously recorded here as an i5-1235U with 32 GB and a 2 TB SSD.
It is not: it is a dual-core AMD A6-9200 with 4 GB and a 5400 rpm disk. The
older entry described a machine that does not exist, which is worth stating
plainly because it was load-bearing in planning.

Its disk is one LVM volume group on a 462.7 GB partition. The root volume was
grown from 100 GB to 250 GB on 2026-11-15, because the off-host copies had
left about ten weeks of space. The rest of the group is unallocated, kept for
the next time the copies grow.

The OS column names the release line and not the point release. Both laptops
were recorded here as 24.04.3 while both were running 24.04.4, and
`check_docs.py` could not see it — it compares this table against
[`network.md`](network.md), and the two copies were stale together. A point
release changes when a host takes an update, which is not an edit to this
repository, so it is the wrong kind of fact to write down at all: the running
version is already collected on every Linux host, as `node_os_info`'s
`pretty_name` label. The check now rejects a third
version component in either table.

## Management

| Host | BMC | Address | Notes |
| --- | --- | --- | --- |
| `Saruman` | `shiva` — HPE iLO 4, firmware 2.82 | `10.0.30.10` | iLO Advanced licensed. Dedicated network port. DHCP with a reservation. Hardened 2026-09-09 per [ADR-0033](adr/0033-keep-the-ilo-on-the-lab-segment.md): IPMI-over-LAN, SSH and iLO Federation off; HTTPS, the remote console and SNMP stay on; the account's credential is shared with nothing else; the security log was read for a baseline. **Read again and re-hardened 2026-11-13**: the 2026-09-09 settings had held, and the re-read found what they never covered. Since then, also off: the unauthenticated XML reply (`/xmldata`, which had served the serial number and every NIC's MAC to the segment), SSDP, and Federation's multicast discovery. A second local account with every privilege, older than the retained event log and recorded nowhere, was deleted, so `Administrator` is the only account. The clock comes from SNTP at `10.0.30.1` rather than DHCP, so it no longer restarts at 1970 after a power removal, and every failed login is logged. What stays on: HTTPS, HTTP on `80`, the remote console, virtual media on `17988`, the serial CLI behind a login, and SNMP. It takes its gateway and DNS by DHCP, and since 2026-11-29 `morpheus` blocks it from anything off the segment ([`network.md`](network.md#imaginationlan--vlan-30--lab)). The certificate is HPE's factory self-signed one, to 2031-01-13. Polled over SNMPv3 authPriv (SHA, AES, user `prometheus`) since 2026-09-20 per [ADR-0036](adr/0036-poll-the-ilo-and-the-ups-card-over-snmpv3-and-keep-the-firewall-on-bsnmpd.md), with *SNMPv1 Request* off — it answers no community at all |

The BMC and the host it manages carry different names and different addresses:
`shiva` is the iLO, `Saruman` is the hypervisor at `10.0.30.20`. Earlier
revisions of this repository treated `shiva` as the hypervisor itself.

**`mjolnir`'s card is an AP9641 at `10.0.99.10`, on current firmware; the
UPS's own firmware is well behind APC's.** The card runs AOS 3.6.1.2 with the
Smart-UPS application 3.6.1.2 and boot monitor 2.1.0.3, installed on
2026-11-24 from AOS 2.0.0.6. Schneider's notes put the 3.x line behind a paid
Secure NMC subscription, but its support said 3.6.1.2 installs without one,
and the card took it by a plain file copy. The card kept its settings, its
SSH host key and its factory TLS certificate. Its SSH offers only
`ecdh-sha2-nistp256` and the finite-field group exchanges, with an
`ecdsa-sha2-nistp256` host key, so a client restricted to curve25519 needs
those named for the one command. The UPS runs `UPS 09.8 (ID20)`, against 15.0
for that ID. The UPS releases since 09.8 improve its handling of very weak
batteries and its replace-battery indicator (09.9), and add a setting that
locks firmware updates to chosen ports (15.0). This model can't update the UPS
with its output on. [`update-the-ups-firmware.md`](runbooks/update-the-ups-firmware.md)
is the procedure for both. The card's update was
[#1698](https://github.com/Gerrrt/HomeLab/issues/1698), done; the UPS's is
[#1731](https://github.com/Gerrrt/HomeLab/issues/1731). The card answers HTTPS and SSH; its HTTP port is closed. Since 2026-11-24
its HTTPS serves a leaf from the estate CA, for an RSA key made on the card,
and the `ups-ui` probe verifies it ([`generate-certificates.md`](runbooks/generate-certificates.md), *The APC card's leaf*).
SSH stays on by the owner's decision of 2026-11-23. From Hicks, the
firewall passes `desktop-02` alone to the card's `22` and `443` since
2026-11-30 ([`network.md`](network.md#hicks--vlan-50--trusted)). **Input sensitivity is
medium**, lowered from high by 2026-11-24, and `UpsInputSensitivityChanged`
warns if a card reset or anyone else moves it. The card's event log gives the
reason. It shows three transfers to battery since 2026-10-29, and the UPS
gave the same cause for all three: distorted input, not a cut. They lasted
279 seconds on 2026-10-29, 1 second on 2026-11-07 and 82 seconds on
2026-11-21. Until 2026-11-24 the card's clock kept UTC−7 all year, so from
2026-11-01 its log read an hour ahead of local time. The owner corrected it on
2026-11-24. **Its local users are `apc`, the administrator, `prometheus`, the
SNMPv3 user, and the factory `device` and `readonly` accounts.** Both
factory accounts are disabled, read by the owner on 2026-11-24.
`prometheus` is the one enabled read-only local user, which the card's login
banner counts, and stays enabled by the owner's decision of 2026-11-24. The
`prometheus` SNMPv3 user is allowed from two addresses only: `10.0.99.20`, `prometheus`, and `10.0.99.1`, NUT on
`morpheus`.

## WAN

The link to the internet, outside the rack.

| Part | What | Notes |
| --- | --- | --- |
| Modem | Hitron CODA56, DOCSIS 3.1, owned[^modem] | Installed 2026-11-22 in place of a rented Xfinity XB7 ([#1594](https://github.com/Gerrrt/HomeLab/issues/1594)). A modem only: no router, no Wi-Fi. One 2.5G Ethernet port, to an S+RJ10 in `neo`'s `sfp-sfpplus2` at 2.5GBASE-T since 2026-12-18, and from there to `morpheus` as VLAN 2 ([`network.md`](network.md#wan)). Until then it met `morpheus`'s `em0` at 1000baseT |
| Power | The CODA56's 12 V brick | PDU outlet 5, so on the UPS's group 1 with every host but the laptops ([the power map](#console-and-power-maps)). The XB7 was not on the UPS: a tripped breaker on 2026-11-21 cut it while `morpheus` stayed up |

## Wall display

The office's dashboard, outside the rack
([ADR-0119](adr/0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md),
[`build-heimdall.md`](runbooks/build-heimdall.md)).

| Part | What | Notes |
| --- | --- | --- |
| Screen | Changhong 40" 1080p LED television (2014) | On a SANUS single-stud tilt mount on the office's front wall, above the desk's monitors, since 2026-10-31. About seven feet from the chair. Driven at 1920 × 1080 by a `kanshi` profile, because its generic EDID prefers 1280 × 720. **No HDMI-CEC**, so it stays on, and its Auto Sleep and Sleep timers must be Off (`build-heimdall.md` §5, §8) |
| `heimdall` | Raspberry Pi 5, 2 GB, 64 GB microSD | Behind the screen, on Hicks over Wi-Fi. Raspberry Pi OS 13 with its own desktop, Chromium in kiosk mode. Arrived 2026-11-16 |
| Power | Official 27 W USB-C supply for the Pi; the screen's own cord | Neither is on the UPS. Which outlet they reach is not yet settled: the office's right wall and alcove have none |

The Pi is driven from its HDMI port nearest the USB-C power port and forced to
1080p at boot (`build-heimdall.md` §5). It keeps no state and is rebuilt from
the runbook rather than backed up.

## Accessories

- 1U rackmount tray for the ProDesk Mini[^ProDeskRackmount]
- Sliding rails for the ProLiant[^Sliderail]
- 1U universal rack mount for the APC[^Rail], retired at the move to the 32U
  rack on 2026-11-06: it sagged and stayed with the 9U frame, and the UPS
  sits on 2U four-post rails instead (the Rack table, U1–U2)
- APCRBC115 replacement battery cartridge for the APC, fitted 2026-08-28,
  proven by a passing self-test the same day and under a biweekly schedule on
  the card ([#93](https://github.com/Gerrrt/HomeLab/issues/93)). The card's
  *Last Battery Replacement* takes a month and year only. It holds August
  2026, the month the pack went in, and is the only record of the pack's age.
  SNMP and NUT show it with a filler day, as `08/15/2026`. Prometheus reads it,
  and `UpsBatteryPackAging` warns when the pack reaches three years, in August
  2029. APC rates the pack at three to five years
- Two MikroTik S+RJ10 copper SFP+ modules for the CRS326, genuine (revision
  3.17), ordered 2026-11-24 (Amazon item B07YJ38TPG) and seated in
  `sfp-sfpplus1` and `sfp-sfpplus2` on 2026-12-17 ([#1691](https://github.com/Gerrrt/HomeLab/issues/1691)).
  Since 2026-12-18 they carry the trunk to `morpheus` and the modem's link at
  2.5GBASE-T ([ADR-0131](adr/0131-carry-the-wan-through-neos-sfp-cages-at-2-5g.md)).
  Two side by side want airflow: the vented blank at U22 and
  `SwitchSfpModuleHot` are for them
- USB-to-RJ45 serial console cable for the CRS326's console port, on hand by
  2026-11-24: the way into `neo` when its UI and SSH are unreachable, which
  is the rollback case in [`swap-the-switch.md`](runbooks/swap-the-switch.md)
- APC AP9335T temperature probe on the UPS card's universal I/O port, for rack
  ambient at the bottom of the rack. Bought and plugged in by 2026-11-23, read
  over the card's SNMP from then
- 1U vented rack shelf, 4-post with square-hole mounting — in the 9U frame's
  U4 from 2026-09-08 and in the 32U rack's U14 from 2026-11-06, carrying the
  5-port TP-Link that fed `prometheus` and `oracle` until the MokerLink
  replaced it there. Whether the shelf stayed under the MokerLink is not
  recorded
  ([#110](https://github.com/Gerrrt/HomeLab/issues/110))
- HP ProDesk 600 G4 DM[^Trinity] — i5-8500T, 32 GB, 512 GB SSD, the same
  model as `morpheus` — ordered 2026-09-08, **in hand since 2026-09-14** and
  opened on 2026-09-15. This is `trinity`, and it is **one box with two jobs,
  not two boxes**: the sensitive tier's host, and
  the firewall's spare hardware in a disaster
  ([ADR-0034](adr/0034-run-the-sensitive-tier-on-the-prodesk-and-make-it-the-spare-hardware.md)).
  The documents call it "the tier's host" in one place and "the spare" in
  another, which is how it came to be read as two machines ([ADR-0038](adr/0038-name-the-nas-smaug-and-reserve-zion-for-the-box-that-does-not-exist.md));
  a second ProDesk is deferred, not ordered.
  This entry read "in hand since 2026-09-15" until 2026-09-17. The carrier's
  notice puts the drop-off at 15:05 local on the 14th; the commit that recorded
  it was written that evening and dated by UTC, which had already turned over.
  The opening date is a separate reading and stands.
  It entered the Compute table when
  [#404](https://github.com/Gerrrt/HomeLab/issues/404) built it on 2026-09-28,
  after the firewall restore was rehearsed on it on 2026-09-27. It ships with the onboard NIC
  only; the I226 card the restore depends on was a separate purchase, made
  2026-09-11 and the entry below — fitted 2026-09-25 for the rehearsal, and
  **still fitted**. #686 recorded it as taken out afterwards and back in the
  drawer. On 2026-09-28 the build found it in the second M.2 slot, as
  `enp1s0` under Ubuntu's `igc` (an I226-V, `8086:125c` rev 04), and it stays
  there, unconfigured
  ([`build-the-sensitive-tier-host.md`](runbooks/build-the-sensitive-tier-host.md)).
  **The firewall restore was rehearsed on it on 2026-09-27** and restored
  with no interface-assignment prompt
  ([`restore-the-firewall.md`](runbooks/restore-the-firewall.md#rehearse-the-restore-on-the-spare)).
  **The 512 GB SSD is M.2, and the second M.2 slot is
  free** — read off the machine on 2026-09-15, and the answer the entry below
  was waiting for. There is no drive carrier and nothing contended: the I226
  card went into that slot on 2026-09-25, and the contingency the documents
  carried since 2026-09-11 did not fire.
  **It arrived carrying Windows 11 Pro**, sold refurbished with a licence. The
  rehearsal's first act is to wipe it, so that licence is spent rather than
  banked: it is OEM, it dies with the install it shipped on, and **it did not
  stand in for the two Windows 11 Pro keys** in the buy table
  ([`roadmap.md`](roadmap.md#everything-still-to-buy)). Those were bought
  separately on 2026-09-25 and are activated on `carbuncle` and `siren`, the lab
  domain's two endpoints ([ADR-0029](adr/0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md),
  [#414](https://github.com/Gerrrt/HomeLab/issues/414)) — a different machine
  and a different decision.
  **The warranty runs to 2027-09-08** — one year from purchase, through
  SquareTrade, applied automatically because it was sold as eBay Refurbished.
  It is worth recording because
  [ADR-0034](adr/0034-run-the-sensitive-tier-on-the-prodesk-and-make-it-the-spare-hardware.md)
  accepts that the tier is down until a replacement arrives: inside that year a
  dead `trinity` has a claim behind it, and after it the ADR's cost is the
  whole cost.
  **The seller-return window closes 2026-10-08**, thirty days from purchase.
  **The machine was proved against it on 2026-09-26**, read from the Windows
  setup screen's shell (Shift+F10) before anything was installed, while
  sending it back was still an option:
  - Serial **`MXL9243TVV`**, matching the case label; SKU **`4FZ41UT#ABA`**;
    model *HP ProDesk 600 G4 DM (TAA)*.
  - i5-8500T, 32 GB (`34122940416` bytes), 512 GB SSD — all as listed. The
    SSD is **not HP's original**: a Timetec `35TT2280GEN3-512GB`, fitted by
    the refurbisher, `Healthy`, 0 % wear, 43 °C.
  - HP PC Hardware Diagnostics (F2): storage and memory quick tests passed.
  - NICs: the onboard **I219-LM**, and the I226 card enumerating as
    `PCI\VEN_8086&DEV_125C` (I226-V, rev 04) — present, with no driver in
    Windows setup, which is expected and irrelevant to pfSense's `igc`. The
    listing's "onboard NIC only" was otherwise right about Ethernet but
    **left out an Intel Wireless-AC 9560** in the WLAN slot, which is not the
    second M.2 slot the card uses. It is CNVi — the radio is the card, the
    controller is the chipset, at PCI `20.3` — so the BIOS Wireless LAN
    switch does not hide it from FreeBSD, whose `iwm` fails on its firmware
    and panics the kernel. pfSense on this box needs
    `hint.iwm.0.disabled="1"` in `/boot/loader.conf.local`.
  - **Firmware as left by the rehearsal:** Secure Boot and legacy boot both
    off (confirmed with HP's four-digit code), Windows gone — the return
    ended with the install. #404 builds on that, not on the state it
    arrived in.
- Intel I226-V 2.5 GbE card on an M.2 B+M-key adapter — bought 2026-09-11,
  **in hand since 2026-09-25**, fitted in `trinity` for #92's rehearsal, where
  it came up as `igc0`, and **still in that slot**: recorded on 2026-09-27
  as back in the drawer, and found fitted by #404's build on 2026-09-28.
  `trinity` leaves it unconfigured (`enp1s0`), so the day `trinity` becomes
  the firewall starts with the card already where the restore needs it. The
  second port on the ProDesk DM above, matching the card
  in `morpheus` so a pfSense restore onto the spare brings the LAN up as
  `igc0` and asks nothing
  ([`restore-the-firewall.md`](runbooks/restore-the-firewall.md),
  [#404](https://github.com/Gerrrt/HomeLab/issues/404)). It is the one
  entry on that runbook's prerequisite list that was still unbought, and it
  is deliberately not a USB NIC: a USB
  adapter comes up as `ure0`, which is the one thing a restore must not be
  asked about. It goes in the G4 DM's second M.2 slot, **and that slot is
  free**: the box was opened on 2026-09-15 and its 512 GB SSD is M.2, so there
  is no 2.5" drive carrier to contend with. This entry carried the opposite
  contingency from 2026-09-11 until then — that a carrier and this card would
  want the same space, and that one of them would have to go. It was a real
  risk and it did not happen; recorded as answered rather than deleted,
  because the reason the card was bought before the box was opened is the
  part worth remembering. **The free slot took it**, fitted on 2026-09-25 —
  `morpheus` is the same model and does exactly this, which is why the same
  model was bought. Still to read: the part number off the card, and the
  port's MAC OUI. Under Ubuntu the card is `enp1s0`, claimed by `igc`, which
  is also the proof that the driver took it; the MAC reads from there.
- 2 TB USB portable hard drive — on hand, previously a games console's
  storage. Becomes the photo library's disk on `trinity`
  ([#404](https://github.com/Gerrrt/HomeLab/issues/404)): Immich's originals
  on it, its database on the internal SSD. Wiped and formatted on
  2026-09-28 as LUKS2 with `ext4` inside, opened at boot by a keyfile on the
  encrypted root, with a recovery passphrase in a second keyslot
  ([ADR-0054](adr/0054-encrypt-trinitys-disks-and-seal-the-root-key-to-the-tpm.md)).
  It reports itself as a *PS4 Game Drive*. Its enclosure (Seagate
  `0bc2:ab18`, on the `uas` driver) passes no SMART through: `smartctl`
  with `-d sat`, `-d sat,12` and `-T permissive` all fail to read its
  identity (2026-11-21). So no rule can warn of its failure in advance, and a
  dying disk shows first as I/O errors and failed backup jobs.
  One consumer spinning disk with no mirror, so the nightly encrypted copy
  of the library on `oracle`
  ([ADR-0064](adr/0064-copy-immichs-library-to-oracle-until-the-off-estate-copy-exists.md))
  is what protects it. There is no copy outside the house
  ([ADR-0122](adr/0122-drop-the-household-copy.md)).
- Lenovo ThinkServer TS150 — Xeon E3-1225 v6 (4 cores, 3.3 GHz, Intel HD P630
  with Quick Sync), 8 GB ECC, four 3.5" bays, no drives, no OS — bought
  2026-09-09, **in hand since 2026-09-15**. The NAS `smaug` of
  [ADR-0016](adr/0016-open-casabonita-inward-and-keep-it-terminal-outward.md),
  tracked under [#413](https://github.com/Gerrrt/HomeLab/issues/413). A tower,
  not a rack unit, and a 73 W part where the ADRs pictured an N100. **It entered
  the Compute table on 2026-09-16**, which is the trigger this entry set for
  itself — placed, addressed at `10.0.40.30`, and in `network.md`. **It was
  powered from the rack's PDU by a long cord to the media room**, read at the
  rack on 2026-09-20, until it was racked at U5–U9 on 2026-11-06 — the one sentence
  [#413](https://github.com/Gerrrt/HomeLab/issues/413) owed this entry, and
  the fact [#574](https://github.com/Gerrrt/HomeLab/issues/574) could not
  find: the box is on the UPS, so a cut longer than the pack is a deferred
  unclean stop for the mirror rather than an immediate one, and
  [ADR-0049](adr/0049-shut-down-on-the-ups-from-a-nut-server-on-the-firewall.md)
  makes it a subscriber that halts on the signal instead. The Storage
  column reads the boot disk alone on purpose: the ZFS mirror does not exist
  until the two Exos drives land, and a Storage column describing a pool nobody
  has created would be the kind of claim this table exists to not make. The boot disk the TrueNAS install wants
  ([ADR-0040](adr/0040-run-truenas-on-smaug-and-keep-the-media-stack-in-this-repository.md))
  and the bracket that carries it in the optical bay are the entries below and
  landed with it; the two drives for the mirror, bought 2026-09-11, landed on
  2026-09-18 and were in the bays that evening. The Storage column reads the
  mirror since 2026-09-19. **Nothing for this machine was outstanding on the
  roadmap's [list](roadmap.md#everything-still-to-buy) from 2026-09-18 until
  2026-09-21, when memory re-entered it**
  ([#599](https://github.com/Gerrrt/HomeLab/issues/599)) — the pool and the
  transcoder both landed after the box was specced, and neither was weighed
  against the one DIMM below when it was.
  **Read off the machine on 2026-09-15**, where everything above it came off a
  listing: `ThinkServer TS150`, machine type-model `70UB000AUX`, serial
  `MJ05N4NK`. Xeon E3-1225 v6 at 3.30 GHz, four cores, and `Active Video: IGD`
  — so the P630 this box was chosen for is live, which is the hardware half of
  [ADR-0040](adr/0040-run-truenas-on-smaug-and-keep-the-media-stack-in-this-repository.md)'s
  reopen condition and not the whole of it; **whether Quick Sync reaches a
  container was tested on 2026-09-19 and it does** — a hardware decode,
  scale and `h264_qsv` encode inside the Jellyfin container, per
  [`build-the-nas.md`](runbooks/build-the-nas.md) §6.1. 8192 MB at 2133 MHz, which is **one** Samsung
  `M391A1G43EB1-CPBQ` — 8 GB 2Rx8 PC4-2133P, ECC unbuffered, date code 1728 —
  in one of four slots. More memory is therefore an add and not a replace, and
  the part to match is ECC **unbuffered**: a registered DIMM will not run on
  this board. **The label was photographed on 2026-09-21 and reads
  `PC4-2133P-EE1-11`**, which is the same constraint in the form a listing
  photograph can be checked against: in the JEDEC module marking the two
  letters after the speed grade are the module type, and `EE` is ECC
  unbuffered. `RA` or `RB` is registered and will not POST here, `LD` is
  load-reduced and will not either, and `UA` or `UB` is unbuffered without
  ECC — which this board does accept, and which
  [ADR-0040](adr/0040-run-truenas-on-smaug-and-keep-the-media-stack-in-this-repository.md)
  rules out anyway, ECC being ZFS's home ground. Read those two letters rather
  than the vendor part number: most DDR4 sold as server memory is `RA`. The
  same label confirms every field this entry already carried, which is why it
  is recorded as a check rather than a correction. The board takes four DDR4 UDIMMs at 2133 or 2400 to a maximum of
  64 GB, so 8 GB is an eighth of what it holds and three slots are empty.
  [#599](https://github.com/Gerrrt/HomeLab/issues/599) takes it to 32 GB, and
  **it does so by filling the board rather than by halves**: three more of the
  same 8 GB part, bought 2026-09-22, in the entry below. The roadmap row that
  left the buy list that day had said 32 GB *with two slots still free*, which
  would have meant two 16 GB modules; new ECC unbuffered 16 GB ran $134 to
  $140 each against $44 for this part, and the 2133 stick already fitted sets
  the clock for whatever joins it either way. **The cost of that choice is
  named rather than discovered later**: at four slots occupied, 64 GB is a
  replacement of all four modules and not an addition, so the board's ceiling
  is reachable only by discarding what is in it. 32 GB is the number ADR-0040's
  workload was sized against, and the second half of the ceiling was never
  costed. **Fitted 2026-09-29: 32 GB in all four slots**, trained at 2133 and
  ECC, with the reading in the memory entry below. Onboard NIC `4c:cc:6a:xx:xx:xx`, recorded as an OUI like every
  other address here. BIOS **`S06KT81L` dated 2024-02-05**, boot block `1.81`, flashed
  2026-09-16 while the box was still empty. It shipped on `S06KT03R` dated
  2017-05-22 with boot block `1.03` — a firmware predating the Spectre and
  Meltdown microcode by a year — and the flash was done before the pool existed
  precisely so that a reset of `Configure SATA as` or of `CSM` would cost a
  re-check rather than an unbootable host with data on it. Both were re-checked
  and both survived, as did the machine type-model, the serial, the UUID, the
  MAC and the clock. **The embedded controller did not move**: it read
  `S06CT01A` before and reads `S06CT01A` after, and whether the package updates
  that component at all is unestablished — recorded as an observation rather
  than as a failure, because nothing misbehaves and the BIOS half plainly
  took.
  **Intel AMT was enabled and on its factory-default credential when this box
  arrived, and is now off.** Intel ME `v11.6.12.1204`, MEBx `v11.0.0.0012`: the
  MEBx accepted `admin` on 2026-09-16, which is Intel's default and means
  nobody had ever set one — the same class of thing the CRS326 entry below
  warns about, that a used device arrives carrying whatever its last owner left
  on it. `Manageability Feature Selection` read `Enabled`, `Password Policy`
  the stock `Anytime`, and the ME network name and domain were both **blank**,
  which is the evidence it had never been provisioned onto a network rather
  than a proof of it. Closed the same day, in the order the firmware requires:
  a new ME password (MEBx forces one at first login, and it lives in the
  operator's password manager), then `Unconfigure Network Access` →
  `Full Unprovision` while the feature was still enabled, then
  `Manageability Feature Selection` → `Disabled`. Verified by the `<CTRL-P>`
  prompt no longer being offered at boot.
  **Disabled rather than hardened, which is the opposite of what
  [ADR-0033](adr/0033-keep-the-ilo-on-the-lab-segment.md) decided for
  `shiva`**, and the difference is the host's job rather than a change of
  posture: `Saruman` is headless in a rack and a remote console is load-bearing
  there, so its iLO was kept and locked down. `smaug` had a monitor beside it
  in the media room then, and has the rack's KVM since 2026-11-06, on the
  segment with the televisions and the consoles. Out-of-band
  management buys it nothing and would cost a management plane that answers
  when the operating system is off.
  Six SATA ports, all enabled, and two settings that were already right rather
  than needing changing: `Configure SATA as [AHCI]`, which is the raw-disk
  access ZFS wants and the thing
  [#418](https://github.com/Gerrrt/HomeLab/issues/418) is the cautionary tale
  for, and `CSM [Disabled]`, so it boots UEFI as TrueNAS wants.
  Two 3.5" trays, filled by the Exos pair on 2026-09-18 — exactly the mirror
  and no spare. **The trays are not on those six ports.** Read with `lspci`
  and `readlink` at the console on 2026-09-19, while triaging the faulted
  disk: both Exos enumerate under `host0` at PCI `01:00.0`, a **Broadcom /
  LSI MegaRAID SAS-3 3008 "Fury"**, PCI ID `1000:005f` — the SAS3008 in its
  MegaRAID personality, which is the ThinkServer RAID 520i option for this
  chassis, sitting in the PCIe slot and cabled to the bays. The chipset AHCI
  at `00:17.0` carries only the boot SSD on `ata6`; `ata1`–`ata5` read *SATA
  link down* at boot. So `Configure SATA as [AHCI]` protects the boot disk
  and nothing else, and the pool has had a RAID controller between ZFS and
  its disks since the day it was built — the arrangement the line above
  calls #418's cautionary tale. It is the MegaRAID firmware, not the
  chipset, that handled `sdb`'s failure with 60-second command timeouts,
  task aborts and a target reset. `smartctl` reaches the drives without a
  `-d megaraid` option and reports them by their own model and serial, which
  is what a JBOD pass-through looks like — and `dmesg` confirms it, read the
  same night: driver `megaraid_sas` 07.727.03.00-rc1, controller type
  **`iMR(0MB)`** — the cacheless entry-level MegaRAID, no write cache and
  no battery to worry about — subsystem `1000:9340`, which is the 9340-8i
  family the ThinkServer RAID 520i is built on, *Secure JBOD support: Yes*,
  and **`JBOD sequence map : enabled`**, which is the driver's way of
  saying the disks are JBOD devices rather than virtual drives. So ZFS sees
  the drives themselves through a RAID firmware's error handling, which is
  the better of the two arrangements a MegaRAID offers and still not an
  IT-mode HBA. The firmware version is not in `dmesg` and not in sysfs
  either — `/sys/class/scsi_host/host0/fw_ver` does not exist, read
  2026-09-19, and `megaraid_sas` exposes crash-dump and queue attributes
  there and nothing about its firmware. TrueNAS ships no `storcli`. So the
  version is read off the card's own boot-time utility. **Read 2026-09-22**
  at the power-on after the faulted disk came out, in the UEFI setup's
  *Advanced → AVAGO MegaRAID Configuration → Controller Management*: product
  **AVAGO MegaRAID SAS 9340-8i**, PCI ID `1000:005F:1000:9340`, package
  **24.16.0-0104**, firmware **4.660.01-8219**, NVDATA 3.1605.01-0008,
  two connectors, status *Optimal*, no BBU, zero virtual drives, and the
  one remaining Exos on drive port 0 as *JBOD*. That reading is what
  [#571](https://github.com/Gerrrt/HomeLab/issues/571) was owed. **The card
  is coming out, by decision, 2026-09-23**
  ([ADR-0052](adr/0052-cable-smaugs-pool-to-the-chipset-and-take-the-megaraid-out.md)):
  at the swap, the Exos pair moves to the chipset's free ports on two plain
  SATA cables, bought for it because the only tray cable is the card's own
  mini-SAS breakout. The card and the breakout go on the shelf as the
  fallback. **Done 2026-09-29, at the swap:** both Exos are on the
  chipset's AHCI (`00:17.0`) at 6.0 Gbps, on `ata1` and `ata2`. `lspci -nn`
  no longer lists `1000:005f`, and `erebor` imported there at the first
  attempt, so the fallback was not used
  ([`replace-the-nas-disk.md`](runbooks/replace-the-nas-disk.md) step 5).
  Everything else in this paragraph is the record of the card as it was,
  from 2026-09-18 to 2026-09-29. The driver
  logged a disable/enable of its interrupts at 21:03:51 on 2026-09-19, the
  same second as the target reset in the fault's `dmesg` — the controller
  resetting itself around a disk that had stopped answering, which is the
  Online Controller Reset it advertises as enabled. `1000:005f` is the ID to watch:
  `1000:0097` is the same silicon in IT mode, and the card was never
  recorded here, like the optical drive was not. Cabling below, in
  [`build-the-nas.md`](runbooks/build-the-nas.md) §1, says `SATA2` and
  `SATA3`; that is now known to be wrong, and the same reading corrects it.
  **The 5.25" bay was not empty**: a PLDS `DVD-RW DU8AESH` answered on SATA5.
  A photograph of the open case had been read here as an empty cage and was
  wrong; the BIOS summary is what caught it. The optical drive came out on
  2026-09-16 and the boot disk took its place, its port and both its cables.
  **It went back in on 2026-09-29**, at the swap, for burning discs. It
  answers as `sr0` on `ata5` at 1.5 Gbps, and as `/dev/sg3` on the
  SCSI-generic side, read on 2026-11-10. It is also the drive the media
  stack's MakeMKV rips DVDs from
  ([ADR-0114](adr/0114-rip-discs-on-smaug-with-makemkv-started-only-to-rip.md)),
  and its `cdrip` rips audio CDs from
  ([ADR-0147](adr/0147-build-the-cd-ripper-on-smaug-from-debians-whipper.md)),
  with a read offset of +6. It reads DVDs and CDs, not Blu-ray. The boot disk stays on its bracket
  in the same place and on `ata6`, and the cage fan was re-checked spinning.
  The bay is a cage carrying its own fan on the board's `AUX1_FAN` header, and
  that fan is **not optional**: it is the airflow over the drive bays, and two
  7200 rpm Exos under a scrub will want it. Reconnected after the swap and
  reading `Aux Fan: Operating`.
- 2× Seagate Exos X20 18 TB (`ST18000NM003D`, firmware `SN03`), 3.5" SATA[^Exos] —
  bought 2026-09-11, **in hand since 2026-09-18**, a day after the carrier's
  window lapsed. `smaug`'s ZFS mirror
  ([ADR-0016](adr/0016-open-casabonita-inward-and-keep-it-terminal-outward.md),
  [#413](https://github.com/Gerrrt/HomeLab/issues/413)). A mirror of two is
  one drive's capacity, so this is 18 TB usable, not 36.
  **Read off both drives with `smartctl -a` at the console on 2026-09-18,
  before the pool existed**: serials `ZVTBS4NL` and `ZVTBSDL3`, both `PASSED`,
  both at **0 power-on hours**, 0 reallocated, 0 pending, 0 uncorrectable, no
  errors logged, 26 °C in the bays against a lifetime range of 24–26. **The
  zero hours is a fact, not a claim, and it was checked the one way that
  settles it.** SMART's hours counter can be reset, and used Exos drives with
  it zeroed were sold as new through 2025; Seagate's FARM log keeps a second
  counter that the reset does not touch, and `smartctl -l farm` on this host
  read **0 power-on hours and 0 spindle hours on both drives**. What the
  resettable counters add is consistent with new drives bench-checked by the
  seller and with nothing more: `ZVTBSDL3` arrived carrying a Windows quick
  format — a 16 MB Microsoft reserved partition and an NTFS volume labelled
  `New Volume` filling the rest — with 718,258 LBAs written, about 370 MB
  and the size of that format, three power cycles, and one short self-test
  logged at lifetime hour 0; `ZVTBS4NL` arrived blank, two power cycles,
  nothing written. Both spun up and enumerated on the first power-up. **The
  TS150's SATA power lead has four wires and no orange one**, read on
  2026-09-18, so this supply puts nothing on pin 3 and the Power Disable trap
  `build-the-nas.md` §1 records does not apply on this box — it would on a
  supply that does. They entered the Compute table with the pool.
  **Both extended self-tests completed without error.** Started 2026-09-18 at
  lifetime hour 0, under the pool creation and the first day of the stack, and
  read on 2026-09-20 with `smartctl -l selftest`: `ZVTBS4NL` (`sda`) logged
  the completion at lifetime hour 25 and `ZVTBSDL3` (`sdb`) at 26, no LBA of
  first error on either, and `sdb`'s log still carries the seller's short
  test at hour 0 above it. That was the last open line of
  [`build-the-nas.md`](runbooks/build-the-nas.md) §7, and
  [#413](https://github.com/Gerrrt/HomeLab/issues/413) closed on it.
  **`ZVTBSDL3` (`sdb`) FAULTED on 2026-09-19 at 20:55 PDT (03:55 UTC
  2026-09-20), at about lifetime hour 27** — one day after arrival and about
  an hour after the extended self-test above completed clean. TrueNAS
  raised *"Pool erebor state is ONLINE: One or more devices are faulted in
  response to persistent errors … Disk ST18000NM003D-3DL103 ZVTBSDL3 is
  FAULTED"*. node_exporter's `/metrics` had stopped answering at 20:46, nine
  minutes earlier, with the port still accepting connections, so
  `InstanceDown` was the page and `ZpoolNotOnline` — the rule this fault
  produced — never got a sample. `ZVTBS4NL` carries the pool alone until a
  replacement is fitted; the return runs under the eBay guarantee, thirty
  days from the 2026-09-18 delivery, to 2026-10-18. What `dmesg` and SMART
  said at the console, and the outcome, belong in
  [`replace-the-nas-disk.md`](runbooks/replace-the-nas-disk.md)'s status
  block and then here; [#558](https://github.com/Gerrrt/HomeLab/issues/558)
  carries it. **Read at the console on 2026-09-19 at 23:19 PDT, at lifetime
  hour 32: it is the drive.** `zpool status` counts 3 read and 99 write
  errors on the leaf; `dmesg` is *Logical unit not ready* and 60-second
  command timeouts from 20:47 on, with no link resets and no CRC errors;
  SMART reads **850 pending and 850 offline-uncorrectable sectors** against
  the 0 and 0 of the day before, `Command_Timeout` normalised to 1, overall
  health still `PASSED`; and FARM puts **all 850 reallocation candidates on
  head 5**, with 124 command timeouts and 179 hardware resets, both rails
  in spec, 28 °C. `ZVTBS4NL` is unaffected. The extended self-test that
  completed at hour 26 was true when it was read and is not evidence now.
  **The return was opened on 2026-09-20** under the eBay guarantee, as
  *defective*; the label is due by 2026-09-24, and the seller had not
  chosen refund or replacement when this was written — a replacement means
  no purchase, a refund means an 18 TB bought outright and a row in
  [`roadmap.md`](roadmap.md)'s buy list. **Seagate's warranty, read
  2026-09-22 with the tray out: none.** The label's QR code verifies as a
  genuine 18000 GB drive, so the "0HR" lot is not relabelled stock, and
  Seagate's lookup for `ZVTBSDL3` says *"Your product is not under
  warranty. Please contact the place of purchase."* The eBay return is the
  only remedy. `ZVTBS4NL` came from the same lot and was not looked up,
  because its tray stays in; assume it is the same until it is read.
  **Wiped and pulled 2026-09-22, runbook step 4.** Offlined in the UI;
  `shred -n 1` ran on `/dev/sdb`, confirmed `ZVTBSDL3` by `smartctl -i`, at
  about 215 MB/s, which is a day or more for 18 TB. It was stopped at
  **93 GiB** for time, so the fallback ran: `zpool labelclear -f` refused
  (*failed to clear label*, because shred had already overwritten the
  front), then a `dd` of zeros over the first and the last 1 GiB, both
  complete. `wipefs` then listed no signature and `sdb1` no longer
  existed. The labels and partition tables at both ends are gone; the data
  blocks between 93 GiB and the last GiB were not overwritten. The drive
  took every write it was given, so this was a choice made for time and
  not a refusal. Tray pulled by its label, and shipped on eBay's label
  on 2026-09-22. `erebor` reads `DEGRADED` on `ZVTBS4NL` alone,
  `0 0 0`, *No known data errors*. One correction from the
  same day: TrueNAS's alert did not stop at the web UI. TrueNAS Connect
  emailed it to the operator's mailbox 37 s after it fired, which is a
  mailbox rather than a page, and a cloud service this host initiates a
  connection to — [#483](https://github.com/Gerrrt/HomeLab/issues/483)'s
  subject.
  **The return came back as a refund, not a replacement.** The drive reached
  the carrier on 2026-09-23, and eBay issues the refund within three days of
  the seller receiving it. So the replacement is a purchase, and it is the
  entry below. `ZVTBSDL3` stays in this entry as the drive that faulted.
- Seagate Exos X20 18 TB, `ST18000NM003D`[^Exos2] — 3.5" SATA 6 Gb/s,
  7200 rpm, **eBay Refurbished**, from goharddrive. **Bought 2026-09-24,
  fitted 2026-09-29**, serial `ZVTLQEZ7`, firmware `SN06` (the pair was on
  `SN03`). The estimated delivery had been 2026-09-26 to 2026-09-29, under
  [#558](https://github.com/Gerrrt/HomeLab/issues/558). $499.99 and $51.50
  tax, **$551.49 all in**. It replaces `ZVTBSDL3` in `erebor`'s mirror,
  alongside `ZVTBS4NL`. It is the same part number as the pair above but
  **not the same lot or seller**. That pair was sold as new "0HR" drives,
  and Seagate's lookup found no warranty on them. This one is sold
  refurbished, with eBay's refurbished-programme warranty serviced by
  Allstate rather than Seagate's own. It was bought the day the refund
  answer came in, because `erebor` is one disk until it is fitted and the
  roadmap's NAS milestone waits on that. It went straight to a purchase
  rather than through the buy table
  ([`roadmap.md`](roadmap.md#everything-still-to-buy)). **Checked on
  arrival, not assumed:** the serial and its warranty status by Seagate's
  lookup, SMART's power-on hours, reallocated and pending counts before it
  goes in a tray, and a long self-test. Then
  [`replace-the-nas-disk.md`](runbooks/replace-the-nas-disk.md)'s fit,
  resilver and scrub. A refurbished drive's hours are the listing's claim
  until SMART reads them. The Compute table still reads a two-disk mirror,
  and the pool is whole again only when the resilver completes.
  **Checked 2026-09-29, and it is unused by the counter a reset cannot
  touch.**
  - **Seagate's lookup, 12:15 PDT:** *"Please contact the place of
    purchase"*. This is the same answer `ZVTBSDL3` got, and it is what a
    refurbished listing implies. The eBay/Allstate warranty is the remedy.
  - **SMART at 13:46 PDT, before the Replace:** `PASSED`. 0 power-on
    hours, one power cycle, 0 LBAs written, and 0 on every error count:
    reallocated, pending, offline-uncorrectable, CRC and command timeout.
    The error log is empty and no self-test is logged. 28 °C.
  - **FARM:** **0 power-on, 0 spindle and 0 head-flight hours**, two power
    cycles and three hardware resets. 20 heads, CMR, 18,204 spare sectors,
    and 0 reallocated and 0 candidates on every head. The 12 V and 5 V
    rails read 12.146 and 4.949. The assembly-date field reads `6201`,
    recorded as printed. Read YYWW with its halves swapped, it would be
    2026 week 01.
  - **It joined `erebor` the same afternoon.** The resilver ran 23 s and
    the scrub came back clean
    ([`replace-the-nas-disk.md`](runbooks/replace-the-nas-disk.md) step 5).
    The pool is whole again.
  - **Its extended self-test completed without error** (read 2026-12-22,
    `smartctl -l selftest`: *Extended offline, Completed without error*, at
    28 lifetime hours). The date it ran was not recorded.
- Intel DC S3520 240 GB, 2.5" SATA 6 Gb/s enterprise SSD with power-loss
  protection — bought 2026-09-11, **in hand since 2026-09-15**. `smaug`'s boot
  disk, carrying TrueNAS and the media stack it launches
  ([ADR-0040](adr/0040-run-truenas-on-smaug-and-keep-the-media-stack-in-this-repository.md),
  superseding ADR-0016's Ubuntu Server), deliberately not the mirror — an
  arrangement TrueNAS wants anyway, since it keeps its boot device out of the
  pool entirely. A data-centre part where the roadmap asked only
  for "a 240–256 GB 2.5" SATA SSD": the endurance is beside the point for a
  boot disk, but
  the power-loss protection is the same property the SM863a pair was bought
  for, and a boot disk that survives a power cut is worth more here than one
  that is merely fast. The TS150's optical bay is 5.25" and this is a 2.5"
  drive, so it cannot be fitted bare: **a bracket for the bay and
  double-sided tape to mount it were bought 2026-09-11**, alongside the drive,
  and both landed with it on 2026-09-15. The bracket is a 5.25"-to-2.5" adapter
  and does fit both the drive and the bay — an assumption until it was fitted.
  Neither's make nor model is recorded.
  **Fitted 2026-09-16 and detected:** the BIOS summary reads
  `SATA Drive 5 Hard Disk INTEL SSDSC2BB240G7`, and the `G7` suffix is the
  S3520 generation — so the part is what the listing said, on the port the
  optical drive vacated, with both its cables inherited rather than found.
  Serial `PHDV706401TM240AGN`, firmware `N2010101`, on SATA 3.1 at 6.0 Gb/s.
  **`smartctl` read 2026-09-16, and it is a used drive with a history worth
  recording**: SMART self-assessment `PASSED`, `Media_Wearout_Indicator` **088**
  — Intel's own counter, which starts at 100 and falls, so roughly a tenth of
  the write endurance is spent and the rest is ample for a disk that will carry
  an operating system and no data. 13,182 power-on hours, about eighteen months
  running. Around 72 TiB written by its previous host. Zero pending sectors,
  zero reported-uncorrectable, zero CRC errors, zero end-to-end errors, and
  24 °C in the bay with the fan on.
  **509 unsafe shutdowns out of 538 power cycles**, which is the number that
  says what this drive did before: it was almost never shut down cleanly.
  **Re-read at the console on 2026-09-21: 519**, at 13,301 power-on hours —
  ten more in the five days since the install, on a host that has been up
  throughout, which is the counter
  [#574](https://github.com/Gerrrt/HomeLab/issues/574) wants watched and the
  reason ADR-0047's collector now reads it. Note that this drive reports it
  under **two** attributes, 174 and 192, both of which `smartctl` names
  `Unsafe_Shutdown_Count`; the collector renders one series and says why. It is
  also the argument above, tested. This part was chosen because *a boot disk
  that survives a power cut is worth more here than one that is merely fast*,
  and `Power_Loss_Cap_Test` still passes after 509 of them — the capacitor works
  and somebody else did the proving.
  **Four reallocated sectors, and that is a number to watch rather than to
  reject** — normalised 099 against a threshold of 000, with nothing pending
  and nothing uncorrectable behind it. It has a consequence that is better
  written down now than discovered later: `SmartDriveBadSectors` holds every
  drive to the reallocated count already recorded for it, and to zero when
  none is, because a remapped sector never un-remaps and the first one is the
  finding. **So this drive's four are recorded**, in
  `scripts/render-smart-baselines.sh` beside `oracle`'s 32 with the day they
  were read — the answer [#572](https://github.com/Gerrrt/HomeLab/issues/572)
  built in place of the silence #351 used, because a silence matches labels
  and no label carries the count, and a baseline lives in git and does not
  expire. `SmartDriveBadSectorsGrowing` carries the trend above it. The row
  is inert until [`build-the-nas.md`](runbooks/build-the-nas.md) §6.4 runs
  the collector on this host — a root cron job under the scrape, by
  [ADR-0047](adr/0047-collect-smaug-smart-through-a-root-cron-and-the-textfile-collector.md),
  which closed [#483](https://github.com/Gerrrt/HomeLab/issues/483) — and
  its device letter is confirmed that day from what the collector prints.
  Since that ADR the collector also reads this drive's wearout indicator, so
  `SmartDriveWearHigh` can see it, and its unsafe-shutdown counter, which is
  the number [#574](https://github.com/Gerrrt/HomeLab/issues/574) asked for
  and `SmartDriveUnsafeShutdownsGrowing` now reads
  ([ADR-0049](adr/0049-shut-down-on-the-ups-from-a-nut-server-on-the-firewall.md)).
  `SmartDriveWearHigh` will not fire — it wants 80 % of rated life used and this
  is near a tenth. No self-tests had ever been logged in 13,182 hours, so a
  baseline was taken on 2026-09-16 before the machine carried anything:
  **extended offline, completed without error, at lifetime hour 13,183**. The
  drive took far longer than its own two-minute estimate because it advertises
  *Suspend Offline collection upon new command* and TrueNAS was live underneath
  it — worth knowing before reading a slow self-test as a sick disk. TrueNAS's
  scheduled tests take it from here; they run the tests, and ADR-0047
  publishes the attributes.
  **A clean shutdown counts as unsafe on this drive. Read 2026-09-29**
  ([#746](https://github.com/Gerrrt/HomeLab/issues/746)). The
  counter read 522 at 13,508 hours, just before the memory install. The
  machine was stopped by *System → Shut Down* in the TrueNAS UI, and after
  the boot the counter read **523** on both attributes. That shutdown was
  clean, and still added one. So the +3 between 2026-09-21 (519) and that
  morning were the planned shutdowns of 2026-09-22 and 2026-09-29, not power
  events. The same likely explains most of the 509 its previous owner left.
  `SmartDriveUnsafeShutdownsGrowing` assumes the opposite: its comment says
  a clean shutdown on the UPS's signal does not move the counter. On this
  drive, then, it cannot tell a planned reboot from a power cut. It did not
  fire on 2026-09-29 only because the drive's letter moved between the two
  readings (`sdc` to `sdb`), so its 1-day comparison had nothing to match.
  *Answered 2026-10-01:* `smaug` now records its clean stops itself
  (`scripts/mark-clean-shutdown.sh`, a TrueNAS SHUTDOWN init script), and the
  rule pages only on the unsafe shutdowns those do not account for.
  **Corrected 2026-10-03: a clean shutdown does not tick this drive.** Two UI
  Restarts and a UI Shut Down, left plugged in, all left it at 523. On
  2026-09-29 the machine was also unplugged for the memory install after the
  Shut Down, and that is what the drive counted. The likeliest reading is
  that the TS150 keeps the SATA rail on standby power while "off", so mains
  removal is when the drive loses power; that was not measured. The rule
  pages on any tick again, and the clean count only explains a page.
  **Its letter is not stable.** On the chipset the boot SSD read `sdc` after
  the disk swap and `sdb` after the memory install, a boot with no disk
  changed. The baseline row moved to `/dev/sdb` the same day, and since
  [#745](https://github.com/Gerrrt/HomeLab/issues/745) it is keyed on the
  drive's port, `pci-0000:00:17.0-ata-6`, which a reboot does not move
  ([ADR-0066](adr/0066-key-smart-series-on-the-port-not-the-letter.md)).
- 2× Samsung SM863a 960 GB (`MZ-7KM960N`), 2.5" SATA 6 Gb/s enterprise
  SSDs with power-loss protection[^SM863a] — purchased 2026-09-09, delivered
  2026-09-11, fitted 2026-09-18 in bays 3 and 4 of the ProLiant, and **since
  2026-09-19 the P440ar's logical drive 2: RAID 1, `915683` MB, carrying the
  LVM-thin pool `large_data`** (volume group, pool and Proxmox storage id are
  all that one word). Their sizes differ: the volume group is 894.22 GiB and
  the thin pool inside it 876.21 GiB, 56.6% of its data and 2.0% of its
  metadata used (`vgs` and `lvs`, read 2026-12-22). Bought against the number every sizing decision on
  `Saruman` starts from: a 7.2K mirror serving about ninety random write IOPS
  ([ADR-0029](adr/0029-size-the-lab-domain-and-separate-its-namespace-and-clock.md)).
  **Measured 2026-09-20** (fit runbook step 8: 4 KiB random write, queue
  depth 1, `direct=1`, an 8 GiB thin volume on each pool): the HDD mirror
  does **741 IOPS** idle and 734 with the guest live, 1.3 ms mean and 12.5 ms
  p99, against the derived 83 — the controller's battery-backed write cache,
  which `ssacli` reads as `10% Read / 90% Write` and the iLO reads as `0`, is
  absorbing writes; at queue depth 32 the mirror sustains 712. The SSD mirror
  does **7,952 IOPS** at queue depth 1, 102 µs mean and 198 µs p99, and
  51,600 at queue depth 32 — on SSD Smart Path, with no controller cache in
  the path. Serial `S3F3NX0K601487` in Bay 3 and `S3F3NX0K806107` in Bay 4, firmware
  `GXM5304Q`, both negotiated at 6 Gb/s — **as the iLO reports them over
  SNMP, not as read off the labels.** The fit runbook asked for the labels
  first, because reading a serial back through the controller means reading
  it through the tool the fit is trying to verify; that was not done while
  the drives were unassigned, and the window closed when they joined an
  array. The iLO gives the model only as `SAMSUNG` — it names a third-party
  SATA drive by vendor where it gives the HPE disks their part number — so
  the part is proved by the size (`915715` MB), the firmware and the serial
  prefix rather than by the model string. Both read solid-state, SMART `ok`
  and `notConfigured` from the first scrape they appeared in, at 20:11 UTC on
  2026-09-18, and `configured` from 13:40 UTC the next day, the scrape the
  logical drive first appeared in — created through the offline Smart Storage
  Administrator, not `ssacli`, which reached the host that evening from HPE's
  `trixie` suite and read the controller for the first time. The array read
  `ok` from its first scrape and nothing alerted for it; what did alert was
  the fourteen-and-a-half-hour power-off the SSA session sat inside, which the
  runbook now records. **The iLO's wear columns stayed blank once the drives
  were configured** — wear status `other`, endurance and power-on hours
  unknown — which is the condition
  [#529](https://github.com/Gerrrt/HomeLab/issues/529) was filed against, so
  wear on these two drives was [#529](https://github.com/Gerrrt/HomeLab/issues/529)'s
  to read through `hpsa`, and `ssacli` agrees: both report `SSD Smart Trip
  Wearout: Not Supported`. #529 read it on 2026-09-23 and closed:
  `collect-smart-state.sh` takes attribute 177 through the controller as
  `-d cciss,N`, which gave 6 % used on `cciss,2` and 4 % on `cciss,3` that
  day, and `SmartDriveWearHigh` covers both. **`alexander` has lived on `large_data` since
  02:41 UTC on 2026-09-20** — a 100 GiB disk mirrored across online in
  7 min 28 s, `unused0` removed, `ssd=1` set, and rebooted so the guest sees
  a non-rotational disk. The cache reading
  [#76](https://github.com/Gerrrt/HomeLab/issues/76) waited on since
  2026-09-02 is taken and is the iLO's blind spot, not the controller's:
  the ratio is set and the cache is working. The numbers above are what
  [#527](https://github.com/Gerrrt/HomeLab/issues/527) closed on, and the
  ADRs whose arithmetic they replace carry dated notes rather than edits.
  The two spinners in bays 1 and 2 are **SATA**, not the SAS this table
  said until 2026-09-20 — `Interface Type: SATA`, `MM1000GBKAL`, read by
  `ssacli` — which changes no decision and one word. This entry is where the
  serials live, which is the question
  [#148](https://github.com/Gerrrt/HomeLab/issues/148) asked.
- 2× HP 2.5" SFF drive tray, `651687-001`[^Caddy] — bought 2026-09-11,
  **arrived and fitted 2026-09-18**, one under each SM863a in bays 3 and 4.
  The carriers the pair above needs to sit in `Saruman`'s SFF bays
  ([#418](https://github.com/Gerrrt/HomeLab/issues/418)). A Gen9 bay holds a
  drive only in a tray, so two drives want two trays, and two is what was
  bought — worth writing down, because one tray short is one SSD fitted and
  one on a shelf. The arrival checks this entry asked for are answered by the
  bays rather than by the packaging: both trays took a drive, and the iLO
  reads the same carrier firmware on all four bays
  (`cpqDaPhyDrvSmartCarrierAppFWRev` `11`, bootloader `6`), so they are the
  Gen8/Gen9 SmartDrive carrier and not the Gen10 part or the 3.5" LFF one.
  **This purchase went unrecorded for six days**, which is the omission this
  entry exists to close. It was made in the same sitting as the I226 card, the
  Exos pair, and the boot disk's bracket and tape, every one of which has had
  an entry here since the day it was bought. The roadmap's rule is that a
  purchase is written down when the money is spent, so a gap like this is the
  rule failing rather than a thing the rule allows. Found on 2026-09-17 while
  reading the ProDesk's arrival paperwork for
  [#92](https://github.com/Gerrrt/HomeLab/issues/92), which is not a way of
  finding purchases that can be relied on. `651687-001` is the listing's part
  number, not read off the tray.
- MikroTik CRS326-24G-2S+RM[^CRS326] — 24 × 1 GbE, 2 × SFP+, 1U, dual-boot
  RouterOS / SwOS — bought used 2026-09-13, **in hand since 2026-09-23**.
  The box held the switch and its rack ears and **no power adapter**. The rear
  panel has no AC inlet: the only power input is a barrel jack marked
  `DC 10–28V`, beside a ground screw, with a blank plate where other units
  carry an inlet. PoE-in on port 1 is the other input. MikroTik rates the
  unit at 24 W maximum. A MikroTik 24HPOW[^24HPOW] (24 V, 2.5 A, North
  American cord) was ordered 2026-09-23 and delivered 2026-09-26, so nothing
  but the bench time gates Phase 1 now
  ([#444](https://github.com/Gerrrt/HomeLab/issues/444)). **Not 48POW:** it
  is MikroTik's too, has the same plug, and puts 48 V into a jack labelled
  10–28 V. The replacement for
  `neo` that
  [ADR-0018](adr/0018-name-the-switch-and-leave-its-ui-on-plain-http.md)
  asked for in its last consequence and
  [#444](https://github.com/Gerrrt/HomeLab/issues/444) decided. It is bought
  for **one property, a TLS management interface**: RouterOS serves its UI
  over `www-ssl` and imports a certificate, so the switch admin credential
  stops crossing the wire in clear through the device it protects.
  [#84](https://github.com/Gerrrt/HomeLab/issues/84)'s GETBULK residual rides
  along; SNMPv3 is not the argument, because
  [ADR-0036](adr/0036-poll-the-ilo-and-the-ups-card-over-snmpv3-and-keep-the-firewall-on-bsnmpd.md)
  found the switch in the rack already answers v3 on the wire. **How it is
  configured was decided before the window rather than during it** —
  [ADR-0041](adr/0041-run-the-crs326-on-routeros-and-keep-neo-and-its-switch-lan.md)
  runs it on RouterOS, keeps the name `neo` and the address `10.7.7.2`, serves
  `www-ssl` from a leaf off the estate's CA with plain `www` off, and gives it
  an SNMPv3 authPriv user; the procedure is
  [`swap-the-switch.md`](runbooks/swap-the-switch.md). It was racked in the
  new 32U frame at U21 on 2026-10-12, unpowered and uncabled, and **became
  `neo` on 2026-11-05**, in the window of the move into the 32U rack: the
  MokerLink came out and this took over every VLAN. Its SNMP scrape moved to
  v3 the same week. It was upgraded to 7.24.7 long-term, RouterOS and
  RouterBOARD firmware both, on 2026-11-25, and reports
  `RouterOS CRS326-24G-2S+ 7.24.7 (long-term)`. **Checked on arrival, not assumed:** which
  OS it boots and the version on it (`/system resource`), the serial and the
  management MAC, that the rack ears and the power supply are in the box, and
  a netinstall or factory reset before it touches the network — a used
  RouterOS device arrives with whatever its last owner left on it, users
  included. **Read at the bench on 2026-10-05:** revision r2, serial
  `CD010CC8FC1F`, management MAC `48:8f:5a:xx:xx:xx` (`ether1`, recorded as an
  OUI like every other MAC here). It booted
  RouterOS 6.48.6 long-term (factory 6.44.6) with MikroTik's default
  configuration. It went to 6.49.22, then to 7.23.7, the long-term release
  that day, with the RouterBOOT firmware to match, and was then reset with
  no defaults. Its 24 copper ports cover every copper port in use on the
  MokerLink, so the swap needed no SFP+ copper module. Its two SFP+ cages
  have held two since 2026-12-17, for the 2.5G WAN (the S+RJ10s, below).
- USB stick holding the pfSense installer — **written 2026-09-27 and used
  for #92's rehearsal; it belongs in the rack beside the KVM.** It holds the
  **Netgate Installer**, which downloads the release during the install:
  there is no offline CE image after 2.7.2, so the stick is useless without
  internet on the box's onboard port.
  [`restore-the-firewall.md`](runbooks/restore-the-firewall.md) lists it as
  something you will need, so a restore attempted before it lands is a restore
  that stops to go looking for one
- HP Smart Storage Battery 96W (`727258-B21`, spare part `815983-001`) in the
  ProLiant, fitted 2026-09-02 to replace the pack that had failed. The Smart
  Array re-enabled its write cache on the first scrape after the fit; the
  cache ratio is set, `ssacli` reading `10% Read / 90% Write`; the iLO's `0`
  is its own blind spot ([#76](https://github.com/Gerrrt/HomeLab/issues/76),
  closed)
- A1437 battery cell for `prometheus`[^A1437] — the pack that fits the
  `A1425`, the late-2012 Retina 13" in the Compute table — bought new
  2026-09-13, delivered 2026-09-18 and **fitted the same day.** A consumable and
  not an upgrade: it is the one
  exception the roadmap's *Never* line names, bought because the estate's
  mains-cut path rests on this cell and the failure mode of a
  thirteen-year-old lithium cell on a shelf is swelling
  ([#454](https://github.com/Gerrrt/HomeLab/issues/454)). The listing calls
  it genuine and its brand field says unbranded, so it is recorded as a
  compatible cell, not an Apple part. That wording was written to be settled
  once the part could be looked at, and the fit settled it sideways.
  `manufacturer` and `model_name` came back unchanged — `SMP`, `bq20z451` —
  because an aftermarket A1437 reuses the same gas gauge; but **both design
  figures moved**, `charge_full_design` 6.6 → 6.8 Ah and `voltage_min_design`
  11.21 → 11.4 V, which is a pack reporting its own numbers and is the only
  proof of a different part available on a machine that exports no serial. It
  stays recorded as a compatible cell. The new pack reads `charge_full`
  6.889 Ah of 6.8 Ah design (101 %) at `cyclecount` 1. The cell it replaced
  read 94 % of design capacity after 108 cycles, on 2026-09-12 and again on
  2026-09-17 — above `HostBatteryHealthLow`'s 80 %, so it was bought on age and
  not on the alert — and went for recycling on 2026-09-18. Nothing in the
  Compute table changes; a cell is not a spec.
  **Checked at the fit:** `charge_full` above `charge_full_design`,
  `cyclecount` 1, `charge_ampere` moving, and both design figures changed — all
  read from this host's own Prometheus on 2026-09-18. **Checked on
  2026-09-19, and the check that closed
  [#454](https://github.com/Gerrrt/HomeLab/issues/454):** the mains pull on the
  fully charged pack. The host stayed up for a bounded 22 minutes on the cell,
  `HostOnBattery` fired for it alone, and the draw measured 2.72 Ah/h — about
  2.5 hours from full at the load the stack presents, the first runtime figure
  the estate has had for either laptop, and one measurement on one day.
  ([`replace-the-laptop-cell.md`](runbooks/replace-the-laptop-cell.md) carries
  the baseline, the stack-down window — 14:53 to about 18:12 on the day, over
  its own two-hour bound — and the disposal.) `oracle`'s cell read 72 % and was
  second in line, bought 2026-09-19 and fitted 2026-09-29 — the entry below.
- Dell M5Y1K 4-cell pack for `oracle`[^M5Y1K] — 14.8 V, 40 Wh, the latched
  pack the Inspiron 15-3565 in the Compute table takes. **Identified and
  bought 2026-09-19, fitted 2026-09-29**, under
  [#531](https://github.com/Gerrrt/HomeLab/issues/531): the part was written
  down here before the money was spent, which is the order that issue asks
  for, and the purchase followed the same day. The listing calls it genuine
  Dell, which — as with the A1437 above — is the listing's claim until the
  pack is looked at; a Dell label and a `serial_number` that is not `1650`
  are what would settle it, and the fit records which it turned out to be.
  **Both settled it: it is a Dell pack.** The label reads M5Y1K, and the
  machine reads `manufacturer` `LGC-LGC2.8`, `model_name` `DELL 7PY0D` and
  `serial_number` `88` — a different serial, a different cell maker (LG Chem
  where the original was Sanyo) and a sixth Dell part number for the same
  pack, to add to the five below. Design figures unchanged at 2.8 Ah and
  14.8 V. It read `charge_full` 2.8 Ah of 2.8 — exactly design, which is a
  gauge that has not learned the pack yet rather than a measurement — and
  `HostBatteryHealthLow` stopped firing from its first scrape. The machine
  was off for two and a half minutes, 16:24:24 to 16:26:49 UTC, and its
  clock came back at the true time, which is the answer
  [#519](https://github.com/Gerrrt/HomeLab/issues/519) wanted from this
  host. The old pack went for recycling the same day. **Checked the same
  afternoon, and the check that closed #531:** the mains pull on the full
  pack. `oracle` ran on it for about 35 minutes — fourteen past the bound,
  because the call to plug back in was missed — from 100 % to 88 %,
  `HostOnBattery` fired for it alone and reached the phone about three
  minutes after the pull, and the draw measured 0.54 Ah/h: about 5.2 hours
  from full, one measurement on one day
  ([`replace-the-laptop-cell.md`](runbooks/replace-the-laptop-cell.md#reusing-this-page-on-oracle)).
  `charge_full` still read exactly design afterwards, so the 100 % is the
  gauge's told figure until a deep discharge teaches it.
  The listing quoted delivery in two to four days. It had not arrived by
  2026-09-26, and eBay's estimate had moved to 2026-09-28. The number comes off the
  machine rather than off the listing: `/sys/class/power_supply/BAT0` reports `model_name`
  `DELL VN3N047`, and `VN3N0` is one of the interchangeable Dell part numbers
  for this pack — `M5Y1K` is the primary, and `WKRJ2`, `HD4J0`, `991XP` and
  `GXVJ3` the others listings carry — with `manufacturer` `SMP-Sanyo2` and
  `serial_number` `1650`. The design figures agree with the part: 2.8 Ah at
  14.8 V is the 40 Wh on the label. It is the second laptop cell and the same
  consumable exception as the A1437 above, second in line because
  `prometheus` dying is the estate going blind and `oracle` dying is the wiki
  and the off-host jobs going quiet
  ([#454](https://github.com/Gerrrt/HomeLab/issues/454)). It measures worse
  than the cell that exception was written for: `charge_full` 2.021 Ah of
  2.8 Ah design, **72 %**, read 2026-09-12 and unchanged on 2026-09-19 — the
  same figure across the whole 30-day retention — below
  `HostBatteryHealthLow`'s 80 % line. That alert fired for it from
  2026-09-14 until the fit, under a silence set to expire 2026-10-08 and
  expired by hand on 2026-09-29 instead. **A bare battery, not a
  kit**: unlike the MacBook's glued cell this one sits behind a slide latch on
  the underside, so the swap is a latch and a lift with the machine off, and
  needs no solvent, no screws and no tools. The machine's coin cell is a
  separate CR2032 behind the keyboard and palmrest, which a latch swap never
  reaches — the reason its clock is expected to survive the disconnect that
  reset `prometheus`'s
  ([#519](https://github.com/Gerrrt/HomeLab/issues/519)), and a thing the fit
  checked rather than assumed — it did survive. What proves the swap differs from the MacBook
  too: this pack's info series carries a `serial_number`, which the MacBook's
  does not, so a changed serial is the clean proof row; and its firmware
  reports `cyclecount` as `0` always and exports no `temp_celsius`, so two of
  the MacBook's rows are unavailable here.
  [`replace-the-laptop-cell.md`](runbooks/replace-the-laptop-cell.md) has the
  procedure and a section on what differs on this host. Nothing in the
  Compute table changes; a cell is not a spec.
- Three Samsung `M391A1G43EB1-CPB`[^Smaugmem] — 8 GB DDR4-2133 ECC UDIMM,
  PC4-17000P-E, dual rank x8 — **bought 2026-09-22** under
  [#599](https://github.com/Gerrrt/HomeLab/issues/599), **shipped FedEx
  2026-09-25 and in transit**. The seller held the order for an identity
  check. The check was answered and the order released the same day.
  `smaug`'s memory, and
  the same part as the module the machine already carries: this is the
  matched-set answer to that issue rather than the two-16 GB one, for the
  reason the Compute entry above now records. $44 each, $132 the three, $15.30
  FedEx 2Day, **$147.30 all in**, from Memory.NET with a lifetime warranty on
  the modules. New, not pulled — the used market for this part sat between $19
  and $45 a stick with no warranty, so the premium here is small and buys the
  replacement path. **It takes the board to 32 GB across all four slots**, and
  what the arrival has to check is what no listing can answer: that three
  strangers and the incumbent train together at 2133 and that the board posts
  with every slot filled. Until then the Compute table reads 8 GB, because
  memory in a box in transit is not memory in the machine.
  **Arrived and fitted 2026-09-29, and the board takes all four.**
  - **The fit.** It was a shutdown of its own after the disk swap's scrub,
    so that a module that would not train could not be confused with the
    pool. The three new modules went into the empty slots and the
    incumbent was not reseated.
  - **POST.** The board read **32768 MB at 2133 MHz**.
  - **`dmidecode` in TrueNAS.** *Single-bit ECC*, and four 8 GB
    `M391A1G43EB1-CPB`, one each in ChannelA DIMM 0 and 1 and ChannelB
    DIMM 0 and 1, all configured at 2133 MT/s. The incumbent's label reads
    `-CPBQ` and its SPD reports the same part number as the three.
  - **The rest.** EDAC `mc0` reads 0 corrected and 0 uncorrected errors, and
    `zpool status -x` reads all pools healthy. `free -g` gives 31 GiB, and
    `node_memory_MemTotal_bytes` reads 33,379,954,688 from the monitoring
    host.
  - **No MemTest86 pass is recorded.** ECC with EDAC watching is the running
    check instead.
  - **The Compute table now reads 32 GB.** Ordered the day
  after the label was photographed, which is what settled the part number —
  `PC4-2133P-EE1-11` off the installed module, `EE` being ECC unbuffered, and
  this listing naming `PC4-17000P-E` for the same thing.
- WD Elements Portable 5 TB, `WDBU6Y0050BBK-WESN`[^Elements] — 2.5" USB 3.2
  Gen 1, bus-powered, no power brick, shingled — **bought 2026-09-22**,
  arrived 2026-09-29, **$236.70**. Bought for the household copy of the
  photographs and documents that
  [ADR-0023](adr/0023-keep-the-household-recovery-path-outside-the-estate.md)
  required and
  [ADR-0073](adr/0073-carry-the-household-copy-on-a-drive-the-holder-keeps.md)
  built. It reads as `WDC WD50NDZW-11BCSS0`, 4.5 TiB, one GPT partition,
  exFAT, labelled `HOUSEHOLD`, and held only a rehearsal.
  [ADR-0122](adr/0122-drop-the-household-copy.md) dropped the household copy
  on 2026-11-21. **Since 2026-11-24 it is the estate's offsite medium**
  ([ADR-0132](adr/0132-carry-the-offsite-copy-on-the-spare-drive.md)): the newest backup set of each kind, and no key. It is kept
  outside the house between visits, and still carries that rehearsal.
  Its cable is USB 3.0 Micro-B at the drive end, and stays with it.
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
