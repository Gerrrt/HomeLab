# Runbook: Close the firewall to its own segments

**Target:** `morpheus`, the firewall (pfSense CE 2.9.0)
**Time:** about 40 minutes, most of it the rule edits in §2 to §5
**You will need:** the pfSense web UI from a Hicks workstation, a shell on
`prometheus`, and the console at the rack in case a step locks the UI out

[ADR-0129](../adr/0129-close-the-firewalls-own-addresses-and-take-passwords-off-its-ssh.md)
decides this. Every interface's *Block SSH/HTTPS/HTTP to pfSense* rows named
only that interface's address, so every segment reached the admin UI and `sshd`
on the firewall's WAN address, and Hicks reached them on the lab's gateway as
well. This makes the blocks name `This Firewall (self)`, adds one pass for
`prometheus`, and then turns off password login to `sshd`.

> [!CAUTION]
> **Do §1 before anything else, and do §6 last.** §6 turns off SSH passwords.
> A machine whose key is not on `admin` before then can only get back in
> through the web UI or the console.

**The way back if the UI stops answering from Hicks** is the console at the
rack: log in as `admin` with the web UI's password (the console menu has been
password protected since 2026-11-23), then **15) Restore recent
configuration**, and pick the configuration from before your edit.

**The second way back goes through `neo`'s serial console.** pfSense's
anti-lockout rule still passes ssh, http and https on `10.7.7.1` to anything
on the switch LAN. But no `neo` port carries the switch LAN except the trunk
to `morpheus`, and no port is free, so a laptop needs a port borrowed for it
first. Over the network, `neo` is reached only through `morpheus`. The
USB-to-RJ45 console cable ([`hardware.md`](../hardware.md)) does not need
`morpheus`:

1. Plug the cable into `neo`'s console port and a laptop, open a terminal on
   it at 115200 8N1, and log in as `gerrrt`.
2. Pick a port whose device can go offline until you are done, never the
   port to `morpheus`. Note its PVID, so you can put it back:

   ```text
   /interface bridge port print where interface=etherN
   ```

3. Move it to the switch LAN:

   ```text
   /interface bridge port set [find interface=etherN] pvid=7
   ```

   Then check that `/interface bridge vlan print` lists `etherN` as untagged
   on VLAN 7.
4. Unplug that port's device, cable the laptop in, and give the laptop a
   static `10.7.7.50/24`, because the switch LAN has no DHCP. The UI is at
   `https://10.7.7.1`.
5. Afterwards, set the port's PVID back to what step 2 printed and plug its
   device back in.

---

## 1. Put every administering key on `admin`, and prove each one

`sshd` already accepts keys. Two are authorised today: `prometheus`'s, and one
other.

1. On each machine you administer the firewall from over SSH (the Hicks
   MacBook and desktop, at least), print the key's fingerprint:

   ```bash
   ssh-keygen -lf ~/.ssh/id_ed25519.pub
   ```

2. Compare against what the firewall holds:

   ```bash
   ssh root@10.0.99.1 'ssh-keygen -lf /root/.ssh/authorized_keys' | awk '{print $2}'
   ```

3. For each machine whose fingerprint is missing, paste its **public** key
   (the `.pub` file, never the private one) under **System → User Manager →
   admin → Authorized SSH Keys**, on its own line, then **Save**.

4. From each of those machines, prove the key works with passwords out of
   the way:

   ```bash
   ssh -o PreferredAuthentications=publickey -o PasswordAuthentication=no admin@10.0.99.1 true && echo key-ok
   ```

**You should see** `key-ok` from every machine. Do not go on to §6 until
you do.

## 2. Winterfell (OPT1)

**Firewall → Rules → Winterfell.**

### 2.1 Add the pass for `prometheus`

| Setting | Value |
| --- | --- |
| Action | Pass |
| Interface | Winterfell |
| Address family | IPv4 |
| Protocol | TCP |
| Source | Address or alias, `10.0.99.20` |
| Destination | Address or alias, `10.0.99.1` |
| Destination port range | SSH (22) to SSH (22) |
| Description | `Allow SSH to pfSense from prometheus` |

