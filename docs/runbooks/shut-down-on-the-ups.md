# Runbook: Shut down on the UPS's signal, and measure the pack once

**Do the steps in order. Each one says what to do, what you should see, and
what to do if you see something else. The reasoning is at the end, under
[Why it is built this way](#why-it-is-built-this-way) — you do not need it to
follow the steps.**

> **Status — 2026-09-21: decided, not built.**
> [ADR-0049](../adr/0049-shut-down-on-the-ups-from-a-nut-server-on-the-firewall.md)
> decides who shuts down on `mjolnir`'s signal and who does not. Nothing below
> has been done. Steps 5 and 6 are what closes
> [#574](https://github.com/Gerrrt/HomeLab/issues/574) (superseded on
> 2026-11-21, below: #574 closed on steps 0 to 4b).
>
> **Corrected 2026-09-22, still not built.** Step 1 named a v2c community that
> [#85](https://github.com/Gerrrt/HomeLab/issues/85) had already retired, and
> step 5 watched for alerts that cannot arrive inside the window it measures.
> Both are fixed below. Nothing here has been run.
>
> **Corrected 2026-09-23, still not built.** Steps 3 and 5.1 said to work on
> `Saruman` from a Mac on VLAN 30. Since
> [#566](https://github.com/Gerrrt/HomeLab/issues/566) enabled its firewall,
> `Saruman` admits SSH from Hicks only. Confirmed from `phoenix` (`10.0.30.70`)
> on 2026-09-23: 22 and 3128 filtered, 8006 open. Both steps now say a Mac on
> Hicks, which reaches the whole lab segment
> ([ADR-0031](../adr/0031-narrow-hicks-to-a-named-list-on-winterfell-and-leave-the-lab-open.md)).
>
> **Steps 0 to 4 built, 2026-09-23; steps 5 to 7 not yet run.** The firewall
> serves NUT from the card, both subscribers are logged in, and the four
> rules are in. The shutdown sequence is therefore **armed and unproved**: a
> real mains cut would now try to run it. Running steps 0 to 4 found six
> things this file had wrong. Each is corrected in its step:
>
> - The card's SNMPv3 access list admitted `prometheus` from `10.0.99.20`
>   only, so the driver on `10.0.99.1` was ignored. That is the new step 1.0.
> - 1.6's readback leaked a password: the `MONITOR` line in `upsmon.conf`
>   carries one without the word "password". The command now drops that line.
> - 1.6 expected `MODE=netserver`. The pfSense package leaves `MODE=none`
>   and starts its daemons itself.
> - 2.5 grepped for `3493`, which `pfctl` prints as `nut`.
> - Step 0 expected a factory 2 minutes. The card already read 8, and the
>   factory value was never observed.
> - Step 3 used `sudo`. `Saruman` logs in as root and has none.
>
> **Re-read against the estate, 2026-11-08; still armed and unproved.** Three
> things changed after steps 0 to 4 were built, and step 5 would have proved
> the wrong sequence:
>
> - **The rack move put `trinity` on the PDU** (2026-11-07,
>   [#919](https://github.com/Gerrrt/HomeLab/issues/919)), with `gandalf`,
>   the console and the KVM.
>   [ADR-0107](../adr/0107-subscribe-trinity-to-the-ups-and-bound-saruman-s-guest-stop.md)
>   makes `trinity` a third secondary. That is the new
>   [step 4b](#step-4b--subscribe-trinity), **applied on 2026-11-20**.
> - **`Saruman` runs thirteen guests, not two**, four of them in ordered
>   stages. Step 3.6 now caps those four at `down=90`. 3.7 keeps its monitor
>   logged in until they are down and raises `HOSTSYNC` to 600, and 3.8
>   raises the card to 16 minutes before the window. **`Saruman`'s half is
>   applied** (2026-11-13): 3.6's `down=90` and 3.7's `SHUTDOWNEXIT no` and
>   drop-in. `HOSTSYNC 600` on `morpheus` and 3.8 followed on 2026-11-20.
> - **The UPS's outlet groups were read for the first time** (PDU on
>   group 1). Their turn-off and load-shedding settings were not, and a
>   group-1 setting that sheds the PDU early would cut every host
>   mid-sequence. That is a new box under *Before you start*.
>
> §6.5 now keeps the low-battery duration at or above the worst case plus
> half again, whatever the measured run says.
>
> **Steps 5 and 6 will not be run, 2026-11-21.**
> [ADR-0121](../adr/0121-accept-the-ups-shutdown-without-a-live-test.md)
> accepts the sequence as configured. Steps 0 to 4b are applied, and #574
> closes on them. Steps 5 to 7 stay below as a procedure, and nothing lists
> them as owed.

## What this does

| Host | What it ends up doing |
| --- | --- |
| `morpheus` | Runs the NUT server, talks to the UPS card, halts **last** |
| `Saruman` | Subscribes, halts its guests then itself, **first** |
| `smaug` | Subscribes, exports `erebor` and halts, **first** |
| `trinity` | Subscribes, stops its containers and halts, **first** (step 4b) |
| `neo`, `gandalf`, the console, the KVM, the MokerLink | Nothing. They lose power with the pack |
| `prometheus`, `oracle` | Nothing. They ride the cut on their own cells |

## When the UPS is on battery

What the power alerts mean in a real cut, and what to do. Nothing here needs
the steps below.

- **`UpsOnBattery`**: the house is on the pack. Nothing halts yet. If mains
  returns first, nothing halts at all and there is nothing to do. Watch
  `upsEstimatedMinutesRemaining` on the UPS dashboard.
- **`UpsBatteryLow`**: the card has declared low battery, at 16 minutes of
  runtime left (3.8). That is the signal NUT on `morpheus` acts on: `Saruman`
  (its guests, then itself), `smaug` and `trinity` halt first, and `morpheus`
  waits up to `HOSTSYNC`, 600 s, for them before it halts last. The worst
  case to `morpheus` down is about 10½ minutes (3.8). `prometheus` and
  `oracle` ride on their own cells and watch it; `neo`, `gandalf`, the
  console and the KVM go off with the pack. Confirm the halts began:
  `InstanceDown` for those hosts within minutes is expected here, not a new
  fault.
- **`UpsRuntimeCritical`**: under 5 minutes left. If `Saruman` is still up,
  NUT's shutdown has not reached it: halt it by hand from its iLO at
  `10.0.30.10`, from a Hicks workstation, since it takes longest; then
  `trinity` and `smaug`.
- **`NutUpsUnreadable`**: NUT on `morpheus` cannot read the card, so a cut
  now would halt nothing in order. Check the card answers at
  `https://10.0.99.10`, then restart NUT under **Status → Services** on
  pfSense, as *If something goes wrong* says for `NutDriverNotConnected`.

**After mains returns**, power on whatever halted and is not back, in 5.4's
order: `morpheus`, `trinity`, `Saruman`, `smaug`. Whether each host comes
back by itself is not proved (*What this does not prove*).

## Before you start

Tick all nine. Steps 1 to 6 assume every one of these is done.

- [ ] **A maintenance window outside anyone's working hours.** Step 5 halts
      `Saruman` and every guest on it, `smaug`, `trinity` and `morpheus`.
      While `morpheus` is down the house has no DNS and no DHCP. From the
      moment `trinity` halts, it has no DNS filter and no Home Assistant,
      Immich, Paperless or Vaultwarden either.
- [ ] **Physical or out-of-band access to all four hosts**, because step 5
      leaves them all powered off: the KVM in U23 (port 8) for `morpheus`,
      port 7 for `trinity`, the iLO at `10.0.30.10` from a Mac on Hicks for
      `Saruman`, and the power button on the front of `smaug`, on its side at
      rack U5–U9.
- [ ] **`trinity`'s LUKS passphrase**, in case its TPM does not unseal when
      it comes back in 5.4. The prompt appears on KVM port 7.
- [ ] **The UPS's outlet-group settings, read at `https://10.0.99.10`.** For
      each of the three groups, note the turn-off delay, the turn-on delay
      and any load shedding: shed on time on battery, or shed on runtime
      remaining. **Group 1 is the PDU and every host but the laptops. Turn
      off every time-on-battery and runtime-remaining shed on group 1**, at
      any value, before step 5. Above the low-battery duration, a shed cuts
      the PDU before any secondary is told to halt. Below it, a shed cuts the
      PDU partway through a halt the duration was sized to fit. In both
      cases the hosts stop uncleanly. Group 1 goes off only when the pack
      runs out. Read the page back after saving, then write the values into
      `hardware.md`'s outlet-group paragraph. The labels vary by firmware;
      look for them under the outlet-group configuration pages.
- [ ] **The UPS card's SNMPv3 passphrases**, rendered on the **main checkout**
      and never in a worktree (the command is below this list). They are
      `SNMP_AUTHPASS_APC` and `SNMP_PRIVPASS_APC` in the rendered file, and
      below they are written `<AUTHPASS>` and `<PRIVPASS>`. Do not paste them
      into a terminal — they go into a browser form only. **There is no
      community for this card:** it moved to SNMPv3 authPriv on 2026-09-21
      ([#85](https://github.com/Gerrrt/HomeLab/issues/85)) and answers none.
      Both keys are named for the auth label `auth_apc` in `generator.yaml`,
      which is where every tool derives them from — not for the device, so
      there is no `SNMP_AUTHPASS_MJOLNIR` to go looking for.
- [ ] **A username and password you invent now** for the three subscribers to
      log in with. Below they are written `<NUTUSER>` and `<NUTPASS>`. Put
      them in Apple Passwords before you start. `upsslave` is a fine username.
      For the password, on the Mac, generate one straight to the clipboard
      without showing it: `openssl rand -hex 16 | tr -d '\n' | pbcopy`. Paste
      it into a new Passwords entry before copying anything else, then clear
      the clipboard with `pbcopy </dev/null`. Hex, because NUT's files parse
      spaces, quotes, `#` and `=`.
- [ ] **The monitoring stack up on `prometheus`.** It stays up on its own cell
      throughout and is how you watch every step.
- [ ] **Alertmanager reachable on `localhost:9093` from `prometheus`.** 5.0
      creates the window's silence there and 6.6 deletes it. It binds to
      loopback, so that host is the only one that can reach it.
- [ ] **A browser that can reach three web interfaces**: the UPS card at
      `https://10.0.99.10`, the firewall at `https://10.0.99.1`, and TrueNAS
      at `https://10.0.40.30`. Use `desktop-02`: since 2026-11-30 it is the
      one Hicks host the firewall passes to the UPS card.

Rendering the secrets, for the passphrases box above:

```bash
cd /home/robo/code/Gerrrt/HomeLab && make render
```

---

## Step 0 — Raise the card's low-battery threshold

**Do this first.** Everything below has to finish inside the window this sets,
and the factory value is too short. See
[Why step 0 comes first](#why-step-0-comes-first).

### 0.1 Read what it is now

On `prometheus`:

```bash
cd /home/robo/code/Gerrrt/HomeLab && scripts/snmp-walk.sh --device mjolnir 1.3.6.1.4.1.318.1.1.1.5.2 | grep '5\.2\.8\.0'
```

**You should see:**

```text
.1.3.6.1.4.1.318.1.1.1.5.2.8.0 0:0:02:00.00
```

That is 2 minutes. **Write the value down** before you change it, so it can be
put back.

**Read 2026-09-23: it was already `0:0:08:00.00`.** 2 minutes is APC's usual
factory default, written here from the documentation and not read off this
card, and nothing in this repository records who raised it or when. If 0.1
already reads 8 minutes, 0.2 and 0.3 are done — go to step 1.

**If you see nothing:** the credential is wrong or the card is not answering.
Stop and fix that first — every later step depends on reaching this card.

### 0.2 Change it at the card

1. Open `https://10.0.99.10` in a browser and log in.
2. Go to **Configuration → Shutdown**. The field is under *Start of
   Shutdown* and is labelled **Low Battery Duration**, in minutes.
3. Change it to **8**.
4. Apply or Save.

**Not *Basic Low Battery Duration*.** The same page has that field under
*Basic Signaling Shutdown*. It is for a simple-signaling cable, and nothing
here uses one; `snmp-ups` and 0.3 read the other field. This step used to
send you to *Configuration → UPS → General*, where the field is not; the
operator caught that on 2026-11-14. APC's NMC3 user guide for the AP9640,
AP9641 and AP9643 puts it under *Configuration → Shutdown*. On the card's command line the same field is `cfgshutdn -lo <minutes>`, and
`cfgshutdn -all` reads it back. 0.3 is still the check either way, because it
reads the exact object you need to have changed.

### 0.3 Confirm it took

Re-run the command from 0.1.

**You should see:**

```text
.1.3.6.1.4.1.318.1.1.1.5.2.8.0 0:0:08:00.00
```

**If it still reads `0:0:02:00.00`:** you changed a different field. Go back
to 0.2.

---

## Step 1 — Configure the NUT server on `morpheus`

### 1.0 Let the firewall read the card

The card answers the `prometheus` SNMPv3 user **only from the addresses in
its access list**, and
[`rotate-snmp-community.md`](rotate-snmp-community.md) §4 gave it one entry:
`10.0.99.20`. The NUT driver runs on the firewall, `10.0.99.1`, and the card
ignores it — no error, only timeouts. On 2026-09-23 that surfaced first as
`Requested 'mibs' value 'apcc' did not match this device` and then, with
autodetection, as `No supported device detected`. Neither message names the
cause.

At `https://10.0.99.10`, **Configuration → Network → SNMPv3 → Access
Control**, add a second entry for the `prometheus` user profile: NMS IP
`10.0.99.1`, access **Read**, enabled. Read is all NUT needs — it reads the
card and never commands it. Saving restarts the card's network interface;
the UPS keeps supplying power.

This is the same credential on a second reader, which is what
[ADR-0049](../adr/0049-shut-down-on-the-ups-from-a-nut-server-on-the-firewall.md)
chose. A separate user for NUT would keep the two apart, at the cost of a
second pair of passphrases in SOPS.

### 1.1 Open the settings page

Browse to `https://10.0.99.1`, then **Services → UPS**, then the
**UPS Settings** tab.

### 1.2 Fill in General Settings

| Field | What to set it to |
| --- | --- |
| **UPS Type** | `Remote snmp` |
| **UPS Name** | `mjolnir` |
| **Notifcations** / E-Mail | Leave unchecked |

Set **UPS Type** first. The page hides and shows fields based on it, and the
Driver Settings fields in 1.3 only appear once it reads `Remote snmp`.

> The *Notifcations* label is misspelled in the package itself. That is not
> your browser. Leave it alone — this estate alerts through Alertmanager.

### 1.3 Fill in Driver Settings

| Field | What to set it to |
| --- | --- |
| **Remote IP address or hostname** | `10.0.99.10` |
| **Remote port (optional)** | Leave empty |
| **Remote username** | **Leave empty** |
| **Remote password** | **Leave empty** |

**Leave the username and password empty even though the form offers them.**
For the `Remote snmp` type the package ignores both. The credential goes in
the next box instead, and putting it here means the driver never sees it.

If the form offers an **SNMP community** field for this UPS type, leave it
blank. The card answers no community.

In **Extra Arguments to driver (optional)**, type exactly these lines, with
the two passphrases in place of `<AUTHPASS>` and `<PRIVPASS>`:

```text
snmp_version=v3
secLevel=authPriv
secName=prometheus
authProtocol=SHA
privProtocol=AES
authPassword=<AUTHPASS>
privPassword=<PRIVPASS>
mibs=apcc
pollfreq=15
snmp_timeout = 2
snmp_retries = 6
```

`secName` is `prometheus` — the username in `generator.yaml`'s `auth_apc`
block, which is the credential the exporter has already been using against
this card since 2026-09-21. `mibs=apcc` names NUT's PowerNet MIB; `snmp-ups`
autodetects it and the line only makes the choice visible. The last two
lines give each unanswered request about 14 seconds of retries before the
driver gives up on it; [Why the driver retries for 14 seconds](#why-the-driver-retries-for-14-seconds)
says why.

### 1.4 Reveal and fill in Advanced settings

Click the **Display Advanced** button at the bottom of Driver Settings. Four
text boxes appear. Fill in three of them and leave one empty.

**Additional configuration lines for upsmon.conf:**

```text
HOSTSYNC 120
FINALDELAY 30
```

**Additional configuration lines for ups.conf:** leave empty.

**Additional configuration lines for upsd.conf:**

```text
LISTEN 10.0.30.1 3493
LISTEN 10.0.40.1 3493
```

**Two lines only, even on a fresh build.** `trinity`'s listener,
`LISTEN 10.0.99.1 3493`
([ADR-0107](../adr/0107-subscribe-trinity-to-the-ups-and-bound-saruman-s-guest-stop.md)),
is added in 4b.2, after 4b.1's rules are in. If you add it here, 1.5's save
opens 3493 to every host on Winterfell until step 4b.

**Additional configuration lines for upsd.users**, with your invented username
and password in place of `<NUTUSER>` and `<NUTPASS>`:

```text
[<NUTUSER>]
password=<NUTPASS>
upsmon secondary
```

### 1.5 Save

Click **Save**. The page restarts the service for you.

### 1.6 Check what it wrote

On a Hicks workstation, as the operator (`prometheus`'s key reaches only the
firewall's gate, [ADR-0150](../adr/0150-hold-the-job-key-to-a-forced-command-on-the-firewall-and-off-trinity.md)):

```bash
ssh admin@10.0.99.1 'grep -vE "^\s*#|^\s*$" /usr/local/etc/nut/nut.conf; grep -vE "^\s*#|^\s*$|[Pp]assword|^MONITOR" /usr/local/etc/nut/ups.conf /usr/local/etc/nut/upsd.conf /usr/local/etc/nut/upsmon.conf; sockstat -l4 | grep 3493'
```

**You should see**, among other lines:

```text
MODE=none
[mjolnir]
driver=snmp-ups
port=10.0.99.10
snmp_version=v3
secLevel=authPriv
secName=prometheus
mibs=apcc
pollfreq=15
snmp_timeout = 2
snmp_retries = 6
LISTEN 127.0.0.1
LISTEN ::1
LISTEN 10.0.30.1 3493
LISTEN 10.0.40.1 3493
HOSTSYNC 120
FINALDELAY 30
```

and three `sockstat` lines showing `upsd` bound to `127.0.0.1:3493`,
`10.0.30.1:3493` and `10.0.40.1:3493`. After step 4b there is a fourth
`LISTEN` line and binding, `10.0.99.1`. After 3.7, `HOSTSYNC` reads 600.

The command hides every password line on purpose — `authPassword` and
`privPassword` among them, which is why the pattern matches a capital `P` as
well as a small one. Their absence here is correct and not a problem.

**It also hides the `MONITOR` line, and that one was learned the hard way.**
The package writes `MONITOR mjolnir 1 local-monitor <password> master` into
`upsmon.conf` for its own monitor, and the word "password" is nowhere on the
line. The first version of this command printed it, on 2026-09-23. That is a
primary login: anything that holds it and reaches the listener can force a
shutdown of every subscriber. **Saving the UPS page regenerates it**, so if it
is ever shown, save once and it is dead.

**`MODE=none` is correct here, not a fault.** The pfSense package starts
`upsd`, `upsmon` and the driver itself and does not read `nut.conf`'s mode.
The processes are the proof, not this file:

```bash
ssh admin@10.0.99.1 'ps -axo pid,user,command | grep -E "snmp-ups|upsd|upsmon" | grep -v grep'
```

That shows one `snmp-ups -a mjolnir`, one `upsd` and two `upsmon`: a root
parent and a `nut` child. **No `snmp-ups` line means the driver is not
running** — see 1.7.

**If `sockstat` shows `*:3493` or `0.0.0.0:3493`:** the `LISTEN` lines did not
take. Go back to 1.4. Do not continue — the listener would be reachable from
every segment.

### 1.7 Check the driver is really talking to the card

```bash
ssh admin@10.0.99.1 'upsc mjolnir@localhost 2>&1 | grep -E "^(ups.status|ups.model|battery.charge|ups.load|battery.runtime.low)"'
```

**You should see:**

```text
ups.status: OL
ups.model: Smart-UPS X 1500
battery.charge: 100
ups.load: 21
battery.runtime.low: 480
```

`battery.runtime.low: 480` is step 0 in seconds. Seeing it here proves both
that step 0 worked and that this driver is reading the same card.

**If you see `Driver not connected`:** one of the v3 values in 1.3 is wrong:
a passphrase, `secName`, or `secLevel`. **There is no version to fall back
to.** The card refuses v1 and v2c, so a lower `snmp_version` makes this worse
rather than better. Check the credential itself from `prometheus`, where the
same passphrases are already in daily use:

```bash
cd /home/robo/code/Gerrrt/HomeLab && scripts/snmp-walk.sh --device mjolnir 1.3.6.1.2.1.33.1.2.4
```

If that returns a value and the driver still will not connect, the fault is in
what the form wrote rather than in the credential — go back to 1.6 and read
the `[mjolnir]` block.

**If that command returns values but the driver still fails, and its start
reports `did not match this device`, `No supported device detected` or takes
more than a minute:** the card is ignoring the firewall's address. That is
1.0, not the MIB and not the credential. This command shows the driver's own
error at normal verbosity. Never start `snmp-ups` with `-D` to find out,
because debug output can print the passphrases:

```bash
ssh admin@10.0.99.1 'upsdrvctl start mjolnir 2>&1 | grep -viE "pass|secret"'
```

Once it connects, expect a screen of `type error exception` warnings and
`No matching MIB found for sysOID '.1.3.6.1.4.1.318.1.3.27'`, then
`Detected Smart-UPS X 1500 … (mib: apcc 1.61)`. The warnings are optional
readings this card does not provide, and the sysOID line is NUT not knowing
this model by number before it finds `apcc` by trying. Neither is a fault.
After a start by hand, save the UPS page once so the package's own service
runs the driver, and confirm with the `ps` check in 1.6.

**If you see `Unknown UPS`:** the name in 1.2 is not `mjolnir`.

**If `ups.model` is blank or the driver logs a MIB error:** `mibs=apcc` is
already in the list in 1.3 — check it survived the save, in the readback from
1.6.

---

## Step 2 — Add four firewall rules

Two per interface: a **pass** for the one host that should reach the listener,
and a **block** for everything else on that segment, in that order, both above
the existing *Allow internet* rule. Winterfell's pair, for `trinity`, is in
step 4b.

### 2.1 Add the ImaginationLAN pass

**Firewall → Rules → ImaginationLAN**, then Add.

| Setting | Value |
| --- | --- |
| Action | Pass |
| Interface | ImaginationLAN |
| Protocol | TCP |
| Source | Single host or alias, `10.0.30.20` |
| Destination | Single host or alias, `10.0.30.1` |
| Destination port range | From `3493` to `3493` |
| Description | `Allow NUT from Saruman` |

### 2.2 Add the ImaginationLAN block

Add another rule on the same interface.

| Setting | Value |
| --- | --- |
| Action | Block |
| Interface | ImaginationLAN |
| Protocol | TCP |
| Source | ImaginationLAN net |
| Destination | Single host or alias, `10.0.30.1` |
| Destination port range | From `3493` to `3493` |
| Description | `Block NUT to pfSense` |

### 2.3 Add the same pair on CasaBonita

**Firewall → Rules → CasaBonita**, twice.

| Setting | Pass rule | Block rule |
| --- | --- | --- |
| Action | Pass | Block |
| Protocol | TCP | TCP |
| Source | `10.0.40.30` | CasaBonita net |
| Destination | `10.0.40.1` | `10.0.40.1` |
| Port | `3493` | `3493` |
| Description | `Allow NUT from smaug` | `Block NUT to pfSense` |

### 2.4 Put them in the right order and apply

On each interface, drag the rules so the order reads:

1. the **pass** rule
2. the **block** rule
3. the existing **Allow internet** rule

They belong up with the existing *Block SSH to pfSense* rules, not at the
bottom. Then click **Apply Changes**.

### 2.5 Verify the order from the firewall itself

```bash
ssh admin@10.0.99.1 'pfctl -sr | grep -E "igc0\.(30|40)" | grep -nE "port = nut|3493|Allow internet"'
```

**You should see**, for each of the two interfaces, three numbered lines in
this order: the `pass` on 3493, the `block` on 3493, then `Allow internet`
(twice, once for IPv4 and once for IPv6).

`pfctl` prints the port by its service name, so 3493 appears as
`port = nut`. The pattern used to match only `3493` and printed nothing
for rules that were in place.

**Then prove the block from a machine on ImaginationLAN that is not
`Saruman`**, such as `phoenix`. On 2026-09-23 this read blocked, with 53
open as the control:

```bash
timeout 5 bash -c '</dev/tcp/10.0.30.1/3493' && echo OPEN || echo blocked
```

**If a `pass` line prints after its `Allow internet` line:** the rule is below
the catch-all and will never match. Go back to 2.4.

---

## Step 3 — Subscribe `Saruman`

Do this from a Mac on Hicks (`10.0.50.0/24`). `prometheus` cannot reach
`Saruman`, and since
[#566](https://github.com/Gerrrt/HomeLab/issues/566) turned its Proxmox
firewall on, neither can anything on VLAN 30 except on 8006: `Saruman` admits
SSH from Hicks only (ADR-0014). A Mac *on* the lab segment sees port 22 as
filtered, and this step would fail at the first `ssh`.

### 3.1 Install the client

```bash
apt install nut-client
```

`Saruman` logs in as root and has no `sudo`, so the commands in this step
carry none.

### 3.2 Set the mode

Replace the contents of `/etc/nut/nut.conf` with exactly this one line:

```text
MODE=netclient
```

### 3.3 Write the monitor configuration

Open `/etc/nut/upsmon.conf` in an editor and replace its contents with this,
substituting your username and password:

```text
MONITOR mjolnir@10.0.30.1 1 <NUTUSER> <NUTPASS> secondary
MINSUPPLIES 1
SHUTDOWNCMD "/sbin/shutdown -h +0"
POWERDOWNFLAG /etc/killpower
POLLFREQ 5
POLLFREQALERT 5
DEADTIME 15
```

Type the password into the editor. Do not echo it from a shell.

### 3.4 Fix the permissions and start it

```bash
chown root:nut /etc/nut/upsmon.conf && chmod 640 /etc/nut/upsmon.conf && systemctl enable --now nut-monitor
```

### 3.5 Verify

```bash
upsc mjolnir@10.0.30.1 ups.status
```

**You should see:**

```text
OL
```

**If you see `Connection refused`:** the `LISTEN 10.0.30.1 3493` line from 1.4
is missing, or the pass rule from 2.1 is in the wrong place.

**If you see `Access denied`:** the username or password does not match what
you put in 1.4. Check `journalctl -u nut-monitor` — a wrong credential logs
*Login on UPS [mjolnir@10.0.30.1] failed*.

`Init SSL without certificate database` and three `upsnotify` lines about
systemd in that journal are expected and harmless.

**Then confirm the login from the firewall's side**, because the firewall
waits on its logged-in monitors in step 5:

```bash
ssh admin@10.0.99.1 'upsc -c mjolnir@localhost'
```

It should list `10.0.30.20` and `::1`. The firewall's own monitor connects
over IPv6 loopback.

### 3.6 Read the guest shutdown policy

In the Proxmox web interface, **Datacenter → Options → HA Settings** and each
guest's **Options → Start/Shutdown order**. Note the shutdown timeout.

`shutdown -h` stops every running guest before the host goes down. Guests
with no `order` stop first, together. Then each ordered stage stops in
reverse order, one stage at a time. Proxmox gives every stage its `down`
timeout, 180 s when unset, and then stops the guest hard.

**Read 2026-09-23: two guests, both `order=any`**, so the worst case was
about three minutes, inside the card's 8-minute low-battery window.

**Read 2026-10-09: thirteen guests**
([#574](https://github.com/Gerrrt/HomeLab/issues/574)). Four of the six
lab-domain guests are ordered, at `order=1..4,up=120`. The last real
shutdown, on 2026-10-06, stopped ten of them in 2 min 10 s: 32 s for the
unordered group, then about 1 min 35 s for the four ordered stages. If a
guest hangs in each stage, the default timeouts add up to about 15 minutes,
which is well past 8. `ramuh` has hung after live snapshots before.

**So cap the four ordered stages at 90 s**, per
[ADR-0107](../adr/0107-subscribe-trinity-to-the-ups-and-bound-saruman-s-guest-stop.md).
On `Saruman`, list the guests that have a `startup` line:

```bash
grep -H '^startup:' /etc/pve/qemu-server/*.conf /etc/pve/lxc/*.conf 2>/dev/null
```

**You should see** four lines with `order=1` to `order=4` and `up=120`. If
a guest shows a different `order` or `up`, use what it shows, not what is
written here. For each of the four, keep its `order` and `up` and add
`down=90`:

```bash
qm set <VMID> --startup order=<N>,up=120,down=90
```

Re-run the `grep`. **Each of the four lines should now end `down=90`.**

That makes the worst case to `Saruman` down 180 s for the unordered group
plus 4 × 90 s, plus the host's own halt: about **9½ minutes**. Rebuilds
keep it: [`build-the-lab-domain.md`](build-the-lab-domain.md) and
`tofu output startup_orders` both set `down=90` since 2026-11-08. After any
rebuild of a lab-domain server, re-run the `grep` above anyway.

### 3.7 Keep `Saruman`'s monitor logged in until its guests are down

`morpheus` halts once every secondary has logged out, or after `HOSTSYNC`,
whichever is first. By default `Saruman`'s `upsmon` exits as soon as it has
run its `SHUTDOWNCMD`, and `nut-monitor` can then stop before `pve-guests`
has stopped the guests. Either way the secondary logs out at the start of
the halt, not the end, and the firewall halts while the guests are still
stopping. **Raising `HOSTSYNC` alone does not fix that**: it is only a
ceiling on a wait that has already ended.

So keep the monitor running until the guests are down, then let `HOSTSYNC`
cap the wait. On `Saruman`, add one line to `/etc/nut/upsmon.conf`:

```text
SHUTDOWNEXIT no
```

Then order `nut-monitor` so that systemd stops it after `pve-guests`:

```bash
mkdir -p /etc/systemd/system/nut-monitor.service.d && printf '[Unit]\nBefore=pve-guests.service\n' > /etc/systemd/system/nut-monitor.service.d/after-guests.conf && systemctl daemon-reload && systemctl restart nut-monitor
```

`Before=` is the right word, even though it reads backwards. Systemd stops
units in the reverse of their start order, so a unit that starts before
`pve-guests` stops after it.

**Check both took:**

```bash
upsmon -V; grep SHUTDOWNEXIT /etc/nut/upsmon.conf; systemctl show nut-monitor -p Before | tr ' ' '\n' | grep pve-guests; systemctl is-active nut-monitor
```

**You should see** a NUT version of 2.8.1 or later (`SHUTDOWNEXIT` is not
understood before that), the `SHUTDOWNEXIT no` line, `pve-guests.service`,
and `active`. 3.5's `upsc` must still read `OL`. Step 5 is the proof that
this works: 5.3's two intervals show whether `morpheus` waited.

On `morpheus`, raise `HOSTSYNC` in 1.4's upsmon box from 120 to **600**,
which is the 9½-minute bound rounded up, then save. 1.6's readback should now
show `HOSTSYNC 600`. If `Saruman` logs out sooner, `morpheus` does not
wait the full 600.

### 3.8 Raise the card's threshold to cover the bound now

**Do not leave this for §6.5.** Step 0 left 8 minutes on the card, and with
3.6 and 3.7 the worst case to `morpheus` down is about **10½ minutes**: 9½
to `Saruman` down, plus `FINALDELAY 30`, plus the firewall's own halt. A
real cut between now and 6.5 would run the pack out partway through.

Set the low battery duration, the field from 0.2, to the bound plus half
again: **16 minutes**. Confirm with 0.3, which should read
`0:0:16:00.00`, and 1.7, where `battery.runtime.low` should read `960`.
§6.5 refines this after the measurement, and never sets it below this
rule.

**`phoenix` is a guest here, and it is where a Claude Code session runs.**
Anything working from `phoenix` goes away when step 5 halts `Saruman`, and
comes back only after 5.4.

---

## Step 4 — Subscribe `smaug`

From a Hicks workstation, at `https://10.0.40.30`.

### 4.1 Note the tripwire counter first

On a Hicks workstation:

```bash
ssh admin@10.0.99.1 'pfctl -vsr | grep -A2 "TRIPWIRE" | grep -E "igc0\.40|Packets"'
```

Write the packet count down. It should be zero, and it should still be zero at
the end of step 5.

### 4.2 Configure the service

**System → Services → UPS**, then the edit (pencil) icon.

| Field | What to set it to |
| --- | --- |
| Identifier | `mjolnir` |
| UPS Mode | `Slave` |
| Remote Host | `10.0.40.1` |
| Remote Port | `3493` |
| Monitor User | `<NUTUSER>` |
| Monitor Password | `<NUTPASS>` |
| Shutdown Mode | `UPS reaches low battery` |
| Shutdown Timer | Leave at its default |
| Power Off UPS | **Unchecked** |
| Start Automatically | Checked |

**Leave Power Off UPS unchecked.** A subscriber must never command the UPS.

If a label differs on this TrueNAS release, match it by meaning: mode is
slave or secondary, the host is the firewall's CasaBonita address, and the
shutdown trigger is low battery rather than a timer.

Save, then start the service.

### 4.3 Verify from the NAS console

At the machine's own console — **not** over SSH, which is a read-only key —
choose **8) Open Linux Shell** and run:

```bash
upsc mjolnir@10.0.40.1 ups.status
```

**You should see:**

```text
OL
```

**If you see `Connection refused`:** check the `LISTEN 10.0.40.1 3493` line
from 1.4 and the pass rule from 2.3.

**The same proof without a trip to the NAS console:** from a Hicks workstation,
`ssh admin@10.0.99.1 'upsc -c mjolnir@localhost'` lists `10.0.40.30` once
the NAS is logged in. On 2026-09-23 it listed `10.0.40.30`, `10.0.30.110`
and `::1`. Record the tripwire count from 4.1 either way: it read 0 on every
interface that day.

---

## Step 4b — Subscribe `trinity`

Added 2026-11-08 by
[ADR-0107](../adr/0107-subscribe-trinity-to-the-ups-and-bound-saruman-s-guest-stop.md),
after the rack move put `trinity` on the PDU. **Applied on 2026-11-20.** It
comes before step 5, so step 5 proves three secondaries and not two.

`trinity` and the listener are both on Winterfell, so nothing here crosses a
segment. The rules keep the rest of Winterfell — `prometheus`, `oracle` and
the card itself — off the listener.

### 4b.1 Add the rules first

**Firewall → Rules → WINTERFELL**, twice, at `https://10.0.99.1` from a
Hicks workstation.

| Setting | Pass rule | Block rule |
| --- | --- | --- |
| Action | Pass | Block |
| Protocol | TCP | TCP |
| Source | `10.0.99.40` | Winterfell net |
| Destination | `10.0.99.1` | `10.0.99.1` |
| Port | `3493` | `3493` |
| Description | `Allow NUT from trinity` | `Block NUT to pfSense` |

Drag them so the pass is directly above the block, and both are up with
*Block HTTPS to pfSense*, above Winterfell's egress rule. Then **Apply
Changes**.

The rules go in before the listener. In the other order, the listener would
be reachable from all of Winterfell until the rules were in.

### 4b.2 Add the listener

**Services → UPS → Display Advanced**. This is the only place the third
line is added. 1.4 keeps two lines so that a fresh build never opens the
listener before 4b.1. Add it to the upsd.conf box, so it reads exactly:

```text
LISTEN 10.0.30.1 3493
LISTEN 10.0.40.1 3493
LISTEN 10.0.99.1 3493
```

**Save.** The save also regenerates the package's own monitor password,
which is harmless. Then re-run the readback from 1.6, which leaves out the
`MONITOR` line on purpose. **`sockstat` should now show four bindings.**

### 4b.3 Verify the rules from the firewall, and the block from `prometheus`

On a Hicks workstation:

```bash
ssh admin@10.0.99.1 'pfctl -sr | grep -E "igc0\.99" | grep -nE "port = nut|Block HTTPS to pfSense"'
```

**You should see** the `pass` on `port = nut` before the `block` on
`port = nut`, near the HTTPS block. Then, on `prometheus`, which is
on Winterfell and is not `trinity`:

```bash
timeout 5 bash -c '</dev/tcp/10.0.99.1/3493' && echo OPEN || echo blocked
timeout 5 bash -c '</dev/tcp/10.0.99.1/53' && echo OPEN || echo blocked
```

**You should see `blocked`, then `OPEN`.** 53 is the control: it shows the
firewall is answering, so the block is real and not a dead host.

### 4b.4 Install and configure the client on `trinity`

Over `ssh <you>@10.0.99.40`, with `sudo`:

```bash
sudo apt install nut-client
```

Replace `/etc/nut/nut.conf` with the one line `MODE=netclient`, as in 3.2.
Then replace `/etc/nut/upsmon.conf` with 3.3's block. The only change is the
address, which here is `morpheus`'s Winterfell address:

```text
MONITOR mjolnir@10.0.99.1 1 <NUTUSER> <NUTPASS> secondary
MINSUPPLIES 1
SHUTDOWNCMD "/sbin/shutdown -h +0"
POWERDOWNFLAG /etc/killpower
POLLFREQ 5
POLLFREQALERT 5
DEADTIME 15
```

It is the same `<NUTUSER>` as the other two (ADR-0107 says why). Type the
password into the editor. Do not echo it from a shell.

```bash
sudo chown root:nut /etc/nut/upsmon.conf && sudo chmod 640 /etc/nut/upsmon.conf && sudo systemctl enable --now nut-monitor
```

`shutdown -h` stops Docker, and Docker stops every container in parallel
within its stop timeout, so `trinity` halts in seconds, not minutes.

### 4b.5 Verify

On `trinity`:

```bash
upsc mjolnir@10.0.99.1 ups.status
```

**You should see `OL`.** Then, from a Hicks workstation:

```bash
ssh admin@10.0.99.1 'upsc -c mjolnir@localhost'
```

**It should list `10.0.99.40`** beside `10.0.40.30`, `10.0.30.20` and `::1`.

The *If you see* lines under 3.5 apply here too, with 4b.1 in place of 2.1
and `LISTEN 10.0.99.1` in place of `LISTEN 10.0.30.1`.

---

## Step 5 — Prove the shutdown order

**Not run, by decision**
([ADR-0121](../adr/0121-accept-the-ups-shutdown-without-a-live-test.md)).
Kept as a procedure, not as a step owed.

This halts everything. Your window must be open and you must be able to power
the four hosts back on by hand.

### 5.0 Silence the estate for the window

Step 5 halts `Saruman` and its guests, `smaug`, `trinity` and `morpheus` on
purpose. Left alone, `InstanceDown` pages `urgent`
for each of them, the DNS and gateway rules cascade behind it once `morpheus`
goes, and the estate spends its notification budget telling you about
something you are doing deliberately.

```bash
START=$(date -u +%Y-%m-%dT%H:%M:%SZ)
END=$(date -u -d '+2 hours' +%Y-%m-%dT%H:%M:%SZ)
```

```bash
curl -sS -X POST http://localhost:9093/api/v2/silences -H 'Content-Type: application/json' --data "$(printf '{"matchers":[{"name":"category","value":"power","isRegex":false,"isEqual":false},{"name":"alertname","value":"Watchdog","isRegex":false,"isEqual":false}],"startsAt":"%s","endsAt":"%s","createdBy":"#574 prove the UPS shutdown sequence","comment":"#574 Planned halt of Saruman, its guests, smaug, trinity and morpheus for steps 5 and 6. Everything except category=power is suppressed, so UpsOnBattery still pages in 6.2, and Watchdog is excluded so the heartbeat keeps arriving. Delete at 6.6, not on expiry."}' "$START" "$END")" | python3 -m json.tool
```

**Record the UUID it returns.** 6.6 deletes it.

**Both exclusions are load-bearing.**

- **`category != power` keeps every UPS rule live**, which is the point. 6.2
  needs `UpsOnBattery` to page, within about three and a quarter minutes of
  the cut (*If something goes wrong* works it out), and that page is the
  proof the card reported the transfer. It is also why the standing rule from
  [`fit-the-ups-battery.md`](records/fit-the-ups-battery.md) §3 — delete a silence
  *before* the reading that proves the work — is satisfied here without
  deleting anything: the proving reading was never inside the silence.
- **`alertname != Watchdog` keeps the dead man's switch arriving.**
  `Watchdog` carries `category: monitoring`, so the first matcher on its own
  would suppress it, the heartbeat would stop, and the external check would
  report the monitoring path dead in the middle of a window when it is fine.

Confirm it is active and owned:

```bash
curl -sS http://localhost:9093/api/v2/silences | python3 -c 'import json,sys; [print(s["id"], s["status"]["state"], s["endsAt"], [(m["name"], m["value"], m["isEqual"]) for m in s["matchers"]]) for s in json.load(sys.stdin)]'
```

`SilenceWithoutIssue` fires within minutes on a silence whose comment does not
begin with an issue number, which is why this one begins `#574`.

**The alert terminal in 5.1 still works.** A silenced alert is suppressed, not
hidden — it still appears in `/api/v2/alerts` — so 5.3's table reads the same
either way. What the silence stops is the notification, not the observation.

### 5.1 Start the timing loops

**The timings come from these loops and not from the alert list.** Every alert
that covers these hosts carries a `for:` of five minutes or more and
Prometheus scrapes every sixty seconds, so neither can time a shutdown that
takes about three minutes. 5.3 says what the alerts are still good for.

Both loops print UTC to the second and both use **addresses, never names** —
DNS goes away with `morpheus`.

On `prometheus`, which can reach `smaug`, `trinity` and `morpheus`:

```bash
while :; do
  curl -s -m 2 -o /dev/null http://10.0.40.30:9100/metrics 2>/dev/null && s=up || s='---'
  nc -z -w2 10.0.99.40 443 >/dev/null 2>&1 && t=up || t='---'
  nc -z -w2 10.0.99.1 22 >/dev/null 2>&1 && m=up || m='---'
  printf '%s smaug=%s trinity=%s morpheus=%s\n' "$(date -u +%H:%M:%S)" "$s" "$t" "$m"
  sleep 2
done | tee ~/ups-fsd-timing.log
```

`smaug` is checked with `curl -m` rather than with `nc`, because its exporter
accepts the connection and then never answers when the NAS has a disk fault —
a port check would read healthy while the host was not.

`trinity` is checked on Caddy's 443, one of the two ports it publishes to
Winterfell; AdGuard's 53 is the other. It is on the same segment as `prometheus`, so its column keeps
working after `morpheus` goes. **It times Docker stopping, not the host
halting**: 443 closes when the containers stop, a few seconds before the
kernel does. After 5.4, read the halt itself from `trinity`'s previous boot
with `journalctl -b -1 -n 30 --no-pager`.

On the Mac on Hicks, the one you used for step 3, because **nothing on
VLAN 99 can reach `Saruman`**: the single pass between those segments runs the
other way. It has to be Hicks and not a Mac on VLAN 30 for the reason step 3
gives: `Saruman`'s firewall filters port 22 from the lab segment, so from
there this loop would read `---` before anything halted.

```bash
while :; do
  nc -z -G 2 -w 2 10.0.30.20 22 >/dev/null 2>&1 && r=up || r='---'
  printf '%s saruman=%s\n' "$(date -u +%H:%M:%S)" "$r"
  sleep 2
done | tee ~/ups-fsd-saruman.log
```

macOS `nc` takes the connect timeout as `-G`; its `-w` is the idle timeout and
will not bound a connection to a host that has gone away.

**If no Mac is available**, fall back to how fresh `Saruman`'s pushed metrics
are, read from `prometheus`. Find its job label first:

```bash
curl -sG http://localhost:9090/api/v1/query --data-urlencode 'query=group by (job) (up{job=~".*(metrics|alloy).*"})' | python3 -m json.tool | grep '"job"'
```

On 2026-09-22 that returned `Saruman-metrics` and `Saruman-alloy`, capital
`S` as in the hostname. Poll the age of the newest sample from the first:

```bash
while :; do printf '%s saruman_stale=' "$(date -u +%H:%M:%S)"; curl -sG http://localhost:9090/api/v1/query --data-urlencode 'query=time() - max(timestamp(up{job="Saruman-metrics"}))' | python3 -c 'import json,sys; r=json.load(sys.stdin)["data"]["result"]; print(r[0]["value"][1] if r else "no data")'; sleep 5; done
```

It reads a few tens of seconds while the host is up — 23 s when this was
written — and climbs without bound once the agent stops.

That is worth about sixty seconds of resolution, because the agent scrapes at
sixty. Write down which method you used — §6.5 sets a real threshold off this
number and must not be given a precision the method cannot support.

In a third terminal, watch the alerts. **Not for timing** — for confirming
that the estate noticed:

```bash
watch -n 5 'curl -s http://localhost:9093/api/v2/alerts | python3 -c "import json,sys; [print(a[\"labels\"][\"alertname\"], a[\"labels\"].get(\"instance\",\"\")) for a in json.load(sys.stdin)]"'
```

### 5.2 Note the time, then fire it

Note the wall-clock time to the second, then in a terminal on a Hicks workstation:

```bash
ssh admin@10.0.99.1 'upsmon -c fsd'
```

### 5.3 Read the order and the timings off the logs

Each loop prints a line every two seconds. The moment a column flips to `---`
and stays there is when that host stopped answering.

**The order you should see:**

1. `trinity=---` first, within seconds, then `saruman=---` and `smaug=---`.
   All three are secondaries and start halting on the same flag. `trinity`
   only has containers to stop. `Saruman` has its guests, which took 2 min
   10 s on 2026-10-06, so expect it last of the three by a margin.
2. `morpheus=---` last, once every secondary has disconnected or `HOSTSYNC`
   has elapsed, plus `FINALDELAY`. Because of 3.7, `Saruman` disconnects
   when its guests are down, so `morpheus=---` should come after
   `saruman=---`, not a fixed delay after 5.2.

**Write down two intervals**, both measured from the time you noted in 5.2:

- **to `Saruman` down** — this has to stay under `HOSTSYNC` (600 after 3.7).
- **to `morpheus` down** — the end-to-end time. §6.5 sets the card's
  low-battery threshold from it.

One trap in the `prometheus` log: once `morpheus` is down, that host cannot
reach VLAN 40 at all. A `smaug=---` appearing in the same second as
`morpheus=---` is the route going away, not the NAS halting. `smaug` should
already have gone minutes earlier — if it did not, that is the finding, and
the troubleshooting section says where to look.

**What the alert terminal shows, and when.** None of it is quick enough to
time the sequence, which is the whole reason the loops exist:

| Signal | Host | When it appears | Note |
| --- | --- | --- | --- |
| `InstanceDown` | `smaug`, then `morpheus`, `shiva`, `neo` | about 5 minutes after each stops answering | `for: 5m` on a bare `up == 0`, so it covers the `snmp` job too. `morpheus` arrives here as `10.0.99.1` rather than by name, and `shiva` and `neo` follow it because their scrapes route through the firewall — `neo` is still powered and still switching, only unreachable from the monitoring host |
| `SnmpTargetUnreachable` | the same three | about 10 minutes after | `for: 10m`, so it trails `InstanceDown` on the same targets rather than arriving first. There is no `SnmpTargetDown` |
| `RemoteWriteJobStale` | `Saruman` | about 20 minutes after | Five minutes of lookback plus `for: 15m`. `InstanceDown` cannot see an agent that pushes, so `Saruman` never appears under it |
| `RemoteWriteJobStale` | `trinity` | about 20 minutes after | `trinity` pushes through its Alloy agent like `Saruman`, so it is seen the same way, and its blackbox probes fail as the containers stop |
| `HypervisorGuestStopped` | every guest on `Saruman` | not during this test | `for: 1h`, and `homelab_guest_running` stops arriving the moment `Saruman` halts, so it never matures |
| `UpsOnBattery` | — | must not fire at all | Nothing in step 5 writes to the card |

**The UPS itself stays on.** `UpsOnBattery` firing here would mean something
took real power away, and that is not this test.

### 5.4 Power everything back on, in this order

1. `morpheus`, from the KVM in U23, port 8.
2. `trinity`, from its power button. Watch KVM port 7: if the TPM does not
   unseal, the LUKS passphrase prompt is there. It comes before `Saruman`
   because AdGuard on it is `morpheus`'s only forwarder (ADR-0055).
3. `Saruman`, from the iLO at `10.0.30.10`.
4. `smaug`, from the button on the front.

This is the order of
[`move-into-the-32u-rack.md`](records/move-into-the-32u-rack.md#7-power-up-in-this-order)
§7. `Saruman`'s guests come back by themselves if *Start at boot* is set.

### 5.5 Check nothing leaked

Once every target is up again, re-run the tripwire command from 4.1 and the
rule-order command from 2.5.

**The tripwire count must be unchanged.** If it moved, something on CasaBonita
initiated across a segment boundary and that is a finding — stop and
investigate before step 6.

---

## Step 6 — Measure the pack

**Not run, by decision**
([ADR-0121](../adr/0121-accept-the-ups-shutdown-without-a-live-test.md)).

Everything running, step 5 passed, every host back up.

### 6.1 Take a baseline

```bash
for m in upsEstimatedChargeRemaining upsEstimatedMinutesRemaining upsOutputPercentLoad upsBatteryVoltage upsSecondsOnBattery; do printf '%-32s ' "$m"; curl -sG http://localhost:9090/api/v1/query --data-urlencode "query=${m}{device=\"mjolnir\"}" | python3 -c 'import json,sys; r=json.load(sys.stdin)["data"]["result"]; print(r[0]["value"][1] if r else "no data")'; done
```

Write the five numbers down with the time.

### 6.2 Pull the plug

**Unplug the UPS itself from the wall.** Not a host, not the PDU — the UPS.

`UpsOnBattery` should page within about three and a quarter minutes of the
cut. That is correct behaviour.

### 6.3 Read it every two minutes

Re-run the command from 6.1 every two minutes and write down each row.

**Stop when charge reaches 60%, or at twenty minutes, whichever comes first.**
Then plug the UPS back in.

Do not run it down to empty. Step 5 already proved what happens at the bottom,
and a flattened pack needs hours to recover.

### 6.4 Do the arithmetic

If charge fell from 100 to **C** over **M** minutes, the full pack at this
load is about:

```text
M × 100 / (100 − C)  minutes
```

Worked example: 100 → 64 in 18 minutes gives 18 × 100 / 36 = **50 minutes**.

### 6.5 Set the threshold to its final value

You now know two things you did not in step 0: how long the whole shutdown
takes (5.3) and what a minute of pack is worth (6.4).

Set the card's low battery duration, the same field as 0.2, to **the larger
of the step 5.3 end-to-end time and the worst-case bound from 3.8, plus half
again**, rounded up to the next whole minute.
[ADR-0107](../adr/0107-subscribe-trinity-to-the-ups-and-bound-saruman-s-guest-stop.md)
says why the bound counts. One good run is the typical case, and a real cut
can hang a guest in every stage.

Worked example: 5.3 measures 3 minutes 10 seconds to `morpheus` down, and
3.8's bound is 10½ minutes. The larger is 10½, plus half again is 15¾, so
the duration stays at the **16 minutes** 3.8 set. It only moves if step 5
measured longer than the bound. In that case the bound is wrong: find out
why before you raise the duration.

At the 23 % load read on 2026-10-09, the card claimed about 44 minutes of
runtime, so 16 minutes still lets the estate ride out the first half hour
of a cut before anything halts. If 6.4 measured much less than the card
claims, the duration still comes from this rule. What changes is how long a
cut can last before the halt begins, so write that down in step 7.

Confirm with the command from 0.3.

### 6.6 Delete the silence

Immediately, not on expiry. That is the standing rule from
[`fit-the-ups-battery.md`](records/fit-the-ups-battery.md) §3, and both battery
runbooks record deleting late as their one regret.

```bash
curl -sS -X DELETE http://localhost:9093/api/v2/silence/<UUID>
```

Confirm it is gone rather than merely expired:

```bash
curl -sS http://localhost:9093/api/v2/silences | python3 -c 'import json,sys; [print(s["id"], s["status"]["state"]) for s in json.load(sys.stdin)]'
```

Every host is back up and the sequence is proved, so there is nothing left for
it to hide — and one left standing would suppress the first real mains cut
this work exists to catch.

---

## Step 7 — Write down what is now true

| File | What to change |
| --- | --- |
| This file's status block | Built on *date*; sequence takes *N*; pack measured at *M* minutes at *L* % load |
| [`hardware.md`](../hardware.md) Rack paragraph | Replace "not measured" with the measured number |
| [`hardware.md`](../hardware.md) Accessories, UPS entry | The low battery duration you set in 6.5, and that 0.1 read 8 minutes before any change here (factory value not observed). Also the card's second SNMPv3 access-control entry, `10.0.99.1` read-only, from 1.0 |
| [`security.md`](../security.md) mains-loss row | It says the sequence is proved, not armed and unproved, and gives the measured runtime in place of the card's estimate |
| [`fit-the-ups-battery.md`](records/fit-the-ups-battery.md) §5 | Whether the card's runtime series tracked your measurement |
| §1.4 and §3.7 of this file | `HOSTSYNC` stays at 600 as long as 3.6's bound is 9½ minutes. Lower it only if the bound itself falls. A measured run shorter than the bound is not a reason to lower it |
| [`hardware.md`](../hardware.md) outlet-group paragraph | The three groups' turn-off, turn-on and load-shedding settings read under *Before you start* |
| [`network.md`](../network.md) Winterfell notes, and ADR-0013's accounting | The `trinity` → `10.0.99.1:3493` pass/block pair from 4b.1. Done when 4b was applied: `network.md` carries it |
| [`architecture.md`](../architecture.md) `trinity` row | It is a NUT secondary of `morpheus` |

[#574](https://github.com/Gerrrt/HomeLab/issues/574) closed on steps 0 to
4b (the status block), so nothing here closes an issue.

---

## If something goes wrong

**`NutDriverNotConnected` or `NutCommunicationsLost` paged.** These read
`upsmon`'s own logs in Loki (`loki/rules/nut.rules.yaml`), so they fire
whether or not the card still answers SNMP. Until it clears, **the shutdown
is disarmed** on the host it names. Which one paged says where to look:

- `NutDriverNotConnected`, from any host, is the driver on `morpheus`. A
  client that logs it has reached `upsd`, so its network is fine. On
  `morpheus`, run `upsc mjolnir`: if it says `Driver not connected`, the
  `snmp-ups` driver is down, so check that the card answers at
  `https://10.0.99.10`, then *Services → UPS → Save* restarts the driver.
- `NutCommunicationsLost` on `morpheus` is the driver or the card, as above.
  On a client it is that client's path to `upsd` on 3493: `10.0.30.1` from
  `Saruman` (3.3), `10.0.99.1` from `trinity` (4b.4). Run `upsc
  mjolnir@<that address>` there, then re-run its verify step (3.5 or 4b.5).

`smaug` ships no logs, so these alerts never name it.

**`RackAmbientTemperatureCritical` paged.** The AP9335T on the card's
universal I/O port has read over 35 °C for ten minutes at the bottom of the
rack, past the DL360's rated inlet. Check the room first: a closed door, a
heater, or something stacked against the frame's back, which needs its 30 cm
from the wall. Read the DL360's inlet temperature on the iLO to confirm it is
the room and not the probe. If it keeps climbing, shut `Saruman` down cleanly
(it is most of the heat) before its own thermal trip does it hard; the rest
can stay up. `RackAmbientTemperatureHigh` is the same reading over 30 °C, a
warning with time to act.

**`upsc` says `Connection refused`.** Either `upsd` is not listening on that
address (check 1.6) or the pass rule is below the block or the catch-all
(check 2.5). Both look identical from the client.

**`upsc` says `Access denied`.** The credential in 1.4 and the one in 3.3 or
4.2 do not match. Not a firewall problem.

**`morpheus` halted before `Saruman` finished.** The two logs from 5.1 are
how you know: `morpheus=---` appears before `saruman=---`. Raising
`HOSTSYNC` alone will not fix this. `Saruman`'s monitor logged out before its
guests were down, so check 3.7 first:

- the `SHUTDOWNEXIT no` line, and that `upsmon -V` is 2.8.1 or later;
- that the drop-in is loaded: `systemctl show nut-monitor -p Before`
  lists `pve-guests.service`;
- on `Saruman`, `journalctl -b -1 -u nut-monitor -u pve-guests` should show
  `nut-monitor` stopping after `pve-guests`.

If all three hold and `morpheus` still went first, the wait reached
`HOSTSYNC`. The guests took longer than 3.6's bound, so find the stage that
overran before raising anything. Raise 3.8's duration to match any increase
in `HOSTSYNC`, then re-run step 5.

**`smaug` did not halt.** Look at its system log under
*System → Advanced → System Log*. A slave that never saw the shutdown flag was
never connected; the block counter on CasaBonita from 2.5 says whether the
firewall refused it.

**`trinity=---` never appeared, or `trinity` came back with no journal of a
halt.** Run `journalctl -u nut-monitor -b -1` on `trinity`. A secondary that
never logged in never saw the flag. Check 4b.5's `upsc -c` listing, and that
4b.1's pass is above its block.

**`UpsOnBattery` did not fire within about three minutes in 6.2.** It fires on the first
scrape that reads more than 30 seconds on battery. That scrape starts at most
90 seconds after the cut, because scrapes are 60 seconds apart. It can take up
to 45 seconds to finish (the `snmp` job's `scrape_timeout`), and the next rule
evaluation follows within 60 seconds. So the rule fires at most about three
and a quarter minutes after the cut. Its route (`severity="critical"`,
`category="power"`) has `group_wait: 0s`, so the page goes out straight away.
Past that limit, tell the two failures apart before you blame the card:

- **Prometheus at `/alerts` shows `UpsOnBattery` firing, but no page
  arrived.** The fault is in delivery. Check Alertmanager's `/#/alerts` and
  `alertmanager_notifications_failed_total`. The card is fine, so carry on.
- **Prometheus never shows it firing.** Look at `upsSecondsOnBattery` in
  Prometheus. If it stays 0 while the UPS beeps, the card is not reporting the
  transfer — plug back in and stop. If `up{device="mjolnir"}` is 0, the
  scrape is failing instead.

**A real cut later ended with a host stopping uncleanly anyway.** The sequence
outgrew the window. `SmartDriveUnsafeShutdownsGrowing` is what tells you.
Read its description first. On `smaug` it also fires when the halt *did* run
and the UPS then cut its output: a clean TrueNAS shutdown does not move the
S3520's counter, but losing mains afterwards can
([#746](https://github.com/Gerrrt/HomeLab/issues/746)). The page says when a
clean power-off was recorded the same day, but that is a hint, not proof
either way. An earlier manual stop can supply it, and it records a stop as it
begins, not that it finished. A lost file or a stop the hook could not
classify leaves it out even when the halt worked. So check the event itself:
the halt in `smaug`'s shutdown log, its time against `UpsOnBattery`, and
`homelab_clean_shutdown_timestamp_seconds`. If the halt did not run, or ran
too late for the pack, re-time with step 5 and
raise the threshold in 6.5. Packs weaken with age, so a margin that fitted at
install stops fitting eventually.

---

## Why it is built this way

None of this is needed to follow the steps.

### Why step 0 comes first

The card raises its low-battery signal when it estimates a set number of
minutes remain, and that signal is the starting gun: every subscriber begins
halting there, and all of them have to finish before the pack is actually
empty.

APC's usual factory default for `upsAdvConfigLowBatteryRunTime` is **2
minutes**. That value was never read off this card: on 2026-09-23 it already
read 8 (0.1). The timings in 1.4 are 150 seconds before `morpheus` even
begins halting, against the factory 120-second window, before any guest is
counted. Built against the factory value, the hosts would lose power
part-way through the shutdown that exists to prevent exactly that.

8 minutes in step 0 was chosen to be safely too large rather than right.
Thirteen guests then made the worst case to `morpheus` down about 10½
minutes, and 3.8 raised the card to **16 minutes**, the bound plus half
again. At 23 % load and about 44 claimed minutes, that still rides out the
first half hour of a cut. 6.5 was to refine it after a measured run, and
that run will not be made
([ADR-0121](../adr/0121-accept-the-ups-shutdown-without-a-live-test.md)), so
16 minutes stands.

### Why the firewall runs the server

`morpheus` is the only host with an address on every segment, and it sits on
Winterfell natively, so it reaches the card with no firewall rule at all. Its
subscribers reach it without crossing a boundary either. The NUT package was
already installed on it, unconfigured, since 2026-08-20. And a firewall that
halts last is the right order anyway: a hypervisor shutting guests down still
wants DNS and a route while it does it.

### Why the rules narrow rather than open

Read with `pfctl` on 2026-09-20, the *Allow internet* catch-all on both
segments already passes traffic to the gateway's own address on every port
except HTTP, HTTPS and SSH. So both subscribers could already reach 3493 — and
so could every television on CasaBonita. The pass/block pairs in step 2 take
that away from everything except the one host per segment that needs it.

The tripwire checks in 4.1 and 5.5 exist because
[ADR-0016](../adr/0016-open-casabonita-inward-and-keep-it-terminal-outward.md)
requires that nothing on CasaBonita initiates across a boundary. A host talking
to its own gateway is not such a packet, and the unchanged counter is the
proof.

### Why the username and password fields are left empty in 1.3

The pfSense package builds `ups.conf` differently per UPS type. For
`Remote snmp` it writes only the driver name and the address; the *Remote
username* and *Remote password* fields are read for other types and ignored
for this one. Anything the driver needs beyond the address has to arrive
through *Extra Arguments to driver*, which the package appends inside the
`[mjolnir]` section. That is why the v3 credential goes there.

### Why the driver retries for 14 seconds

The card stops answering SNMP for a few seconds about twice a minute. A
45-minute capture on `morpheus` on 2026-11-23 counted 93 such stalls, mostly
3 to 5 seconds and up to 8; the card sends nothing during one, neither a reply
nor an error. With the driver's defaults, one-second retries, NUT gives up at
about 6 seconds, and `upsd` marks the data stale. In the capture only the two
stalls longer than that, 7.1 and 8.2 seconds, became *data stale* spells, each
logged the second its stall passed 6 seconds and cleared on the card's next
answer. The exporter sees the same stalls as scrapes that take 5 seconds or
more: one of its requests waited out the exporter's default 5-second request
timeout and was retried. The scrape itself, with a 45-second
`scrape_timeout`, still succeeds.

`snmp_timeout = 2` with `snmp_retries = 6` gives one unanswered request about
14 seconds, longer than any stall measured. That is a budget per request, not
the time to flag an outage: `upsd`'s 15-second `MAXAGE` counts from the
driver's last message, and how soon a card that is really gone is now marked
stale was not measured. Why
the card stalls at all is not known; it is the card's own behaviour, not the
network's, since ICMP to it lost nothing during the capture.

### Why `smaug` is a subscriber at all

Until 2026-11-06 it was in the media room, not the rack, and nothing
recorded what powered it until 2026-09-20. It ran from the rack's PDU on a
long cord, and since the move into the 32U rack it is on that PDU directly
(outlet 3), so it is on the UPS like everything else on that strip — which makes it the one host holding
irreplaceable data on spinning disks that was going to stop uncleanly every
time the pack ran out.

### Why `trinity` is a subscriber, and `gandalf` is not

Both came onto the PDU in the move into the 32U rack, on 2026-11-07.
`trinity` holds the household's own data, every service of it on a database
or a disk that a hard stop can leave half-written, so it halts with the
first group
([ADR-0107](../adr/0107-subscribe-trinity-to-the-ups-and-bound-saruman-s-guest-stop.md)).
`gandalf` is the range: disposable by decision, and the only copy of
nothing. It is on outside sessions too
([ADR-0125](../adr/0125-keep-gandalf-on-and-stop-ragnarok-on-a-timer.md)),
and a hard stop costs it nothing a rebuild does not restore.

### What this does not prove

Whether each host powers itself back on when mains returns is a BIOS setting
per host and the card's own behaviour. Step 5 never removes power and step 6
never reaches the bottom of the pack, so neither tests it.

Whether `morpheus` should command the UPS to switch its outlets off at the end
is left open. It would make a real cut end with every host restarting when
mains returns, but it needs a write credential on the card, which nothing in
this estate holds. That is an amendment to ADR-0049, not a line here.
