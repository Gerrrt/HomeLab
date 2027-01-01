# Runbook: Build `smaug`, the NAS on CasaBonita

**Target:** `smaug` — the ThinkServer TS150 of
[#413](https://github.com/Gerrrt/HomeLab/issues/413), CasaBonita (VLAN 40), at
`10.0.40.30`
**Time:** §0 is about half an hour and needs no drives. §1–§7 is about twenty
minutes once the drives are in hand.
**You will need:** a console on `smaug` — its web UI cannot run §2 or §6, and
SSH is off until §6.2 turns it on for the backup pull and nothing else —
`neo`'s web UI at `https://10.7.7.2/` and a yellow Cat6 lead for
§0.2b, the pfSense UI on `morpheus`, a shell on the monitoring host for §0.6,
and the two Exos X20 drives for §1 onward.

> **Status — 2026-09-19: the drives are in, the pool exists, the stack is
> deployed and the scrape is on.** The Exos pair landed on 2026-09-18, a day
> after the carrier's window lapsed, and §1–§6 were done that evening and the
> next morning. Both drives read **0 power-on hours in the FARM log** as well
> as in SMART, which is the reading that settles the listing's claim (§2).
> `erebor` is a mirror with encryption off by decision (§3); `erebor/media`
> and `erebor/apps` exist (§4); the share is `media` and its user is `bilbo`
> (§5); the stack ran from `/mnt/erebor/apps/stack` under TrueNAS's Docker
> until [ADR-0148](../adr/0148-converge-smaug-from-a-root-owned-checkout-on-the-pool.md)
> moved it to root's converge checkout, and **§6 as previously written could not run on this box** — it is rewritten
> below. `node_exporter` answered the three §6.1 checks from the monitoring
> host and the target in `targets/node.yaml` is live. Inside the container the
> render node is present and the process carries GID 107 — the two halves of
> ADR-0040's condition that a shell can check. **By the evening of 2026-09-19
> the transcode had passed, a television had played something, and the
> tripwire and port 15 were re-read** (§6.1, §7). **Both extended self-tests
> completed without error**, read at the console on 2026-09-20 at lifetime
> hours 25 and 26 (§7). **Every line of §7 is read, and
> [#413](https://github.com/Gerrrt/HomeLab/issues/413) closed on the last
> of them.** What this runbook leaves open is §8, and each item there has an
> issue of its own.
>
> **Status — 2026-09-16: §0 is the work that can be done before the drives
> land, and it is the whole of what is blocking.**
>
> The machine is built to the end of its install: TrueNAS 25.10.7 on the Intel
> DC S3520 in the optical bay, booting UEFI, `Configure SATA as [AHCI]`, on
> DHCP at `10.0.40.100`. Its spec is read off the machine rather than off a
> listing and recorded in [`hardware.md`](../hardware.md).
>
> **§0 is complete as of 2026-09-16.** BIOS flashed (§0.1), AMT found on its
> factory-default credential and disabled (§0.2), the switch port moved into
> CasaBonita untagged (§0.2b), the static set (§0.3), the reservation added
> (§0.4), and the rules created as four host- and port-scoped passes rather
> than three (§0.5) — `443,8096` from Hicks split into two rules, `9100` and
> `22` from `10.0.99.20`.
>
> **§0.2b is the one step here with no date of its own.** It was added after the
> fact by [#481](https://github.com/Gerrrt/HomeLab/issues/481), which is why it
> records a reading rather than a day's work.
>
> §0.6 verified from `morpheus` rather than from the UI: every pass sits above
> *Block access to CasaBonita* on its interface, Winterfell is still correctly
> refused on `443`, and the `igc0.40` tripwire matched **zero packets**.
>
> **No rule numbers are recorded here, and that is deliberate.** This block
> first carried them — 167–168 before 169 on `igc0.99`, 194–195 before 196 on
> `igc0.50`. Those are right for `pfctl -sr | grep -n` and wrong for
> `pfctl -sr -vv`, which on 2026-09-17 numbered the same four rules `@148`,
> `@149`, `@175` and `@176`. Both readings came off the live ruleset in one
> invocation: `-vv` numbers each ruleset from zero, `grep -n` counts output
> lines, and the two therefore disagree by however many `scrub` rules precede
> the filter set. **The command §0.6 needs is the one the numbers do not
> match**, because a tripwire check reads a counter and counters only come
> from `-vv`. So match on the rule descriptions, which do not depend on how
> the ruleset is being printed.
>
> What was left on 2026-09-16 was the drives. They landed two days later.

This builds what [ADR-0016](../adr/0016-open-casabonita-inward-and-keep-it-terminal-outward.md)
placed and [ADR-0040](../adr/0040-run-truenas-on-smaug-and-keep-the-media-stack-in-this-repository.md)
gave an operating system. Read both before deviating: the address, the rule
positions and the terminal-outward property are decided there, not here.

---

## §0 — Before the drives arrive

Every step here is independent of the drives. Doing it now is what turns
arrival day into §1–§7 rather than an evening.

### §0.1 — Flash the BIOS, or decide not to

> **Done 2026-09-16.** `S06KT03R` (2017-05-22) → **`S06KT81L` (2024-02-05)**,
> boot block `1.03` → `1.81`, by the DOS utility from a FreeDOS stick. `CSM`
> and `AHCI` were both re-checked afterwards and both survived; so did the
> machine type-model, the serial, the MAC and the clock. The embedded
> controller still reads `S06CT01A` — see [`hardware.md`](../hardware.md). The
> section below is kept for the next machine, and for the next time this one
> needs it.

`S06KT03R` dated **2017-05-22**, which predates the Spectre and Meltdown
microcode. Lenovo ships DOS, Windows and Linux update utilities for the TS150;
there is no network flash on this machine, because it has no BMC.

**If you flash it, flash it now** — the box is empty, and this is the cheapest
it will ever be. Two things to know:

- **The DOS utility needs `CSM` enabled**, and yours is disabled. Enable it to
  boot the update, then **put it back to disabled** before anything else.
- **A flash resets BIOS settings.** Afterwards, re-check `Configure SATA as
  [AHCI]` and `CSM [Disabled]`. A reset to RAID would put a controller between
  ZFS and the disks; a reset of CSM would leave a UEFI install unbootable.

Deciding *not* to flash is a legitimate answer for a box on a terminal segment
running no untrusted code. It is only a bad answer if taken by forgetting.

### §0.2 — Look at the Management Engine

The boot menu offers `<CTRL-P>` for the Management Engine setup screen. That
means this board carries **Intel AMT**: out-of-band management on its own
ports, running on the chipset, reachable when the OS is off.

`smaug` is about to live on the segment with the televisions, the consoles and
the streaming box. Enter `CTRL-P` and record what state AMT is in. If it is
provisioned, or sitting on a default credential, that is a finding and wants
its own issue — the precedent is
[ADR-0033](../adr/0033-keep-the-ilo-on-the-lab-segment.md), which kept
`Saruman`'s iLO and hardened it deliberately rather than leaving it as shipped.

There is also an `ME_DIS` header on the board if the answer turns out to be
"remove it entirely".

### §0.2b — Move its switch port to CasaBonita

> **Done, and the only step in §0 without a date.** Read off the switch on
> 2026-09-17: `smaug` is on **port 15 of `neo`**, whose PVID is **40**, untagged
> only, with `smaug`'s MAC learned on it in VLAN 40 and the link up at **1000M
> full** — the fastest thing answering on CasaBonita when it was read, which is
> what identifies the port. The move itself was never recorded. The map was last
> read on 2026-09-04 with port 15 still ImaginationLAN's and matching the
> documented map exactly, so it happened between that day and this one, and the
> install on 2026-09-16 is the obvious occasion — an inference, not a reading.
> The section below is kept for the next machine, and for the next time this one
> is re-cabled.
>
> **Port 15 was a fact about the MokerLink, not about `neo`.** The CRS326
> bought under [#444](https://github.com/Gerrrt/HomeLab/issues/444) replaced
> the MokerLink on 2026-11-05 and inherited both the name and `10.7.7.2`
> ([ADR-0041](../adr/0041-run-the-crs326-on-routeros-and-keep-neo-and-its-switch-lan.md)
> decision 2), but not the port numbering. `smaug`'s lead went to the CRS326
> port that took port 15's role in the map §1.1 of
> [`swap-the-switch.md`](records/swap-the-switch.md) captured: **`ether17`**, read from
> the switch's forwarding table on 2026-11-07 and recorded in
> [`network.md`](../network.md). Confirm it on the live switch before
> re-cabling rather than assuming either number.

In `neo`'s web UI at `https://10.7.7.2/`, add the port to CasaBonita's untagged
members in the bridge's VLAN table, take it out of ImaginationLAN's, and set its
**PVID to 40** on the bridge port. What you are making is a **Yellow access port, untagged VLAN 40
— no trunk, no tagged port**, the same shape
[`build-the-playground.md`](build-the-playground.md) asks for in Green on the
lab segment. The UI was plain HTTP on the MokerLink, by decision
([ADR-0018](../adr/0018-name-the-switch-and-leave-its-ui-on-plain-http.md));
on the CRS326 it is HTTPS only.

**Read both tables back after saving.** Membership and PVID are set in separate
places — they were on the MokerLink, and on RouterOS they are the bridge VLAN
table and the bridge port — and a port with the right membership and a stale
PVID is the failure below wearing a working port's clothes.

Not **port 1**, which is the trunk to `morpheus` on both switches, and not
**`ether2`**, the uplink to the MokerLink at U14 that `prometheus` and `oracle`
hang off ([`network.md`](../network.md)): repurposing it takes the monitoring
path down. (On the MokerLink that role was port 3.)

**Then re-patch it yellow.** CasaBonita is the yellow cable and ImaginationLAN
the green one
([ADR-0009](../adr/0009-colour-vlans-by-cable-not-by-trust.md)), so a port taken
from the lab segment still has a green cable in it. That ADR makes colour
evidence rather than decoration, and a green cable in a CasaBonita port is
exactly what destroys it.

**This comes before §0.3, and the order is not cosmetic.** §0.3 sets a static on
`10.0.40.0/24`, and TrueNAS applies it on a test-and-confirm timer: on a port
still carrying VLAN 30 that static loses contact the moment it is applied and
rolls itself back. If it somehow sticks, the result is worse — a machine on the
lab segment holding a media-segment address, which no inbound rule reaches, so
*"can I reach the NAS"* fails in a way **indistinguishable from a firewall
fault**. §0.5 warns about the mirror image of that, a rule appended where it
matches nothing and leaves the question passing for the wrong reason; this one
leaves it failing for the wrong reason, and sends you to the pfSense UI, where
the answer is not.

**It is lettered rather than renumbered, and it has to stay that way.**
Shifting §0.3 onward to make room would move §0.5, and **ADR-0016 and ADR-0040
both cite §0.5 by name** — ADRs are immutable (ADR-0001), so renumbering would
break the only pointer two settled decisions have at the rule table.

**Write the port number down**, which is what this section is for. §0.3 and
§0.4 hold the address twice because either alone is a single point of drift; a
port that nothing records is worse than either, because a successor re-cabling
this machine has nothing to re-cable it to. Only this machine's own port belongs
here — the full map is the wiki's `infrastructure/switching` page and stays
there, because
[ADR-0026](../adr/0026-check-the-documents-where-the-truth-is.md) keeps facts
where they are checked rather than copying them somewhere nothing checks them.

### §0.3 — Give it the static address

In the TrueNAS UI, **Network → Global Configuration**, set Nameserver 1 to
`10.0.40.1` and the gateway to `10.0.40.1` first: while DHCP is on, it is
what supplies the name server, and an empty field loses it with DHCP. Then,
in **Network → Interfaces**, edit the onboard NIC: remove DHCP and set
`10.0.40.30/24`.

`10.0.40.30` is below the DHCP range, which starts at `.100` — ADR-0016 chose
it for exactly that reason.

> TrueNAS applies network changes on a **test-and-confirm** timer: if you lose
> contact after applying, it rolls back on its own. That is a feature here,
> because you are changing the address you are connected on.
>
> **Done 2026-11-25**, late: the read-only audit of 2026-11-13 found `eno1`
> still on DHCP with no alias, holding `10.0.40.30` through the Kea
> reservation alone. The gateway was already static; Nameserver 1 was empty
> and DHCP was supplying `10.0.40.1`. Both were set, then DHCP was cleared
> from a Hicks workstation, and the change was tested and saved.
> `interface.query` read `eno1`, DHCP `False`, alias `10.0.40.30/24`, with
> no change pending; `resolv.conf` names `10.0.40.1`, and the host still
> resolved and reached `raw.githubusercontent.com`.

### §0.4 — Reserve it in Kea

On `morpheus`, **Services → DHCP Server → CasaBonita**, add a reservation
mapping the NIC's MAC to `10.0.40.30`.

The MAC is on the machine and in [`hardware.md`](../hardware.md) as an OUI,
`4c:cc:6a:xx:xx:xx` — this repository is public, so the full address lives on
the box and in the firewall, not here.

The static is set on the host and the reservation is set on the server, and
both are done because either alone is a single point of drift.

### §0.5 — Create the rules, in order and in position

**Position is the whole difficulty.** Every one sits above a deny that has been
in place since 2025; appended where new rules naturally land they would match
nothing, and *"can I reach the NAS"* would still pass for the wrong reason.
The first four were created on 2026-09-16. Navidrome's `4533` was created on
2026-09-22 as step 1 of §6.6, ahead of the service — its position is provable
without a listener, and its reach is §6.6 step 5. Audiobookshelf's `13378`
([ADR-0050](../adr/0050-add-audiobookshelf-to-the-media-tier-behind-a-fifth-hicks-pass.md),
which calls it the fifth; it is the seventh to exist) was created as step 1
of §6.5, which was done by 2026-09-29. `Allow SMB to smaug` on `445`, for workstations mounting the share
([ADR-0051](../adr/0051-let-hicks-workstations-mount-the-media-share-as-a-user-of-their-own.md)),
was created on 2026-09-23 in §5, after the user it serves. `Allow NFS from
Saruman to smaug` on `2049`, for the ISO store
([ADR-0072](../adr/0072-put-the-iso-store-on-smaug-over-nfs-to-saruman-alone.md)),
was created on 2026-10-01 in §5b, after the share it serves. It is the
first row here on ImaginationLAN. `golem`'s `2049` pass is ImaginationLAN's other one, and
[`build-the-backup-guest.md`](build-the-backup-guest.md) §4 keeps it.

| On interface | Protocol / source → destination | Description | Position |
| --- | --- | --- | --- |
| Hicks (50) | `tcp` `vlan50 net` → `10.0.40.30` port `443` | `Allow HTTPS to smaug` | **above** *Block access to CasaBonita* |
| Hicks (50) | `tcp` `vlan50 net` → `10.0.40.30` port `8096` | `Allow 8096 to smaug` | **above** *Block access to CasaBonita* |
| Hicks (50) | `tcp` `vlan50 net` → `10.0.40.30` port `4533` | `Allow 4533 to smaug` | **above** *Block access to CasaBonita* — §6.6 |
| Winterfell (99) | `tcp` `10.0.99.20` → `10.0.40.30` port `9100` | `Allow 9100 to smaug` | **above** *Block access to CasaBonita* |
| Winterfell (99) | `tcp` `10.0.99.20` → `10.0.40.30` port `22` | `Allow SSH to smaug` | **above** *Block access to CasaBonita* |
| Winterfell (99) | `tcp` `10.0.99.20` → `10.0.40.30` port `8096` | `Allow 8096 to smaug` | **above** *Block access to CasaBonita* — for the Jellyfin probe ([ADR-0240](../adr/0240-probe-jellyfin-from-prometheus-through-one-pass.md)), answered since 2026-12-31 |
| Hicks (50) | `tcp` `vlan50 net` → `10.0.40.30` port `13378` | `Allow 13378 to smaug` | **above** *Block access to CasaBonita* — §6.5 |
| Hicks (50) | `tcp` `vlan50 net` → `10.0.40.30` port `445` | `Allow SMB to smaug` | **above** *Block access to CasaBonita* — §5 |
| ImaginationLAN (30) | `tcp` `10.0.30.20` → `10.0.40.30` port `2049` | `Allow NFS from Saruman to smaug` | **above** *Block access to CasaBonita* on `igc0.30` — §5b |
| ImaginationLAN (30) | `tcp` `10.0.30.80` → `10.0.40.30` port `2049` | `Allow NFS from golem to smaug` | **above** *Block access to CasaBonita* on `igc0.30` — [`build-the-backup-guest.md`](build-the-backup-guest.md) §4 |
| Hicks (50) | `tcp` `vlan50 net` → `10.0.40.30` port `5800` | `Allow 5800 to smaug` | **above** *Block access to CasaBonita* — §6.11, created 2026-11-28 |
| Hicks (50) | `tcp` `10.0.50.90` (`desktop-02`) → `10.0.40.30` port `22` | as found on `morpheus`; this page does not have it | **above** *Block access to CasaBonita* — found by the audit of 2026-11-13, kept by the operator's decision of 2026-11-23 ([`network.md`](../network.md)) |

**The first four, of 2026-09-16, where [ADR-0016](../adr/0016-open-casabonita-inward-and-keep-it-terminal-outward.md)
wrote three.** The Hicks pass is one rule per port rather than one rule
carrying a port list — functionally identical, and worth the extra row because
the description is what §0.6 matches on and a description naming one port is
unambiguous about which rule answered. **Set these descriptions exactly**; they
are load-bearing in the next section, not decoration.

**The Hicks rule's ports differ from ADR-0016's table, and deliberately.** That
table says `22,8096`, which assumed a box administered over SSH — ADR-0016
decided Ubuntu Server. `smaug` runs TrueNAS, which is administered over HTTPS,
so the admin port is **443** and not 22.
[ADR-0040](../adr/0040-run-truenas-on-smaug-and-keep-the-media-stack-in-this-repository.md)
records the correction; it had originally claimed the rules were untouched by
the operating-system change, and the ports were the part of them that was not.

Port 22 stays on the Winterfell rule, which is `prometheus` pulling the
metadata backup, and on the host-scoped Hicks pass from `desktop-02`, where
`smaug` is administered by hand as `gerrrt`, key-only, since 2026-11-13. **TrueNAS ships SSH disabled**, so that rule was inert from
2026-09-16 until 2026-09-19, when **§6.2 switched the service on** — with the
pull built, bench-tested and its user created first, per
[ADR-0045](../adr/0045-pull-jellyfins-state-from-a-snapshot-over-ssh.md). Not
before, and not, until the `desktop-02` pass, for administration.

**The televisions need no rule at all.** They are on the same broadcast domain
and the firewall never sees the packets. That is the whole of what ADR-0008
bought by putting the server with its clients.

**The 13378 and 4533 rules are the exception to that, and the reason is who
listens.** Audiobookshelf's and Navidrome's clients are phones, and the phones
are on Hicks — so unlike Jellyfin their consumers are across a segment
boundary. [#140](https://github.com/Gerrrt/HomeLab/issues/140)
said no rule beyond the 50→40 one would be needed, on the assumption that
rule was a segment pass; it is a pair of port passes, and 13378 is in neither.
[#141](https://github.com/Gerrrt/HomeLab/issues/141) said the same of 4533,
for the same wrong reason. Each is a pass of its own rather than a port
added to `Allow 8096 to smaug`, for the reason the Hicks pair is split: the
description is what §0.6 matches on.

### §0.6 — Prove the rules did what you meant

**Do this from `morpheus` and from the monitoring host, not from the pfSense
UI.** An appended rule matches nothing while looking perfectly present in the
UI, and that is the failure this whole section exists to catch.

**First, position — the check the other three assume.** On `morpheus`:

```bash
pfctl -sr -vv \
  | grep -E 'on igc0\.(99|50) ' \
  | grep -E 'descr=(Allow .* to smaug|Block access to CasaBonita)'
```

Each pass must appear **above** the *Block access to CasaBonita* rule on its
own interface: `Allow 9100`/`Allow SSH`, and the Jellyfin probe's `Allow 8096`,
before the block on `igc0.99`, and
`Allow HTTPS`/`Allow 8096`/`Allow 4533` — and, once §6.5 and §5 have
created them, `Allow 13378` and `Allow SMB` — before it on `igc0.50`. **Read the order, not the
numbers.** `-vv` numbers each ruleset from zero rather than counting output
lines, so its `@` indices match neither `pfctl -sr | grep -n` nor anything
written down here — they are a printing artefact, and only the sequence is a
fact about the firewall.

From a Hicks workstation, the NAS's UI should answer:

```bash
curl -kIs https://10.0.40.30 | head -1
```

From the monitoring host, which is on Winterfell, `443` should **still be
refused** — the Winterfell rules are scoped to `10.0.99.20` and to ports
`9100`, `22` and `8096`, so a success here would mean one of them is wider than
it reads:

```bash
nc -z -w3 10.0.40.30 443 && echo "WRONG: 99 can reach 443" || echo "correct: blocked"
```

Once Navidrome is up (§6.6), `4533` is the same test on its own port —
refused from here, answered from Hicks:

```bash
nc -z -w3 10.0.40.30 4533 && echo "WRONG: 99 can reach 4533" || echo "correct: blocked"
```

And `445`, once §5 has created its pass. The SMB service answers on every
interface, so unlike `4533` a refusal here is the firewall's doing whether or
not anything is mounted:

```bash
nc -z -w3 10.0.40.30 445 && echo "WRONG: 99 can reach 445" || echo "correct: blocked"
```

`8096` is the one that should answer from here. Ask it the way the probe does. Expect `probe_success 1` and a status of 200:

```bash
docker exec blackbox-exporter wget -qO- \
  'http://localhost:9115/probe?target=http://10.0.40.30:8096/health&module=http_2xx_plain' \
  | grep -E '^probe_(success|http_status_code)'
```

Then read **the tripwire counter on `igc0.40`**
([#223](https://github.com/Gerrrt/HomeLab/issues/223)). It matches packets
*originating* on CasaBonita, and the return traffic for a session Hicks opened
is carried by state and never reaches the ruleset. **Its packet count must
still be zero.** The evaluation counter beside it climbs constantly and means
nothing — it is every packet the rule was tested against. If *packets* have
moved, something on 40 is initiating outward and that is a bigger finding than
anything in this runbook.

---

## §1 — Fit the drives

> **Done 2026-09-18.** Both trays, `SATA2` and `SATA3`, the bay fan left
> alone. **The power lead had four wires and no orange one**, so the pin-3
> trap below did not fire on this supply; both drives spun up and appeared in
> `lsblk` first time.
>
> **Corrected 2026-09-19: the trays are not on `SATA2` and `SATA3`.** Read
> with `lspci` and `readlink /sys/block/sd?` while triaging the faulted disk
> ([`replace-the-nas-disk.md`](replace-the-nas-disk.md)): both Exos sit
> behind a **Broadcom / LSI MegaRAID SAS-3 3008** at PCI `01:00.0`, the RAID
> card in the PCIe slot that no document had recorded, and the chipset's
> `ata1`–`ata5` read *SATA link down* at boot. The board's AHCI carries the
> boot SSD alone. The cabling instruction below is kept as written, because
> it is what was believed when the drives went in; what is actually cabled is
> in [`hardware.md`](../hardware.md)'s `smaug` entry, and the consequence —
> a controller between ZFS and its disks, and what that means for the swap —
> is in the disk runbook's step 4 and open list.
>
> **Re-cabled 2026-09-29, and now on the chipset.** At the disk swap
> ([ADR-0052](../adr/0052-cable-smaugs-pool-to-the-chipset-and-take-the-megaraid-out.md)),
> both trays went onto the chipset on two new plain SATA cables, the
> MegaRAID came out, and the pool imported there. The links read `ata1` and
> `ata2` at 6.0 Gbps for the Exos, `ata6` for the boot SSD, and `ata5` for
> the optical drive, which went back in the same day. `ata3` and `ata4` are
> free. Board connector labels were not read, so this names ports the way
> the kernel does. The instruction below still names `SATA2` and `SATA3`.
> That is kept as the record of what was believed. For a rebuild, cable any
> free chipset port and confirm the port with `dmesg`.

Power down, unplug, hold the power button five seconds, ground yourself.

Both 3.5" trays are already in the bays and empty. Screw a drive into each,
slide them home, and cable them to **`SATA2`** and **`SATA3`** — the boot disk
is on `SATA5`, inherited from the optical drive it replaced, and `SATA0`/`SATA1`
stay free.

**Do not disturb the bay fan on `AUX1_FAN`.** It is the airflow over these two
drives, and two 7200 rpm Exos under a scrub will want it.

**Look at the power lead before the case closes.** The Exos, like every
enterprise SATA drive since about 2016, reads **pin 3 of its power connector as
Power Disable**: a supply that puts 3.3 V on that pin holds the drive off, so it
never spins and never appears in `lsblk`. A desktop supply's SATA lead with
**five wires, one of them orange**, carries that 3.3 V; four wires and no orange
does not. If the orange wire is there, put Kapton tape over pin 3 on each
drive's power receptacle, or feed the bays through a Molex-to-SATA adapter,
which has no 3.3 V to offer. The boot disk booting proves nothing here — the
S3520 predates the feature and ignores the pin. A drive missing from §2's
`lsblk` is this before it is a cable or a port.

The connectors themselves are ordinary SATA, and it is worth saying because
the drive held PCB-up does not look like it: the wide receptacle is the 15-pin
power, the narrow one the 7-pin data, and the small four-pin block beside them
is Seagate's jumper header, which stays empty.

## §2 — Read the drives before trusting them

> **Done 2026-09-18.** `sda` was `ZVTBS4NL` and `sdb` was `ZVTBSDL3`, both
> `PASSED`, 0 reallocated, 0 pending, 0 power-on hours by SMART — and, the
> reading this section did not know to ask for, **0 power-on hours and 0
> spindle hours by `smartctl -l farm`** on both. Seagate's FARM log keeps an
> hours counter that a SMART reset does not touch, and it is what caught the
> used Exos drives sold as new through 2025; the `smartctl` on TrueNAS 25.10
> reads it. Run it, and treat SMART's zero as a claim until it agrees.
> `ZVTBSDL3` arrived carrying a Windows quick format — a 16 MB reserved
> partition and an NTFS volume labelled `New Volume` — with about 370 MB
> written and one short self-test at hour 0, which is a seller's bench check
> and nothing more; the pool creation wiped it. Extended tests started on
> both the same evening, at about 28 hours each, and **both completed without
> error** — read on 2026-09-20 at lifetime hours 25 (`sda`) and 26 (`sdb`),
> no LBA of first error on either. Full readings are in
> [`hardware.md`](../hardware.md).

From **option 8, Open Linux Shell**, at the console — **not over SSH**.
TrueNAS ships SSH disabled, and on the day this ran §0.5's port-22 pass was
inert. Enabling it here to save a walk to the machine would have widened this
host's attack surface for the sake of five commands; §6.2's backup pull was
the reason to turn it on, on 2026-09-19, and this was not it. The service
answered one key-only user, `frodo`, who can read a snapshot and nothing
else. Since 2026-11-13 it also answers the administrator `gerrrt` from
`desktop-02`, through the Hicks pass in [`network.md`](../network.md), and
both are key-only since 2026-11-24. This section still runs at the console:
it predates that account, and the console needs no pass.

```bash
lsblk
```

The two new 18 TB devices will be `/dev/sdb` and `/dev/sdc` or similar — the
S3520 is the 223.6 G one. Then, for each:

```bash
smartctl -a /dev/sdX
```

**The listing's "zero power-on hours" is a claim, not a fact**, and this is the
moment it becomes one or the other. Record for each drive:

- `Serial Number` — it goes in [`hardware.md`](../hardware.md)
- `Power_On_Hours` — against the claim
- `Reallocated_Sector_Ct` and `Current_Pending_Sector` — both should be 0
- `SMART overall-health self-assessment` — `PASSED`

> A drive with hours on it is not automatically bad, but it is not what was
> paid for. Decide before it is in a pool, not after.

Then start the baseline on both, because an 18 TB extended test is hours and
you want it running while you do the rest:

```bash
smartctl -t long /dev/sdb
smartctl -t long /dev/sdc
```

## §3 — Create the mirror

> **Done 2026-09-18.** Mirror of the two Exos, encryption unchecked, with the
> extended self-tests still running underneath it. `zpool status erebor` on
> 2026-09-19: `ONLINE`, one `mirror-0` of two members, 0 read, 0 write, 0
> checksum errors, no known data errors.

**Storage → Create Pool.**

| Setting | Value |
| --- | --- |
| Name | `erebor` |
| Layout | **Mirror** |
| Disks | the two Exos X20 |
| Encryption | **off** |

**Encryption is off by decision, not by default.** ADR-0008 ruled the library
replaceable and `erebor/apps` is watch history; encryption at rest is what the
sensitive tier gets, and nothing asks it of this one. Both key modes cost
something here: a key file auto-unlocks from a boot pool that lives on a used
SSD with reallocated sectors, and a passphrase leaves the pool locked after
every reboot on a box whose remote console was disabled on purpose (§0.2).
Either is a new secret with a handover obligation, guarding films. ZFS
encryption is per dataset, so a future dataset that holds something that
matters can be created encrypted on this plain pool; pool-level encryption
cannot be removed later without a rebuild. Saying no keeps the option.

**A mirror of two is one drive's capacity — 18 TB usable, not 36.** ADR-0016
chose availability, not capacity: a dead disk becomes a drive swap instead of a
re-acquisition weekend.

The boot disk is **not** part of this pool and must not be added to it. TrueNAS
keeps its boot pool separate by design, which is the arrangement the S3520 in
the optical bay exists for.

**The scrub is TrueNAS's default task, kept.** Creating the pool created it:
*Data Protection → Scrub Tasks*, `erebor`, Sundays at 00:00, threshold
**35 days**. The threshold means a Sunday run starts only when the last scrub
is at least 35 days old, so `erebor` is scrubbed about every five weeks, not
weekly. Read on 2026-11-24 with `midclt call pool.scrub.query`; the last
scrub before that finished on 2026-11-08. No Prometheus rule watches scrub
age, so a scrub that stops running shows only in TrueNAS's own alerts, the
gap [ADR-0133](../adr/0133-turn-truenas-connect-off-on-smaug.md) names.

## §4 — Datasets

> **Done 2026-09-18.** `erebor/media` on the **SMB** preset — case-insensitive
> with NFSv4 ACLs, which is what televisions and Windows clients expect and
> cannot be changed after creation — and `erebor/apps` on the **Apps** preset.
> The Add Dataset dialog calls these *Dataset Presets*; the record size and
> atime are under its advanced options.
>
> **The row that says "backed up" became true on 2026-09-20.** As deployed
> on 2026-09-19, Jellyfin's `/config` was a Docker named volume, and TrueNAS
> keeps named volumes on the pool it was given for Apps, in a dataset of its
> own — `erebor/ix-apps/docker`, not `erebor/apps`. So `erebor/apps` held the
> compose file and its `.env` (§6) and nothing Jellyfin writes
> ([#484](https://github.com/Gerrrt/HomeLab/issues/484)).
> [ADR-0045](../adr/0045-pull-jellyfins-state-from-a-snapshot-over-ssh.md)
> settled it: `/config` is a **bind mount** at
> `/mnt/erebor/apps/jellyfin/config` (§6 migrated the state that already
> existed), this dataset has the nightly snapshot task in §4.1, and the
> monitoring host pulled the newest snapshot's copy over the port-22 rule
> for the first time on 2026-09-20 — §6.2's Done block has the set.

**Storage → `erebor` → Add Dataset.** Two of them, and the split is the backup
decision made deliberately rather than drifted into.

| Dataset | Record size | atime | What it holds | Backed up |
| --- | --- | --- | --- | --- |
| `erebor/media` | `1M` | off | films, music (under `music/`, which Navidrome reads), the library | **no** |
| `erebor/apps` | default | off | the compose files, Jellyfin's `/config` and — from §6.5 and §6.6 — Audiobookshelf's `config/` and `metadata/` and Navidrome's `/data`, all as bind mounts | **yes** — §4.1 and §6.2 |

**Why the split.** ADR-0008 already ruled the library replaceable — its loss is
*"annoying rather than catastrophic"* — and backing up 18 TB of re-downloadable
files would contradict a decision already taken while spending the mirror's
capacity. But **the metadata is not replaceable**: watch history, resume
positions, accounts, and how the library is organised. Re-acquiring a series
does not restore which episode you were on, and that is measured in megabytes.

`1M` records on `erebor/media` because it holds large sequential files;
compression stays on and costs nothing on already-compressed media.

### §4.1 — Snapshot `erebor/apps` nightly

This is the quiesce for the backup, and the first entry in the snapshot
schedule ADR-0040's fourth decision said would be written down as it was
created. Jellyfin keeps its state in SQLite, and a copy of a live SQLite
database is a file that looks like a backup; the estate's other backups stop
the service to get a consistent one. Stopping Jellyfin from the monitoring
host would need the Docker socket here, which is root, for a user whose whole
design is that it reads one directory. A ZFS snapshot is atomic across the
dataset instead — the database, its write-ahead log and its shared-memory
file are frozen at one instant — and `scripts/backup-nas.sh` reads the newest
one through `.zfs/snapshot/`. Jellyfin never stops.

**Data Protection → Periodic Snapshot Tasks → Add**, and every setting below
is load-bearing for the script, not a preference:

| Setting | Value | Why the script depends on it |
| --- | --- | --- |
| Dataset | `erebor/apps` | The bind mount in §6 is a directory on it, not a child dataset, so this is enough |
| Recursive | **off** | One thing beneath it is a dataset, and the pull needs nothing in it. `erebor/apps/home` is `frodo`'s home directory — TrueNAS made it a child dataset when §6.2 step 1 created the user, at 21:53 on 2026-09-19 — and it holds that user's shell files and authorized key, nothing Jellyfin writes. `jellyfin/config` is a directory on `erebor/apps` itself, so a non-recursive snapshot freezes all of it. Recursive on would be harmless and buy nothing: the script reads one dataset's `.zfs/snapshot/`, and a child's snapshot is not visible there |
| Naming schema | `auto-%Y-%m-%d_%H-%M` | The default. The script accepts only names of this shape, and reads the snapshot's age out of the name — in this host's zone, which is why §6.2 records that zone |
| Schedule | daily, `03:00` | The pull runs weekly and fails if the newest snapshot is older than **two days**, twice the period; a daily task tolerates one missed night |
| Lifetime | 2 weeks | Local rollback history; the off-host copy is the backup |
| Allow Taking Empty Snapshots | **on** | Off, a night with no writes produces no snapshot and the pull fails for a reason that is not a fault |

Then record the host's timezone here from **System → General**, because the
snapshot names are in it and the monitoring host is in UTC: `NAS_SNAPSHOT_TZ`
in `scripts/backup-nas.sh` defaults to **`America/Los_Angeles`**, and if the
host is ever set to another zone, the override goes in
`/etc/default/homelab-timers` on the monitoring host.

Check it the next day, from the console shell: the newest name under
`/mnt/erebor/apps/.zfs/snapshot/` is this morning's. The directory is hidden
from `ls /mnt/erebor/apps` and reachable by path regardless; `snapdir` is
left at its default.

```bash
ls -1 /mnt/erebor/apps/.zfs/snapshot/
```

> **Done 2026-09-19, 23:00 PDT.** Created with every value in the table and
> run once by hand from the task's menu rather than waiting for 03:00, which
> produced `auto-2026-09-19_23-00` — the name the pull in §6.2 read minutes
> later. The host's zone is **`America/Los_Angeles`** (System → General;
> `date` on the box prints PDT while `/etc/timezone` says UTC, because
> TrueNAS keeps the zone in its own config, so read it from the UI and not
> from that file). §6.2 step 5's cross-check agreed to the second:
> `zfs get -Hp creation` on the snapshot and the script's parse of its name
> both gave `1789884000`. Recursive is off for the reason the table now
> states, not the one it used to.

### §4.2 — Snapshot `erebor/media` nightly

This is an undo, not a backup. The library stays unbacked-up (the table in
§4), but a deletion through the share was final until this task existed: the
share has no recycle bin, and a delete over SMB skips the Windows one. On
2026-11-29 a ripped album was lost that way within hours of the rip, while
being moved from `rips/music/` into `music/`, and the CD had to be ripped
again. A snapshot holds the deleted blocks for its lifetime, and an SMB client
cannot change or delete a snapshot, so this also undoes a workstation that
encrypts the library ([`security.md`](../security.md), the `445` residual).

**Data Protection → Periodic Snapshot Tasks → Add:**

| Setting | Value | Why |
| --- | --- | --- |
| Dataset | `erebor/media` | It has no child datasets |
| Recursive | off | Nothing beneath it to include |
| Naming schema | `auto-%Y-%m-%d_%H-%M` | The default. Nothing reads these names; the same schema as §4.1 keeps one shape on the box |
| Schedule | daily, `03:00` | The same hour as §4.1. A rip finished in the evening is held by the next morning |
| Lifetime | 2 weeks | Long enough to notice a missing album. A film deleted to free space frees it two weeks later, which the pool's headroom allows |
| Allow Taking Empty Snapshots | off | Nothing depends on a snapshot every night, and a night with no change needs none |

The same task from the root shell, which is how it was created:

```bash
midclt call pool.snapshottask.create '{"dataset":"erebor/media","recursive":false,"lifetime_value":2,"lifetime_unit":"WEEK","naming_schema":"auto-%Y-%m-%d_%H-%M","allow_empty":false,"enabled":true,"schedule":{"minute":"0","hour":"3","dom":"*","month":"*","dow":"*","begin":"00:00","end":"23:59"}}'
```

Take the first snapshot now rather than at 03:00, and list it. The
directory is hidden from `ls /mnt/erebor/media` and reachable by path:

```bash
zfs snapshot erebor/media@auto-$(date +%Y-%m-%d_%H-%M) && ls /mnt/erebor/media/.zfs/snapshot/
```

**To restore a deleted folder**, from the root shell. List the snapshots,
newest last, and pick the newest one taken before the delete:

```bash
ls /mnt/erebor/media/.zfs/snapshot/
```

Copy the folder out of that snapshot into the same place it was deleted
from. For an artist deleted from `music/`, with the snapshot name and the
artist's folder name filled in:

```bash
cp -a "/mnt/erebor/media/.zfs/snapshot/auto-2026-11-29_09-55/music/John Mayer" /mnt/erebor/media/music/
```

The path after the snapshot name is the folder's path under `/mnt/erebor/media/`.
Check it is back with `ls "/mnt/erebor/media/music/John Mayer"`.

**Do not restore through Windows' Previous Versions.** The share offers the
snapshots there, under **Properties → Previous Versions** on a folder in
`\\smaug\media\`, but copying a folder out of one hung File Explorer until
Windows killed it on 2026-11-29. Restore from the root shell.

> **Done 2026-11-29, 09:55 PST.** Created with the `midclt` call above, which
> sets every value in the table; the task is id 3. The first snapshot is
> `erebor/media@auto-2026-11-29_09-55`, taken by hand. A Hicks workstation's
> Previous Versions tab on `music` listed it, and copying a folder out of it
> hung File Explorer, which Windows then killed.

## §5 — The household share

> **Done 2026-09-18.** The share is **`media`**, reached as
> `\\10.0.40.30\media`, created from the dataset dialog's *Create SMB Share*
> box rather than from the Shares page — same result. The user is **`bilbo`**:
> SMB on, and TrueNAS access, shell, SSH and sudo all off, so the credential
> that lives on televisions can mount one share and do nothing else anywhere.
> It needed no ACL entry of its own: an SMB user joins `builtin_users` on
> creation, and the SMB preset's default ACL already grants that group
> Modify, so `bilbo` reads and writes. What the ACL was missing was
> **Jellyfin's** read path — the container reads the library as uid 65534,
> which is nobody's group and not `builtin_users` — so one entry was added:
> `everyone@`, Allow, Basic Read, Inherit. The list now has five entries, the
> four the preset wrote and that one.
>
> **No workstation could mount this share, and that was found by trying**
> on 2026-09-19. The Hicks rules from §0.5 passed `443` and `8096` to
> `smaug`, and later `4533`, but not SMB's `445`. Getting a film onto the
> library meant the console shell, `mkdir` and `curl` under
> `/mnt/erebor/media/`, which is how the test clip in §6.1 arrived.
> [ADR-0051](../adr/0051-let-hicks-workstations-mount-the-media-share-as-a-user-of-their-own.md)
> decides the answer ([#523](https://github.com/Gerrrt/HomeLab/issues/523)):
> a Hicks pass on `445`, and a second SMB user so the workstations' password
> is not the televisions'. The steps are below, under *Workstations*.
> **Done 2026-09-23.** `samwise` exists, and a Windows PC on Hicks mounted
> `\\10.0.40.30\media` as `samwise`. `Allow SMB to smaug` was read from
> `morpheus` with `pfctl -sr -vv`, which printed `https`, `8096`, `4533`,
> `microsoft-ds` and then *Block access to CasaBonita*, in that order, on
> `igc0.50`. The rule had matched 463 packets from the mount. The monitoring
> host is still refused on `445`, and the #223 tripwire on `igc0.40` still
> reads 0 packets. It is the sixth pass that exists, so Audiobookshelf's
> `13378` will be the seventh.
>
> **Since 2026-11-25 `bilbo` reads and no longer writes.** *Make `bilbo`
> read-only* below replaced the `builtin_users` entry with one for `samwise`.

**Shares → Windows (SMB) → Add**, pointed at `erebor/media`.

Create a dedicated TrueNAS user for it rather than sharing the admin account.
The admin credential is the one that guards everything on this box, and an SMB
share is mounted by televisions.

### Workstations: a second user, then the `445` pass

[ADR-0051](../adr/0051-let-hicks-workstations-mount-the-media-share-as-a-user-of-their-own.md).
Do the user first, so the rule never opens onto a share nobody can log into.
Have a Hicks workstation and a shell on `morpheus` ready.

1. **The user.** **Credentials → Users → Add**: `samwise`, with SMB on and
   TrueNAS access, shell, SSH and sudo all off, the same shape as `bilbo`. It
   joins `builtin_users` on creation, and the share's preset ACL grants that
   group Modify. *Make `bilbo` read-only* below replaces that grant with one
   to `samwise` by name. On a rebuild, do its steps 1–3, the ACL change,
   right after this step. Its tests wait for what they test, as that section
   says. Its
   password is typed on workstations only; it never goes into a television.
   Do not reuse `bilbo`'s.

2. **SMB1 is off.** **System → Services → SMB → Edit**: *Enable SMB1 support*
   must be clear. Every client here speaks SMB 2 or 3, and `445` is the only
   port the rule opens.

3. **The rule**, in the pfSense UI on **Hicks (50)**: pass, `tcp`, source
   `vlan50 net`, destination `10.0.40.30` port `445`, description exactly
   `Allow SMB to smaug`, placed **above** *Block access to CasaBonita*. Then
   read its position from `morpheus` with §0.6's `pfctl` command, not from
   the UI. `Allow SMB` must print before the block on `igc0.50`.

4. **Mount it from a Hicks workstation**, by address. Discovery does not
   cross segments. On macOS, **Finder → Go → Connect to Server** with
   `smb://10.0.40.30/media`; on Windows, `\\10.0.40.30\media`. Log in as
   `samwise`, copy a small file in, then delete it. Both must succeed.

5. **The monitoring host is still refused**, with §0.6's `nc` check on `445`,
   and the `igc0.40` tripwire's packet count is still zero.

6. **Record it here**, in the note at the top of this section: the date, the
   rule's position as `pfctl` printed it, and the mount. Then update the pass
   counts in `network.md`, `security.md` and `stacks/media/README.md` from
   *specified* to *created*, in one commit, the way `4533` was.

### Make `bilbo` read-only

[ADR-0134](../adr/0134-make-the-televisions-smb-user-read-only-on-the-media-share.md).
The televisions' credential reads the library and writes nothing; write is
granted to `samwise` by name. Have a Hicks workstation, and a television or
any machine that can mount the share as `bilbo`.

Steps 4–6 test the change. On a running host, run them now. On a rebuild,
each waits for what it depends on:

- Step 4 needs a mount as `bilbo`. A device on CasaBonita can do it at once.
  A Hicks workstation needs the `445` pass from *Workstations* step 3.
- Step 5 needs that pass.
- Step 6 needs Jellyfin, which §6 brings up.

Run each when its dependency exists. A test that fails before then has failed
on the order of the steps, not on the ACL.

1. **Read the ACL first.** **Datasets → `erebor/media` → Permissions → Edit**.
   It should list the five entries §5's note records: `owner@`, `group@`,
   `builtin_users` Modify, `builtin_administrators` Full Control, and
   `everyone@` Basic Read with inheritance. If it does not, stop and record
   what it does list.
2. **Change two entries.** Add a **User** entry for `samwise`: Allow, Basic
   **Modify**, flags Basic **Inherit**. Then delete the `builtin_users` entry.
   Leave `everyone@` exactly as it is; it is `bilbo`'s read and Jellyfin's.
3. **Apply it recursively.** Tick *Apply permissions recursively* and save,
   so every file already in the library carries the new entries and not the
   old inherited ones.
4. **`bilbo` is refused a write and still reads.** Mount
   `\\10.0.40.30\media` as `bilbo`, open a file, then try to copy a small
   file in. The open succeeds and the copy is refused.
5. **`samwise` writes and deletes.** From the Hicks workstation, mount as
   `samwise`, copy the same small file in, then delete it. Both succeed.
6. **Jellyfin still plays**, on a television, a title that was in the
   library before step 3.
7. **Record it here**: the date, the ACL as it now reads, and the three
   results. Then change §5's note and `security.md`'s `445` paragraph from
   *decided* to *done*, in one commit.

> **Done 2026-11-25**, through the API rather than the UI, from a session on
> the box: `filesystem.setacl` on `/mnt/erebor/media`, recursive, without
> traversing into other datasets. Step 1 read the five entries it names. The
> ACL now reads `owner@` Full Control, `group@` Modify, `samwise` (uid
> `3002`) Modify, `builtin_administrators` Full Control and `everyone@` Basic
> Read, all Inherit, and a file in `movies/` carries the same five. Step 4,
> from a Hicks workstation as `bilbo`: reading `movies/BigBuckBunny.mp4`
> succeeded and the write was refused, *Access to the path … is denied*.
> Step 5, as `samwise`: the write and the delete both succeeded. Step 6:
> Jellyfin played, on a television, a title that was in the library before.

## §5b — The ISO store, for `Saruman`

[ADR-0072](../adr/0072-put-the-iso-store-on-smaug-over-nfs-to-saruman-alone.md),
[#446](https://github.com/Gerrrt/HomeLab/issues/446). An NFSv4 export of
`erebor/iso` to the hypervisor alone, for the installer ISOs that Packer
([#440](https://github.com/Gerrrt/HomeLab/issues/440)) builds templates from.
This follows [`build-the-backup-guest.md`](build-the-backup-guest.md) §3–§5,
which builds the same shape for `golem`. Where a step is the same, this points
there. Have the TrueNAS UI and console shell, the pfSense UI, a shell on
`morpheus`, and a root shell on `Saruman` ready.

> **Done 2026-10-01.** The dataset was created through the TrueNAS API
> rather than the UI: `erebor/iso`, lz4, atime off, dedup off, POSIX ACLs,
> a 500 GiB quota, no snapshot task. Record size reads `1M`.
> `pippin` is uid `3003`, gid `3002`. The share admits `10.0.30.110` alone,
> with maproot `pippin`/`pippin`. (`Saruman` moved to `10.0.30.20` on
> 2026-11-07, and the share and the rule moved with it:
> [`build-the-playground.md`](build-the-playground.md) §3.)
>
> `Allow NFS from Saruman to smaug` was read from `morpheus` with
> `pfctl -sr -vv`. On `igc0.30` it printed directly above *Block access to
> CasaBonita*, after the DHCP passes, `Saruman`'s two Alloy passes to
> `10.0.99.20`, the three pfSense management blocks, and the Degens and
> Skids blocks. `golem`'s pass does not exist yet, so this is the only `2049`
> pass on that interface.
>
> On `Saruman`, `df` showed `10.0.40.30:/mnt/erebor/iso` at `500G`, the quota
> and not the pool. `pvesm status` showed `smaug-iso` as an active `dir`
> storage of 524,288,000 KiB. An upload through the web UI,
> `virtio-win-0.1.302.iso` (877,373,440 bytes), landed in
> `/mnt/erebor/iso/template/iso/` owned by `3003:3002`, which is `pippin`,
> not root. lz4 holds it in about 330 MiB on disk. It is the VirtIO driver
> disc #440's Windows builds will need, so it stays.
>
> `alexander`, on VLAN 30 and not `Saruman`, is refused on `2049`: the
> connection timed out, which is the block dropping it. So is the
> monitoring host. The `igc0.40` tripwire reads **0 packets** after 260,980 evaluations.
>
> One thing found on the way: the `apt install` in step 6 also finished an
> `alloy` upgrade that an earlier run had left half-configured, and dpkg
> asked about `/etc/default/alloy`. Keep the installed version (`N`). That
> file is `scripts/deploy-agent.sh`'s, and the package's version would
> blank `Saruman`'s push endpoints.

| | |
| --- | --- |
| Dataset | `erebor/iso`: not snapshotted, not backed up, 500 GiB quota |
| Export | NFSv4, to `10.0.30.20` alone, maproot `pippin` |
| Rule | ImaginationLAN (30): `10.0.30.20 → 10.0.40.30:2049/tcp`, `Allow NFS from Saruman to smaug` |
| On `Saruman` | `fstab` mount at `/mnt/smaug-iso`, Proxmox `dir` storage `smaug-iso`, content `iso`, `is_mountpoint` |

1. **The dataset.** It exists (above). Finish it from the console shell, and
   confirm the rest:

   ```bash
   zfs set recordsize=1M erebor/iso && zfs get -H -o property,value recordsize,atime,compression,quota erebor/iso
   ```

   `1M`, `off`, `lz4`, `500G`. **Do not add it to a snapshot task**, and do
   not let §4.1's task become recursive: ISOs are replaceable, and holding
   deleted ones in snapshots would make the quota lie.

2. **The user.** **Credentials → Users → Add**: `pippin`, with SMB, TrueNAS
   access, shell, SSH and sudo all **off**, and *Create Home Directory*
   clear. It owns one directory and logs in nowhere. Then, on the console:

   ```bash
   chown pippin:pippin /mnt/erebor/iso && chmod 755 /mnt/erebor/iso && ls -ld /mnt/erebor/iso
   ```

3. **The service.** If `golem`'s share does not exist yet, this is the step
   that turns NFS on. **System → Services → NFS → Edit**: **Enable NFSv4**
   on, NFSv3 ownership model for NFSv4 off. Save, then start it and set it to
   start automatically. If `golem`'s share already exists, the service is
   already in this state. Read it and change nothing.

4. **The share.** **Shares → Unix (NFS) Shares → Add**:

   | | |
   | --- | --- |
   | Path | `/mnt/erebor/iso` |
   | Description | `ISO store for Saruman (ADR-0072)` |
   | Authorized hosts | `10.0.30.20` |
   | Maproot User / Group | `pippin` / `pippin` |
   | Mapall | empty |

   **Maproot to `pippin`, not to `root` and not to `nobody`**, for the reason
   `build-the-backup-guest.md` §3 gives for `backup`. Proxmox uploads as root,
   and a squash to `nobody` refuses the write.

5. **The rule**, in the pfSense UI on **ImaginationLAN (30)**: pass, `tcp`,
   source `10.0.30.20`, destination `10.0.40.30` port `2049`, description
   exactly **`Allow NFS from Saruman to smaug`**. Place it **directly above**
   the first block on that interface whose destination covers
   `10.0.40.0/24`. `build-the-backup-guest.md` §4 finds that block and names
   it in `network.md`. If `golem`'s pass exists, put this one beside it.
   Then read the order from `morpheus`, not the UI:

   ```bash
   pfctl -sr -vv | grep -E 'on igc0\.30 '
   ```

   `Allow NFS from Saruman to smaug` must print before that block. Read the
   order, not the `@` numbers (§0.6).

6. **The mount, on `Saruman`.** The mountpoint gets `golem`'s guard: it is
   made immutable while empty, so an unmounted share leaves nothing for
   Proxmox to write into:

   ```bash
   apt install -y nfs-common && mkdir -p /mnt/smaug-iso && chattr +i /mnt/smaug-iso
   ```

   ```bash
   echo "10.0.40.30:/mnt/erebor/iso /mnt/smaug-iso nfs4 rw,hard,noatime,_netdev,nofail 0 0" >> /etc/fstab && systemctl daemon-reload && mount /mnt/smaug-iso && df -h /mnt/smaug-iso
   ```

   `df` must show `10.0.40.30:/mnt/erebor/iso` at `500G`, the quota and not
   the pool's free space. Then the storage, as `dir` and not `nfs`. The
   reason is ADR-0072's decision 5: Proxmox's NFS type checks the portmapper
   on `111` first, and this rule does not open it.

   ```bash
   pvesm add dir smaug-iso --path /mnt/smaug-iso --content iso --is_mountpoint yes && pvesm status --storage smaug-iso
   ```

   `active`. Proxmox creates `template/iso/` under the mount on first use.
   Upload one small ISO through the web UI to `smaug-iso`. On `smaug`'s
   console, `ls -ln /mnt/erebor/iso/template/iso/` must show it owned by
   `pippin`'s uid, not by `0`.

7. **The scope.** From `alexander`, which is on VLAN 30 and is not `Saruman`,
   the port must be refused. That proves the rule is scoped to one address,
   not to the segment:

   ```bash
   nc -z -w 3 10.0.40.30 2049 && echo "2049 OPEN - wrong" || echo "2049 refused - correct"
   ```

   From the monitoring host, the same command must also print *refused*. Then
   check that the `igc0.40` tripwire's packet count is still zero (§0.6).

8. **Record it here**, in a note at the top of this section: the date, the
   rule's position as `pfctl` printed it, the upload's owner, and the
   refusal. Then move the rule from *specified* to *created* in this file's
   §0.5 table, `network.md`, `security.md` and `stacks/media/README.md`, in
   one commit. That commit is what finishes #446.

## §6 — The stack, and the scrape

Deploy the stack from the repository, per
[ADR-0040](../adr/0040-run-truenas-on-smaug-and-keep-the-media-stack-in-this-repository.md):
a compose file this repository owns, run under TrueNAS's app runtime, **not** a
catalogue app. That is what keeps Dependabot, the digest pins and
`make validate` reaching it.

> **Done 2026-09-19, and not the way this section said.** It read
> `make up STACK=media` until then. That target renders config first, the
> render decrypts `secrets/<stack>.sops.yaml`, and this stack has no secrets
> file because it needs no secrets — so the render dies on the missing file,
> on a box that ships neither `make` nor `sops` in any case. What `make up`
> does underneath is `docker compose up`, and that is what runs here. The
> steps below are what was done.

**First, give Apps a pool.** Docker does not exist on TrueNAS until it has
one: **Apps → Configuration → Choose Pool → `erebor`**, and wait for Apps to
report running. That creates `erebor/ix-apps`, where Docker's images and named
volumes live from then on.

**Then clone the checkout the stack runs from.** Every file the stack is, and
every script later sections run as root from cron, comes from one checkout
of root's at `/mnt/erebor/apps/converge/HomeLab`. It converges on `main`
hourly, behind the same signature and CI gates as the other hosts
([ADR-0148](../adr/0148-converge-smaug-from-a-root-owned-checkout-on-the-pool.md)).
Do steps 1–3 of
[`converge-the-host.md`](converge-the-host.md#on-smaug) §On smaug now: the
clone, the signing key and report-only. Steps 4 and 5, the hourly job and the
first deploy, come where this section brings the stack up, below. Steps 6
and 7 are for a host that ran from `/mnt/erebor/apps/stack`, and a fresh
build skips them.

The stack directory is `stacks/media` in that checkout. Its `.env` is a copy
of `.env.example`, written by the deploy, because every value in it is a plain
host fact. Root owns the checkout, and it lives outside `gerrrt`'s home, so
`gerrrt` cannot edit what root runs
([ADR-0138](../adr/0138-keep-gerrrt-as-smaugs-administrator-account.md)).

**Then create the directory Jellyfin's state lives in.** `.env` names it as
`JELLYFIN_CONFIG_PATH`, and it is a bind mount on this dataset rather than a
named volume, for the reason §4's status block gives. A bind mount does not
inherit the image's world-writable `/config` the way a fresh volume does, and
Jellyfin runs as `65534`, so the directory has to exist and be owned before
the first `up`:

```bash
mkdir -p /mnt/erebor/apps/jellyfin/config \
  && chown 65534:65534 /mnt/erebor/apps/jellyfin/config \
  && chmod 755 /mnt/erebor/apps/jellyfin/config
```

**Navidrome's the same way**, as `NAVIDROME_DATA_PATH` — and the music
directory it reads, `MUSIC_PATH`, which is created rather than left for Docker
to make as root on first `up`. The library's own ACL (§5's `everyone@` Basic
Read, inherited) is what lets uid 65534 read what lands in it:

```bash
mkdir -p /mnt/erebor/apps/navidrome/data /mnt/erebor/media/music \
  && chown 65534:65534 /mnt/erebor/apps/navidrome/data \
  && chmod 755 /mnt/erebor/apps/navidrome/data
```

> **Migrating the state that already exists.** The stack ran from 2026-09-19
> with `/config` as a named volume, so on this host the directory above is
> not empty on first use — it is filled from the volume, with Jellyfin
> stopped, before the compose file that names it is applied. As root, from
> the stack directory:
>
> ```bash
> docker compose stop jellyfin \
>   && src="$(docker volume inspect media_jellyfin-config --format '{{.Mountpoint}}')" \
>   && cp -a "$src/." /mnt/erebor/apps/jellyfin/config/ \
>   && chown -R 65534:65534 /mnt/erebor/apps/jellyfin/config
> ```
>
> The mountpoint is asked for rather than written down, because where TrueNAS
> keeps its volumes is its business. Then re-fetch the two files (§6's
> `smaug-fetch.sh` block as it was then), `docker compose up -d`, and prove the state came across
> before anything is removed: the users and the watch history are there in
> the web UI, and `docker exec media-jellyfin ls /config/data` lists
> `jellyfin.db`. Only then remove the orphan — compose will warn about it on
> every `up` until you do, and that warning is the reminder, not a fault:
>
> ```bash
> docker volume rm media_jellyfin-config
> ```
>
> **Done by 2026-11-26.** The day it was done went unrecorded. On 2026-11-26
> `docker volume ls` on smaug listed only `media_jellyfin-cache`, which is the
> transcode cache the compose file declares. `media_jellyfin-config` was gone,
> and `/mnt/erebor/apps/jellyfin/config` holds the state.

Confirm `RENDER_GID` still matches what this host reports. It is hard-coded
in `.env.example`, and `107 render` was re-read on 2026-09-19:

```bash
stat -c '%g %G' /dev/dri/renderD128
```

Then bring the stack up by doing steps 4 and 5 of
[`converge-the-host.md`](converge-the-host.md#on-smaug) §On smaug: the
hourly job, then the first deploy. That deploy is
[`scripts/smaug-up.sh`](../../scripts/smaug-up.sh), run by `converge.sh`, and
it ends in `docker compose up -d`. Check what it started:

```bash
cd /mnt/erebor/apps/converge/HomeLab/stacks/media && docker compose ps
```

Jellyfin binds `8096` and reads `erebor/media`. Navidrome binds `4533` and
reads `erebor/media/music`. `node-exporter` binds `9100` and is the whole of
how this host is monitored — see §6.1. Jellyfin's and Navidrome's state are
the bind mounts above, on `erebor/apps`, which is what §4.1 snapshots and
§6.2 pulls; Jellyfin's cache is a named volume on `erebor/ix-apps` and
Navidrome's is a tmpfs, and neither is backed up by anything, by decision.

**Create Navidrome's admin immediately after the first `up`, from this
shell.** Until one exists, the first visitor to `:4533` is offered the form
that creates it — every console on this segment and every workstation on
Hicks. Doing it here closes that route (the web form answers `403` once an
admin exists) and keeps the password out of every environment variable, which
is why this stack still has no secrets file. `-it` because it prompts twice:

```bash
docker exec -it media-navidrome navidrome user create --admin -u <name> -n
```

**Updating the stack is merging to `main`.** The hourly converge deploys a
merge that verifies and passed CI, a Dependabot bump included, once the
four-hour [code hold](converge-the-host.md#when-code-is-held) ends
([ADR-0148](../adr/0148-converge-smaug-from-a-root-owned-checkout-on-the-pool.md)).
To converge now rather than at the next run, as root (this waits out the hold
too; that section has the command that ends it):

```bash
bash /mnt/erebor/apps/converge/HomeLab/scripts/smaug-converge.sh; tail -n 15 /mnt/erebor/apps/converge/last-run.log
```

### §6.1 — Turn the scrape on, and prove it before you do

The `node-exporter` service comes up with the stack. Nothing was scraping it
until now: [#256](https://github.com/Gerrrt/HomeLab/issues/256) wrote the `node`
job and `prometheus/targets/node.yaml` with **the target commented out**,
because a scrape aimed at a port with nothing behind it means `up == 0` and
`InstanceDown` paging `urgent` every four hours until the drives arrive —
[ADR-0017](../adr/0017-buy-ifrit-for-iops-and-keep-the-range-disposable.md)'s refusal.

From the monitoring host, which can reach `9100`, `22` once §6.2 has run,
`8096` for the Jellyfin probe (§0.5), and nothing else on this segment:

```bash
curl -s http://10.0.40.30:9100/metrics | grep -c '^node_filesystem_avail_bytes'
```

**It must be greater than zero, and it must count `erebor`.** A wrong
`--path.rootfs` produces a container's filesystems, or none, while `up` still
reads 1 and the target shows green — so a zero here means every disk rule on
this host is blind and nothing else will tell you.

Then restore the `smaug` target in
`stacks/observability/prometheus/targets/node.yaml` (five lines, the
`10.0.40.30:9100` block; on a rebuild, comment it out while the host is down
and restore it after the check above) and commit. That directory is a bind mount, so Prometheus re-reads it within five
minutes: no restart, no deploy, no `--force-recreate`.

> **Done 2026-09-19.** From the monitoring host: `9100` open, `443` and
> `8096` refused, `node_uname_info` and `node_boot_time_seconds` present,
> **36** `node_filesystem_avail_bytes` series including `erebor`,
> `erebor/media` and `erebor/apps`, and **0** `node_network_*` series. The
> target was uncommented the same morning. Inside the container:
> `renderD128` listed as `root 107` and `id` read
> `uid=65534(nobody) gid=65534(nogroup) groups=65534(nogroup),107` — both
> halves of the check below that a shell can make. **The transcode passed
> the same day**, read off the ffmpeg command line Jellyfin logged rather
> than off the dashboard, which hides the answer behind a hover: libva
> opened the `iHD` driver, the input was decoded with `-hwaccel vaapi`,
> scaled on the GPU with `scale_vaapi`, and encoded by **`h264_qsv`** —
> 300 frames of 1080p to 540p in 0.76 s, about five times real time, on a
> 10-second Big Buck Bunny clip played at a forced 480p. **ADR-0040's
> reopen condition is closed and decision 2 stands.** The log is
> `/config/log/FFmpeg.Transcode-*.log` inside the container; `docker top
> media-jellyfin` shows the same line while a stream is running.

Expect **no** `node_network_*` series from this host. Those collectors are
disabled on purpose, because a bridged container reads its own veth and would
chart it as this NAS's throughput; `stacks/media/compose.yaml` carries the
measurement.

> **The check ADR-0040 named as its reopen condition belongs here, and it has
> to run *inside* the container.** The host half is already settled —
> `Active Video: IGD` on an E3-1225 v6, and render node `107 render` read off
> this machine on 2026-09-16. Running `ls -l /dev/dri` on the host re-confirms
> the half that was never in doubt and says nothing about the condition, which
> is whether the device reaches a container:
>
> ```bash
> docker exec media-jellyfin ls -l /dev/dri
> ```
>
> The node has to be present **and** the container's supplementary groups have
> to include the render GID — which is what `group_add` in the compose file is
> there to do, and the thing most likely to be silently wrong:
>
> ```bash
> docker exec media-jellyfin id
> ```
>
> Then check that Jellyfin's playback settings offer **QSV** hardware
> transcoding, and transcode something with it. A device node a container can
> list and a device node it can *use* are still different claims.
>
> If it does not pass, decision 2 of ADR-0040 reopens: catalogue apps that
> manage the passthrough, or the media stack moves off this host. **Check it
> before the library exists**, because moving a populated library is a weekend.

### §6.2 — Turn the backup pull on

This is the step §0.5 deferred: the port-22 pass has existed since
2026-09-16 and matched nothing, because TrueNAS ships SSH disabled and
nothing was built to use it. [ADR-0045](../adr/0045-pull-jellyfins-state-from-a-snapshot-over-ssh.md)
is the decision and `scripts/backup-nas.sh` is the mechanism: the monitoring
host logs in as one unprivileged user, reads Jellyfin's `/config` out of the
newest snapshot §4.1 takes, and encrypts it on arrival. Every step of the
script was bench-tested against a directory on `oracle` over real ssh before
this section was written; **none of it has touched this host**, which is
what the checklist below is for. Do the steps in order — the proof in step 5
is what makes step 7 safe.

1. **Create the user.** Credentials → Users → Add: name **`frodo`**, a
   full name that says what it is for, **Disable Password** on, SMB off,
   no sudo, no auxiliary groups, shell **zsh** (the default for a user with
   shell access; the script's commands are written to behave the same under
   zsh and bash). Paste the monitoring host's jobs key —
   `/home/robo/.ssh/id_ed25519_jobs.pub`, the key that already reaches
   `morpheus` and `oracle`
   ([ADR-0152](../adr/0152-give-prometheuss-jobs-a-key-of-their-own.md)) —
   into **Authorized Keys**, as `from="10.0.99.20" ssh-ed25519 ...`. If the form will not store a key
   against the default home directory, give the user one at
   `/mnt/erebor/apps/home/frodo` — on the dataset the user already needs to
   read — and record that here. **Done 2026-09-19:** the form did need a
   home, and it is there. One thing *was* created for it: TrueNAS made
   `erebor/apps/home` a **child dataset** rather than a directory, which is
   why §4.1's snapshot task is non-recursive on purpose and not by accident —
   the pull needs nothing under it, and a recursive task would only be
   snapshotting an authorized key.

2. **Give the user read on the dataset, and nothing else.** From the console
   shell, read what the Apps preset set on the dataset root before changing
   it, and record both lines here the way §5 recorded `bilbo`'s. Navidrome's
   `navidrome/data` joined later and inherits the entry; §6.6 step 6 proves it:

   ```bash
   zfs get -H acltype,aclmode erebor/apps \
     && stat -c '%U:%G %a %n' /mnt/erebor/apps /mnt/erebor/apps/jellyfin /mnt/erebor/apps/jellyfin/config
   ```

   Then Datasets → `erebor/apps` → Permissions → Edit, add one entry — Who
   **User** `frodo`, permissions **Read** (the basic set: read and traverse),
   flags **Inherit** — and apply it recursively so the files Jellyfin has
   already written carry it. Jellyfin creates files at `0644` in directories
   at `0755`, so in practice `frodo` needs traverse on the two directories
   above `config` and nothing more; the entry is the smallest thing that
   grants it and survives a file Jellyfin one day writes tighter.

3. **Turn SSH on.** System → Services → SSH: **Start Automatically** on,
   then Configure — *Log in as Root with Password* **off**, *Allow Password
   Authentication* **off**, *Allow TCP Port Forwarding* **off** — and start
   it. The firewall scopes port 22 to `10.0.99.20` (`frodo`'s pull) and to
   `desktop-02` on Hicks (the administrator `gerrrt`, since 2026-11-13); this
   is the service behind those two rules and nothing else may reach it.

4. **Record the host key on the monitoring host.** `BatchMode` needs
   something to check against, so connect once by hand and accept the
   fingerprint **after** comparing it with what this host prints from its
   console shell — `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`. A
   reinstall of TrueNAS changes this key and the job then fails until this
   step is repeated; that is the correct behaviour.

   ```bash
   ssh frodo@10.0.40.30 true
   ```

5. **Prove the read, as the user, against a snapshot.** This is the same
   `tar` the job runs, thrown away, and its exit status is the whole
   result: `0` means every file under the path is readable by `frodo`;
   `2` names the file that is not, and the fallback in ADR-0045 decision 4
   is the remedy rather than a wider grant here. `<newest>` is the last name
   `ls` printed in §4.1.

   ```bash
   ssh frodo@10.0.40.30 "tar -cf /dev/null --numeric-owner -C '/mnt/erebor/apps/.zfs/snapshot/<newest>/jellyfin/config' . && echo readable"
   ```

   Cross-check the name against the pool's own clock once, so the zone in
   §4.1 is known to be right: from the console shell,
   `zfs get -Hp creation erebor/apps@<newest>` is an epoch, and the script's
   reading of the same name is `TZ=America/Los_Angeles date -d '<date> <time>' +%s`
   on the monitoring host. They agree to the minute or the zone is wrong.

6. **The first run, by hand, on the monitoring host**, from the deployment
   checkout — and watch it: it prints the snapshot it chose, the size, the
   verification line with `./data/jellyfin.db present`, and the set it
   wrote. Then list and verify.

   ```bash
   make backup-nas && make backup-nas ARGS=--list && make verify-backups
   ```

7. **Install the timer.** `make install-timers` on the deployment checkout
   adds `homelab-backup-nas.timer` (Saturdays 03:30 UTC) and repoints the
   nightly `verify-backups` at both directories. Step 6 comes first because
   the nightly verification fails on an empty `backups/nas/` — a missing set
   is a finding, and the first run is what makes it not one.

8. **Re-read the tripwire.** From `morpheus`, the `igc0.40` counter in §0.6
   is **still zero**: every packet of this was inbound to the NAS, and
   nothing on it initiated anything.

9. **Rewrite the sentences that said "inert".** Three documents and two
   blocks in this runbook say port 22 is inert until this section is done:
   [`security.md`](../security.md) under CasaBonita, [`network.md`](../network.md)
   in `smaug`'s bullet, [`roadmap.md`](../roadmap.md) in the NAS paragraph,
   §0.5 above, and §4's status block. Each names this section; each becomes
   past tense with today's date, in the one commit that also fills the Done
   block below.

10. **What this leaves, said plainly.** One more service on the NAS, key-only,
    one address, one user who can read Jellyfin's configuration — which
    includes its users' password hashes — and whose key lives on the host
    that already holds the estate's age identity. What lands on the
    monitoring host is ciphertext to the same two recipients that open
    `grafana.db`, and the same run copies the set to `oracle` beside the
    volume sets and hashes it there, by the helpers
    [#535](https://github.com/Gerrrt/HomeLab/issues/535) built. Off-host
    twice, offsite never: one shelf holds all of it.

> **Done 2026-09-20.** Steps 1 to 8 in order over 2026-09-19 and 2026-09-20
> local time. Step 2 read `acltype nfsv4`, `aclmode passthrough` off the
> dataset, and `root:root 770` on `/mnt/erebor/apps` and its `jellyfin`
> directory with `nobody:nogroup 770` on `config`; `frodo`'s entry is
> `r-x---a-R-c---:fd-----:allow`, inherited, beneath the preset's own. Step 5
> tarred `auto-2026-09-19_23-00/jellyfin/config` to nowhere as `frodo` and
> exited 0. Step 6, the first set, is **`20260920T060234Z`** — 76 entries,
> 2.7 MB, `./data/jellyfin.db` present, Jellyfin never stopped — copied to
> `oracle` and hashed there in the same run, and `make verify-backups`
> re-read it beside the six observability sets. Step 7 installed
> `homelab-backup-nas.timer` on the same day; its priming run failed only
> because it came before step 6, exactly as this section warned. Step 8:
> the `igc0.40` tripwire read **0 packets** on 2026-09-20 with the pull
> done. Step 9 is the commit this block landed in.

### §6.3 — Restore the media tier's state

Two cases, in the order to try them.

**The pool is fine and Jellyfin is not** — a bad upgrade, a corrupted
database, a mistake in the web UI. The nightly snapshots from §4.1 are on
the pool, and the newest one from before the fault is the restore. As root,
from the stack directory, with Jellyfin stopped:

```bash
docker compose stop jellyfin \
  && cp -a /mnt/erebor/apps/.zfs/snapshot/<name>/jellyfin/config/. /mnt/erebor/apps/jellyfin/config/ \
  && docker compose up -d
```

**The pool is gone.** Rebuild §3 to §6 with the bind directory (the
migration block does not apply; the directory starts empty), then bring the
set back from the monitoring host. Verify it there first, then stream the
decrypted archive to a staging directory on this host that is created for
the occasion — plaintext may land on this pool because this pool is where
the data lives — and unpack it as root with Jellyfin stopped:

```bash
make backup-nas ARGS="--verify-only --set <STAMP>"
```

```bash
age --decrypt -i ~/.config/sops/age/keys.txt backups/nas/<STAMP>/jellyfin-config.tar.gz.age \
  | ssh frodo@10.0.40.30 "mkdir -p '/mnt/erebor/apps/home/frodo/restore' && cat > '/mnt/erebor/apps/home/frodo/restore/jellyfin-config.tar.gz'"
```

Then on this host, as root, from the stack directory:

```bash
docker compose stop jellyfin \
  && tar --numeric-owner -xzf /mnt/erebor/apps/home/frodo/restore/jellyfin-config.tar.gz -C /mnt/erebor/apps/jellyfin/config \
  && chown -R 65534:65534 /mnt/erebor/apps/jellyfin/config \
  && docker compose up -d \
  && rm -r /mnt/erebor/apps/home/frodo/restore
```

The proof is the same as the migration's: the users and the watch history
are back in the web UI. `--numeric-owner` on both ends is what keeps `65534`
as `65534` across two hosts that spell it differently.

**Audiobookshelf's state** (once §6.5 has run) restores the same two ways,
from the same snapshot or the same set — its archive is
`audiobookshelf-state`, and it holds `config/` and `metadata/` together, so
it unpacks into the parent directory rather than into `config`. From a
snapshot:

```bash
docker compose stop audiobookshelf \
  && cp -a /mnt/erebor/apps/.zfs/snapshot/<name>/audiobookshelf/. /mnt/erebor/apps/audiobookshelf/ \
  && docker compose up -d
```

From a set, stream `audiobookshelf-state.tar.gz.age` to the staging
directory exactly as above, then on this host as root:

```bash
docker compose stop audiobookshelf \
  && tar --numeric-owner -xzf /mnt/erebor/apps/home/frodo/restore/audiobookshelf-state.tar.gz -C /mnt/erebor/apps/audiobookshelf \
  && chown -R 65534:65534 /mnt/erebor/apps/audiobookshelf \
  && docker compose up -d \
  && rm -r /mnt/erebor/apps/home/frodo/restore
```

The proof is a book resuming where a phone left it. The library itself is not
in the set — it is on `erebor/media`, replaceable by ADR-0008 — so a book
whose files are gone comes back as an item with its position and no audio.

**Navidrome's state** (once §6.6 has run) is the same again with its own
names: the archive is `navidrome-data`, from `navidrome/data`, and it unpacks
into `/mnt/erebor/apps/navidrome/data`. Swap `jellyfin`/`jellyfin/config`/
`jellyfin-config` for `navidrome`/`navidrome/data`/`navidrome-data` in the
Jellyfin lines above, and prove it by logging in: the users, playlists and
favourites are back.

### §6.4 — Turn SMART collection on, and confirm the boot disk's row

The exporter §6.1 stood up reads nothing a drive says: it is uid 65534,
read-only and cap-dropped, and its image has no `smartctl`. The estate's SMART
collector needs root and is a systemd timer everywhere else; this host has an
immutable root and no Alloy.
[ADR-0047](../adr/0047-collect-smaug-smart-through-a-root-cron-and-the-textfile-collector.md)
runs the same script from the converge checkout on the pool, as a **root cron job in
TrueNAS's own UI**, writing into a directory the exporter bind-mounts
read-only. Nothing here initiates anything: the file is local, and Prometheus
reads it over the scrape that already exists.

**The boot SSD's four static reallocated sectors are already recorded**, in
`scripts/render-smart-baselines.sh` as `smaug pci-0000:00:17.0-ata-6 4`
([ADR-0046](../adr/0046-record-a-known-static-smart-count-as-a-baseline-not-a-silence.md)),
keyed on the drive's port since
[ADR-0066](../adr/0066-key-smart-series-on-the-port-not-the-letter.md), and
that row is live on the monitoring host — so `SmartDriveBadSectors` is quiet
on that drive from the first scrape **if the slot is right**, and pages at
`> 0` if it is not. Step 4 below is how it is checked. When this section
first ran, on 2026-09-21, the row was keyed on the letter, `smaug /dev/sdc 4`,
and the console confirmed it: `smartctl -i /dev/sdc` read
`INTEL SSDSC2BB240G7`, serial `PHDV706401TM240AGN`, with `sda` (`ZVTBS4NL`)
and `sdb` (`ZVTBSDL3`) the two Exos at 7200 rpm. That day the faulted Exos,
`ZVTBSDL3`, fired too, with **no row**: it was the first alert in the estate
to cover the degraded mirror, and [#558](https://github.com/Gerrrt/HomeLab/issues/558)
resolved it when `ZVTLQEZ7` replaced it on 2026-09-29 (§7). With the mirror
whole, nothing on `smaug` should fire.

> **This shell traces what it spawns, and the collector is written for it.**
> TrueNAS's console shell runs under `sudo` with ptrace-based subcommand
> interception. Handing a traced child a very large argument kills it: the
> first run of this section, on 2026-09-21, printed
> `sudo: process NNNN unexpected status 0x57f` and `Killed` when the collector
> passed ~150 KB of `smartctl --json -x` output to `python3` on the command
> line, while `python3 - "hello"` with the same heredoc on the same shell was
> fine. The collector now writes that JSON to a temp file and passes the path,
> so this no longer bites — but if you see that message from anything else
> here, it is the tracer and the argument size, not the machine.

**1. The script, the directory, and a dry run.** From the console shell, as
root. The script is already in the converge checkout §6 cloned. The
directory command is idempotent: run it whether or not the directory is
there.

```bash
mkdir -p /mnt/erebor/apps/textfile && chmod 0755 /mnt/erebor/apps/textfile
PATH=/usr/sbin:/usr/bin:/sbin:/bin timeout 600 /bin/bash /mnt/erebor/apps/converge/HomeLab/scripts/collect-smart-state.sh --print --host smaug
```

`--print` writes nothing. Read three things off it: `homelab_smart_devices`
is **3**; that the line carrying `model="INTEL SSDSC2BB240G7"` has
`slot="pci-0000:00:17.0-ata-6"` and `4` on its
`homelab_smart_reallocated_sectors` line — **if the slot differs, the
baseline row is wrong and step 4 fixes it**. The row is keyed on the port
since [ADR-0066](../adr/0066-key-smart-series-on-the-port-not-the-letter.md),
because the letter a disk draws is not fixed: since
[ADR-0052](../adr/0052-cable-smaugs-pool-to-the-chipset-and-take-the-megaraid-out.md)
all three disks share the chipset AHCI, and the S3520 has been both `sdc`
and `sdb`. And that both Exos answered at all (the `timeout` is there for
the case one did not). Each piece of that command line is
load-bearing: cron's default `PATH` has no `/usr/sbin`, which is where
`smartctl` lives; `--host` pins the label to the `instance` §6.1's target
gives the scrape, rather than to whatever `hostname` says.

**2. The first real write**, same command without `--print` and with the
directory named:

```bash
PATH=/usr/sbin:/usr/bin:/sbin:/bin TEXTFILE_DIR=/mnt/erebor/apps/textfile timeout 600 /bin/bash /mnt/erebor/apps/converge/HomeLab/scripts/collect-smart-state.sh --host smaug
ls -l /mnt/erebor/apps/textfile
```

One file, `smart-state-smaug.prom`, mode `-rw-r--r--`, owned by root. It is
world-readable on purpose — uid 65534 has to read it — and carries no serial
numbers by the script's design.

**3. The cron job.** **System → Advanced Settings → Cron Jobs → Add**, and
every field is load-bearing. The **Command** field takes exactly this, one
line, nothing after it:

```text
PATH=/usr/sbin:/usr/bin:/sbin:/bin TEXTFILE_DIR=/mnt/erebor/apps/textfile timeout 600 /bin/bash /mnt/erebor/apps/converge/HomeLab/scripts/collect-smart-state.sh --host smaug
```

| Field | Value | Why |
| --- | --- | --- |
| Description | `homelab smart-state (#483, ADR-0047)` | So the next person finds the decision from the job |
| Command | the block above, exactly | `PATH`, `TEXTFILE_DIR`, `timeout 600` and `--host smaug` each for the reason step 1 gives; `/bin/bash` so the exec bit is not relied on |
| Run As User | `root` | `smartctl` issues pass-through ioctls and no group substitutes; without root the script counts devices it cannot read and emits no attributes |
| Schedule | daily, `08:30` | The estate's `smart-state` slot on the monitoring host, in this host's zone (`America/Los_Angeles`, §4.1); `SmartStateStale` fires at two days, twice the period |
| Hide Standard Output | **on** | Success is one line and TrueNAS would mail it daily |
| Hide Standard Error | **off** | A failure is the thing worth seeing |
| Enabled | on | |

The job lives in TrueNAS's config database and the script on the pool, so a
TrueNAS upgrade — which replaces the root — touches neither. A config restore
from before this section would drop the job and leave the file serving that
day's numbers forever; `SmartStateStale` in `host.rules.yaml` exists for
exactly that.

**4. The baseline row, only if step 1 disagreed with it.** The row in
`scripts/render-smart-baselines.sh` read `smaug /dev/sdc 4` when this
section ran. Since [#745](https://github.com/Gerrrt/HomeLab/issues/745) it
is keyed on the drive's port, not its letter
([ADR-0066](../adr/0066-key-smart-series-on-the-port-not-the-letter.md)), and
reads `smaug pci-0000:00:17.0-ata-6 4`: compare the `slot=` on the S3520's
lines, not the letter. If it differs, change the row — the slot only, never
the count — merge it, and on the monitoring host:

```bash
sudo make smart-state
```

That re-renders `smart-baselines.prom`; confirm with
`homelab_smart_reallocated_sectors_baseline{host="smaug"}` in Prometheus
before step 5. Nothing is silenced, here or later: a silence matches labels
and not values, and the table is where a static count belongs.

**5. The redeploy.** The compose file carries the mount and `.env.example`
the path, and the hourly converge deploys both. To deploy and check at once,
from the console shell:

```bash
cd /mnt/erebor/apps/converge/HomeLab/stacks/media && docker compose up -d
docker exec media-node-exporter ls -la /textfile
```

**6. Prove it from the monitoring host**, which is the only place that can:

```bash
curl -s http://10.0.40.30:9100/metrics | grep -E '^(homelab_smart_|node_textfile_)'
```

`node_textfile_scrape_error` is **0**, `node_textfile_mtime_seconds` for the
file is minutes old, and `homelab_smart_devices{host="smaug"}` is **3**. Then,
after the rule's thirty minutes,
`ALERTS{alertname="SmartDriveBadSectors",host="smaug"}` is empty — the boot
SSD is quiet at its recorded 4, and if it is listed the slot in the row is
wrong (step 4). On 2026-09-21 it showed the faulted Exos, since replaced. `SmartStateStale` must be
quiet on every file, and
`homelab_smart_unsafe_shutdowns_total{host="smaug"}` reads the S3520's
counter for [#574](https://github.com/Gerrrt/HomeLab/issues/574).

**What is deliberately not collected here: patch state.** TrueNAS is an
appliance updated from its own UI, there is no `apt` to ask, and a collector
would report nothing. ADR-0047 writes the no down, with the one condition that
reopens it.

> **Done 2026-09-21.** All six steps ran, and two of them found something.
>
> **The collector could not run at all on the first attempt**, for the reason
> the block above now warns about: `sudo: process 335972 unexpected status
> 0x57f` and `Killed`, from this shell's tracer meeting ~150 KB of JSON on a
> command line. The readings were taken with `smartctl -i` and `smartctl -A`
> directly while that was fixed, and the collector now passes its JSON by
> path ([#593](https://github.com/Gerrrt/HomeLab/pull/593)).
>
> **The boot disk reports its unsafe-shutdown count twice**, under attribute
> 174 and attribute 192, both named `Unsafe_Shutdown_Count` by `smartctl` and
> both **519**. The collector rendered the series twice until the same PR
> gave `add()` a duplicate guard, and that PR also corrects a comment which
> claimed node_exporter rejects a file over a duplicate — measured against the
> pinned image, it does not; it keeps the first line and says nothing.
>
> **`/dev/sdc` is the S3520**, confirmed by model string `INTEL SSDSC2BB240G7`
> and serial, with `sda` (`ZVTBS4NL`) and `sdb` (`ZVTBSDL3`) the two Exos —
> so ADR-0046's baseline row was already right and step 4 changed nothing.
>
> **Read from the monitoring host the same hour:**
> `node_textfile_scrape_error` **0**, `node_textfile_mtime_seconds` for
> `/textfile/smart-state-smaug.prom` seconds old, and
> `homelab_smart_devices{host="smaug"}` **3**. The S3520 reads 4 reallocated
> sectors, 12 % of rated life used and 519 unsafe shutdowns at 13,302 hours;
> `sdb` reads **850 pending and 850 uncorrectable** with its own assessment
> still `PASSED`. `SmartDriveBadSectors` went **pending for `/dev/sdb` and
> for nothing else** — the boot disk quiet at its recorded four, the faulted
> disk caught, which is the first alert in this estate to cover the degraded
> mirror. `SmartStateStale` is quiet on all five `smart-state-*.prom` files
> it now watches across `prometheus`, `oracle` and this host.
>
> The cron job is as the table says: daily 08:30, `root`, stdout hidden,
> stderr not.

**7. Read the counter at boot, and record the clean stops
([#746](https://github.com/Gerrrt/HomeLab/issues/746)).** Added 2026-10-01
and corrected 2026-10-03, after this section's done block. Two init scripts.
The second runs the collector at boot, so a cut is read at the boot after it
instead of at the next 08:30. The first records what kind of clean stop came
before, so a page can say whether a planned power-off came first.

**What the drive counts.** #746 began from the S3520 reading 522 before a clean
*System → Shut Down* on 2026-09-29 and 523 after, and read that as a clean stop
ticking the drive. Controlled stops settled it on 2026-10-02/03: two UI
Restarts and one UI Shut Down, left plugged in, all left it at **523**. On
2026-09-29 the box was also unplugged for the memory install, and that is what
it counted. A clean TrueNAS shutdown does not move the counter; removing mains
afterwards can. So unplugging for maintenance, or the UPS cutting its output
after its halt, **pages once**, and the page says a clean power-off came first.

From the console shell, as root, prove the script in the converge checkout
(which the hourly converge keeps current) writes:

```bash
/bin/bash /mnt/erebor/apps/converge/HomeLab/scripts/mark-clean-shutdown.sh --self-test
```

Do **not** run it for real by hand. Every run records a stop that did not
happen, and a page that day would blame an unplug that never was.

Then **System → Advanced Settings → Init/Shutdown Scripts → Add**, twice:

| Field | SHUTDOWN script | POSTINIT script |
| --- | --- | --- |
| Description | `homelab clean-shutdown count (#746)` | `homelab smart-state at boot (#746, ADR-0047)` |
| Type | Command | Command |
| Command | `TEXTFILE_DIR=/mnt/erebor/apps/textfile /bin/bash /mnt/erebor/apps/converge/HomeLab/scripts/mark-clean-shutdown.sh --host smaug` | the step-2 command line, exactly, without the `ls` |
| When | Shutdown | Post Init |
| Timeout | `10` | `660` — the collector's own `timeout 600`, plus a minute |
| Enabled | on | on |

The SHUTDOWN script runs on every stop that goes through the init system. A
pulled plug, a crash or a cut that outlasts the pack never runs it. It asks
systemd where the stop is headed:

- **A power-off** (the UI's Shut Down, or the UPS service's halt on `LB`,
  [ADR-0049](../adr/0049-shut-down-on-the-ups-from-a-nut-server-on-the-firewall.md))
  goes up `homelab_clean_shutdowns_total`.
- **A Restart** goes up `homelab_clean_restarts_total`.
- **Anything systemd does not name** goes up
  `homelab_clean_stops_unclassified_total`.

`SmartDriveUnsafeShutdownsGrowing` reads only the first, and only in its
description. No count here can silence a page.

Its file, `clean-shutdowns-smaug.prom`, is rewritten only on a stop. An old
mtime is correct, and `SmartStateStale` does not watch it.

> **Proved 2026-10-02/03.** A UI Restart read `homelab_clean_restarts_total 1`,
> `homelab_clean_shutdowns_total` unchanged, unclassified `0`, stamped 56 s
> before the boot. A UI Shut Down, off about four minutes and powered on by
> the button, read `homelab_clean_shutdowns_total 2`, stamped 258 s before the
> boot. The collector's file was rewritten 82 s after that boot, and the
> S3520 read **523** throughout.

### §6.5 — Add Audiobookshelf

[#140](https://github.com/Gerrrt/HomeLab/issues/140),
[ADR-0050](../adr/0050-add-audiobookshelf-to-the-media-tier-behind-a-fifth-hicks-pass.md).
The service is in `compose.yaml` from the day it merged, and **every step
below has been done on this host** — see the Done block at the end. The roadmap held it until the mirror was whole
([#558](https://github.com/Gerrrt/HomeLab/issues/558)): its state lands on
`erebor/apps` like Jellyfin's, and a pool of one disk is not the place to
start accumulating a new thing worth backing up. **The gate opened
2026-09-29**, when the resilver and the scrub completed.

Until this section ran, `scripts/backup-nas.sh` carried
`audiobookshelf-state` as **pending** and skipped it by name when its directory
was absent from the snapshot, so the weekly Jellyfin pull was not broken by a
service that was not there yet. Step 8 is where that stopped being allowed.

1. **Create `Allow 13378 to smaug`** from §0.5's table, in the pfSense UI: Hicks (50),
   `tcp`, `vlan50 net` → `10.0.40.30` port `13378`, description exactly
   **`Allow 13378 to smaug`**, **above** *Block access to CasaBonita*. Then
   read its position from `morpheus` with §0.6's command — `Allow 13378`
   before the block on `igc0.50`, beside `Allow HTTPS` and `Allow 8096`.

2. **Create the state directory and the library folder**, as root, from the
   console shell. The image ships neither `/config` nor `/metadata`, so there
   is no world-writable default to fall back on as Jellyfin had; the
   container runs as `65534` and has to own both. The library folder is on
   `erebor/media` beside the films and inherits §5's ACL, whose `everyone@`
   read entry is what lets `65534` read it:

   ```bash
   mkdir -p /mnt/erebor/apps/audiobookshelf/config /mnt/erebor/apps/audiobookshelf/metadata \
     && chown -R 65534:65534 /mnt/erebor/apps/audiobookshelf \
     && chmod 755 /mnt/erebor/apps/audiobookshelf /mnt/erebor/apps/audiobookshelf/config /mnt/erebor/apps/audiobookshelf/metadata \
     && mkdir -p /mnt/erebor/media/audiobooks
   ```

3. **Bring it up.** The converge checkout already holds the compose file and
   `.env.example` that name it, so:

   ```bash
   cd /mnt/erebor/apps/converge/HomeLab/stacks/media && docker compose up -d && docker compose ps
   ```

   `media-audiobookshelf` should read `healthy` within a minute; it answered in
   five seconds on the bench.

4. **Create the root user** from a Hicks workstation or phone at
   `http://10.0.40.30:13378`. The password goes in the password manager beside
   Jellyfin's `admin`, and nowhere in this repository (#528). Then **Libraries
   → Add**: type *Books*, folder `/audiobooks`.

5. **Leave two settings at their defaults, and read that they are.** Under
   **Settings → Backups**, *automatic backups* stays **off**: the snapshot
   pull below already carries the database, and ABS's own zips would land in
   `/metadata/backups` and ride every set as copies of themselves. And no
   podcast library is created — the library mount is read-only, so
   auto-download could not write anyway, and ADR-0050 records why that is a
   deferral and not an oversight.

6. **A phone on Hicks** signs in with the Audiobookshelf app at
   `http://10.0.40.30:13378`, plays a minute of something, and a second
   device signed in as the same user resumes at that minute. That is the
   property #140 was opened for; read it, do not infer it from the server
   answering.

7. **Prove the backup user can read it**, the day after (the nightly snapshot
   has to have been taken with the directory in it) — §6.2 step 5's check,
   against the new subpath:

   ```bash
   ssh frodo@10.0.40.30 "tar -cf /dev/null --numeric-owner -C '/mnt/erebor/apps/.zfs/snapshot/<newest>/audiobookshelf' . && echo readable"
   ```

   Then, on the monitoring host from the deployment checkout, a set by hand.
   It must list **both** archives and print `./config/absdatabase.sqlite
   present`:

   ```bash
   make backup-nas && make backup-nas ARGS=--list && make verify-backups
   ```

8. **Flip the row to required.** In `scripts/backup-nas.sh`'s `NAS_ARCHIVES`,
   `audiobookshelf-state` changes from `pending` to `required`, in the commit
   that fills the Done block below. From then on a missing directory fails the
   pull by name instead of being skipped.

9. **Re-read the tripwire** from `morpheus`: the `igc0.40` packet count is
   still **zero**. The app talks to the server; nothing on the server talks
   out to anything but the internet it already had.

> **Done 2026-09-29.** `docker compose up -d` ran before that morning's
> 03:00 snapshot, so `erebor/apps@auto-2026-09-29_03-00` was the first to hold
> `audiobookshelf/`, and step 7 ran against it the same day rather than the
> day after.
>
> **The pass is live.** A Hicks workstation (`10.0.50.90`) read
> `http://10.0.40.30:13378/status` as `serverVersion` **2.36.1**, the pinned
> tag, with `isInit` **true** — so the rule answers, the container is the one
> this file pins, and `root` existed before any phone was pointed at it.
>
> **Steps 4 and 5:** a *Books* library on `/audiobooks`, automatic backups
> off, no podcast library.
>
> **Step 6, the reason #140 was opened, read true:** a second device signed
> in as the same user resumed where the first had stopped.
>
> **Step 7:** `frodo`'s tar read the `audiobookshelf` directory out of
> `auto-2026-09-29_03-00` and printed `readable`. The set written by
> `make backup-nas` listed **both** `jellyfin-config` and
> `audiobookshelf-state`, and `make verify-backups` passed it. The set's
> stamp was not recorded here.
>
> **Step 9:** the `igc0.40` tripwire read **zero** from `morpheus`.
>
> **Step 8** is this commit: `audiobookshelf-state` is `required` in
> `NAS_ARCHIVES`. The TrueNAS middleware showed `erebor` ONLINE with 0 errors
> and no active alerts after the pull.

### §6.6 — Add Navidrome

[#141](https://github.com/Gerrrt/HomeLab/issues/141). Navidrome is in
`compose.yaml` from the day it merged, and **every step below has been done
on this host** — see the Done block at the end. It waited on the same gate as
§6.5, the mirror being whole
([#558](https://github.com/Gerrrt/HomeLab/issues/558)), which opened on
2026-09-29. Until this section ran, `scripts/backup-nas.sh` carried
`navidrome-data` as **pending** and skipped it by name while its directory was
absent from the snapshot. Step 8 is where that stopped being allowed.

1. **The 4533 pass.** Create `Allow 4533 to smaug` on Hicks exactly as the
   §0.5 table gives it, and read its position from `morpheus` with the
   §0.6 `pfctl` line: it sits above *Block access to CasaBonita* on `igc0.50`.
2. **The directories**, as root on this host — the Navidrome block in §6.
3. **Bring it up** with `docker compose up -d` in
   `/mnt/erebor/apps/converge/HomeLab/stacks/media`, or let the hourly
   converge do it. The services already running are unchanged and compose
   leaves them running.
4. **Create the admin, at once** — the `docker exec -it … user create`
   line in §6. Then `docker compose ps` shows `media-navidrome` healthy.
5. **Prove the reach.** From a Hicks workstation,
   `curl -s http://10.0.40.30:4533/ping` prints `.`. From the monitoring
   host, the §0.6 `nc` line for `4533` reads *correct: blocked*. From a
   phone on Hicks, a Subsonic client logs in with the admin and plays a
   track from `music/`.
6. **Prove the backup user can read it**, the way §6.2 step 5 did for
   Jellyfin, against the first snapshot taken **after** step 3. Run it from
   the Data Protection page by hand, as §4.1 did, rather than waiting:

   ```bash
   ssh frodo@10.0.40.30 "tar -cf /dev/null --numeric-owner -C '/mnt/erebor/apps/.zfs/snapshot/<newest>/navidrome/data' . && echo readable"
   ```

   `ND_PLUGINS_ENABLED=false` is what keeps a `0700` directory out of it,
   and this proves that it did. Then a set by hand from the deployment
   checkout, which must list `navidrome-data` and print `./navidrome.db
   present`:

   ```bash
   make backup-nas && make backup-nas ARGS=--list && make verify-backups
   ```

7. **Re-read the tripwire** from `morpheus`: the `igc0.40` packet count is
   still **zero**.
8. **Flip the row to required.** In `scripts/backup-nas.sh`'s `NAS_ARCHIVES`,
   `navidrome-data` changes from `pending` to `required`, in the commit that
   fills the Done block below.

> **Step 1 done 2026-09-22**, ahead of the gate and of §6.5's own pass, so
> 4533 is the fifth pass that exists and 13378 will be the sixth. Inserted
> directly beneath `Allow 8096 to smaug` on Hicks from `morpheus`'s shell
> rather than the UI, as a copy of that rule with the port changed, and
> saved as a config revision named for #141. `pfctl -sr -vv` then read
> `https`, `8096`, `4533` and the block, in that order, on `igc0.50`; the
> monitoring host was refused on `4533`; the `igc0.40` tripwire read
> **0 packets**. What a pass with no listener cannot prove — that Hicks
> reaches it — is step 5. Steps 2–8 waited on #558, and the mirror has been
> whole since 2026-09-29.
>
> **Done 2026-09-30, and the service had run before this section said so.**
> `navidrome user list` showed an admin, `gerrrt`, created
> **2026-09-23 22:41 UTC** from the web form. It was the operator's. So
> `navidrome/data` existed before any step here recorded it, and the
> `pending` row pulled it into every NAS set from `20260926T034052Z` on,
> because a pending row whose directory is present is pulled like a required
> one. §6.5's Done note had already seen 4533 answering. The lesson for the
> next service: a bare `docker compose up -d` starts everything in the file
> whose directories exist, so name the service while a sibling section is
> still open.
>
> **Steps 2–4:** the directories, then a re-fetch and
> `docker compose up -d navidrome`, recreated the container on the pinned
> **0.64.2** digest, and it read `healthy` within a minute. A second admin,
> `admin`, was made from the shell as step 4 says, then deleted, which leaves
> `gerrrt` as the only admin. A `POST /auth/createAdmin` with no body answers
> **422**, not 403: the body is parsed before the has-an-admin check. So that
> probe proves nothing, and `navidrome user list` is the check.
>
> **Step 5:** `curl http://10.0.40.30:4533/ping` from a Hicks workstation
> printed `.`. The monitoring host's `nc` read *correct: blocked*. A Subsonic
> app on a Hicks phone logged in as `gerrrt` and played a track. The library
> held no music, so the track was a generated two-minute 440 Hz tone at
> `music/HomeLab/Deploy Check/`, written by the pinned Jellyfin image's
> `ffmpeg` in a throwaway container. It picked up `erebor/media`'s inherited
> ACL as `rwxrwxr-x`, which is readable by 65534. Delete it when real music
> lands.
>
> **Step 6:** against `auto-2026-09-30_03-00`, not a manual snapshot, since the
> directory predated it. `frodo`'s tar printed `readable`. The set
> **`20260930T131627Z`** holds `jellyfin-config`, `audiobookshelf-state` and
> `navidrome-data` (4 entries, `./navidrome.db present`; no `./artwork`
> yet). It was copied to `atropos` with every hash matching, and
> `make verify-backups` passed all seven sets there.
>
> **Step 7:** the `igc0.40` tripwire, `@205`, read **0 packets** over 251,482
> evaluations.
>
> **Step 8** is this commit: `navidrome-data` is `required` in
> `NAS_ARCHIVES`. The TrueNAS middleware showed `erebor` ONLINE with 0 errors
> and no active alerts after the `up`.

### §6.7 — Turn version collection on

[#616](https://github.com/Gerrrt/HomeLab/issues/616). `check-versions`
compares what the documents say each host runs against what it reports, and
this host reports the wrong thing honestly: `node_os_info` is TrueNAS SCALE's
Debian base, `Debian GNU/Linux 12 (bookworm)`, against a documented
`TrueNAS 25.10`. Until this section runs, `check_versions.py` **skips** this
host with a line naming this section, and the moment the series below exists
the skip clears itself and the host is compared like every other.

The collector is `scripts/collect-truenas-version.sh`. It reads
`/etc/version` — `25.10.7` on 2026-09-22, the product and nothing else — and
writes `truenas_version_info` into the same directory §6.4's SMART job
writes, which node_exporter already serves. It runs the way SMART does, and
for the same reason
([ADR-0047](../adr/0047-collect-smaug-smart-through-a-root-cron-and-the-textfile-collector.md)):
a cron job in TrueNAS's config database and a script on the pool, which an
upgrade replacing the root touches neither of. It is **not** pulled over
§6.2's SSH: that key and that pass are the backup's and nothing else's
([ADR-0045](../adr/0045-pull-jellyfins-state-from-a-snapshot-over-ssh.md)).

**1. The script and a dry run**, from the console shell as root. The script
is the converge checkout's, kept current by the hourly converge; `--print`
writes nothing:

```bash
/bin/bash /mnt/erebor/apps/converge/HomeLab/scripts/collect-truenas-version.sh --print --host smaug
```

It prints one `truenas_version_info` line with `version="25.10.7"` (or
whatever the host is on now) and `release="25.10"`. That was read off this
host from the monitoring host before this section was written; step 1
confirms it as root, from the copy cron will run.

**2. The first real write:**

```bash
TEXTFILE_DIR=/mnt/erebor/apps/textfile /bin/bash /mnt/erebor/apps/converge/HomeLab/scripts/collect-truenas-version.sh --host smaug
ls -l /mnt/erebor/apps/textfile
```

A second file beside `smart-state-smaug.prom`: `truenas-version.prom`,
`-rw-r--r--`, root.

**3. The cron job.** **System → Advanced Settings → Cron Jobs → Add**:

The **Command** field takes exactly this, one line, nothing after it:

```text
TEXTFILE_DIR=/mnt/erebor/apps/textfile /bin/bash /mnt/erebor/apps/converge/HomeLab/scripts/collect-truenas-version.sh --host smaug
```

| Field | Value | Why |
| --- | --- | --- |
| Description | `homelab truenas-version (#616)` | So the next person finds the issue from the job |
| Command | the block above, exactly | `--host smaug` pins the label to the scrape's `instance`, as §6.4's does; `/bin/bash` so the exec bit is not relied on |
| Run As User | `root` | Only because `/mnt/erebor/apps/textfile` is root-owned `0755`; the read itself needs nothing |
| Schedule | daily, `08:40` | Beside the SMART job and ten minutes after it. The version only changes on an upgrade, but daily means the file is at most a day behind one, well inside the weekly check |
| Hide Standard Output | **on** | Success is one line and TrueNAS would mail it daily |
| Hide Standard Error | **off** | A failure is the thing worth seeing |
| Enabled | on | |

**4. Prove it from the monitoring host**, the next time the scrape runs:

```bash
curl -s http://10.0.40.30:9100/metrics | grep -E '^truenas_version_info|^node_textfile_scrape_error'
make check-versions
```

`node_textfile_scrape_error` is **0**, and `check-versions` prints two
**PASS** lines for `smaug`, each ending `truenas_version_info agrees`, where
it printed a SKIP naming this section. **After a TrueNAS upgrade** the next
day's file carries the new version, and `check-versions` fails until
`hardware.md` and `network.md` say it — which is the check doing its job.

> **Done 2026-09-23.** The collector was installed as the root cron job above,
> and Prometheus read `truenas_version_info{host="smaug", release="25.10",
> version="25.10.7"} 1`. `make check-versions`, run that day, printed both
> PASS lines for `smaug`, `docs/hardware.md` and `docs/network.md` each
> ending `truenas_version_info agrees`, where it had printed a SKIP. That is
> [#616's closing comment](https://github.com/Gerrrt/HomeLab/issues/616#issuecomment-5799057014),
> and the issue closed on it.
>
> **Re-read on `smaug` 2026-11-13**, locally, by a read-only audit: the cron
> job `homelab truenas-version (#616)` still exists at 08:40 daily,
> `truenas-version.prom` carries `25.10.7`, and `node_textfile_scrape_error`
> is 0 on the exporter. `check-versions` was not re-run then.

### §6.8 — Turn leaf-state collection on

[#744](https://github.com/Gerrrt/HomeLab/issues/744). On 2026-09-19 a leaf
of `erebor` FAULTED while `zpool status` and the kstat behind
`node_zfs_zpool_state` both read the pool **ONLINE**, so `ZpoolNotOnline`
could not see it, and once the exporter was back nothing paged for a mirror on
one disk ([`replace-the-nas-disk.md`](replace-the-nas-disk.md)).
`scripts/collect-zpool-state.sh` reads `zpool status -j` and writes one
`homelab_zpool_vdev_state` series per leaf of every pool, keyed by the vdev's
GUID and named by its partuuid, never by `/dev/sdX`, plus its read, write and
checksum counters and the pool's own state. `ZpoolVdevNotOnline` pages on a
leaf that is not ONLINE under a pool that is, and `ZpoolVdevErrors` warns on
any non-zero counter. It runs the way §6.4 and §6.7 do
([ADR-0047](../adr/0047-collect-smaug-smart-through-a-root-cron-and-the-textfile-collector.md)),
but every **five minutes**: at SMART's daily slot, #558's fault would have
gone a day unpaged.

**1. The script and a dry run**, from the console shell as root. `--print`
writes nothing:

```bash
PATH=/usr/sbin:/usr/bin:/sbin:/bin /bin/bash /mnt/erebor/apps/converge/HomeLab/scripts/collect-zpool-state.sh --print --host smaug
```

Read four things off it. `homelab_zpool_vdev_leaves` is **2** for `erebor`
and **1** for `boot-pool`. Every `homelab_zpool_vdev_state` line says
`state="online"`. Each `vdev=` is a partuuid, not `sdX3`: if `boot-pool`'s
reads as a letter, `/dev/disk/by-partuuid` had no link for it, and that goes
in the done block. Every `homelab_zpool_vdev_errors` line is **0**. A
non-zero counter here pages `ZpoolVdevErrors` on the first scrape, so read
`zpool status -v`, judge it, and `zpool clear` it before step 3 rather than
after. If the command fails with a usage message, this ZFS has no `-j` and the
script says so: it needs OpenZFS 2.3, which TrueNAS has shipped since 25.04.

**2. The first real write:**

```bash
PATH=/usr/sbin:/usr/bin:/sbin:/bin TEXTFILE_DIR=/mnt/erebor/apps/textfile timeout 60 /bin/bash /mnt/erebor/apps/converge/HomeLab/scripts/collect-zpool-state.sh --host smaug
ls -l /mnt/erebor/apps/textfile
```

A third file beside the other two: `zpool-state-smaug.prom`, `-rw-r--r--`,
root. The one line it prints includes `not-online=0`.

**3. The cron job.** **System → Advanced Settings → Cron Jobs → Add**:

The **Command** field takes exactly this, one line, nothing after it:

```text
PATH=/usr/sbin:/usr/bin:/sbin:/bin TEXTFILE_DIR=/mnt/erebor/apps/textfile timeout 60 /bin/bash /mnt/erebor/apps/converge/HomeLab/scripts/collect-zpool-state.sh --host smaug
```

On 2026-10-02 step 2's `ls` line was pasted into this field with it.
TrueNAS joined the two into one line, the script stopped on
`unknown argument ls` every five minutes, and `ZpoolVdevStateStale` was
what said so.

| Field | Value | Why |
| --- | --- | --- |
| Description | `homelab zpool-state (#744, ADR-0047)` | So the next person finds the issue from the job |
| Command | the block above, exactly | cron's `PATH` has no `/usr/sbin`, where `zpool` lives; `timeout 60` because a suspended pool can block `zpool status`, and a run that hangs must end and leave the file to go stale; `--host smaug` for the scrape's `instance` |
| Run As User | `root` | Only because `/mnt/erebor/apps/textfile` is root-owned `0755`; `zpool status` itself needs nothing |
| Schedule | custom, `*/5 * * * *` | The page is at most one run, one scrape and one minute of `for` behind the fault. `ZpoolVdevStateStale` fires once the file is ten minutes old, twice the period |
| Hide Standard Output | **on** | Success is one line, 288 times a day |
| Hide Standard Error | **off** | A failure is the thing worth seeing |
| Enabled | on | |

**4. Prove it from the monitoring host**, the next time the scrape runs:

```bash
curl -s http://10.0.40.30:9100/metrics | grep -E '^homelab_zpool_|^node_textfile_scrape_error'
```

`node_textfile_scrape_error` is **0**, the `homelab_zpool_*` lines match
step 1, and in Prometheus
`ALERTS{alertname=~"ZpoolVdev.*"}` is empty.

**5. The fault drill, which is what [#744](https://github.com/Gerrrt/HomeLab/issues/744)
closes on.** A pulled data cable on one Exos, with the pool still reading
`ONLINE`, has to page `ZpoolVdevNotOnline` within about seven minutes. Do it
only with §6.2's newest backup set verified, and with both leaves ONLINE and
the last scrub clean, because for its duration the mirror is one disk. At the
console, `zpool status erebor` first, then pull the SATA data cable of one
Exos (the power cable stays in), following it from a 3.5" caddy and not from
the boot SSD. Which Exos does not matter: either is a full copy. The caddy
covers the serial, so name the disk afterwards. The leaf `zpool status`
marks is the partuuid, and the serial missing from
`lsblk -o NAME,SERIAL,PARTUUID` is the drive. Watch `zpool status erebor`: record the pool's `state:` line and
the leaf's state verbatim. **If the pool reads DEGRADED**, `ZpoolNotOnline`
is the page and `ZpoolVdevNotOnline` correctly stands down. Both outcomes are
a page, and the reading says which rule this hardware hands the fault to.
Reseat the cable, `zpool online erebor <partuuid>` if ZFS has not
brought it back by itself, and let the resilver finish before anything else.
`zpool offline -t` is **not** a substitute: an offlined leaf takes the pool to
DEGRADED by definition, so it tests `ZpoolNotOnline`, not this.

**On this hardware a cable pull degrades the pool** (the done block below), so
it cannot show `ZpoolVdevNotOnline` paging. **Step 5b** shows that, live, with
a synthetic leaf and nothing real touched. As root at the console:

```bash
cd /mnt/erebor/apps/textfile && cat > .zpool-drill.tmp <<'EOF'
# HELP homelab_zpool_state 1 for the state zpool status gives the pool.
# TYPE homelab_zpool_state gauge
homelab_zpool_state{host="smaug",pool="drill",state="online"} 1
# HELP homelab_zpool_vdev_state 1 for the state zpool status gives this leaf vdev.
# TYPE homelab_zpool_vdev_state gauge
homelab_zpool_vdev_state{host="smaug",pool="drill",vdev="drill-leaf",guid="744",state="faulted",aux="synthetic drill for #744"} 1
EOF
chmod 0644 .zpool-drill.tmp && mv .zpool-drill.tmp zpool-drill-smaug.prom && date
```

That is 2026-09-19's reading, a FAULTED leaf under an ONLINE pool, for a pool
named `drill` that does not exist. The HELP and TYPE lines are the
collector's own, because node_exporter merges a metric across files and a
mismatch would raise `node_textfile_scrape_error` for the whole directory.
The name is not `zpool-state-*`, so the stale rule leaves it alone and the
cron never overwrites it. A critical `ZpoolVdevNotOnline` for `drill` should
page within about two minutes. Then remove it at once:

```bash
rm /mnt/erebor/apps/textfile/zpool-drill-smaug.prom && date
```

> **Done 2026-10-02 (steps 1–4) and 2026-10-03 (step 5).**
>
> **Step 1 was the first run against this host's real `zpool status -j`.**
> The JSON parse had only been built from the OpenZFS 2.3 source. It read
> `erebor` 2 leaves and `boot-pool` 1, all `online`, every counter 0, and
> every `vdev=` a partuuid. That includes `boot-pool`'s, which zpool prints
> as a kernel name and the collector resolved.
>
> **Step 3 failed first, and the stale rule caught it.** Step 2's `ls` line
> went into the Command field with the collector. TrueNAS joined the two
> lines, and the script stopped on `unknown argument ls` every five minutes
> (TrueNAS jobs 545 and 559, 14:55 and 15:00). A failed run writes nothing,
> so the file stopped moving and `ZpoolVdevStateStale` fired. With the field
> corrected, the 15:15 run wrote it, and from the monitoring host
> `node_textfile_scrape_error` read **0** with all 17 series matching step 1.
> The tables in §6.4, §6.7 and here now give each command its own block
> ([#820](https://github.com/Gerrrt/HomeLab/pull/820)).
>
> **smaug rebooted before step 5, and the Exos swapped letters.** The
> collector's series did not move, because they are keyed on GUID. The file
> was 118 s old afterwards, so the job survived the reboot. The leaves, read
> with `lsblk` during the drill:
>
> | Partuuid | Serial | Drive |
> | --- | --- | --- |
> | `52dfceb0-0c58-476b-be76-ec30184c3781` | `ZVTBS4NL` | Exos, original pair |
> | `9362abc8-9bc8-4045-9095-f50f03f230c6` | `ZVTLQEZ7` | Exos, fitted 2026-09-29 |
> | `770066d6-4cf0-47f6-b826-a625335aa556` | `PHDV706401TM240AGN` | S3520, `boot-pool` |
>
> **Step 5, 2026-10-03.** Before it: both leaves ONLINE, last scrub
> 2026-09-29 with 0 errors, newest NAS set `20261003T034255Z` verified with
> `./data/jellyfin.db present`. `ZVTBS4NL`'s data cable was pulled at
> **06:08 PDT**. `zpool status erebor` read **`state: DEGRADED`**, with
> `52dfceb0-…` **REMOVED** and `9362abc8-…` ONLINE. The exporter kept
> answering: `node_zfs_zpool_state` and `homelab_zpool_state` both read
> `degraded`, and the leaf series read `removed`. **`ZpoolNotOnline` paged
> at 06:13**, five minutes after the pull, which is the scrape plus its
> `for`. **`ZpoolVdevNotOnline` did not fire**, so the stand-down works and
> one fault gave one page. The cable was reseated and the leaf resilvered at 06:28:21: 392 KiB, the writes it had missed, in under a second with 0 errors. Both leaves are ONLINE with every counter at 0.
>
> **What it shows about this hardware.** On the chipset's AHCI ports, a
> pulled cable is a clean removal, and the pool goes DEGRADED at once. That
> is `ZpoolNotOnline`'s case. 2026-09-19's FAULTED leaf under an ONLINE pool
> came through the MegaRAID's sixty-second timeouts, and ADR-0052 took that
> controller out. So a cable pull cannot reproduce that reading here.
> `ZpoolVdevNotOnline` stays armed for it, against the unit test built from
> the 09-19 output, and for anything else that faults a leaf without
> degrading the pool.
>
> **Step 5b, the same morning: `ZpoolVdevNotOnline`'s own live path.** The
> drill file was written at **06:43:38 PDT**, and the critical page came at
> **06:45**, the scrape plus the rule's one-minute `for`. The file was
> removed at 06:46:08. The page was identified by elimination: the file
> could fire nothing else. `ZpoolNotOnline` reads the kernel's pool state,
> and there is no pool `drill`. The file carried no error counters for
> `ZpoolVdevErrors`. Its name is outside `ZpoolVdevStateStale`'s pattern. So
> both halves of #744 are now read live on this host: a degraded pool pages
> through `ZpoolNotOnline` with the leaf rule silent, and a faulted leaf
> under an ONLINE pool pages through `ZpoolVdevNotOnline`, from the textfile
> through Prometheus and Alertmanager to the phone.

### §6.9 — Turn container-state collection on

Nothing else on this host notices a media container that has stopped and
stayed stopped: smaug runs no cAdvisor, so `ContainerGone` cannot see it
([#838](https://github.com/Gerrrt/HomeLab/issues/838)).
`scripts/collect-container-state.sh` writes one gauge per container of the
`media` project, with 1 meaning running, into the directory §6.4 made. It runs
the same way as SMART, as a root cron job in TrueNAS's UI, and the scrape §6.1
opened carries it. `ContainerNotRunning` fires on a 0, and `ContainerStateStale`
fires if the job stops. A second gauge, `homelab_container_healthy`, says whether
a running container's healthcheck passes, and `ContainerUnhealthy` fires on its 0
([#2356](https://github.com/Gerrrt/HomeLab/issues/2356)).

**1. Read one run** of the converge checkout's copy, in the TrueNAS shell:

```bash
PATH=/usr/sbin:/usr/bin:/sbin:/bin /bin/bash /mnt/erebor/apps/converge/HomeLab/scripts/collect-container-state.sh --print --project media
```

`--print` prints the metrics to the terminal and writes no file. Expect one
`homelab_container_running` line per media
service, each `1`: `media-jellyfin`, `media-audiobookshelf`,
`media-navidrome` and `media-node-exporter`. A service missing from the list means its container was
not started from the `media` project. Check `docker ps -a` before going on.
Then one `homelab_container_healthy` line for each of them that is up, also `1`.
After those, one `homelab_container_created_timestamp_seconds` line per
container: when Docker created it, which is when `docker compose up -d` last
changed it. The newest is the media stack's last deploy, and Glance's Homelab
page shows it. A copy fetched to the pool before 2026-11-29 wrote only the
running gauges; the converge checkout's copy is current, and the cron job
below runs it.

**2. The cron job.** **System → Advanced Settings → Cron Jobs → Add**:

```text
PATH=/usr/sbin:/usr/bin:/sbin:/bin TEXTFILE_DIR=/mnt/erebor/apps/textfile timeout 60 /bin/bash /mnt/erebor/apps/converge/HomeLab/scripts/collect-container-state.sh --project media
```

| Field | Value | Why |
| --- | --- | --- |
| Description | `homelab container-state (#838)` | So the next person finds the decision from the job |
| Command | the block above, exactly | `PATH` because cron's has no `/usr/sbin`; `TEXTFILE_DIR` is the directory node-exporter mounts; `timeout 60` because a wedged Docker daemon would otherwise hang the job |
| Run As User | `root` | `docker ps` needs the socket |
| Schedule | every 15 minutes | The file is stale at 30 minutes, two missed runs, and `ContainerStateStale` fires ten minutes after that |

**3. Confirm.** After the first scheduled run,
`homelab_container_running{instance="smaug"}` shows the four containers in
Prometheus. Then stop one deliberately, for example
`docker stop media-navidrome`. `ContainerNotRunning` should be pending
within the scrape interval and firing ten minutes later. Start it again with
`docker start media-navidrome`.

> **Done, on a day that went unrecorded.** Read 2026-12-22 from the monitoring
> side: `smaug`'s node exporter, `10.0.40.30:9100`, serves
> `homelab_container_running` and `homelab_container_state_timestamp_seconds`,
> so the cron job exists and runs. The deliberate stop of step 3 is not
> recorded.

### §6.10 — Turn certificate expiry collection on

The TrueNAS UI's certificate expires on its own schedule, and nothing on the
monitoring host can see it: 443 answers Hicks only, which §0.5 set up on purpose
([#857](https://github.com/Gerrrt/HomeLab/issues/857),
[ADR-0084](../adr/0084-read-management-certificate-expiry-from-inside-each-segment.md)).
`scripts/collect-cert-expiry.sh` makes the handshake from this host to its own
UI and writes `homelab_cert_expiry_timestamp_seconds{endpoint="truenas-ui"}`
into the directory §6.4 made. It runs as a root cron job, like the other
collectors in this section. `ManagementCertificateExpiringSoon` warns at 30
days, and `CertExpiryStateStale` fires if the job stops.

**1. Read one run** of the converge checkout's copy, in the TrueNAS shell:

```bash
PATH=/usr/sbin:/usr/bin:/sbin:/bin /bin/bash /mnt/erebor/apps/converge/HomeLab/scripts/collect-cert-expiry.sh --print --host smaug --probe truenas-ui=smaug=127.0.0.1:443
```

`--print` writes no file. Expect a
`homelab_cert_expiry_timestamp_seconds{endpoint="truenas-ui",host="smaug"}`
line and `homelab_cert_checked … 1`. If `checked` is `0` and there is no
expiry line, the UI is bound to its address rather than to every interface:
run it again with `127.0.0.1:443` replaced by `10.0.40.30:443`, and use that
in step 2.

**2. The cron job.** **System → Advanced Settings → Cron Jobs → Add**:

```text
PATH=/usr/sbin:/usr/bin:/sbin:/bin TEXTFILE_DIR=/mnt/erebor/apps/textfile timeout 60 /bin/bash /mnt/erebor/apps/converge/HomeLab/scripts/collect-cert-expiry.sh --host smaug --probe truenas-ui=smaug=127.0.0.1:443
```

| Field | Value | Why |
| --- | --- | --- |
| Description | `homelab cert-expiry (#857)` | So the next person finds the decision from the job |
| Command | the block above, exactly | `--host smaug` names the file `cert-expiry-smaug.prom`; `timeout 60` because a wedged UI would otherwise hang the job |
| Run As User | `root` | Only because `/mnt/erebor/apps/textfile` is root-owned `0755` |
| Schedule | daily, `08:50` | The warning is at 30 days; `CertExpiryStateStale` fires at two days, two missed runs |
| Hide Standard Output | **on** | Success is one line and TrueNAS would mail it daily |
| Hide Standard Error | **off** | A failure is the thing worth seeing |

**3. Confirm**, from the monitoring host after the first scheduled run:

```bash
curl -s http://10.0.40.30:9100/metrics | grep -E '^homelab_cert_|^node_textfile_scrape_error'
```

The expiry line, `homelab_cert_checked` at `1`, and `node_textfile_scrape_error`
at `0`. **When the UI's certificate is reissued** (System → Certificates), the
next day's file carries the new date; see
[`generate-certificates.md`](generate-certificates.md#management-console-certificates).

> **Done, on a day that went unrecorded.** Read 2026-12-22 from the monitoring
> side: `smaug`'s node exporter, `10.0.40.30:9100`, serves
> `homelab_cert_expiry_timestamp_seconds` and `homelab_cert_checked`, so the
> cron job exists and runs.

### §6.11 — Add MakeMKV, the disc ripper

[ADR-0114](../adr/0114-rip-discs-on-smaug-with-makemkv-started-only-to-rip.md).
MakeMKV is in `compose.yaml` behind the `rip` profile, so the steps above,
and every later `docker compose up -d`, leave it stopped.

> **Done 2026-11-28.** Every step below, in order, with one change to the
> service that step 5 found.
>
> - **1.** `Allow 5800 to smaug` was created as a copy of `Allow 4533 to
>   smaug`. `pfctl -sr -vv` on `morpheus` printed it on `igc0.50` after
>   `Allow 4533` and before both *Block access to CasaBonita* lines. From the
>   monitoring host, `nc -z 10.0.40.30 5800` was refused.
> - **2.** `sg3` was still `sr0`, and both nodes are group 24, `cdrom`.
> - **3.** `apps/makemkv/config` and `media/rips` were created 65534:65534.
> - **4.** The first guarded start **exited 1**. `/opt/base/sbin/nginx`
>   carries `NET_BIND_SERVICE` as a file capability, and the written set
>   lacked it, so the exec failed with `Operation not permitted`. A start
>   with it added read `healthy`.
> - **5.** The measured set is `CHOWN DAC_OVERRIDE KILL SETGID SETUID
>   NET_BIND_SERVICE`. `FOWNER` was dropped. `compose.yaml` gives each
>   trial's result. Only `/init` is root, the app user is 65534 and in group
>   24, and the peak during a full DVD rip was 498.5 MiB, so the ceiling is
>   now `1536m`. The baseline stop took 3.4 s with exit code 0.
> - **6.** From a Hicks workstation, the GUI listed the DVD-RW, and a full
>   film ripped to an 8.0 GB `.mkv`, owned 65534:65534. The toolbar ejected
>   the disc.
> - **7.** The film was copied into `movies/` over the share. The *Movies*
>   library on `/media/movies` was added and scanned, and the film played on
>   a television.
> - **8.** The container was removed, and nothing listened on `5800`.
> - **9.** The `igc0.40` tripwire, `TRIPWIRE (issue 223)`, still matched **0
>   packets**.

1. **The 5800 pass.** Create `Allow 5800 to smaug` on Hicks exactly as the
   §0.5 table gives it, as a copy of `Allow 4533 to smaug` with the port
   changed. Read its position from `morpheus` with the §0.6 `pfctl` line: it
   sits above *Block access to CasaBonita* on `igc0.50`. From the monitoring
   host, `nc -z -w3 10.0.40.30 5800` is refused.
2. **Confirm the drive.** In the TrueNAS shell, the DVD-RW is still the sg
   node `.env.example` names. The numbers follow probe order, so a changed
   drive or controller can move them:

   ```bash
   ls /sys/class/scsi_generic/*/device/block/
   ls -l /dev/sr0 /dev/sg3
   ```

   The line naming `sr0` must be `sg3`. If it is not, change
   `MAKEMKV_SG_DEVICE` in `.env.example` in a commit **before** going on,
   and never point it at an sg node whose block device is `sda`, `sdb` or
   `sdc`. Note the group of both nodes for step 5.
3. **The directories**, as root on this host:

   ```bash
   install -d -m 0755 -o 65534 -g 65534 /mnt/erebor/apps/makemkv/config
   mkdir -p /mnt/erebor/media/rips /mnt/erebor/media/movies \
     && chown 65534:65534 /mnt/erebor/media/rips
   ```

   `rips/` is where MakeMKV writes, and `movies/` is the Jellyfin library.
   Both are in `erebor/media`, so moving a rip from one to the other is a
   rename.

   **No `chmod` and no `install -m` in `erebor/media`.** It is on the SMB
   preset (§4), which refuses a mode change on its inherited NFSv4 ACL.
   `music/` and `audiobooks/` were made with a plain `mkdir` for the same
   reason. The two folders inherit §5's ACL, and that ACL does two jobs:
   `samwise`'s Modify entry lets `samwise` move rips out of `rips/`, and
   `everyone@` read lets Jellyfin see them. `chown` is what lets MakeMKV,
   as 65534, write into `rips/`. `erebor/apps` is on the Apps preset and
   takes the mode, so the config directory uses `install`, as Jellyfin's
   did.
4. **Start a session** from `/mnt/erebor/apps/converge/HomeLab/stacks/media`. **Use the guarded start in
   *1. Start the ripper* in [`rip-a-disc.md`](rip-a-disc.md), never a bare `up`,** here and for
   every trial in step 5. It starts the container only if the sg node `.env`
   names still belongs to `sr0`, which step 2 read once and a reboot can
   change. Then:

   ```bash
   docker compose ps makemkv
   ```

   `media-makemkv` reads `healthy` inside about a minute. The other services
   are unchanged.
5. **Measure what compose.yaml could only infer,** and write the results in
   its comments as MEASURED, in the commit that fills the Done block below:

   ```bash
   docker exec media-makemkv sh -c 'grep Cap /proc/1/status; ps -o user,pid,comm | head -20'
   docker stats --no-stream media-makemkv
   ```

   - **The capability set.** Remove one capability at a time from `cap_add`,
     `rm -sf`, and start again with the guarded start. **A healthy start is
     not the test**, because some capabilities matter only after start: the
     page answers whether or not the drive opens, and `KILL` matters at
     shutdown. A reduced set passes only if all three of these work:
     - **Rip.** Open a disc, rip a short title into `rips/`, and check the
       file is owned `65534:65534`.
     - **Eject.** Eject from MakeMKV's toolbar.
     - **Stop cleanly.** `time docker compose stop makemkv` returns well
       inside compose's ten-second grace. `docker inspect -f
       '{{.State.ExitCode}}' media-makemkv` is `0`, not `137`, which would
       mean Docker had to SIGKILL it. The last lines of `docker logs
       media-makemkv` show the services stopping in order.

     Record the set that passed all three, and the trial that failed for each
     capability kept.
   - **The user.** MakeMKV and the front end run as `65534`, and only
     `/init` is root.
   - **The device groups.** `/dev/sr0` and `/dev/sg3` inside the container
     carry the groups from step 2, and the app user is in them. That is what
     lets MakeMKV open the drive.
   - **Memory.** RSS idle with a disc open, and the peak during a rip.
     Replace the 2g ceiling with three times the peak.
6. **Prove the reach.** From a Hicks workstation, open
   `http://10.0.40.30:5800`. MakeMKV's window appears, and its drive list
   shows the DVD-RW. Rip one disc by [`rip-a-disc.md`](rip-a-disc.md), and
   confirm the file in `rips/` is owned `65534:65534`.
7. **Add the Jellyfin library.** In Jellyfin's dashboard, **Libraries → Add
   Media Library**: content type *Movies*, folder `/media/movies`. Move the
   test rip there over the share, scan, and play it on a television.
8. **End the session**, as every session ends:

   ```bash
   docker compose rm -sf makemkv
   ```

   No container is left, so the container-state collector of §6.9 has
   nothing to report. The label `homelab.logs=off` would skip it anyway.
9. **Re-read the tripwire** from `morpheus`: the `igc0.40` packet count is
   still **zero**. Then change this section, §0.5's row and the current-state
   documents from *specified* to *created*, in one commit, the way `4533`
   was.

### §6.12 — Turn TrueNAS Connect off

[ADR-0133](../adr/0133-turn-truenas-connect-off-on-smaug.md). TrueNAS
Connect was on from the first boot, and nothing in this repository set it up
or tests it. Prometheus is this host's paging path: `ZpoolVdevNotOnline`,
`ZpoolNotOnline` and the `SmartDrive*` rules, from §6.4 and §6.8.

1. **Prove the paging path first, for this host and as far as the phone.**
   A sample proves less than it looks: node_exporter re-serves a textfile's
   last contents after its cron job stops, so a series can be present and
   stale. On the monitoring host's Prometheus:
   - **Coverage.** `up{instance="smaug"}` is `1`.
     `count(homelab_smart_healthy{host="smaug"})` is `3`: both Exos and the
     boot SSD. `homelab_zpool_vdev_state{host="smaug",pool="erebor"}` names
     both of the mirror's leaves.
   - **Freshness.** Run
     `time() - node_textfile_mtime_seconds{instance="smaug",file=~".*(smart|zpool)-state-.*"}`.
     The `smart-state` file must be under `172800` (two days) and the
     `zpool-state` file under `600` (ten minutes). Neither `SmartStateStale`
     nor `ZpoolVdevStateStale` may be firing. Those two rules are what make
     a quiet collector loud.
   - **Delivery.** The `Watchdog`'s daily notification has reached the phone
     in the last day. If it has not, or the external heartbeat check has
     never been seen to go red, run *Confirming it actually works* in
     [`verify-the-alert-path.md`](verify-the-alert-path.md) first.

   If any of these fails, fix it before turning off the other channel.
2. **Turn it off in the UI.** Open TrueNAS Connect's settings in the web
   UI, disable the service and remove the registration. Then, in the
   vendor's TrueNAS Connect portal, remove `smaug` from the account.
3. **Read it from the console shell**:

   ```bash
   midclt call tn_connect.config | python3 -c 'import sys,json;d=json.load(sys.stdin);print(d["enabled"],d["status"])'
   ```

   It prints `False` and a status that is not `CONFIGURED`.
4. **The certificate goes.** **Credentials → Certificates**: no
   `truenas_connect_*` entry is left. If one is, delete it. The UI's own
   certificate, under System → General → GUI, is unchanged.
5. **Record it here**: the date and the two readings.

> **Done 2026-11-25.** Step 1 passed on the monitoring host, and the
> `Watchdog`'s daily notification had reached the phone. The service was
> disabled in the UI and `smaug` was removed from the vendor's portal.
> Step 3 printed `False DISABLED`. Step 4: Certificates lists
> `truenas_default` alone, valid to 2027-10-17, and the UI still uses it.

### §6.13 — Close the web UI, the announcements and the vendor checks

The firewall keeps other segments off everything but the passes in
[`network.md`](../network.md). It cannot keep CasaBonita off, because the
televisions and consoles share `smaug`'s broadcast domain
([`security.md`](../security.md)). The read-only audit of 2026-11-13 found
the web UI on `0.0.0.0` with no allowlist and plain HTTP on `80` with no
redirect, and `smaug` announcing itself to the segment by NetBIOS (as
`truenas`), mDNS and WS-Discovery. Hicks mounts the share by address (§5),
because discovery does not cross segments, so those announcements reach only
the televisions and consoles. It also found two vendor contacts on:
TrueNAS's usage collection, and Docker's image-update check. The image pins
are digests and Dependabot tracks them in this repository, so the check can
only ever offer a hand-update that would drift from `compose.yaml`. With
§6.12 and this section done, ADR-0133's sentence holds: `smaug` starts no
connection but to its gateway's NUT server, its time and name servers, and
the registries its pulls come from. All of it was decided 2026-11-24.

1. **Check the televisions first.** If a television opens the `media` share
   over SMB, rather than playing through Jellyfin, point it at the address,
   `smb://10.0.40.30/media` or `\\10.0.40.30\media`, and play one file
   from it. After step 3 it can no longer find the share by browsing.
2. **The web UI.** *System → General Settings → GUI → Settings*: add
   `10.0.50.0/24`, Hicks, to the allowed IP addresses, and turn on the HTTP
   to HTTPS redirect. Save from a Hicks workstation, then reload the UI from
   that workstation: it must still load. If the allowlist shuts the UI out,
   undo it over SSH from `desktop-02`, which the allowlist does not govern:
   `midclt call system.general.update '{"ui_allowlist": []}'`.
3. **The announcements.** *Network → Global Configuration → Service
   Announcement*: clear **NetBIOS-NS**, **mDNS** and **WS-Discovery**.
4. **The vendor checks.** In the same GUI settings as step 2, clear
   **Usage Collection**. In the Apps settings, turn off the check for Docker
   image updates.
5. **Read it from the console shell:**

   ```bash
   midclt call system.general.config | python3 -c 'import sys,json;d=json.load(sys.stdin);print(d["ui_allowlist"],d["ui_httpsredirect"],d["usage_collection"])'
   midclt call network.configuration.config | python3 -c 'import sys,json;print(json.load(sys.stdin)["service_announcement"])'
   midclt call docker.config | python3 -c 'import sys,json;print(json.load(sys.stdin)["enable_image_updates"])'
   ```

   They print `['10.0.50.0/24'] True False`, all three announcements
   `False`, and `False`.
6. **The share and the services still answer.** From a Hicks workstation,
   §5's `samwise` mount still opens, and Jellyfin, Navidrome and
   Audiobookshelf still load. On the monitoring host, `up` for
   `instance="smaug"` is still `1`.
   The allowlist must refuse the API as well as the UI. A test from `smaug`
   proves nothing, since it admits its own address, so send one request from
   `morpheus`'s CasaBonita address and one from a Hicks workstation:

   ```bash
   ssh admin@10.0.99.1 "curl -sk --interface 10.0.40.1 -o /dev/null -w '%{http_code}\n' https://10.0.40.30/api/v2.0/system/info"
   ```

   ```bash
   curl -sk -o /dev/null -w '%{http_code}\n' https://10.0.40.30/api/v2.0/system/info
   ```

   The first prints `403`: the allowlist refused it. The second prints `401`:
   the API answered and asked for a key.
7. **Record it here** with the date and the readings. Then turn
   `security.md`'s CasaBonita paragraph, which names this section, into the
   past tense in the same commit.

> **Done 2026-11-25**, through `midclt` from a session on the box rather than
> the UI. Step 1: no television opens the share over SMB; they play through
> Jellyfin. The only SMB session open beforehand was `samwise`'s, from a
> Hicks workstation. Step 5 printed `['10.0.50.0/24'] True False`,
> `{'netbios': False, 'mdns': False, 'wsd': False}` and `False`. Step 6: from
> a Hicks workstation the `samwise` mount wrote and deleted a file and the UI
> answered `200` over HTTPS; on the box, Jellyfin, Navidrome and
> Audiobookshelf answered their health endpoints; `up{instance="smaug"}` read
> `1`. From Hicks, `80` times out: no Hicks pass names it, so HTTPS is the
> only way to the UI from there.
>
> **The API checked 2026-11-30**, the half of step 6 that the record above
> did not cover. From `morpheus` with source `10.0.40.1` the API answered
> `403`; from `desktop-02` on Hicks it answered `401`. So the allowlist holds
> `ClaudeCode2` ([ADR-0139](../adr/0139-keep-the-mcp-servers-api-key-on-smaug.md))
> to Hicks, and the question that ADR left open is answered.

### §6.14 — Add cdrip, the audio-CD ripper

[ADR-0147](../adr/0147-build-the-cd-ripper-on-smaug-from-debians-whipper.md).
`cdrip` is whipper, in `compose.yaml` behind the `cd` profile, built on this
host from `cdrip/Dockerfile`. It shares MakeMKV's drive and its two device
variables, and it is run once per CD, never started by `up -d`. §6.11 must be
done first: it read the drive's nodes and made `rips/`.

> **Trial 2026-11-28, before this section existed.** A compose project of its
> own, `cdrip-trial`, built the same Dockerfile and ripped a 13-track, 54-minute
> CD as 65534 with group 24 and no capabilities. `drive analyze` found the
> audio cache defeatable, and `offset find` found **+6**. Both were written to
> `apps/cdrip/config`, which step 2 keeps. Every track was AccurateRip-accurate,
> at confidence 193 to 196. The table-of-contents pass took 7 minutes and the
> rip 19. Memory peaked at 106.5 MiB. The first rip died on `chmod` in
> `erebor/media` (`aclmode=restricted`), which `cdrip_copymode.py` fixes. These
> are the numbers in `compose.yaml`. The trial is not the deploy, which is
> below.

1. **Confirm the drive**, as §6.11 step 2 does: the line naming `sr0` is
   still `sg3`, and both nodes are group `24`, which `.env.example` gives as
   `CDROM_GID`:

   ```bash
   ls /sys/class/scsi_generic/*/device/block/
   stat -c '%n %g %G' /dev/sr0 /dev/sg3
   ```

2. **The directories**, as root:

   ```bash
   install -d -m 0755 -o 65534 -g 65534 /mnt/erebor/apps/cdrip/config
   mkdir -p /mnt/erebor/media/rips/music /mnt/erebor/media/music \
     && chown 65534:65534 /mnt/erebor/media/rips/music
   ```

   **No `chmod` in `erebor/media`**, for §6.11 step 3's reason. If the trial's
   `apps/cdrip/config` exists, this leaves its `whipper.conf` in place.
3. **Build.** The converge checkout holds the two `cdrip/` files, and every
   deploy builds the image. To build and check it by hand:

   ```bash
   cd /mnt/erebor/apps/converge/HomeLab/stacks/media
   docker compose build --pull cdrip
   docker compose --profile cd run --rm cdrip --version
   docker compose --profile cd run --rm --entrypoint python3 cdrip \
     -c 'import shutil; print(shutil.copymode.__module__)'
   ```

   The build takes about 90 seconds. The second command prints whipper's
   version, and the third prints `cdrip_copymode`: the patch loaded. Anything
   else, or an `Error processing line 1 of …cdrip_copymode.pth` above the
   version, means whipper runs unpatched and the first rip dies on `chmod`.
   The other services are unchanged.

   > **The first build, 2026-11-29, loaded no patch.** `--version` printed
   > `whipper 0.10.0` under a `PermissionError` on `cdrip_copymode.py`. A
   > file root fetches into `erebor/apps` inherits the dataset's ACL and is
   > `0770 root:root`; `COPY` kept that mode, and 65534 could not read it.
   > The trial had built from files owned by `gerrrt`, `0644`. The `COPY` now
   > sets `--chmod=0644`, and the third command above is the check that would
   > have caught it.
4. **The drive's settings.** If step 2 found no `whipper.conf`, measure the
   drive with a CD in it. `offset find` needs a pressing that AccurateRip
   knows, so use a well-known album:

   ```bash
   docker compose --profile cd run --rm cdrip drive analyze
   docker compose --profile cd run --rm cdrip offset find
   ```

   The first says the cache can be defeated, and the second finds `+6`.
   Then make whipper write `_` for the characters Windows refuses in a
   name (`: " * < > ? \ |`). Without it, an album such as *Vault: Greatest
   Hits* gets a folder the share shows Explorer as `VUOTJ5~2`, which will
   not open. The setting goes in a `[main]` section, which `drive analyze`
   and `offset find` do not write. Appending keeps the file's owner, which
   `sed -i` would not:

   ```bash
   f=/mnt/erebor/apps/cdrip/config/whipper/whipper.conf
   if grep -q '^path_filter_vfat' "$f"; then echo "already set"
   elif grep -q '^\[main\]' "$f"; then echo "STOP: add path_filter_vfat = True under [main] by hand"
   else cp -p "$f" "$f.bak" && printf '\n[main]\npath_filter_vfat = True\n' >> "$f"; fi
   ```

   Either way, `cat /mnt/erebor/apps/cdrip/config/whipper/whipper.conf`
   shows `defeats_cache = True`, `read_offset = 6` and
   `path_filter_vfat = True`.
5. **Rip one CD** by [`rip-a-disc.md`](rip-a-disc.md)'s *An audio CD*,
   guard included. The run ends `rip accurate` on every track that
   AccurateRip knows, the files in `rips/music/` are owned `65534:65534`, and
   the tray opens.
6. **Prove it in Navidrome.** Move the album into `music/` over the share,
   let Navidrome's next scheduled scan find it, and play a track from a phone.
7. **Record it here** with the date and the readings, and say in the
   `stacks/media/README.md` paragraph that §6.14 is done.

> **Done 2026-11-29.** Step 1: `sg3` still names `sr0`, and both nodes are
> group `24`. Step 2 found the trial's `apps/cdrip/config` in place. Step 3:
> §6's block, with the two `cdrip/` files, fetched from `f17c8cc3`, every
> sha256 matched, and `.env` gained only the four `CDRIP_…` and `CDROM_GID`
> lines. The first build loaded no patch, for the reason the note under step
> 3 gives. With `COPY --chmod=0644`, `--version` printed `whipper 0.10.0` with
> no error, and the check printed `cdrip_copymode`. Step 4:
> `whipper.conf` held the trial's `read_offset = 6` and the defeated cache, so
> nothing was measured again. Step 5: a 13-track, 45-minute compilation, *The
> Best of George Harrison* (Nimbus pressing, 1987), ripped through the guard.
> Every track was `rip accurate`, at confidence 14 of 72 to 78, the log ends
> *All tracks accurately ripped* and *No errors occurred*, the files are
> `65534:65534`, and the tray opened. Step 6: the album was moved into
> `music/`, and a track from it played in Navidrome on a phone.

## §7 — Verify

> **As of 2026-09-19:** the monitoring-host line holds in both halves, the
> QSV transcode passed (§6.1), `zpool status erebor` is `ONLINE` with no
> errors, `up{job="node",instance="smaug"}` reads 1, and the tripwire and
> the rule order were re-read from `morpheus` after the stack came up:
> 143,780 evaluations, **0 packets**, all four passes still above the block.
> **Port 15 re-read in the switch UI the same evening: VLAN 40, PVID 40,
> untagged only.** **A television on CasaBonita played something on the
> evening of 2026-09-19**, read by the operator on the screen and with no
> firewall rule in the path — this line had been claimed once earlier that
> day and withdrawn within the hour, so this is the reading and that was not.
> **Both extended self-tests completed without error**, read at the console
> on 2026-09-20 with `smartctl -l selftest`: `sda` (`ZVTBS4NL`) logged the
> completion at lifetime hour 25, `sdb` (`ZVTBSDL3`) at 26, no LBA of first
> error on either. They were at 10 % remaining the evening before and 20 %
> through at six lifetime hours that morning. The result is in
> [`hardware.md`](../hardware.md)'s Exos entry, and it was the last line of
> this list: **every line below is read**, and
> [#413](https://github.com/Gerrrt/HomeLab/issues/413) closed on it.
>
> **2026-09-20: the `zpool status erebor` line below stopped being true the
> evening before.** `sdb` (`ZVTBSDL3`) FAULTED at 20:55 PDT on 2026-09-19, at
> about lifetime hour 27 and an hour after the self-test above completed
> clean, and node_exporter stopped answering nine minutes earlier, so
> `up{job="node",instance="smaug"}` reads 0 as well. The pool runs on
> `ZVTBS4NL` alone. [`replace-the-nas-disk.md`](replace-the-nas-disk.md) is
> the procedure. Its step 2 — the copy off this host — was §6.2, and §6.2
> ran on 2026-09-20: set `20260920T060234Z`, `jellyfin.db` present, hashed
> on `oracle`, the timer installed;
> [#484](https://github.com/Gerrrt/HomeLab/issues/484) closed on it. The
> tray can be touched. The return was opened on 2026-09-20 and the seller's
> choice is what the swap now waits on.
> [#558](https://github.com/Gerrrt/HomeLab/issues/558) carries the swap.
>
> **2026-09-29: the `zpool status erebor` line is true again.** `ZVTLQEZ7`
> replaced `ZVTBSDL3` on the chipset's ports, with the MegaRAID out. The
> resilver ran 1.99 GiB in 23 s, and the scrub repaired 0 B with 0 errors.
> `up{job="node",instance="smaug"}` reads 1, and no alert or silence is
> left for the host.
> [`replace-the-nas-disk.md`](replace-the-nas-disk.md) steps 5 and 6 have
> the readings.

- A television on CasaBonita finds Jellyfin and plays something **without** any
  firewall rule being involved
- A Hicks workstation reaches `https://10.0.40.30` and `http://10.0.40.30:8096`,
  and — once §6.5 and §6.6 have run — a Hicks phone reaches
  `http://10.0.40.30:13378`, and plays a track through a Subsonic app pointed
  at `http://10.0.40.30:4533`
- The monitoring host reaches `9100`, `22` for §6.2's pull, and `8096` for the
  Jellyfin probe (§0.5), and **nothing
  else**. Both halves are checkable now: `443`, `13378`, `4533`,
  `445`, `5800` and `2049` must be refused from the monitoring host, and
  `node_exporter` must be answering — §6.1 is what stands it up, and
  [#256](https://github.com/Gerrrt/HomeLab/issues/256) settled that it is
  `node_exporter` rather than TrueNAS's own endpoint. `up{job="node"}` should be
  `1`, labelled `instance="smaug"` rather than an address
- `make backup-nas ARGS=--list` on the monitoring host shows a **complete**
  set, and the nightly `verify-backups` has passed at least once since (§6.2)
- `ether17` on the CRS326 reads PVID **40**, untagged, with `smaug`'s MAC learned on it
  in VLAN 40 — read in the switch UI, and **not** inferred from the host having
  an address (§0.2b)
- The `igc0.40` tripwire's **packet** count is **still zero** — its evaluation
  count will have climbed, and that is not a finding
- `zpool status erebor` is `ONLINE` with no errors
- Both Exos self-tests from §2 completed without error
- `homelab_smart_devices{host="smaug"}` reads **3** from the monitoring host,
  and `SmartDriveBadSectors` is quiet on the boot SSD at its recorded 4
  (§6.4), and nothing else on `smaug` fires. On 2026-09-21 `/dev/sdb`'s 850
  pending sectors were the one thing firing; that disk was replaced on
  2026-09-29

## §8 — What this leaves open

- **No spare.** `ZVTBSDL3` FAULTED on 2026-09-19. The mirror was one disk
  until `ZVTLQEZ7` resilvered in on 2026-09-29
  ([`replace-the-nas-disk.md`](replace-the-nas-disk.md),
  [#558](https://github.com/Gerrrt/HomeLab/issues/558)). The next fault
  takes the same ten days unless a drive is already on the shelf. Two bays
  is all the chassis gives, so a spare would be a cold one. That is the
  question the disk runbook's open list leaves unasked.
- **[#255](https://github.com/Gerrrt/HomeLab/issues/255)**, the residual saying
  this host ships no logs, which is true the day it exists.
- **[ADR-0027](../adr/0027-defer-proxmox-backup-server-until-there-is-somewhere-to-send-it.md)'s
  PBS**, whose sync job wants another PBS instance — on TrueNAS that is PBS in
  a VM or a change to an NFS/SMB datastore.
  [#485](https://github.com/Gerrrt/HomeLab/issues/485) carries it. **Decided
  2026-09-23:** the NFS datastore, with PBS itself on `Saruman`
  ([ADR-0053](../adr/0053-run-pbs-on-saruman-with-its-datastore-on-smaug-over-nfs.md)).
  On this host that means a dataset `erebor/pbs` with `atime` on, owned by
  uid and gid 34, an NFSv4 share to `10.0.30.80` alone, and a daily
  snapshot task keeping fourteen. **Done 2026-10-03**: all three exist, and
  `golem` has made its datastore on the share
  ([`build-the-backup-guest.md`](build-the-backup-guest.md)). **A 4 TiB quota
  on it**, decided 2026-11-24, was set 2026-11-25 by that runbook's §3.
- **Offsite** — owned, since 2026-09-20. §6.2 gets the media tier's state off
  `smaug`, onto the monitoring host and onto `oracle`, and every one of those
  copies is on the same shelf under the same roof — the position the volume
  sets and the firewall export are in. [ADR-0048](../adr/0048-carry-the-estates-backup-sets-with-the-second-recipient.md)
  sends the newest of each beyond it, on the offsite drive since
  [ADR-0132](../adr/0132-carry-the-offsite-copy-on-the-spare-drive.md), by
  [`copy-the-backups-offsite.md`](copy-the-backups-offsite.md).
- **SMART runs**, since §6.4 was done on 2026-09-21; and
  **patch state is decided and will not run**, by
  [ADR-0047](../adr/0047-collect-smaug-smart-through-a-root-cron-and-the-textfile-collector.md),
  which closed [#483](https://github.com/Gerrrt/HomeLab/issues/483). The
  vdev-state textfile [`replace-the-nas-disk.md`](replace-the-nas-disk.md)
  asked for rides the same mechanism. It is §6.8, built under
  [#744](https://github.com/Gerrrt/HomeLab/issues/744), and runs every five
  minutes since that section was done on 2026-10-02.