### 2.2 Re-point the two blocks, and add the third

Edit *Block HTTPS to pfSense* and *Block HTTP to pfSense*, then add *Block SSH
to pfSense* (copy one of them and change the port).

| Setting | Value |
| --- | --- |
| Action | Block |
| Address family | IPv4+IPv6 |
| Protocol | TCP |
| Source | Any |
| Destination | **This Firewall (self)** |
| Destination port range | SSH (22), HTTPS (443), HTTP (80): one per row |
| Description | `Block SSH to pfSense`, `Block HTTPS to pfSense`, `Block HTTP to pfSense` |

### 2.3 Order

Drag them to the top of the interface so it opens:

1. `Allow SSH to pfSense from prometheus`
2. `Block SSH to pfSense`
3. `Block HTTPS to pfSense`
4. `Block HTTP to pfSense`

Everything else follows in the order it already had. **Apply Changes.**

Then, from `prometheus`, prove its key still gets in before going further. It
runs only the firewall's gate since
[ADR-0150](../adr/0150-hold-the-job-key-to-a-forced-command-on-the-firewall-and-off-trinity.md),
so ask the gate for its version rather than running `true`:

```bash
ssh -o BatchMode=yes root@10.0.99.1 version && echo prometheus-ok
```

If that fails, the pass is wrong or below the block. Fix it from the UI on
Hicks, which nothing on Winterfell's tab has touched.

### 2.4 Close every other port

Since 2026-11-30 Winterfell is closed to the firewall on every port, as
Degens is (§4). Below *Block NUT to pfSense*, the last of the pair
[`shut-down-on-the-ups.md`](shut-down-on-the-ups.md) §4b.1 adds, add these
five rows in this order:

| Action | Family | Protocol | Source | Destination | Description |
| --- | --- | --- | --- | --- | --- |
| Pass | IPv4 | TCP/UDP | *Winterfell net* | *Winterfell address*, port 53 | `Allow DNS to the gateway` |
| Pass | IPv4 | UDP | *Winterfell net* | *Winterfell address*, port 123 | `Allow NTP to the gateway` |
| Pass | IPv4 | ICMP, echo request | *Winterfell net* | *Winterfell address* | `Allow ping to the gateway` |
| Pass | IPv4 | UDP | `10.0.99.20` | `10.0.99.1`, port 161 | `Allow SNMP to pfSense from prometheus` |
| Block, logged | IPv4+IPv6 | Any | Any | **This Firewall (self)** | `Block everything else to pfSense` |

`make check-firewall` fails on Winterfell's `other` row until the block is
there. It does not count DNS and NTP on the gateway, ICMP, or a host-scoped
pass, so a missing pass reads `PASS` while something breaks. Prove the four
from `prometheus` (the NTP pass with `sntp`, or `chronyc sources` if `sntp`
is not installed there):

```bash
dig +short @10.0.99.1 example.com                   # an address
sntp 10.0.99.1                                      # an offset, not a timeout
ping -c 2 10.0.99.1                                 # two replies
ssh root@10.0.99.1 version && echo prometheus-ok    # the gate, unchanged
curl -s localhost:9090/api/v1/query \
  --data-urlencode 'query=up{job="snmp",instance="10.0.99.1"} == 1 and on (instance) snmp_scrape_pdus_returned{instance="10.0.99.1"} > 0' \
  | jq -r '.data.result | length'                   # 1, not 0
```

Read the scrape at least two minutes after **Apply Changes**. The job scrapes
every 60 seconds with a 45-second timeout, so a failed scrape can take about
105 seconds to replace the last good one. The query returns a series only when
`up` is 1 and the scrape returned PDUs.

and from `trinity`, `upsc mjolnir@10.0.99.1 ups.status`, which reads `OL`.

## 3. Hicks (OPT2)

**Firewall → Rules → Hicks.** This tab is the one that can lock you out. The
UI you are using arrives by *Allow HTTPS to pfSense on its management address*,
and that pass must stay **above** the blocks.

