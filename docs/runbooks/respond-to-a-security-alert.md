# Respond to a security alert

What to do when a critical security alert fires. Each alert's `runbook_url`
links to its section here
([#842](https://github.com/Gerrrt/HomeLab/issues/842)).

Most of these alerts are evaluated by the Loki ruler from logs
(`stacks/observability/loki/rules/security.rules.yaml`); the rest come from
Prometheus. The queries below go in Grafana's **Explore**, Loki data source,
at `https://grafana.matrix.elysium:3000`, from a Hicks workstation.

## Before anything else

These hold for every section below.

1. **Do not silence it first.** A silence is a decision that the alert is
   wrong. Look at the evidence before deciding that, and when you do silence
   one, its comment names the issue that explains it (`docs/observability.md`,
   Silences).
2. **Capture the evidence before you change anything.** Run the section's
   query over a window starting well before the alert, and save the result,
   in Explore → Inspect → Data → Download CSV. Loki keeps 30 days, and a fix
   that changes the firewall changes what new logs will say.
3. **Decide whether to isolate.** Isolating something on the house's own
   segments costs the household that device. Isolating a lab guest costs
   nothing. When unsure, isolate the lab and investigate the house.
4. **Write it down.** Open an issue: what fired, what you found, what you
   changed. The changelog entry comes from it.

## SshBruteForceSevere

More than 100 failed SSH authentications on one host in five minutes.

```logql
{host="<host>"} |~ "(?i)failed (password|publickey)"
```

- **Where is it coming from?** The source address is in each line. A source
  on VLAN 30 is the lab, where attack tooling is expected. Confirm it was an
  exercise you are running. A source on VLAN 50 or 99 is a house machine
  doing this, so treat that machine as compromised.
- **Did any attempt succeed?** Query
  `{host="<host>"} |~ "Accepted (password|publickey)"` over the same window.
  An accepted login from the same source is
  [SshLoginFromUnexpectedSubnet](#sshloginfromunexpectedsubnet)'s territory,
  and is the urgent half.
- **Stop it where the traffic actually flows.**
  - **Same VLAN as the target:** pfSense cannot help. For example, a VLAN 99
    source attacking `prometheus`, `oracle` or `trinity` is switched locally
    and never crosses the firewall. Cut the source off at the switch (disable
    its port on neo) or power it down.
  - **Another VLAN:** the traffic is routed, so add a pfSense block for the
    source on its interface (Firewall → Rules), above the pass rules. Then
    kill its existing states (Diagnostics → States, filter on the source,
    Kill), because a block does not end connections already open.
  - **A lab guest:** stop it on `Saruman` (`qm stop <vmid>`). That is faster
    and reversible.

## SshLoginFromUnexpectedSubnet

An SSH login was **accepted** from outside VLAN 50 and VLAN 99.

```logql
{host="<host>"} |~ "Accepted (password|publickey)" != "10.0.50." != "10.0.99."
```

- **Was it you?** A login from the lab (10.0.30.x) or the WireGuard peers
  (172.31.x) may be legitimate work. If so, the rule's source ranges are stale,
  and fixing them is the follow-up, not a silence.
- **If it was not you, treat the host as compromised.** On the host, `who -u`
  and `last -i` show the session and its source. Kill **that session only**:
  find its sshd process (`ps -ef | grep 'sshd: <user>@'`) and `kill` that PID.
  Do not `pkill -u <user>`. For root on morpheus or `Saruman`, that kills the
  firewall's or the hypervisor's own processes, and your access with them.
  Then revoke the credential it used: its line in `~/.ssh/authorized_keys`,
  or the account's password. Then ask how the source reached
  port 22 at all. That is a segmentation question, and
  [TerminalSegmentReachedInternalNetwork](#terminalsegmentreachedinternalnetwork)
  explains how to read it from the firewall.

## SshLoginOutsideExpectedSet

An SSH login was **accepted** on `morpheus`, `prometheus`, `trinity`,
`oracle` or `Saruman` for a host, user and source that are not in the expected set. The
alert's labels name all three. The set is the `login !~` lines in
`SshLoginOutsideExpectedSet`'s expr, in
`stacks/observability/loki/rules/security.rules.yaml`, and each line says
which job or workstation it is for.

```logql
{host="<host>", source=~"authlog|network", app=~"sshd.*|"} |= "Accepted " |= " from <source> "
```

On `Saruman`, which ships only its journal:

```logql
{host="Saruman", unit="ssh.service"} |= "Accepted " |= " from <source> "
```

- **Is the source a Winterfell host?** If so, this is the lateral path the
  rule exists for: a key on that host used to reach this one. Look at what was
  running on the source at that minute, such as a scheduled job, a person's
  session or a Claude Code session, with
  `{host="<source host>"} |~ "session opened|Accepted "` over the same
  window.
- **Was it a job or a workstation you know about?** Then the set is out of
  date. Add one line for that host, user and source, with a comment naming the
  job, in the same PR that added the job. Do not widen an existing line to a
  whole subnet. laptop-02's Wi-Fi address is a lease, so if it changes, change
  that one address.
- **If nobody can say what it was, treat both hosts as compromised.** End the
  session and revoke the key as described in
  [SshLoginFromUnexpectedSubnet](#sshloginfromunexpectedsubnet). Then read
  the source host's own `auth.log` for how *its* session began. The first
  hop is the one that matters.

## FirewallRootSessionHeldOpen

A root SSH session on `morpheus` has been open for over twenty minutes. Every
unattended root login on the firewall is a job that finishes within a minute.
robo's `ControlPersist 10m` on `prometheus` keeps a master open for at most ten
minutes after its last command, so this is a shell or a held tunnel. The alert names the session's source
port.

```logql
{host="morpheus", app="sshd-session"} |= "port <port>"
```

- **Was it you?** A person working as root on the firewall fires this,
  whether through `prometheus`, which is the case it exists for, or from a
  Hicks workstation during a restore. From Hicks, the login line's source is
  a `10.0.50.x` address, and that answers the question. Work as root through
  `prometheus` is what to stop doing: that key belongs to the jobs.
- **If it was not you:** in the firewall's shell (Diagnostics → Command
  Prompt in the GUI, from Hicks), `sockstat -4 -p 22` shows the session.
  Kill **its** `sshd-session` process only, not every root process. Then
  look at `prometheus`'s own `auth.log` and journal for who held the key at
  that minute, and handle `prometheus` as the compromised host.

## FirewallGateRefusedRequest

`homelab-gate` refused a request. It is the forced command that is all
`prometheus`'s root key on `morpheus` can run. The alert's labels give the
source and the reason, for example `an interactive login` or
`an unknown verb`.

```logql
{host="morpheus", app="homelab-gate"}
```

- **Did a deploy just change a job?** A job script newer than the gate it
  calls asks for a verb the gate does not know yet. The `request from` line
  just before the refusal names that verb. If it is a verb the repository's
  `firewall-gate.sh` now has, reinstall the gate: `make firewall-gate` from a
  Hicks workstation (the job key cannot replace itself — see
  `scripts/install-firewall-gate.sh`), then `make firewall-gate ARGS=--check`
  on `prometheus`. The alert should clear within ten minutes.
- **Otherwise someone holds the job key and is trying to do more than read.**
  An `interactive login` or a shell command (`sh`, `cat`, `id`) is that
  someone. Treat `prometheus` as compromised: take the key off morpheus by
  removing its line from root's `authorized_keys` in the GUI's user manager,
  from Hicks, and then follow
  [SshLoginOutsideExpectedSet](#sshloginoutsideexpectedset) to find the
  hop that reached `prometheus`.

## HostFirewallRefused

`prometheus`'s host firewall
([ADR-0203](../adr/0203-fence-prometheus-with-an-nftables-table-of-its-own.md))
refused a packet, or, in log mode, would have. The labels give the source
address, the port and the chain: `input` is `22` on the host itself,
`forward` is a port Docker publishes. A `forward` line shows the
container's port, so speedtest-tracker's `8443` reads `443`.

Which mode is it in? On `prometheus`:

```bash
systemctl show homelab-host-firewall -p ActiveState --value
cat /etc/default/homelab-host-firewall 2>/dev/null || echo "MODE=log (the default)"
```

Then read the lines in Grafana's Explore, Loki:

```logql
{log_type="journal", transport="kernel"} |= "homelab-host-fw"
```

- **Name the source.** Look the address up in
  [`network.md`](../network.md). One of the estate's own hosts on a port it
  uses (an agent pushing to `9090`, `trinity` reading) means the set in
  `systemd/host/homelab-host-firewall.nft` is missing it. Add the address to
  the set in a pull request. Once it has merged and converge has pulled it,
  run `make install-host-units` and then
  `sudo systemctl restart homelab-host-firewall` on `prometheus`.
- **In log mode nothing was refused.** The alert is the measurement
  [`restore-the-stack.md`](restore-the-stack.md#fence-the-host) asks for
  before enforcing. Fix the set first, then enforce.
- **A household device on Hicks on `3000` or `8443`** is a person opening
  Grafana or the speed test from a phone or another computer. Add it to
  `admin` only if they should have it.
- **Anything else on Winterfell knocking on a port it never uses**, or a
  sweep of ports, is what this alert is for. Treat the source host as
  compromised: read its own logs in Loki, and follow
  [SshLoginOutsideExpectedSet](#sshloginoutsideexpectedset) for any login
  it made.
- **Locked out?** Log in on the laptop's own keyboard in the rack and run
  `sudo systemctl stop homelab-host-firewall`. That removes the table at
  once.

## BackupGateRefusedRequest

`homelab-backup-gate` on `oracle` refused a request. It is the forced command
that is all the two backup keys can run there
([ADR-0204](../adr/0204-let-the-backup-keys-add-to-oracle-and-never-delete.md)).
The labels say whose key it was (`prometheus` or `trinity`), where it came
from, and the reason, for example `no such verb` or
`area volumes/sensitive is not this key's`.

```logql
{host="oracle", log_type="journal"} |= "homelab-backup-gate: "
```

- **Did you just run `scripts/install-backup-gate.sh --check`?** It sends one
  shell command on purpose, to prove the key is pinned, and that refusal is
  this alert. It resolves after ten minutes. Nothing to do.
- **Did a deploy just change a backup script?** A script newer than the gate
  asks for a verb, or a shape, the installed gate does not know. The request
  line just before the refusal names it. If the repository's
  `scripts/backup-gate.sh` has it, re-run `scripts/install-backup-gate.sh`
  from the Mac, then `scripts/install-backup-gate.sh --check` on the host
  named in the alert.
- **Otherwise someone holds that backup key and is trying to do more than
  add a backup.** A delete (`rm`), a shell, or another host's area is that
  someone. Nothing on `oracle` was removed: the gate has no verb for it. Treat
  the host named by the profile as compromised. On `oracle`, as `atropos`,
  put a `#` at the start of that key's line in `~/.ssh/authorized_keys`, from
  the Mac:

  ```bash
  ssh -t atropos@10.0.99.30 nano .ssh/authorized_keys
  ```

  Then follow [SshLoginOutsideExpectedSet](#sshloginoutsideexpectedset) to
  find the hop that reached that host.

## HostCredentialTouched

A kernel audit rule on `prometheus`, `trinity` or `oracle`
([ADR-0208](../adr/0208-audit-the-key-hosts-into-loki.md)) saw one of three
things: an `authorized_keys` file or sshd's configuration written, or a `.ssh`
directory moved (`homelab_ssh`); the sops age key read by a program other
than sops (`homelab_agekey`); or sudoers changed (`homelab_sudoers`). The
labels give the host, the key, the program and `audit_auid`, the login user's
number (`4294967295` means no login: a service or a timer did it).

The scheduled backup jobs read the age key with `age` and `age-keygen` every
night, and do not fire this
([ADR-0241](../adr/0241-let-the-backup-jobs-read-the-age-key-without-paging.md)).
So a firing with no login is not one of them.

Read the lines in Grafana's Explore, Loki. The `PATH` lines at the same
second name the file:

```logql
{host="<host>", transport="audit"} |~ "homelab_|PATH"
```

Use the host from the alert's labels: this rule fires on `prometheus`,
`trinity` or `oracle`.

- **Was it you?** Pinning a key on `oracle`, adding your own key, or
  `scripts/bootstrap.sh` reading the age key, all within the last ten
  minutes: nothing to do. It resolves on its own.
- **A `.ssh` directory moved** leaves its new files unwatched until the rules
  are loaded again. Look at it, then re-run the installer below.
- **Otherwise treat the host as compromised.** Someone with a login there is
  setting up a way back in, or taking the key that opens the stack secrets.
  Read the host's `sshd` lines for the login that ran the program, and follow
  [SshLoginOutsideExpectedSet](#sshloginoutsideexpectedset). For an age key
  read, assume every secret in `secrets/` for that host's stacks is out, and
  rotate them.

### Install the audit rules

Once per host, and again after a user, a `.ssh` or an age key directory is
added, or the rules in `scripts/install-host-audit.sh` change, which `--check`
reports. Converge does not install them: a host watches the paths its last
`--install` wrote, and a path added to the script since is not watched there.
Each line is one command, run as it stands.
Each run ends in `--check`, which reads a canary file and waits for that read
to reach the journal. Expect one `HostPersistenceChanged` warning for each
host, because installing the rules changes `/etc/audit`.

On `prometheus`, as `robo`, once converge has pulled the change:

```zsh
cd /home/robo/code/Gerrrt/HomeLab && sudo scripts/install-host-audit.sh --install
```

On `trinity`, as `rabbit`, the same way:

```zsh
cd ~/code/Gerrrt/HomeLab && sudo scripts/install-host-audit.sh --install
```

`oracle`'s only deployment checkout is the wiki's, `/opt/wiki/HomeLab`, which
moves only when the wiki is deployed and can be weeks behind `main`. So run it
from the Mac. It copies the script over and asks for `atropos`'s sudo password:

```zsh
cd ~/code/Gerrrt/HomeLab && git pull --ff-only && scripts/install-host-audit.sh --target atropos@10.0.99.30
```

`--check` in place of `--install` checks without changing anything, and
`--print` shows the rules the host would get.

## HostPersistenceChanged

The same audit rules as [HostCredentialTouched](#hostcredentialtouched), for
changes you also make: an account (`homelab_accounts`), a file under
`/etc/systemd/system`, cron or `/etc/ld.so.preload` (`homelab_persist`), and
the audit or journald configuration (`homelab_audit`). It warns and does not
page.

- **Did you just run `make install-timers`, `make install-host-units`, the
  audit installer, or add a user?** That is this alert. Nothing to do.
- **A package upgrade** can enable a unit; `audit_exe` then reads
  `/usr/bin/dpkg` or a helper it runs. Nothing to do.
- **Otherwise** read the `PATH` lines as for HostCredentialTouched to find
  the file, and read the file. A unit or cron line you did not write is
  someone's way back in: treat the host as compromised, as above.

## SwitchLoginFromUnexpectedSource

Someone logged in to `neo`, the core switch, from a source other than the
three it expects: the switch LAN, desktop-02 (`10.0.50.90`), or Home
Assistant's read-only `homeassistant` user from `trinity` over the API.
The alert's labels name the user, the source address and the service.

```logql
{host="neo"} |= " logged in from "
```

- **Was it you?** SSH jumped through morpheus arrives as `10.7.7.1` and does
  not fire. A login straight from `prometheus` or another Winterfell host does,
  because no pass for it is supposed to exist.
- **If it was not you, end the session first.** From the switch LAN or WinBox
  by MAC, `/user active print` shows it, and `/user active request-logout`
  with its number ends it. Then change that user's password or key, and read
  `/log print where topics~"system"` around the login for any change made.
- **Then find the path.** A source outside the switch LAN reached the switch
  through a pass on morpheus, or through the switch's own management list
  being wider than the firewall. `network.md`'s LAN notes name every pass
  that should exist. Anything else on the switch LAN interface is the fault.

## FirewallAddressClaimed

A machine sent ARP for one of `morpheus`'s own addresses, or for one of the
fourteen reservations pinned in its ARP table. The alert's labels name the
address and the interface; the kernel line names the MAC.

```logql
{host="morpheus", app="kernel"} |~ "arp: "
```

- **The firewall's own address (`10.0.N.1`) is the serious case.** Something
  on that segment is telling its neighbours it is the gateway. On Degens,
  find the device by MAC in the Kea lease log
  (`{host="morpheus", app="kea-dhcp4"} |= "<mac>"`) and in the eero app, and
  remove it from the network: block the device in the eero app, or unplug it
  from the wired guest switch. Assume the guests on that segment at the time
  had their unencrypted traffic read.
- **A pinned reservation.** If the host's network card or board was replaced,
  the reservation is stale: correct its MAC in Kea and the alert stops. If
  not, another device is claiming that host's address; find it by MAC as
  above, on the segment the alert names.
- **Then read `arp -an -i <interface>` on `morpheus`** from Hicks. The
  firewall's own entries are permanent and the kernel refused the change, so
  the table should be unchanged; the attack is on the other hosts' tables,
  which `morpheus` cannot see.

## DecoyTouched

Something connected to the OpenCanary decoy on `prometheus`
([ADR-0187](../adr/0187-put-an-opencanary-decoy-on-the-management-segment.md)).
The alert names the source address and the port it touched. Nothing in this
repository connects to the decoy, so treat the first one as real.

Not every decoy logs a connection. Telnet on 23, SSH on 2222 and MySQL on
3306 log a bare TCP connect; FTP, the web login, MSSQL and the others log
only once a visitor sends a login or a request. A port scan that only
completes the handshake on 21 or 80 raises nothing.

To prove the chain from decoy to page, from any host on the management
segment (for example `oracle`), then silence the alert with a comment saying
it was a test:

```bash
nc -zv 10.0.99.20 2222                                # SSH: logs the connect
nc -zv 10.0.99.20 23                                  # telnet: logs the connect
curl -s --max-time 5 ftp://probe:probe@10.0.99.20/    # FTP: logs the login
```

If no page arrives within two minutes, find where it stopped:
`docker logs opencanary --since 10m | grep logtype` on `prometheus` (the
decoy saw it), then the query below in Grafana's Explore (Alloy shipped it),
then the alert in Alertmanager (the ruler fired it, and the route to ntfy
is next).

```logql
{service_name="opencanary"} |= `"logtype": ` | json | logtype >= 2000
```

- **Name the source.** A `10.0.99.x` address is in
  [network.md](../network.md#winterfell--vlan-99--management); anything else
  came through the firewall, and its segment says which pass let it. The Kea
  lease log names a pooled address.
- **Read what it tried.** A single connection to one port is a scan's
  first step; a username on FTP, telnet, SSH or the web login is someone
  trying credentials. The passwords are blanked before they reach Loki, so the
  log never holds a real one typed by mistake.
- **If you did it yourself** (a scan from a workstation, a mistyped port), say
  so in the alert's silence comment and move on. Otherwise treat the source as
  compromised: take it off the network, and read its own logs in Loki and its
  Wazuh agent for the hours before.

## TerminalSegmentReachedInternalNetwork

pfSense **passed** a packet from VLAN 10, 20 or 40 toward another internal
segment, the switch LAN, the WireGuard peers or, over IPv6, a ULA. ADR-0002
says that path does not exist.

```logql
{app="filterlog", action="pass", interface="<interface>"}
```

The interface is in the alert's labels. On these three interfaces only the
tripwire rule logs a pass, so every line this returns is one of the lines the
alert matched; the alert's own expression in `security.rules.yaml` has the
per-source destinations and the IPv6 arm.

- **Which rule passed it?** Each filterlog line carries the rule's tracker
  number. In pfSense, Firewall → Rules on the interface named in the alert;
  hover a rule to see its tracker.
- **What changed?** Check `make check-firewall` on the monitoring host first.
  It diffs `docs/firewall-claims.yaml` against the live ruleset and names the
  drift. Then Diagnostics → Backup & Restore → Config History shows who
  changed what and when.
- **Put it back.** Revert to the last good revision from Config History, or
  follow [`restore-the-firewall.md`](restore-the-firewall.md) if the config
  itself is suspect. Then check that the tripwire is silent again.
- **Then ask what crossed.** The destination addresses in the captured lines
  are where to look next.

## LabSegmentReachedInternalNetwork

pfSense passed a packet from VLAN 30, or from the WireGuard peers, toward the
house. This is the same failure as above, from the segment that holds attack
tooling, so it is the more serious of the two.

```logql
{app="filterlog", action="pass"} |~ `,(10\.0\.30|172\.31\.0)\.[0-9]+,(10\.0\.(10|20|40|50|99)|10\.7\.7)\.[0-9]+,`
```

- **Contain first.** Until the rule is fixed, stop the source guest on
  `Saruman` (`qm stop <vmid>`), or for a 172.31.x source, stop WireGuard on
  `phoenix` (`systemctl stop wg-quick@wg0`).
- **Then follow the section above.** Find the rule, check
  `make check-firewall` and Config History, and revert. A 172.31.x source
  also means the ADR-0042 blocks are missing, or ordered below the
  catch-all ([`open-the-remote-path.md`](open-the-remote-path.md)).

## RangeSubnetLeaked

pfSense logged a packet whose source is in `172.30.30.0/24`, the range bridge
on `gandalf`. That bridge has no physical port and no gateway (ADR-0017), so
the packet was forwarded out by a guest that should not forward. Either
`ragnarok` has forwarding on, or a target has a NIC on `vmbr0`.

```logql
{app="filterlog"} |~ `,172\.30\.30\.[0-9]+,[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+,`
```

- **Unless [`build-the-playground.md`](build-the-playground.md) §9 is being
  run on purpose right now, contain first.** `gandalf` and `ragnarok` now stay
  on between sessions ([ADR-0125](../adr/0125-keep-gandalf-on-and-stop-ragnarok-on-a-timer.md),
  [ADR-0209](../adr/0209-keep-ragnarok-on-as-a-desktop-that-reaches-hackthebox.md)), so powering the
  hypervisor off drops a kept desktop. Prefer the narrower containment below —
  stop the leaking guest or its targets — over a full power-off.
- **Then find which guest.** The source address names the target. On
  `ragnarok`, run §8's third check: forwarding, and NAT in either table.
  Docker resets `ip_forward` at every daemon start. On `gandalf`, run
  `qm config <vmid> | grep ^net` for each target: every NIC must say
  `bridge=vmbr1`.
- **A `pass` rather than a `block`** also means a firewall rule now passes a
  source outside `10.0.30.0/24` on `igc0.30`. Treat that as the
  `LabSegmentReachedInternalNetwork` case above: find the rule and revert it.

## UnknownDeviceOnManagementSegment

A MAC address took a DHCP lease on VLAN 99 for the first time in seven days.
Everything that belongs there has a reservation.

```logql
{app="kea-dhcp4"} |= "<mac>"
```

- **Did you just plug it in?** If so, give it a reservation and add it to
  `docs/network.md`
  ([`add-monitored-device.md`](add-monitored-device.md)), and the alert has
  done its job.
- **If not, find it.** In pfSense, Status → DHCP Leases shows the address
  it got. The switch's MAC table, at neo's management UI on 10.7.7.2 (from
  Hicks), shows the port it is on.
- **Cut it off** by disabling that switch port, and delete its lease. Then
  check what it talked to: query filterlog for its address.

## SuricataHighPriorityAlert

A priority-1 signature fired on a watched interface.

```logql
{app="suricata", priority="1"}
```

- **igc0.20 (Skids, IoT):** treat the device as compromised until shown
  otherwise. That segment exists on the assumption that its devices already
  are. Identify it from the source address, then cut it off at the switch or
  remove it from the IoT SSID.
- **igc0.10 (Degens, guest):** the segment has no route inward (ADR-0013).
  Drop the device from the guest SSID; there is nothing to hunt for.
- **A signature you believe is wrong** gets suppressed in Suricata, not
  silenced in Alertmanager
  ([`enable-suricata.md`](enable-suricata.md)), with the reason recorded.

## IngestAuthNotEnforced

The ingest proxy on 10.0.99.20 answered a request with no token with
something other than its own 401. Until this is fixed, anything that can route
there can read, write or delete metrics and logs.

- **Check what each port is bound to.** On the monitoring host, run
  `docker ps --format '{{.Names}}  {{.Ports}}'`. Healthy looks like this:
  - `prometheus` and `loki` on `127.0.0.1:9090` and `127.0.0.1:3100`;
  - `ingest-proxy` on `10.0.99.20:9090` and `10.0.99.20:3100`.

  Prometheus or Loki on `0.0.0.0` or `10.0.99.20` is the direct exposure.
- `make logs SERVICE=caddy` shows whether the proxy is up and what it is
  answering.
- **Before redeploying, find out what changed.** `make up` deploys whatever
  the checkout holds, so if a local edit caused this, it would redeploy the
  edit.
  1. Run `git status` and `git diff` in the deployment checkout.
  2. Save the diff as evidence (`git diff > ~/ingest-auth-diff.txt`).
  3. Restore the committed files (`git checkout -- <file>`), then `make up`.

  If the committed config is itself the problem, the fault is in
  `stacks/observability/compose.yaml` or `stacks/observability/Caddyfile`
  (ADR-0067).

## PfNotRunning

pf, the packet filter, is disabled on morpheus. No inter-VLAN rule is being
enforced, so every segment can reach every other.

- In pfSense, Diagnostics → Command Prompt: `pfctl -s info` shows the state.
  `pfctl -e` enables it.
- If it was disabled in the config (System → Advanced → Firewall & NAT,
  *Disable all packet filtering*), untick it. If it will not stay enabled,
  [`restore-the-firewall.md`](restore-the-firewall.md).
- Afterwards, check whether anything crossed while it was off: query filterlog
  for the window. With pf disabled there may be no log lines at all, and that
  is the answer.

## The rest

Three more of the main stack's critical security-category alerts have their
own runbooks, which their `runbook_url`s point at (the lab's own Prometheus on
`alexander` is out of this page's scope):

- `PveFirewallDisabled` and `PveFirewallPolicyAccept`:
  [`build-the-playground.md`](build-the-playground.md) §4.
- `IsoChecksumMismatch`:
  [`build-the-lab-templates.md`](build-the-lab-templates.md).
