# Runbook: Build `odin`, the guest that runs `stacks/soc`

**Target:** `odin` — a second guest on `Saruman`, ImaginationLAN (VLAN 30)
**Time:** about two hours, an evening; the domain's agent rollout (§11) is a
second evening
**You will need:** the Proxmox web UI on `Saruman` (or a shell on it through
the KVM or `shiva`), an Ubuntu Server ISO, a shell on `alexander` for §7 and
§9, and a domain admin on `bahamut` for §11
**Before this:** the domain — [#414](https://github.com/Gerrrt/HomeLab/issues/414),
[`build-the-lab-domain.md`](build-the-lab-domain.md), built 2026-09-25.
Everything up to §10 can be done without it, but §10's checks will pass on a
SIEM with nothing to say: an agentless Wazuh still has nothing to say.

This builds the host [ADR-0030](../adr/0030-give-the-security-tooling-its-own-guest-and-its-own-stack.md)
called for: Wazuh and Velociraptor in one stack on a guest of their own,
because `alexander`'s 8 GiB cannot hold the lab's four services and an
OpenSearch whose vendor minimum is 6 GiB before the dashboard, and because
`make down STACK=lab` must not mean "stop detection, and stop the ability to
see that detection stopped" in one command.

It is the shape of [`build-the-lab-guest.md`](build-the-lab-guest.md), and it
leans on it: where a step is identical, this says so and points there rather
than carrying a second copy that drifts.

---

## 0. What is decided, and why

| | Decision | Why this and not the obvious alternative |
| --- | --- | --- |
| Name | `odin` | Continues the segment's summons: `shiva`, `alexander`, and ADR-0029's six. Minted in ADR-0030 |
| Address | `10.0.30.60/24` | Static below `.100`, the next decade after `alexander`'s `.40` and the domain's `.50` block. Decided in ADR-0030 |
| VMID | `160` | Last octet legible from `qm list`, as `alexander` is `140` |
| Kind | **VM, not LXC** | Same reason as `alexander`: `cgroup: host`, `cap_drop`, a Docker socket mount, and now `vm.max_map_count`, which an LXC cannot set for itself at all |
| OS | **Ubuntu Server LTS** | Same reason as `alexander`, and check it the same way: `config.alloy` tails `/var/log/auth.log` and `/var/log/syslog`, and a journald-only install collects nothing from either while reporting healthy. §10 is the check |
| vCPU | 4 | OpenSearch and fifteen Wazuh daemons are not single-threaded; the host has 48 threads and compute was never the constraint (ADR-0007) |
| RAM | **24 GiB** | Grown from 16 at the Wazuh 5.0 cutover ([ADR-0233](../adr/0233-cut-odin-over-to-wazuh-5.md)). The indexer's heap is 8 GiB and its limit 10, for 5.0's ~130 shards at ADR-0030's 25 per GiB; the stack's limits add up to about 15 GiB. The rest is **vulnerability detection's burst room**: it downloads a CVE feed and unpacks ~8.5 GB of content (into `/var/wazuh-manager/queue` on 5.0), and that import, repeated on the content manager's schedule, drove an 8 GiB guest into memory+IO thrash that wedged it for minutes at a time on the 2026-09-27 build. 16 GiB was sized for that with a 3 GiB heap ([ADR-0118](../adr/0118-give-the-wazuh-indexer-three-gib-of-heap.md)); 24 keeps the same headroom over the larger heap. `Saruman` has the RAM since 2026-12-24. Revisit if vulnerability detection is ever turned off |
| Disk | **Two: 48 GB for the OS, 96 GB for data** | The OS disk holds Ubuntu, Docker and the images: about 8.4 GB live, and during a re-pin a second full set, because a pull needs the old images (still running) and the new ones at once. It was 32 GB until 2026-10-07, when a Wazuh re-pin took `/` to 99% and odin was grown online to 48 ([#1027](https://github.com/Gerrrt/HomeLab/issues/1027)); `make up` now removes the images a deploy superseded. The data disk, mounted at `/srv/soc-data`, holds the two stores that grow: the indexer's ~7 GB of alerts at 30 days plus the vulnerability feed and the inventory and states indices, and Velociraptor's datastore, whose collections get large fast. They are separate so a hunt that collects too much fills the data disk and not `/` ([#439](https://github.com/Gerrrt/HomeLab/issues/439)), and so ADR-0030's heap-not-disk sizing has a filesystem that can prove it wrong. Bounded, not measured. Both on **`large_data`**, the SSD mirror, not the spindles: the indexer is the heaviest writer in ADR-0007, and that pool measured 7,952 random write IOPS at queue depth 1 against the HDD mirror's 741 ([#527](https://github.com/Gerrrt/HomeLab/issues/527)). `ssd=1`, `balloon 0` and `iothread=1` for the same reasons `alexander` has them |
| First user | **uid 1000** | Velociraptor's config directory and the rendered files are owned by the deploying user, and the first user the installer creates is 1000. Wazuh 5.0's images no longer care which uid renders (they read their certificates and credentials as root, then drop to 101), but every path in this runbook assumes the first user: do not create a second one to deploy from |

> [!IMPORTANT]
> **`odin` holds the evidence, and it is backed up.** `golem`
> ([`build-the-backup-guest.md`](build-the-backup-guest.md),
> [#485](https://github.com/Gerrrt/HomeLab/issues/485)) takes it, every disk,
> in its nightly 21:00 job to PBS with its datastore on `erebor`
> ([ADR-0053](../adr/0053-run-pbs-on-saruman-with-its-datastore-on-smaug-over-nfs.md)),
> since 2026-10-03. Before that it had revert and no backup
> ([ADR-0027](../adr/0027-defer-proxmox-backup-server-until-there-is-somewhere-to-send-it.md)).
> A backup is not a revert point for an exercise: snapshot the guest in
> Proxmox before each one, so an exercise can be undone without a restore.

## 1. Create the VM

On `Saruman`, as for `alexander` (§1 there explains every flag; nothing about
them changes except the numbers):

```bash
qm create 160 \
  --name odin \
  --ostype l26 \
  --cpu host --cores 4 --sockets 1 \
  --memory 24576 --balloon 0 \
  --scsihw virtio-scsi-single \
  --scsi0 large_data:48,discard=on,iothread=1,ssd=1 \
  --scsi1 large_data:96,discard=on,iothread=1,ssd=1 \
  --net0 virtio,bridge=vmbr0 \
  --agent enabled=1 \
  --onboot 1 \
  --ide2 local:iso/ubuntu-26.04.1-live-server-amd64.iso,media=cdrom \
  --boot order='scsi0;ide2'
```

`--onboot 1` matters more here than it did for `alexander`: nothing converges
this stack, and a SIEM that stays down after a hypervisor reboot is a SIEM
whose gap nobody sees until the next exercise.

**`large_data`, not `local-lvm`.** The SSD pool exists since 2026-09-19 and
`alexander` has lived on it since 2026-09-20; `odin` joins it rather than
being the one guest left on the spindles. `ssd=1` makes the guest see a
non-rotational disk. The pool is shared with `alexander`'s 100 GiB and the
domain's six ([#414](https://github.com/Gerrrt/HomeLab/issues/414)) — check `pvesm status` and `lvs large_data` for room before creating the disk.
Leave the cache at the Proxmox default; `alexander`'s §1 explains why that is
right on this array too (SSD Smart Path, no controller cache, capacitor-backed
drives).

**`--agent enabled=1` installs nothing.** As `alexander`'s §1 found on
2026-09-20: once the guest has a network, install the agent inside it, or
`qm shutdown`, `qm reboot` and a quiesced `vzdump` all fail:

```bash
sudo apt-get install -y qemu-guest-agent && sudo systemctl start qemu-guest-agent
```

`qm guest exec 160 -- uptime` from `Saruman` is the check.

The agent is also how this guest's disks page. `Saruman` asks it for
`get-fsinfo` every ten minutes, and the estate's `GuestDiskCritical` and
`GuestDiskWillFillIn24h` read the answer
([ADR-0070](../adr/0070-let-guest-disk-capacity-cross-read-through-the-hypervisor.md)).
`qm guest cmd 160 get-fsinfo` should list `/` and `/srv/soc-data`.

## 2. Install Ubuntu Server

As `alexander`'s §2, with these values. **Hostname `odin`** — every metric and
log line this guest ships to the lab is labelled with it, and so is every
alert in `soc.rules.yaml`.

| | |
| --- | --- |
| Address | `10.0.30.60/24` |
| Gateway | `10.0.30.1` |
| DNS | `10.0.30.1` — Unbound on the gateway ([ADR-0010](../adr/0010-keep-the-resolver-on-the-gateway.md)) |

Install OpenSSH. Skip the snap Docker. **Install onto the 48 GB disk only**,
and give `ubuntu-lv` the whole volume group as `alexander`'s §2 says. Leave
the 96 GB disk untouched in the installer. It becomes the data disk next,
outside LVM, so it can be read on any machine without reassembling a volume
group.

### SSH: keys only

`alexander`'s §2 makes its `sshd` key-only, and this guest needs the same
step for the same reasons. It is installed by hand from the ISO, so it does not
inherit the template's `allow-pw: false`. Its `sshd` answers all of VLAN 30,
where the weak domain lives and ARP spoofing is expected. And it holds the SOC
certificate authority's key and its own age key (§5, §6). OpenSSH takes
passwords unless told otherwise, and the installer also writes
`/etc/ssh/sshd_config.d/50-cloud-init.conf`. The drop-in below sorts before
that file, and `sshd` keeps the first value it reads, so the drop-in wins over
whatever cloud-init wrote.

Log in from Hicks with your key and keep that session open, so a mistake
cannot lock you out. Then:

```bash
sudo tee /etc/ssh/sshd_config.d/10-homelab.conf > /dev/null <<'EOF'
# Keys only (build-the-soc-guest.md §2). Read before sshd_config's own lines
# and before cloud-init's 50-cloud-init.conf, and sshd keeps the first value
# it reads, so these win.
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
X11Forwarding no
EOF
sudo sshd -t && sudo systemctl reload ssh
```

Then, from Hicks, in a new terminal, prove both halves. `ControlPath=none`
makes each probe open a fresh connection instead of reusing the session you
kept open:

```bash
ssh -o ControlPath=none -o PubkeyAuthentication=no -o PreferredAuthentications=password barnabas@10.0.30.60 true
```

```bash
ssh -o ControlPath=none -o PreferredAuthentications=publickey -o PasswordAuthentication=no barnabas@10.0.30.60 true
```

The first must fail with `Permission denied (publickey)`, and the second must
succeed.

### The data disk

The indexer's data and Velociraptor's datastore live here
([#439](https://github.com/Gerrrt/HomeLab/issues/439)), and `compose.yaml`
reaches them through `SOC_DATA_DIR`, `/srv/soc-data` by default. Find the
disk by size rather than by letter, since letters are assigned at boot:

```bash
lsblk -o NAME,SIZE,TYPE,MOUNTPOINT
```

The 96G disk with no partitions and no mountpoint is the one, normally
`sdb`. Partition it, make the filesystem, and mount it by UUID:

```bash
sudo parted -s /dev/sdb mklabel gpt mkpart soc-data ext4 0% 100%
sudo mkfs.ext4 -L soc-data /dev/sdb1
sudo mkdir -p /srv/soc-data
sudo chattr +i /srv/soc-data
echo "UUID=$(sudo blkid -s UUID -o value /dev/sdb1) /srv/soc-data ext4 defaults,nofail,x-systemd.device-timeout=30s 0 2" | sudo tee -a /etc/fstab
sudo systemctl daemon-reload && sudo mount /srv/soc-data
```

**`chattr +i` on the empty mountpoint is the guard.** With the disk mounted,
the attribute belongs to the directory underneath and changes nothing.
Unmounted, nothing can create anything inside `/srv/soc-data`, so the two
directories the stack needs cannot exist there. Docker then refuses to start
the indexer and Velociraptor with *no such file or directory*, where it would
otherwise write the evidence store onto the OS disk and fill `/`.
`nofail` lets the guest boot, and be reached over SSH, when the disk is
missing. The stack still stays down.

Then the three directories, owned by the users that write them:

```bash
sudo install -d -m 0750 -o 101 -g 101 /srv/soc-data/wazuh5-indexer
sudo install -d -m 0700 -o root -g root /srv/soc-data/velociraptor
sudo install -d -m 0750 -o 101 -g 101 /srv/soc-data/wazuh5-manager-queue
df -h /srv/soc-data
```

The Wazuh 5.0 images run their services as uid and gid 101; Velociraptor runs
as root with every capability dropped (`compose.yaml`, DIFFERENCE 4).
`wazuh5-manager-queue` (`/var/wazuh-manager/queue`) is where vulnerability
detection's ~8.5 GB of content and the agent event queue persist, on the data
disk (§0) rather than the OS disk it would otherwise fill on the first start.
The `wazuh5-` names are the cutover's ([ADR-0233](../adr/0233-cut-odin-over-to-wazuh-5.md)),
which gave 5.0 new directories beside 4.14's; on `odin`,
[`finish-the-wazuh-5-move.md`](finish-the-wazuh-5-move.md) removes the old
ones. `df` must show about 94G on `/dev/sdb1`. A reboot now, and `df -h /srv/soc-data` after it, proves the
`fstab` line before any data depends on it.

### No network in the initramfs

Ubuntu 26.04's initramfs is dracut's. It carries systemd-networkd and a
catch-all, `zzzz-dracut-default.network`, that runs DHCP on every interface,
so `ens18` asks the lab's DHCP server for an address before netplan's static
`10.0.30.60` applies. On `odin`'s four boots before 2026-11-18 that was a lease from the pool, `.101`, `.101`, `.102` and `.115`, read from its own journal. The address is dropped at switch-root,
seconds later, but the request has crossed the segment with the guest's MAC
and, as `fenrir`'s capture showed for its own, its hostname. The root disk is
local, so the initramfs needs no network at all. Leave it out, as `fenrir`
does ([`build-the-sensor-guest.md`](build-the-sensor-guest.md) §3) and as
dracut's own `no-network` profile does:

```bash
sudo tee /etc/dracut.conf.d/10-homelab-no-network.conf >/dev/null <<'CONF'
# odin: no networking in the initramfs (build-the-soc-guest.md §2).
# The root disk is local. With systemd-networkd in the image, its catch-all
# DHCPs ens18 before netplan's static address applies.
# Same line as dracut's own dracut.conf.d/no-network profile.
omit_dracutmodules+=" net-lib systemd-networkd "
CONF
ls /var/run/reboot-required 2>/dev/null && echo 'reboot first'
k="$(uname -r)"
sudo cp -p "/boot/initrd.img-$k" "/boot/initrd.img-$k.pre-no-network"
sudo update-initramfs -u -k "$k"
sudo lsinitrd -m "/boot/initrd.img-$k" | grep -E 'net-lib|systemd-networkd'   # nothing
```

If `reboot first` prints, the running kernel may not be the one the next boot
uses. Reboot, then run the last four lines, so that the image rebuilt and
checked is the one the next boot uses. On 26.04, `update-initramfs` is
dracut's wrapper, and every later kernel is built with the file in place.

`update-initramfs` prints `dracut[E]: Module 'dyn-netconf' depends on module
'systemd-networkd', which can't be installed`, here and at every later
kernel. That is the omit working, not a failure. `dyn-netconf` comes with
`cloud-initramfs-dyn-netconf`, which the ISO installs, and all it does is
configure the network in the initramfs. The `lsinitrd` line is the check.

The copy is the way back. If the new image does not boot, open VM 160's
console in the Proxmox web UI (*Saruman → 160 → Console*). Reset the VM and
hold Esc to show GRUB's menu, which Ubuntu hides by default. Press `e` on the
first entry, add `.pre-no-network` to the end of the file name on the `initrd`
line, and boot with Ctrl-X. Then remove the dracut file and run
`sudo update-initramfs -u -k "$(uname -r)"` again.

Reboot, and check that nothing before switch-root asked for an address:

```bash
sudo journalctl -b -o short-iso | awk '/Switching root/{exit} {print}' | grep -cE 'DHCPv4|zzzz-dracut-default'   # 0
ip -4 -o addr show ens18 | awk '{print $4}'   # 10.0.30.60/24
```

Then delete the copy.

## 3. Docker, sops, age, and the repository

Identical to `alexander`'s §3 — the Docker repository, `git clone` into
`~/code/Gerrrt/HomeLab`, `age` from apt and `sops` from its release page at the version
that section names. Deploy from a checkout **on this host**: `make render`
writes into the tree it runs from.

Before going further, the one check this stack adds:

```bash
id -u
```

Must print `1000`, the first user (§0).

And the one directory this stack cannot leave to the clone's ownership:
Velociraptor's config directory. Velociraptor runs as root with every
capability dropped (`compose.yaml`, DIFFERENCE 4), so — with no
`CAP_DAC_OVERRIDE` — it can only write `server.config.yaml` on its first start
into a directory it owns, and the clone leaves this one owned by you:

```bash
sudo chown root:root ~/code/Gerrrt/HomeLab/stacks/soc/velociraptor/etc
```

The datastore (§2, `/srv/soc-data/velociraptor`) is already root's; this is the
config dir in the checkout, which §12 backs up with the guest because the
internal CA's private key lands inside it. Skip this and the container
crash-loops with `open /etc/velociraptor/server.config.yaml: no such file` —
the generate step silently failing to write, not a permissions error where you
are looking.

## 4. The kernel prerequisite

OpenSearch refuses to start unless the host allows 262,144 memory-mapped
areas per process; the default is 65,530. The setting is not namespaced, so the
container cannot set it and compose cannot carry it — this is the "prerequisite
outside its own compose file" ADR-0030 names as a real if small departure from
every other stack here.

```bash
printf 'vm.max_map_count = 262144\n' | sudo tee /etc/sysctl.d/99-wazuh-indexer.conf
sudo sysctl --system
sysctl vm.max_map_count
```

The last line must print `262144`. A file under `sysctl.d` survives a reboot,
which is why it is not `sysctl -w` alone.

## 5. Its own age key, and the eight secrets

**On `odin`, never on the monitoring host** — `alexander`'s §4 explains why
`bootstrap.sh` refuses when the key it would write already belongs to another
rule, and the same refusal means the same thing here.

```bash
cd ~/code/Gerrrt/HomeLab
make secrets-init STACK=soc
```

Then:

```bash
make secrets-edit STACK=soc
```

[`secrets/soc.example.yaml`](../../secrets/soc.example.yaml) says what each of
the eight is for. Generate the passwords with `make gen-secret`, and read the
note there first: Wazuh 5.0 takes 12 to 64 characters from letters, digits and
`. , _ + : @ % ^ = ~ -`, with one of each class, so each of the five Wazuh
passwords is gen-secret's output with one of those symbols added. `!`, `$` and
quotes are refused. `make render` checks all five before it writes anything.

`INGEST_TOKEN` is not generated here. It is `odin`'s token for the
lab's ingest proxy, and its other copy is `INGEST_TOKEN_ODIN` in
`secrets/lab.sops.yaml` on `alexander`. Copy it from there with
`make secrets-get STACK=lab NAME=INGEST_TOKEN_ODIN`. Without it,
`make up STACK=soc` refuses, and the proxy would refuse every push anyway
([#834](https://github.com/Gerrrt/HomeLab/issues/834)).

Commit and push `.sops.yaml` and `secrets/soc.sops.yaml` from here, then:

```bash
python3 scripts/check_sops_rules.py
```

`secrets/soc.sops.yaml` must resolve to the `secrets/soc...` rule and not to
the catch-all. That is the whole point of the rule.

## 6. The Wazuh certificates

The indexer, manager and dashboard authenticate to each other with mTLS from
a CA of their own — **not** the lab CA, for the reasons ADR-0030 gives: this CA
issues the identities the containers use to trust each other, and the one 5.0
agents will verify on 1517; the lab CA issues server leaves that browsers
verify, and neither tool wants the other's. The `wazuh.certs` service is in the
same `compose.yaml` as the rest, behind the `certs` profile so `make up` never
runs it. Compose resolves every `${VAR:?…}` in the file before it runs any one
service, so `.env` has to exist first — render writes it, and does no harm run
again later by `make up`:

```bash
make render STACK=soc
docker compose -f stacks/soc/compose.yaml --profile certs run --rm wazuh.certs
ls -ln stacks/soc/wazuh/certs/ stacks/soc/wazuh/ca/
```

`certs/` holds the leaves, each `root:101` `0640`: the three 5.0 images start
as root, read them, and drop to 101, and each refuses a mounted certificate
that group cannot read. Among them are `wazuh.manager-remoted.pem` and
`wazuh.manager-apid.pem`, the agent listener's and the API's, without which the
5.0 manager does not start. `ca/` holds the CA and its private key, outside the
directory any container mounts. Both are gitignored. **`ca/` is the one thing
here to keep**: every 5.0 agent will pin this CA, and `golem`'s nightly backup
of the guest is its only other copy.

`caddy` and `alloy` read three of the leaves too, as members of group 101
(`group_add` in `compose.yaml`), so no file is opened wider than that.

> [!NOTE]
> The mint downloads nothing
> ([ADR-0094](../adr/0094-vendor-the-wazuh-cert-tool-and-mint-the-soc-ca-offline.md)).
> `scripts/wazuh5-certs-mint.sh` runs inside the stack's own pinned indexer
> image with no network, and mints with the 5.0 cert tool vendored in
> `stacks/soc/wazuh/certs-tool/`. It refuses to run a tool whose sha256 isn't
> the one `VENDORED` pins, and says both hashes. That refusal means the tool and
> `VENDORED` were changed apart: re-vendor rather than edit. When the `wazuh/*`
> images move to a new release, `scripts/vendor-wazuh-certs-tool.sh <url>`
> fetches its tool (once for soc, once with `DEST` for scratch), and `git diff`
> on those directories is the review. Dependabot bumps the image tags and can't
> do this part.

## 7. Open the lab's doors

**On `alexander`.** This guest's Alloy pushes to the lab's Prometheus and Loki.
The two `ports:` blocks in `stacks/lab/compose.yaml` and the two port lines in
`stacks/lab/.env.example` were commented from the day that stack landed,
waiting for a client with no scrape alternative; this guest was expected to be
that client (ADR-0030), and `phoenix` got there first —
[`build-the-jumpbox.md`](build-the-jumpbox.md) §5 published all four in 2026-09
([#436](https://github.com/Gerrrt/HomeLab/issues/436)). There is nothing to
edit. Confirm the doors are open before going on:

```bash
ss -ltn '( sport = :9443 or sport = :13100 or sport = :9090 or sport = :3100 )'
```

Since [#1430](https://github.com/Gerrrt/HomeLab/issues/1430), `9443` and
`13100` must show `10.0.30.40`, which is the lab's ingest proxy over TLS, and
`9090` and `3100` must show `127.0.0.1` only, which is the stores behind it.
`10.0.30.40` or `0.0.0.0` on `9090` or `3100` is an old plain publish:
`alexander`'s checkout is behind (`stacks/lab/README.md`). If either is missing, `cd ~/code/Gerrrt/HomeLab &&
git pull && make up STACK=lab` and check again. Read the comment above each block in `compose.yaml` once — it says what
is listening on the segment that exists to hold attackers, and that is a thing
to know rather than discover.

## 8. Bring it up

Back on `odin`:

```bash
cd ~/code/Gerrrt/HomeLab
git pull
make render STACK=soc
make up STACK=soc
```

`render` writes `.env` and, into `stacks/soc/wazuh/credentials/.rendered/`, one
credentials file per Wazuh component and the manager's `authd.pass`.
Velociraptor's first admin password goes into
`stacks/soc/velociraptor/.rendered/`. `render` refuses if any key is missing,
and if any of the five Wazuh passwords breaks 5.0's rule.

The first start is slow, and slow in a particular order. Watch it:

```bash
make ps STACK=soc
```

The indexer initialises its security index from its credentials (about a
minute), the manager waits for the indexer to be healthy and then starts its
daemons and the engine, which indexes into the indexer itself (another two),
and the dashboard waits for both. Velociraptor generates its config, creates the `admin` account and
then **downloads the client release from GitHub to build client packages** —
on `odin` a Windows MSI and a Linux RPM, with no Debian package (read from the
datastore on 2026-10-10) — that is the outbound connection you will see, and it is why
`start_period` on that service is two minutes. Three to five minutes to all
healthy is normal.

If the indexer or Velociraptor fails at once with *failed to mount local
volume … no such file or directory*, the data disk is not mounted, or §2's three
directories were never made. That is §2's guard working. `findmnt
/srv/soc-data` says which; do not create the directories anywhere else to
get past it.

If the indexer stays unhealthy past that, the first thing to check is §4:

```bash
docker logs soc-wazuh-indexer 2>&1 | grep -i max_map_count
```

## 9. The detections, and the lab's scrape

Wazuh 5.0 ships its own index templates and ISM policies, which keep every
index at one shard with no replica and roll the events, findings and metrics
data streams over by size ([ADR-0233](../adr/0233-cut-odin-over-to-wazuh-5.md)).
There is nothing to apply. What 5.0 does not ship is **the lab's detections**:
on 5.0 they are Sigma rules in the indexer, not files the manager reads, so
they are loaded rather than mounted:

```bash
cd ~/code/Gerrrt/HomeLab
python3 scripts/wazuh5_ruleset.py load --container soc-wazuh-indexer
```

It reaches the indexer through `docker exec` with the admin certificate the
stack mounts, so no password is typed. It puts `stacks/soc/wazuh/ruleset/`
into the Content Manager's draft space, replays every case in its `tests/`, and
promotes the lab's rules to the custom space only if every case passes. A
failure promotes nothing and says which case. Run it again after any change
to the ruleset; the indexer keeps what it loaded across restarts.

Then **on `alexander`**, check the lab's Prometheus scrapes it. The
`velociraptor` job at the foot of `stacks/lab/prometheus/prometheus.yaml` is
live in the tracked file; it landed commented, for the reason the `windows`
job did (a scrape of an address that does not exist yet is `InstanceDown`
firing from the day the file deploys), and was uncommented once `odin` was
built. If `alexander`'s checkout is behind that, `make up STACK=lab`. Then
`up{job="velociraptor"}` must be 1 in the lab's Prometheus.

## 10. Verify — including the things that fail quietly

On `odin`, the checks for this stack alone:

```bash
docker compose -f stacks/soc/compose.yaml config -q
make ps STACK=soc
make check-container-health STACK=soc
```

Not `make validate`: it pulls the images of every stack in the repository,
about 38 GB, onto a 48 GB OS disk. Leave the full suite to CI or a host with
the room. Then the things those checks cannot see:

**The two UIs, from Hicks.** `https://10.0.30.60/` is the Wazuh dashboard
(`admin`, `WAZUH_INDEXER_ADMIN_PASSWORD`); `https://10.0.30.60:8889/` is Velociraptor
(`admin`, `VELOCIRAPTOR_INITIAL_ADMIN_PASSWORD` — change it in the GUI now,
because the value in SOPS is inert from here on). Both are self-signed and
both browsers will warn; the two leaves from the lab CA are the named
follow-up in ADR-0030. The existing 50 → 30 rule carries both; no firewall
change anywhere. Both pass through the stack's `caddy`, which serves the
dashboard's leaf on both ports and answers Hicks's `10.0.50.0/24`
only (#1139). Prove the other half from any VLAN 30 host but `odin` — a
dotfiles VM, or `alexander`:

```bash
for p in 443 8889; do curl -sk -o /dev/null -w "$p %{http_code}\n" https://10.0.30.60:$p/; done
```

Both `403`. A `200` or a `302` there means the UI answers the lab segment
again: a `ports:` line has come back on `wazuh.dashboard` or `velociraptor`.

**The crossing, in the lab's Grafana** — Explore, Prometheus datasource:

```promql
elasticsearch_clusterinfo_up{job="wazuh-indexer"}
elasticsearch_cluster_health_status{job="wazuh-indexer",color="green"}
up{job="velociraptor"}
```

All three must be `1`. The first is the proof that Alloy's exporter speaks to
this OpenSearch at all — the component it wraps promises "reasonable attempts"
at compatibility, not a guarantee — and it is the series every rule in
`soc.rules.yaml` stands on. If it is absent rather than `0`, the push from
`odin` is not arriving: check §7.

**The log sources**, Loki datasource — the same check `alexander`'s §7 exists
for, for the same reason:

```logql
count by (job) (count_over_time({host="odin"} [15m]))
```

Three jobs at minimum: `/var/log/auth.log`, `/var/log/syslog` and
`/var/log/journal`. Two is a journald-only install, and `sudo apt-get install
-y rsyslog` fixes it.

**And that the SIEM is ingesting**, which is the one thing this whole stack is
for. In Explore, after an hour:

```promql
increase(elasticsearch_indices_indexing_index_total{job="wazuh-indexer"}[1h])
homelab_wazuh_engine_events_processed_total{job="odin-metrics"}
```

The first non-zero, even with no agents: the manager indexes its own events.
Zero there with the cluster green is `WazuhIngestionStalled`: nothing at all is
writing. The second is the engine's own count, from
`collect-wazuh-manager-state.sh`, and climbs with every event the engine
routes.
On 5.0 there is no filebeat between the two and no alerts file, so 4.14's
alerts-written check has nothing to compare; an event the engine could not
index shows up in `WazuhEventsDropped` instead.

**And that `sshd` still refuses passwords** (§2). The drop-in outranks any
later edit of `sshd_config` or cloud-init's file, but only while it exists:

```bash
sudo sshd -T | grep -E '^(passwordauthentication|kbdinteractiveauthentication|permitrootlogin|x11forwarding) '
```

All four must read `no`.

## 11. Agents, by GPO — the second evening, and after #414

> [!NOTE]
> **Since #448, the lab pipeline installs both agents directly**, not by GPO:
> [`ansible/roles/soc_agents`](../../ansible/roles/soc_agents/) runs the two
> MSIs on all six by product code, and takes the Wazuh enrolment password from
> `phoenix.env` rather than leaving it readable in SYSVOL. On a `tofu`-rebuilt
> domain that is the whole of it, and the two GPOs below are not recreated.
> The GPOs this section describes still exist on the hand-built domain; retiring
> them there is an operational step, left to whoever next edits the SOC setup.
> The rest of this section is the original by-hand procedure, kept for that
> history and for a domain without the pipeline.

**The pipeline's MSIs come from this guest (#1068).** The stack's `caddy`
service (container `soc-agent-msi`) serves `${SOC_DATA_DIR}/agent-msi` on port 8448, to the six domain
addresses (`.50`–`.55`), `ixion` (`.57`,
[ADR-0245](../adr/0245-join-a-linux-host-to-the-lab-domain.md)), the second
forest's `zodiark` (`.58`,
[ADR-0249](../adr/0249-build-the-second-forest-as-one-dc-with-the-trust-as-a-switch.md)) and `garuda` (`.62`,
[ADR-0092](../adr/0092-enrol-garuda-in-odins-soc-with-debian-packages-staged-on-odin.md)),
and nobody else. What it serves is staged by one script, run as root on `odin`
from the checkout:

```bash
sudo scripts/stage-agent-msis.sh
```

It reads the versions and sha256s from
[`roles/soc_agents/defaults/main.yml`](../../ansible/roles/soc_agents/defaults/main.yml).
It fetches the Wazuh MSI from the vendor, and finds the Velociraptor MSI this
server repacked by its hash in the datastore. It refuses either if the hash is
not the pinned one. For `garuda` and `ixion` it also stages the Wazuh agent `.deb`, pinned
in `stacks/soc/linux-agents.yaml`, and a Velociraptor client `.deb` this server
builds with its config inside, whose sha256 it prints for both installs to
check against. Run it once after the first `make up`, and again after any
bump of either pin. A Velociraptor upgrade that means a new client MSI is two
steps: run *Server.Utils.CreateMSI*, then move the role's pins to what it
built. The script never decides that for you. Until the pins follow a server
bump, the weekly *Digest drift* run fails and names the agent
(`scripts/check_tool_versions.py`). Check from a guest with
`Invoke-WebRequest -Method Head http://10.0.30.60:8448/<file>`, which should
give 200. From anywhere else it gives 403.

Both agents go to ADR-0029's six machines through the domain, because the
domain is the exercise (ADR-0030): a reverted or rebuilt workstation re-enrols
at the next policy refresh, which is what makes snapshot-and-revert and a SIEM
compatible. Two mechanisms, and they differ for a reason.

**Velociraptor — software installation, assigned to the computer OU.** In the
GUI, *Server Artifacts → Server.Utils.CreateMSI* has already run on the first
start and produced a repacked MSI with `client.config.yaml` inside it; download
it from the artifact's results. It is self-contained — server URL, CA, nonce —
so the MSI needs no parameters and the software-installation form works. That
form and **not** a startup script, at least for this one: upstream records
that script deployments launch the client repeatedly and want `--mutant`, and
the MSI-as-service form avoids the problem rather than mitigating it. Put the
MSI on SYSVOL, assign it in a GPO linked to the OU the six machines live in,
and check in the GUI that each appears after its next boot.

**Wazuh — startup script.** The Wazuh agent MSI takes the manager's address and
the enrolment password as MSI **properties**, which the software-installation
form cannot pass without a transform. The vendor's own GPO procedure is a
startup script, and this one follows it:

```powershell
msiexec.exe /i \\ad.matrix.elysium\SYSVOL\ad.matrix.elysium\scripts\wazuh-agent.msi /q `
  WAZUH_MANAGER="10.0.30.60" `
  WAZUH_REGISTRATION_SERVER="10.0.30.60" `
  WAZUH_REGISTRATION_PASSWORD="<WAZUH_REGISTRATION_PASSWORD from SOPS>" `
  WAZUH_AGENT_GROUP="default"
NET START Wazuh
```

That is the 4.14 form. Since phase 5 of
[ADR-0219](../adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md)
the MSI is 5.0, on 1517, and `roles/soc_agents` installs it in place of this
script: a fresh agent enrols with the password and an enrolment token made
with `--no-credential`, and one upgraded from 4.14 is given the manager's CA
with that token
([`move-the-soc-agents-to-wazuh-5.md`](move-the-soc-agents-to-wazuh-5.md)).
The password in that script is
readable by every domain computer, which is the trade: what it buys an
attacker who reads it is the ability to enrol a rogue agent, which is exactly
the noise the exercise is meant to notice, and the `authd.pass` on the manager
can be rotated with one `make secrets-edit STACK=soc` and one `make up`.

Confirm in the dashboard: *Agents* shows four active while the servers run
and six during a session, and each server's events arrive in *Discover*.

**What each Windows agent reads.** Two sources:

- the MSI's own config (`ossec.conf` on the agent), which collects
  Application, Security and System;
- the `default` group's shared
  [`agent.conf`](../../stacks/soc/wazuh/manager/shared/default/agent.conf),
  which the manager serves. It adds the Sysmon channel that
  [ADR-0080](../adr/0080-record-the-lab-domain-with-sysmon-and-capture-on-demand-with-pktmon.md)
  put on every guest (#1035).

`ixion`'s agent is in a second group, `linux-members`, whose own
[`agent.conf`](../../stacks/soc/wazuh/manager/shared/linux-members/agent.conf)
reads auditd's log
([ADR-0245](../adr/0245-join-a-linux-host-to-the-lab-domain.md)). The manager
can serve that file only if it owns the group's directory, which the stack's
`post_start` hook sees to. The hook needs Compose 2.30 or later.

An agent picks up a change to the shared file by itself and restarts to apply
it. The dashboard's agent page says whether its group configuration is synced,
and on `odin` this says which group an agent is in:

```bash
docker exec soc-wazuh-manager /var/wazuh-manager/bin/agent_groups -s -i <agent id>
```

A process started on an endpoint then appears in *Discover* from the
Sysmon channel, with its command line.

## 12. Write it down

The guest is not built until the documents say so, and `make check-docs` walks
you through the first three:

- `docs/network.md` — a row for `odin` in the ImaginationLAN table, and the
  planned-guest note in that section becomes a description.
- `docs/architecture.md` — drop `**Not built yet**` from the `odin` row. The
  marker is load-bearing: while it stands, `check_docs.py` requires the host to
  be **absent** from `network.md`, so the row and the marker cannot coexist.
- `docs/hardware.md` — removing the marker raises the Alloy agent count, and
  the sentence there that states it fails until it says the new number.
- `docs/observability.md` and `README.md` — "authored and not yet built"
  stops being true in both.
- The status table on [#101](https://github.com/Gerrrt/HomeLab/issues/101),
  and #266 and #267 close on the day the six agents report in — not on the
  day this guest comes up.

Then, a fortnight later, the re-derivations this stack was built to want:
`container_memory_rss` per service for the `mem_limit` bounds, and the four
indexer queries in ADR-0030 for the retention bound.

## 13. Take Velociraptor out — written with the install, not after it

Velociraptor is a blue-team C2: one binary that is client and server, and
a client config built to be handed to endpoints. **An abandoned server is a
ready-made command channel into every host that ever enrolled**, and this
segment is the one ADR-0014 fills with attackers on purpose
([#439](https://github.com/Gerrrt/HomeLab/issues/439)). So removal is part
of the build. Use it when the tool is retired, when `odin` is rebuilt from
scratch, or when the server is believed compromised.

What the install left, and where. Everything is in three places, and each
has a step below:

| What | Where | Why it matters |
| --- | --- | --- |
| The client, as a service | The six domain machines, by the pipeline's `soc_agents` role or the GPO in §11, and `garuda`, by the `.deb` §11 stages | An enrolled client keeps dialling `10.0.30.60:8000` and obeys whichever server answers with the right CA |
| The server config, **including the CA's private key** | `stacks/soc/velociraptor/etc/` in the checkout on `odin` (gitignored) | Whoever holds it can stand up a server every orphaned client trusts |
| The datastore | `/srv/soc-data/velociraptor` on the data disk | Every collection: the evidence, and a map of every host |

The server runs in its container, so its runtime files never leave it. The
image is Alpine, and `docker compose rm` takes its `/tmp` with it; nothing
is installed on `odin` outside those three places.

### 1. The clients, first, while the server can still see them

How a client leaves depends on how it came:

- **A `tofu`-built domain** has no GPO to remove: the pipeline's
  [`soc_agents`](../../ansible/roles/soc_agents/) role installed the MSI by
  product code (`soc_agents_velociraptor_product_id` in its defaults). On each
  of the six, as an administrator, `msiexec /x <that product code> /qn`, and
  take Velociraptor out of the role in the same change, or the next pipeline
  run puts it back.
- **The hand-built domain:** remove the MSI assignment from the GPO §11
  created: *Computer Configuration → Policies → Software Settings → Software
  installation →* the Velociraptor package → *All Tasks → Remove →
  Immediately uninstall*. Each machine uninstalls at its next boot.
- **`garuda`**, and any other Linux host enrolled from the staged `.deb`:
  `sudo dpkg --purge velociraptor-client`, then
  `systemctl status velociraptor_client` must say the unit is not found.
  Delete any client config the purge left behind, for the reason below.

Then check on each of the six:

```powershell
Get-Service Velociraptor -ErrorAction SilentlyContinue
Test-Path 'C:\Program Files\Velociraptor'
```

No service, and `False`. If the folder survived the uninstall, delete it:
it holds the client config and its writeback file, and a copy of the
client config is half of what a rogue server needs.

**The GUI is the cross-check.** A client that uninstalled stops checking
in. Any still showing a recent *Last seen* has not, and the server must stay
up until it has. Removing the server first is exactly the orphaned state
this section exists to prevent.

A machine that will never come back, such as a workstation reverted past
the enrolment or a guest destroyed, needs nothing: a client that no longer
exists dials nothing.

### 2. The server, on `odin`

```bash
cd ~/code/Gerrrt/HomeLab
docker compose -f stacks/soc/compose.yaml --env-file stacks/soc/.env rm -sf velociraptor
docker volume rm soc_velociraptor-datastore
```

The volume is only the name that pointed at the data disk. Removing it
does not touch the files.

### 3. Destroy the CA, then the datastore

This is the step that makes the removal final. The clients pin the CA in
`server.config.yaml`, so once the private key is gone, no server anyone
builds later can speak to a client that was missed in step 1:

```bash
sudo shred -u stacks/soc/velociraptor/etc/server.config.yaml
sudo rm -rf stacks/soc/velociraptor/etc/*
```

`shred` on an SSD-backed thin volume is best effort, since the flash may
keep the old blocks. The CA's private key is small enough that what really
guards it is the guest's disk never leaving `Saruman`. When the disk is
destroyed, destroy the volume with it (`qm destroy`, not detach).

Then the evidence, only once it is no longer wanted, and after exporting
anything an exercise write-up still needs:

```bash
sudo rm -rf /srv/soc-data/velociraptor
```

### 4. Close what it opened, and check

- The lab's Prometheus scrapes `10.0.30.60:8003` through the `velociraptor`
  job in `stacks/lab/prometheus/prometheus.yaml`. Comment it back out in the
  same change, or it becomes a target that is down forever.
- From `alexander`, prove the three ports are closed:

  ```bash
  for p in 8000 8889 8003; do nc -z -w 3 10.0.30.60 $p && echo "$p OPEN" || echo "$p closed"; done
  ```

  Since #1139, `8889` is published by the stack's `caddy`, not by
  Velociraptor, so with Velociraptor gone the first run still shows
  `8889 OPEN`: that is Caddy's listener, with nothing behind it. Closing it
  is a change to the repository first, not just to this guest. `make up`
  brings up every service `compose.yaml` defines, so while `velociraptor` and
  `velociraptor-ca` are in it, it would either recreate Velociraptor (a new
  CA and an empty datastore) or fail on the bind paths step 3 emptied; and
  `caddy` cannot start without `velociraptor-ca` finishing and the
  `gui-ca.pem` it mounts. So in one PR take out of `compose.yaml` (or put
  behind a profile) the `velociraptor` and `velociraptor-ca` services,
  `caddy`'s `depends_on` on `velociraptor-ca` and its `gui-ca.pem` mount, and
  the `8889` line from `caddy`'s `ports:`, and remove the `:8889` site from
  `stacks/soc/Caddyfile`. Once it merges, `make up STACK=soc` and run the
  loop again. Now all three `closed`.
- The staged clients: delete the Velociraptor MSI on SYSVOL, if the GPO
  route was used, and the Velociraptor MSI and `.deb` under
  `${SOC_DATA_DIR}/agent-msi`. Each carries the client config inside it.
- `docs/network.md`, `stacks/soc/README.md` and ADR-0030's port table stop
  listing 8000, 8889 and 8003 on `odin`. A removal meant to last is also a
  change to ADR-0030, which is a new ADR that supersedes it.

Reinstalling after this is a fresh first start: a new CA, a new MSI, and the
§11 rollout again. That is the point. Nothing from the removed install can
be reused, including by someone who kept a copy of it.