Edit the three existing blocks, *Block SSH to pfSense*, *Block HTTPS to
pfSense* and *Block HTTP to pfSense*, the same way as §2.2: source **Any**,
destination **This Firewall (self)**, family **IPv4+IPv6**. Then drag the three
up so the top of the tab reads:

1. `Allow SSH to Winterfell`
2. `Allow HTTPS to pfSense on its management address`
3. `Block SSH to pfSense`
4. `Block HTTPS to pfSense`
5. `Block HTTP to pfSense`
6. `Allow DNS to the resolver`, and the rest in their existing order

What matters is that the blocks sit above *Allow Hicks access to
ImaginationLAN*, which passes TCP to the lab's gateway, `10.0.30.1`. **Apply
Changes**, then reload the UI to prove the UI still answers.

Since 2026-11-30 Hicks is closed on every other port as well. Below *Block
HTTP to pfSense*, and still above *Allow Hicks access to ImaginationLAN*, the
tab has five more rows. A rebuild adds them in this order:

| Action | Family | Protocol | Source | Destination | Description |
| --- | --- | --- | --- | --- | --- |
| Pass | IPv4 | TCP/UDP | *Hicks net* | *Hicks address*, port DNS (53) | `Allow DNS to the gateway` |
| Pass | IPv4 | UDP | *Hicks net* | *Hicks address*, port NTP (123) | `Allow NTP to the gateway` |
| Pass | IPv4 | ICMP, echo request | *Hicks net* | *Hicks address* | `Allow ping to the gateway` |
| Reject | IPv4 | TCP | *Hicks net* | *Hicks address*, port 853 | `Reject DNS over TLS to the gateway` |
| Block, **Log** ticked | IPv4+IPv6 | Any | Any | **This Firewall (self)** | `Block everything else to pfSense` |

The reject answers Android's DNS-over-TLS probe with a reset, so the phone
falls back to port 53 at once instead of waiting out a timeout. Leave **Log**
unticked on it. The block must sit **below** every pass to `10.0.99.1` near the top of the
tab: the admin UI, *Allow SSH to Winterfell*, *Allow DNS to the resolver*,
*Allow NTP* and *Allow ping to Winterfell*. Above any of them, it locks the
UI and `sshd` out from Hicks. Before **Apply Changes**, have the console or
a laptop on `neo` ready, as above. Then, from a Hicks workstation:

```bash
ssh admin@10.0.99.1 true && echo ssh-ok
curl -sk -m 5 -o /dev/null -w 'ui %{http_code}\n' https://10.0.99.1/
dig +short @10.0.50.1 example.com     # an address
sntp 10.0.50.1                        # an offset, not a timeout
ping -c 2 10.0.50.1                   # two replies
nc -z -G 4 10.0.30.1 53; case $? in 0) echo OPEN ;; 1) echo blocked ;; *) echo 'NOT RUN' ;; esac
```

**You should see** `ssh-ok`, `ui 200`, an address, two replies and
`blocked`. The last is the lab's gateway, which Hicks reached on every TCP
port before this. `-G` bounds the connect on macOS's `nc`; on Linux, use
`-w 4` in its place. `NOT RUN` means `nc` is missing (exit 127), so the check
did not happen. It is not a pass.

## 4. CasaBonita, ImaginationLAN, Skids and Degens

On each of these four tabs, edit the three existing blocks as in §2.2: source
**Any**, destination **This Firewall (self)**, family **IPv4+IPv6**. They
already sit above every pass that could reach the firewall, so leave the order
as it is.

On Degens the three are named *Block SSH*, *Block HTTP* and *Block HTTPS*.
Rename them to match the other tabs while you are there.

On ImaginationLAN, source **Any** rather than *ImaginationLAN net* also
covers the WireGuard peers (`Tunnel_Peers`), which arrive on that interface from
another network. **Apply Changes** once, after the last tab.

