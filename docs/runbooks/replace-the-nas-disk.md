# Runbook: Replace a disk in `erebor`

**One faulted Exos, two trays and no spare, and a dataset that had no copy
anywhere else — so the copy came first, on 2026-09-20, and the tray waited
for the copy, the wipe and the return label. Done 2026-09-29; the steps
below are what a second fault would follow, read as step 1's note says.**

> **Status — 2026-09-29: done. `erebor` is a whole mirror again, on the
> chipset, with the MegaRAID out.** The replacement is `ZVTLQEZ7`, a
> refurbished drive bought outright once the return came back as a refund.
> FARM read 0 power-on hours and 0 on every error count before it was used.
> `ZVTBS4NL` moved to the chipset first and the pool imported there
> `DEGRADED`, as it had been on the card. Then Replace resilvered 1.99 GiB in
> 23 s and the scrub repaired 0 B with 0 errors, at 13:52 and 13:56 PDT.
> Every line of step 6 reads true. The readings are in the *Done* note under
> step 5. The long self-test on the new disk waited for `smaug`'s memory to
> go in, so that no shutdown aborted it. The memory went in the same day,
> 2026-09-29, but no result of the test is recorded yet: its result is a
> line in [`hardware.md`](../hardware.md), which still reads *not yet read*.
>
> **Status — 2026-09-22: steps 1–4 are done and the runbook waits for a
> drive.** Step 4 ran on 2026-09-22: `ZVTBSDL3` was offlined, wiped by the
> fallback path (shred stopped at 93 GiB for time, then `dd` over each
> end), pulled and shipped on eBay's label. Seagate says no warranty, so
> the return is the only remedy. `erebor` now reads **`DEGRADED`** on
> `ZVTBS4NL` alone, and `ZpoolNotOnline` sees that. It is silenced for
> `state=degraded` only until the replacement resilvers; see step 4's
> note. The seller has not yet chosen refund or replacement, and step 5 is
> what happens when a drive arrives, from the seller or from a purchase.
> What follows is the record as it stood through step 3.
>
> | When (PDT, 2026-09-19) | What |
> | --- | --- |
> | 20:46 | `up{job="node",instance="smaug"}` went 1 → 0 and stayed there. TCP 9100 still accepts; `GET /metrics` never returns — `curl -m 30` gives up with exit 28. A collector is blocked behind the faulted device. |
> | 20:50 | `InstanceDown` firing, critical, routed to `urgent`. Still firing. |
> | 20:55 (03:55 UTC 2026-09-20) | TrueNAS: *"Pool erebor state is ONLINE: One or more devices are faulted in response to persistent errors. Sufficient replicas exist for the pool to continue functioning in a degraded state. Disk ST18000NM003D-3DL103 ZVTBSDL3 is FAULTED"* |
>
> `ZVTBSDL3` is `sdb`, at about **lifetime hour 27** — one day after it
> arrived, and about an hour after the extended self-test
> [`build-the-nas.md`](build-the-nas.md) §2 started had completed without
> error at hour 26. The other half of the mirror, `ZVTBS4NL` (`sda`), carries
> everything.
>
> **`erebor/apps` had zero copies off `smaug` when this was written.**
> `scripts/backup-nas.sh` had merged on 2026-09-19
> ([#554](https://github.com/Gerrrt/HomeLab/pull/554)), but on the
> monitoring host `backups/nas` did not exist, `homelab-backup-nas.timer`
> was not installed, `ssh frodo@10.0.40.30` was refused, and §6.2 was marked
> *Not yet done*. That was step 2, and it was why the tray waited.
> **Done 2026-09-20, path A:** §6.2 steps 1–8 ran; the first set is
> `20260920T060234Z` — 76 entries, `./data/jellyfin.db` present, Jellyfin
> never stopped — copied to `oracle` and hashed there in the same run,
> `make verify-backups` re-read it, and the timer is installed.
> [#484](https://github.com/Gerrrt/HomeLab/issues/484) closed on it, so the
> tray no longer waits on this.
> [#558](https://github.com/Gerrrt/HomeLab/issues/558) carries the swap.
>
> **Step 1 read at the console, 2026-09-19 23:19 PDT. It is the drive, and
> the return is the answer.** `zpool status -v erebor`: pool `ONLINE`,
> `mirror-0` `ONLINE`, the `24c4970d…` leaf `FAULTED` with **3 read, 99
> write, 0 checksum** errors, "too many errors", `errors: No known data
> errors`. `dmesg` from 20:47:12 onward is one shape only: `Sense Key: Not
> Ready`, *Logical unit not ready, cause not reportable*, commands timing
> out at 60 s and aborted, a target reset that succeeded and changed
> nothing, reads and writes failing at sector 0, at 2080, and at the far end
> of the disk alike — the drive going away, not the path. No link resets, no
> `SError`, no CRC. SMART at lifetime hour 32: overall `PASSED`, **850
> pending and 850 offline-uncorrectable sectors** where both read 0 on
> 2026-09-18, `Command_Timeout` normalised to **1**, no reallocations, error
> log empty, the extended self-test still logged as completed clean at hour
> 26. FARM says which head: **all 850 reallocation candidates are on head
> 5**, 124 command timeouts, 179 hardware resets, 12 V and 5 V rails inside
> spec, 28 °C. The fault was at about **lifetime hour 27**, one hour after
> the self-test that passed.
>
> **The exporter came back on `docker restart media-node-exporter`** at
> 23:26 PDT (06:26 UTC 2026-09-20): `/metrics` in 46 ms, every collector
> reporting success, `up` back to 1 on the next scrape, `InstanceDown`
> resolved. **And that is the problem.** The kstat behind
> `node_zfs_zpool_state` reads `online` for `erebor` — the pool state, which
> `zpool status` also prints as `ONLINE` — so `ZpoolNotOnline` sees nothing,
> and from 23:27 PDT **no alert in the estate is firing for a mirror running
> on one disk.** The only thing that noticed is TrueNAS's own alert — and it
> reached further than the web UI, which this block said until 2026-09-20:
> TrueNAS Connect emailed it to the operator's mailbox at 03:55:49 UTC, 37 s
> after it fired, and it was read there the next day. That mailbox path is
> gone: TrueNAS Connect was turned off on 2026-11-25
> ([ADR-0133](../adr/0133-turn-truenas-connect-off-on-smaug.md)).

`smaug` is the TrueNAS host at `10.0.40.30` on CasaBonita, which is terminal
outward ([ADR-0016](../adr/0016-open-casabonita-inward-and-keep-it-terminal-outward.md)):
the monitoring host reaches `9100` and, since §6.2 was done on 2026-09-20,
`22`, and nothing else. So the console steps below are done **at the machine** (option 8, *Open
Linux Shell*) or in the TrueNAS UI at `https://10.0.40.30` from a Hicks
workstation, and the monitoring host's part is reading the result. The pool
is a mirror of two Seagate Exos X20 18 TB in the TS150's two 3.5" trays,
on the chipset's SATA ports since 2026-09-29: `ZVTLQEZ7` and `ZVTBS4NL`, read
as `sda` and `sdb` that day. During the 2026-09 fault, on the MegaRAID, `sda`
was `ZVTBS4NL` and `sdb` the failed `ZVTBSDL3`: **the serial on the drive
label settles which tray is which, not the letter** — letters are assigned
at enumeration and a reboot can swap them.

## Why this is urgent, and why it is not an emergency

Urgent: a mirror of two with one device out has no redundancy. Everything on
`erebor` is on one spinning disk, and `erebor/apps` — Jellyfin's users,
watch history, resume positions, and its password hashes — is the half
[ADR-0008](../adr/0008-place-services-by-data-trust.md) ruled irreplaceable
and it is on nothing else. The return clock is running too: the pair was
delivered on 2026-09-18 and the eBay Money Back Guarantee is thirty days from
delivery, so a return has to be opened by **2026-10-18**.

Not an emergency: the pool is serving, `erebor/media` is replaceable by
decision (§4 of the build runbook), and with two trays and no spare there is
nothing that can be done today that adds redundancy — the pool runs on
`ZVTBS4NL` alone until a replacement drive is in the house, whatever the
order of the steps. That is the argument for doing the copy carefully rather
than the swap quickly. (The return clock and the dates above are the 2026-09
fault's.)

## 1. Triage at the console, and get the exporter back

> **The steps below are written around the 2026-09 fault**: `ZVTBSDL3` on
> `sdb`, the MegaRAID and an eBay return. For a new fault, read each for
> whichever leaf `zpool status` shows not `ONLINE`, find its device by
> serial, and skip what was about the card: the pool has been on the
> chipset's AHCI ports since 2026-09-29, and the card is on the shelf.

At the console, before anything else, and every reading goes into the
status block above:

```bash
zpool status -v erebor
```

Record the pool's `state:` line verbatim. TrueNAS's alert said the pool is
`ONLINE` with a `FAULTED` leaf; if `zpool status` says `DEGRADED`, the
kstat `node_zfs_zpool_state` reads will say so too and `ZpoolNotOnline` can
see it. If it also says `ONLINE`, the pool-level metric cannot see a faulted
mirror leaf at all, and `ZpoolVdevNotOnline` is the alert that does
([#744](https://github.com/Gerrrt/HomeLab/issues/744),
[`build-the-nas.md`](build-the-nas.md) §6.8).

```bash
readlink /sys/block/sdb
dmesg -T | grep -iE 'ata[0-9]|sdb'
```

The `readlink` names the `ataN` port `sdb` is on, so the `dmesg` lines can
be matched to it. Two shapes, read differently:

- **`hard resetting link`, `SError`, `link is slow to respond`, `failed
  command: READ FPDMA QUEUED` with a status of `DRDY` and no media error** —
  the path, not the platter: cable, port, or power. §1 of the build runbook
  records that this supply has no 3.3 V on pin 3, so the Power Disable trap
  does not apply, but a data cable seated on the day the drive went in is a
  real suspect. Power down, reseat both connectors on that drive, power up,
  `zpool clear erebor`, and watch `zpool status` for an hour. If it stays
  clean, this runbook ends at step 6 with a cable named instead of a disk.
- **`UNC`, `media error`, `I/O error`, `Buffer I/O error on dev sdb`** —
  the platter. Continue.

```bash
smartctl -a /dev/sdb
smartctl -l selftest /dev/sdb
smartctl -l farm /dev/sdb
```

`SMART overall-health`, `Reallocated_Sector_Ct`, `Current_Pending_Sector`,
`Offline_Uncorrectable`, and the *SMART Error Log* are the lines. All four
read `0` and `PASSED` on 2026-09-18 and the self-test log read clean at
hour 26; what has changed since is the finding. `-l farm` is for the hours
counter, so the lifetime hour of the fault is a number rather than an
estimate.

Then the exporter. Its container is `media-node-exporter`
([`stacks/media/compose.yaml`](../../stacks/media/compose.yaml)). Restart it
even if `docker ps` says `healthy`. The healthcheck probes `/`, which keeps
answering while a collector is blocked on the device and `/metrics` never
returns. That is how it read `healthy` for 2 h 40 min on 2026-09-19. Nothing
restarts it on its own, and that was decided rather than overlooked
([#570](https://github.com/Gerrrt/HomeLab/issues/570)): on `smaug`,
`InstanceDown` is the page for a hung exporter, and this is the fix:

```bash
docker restart media-node-exporter
```

and from the monitoring host:

```bash
curl -s -m 15 http://10.0.40.30:9100/metrics | grep 'node_zfs_zpool_state{.*zpool="erebor"' | grep ' 1$'
```

If it answers, `up` returns to 1 on the next scrape and the pool-state rule
is live from that scrape on. If it hangs again, the collector is blocked
behind the device and will stay blocked until step 4 takes the device out;
say so in the status block. **Do not silence `InstanceDown`**: while the
exporter is down it is the only signal there is, and Alertmanager's inhibit
rule means a silence on it hides nothing else. **Do not disable the zfs
collector** to make the scrape green — a green scrape with no pool state is
worse than a red one.

## 2. Copy `erebor/apps` off, before anything touches a tray

Path A is the design, and it is preferred: do
[`build-the-nas.md`](build-the-nas.md) §6.2 steps 1–6, then on the
deployment checkout of the monitoring host:

```bash
make backup-nas && make backup-nas ARGS=--list && make verify-backups
```

and §6.2 step 7, `make install-timers`, once the first pull has passed, so
this copy is the first of a series rather than the only one.

> **Done 2026-09-20 for this fault, by path A.** The set is
> `20260920T060234Z`, on the monitoring host and on `oracle`; the timer's
> next run is Sat 2026-09-26 03:30 UTC.

Path B is for the evening §6.2 cannot be done. A USB stick at the console,
reading from the **newest snapshot** (§4.1) so that Jellyfin never stops and
the SQLite files are captured at one instant:

```bash
lsblk
mkdir -p /mnt/usb && mount /dev/sdX1 /mnt/usb
ls -1 /mnt/erebor/apps/.zfs/snapshot/
tar --numeric-owner -czf "/mnt/usb/erebor-apps-$(date -u +%Y%m%dT%H%MZ).tar.gz" \
  -C /mnt/erebor/apps/.zfs/snapshot/<newest> . && sync
tar -tzf /mnt/usb/erebor-apps-*.tar.gz | grep 'jellyfin/config/data/jellyfin.db'
umount /mnt/usb
```

`sdX` is the stick — `lsblk` shows it as the device that is neither an
18 TB Exos nor the 223.6 G boot SSD — and the `grep` is the sentinel
that #554 chose: no `jellyfin.db` in the listing, no backup. Say plainly what
path B is: **plaintext, on a stick, including Jellyfin's password hashes.**
It is encrypted on the monitoring host or destroyed the day path A exists,
and it does not leave the house in between.

## 3. Start the return, and decide the replacement

The pair is eBay item
[237056026029](https://www.ebay.com/itm/237056026029). Open a return under
the Money Back Guarantee as *item not as described / defective* **before
2026-10-18**; the seller chooses refund or replacement, and either is fine
for the pool. Check Seagate's own warranty at
<https://www.seagate.com/support/warranty-and-replacements/> — the form
wants the serial and the **BPID** off the drive label, so this is done with
the tray out at step 4; an "0HR" lot may be OEM stock Seagate will not
cover, and the answer, either way, goes in
[`hardware.md`](../hardware.md)'s Exos entry.

> **Done 2026-09-20, as far as this house can do it.** The return was opened
> under the guarantee on 2026-09-20 as *defective*, and eBay says the label
> arrives by **2026-09-24**. The seller has not yet chosen refund or
> replacement, so the decision below is pending on them, not on this
> runbook. Seagate's warranty check could not be done from the console:
> the form asks for the **BPID**, which is printed on the drive label
> between the QR code and *verify.seagate.com* and is in no SMART or FARM
> field, so it is read at step 4 with the tray out — scanning the label's
> QR code opens the verification page with it filled in — and the answer
> is still owed to `hardware.md`. Nothing was bought, so
> [`roadmap.md`](../roadmap.md)'s buy list did not move.

The decision point, and the seller answers it first: a replacement from
the seller means no purchase; a refund, or a return that will take weeks,
means buying an 18 TB outright to close the redundancy gap sooner — and a
purchase means a row in [`roadmap.md`](../roadmap.md)'s buy list in the same
commit, which is its rule. A third drive as a cold spare is the same question asked once more,
and the answer is recorded here when it is made.

Ship the faulted drive only after step 2's copy is verified and step 4's
wipe is done, or its refusal recorded. The pool loses nothing by keeping it
in the tray until the label is in hand; it is contributing nothing.

## 4. Offline, wipe, and ship

This runs now, before any replacement exists, because the return runs that
way round: the seller receives the faulted disk first and chooses afterwards.
The pool is not encrypted (§3 of the build runbook) and the disk held the
library and Jellyfin's password hashes, so it is wiped — or its refusal to be
wiped is recorded — before it goes in the box.

In the UI: **Storage → `erebor` → Manage VDEVs → the disk showing
FAULTED (`ZVTBSDL3`) → Offline.** (TrueNAS 25.10 labels the button
*Manage VDEVs*; this runbook called it *Manage Devices* until 2026-09-29.) Then, at the console, **find the device by
serial and not by letter**, because a reboot can swap `sda` and `sdb`, and
`shred` on the wrong one is the pool:

```bash
lsblk -o NAME,SIZE,SERIAL
smartctl -i /dev/sdX | grep -i serial
```

Only when both read `ZVTBSDL3` for the same `sdX`:

```bash
shred -n 1 -v /dev/sdX
```

One pass over 18 TB is about a day on a healthy drive. On this one, know what
stalling looks like: the fault's `dmesg` was sixty-second command timeouts
and *Logical unit not ready* on reads and writes alike, at sector 0 and at
the far end, so a `shred` whose progress line does not move for minutes is
the drive refusing writes, not a slow pass — and the MegaRAID spends a minute
on each one before it gives up. If it stalls, or never starts:

```bash
zpool labelclear -f /dev/sdX
dd if=/dev/zero of=/dev/sdX bs=1M count=1024 status=progress
dd if=/dev/zero of=/dev/sdX bs=1M count=1024 status=progress \
  seek=$(( $(blockdev --getsz /dev/sdX) / 2048 - 1024 ))
```

That removes the pool labels and the partition table, which is what makes
the disk mountable elsewhere; the data blocks remain, on a drive that would
not read them for its own controller. If the drive takes no writes at all,
the choice — ship it as it is, or keep it and take the refund fight — is the
operator's. Which of the three paths ran, and the date, go in the status
block and in [`hardware.md`](../hardware.md)'s Exos entry either way.

Then **System → Shut Down.** Power lead out, five seconds on the button to
drain the supply, ground yourself (§1 of the build runbook). Pull the tray
whose drive label reads `ZVTBSDL3` — read the label, not the letter — and
slide the tray back empty. **With the label in hand, photograph it and scan
its QR code**: that opens Seagate's verification page with the BPID filled
in, which is the warranty check step 3 could not do from the console, and
the answer goes in [`hardware.md`](../hardware.md). `ZVTBS4NL`'s label is
not read — its tray stays in, because the pool is on it. Leave the `AUX1_FAN` cage fan alone; it is the
airflow over both trays and §1 says why it is not optional. Power on:
`zpool status erebor` still reads `ONLINE` on one member with the other
`OFFLINE` or `REMOVED`, and `lsblk` shows one 18 TB device. Ship on eBay's
label, and the date it shipped goes in the status block.

> **Done 2026-09-22, by the fallback.** Offlined in the UI. `smartctl -i`
> and `lsblk` both put `ZVTBSDL3` at `/dev/sdb`. `shred` wrote at about
> 215 MB/s, which is a day or more for 18 TB, not a stall, and it was
> stopped at **93 GiB** because the box had to go that day.
> `zpool labelclear -f /dev/sdb` refused (*failed to clear label*, because
> the vdev was on `sdb1` and shred had already overwritten the front). Both
> `dd` runs completed, at 233 and 114 MB/s. After that, `wipefs /dev/sdb`
> listed nothing, and `zdb -l /dev/sdb1` found no such device. The drive
> took every write, so this was a choice made for time and not a refusal.
> The data blocks between 93 GiB and the last GiB were never overwritten.
>
> The tray was pulled by its label. Its QR code verifies as a genuine
> 18000 GB drive. Seagate's lookup by serial says **not under warranty,
> contact the place of purchase**, so the eBay return is the only remedy.
> The card's firmware was read in the UEFI setup at the power-on: package
> 24.16.0-0104, firmware 4.660.01-8219
> ([#571](https://github.com/Gerrrt/HomeLab/issues/571)). The drive shipped
> on eBay's label on 2026-09-22.
>
> **What the monitoring saw.** Offlining the leaf changed the pool's own
> state: `zpool status` and the kstat both read **`DEGRADED`**, *"taken
> offline by the administrator"*, `0 0 0` on `52dfceb0…` (`ZVTBS4NL`),
> `No known data errors`. So `ZpoolNotOnline` went pending for the first
> time, a critical page it would repeat every day until step 5. It is
> silenced on `alertname=ZpoolNotOnline, instance=smaug, zpool=erebor,
> state=degraded` for seven days, with a comment beginning `#558`. A second
> disk lost makes the pool `unavail` or `suspended`, which the silence does
> not match, so that still pages. Delete the silence when step 5's resilver
> starts, or re-comment it in place if the seller takes longer than a week.
> A two-hour silence on `InstanceDown` covered the shutdown and was deleted
> once `up` read 1 again. `SmartDriveBadSectors` for `/dev/sdb` stayed
> pending after the reboot on the textfile written before it, and it clears
> when the collector's cron rewrites the file.

## 5. Fit the replacement, resilver, scrub

When a drive arrives — the seller's replacement or a purchase, whichever
step 3 ends in — **and the two SATA data cables have too.**
[ADR-0052](../adr/0052-cable-smaugs-pool-to-the-chipset-and-take-the-megaraid-out.md)
moves the pool off the MegaRAID and onto the chipset's free ports during
this step, and the only cable the trays have is the card's own mini-SAS
breakout, which does not fit the board. Two plain SATA III cables (7-pin,
female both ends, latching, about 50 cm) are what this step waits on besides
the drive. The card's firmware, which this step used to read at POST, was
read on 2026-09-22 and is in [`hardware.md`](../hardware.md).

**First, the surviving drive alone.** Power down as above. Unplug the
breakout from `ZVTBS4NL`, connect it to a free chipset SATA port with one of
the new cables, and take the card out with the breakout still attached.
Power on with the pool still one-legged and check three things:

```bash
lsblk -o NAME,SIZE,SERIAL
dmesg | grep -E 'ahci|ata[0-9]+: SATA link up'
zpool status erebor
```

`ZVTBS4NL` is in `lsblk`, `dmesg` puts it on `ahci` with `SATA link up
6.0 Gbps`, `lspci -nn` no longer lists `1000:005f`, and `erebor` has
imported with that member `ONLINE` and the missing one `OFFLINE` — the same
`DEGRADED` it was in before. ZFS finds its members by label, not by path or
controller, so nothing else should have changed. **If the pool did not
import, or the drive is not on `ahci`:** power down, put the card and the
breakout back exactly as they were, and carry on with the card. Moving a
cable writes nothing. That is ADR-0052's fallback, and `hardware.md` then
records the card as the arrangement by decision.

**Then the replacement.** Power down. Fit it in the tray `ZVTBSDL3` left,
on the same power lead and the second new data cable, to a second chipset
port. Power on, and **check that the new drive is there at all**: `lsblk`
must show a second 18 TB device. On the chipset a new disk appears as
soon as it is powered, with no RAID utility in the way. (On the card, had
the fallback applied, a disk not yet in JBOD shows as *Unconfigured Good*
and the operating system sees nothing; `Ctrl-R` at POST is where it is made
a JBOD.) Then **read the new drive before trusting it**, §2-style:

```bash
smartctl -a /dev/sdX
smartctl -l farm /dev/sdX
```

Serial, firmware, SMART and FARM hours into `hardware.md` — the FARM
counter is the one a reset cannot touch. Then in the UI: **Storage →
`erebor` → Manage VDEVs → expand `mirror-0` → the OFFLINE member → Replace
(in the *ZFS Info* panel) → pick the new disk → Replace Disk**, with Force
left unticked, because a blank disk does not need it. `zpool status erebor` shows `resilver in progress`. A
mirror resilver copies allocated blocks only, so it is hours rather than the
day a full 18 TB would take, and `ZpoolNotOnline` fires for the whole of it
— that is the intended reading, not a fault. When it completes:

```bash
zpool scrub erebor
zpool status -v erebor
```

Wait for the scrub. The status must read `ONLINE` and `errors: No known
data errors` with `0 0 0` on every row. Start `smartctl -t long /dev/sdX`
on the new disk; it takes about 28 hours, and the result is a `hardware.md`
line.

**Then rewrite the SMART textfile by hand**, with the command line in
[`build-the-nas.md`](build-the-nas.md) §6.4 step 2, and do not wait for the
daily cron. The file the exporter serves was written before the swap, and
still describes the old disk. Until
[ADR-0066](../adr/0066-key-smart-series-on-the-port-not-the-letter.md) the
baseline was keyed on the drive letter, and a moved letter made the row match
nothing and page, which is what happened on 2026-09-29 (the note below). It is
keyed on the port now, so a reboot no longer does that, but a new disk on the
same port still inherits the old one's readings until the file is rewritten.

> **Done 2026-09-29.** The drive, the seller's refund and the cables were
> all in hand.
>
> - **Surviving drive alone.** `ZVTBS4NL` went to the chipset on the first
>   new cable, and the card came out with its breakout. At power-on,
>   `ahci 0000:00:17.0` reported 6/6 ports, `lspci -nn` listed no
>   `1000:005f`, and `erebor` imported `DEGRADED`, with `52dfceb0…` `ONLINE`
>   `0 0 0` and `24c4970d…` `OFFLINE`, the same as on the card. The
>   fallback was not needed.
> - **The replacement.** It went in the empty tray on the second cable and
>   was read before the Replace, at 13:46 PDT. `sda` is `ZVTLQEZ7` and
>   `sdb` is `ZVTBS4NL`: **the letters swapped** from the card's order, and
>   the boot SSD stayed on `sdc`. The SATA links read `ata1` and `ata2` at
>   6.0 Gbps for the two Exos and `ata6` at 6.0 for the SSD. `ata5` is at
>   1.5 Gbps: the optical drive went back into the 5.25" cage the same day,
>   for burning discs. The cage fan was checked spinning and the SSD's
>   bracket was checked secure.
> - **The new drive's readings.** SMART `PASSED`, firmware `SN06`. Every
>   count is 0: reallocated, pending, offline-uncorrectable, CRC and command
>   timeouts. The error log is empty and no self-test is logged. FARM reads
>   **0 power-on, 0 spindle and 0 head-flight hours**, 0 reallocated and 0
>   candidates on all 20 heads, and 0 sectors written. The full readings are
>   in [`hardware.md`](../hardware.md).
> - **Replace, resilver and scrub.** The button was *Manage VDEVs*. The
>   resilver finished at 13:52:08 PDT: **1.99 GiB in 00:00:23 with 0
>   errors**. The pool is `ONLINE` on `52dfceb0…` and `9362abc8…` (the new
>   disk). It holds 1.91 GiB in all (`erebor/apps` 7.64 MiB, `erebor/media`
>   29.4 MiB, the rest `ix-apps` and `.system`), which is why the resilver
>   took seconds. The scrub finished at 13:56:01 PDT: **repaired 0 B in
>   00:00:15 with 0 errors**, `0 0 0` on every row, *No known data errors*.
> - **One alert this step did not predict.** `SmartDriveBadSectors`
>   started for `smaug` `/dev/sdb` at 21:06:30 UTC, about 30 minutes (the
>   rule's `for:`) after the boot. A collector run at the console the same
>   minute read `sdb` as `ZVTBS4NL` with every count at 0. So the alert was
>   coming from the textfile served by the exporter, which cron had written
>   at 08:30 that morning, before the swap. The probable reading is that the
>   file put the boot SSD, with its four recorded sectors, on a letter that
>   its baseline row (`sdc`) does not name. That reading is not proven,
>   because the file was rewritten before the exporter's copy was read. The
>   hand rewrite at 14:10 PDT (`devices=3`) cleared the alert. The paragraph
>   above this note is the fix.

## 6. Verify, and write it down

- `zpool status -v erebor` reads `ONLINE`, zeros on every row, scrub
  completed with 0 errors
- From the monitoring host, `curl -s -m 15 http://10.0.40.30:9100/metrics`
  carries `node_zfs_zpool_state{state="online",zpool="erebor"} 1`, and
  `up{job="node",instance="smaug"}` reads 1
- `ZpoolNotOnline` and `InstanceDown` are both resolved in Alertmanager,
  with no silence in place
- `make backup-nas ARGS=--list` on the monitoring host shows the set from
  step 2 (path A), and `homelab-backup-nas.timer` is in `systemctl
  list-timers`
- [`hardware.md`](../hardware.md)'s Exos entry carries the new serial, its
  readings, the outcome of the return and which wipe path step 4 took;
  [`build-the-nas.md`](build-the-nas.md) §7's `zpool status` line is true
  again
- The SMART baseline row still names the boot SSD. It is keyed on the
  port, not the letter
  ([ADR-0066](../adr/0066-key-smart-series-on-the-port-not-the-letter.md)),
  so only a moved cable changes it: re-run
  `collect-smart-state.sh --print --host smaug` as
  [`build-the-nas.md`](build-the-nas.md) §6.4 says, and check that the line
  carrying `model="INTEL SSDSC2BB240G7"` has the `slot=` the row names
- `lspci -nn` has no `1000:005f`, and [`hardware.md`](../hardware.md)
  describes the path from bay to ZFS as the chipset AHCI, or as the card
  if ADR-0052's fallback applied
- [#558](https://github.com/Gerrrt/HomeLab/issues/558) and
  [#571](https://github.com/Gerrrt/HomeLab/issues/571) close on this list

> **Read 2026-09-29, and every line holds.**
>
> - **The scrub and the scrape.** The scrub is as the step-5 note gives
>   it. The exporter serves `node_zfs_zpool_state{state="online",zpool="erebor"} 1`
>   and nothing else at 1.
> - **Alertmanager.** `amtool silence query` lists nothing: the
>   `ZpoolNotOnline` silence from step 4 had run out, and the shutdown's
>   `InstanceDown` silence was gone. `amtool alert query instance=smaug`
>   returned nothing once the textfile had been rewritten.
> - **The backup pull.** `make backup-nas ARGS=--list` shows five complete
>   sets, from `20260920T060234Z` (step 2's) to `20260929T043136Z`, and
>   the same five are complete on `oracle`. `homelab-backup-nas.timer` last
>   ran Sat 2026-09-26 and next runs Sat 2026-10-03.
> - **The SMART collector.** It reads three devices, all healthy. The boot
>   SSD is still `/dev/sdc`, with its 4 reallocated sectors, so the
>   baseline row stands unedited.
> - **The card is out.** `lspci -nn` has no `1000:005f`, and
>   [`hardware.md`](../hardware.md) and
>   [`build-the-nas.md`](build-the-nas.md) §1 describe the chipset path.

## What is still open

- **Settled 2026-09-19: `zpool status` says `ONLINE` for a faulted mirror
  leaf, and so does the kstat.** `ZpoolNotOnline` cannot see this class of
  fault. It still catches a pool that is genuinely degraded, suspended or
  unavailable — a resilver, a second disk gone — but the one fault that has
  actually happened is below its resolution.
- **No vdev-level metric, and now nothing fires.** node_exporter exports
  pool state and nothing per device; [#483](https://github.com/Gerrrt/HomeLab/issues/483)
  is why nothing on `smaug` can push more. With the exporter restarted,
  `InstanceDown` has resolved and no alert in the estate covers the
  degraded mirror. **What does cover it, read 2026-09-20: TrueNAS Connect
  emailed the alert to the operator's mailbox 37 s after it fired**, so the
  line this runbook and #558 carried — that the alert reaches the web UI and
  nothing else — was wrong. It is a mailbox, not a phone, and it is a cloud
  service `smaug` initiates a connection to, which is
  [#483](https://github.com/Gerrrt/HomeLab/issues/483)'s subject. Two ways
  to something that pages were named here, and #483 chose the second for
  SMART:
  [ADR-0047](../adr/0047-collect-smaug-smart-through-a-root-cron-and-the-textfile-collector.md)
  runs the estate's collector as a root cron job on `smaug` and the exporter
  serves the file, so once [`build-the-nas.md`](build-the-nas.md) §6.4 runs,
  `SmartDriveBadSectors` fires per device on this host — and on this disk's
  850 pending sectors it would have, thirty minutes in, while the pool still
  said `ONLINE`. The faulted disk gets **no** baseline row; only the boot
  SSD's four static sectors are recorded, and that row is confirmed on the
  day (§6.4). **Resolved by
  [#744](https://github.com/Gerrrt/HomeLab/issues/744): the other half.** A
  five-minute root cron job writes `zpool status -j` leaf states into the same
  textfile directory, keyed by GUID and named by partuuid, and
  `ZpoolVdevNotOnline` pages on a leaf that is not ONLINE under a pool that
  is — this fault, read the way the pool printed it. Live since 2026-10-02
  ([`build-the-nas.md`](build-the-nas.md) §6.8). The cable pull of
  2026-10-03 took the pool to DEGRADED on the chipset ports. `ZpoolNotOnline`
  paged in five minutes, and the leaf rule correctly stood down. A synthetic
  faulted leaf under an ONLINE pool, this fault's own shape, then paged
  `ZpoolVdevNotOnline` in under two minutes (§6.8 step 5b).
  TrueNAS's own alerts stay in its web UI alone, by decision: TrueNAS
  Connect, which mailed them, was turned off on 2026-11-25
  ([ADR-0133](../adr/0133-turn-truenas-connect-off-on-smaug.md)), and
  Prometheus is this host's only paging path.
- **The exporter's hang was the fault, not a habit.** It came back on a
  restart within seven minutes of the console session, so `InstanceDown` is
  the NAS disk alert only while the device is still timing out I/O. The
  runbook now says so at the top.
- **Settled 2026-09-19: the pair is behind a RAID card.** `lspci -nn` reads
  a **Broadcom / LSI MegaRAID SAS-3 3008 "Fury"**, `1000:005f`, at
  `01:00.0`, and both `sda` and `sdb` resolve under its `host0`; the
  chipset AHCI carries the boot SSD alone. [`build-the-nas.md`](build-the-nas.md)
  §1's `SATA2`/`SATA3` was wrong and now says so;
  [`hardware.md`](../hardware.md) carries the card. **Read the same
  night:** driver `megaraid_sas`, controller type `iMR(0MB)` — cacheless,
  no battery — subsystem `9340`, and `JBOD sequence map : enabled`, so the
  disks are **JBOD pass-through**, not virtual drives, which is why
  `smartctl` reaches them by their own model without `-d megaraid`. That is
  the better of the two answers a MegaRAID offers and still not the IT-mode
  HBA ZFS is designed for: the sixty-second timeouts, task aborts and the
  21:03:51 controller reset in the fault's `dmesg` are its firmware's error
  path, and ZFS waited on them. The firmware version is not in sysfs and
  TrueNAS ships no `storcli`, so it was **read at step 4 on 2026-09-22** in
  the UEFI setup's *Controller Management* page: a **9340-8i**, package
  24.16.0-0104, firmware 4.660.01-8219. **Decided 2026-09-23:** the
  bays go to the chipset's free ports and the card comes out, at step 5,
  with the fallback to the card if the pool does not import there
  ([ADR-0052](../adr/0052-cable-smaugs-pool-to-the-chipset-and-take-the-megaraid-out.md),
  [#571](https://github.com/Gerrrt/HomeLab/issues/571)). Not IT firmware:
  a crossflash on the pool's only controller, with no spare card.
- **Settled 2026-09-24: a refund, and a drive bought outright.** The
  seller refunded rather than replaced. `ZVTLQEZ7` was bought the same day
  and fitted on 2026-09-29 (step 5). It never entered the buy list, and
  [`roadmap.md`](../roadmap.md) says why. A third drive as a cold spare is
  still unasked. Two bays and no spare is what the chassis gives. With a
  refurbished drive in the mirror, the spare question is the next one this
  pool raises, and it has no issue yet.
- **Settled 2026-09-29: the MegaRAID is out.** The pool imported on the
  chipset at the first attempt, so ADR-0052's fallback was not used. The
  card and its breakout are on the shelf.
- **Settled 2026-09-22: Seagate's warranty does not cover it.** The lookup
  was done at step 4 from the label's QR code. The drive is genuine and
  "not under warranty", so the "0HR" lot is covered by the seller and by
  nobody else. `ZVTBS4NL` is from the same lot and was not looked up.
  Recorded in [`hardware.md`](../hardware.md)'s Exos entry.