All four tabs go further since 2026-11-30. CasaBonita and ImaginationLAN
have their own parts below. On Degens and Skids, below the
three blocks each has passes from its own *net* to its own *address* for DNS
(TCP/UDP 53), NTP (UDP 123) and ICMP echo, then a logged block of everything
else to **This Firewall (self)**, IPv4+IPv6. A rebuild of either tab adds those
four rows in that order. On both, every segment block has **Log** ticked, the
block toward the untagged LAN is IPv4+IPv6, and below the segment blocks sits a
logged *Block access to the tunnel peers* (IPv4, destination `Tunnel_Peers`).
Each tripwire is IPv4+IPv6 and points at an alias of its own,
`Degens_Tripwire` or `Skids_Tripwire`: every internal prefix but the
segment's own, and `fc00::/7`. For Skids that is eight entries:
`10.0.10.0/24`, `10.0.30.0/24`, `10.0.40.0/24`, `10.0.50.0/24`,
`10.0.99.0/24`, `10.7.7.0/24`, `172.31.0.0/24` and `fc00::/7`. Then run
`restore-the-firewall.md` step 5's `Skids_Tripwire` check: 2, then 8.

Skids passes nothing else to its gateway: on 2026-11-30 nothing on it used
the gateway for more than DHCP, DNS and ping, and the firewall serves the
segment no NUT, mDNS relay or UPnP for a device to need.

Skids has one more row, directly above its logged block: a block with
**Log** unticked, IPv4, UDP, from *Skids net* to *Skids address*, port
`21065`, named *Drop the Ring cameras UDP to the gateway, unlogged*. The Ring
cameras send to that port in bursts of about 5,000 packets in ten minutes.
Nothing on the firewall serves it, and logged, they were 14,017 lines in the
first hour. A rebuild that leaves the row out still closes the firewall to
Skids, but floods Loki.

`make check-firewall` fails on the `other` row until the block is there, but it
proves only the closure: it does not count the gateway's DNS and NTP as other
ports and does not evaluate ICMP, so the block without the three passes still
reads `other: []` while the segment loses DNS, NTP and ping. Check those from a
device on the segment, the guest Wi-Fi for Degens:

```bash
dig +short @10.0.10.1 example.com     # an address
sntp 10.0.10.1                        # an offset, not a timeout
ping -c 2 10.0.10.1                   # two replies
```

Skids has no device you can type on. Read its use of the gateway off the state
table instead, from a Hicks workstation:

```bash
ssh admin@10.0.99.1 'pfctl -ss | grep "^igc0.20 " | grep -oE "(tcp|udp|icmp) 10\.0\.20\.1:[0-9]+ <-" | sort | uniq -c'
```

**You should see** states to `:53`, and to `:8` when an eero pings its gateway,
and no *Block everything else to pfSense* line from `10.0.20.x` to
`10.0.20.1` for DNS (53), NTP (123) or an ICMP echo request. Other lines under
that rule are a device probing a port nothing serves, which is what the
block is for. The Ring cameras' bursts leave no line only while the unlogged
row above is in place.

ImaginationLAN has the same four rows since 2026-11-30, from *ImaginationLAN
net* to *ImaginationLAN address*, placed directly under *Block NUT to pfSense*
and above *Allow internet*, so `Saruman`'s *Allow NUT from Saruman* still sits
above the block. Its block's source is **Any**, which covers the tunnel peers
as the three above do. Two more rows on that tab changed the same day: *Block
access to the untagged LAN* (the segment's, not the peers') is IPv4+IPv6, and
the tripwire is IPv4+IPv6 toward the `Lab_Tripwire` alias, `House_Segments`
plus `fc00::/7`. And **Log** is ticked on the segment's five *Block access to
…* rules (Degens, Skids, CasaBonita, Hicks, Winterfell). Check from a lab guest that resolves at the gateway, such as
`alexander`:

```bash
dig +short @10.0.30.1 example.com     # an address
sntp 10.0.30.1                        # an offset, not a timeout
ping -c 2 10.0.30.1                   # two replies
```

and from `Saruman`, that `upsc mjolnir@10.0.30.1 ups.status` still answers.

The rest of the Degens tab, below that block, is what its monitoring needs,
and a restore older than 2026-11-30 lacks it:

1. **Firewall → Aliases → IP**, add `Degens_Tripwire`, type **Network(s)**:
   `10.0.20.0/24`, `10.0.30.0/24`, `10.0.40.0/24`, `10.0.50.0/24`,
   `10.0.99.0/24`, `10.7.7.0/24`, `172.31.0.0/24` and `fc00::/7`. Every
   internal prefix but Degens' own: eight entries.
2. Tick **Log** on the five *Block access to …* rules (Hicks, Winterfell,
   CasaBonita, ImaginationLAN, Skids) and on *Block access to the untagged
   LAN*, and set that last one's family to **IPv4+IPv6**.
3. Below them, add *Block access to the tunnel peers*: block, **IPv4**,
   source *Degens net*, destination the `Tunnel_Peers` alias, **Log**.
4. Edit the tripwire rule (*TRIPWIRE (issue 223) …*): family **IPv4+IPv6**,
   destination `Degens_Tripwire`, **Log** ticked. It stays below every block
   and directly above *Allow everything else*.

**Apply Changes**, then run `restore-the-firewall.md` step 5's
`Degens_Tripwire` check: 2, then 8.

CasaBonita has the same shape since 2026-11-30, with one more pair. Below the
three blocks: the same DNS, NTP and ping passes to *CasaBonita address*, then
the existing *Allow NUT from smaug* and *Block NUT to pfSense*, moved up from
below the segment blocks, then the logged block of everything else to
**This Firewall (self)**, IPv4+IPv6. The NUT pass has to stay above that
block, or `smaug` loses the UPS and would not shut down on a power cut
([ADR-0049](../adr/0049-shut-down-on-the-ups-from-a-nut-server-on-the-firewall.md)).
A rebuild of that tab adds the rows in that order. Check from `smaug`, the one
host there with a shell:

```bash
dig +short @10.0.40.1 example.com     # an address
sntp 10.0.40.1                        # an offset, not a timeout
ping -c 2 10.0.40.1                   # two replies
upsc mjolnir@10.0.40.1 ups.status     # OL, or OB on battery
```

and on `morpheus`, `upsc -c mjolnir@localhost` must list `10.0.40.30`.

The rest of the CasaBonita tab, below that block, is what its monitoring
needs, and a restore older than 2026-11-30 lacks it:

1. **Firewall → Aliases → IP**, add `CasaBonita_Tripwire`, type **Network(s)**:
   `10.0.10.0/24`, `10.0.20.0/24`, `10.0.30.0/24`, `10.0.50.0/24`,
   `10.0.99.0/24`, `10.7.7.0/24`, `172.31.0.0/24` and `fc00::/7`. Every
   internal prefix but CasaBonita's own: eight entries.
2. Tick **Log** on the five *Block access to …* rules (Hicks, Winterfell,
   Degens, ImaginationLAN, Skids) and on *Block access to the untagged LAN*,
   and set that last one's family to **IPv4+IPv6**.
3. Below them, add *Block access to the tunnel peers*: block, **IPv4**,
   source *CasaBonita net*, destination the `Tunnel_Peers` alias, **Log**.
4. Edit the tripwire rule (*TRIPWIRE (issue 223) …*): family **IPv4+IPv6**,
   destination `CasaBonita_Tripwire`, **Log** ticked. It stays below every
   block and directly above *Allow internet*.

**Apply Changes**, then run `restore-the-firewall.md` step 5's
`CasaBonita_Tripwire` check: 2, then 8.

## 5. The switch LAN

**Firewall → Rules → LAN.** Add the three blocks from §2.2 with interface
**LAN**, and drag them to the top of the user rules. pfSense's generated
*anti-lockout rule* still sits above them and keeps `10.7.7.1` reachable; that
is the second way back and it is meant to stay. **Apply Changes.**

The switch LAN goes further since 2026-11-30, the way Degens does. Below the
three blocks it has passes from *LAN net* to *LAN address* for DNS (TCP/UDP
53) and NTP (UDP 123), and from `10.7.7.2` to *LAN address* for `neo`'s syslog
(UDP 5514). Then comes a logged *Block everything else to pfSense* to **This
Firewall (self)**, IPv4+IPv6, and then the six blocks toward the VLANs. The
stock *Default allow LAN IPv6 to any rule* is disabled, so the only IPv6 the
tab passes is the anti-lockout rule's ssh, http and https to the firewall's
link-local. A rebuild of that tab adds those rows in that order. As on Degens,
`make check-firewall` sees the block but not the passes above it, so check
`neo` itself afterwards. From `prometheus`, `make backup-switch` still exits
0. In Grafana, `{host="neo"}` gains a `log-heartbeat` line within five
minutes. On the switch, `/system ntp client print` reads `synchronized`.

## 6. Turn off SSH passwords

Only once every machine in §1 printed `key-ok`.

**System → Advanced → Admin Access → Secure Shell:** set **SSHd Key Only** to
**Public Key Only**, then **Save**. Leave *Allow Agent Forwarding* off. Root
login stays as it is: `prometheus`'s jobs log in as `root`, by key.

## 7. Verify

From `prometheus`, in a checkout of this branch or of `main` after it merges:

```bash
make check-firewall
```

**You should see** every line `PASS`, including the four `firewall` lines per
interface (ssh, http, https and other ports). Winterfell, CasaBonita, ImaginationLAN, Skids and Degens reach none
of the firewall's addresses. Hicks reaches `Winterfell` on ssh and https, and
on other ports only `Winterfell`, for the resolver and NTP there. The
switch LAN reaches its own address and its link-local, through the anti-lockout
rule. A `FAIL` names the interface, the port and the address by segment. Fix
the rule it points at rather than the claims file.

Then prove it with packets, from `prometheus`. The WAN address is read off the
firewall and never typed or printed. It comes from the `ifconfig` half of the
gate's `pf-rules` verb, the same read `make check-firewall` makes. The WAN is
`igc0.2`, VLAN 2 on the trunk, since 2026-12-18
([`network.md`](../network.md#wan)); after a rollback to `em0`, match `em0`
instead. An empty `$wan` would let both probes print the expected answer
untested, so the block refuses to run them on one:

```bash
wan="$(ssh root@10.0.99.1 pf-rules | sed -n '/^@@HOMELAB-IFCONFIG@@$/,$p' \
  | awk '/^igc0\.2:/{f=1; next} /^[^[:space:]]/{f=0} f && /inet /{print $2; exit}')"
if [ -z "${wan}" ]; then
  echo 'no WAN address read: the probes would test nothing'
else
  curl -sk -m 5 -o /dev/null -w 'https %{http_code}\n' "https://${wan}/"
  timeout 5 bash -c "</dev/tcp/${wan}/22" && echo 'ssh OPEN' || echo 'ssh blocked'
fi
unset wan
```

**You should see** `https 000` and `ssh blocked`. On 2026-11-13 the same two
read `https 200` and an open port.

And that passwords are gone, from a Hicks workstation: `prometheus`'s key
runs only the gate's verbs, and the gate refuses anything else with exit 126:

```bash
ssh admin@10.0.99.1 "sshd -T | grep -E '^(passwordauthentication|kbdinteractiveauthentication|permitrootlogin) '"
ssh -o PreferredAuthentications=password -o PubkeyAuthentication=no admin@10.0.99.1 true
```

**You should see** `passwordauthentication no`, `kbdinteractiveauthentication
no` and `permitrootlogin yes` from the first, and `Permission denied
(publickey)` from the second.

Last, from Hicks still: the UI at `https://10.0.99.1` loads, and
`ssh admin@10.0.99.1` logs in without asking for a password.

## Rollback

- **One rule wrong:** fix it in the UI from Hicks. If it is the Hicks tab
  that broke, use one of the two ways back below. `prometheus`'s key cannot
  help: it runs only the gate, whose verbs only read
  ([ADR-0150](../adr/0150-hold-the-job-key-to-a-forced-command-on-the-firewall-and-off-trinity.md)).
- **The UI unreachable from Hicks:** the console at the rack, logged in as
  `admin`, **15) Restore
  recent configuration**, and choose the one saved just before the change.
  Or borrow a port on `neo` over its serial console and use `https://10.7.7.1`,
  as the top of this runbook describes.
- **A key missing after §6:** set *SSHd Key Only* back to *Password or Public
  Key* from the UI, add the key, and set it again.
