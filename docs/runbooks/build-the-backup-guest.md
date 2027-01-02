# Runbook: Build `golem`, the Proxmox Backup Server guest

**Target:** `golem` — a guest on `Saruman`, ImaginationLAN (VLAN 30), with its
datastore on `smaug` (CasaBonita, VLAN 40)
**Time:** an evening. The first real backup is the guests' first full copy
over the firewall, so start it before bed
**You will need:** the Proxmox web UI on `Saruman`, the TrueNAS UI on `smaug`
and its console shell, the pfSense UI and a shell on `morpheus`, a Proxmox
Backup Server ISO, a browser on Hicks, and `alexander` for the lab's SOPS
file
**Before this:** nothing blocks the build. But
[ADR-0053](../adr/0053-run-pbs-on-saruman-with-its-datastore-on-smaug-over-nfs.md)
backs up the Windows domain ([#414](https://github.com/Gerrrt/HomeLab/issues/414))
and `odin` ([`build-the-soc-guest.md`](build-the-soc-guest.md)), and on
2026-09-23 neither exists. Built before them, `golem` has nothing to protect
yet. §9 proves the path with a one-off backup of `phoenix` instead, and §8's
job gains its guests as they are built. **Both existed when it was built, on
2026-10-03, and `phoenix` has been in the job since ADR-0143** (§8). `erebor` was one disk when ADR-0053
was written, and ADR-0053 accepted that. **It has been a whole mirror again
since 2026-09-29**
([#558](https://github.com/Gerrrt/HomeLab/issues/558)).

This is ADR-0053 made into steps: one PBS guest, its only datastore an NFSv4
share on `erebor`, TrueNAS snapshots as the copy PBS cannot prune, and every
backup encrypted before it leaves `Saruman`. Where a step matches another
guest's runbook, this points there rather than carrying a second copy.

---

## 0. What is decided, and why

| | Decision | Why |
| --- | --- | --- |
| Name | `golem` | A summon, like the rest of the segment, and the one known as a guardian. `carbuncle` was the obvious one and belongs to ADR-0029's domain |
| Address | `10.0.30.80/24` | Static below `.100`, the next decade after `phoenix`'s `.70` |
| VMID | `180` | Last octet legible from `qm list` |
| Kind | **VM, from the PBS ISO** | The appliance installer brings the right repositories, kernel and packages. PBS in an LXC is possible and adds NFS-in-a-container problems for nothing |
| vCPU / RAM | 2 / **4 GiB** | Deduplication and verification hash every chunk; PBS's stated minimum is 2 GiB, and 4 lets verify run beside a backup. `Saruman` has 256 GB |
| OS disk | 32 GB on `large_data` | Only the OS and PBS's own logs. The data is not on `Saruman` |
| Datastore | `erebor/pbs` over NFSv4 | ADR-0053. `atime` on, owned by uid and gid 34, shared to `10.0.30.80` alone |
| Encryption | On, key made by PVE | The datastore is on the media segment's NAS. The key is copied into `secrets/lab.sops.yaml` (§7) |
| Retention | PBS prune job: 7 daily, 4 weekly, 3 monthly | PBS decides retention, not the PVE job, so there is one place to read it |

## 1. Create the VM

On `Saruman`, as for `alexander` (its §1 explains each flag). Upload the PBS
ISO to `local` first, and check `pvesm status` for room on `large_data`.
**`local`, not `smaug-iso`:** every file in the ISO store is hashed daily
against the list in `scripts/collect-iso-store-state.sh`, and one that is not
on it fires `IsoStoreUnexpected`. That store is Packer's; this is a one-off.
Check the ISO's SHA-256 against Proxmox's published `SHA256SUMS` before you
use it:

```bash
qm create 180 \
  --name golem \
  --ostype l26 \
  --cpu host --cores 2 --sockets 1 \
  --memory 4096 --balloon 0 \
  --scsihw virtio-scsi-single \
  --scsi0 large_data:32,discard=on,iothread=1,ssd=1 \
  --net0 virtio,bridge=vmbr0 \
  --agent enabled=1 \
  --onboot 1 \
  --ide2 local:iso/proxmox-backup-server_<version>.iso,media=cdrom \
  --boot order='scsi0;ide2'
```

Leave the NIC's firewall off, as `build-the-playground.md` §4 says for every
guest: the hypervisor's firewall guards the hypervisor, not its guests.

## 2. Install PBS

Boot the VM and run the graphical installer onto the 32 GB disk:

| | |
| --- | --- |
| Hostname (FQDN) | `golem.matrix.elysium`, the suffix the lab's other hosts carry |
| Address | `10.0.30.80/24` |
| Gateway | `10.0.30.1` |
| DNS | `10.0.30.1` — Unbound on the gateway ([ADR-0010](../adr/0010-keep-the-resolver-on-the-gateway.md)) |

When it reboots, open `https://10.0.30.80:8007` from a browser on Hicks. That
path is Hicks to ImaginationLAN, which the firewall already allows. Log in as
`root@pam`.

Then the repositories, the way `Saruman` runs: in the web UI,
*Administration → Repositories*, disable the enterprise repository and add
the **No-Subscription** one. Then, on `golem`'s shell:

```bash
apt update && apt full-upgrade -y
```

And the guest agent, which `--agent enabled=1` expects and does not install:

```bash
apt install -y qemu-guest-agent nfs-common rsyslog && systemctl start qemu-guest-agent
```

`rsyslog` is for §10's agent, which reads files journald alone does not
write. `qm guest exec 180 -- uptime` from `Saruman` is the check. Then
`qm set 180 --ide2 none`, so the installer is not left attached.

**Then close what the appliance leaves open.** `golem` can delete every
backup the lab has, and the installer lets root log in over SSH with a
password and starts `rpcbind` on every address, which NFSv4 does not need.
Copy a key in from Hicks first (`ssh-copy-id root@10.0.30.80`), or the first
line locks you out of SSH; `Saruman`'s console still works if it does:

```bash
printf 'PermitRootLogin prohibit-password\nPasswordAuthentication no\nX11Forwarding no\n' > /etc/ssh/sshd_config.d/10-golem.conf && sshd -t && systemctl reload ssh
```

```bash
systemctl disable --now rpcbind.socket rpcbind.service nfs-blkmap.service
```

The installer also leaves ZFS's event daemon running, and `golem` has no
pool: its disk is ext4 on LVM, and the datastore is NFS. `zpool list` must say
*no pools available* first:

```bash
systemctl disable --now zfs-zed.service
```

**Then a host firewall.** With those off, only `22` and `8007` listen on an
address other than loopback, but nothing holds it there, and both answer all
of VLAN 30: the domain, the range's targets and every lab guest. Only two
places need them. `Saruman` stores to `8007` and runs §10's collector
installer over `22`. Hicks is where the operator logs in and opens the UI. `gandalf`
will store `ragnarok` and `gjallarhorn` to `8007` and gets nothing else, on a
line of its own
([ADR-0211](../adr/0211-back-up-ragnarok-for-the-work-in-its-home-directory.md),
[ADR-0245](../adr/0245-back-up-gjallarhorn-beside-ragnarok.md)).
That line is not in the ruleset below:
[`back-up-the-attack-vm.md`](back-up-the-attack-vm.md) §3 adds it, not yet run
as of 2026-12-29.
`nftables` ships with PBS, installed and empty. This ruleset admits those
two, and the replies to what `golem` starts itself. That covers the NFS
mount, because NFSv4.1 and later carry the server's callbacks on the
client's own connection, and Alloy's push to `alexander`:

```bash
cat > /etc/nftables.conf <<'NFT'
#!/usr/sbin/nft -f
flush ruleset
table inet filter {
    set admin {
        type ipv4_addr; flags interval;
        elements = { 10.0.30.20, 10.0.50.0/24 }    # Saruman, Hicks
    }
    chain input {
        type filter hook input priority filter; policy drop;
        iif lo accept
        ct state established,related accept
        ct state invalid drop
        meta l4proto { icmp, ipv6-icmp } accept
        ip saddr @admin tcp dport { 22, 8007 } accept
    }
    chain forward {
        type filter hook forward priority filter; policy drop;
    }
    chain output {
        type filter hook output priority filter;
    }
}
NFT
nft -c -f /etc/nftables.conf    # parses, changes nothing
nft -f /etc/nftables.conf       # live, but not yet at boot
```

Keep this session open, and check three things. From the Mac, open a new
session with `ssh -o ControlPath=none root@10.0.30.80`. From `Saruman`,
`curl -sk -m 5 -o /dev/null -w '%{http_code}\n' https://10.0.30.80:8007/` prints
`200`. From `alexander`, which is on the segment and is neither, the same
`curl` times out. If either of the first two fails, reboot `golem` from
`Saruman` (`qm reboot 180`). The ruleset is not loaded at boot yet, so it
comes back open. Once all three hold:

```bash
systemctl enable nftables.service
```

After §5's mount exists, reboot once and check that `findmnt
/mnt/datastore/erebor` still shows the share. And give `root@pam` a second
factor in the web UI, *Configuration → Access Control → Two Factor
Authentication → Add → TOTP*: that login is root over the datastore.

**Then Debian's updates, on their own.** Nothing on `golem` installs an
update unless someone runs `apt`, and two security fixes waited five days
for that in November. `golem` is on **patch ring 1**
([`patch-the-hosts.md`](patch-the-hosts.md),
[ADR-0160](../adr/0160-patch-the-estates-linux-hosts-on-three-rings.md)):
`configure-patching.sh` sets `unattended-upgrades` to take the `-security`
origins on Thursday at 03:30 and reboot at 04:15 if one needs it. Those are
`golem`'s own clock, which is on house time (`America/Los_Angeles`), so in
winter it patches at 11:30 UTC, after the night's backups have landed. PBS's own
packages and the Proxmox kernel are not in those origins, so they stay with
§13's monthly window and its by-hand reboot. It also installs `needrestart`,
set never to restart `dockerd` or `containerd`. Copy the script in from a
Hicks checkout at `main`. Nothing keeps a checkout on `golem` itself current,
and a copy left in `/root` from an earlier run may write old settings:

```bash
scp scripts/configure-patching.sh root@10.0.30.80:
```

Then, in `golem`'s root shell, run it. It picks ring 1 from the host's name:

```bash
./configure-patching.sh --install && ./configure-patching.sh --check
```

`--check` prints five `OK` lines, one per file.

**Then quiet the boot.** systemd's SSH generator asks for a VM socket
(`AF_VSOCK`) that `golem`'s VM does not have, and logs *Failed to query local
AF_VSOCK CID* on every boot. `sshd` runs as `ssh.service` and does not use
the generator, so it is masked:

```bash
ln -sf /dev/null /etc/systemd/system-generators/systemd-ssh-generator
```

## 3. The dataset, the share and the snapshots, on `smaug`

In the TrueNAS UI.

**The dataset.** *Datasets → `erebor` → Add Dataset*: name `pbs`, preset
*Generic*. Under *Advanced Options*, set **Atime: On**. That is the setting
the whole datastore depends on: PBS's garbage collection marks the chunks
still in use by touching their access time, then deletes the untouched ones.
On a dataset that ignores the touch, garbage collection deletes chunks that
backups still need. A new dataset may inherit `atime` off from the pool, so
check it on the dataset's page after saving, not on the form:
`zfs get atime erebor/pbs` on the console must say `on`.

**The owner**, from `smaug`'s console shell. PBS writes as its `backup` user,
uid and gid 34, and so does TrueNAS's Debian base. Confirm that, then give it
the dataset:

```bash
id backup && chown 34:34 /mnt/erebor/pbs && chmod 750 /mnt/erebor/pbs
```

`id` must print `uid=34(backup) gid=34(backup)`. If the numbers differ, stop:
the share mapping below would map to the wrong user.

**The share.** First *System → Services → NFS*: enable **NFSv4** and start
the service. Then *Shares → Unix (NFS) Shares → Add*:

| | |
| --- | --- |
| Path | `/mnt/erebor/pbs` |
| Authorized hosts | `10.0.30.80` |
| Maproot User / Group | `backup` / `backup` |
| Mapall | empty |

**Maproot to `backup`, not to `root`.** PBS creates the datastore as root, and
a share that squashes root to `nobody` refuses to let it. Mapping root to uid
34 lets the datastore be created with the owner it will be written by, and
still maps nothing on `golem` to root on `smaug`. That is ADR-0053's "nothing
maps to root".

**The snapshots.** *Data Protection → Periodic Snapshot Tasks → Add*: dataset
`erebor/pbs`, not recursive, schedule daily, lifetime **14 days**. These are
the copy PBS cannot prune: a snapshot is read-only to an NFS client, so root
on `Saruman` or on `golem` can delete backups from the datastore and not
from the last fortnight of snapshots.

**The quota.** *Datasets → `erebor/pbs` → Edit → Quotas*: **4 TiB** for
this dataset and its children. That is the quota that counts the snapshots,
not the reference-only one. Without it the datastore can grow into the whole
of `erebor`, and fill the pool under the media library and `erebor/apps`.
With it, a runaway PBS fills its own 4 TiB first. `golem`'s `df` then
reports the quota less what the snapshots hold as the share's size, because
NFS counts the snapshots as neither used nor free. `HostDiskCritical` fires
on the mount at 10% of that, not at 10% of the pool. Because the quota counts
snapshots, space that garbage collection frees comes back only once the
snapshots holding it age out, up to fourteen days later. Leave room for
that: in November 2026 the dataset held about 1 TiB, about a quarter of the
quota. Read it from the console:

```bash
zfs get -H -o value quota erebor/pbs
```

It prints `4T`. On `golem`, `df -h /mnt/datastore/erebor` shows a size of
4 TiB less the snapshots, so under `4.0T`, and its *Used* is the live data
alone.

> **Done 2026-11-25**, through `pool.dataset.update` from a session on the
> box. `zfs get quota` printed `4T`, with `1014G` used, `311G` of it by
> snapshots. On `golem`, `df -h` showed a size of `3.7T`, `703G` used and
> `3.1T` available. Decided 2026-11-24; the dataset had no quota from
> 2026-10-03 until then.

## 4. The pass on `morpheus`

One rule, on the **ImaginationLAN (30)** interface in the pfSense UI:
protocol `tcp`, source `10.0.30.80`, destination `10.0.40.30`, port `2049`,
description exactly **`Allow NFS from golem to smaug`**. NFSv4 needs only
`2049`: no portmapper, no second port.

**Where it goes depends on a rule this repository does not name.** The
segment is "reachable from Hicks only; outbound internet permitted"
(`network.md`), so something on `igc0.30` stops it reaching the other
private segments, and the pass has to sit above that. Read the interface's
rules first, from `morpheus`, and find the first block whose destination
covers `10.0.40.0/24`:

```bash
pfctl -sr -vv | grep -E 'on igc0\.30 '
```

Put the pass directly above that block, save, and read the same command
again: `Allow NFS from golem to smaug` must now come before it. Read the
order, not the `@` numbers, for the reason
[`build-the-nas.md`](build-the-nas.md) §0.6 gives. Then write the block's
description into `network.md`'s ImaginationLAN notes (§12), so the next
reader does not have to find it again.

And from both sides of the scope. From `golem`, the port answers:

```bash
nc -z -w 3 10.0.40.30 2049 && echo "2049 open"
```

From `alexander`, which is on the same segment and is not `golem`, it must
not. That proves the rule is scoped to one address rather than to the
segment:

```bash
nc -z -w 3 10.0.40.30 2049 && echo "2049 OPEN - wrong" || echo "2049 refused - correct"
```

## 5. Mount the share, and make the datastore

On `golem`. The mountpoint gets the same guard `odin`'s data disk has
([`build-the-soc-guest.md`](build-the-soc-guest.md) §2): made immutable while
empty, so an unmounted share leaves nothing for PBS to write into, instead of
quietly filling the 32 GB OS disk:

```bash
mkdir -p /mnt/datastore/erebor && chattr +i /mnt/datastore/erebor
```

```bash
echo "10.0.40.30:/mnt/erebor/pbs /mnt/datastore/erebor nfs4 rw,hard,_netdev,nofail 0 0" >> /etc/fstab && systemctl daemon-reload && mount /mnt/datastore/erebor && df -h /mnt/datastore/erebor
```

**No `noatime` in those options**, for §3's reason. `df` should show
`10.0.40.30:/mnt/erebor/pbs` with §3's quota as its size: 4 TiB less the
snapshots.

Then the datastore:

```bash
proxmox-backup-manager datastore create erebor /mnt/datastore/erebor
```

It creates the chunk directories, which takes a minute over NFS. Recent PBS
releases also check at this point that access times are recorded. If it
refuses on `atime`, the dataset setting in §3 did not take.

## 6. Retention, garbage collection and verification

Still on `golem`. Three schedules, all out of hours, because each one walks
the datastore over NFS on a spinning mirror and takes hours:

```bash
proxmox-backup-manager prune-job create daily --store erebor --schedule 'daily' --keep-daily 7 --keep-weekly 4 --keep-monthly 3
```

```bash
proxmox-backup-manager datastore update erebor --gc-schedule 'sat 03:00'
```

```bash
proxmox-backup-manager verify-job create weekly --store erebor --schedule 'sun 03:00' --ignore-verified true --outdated-after 30
```

The verify job re-reads every snapshot not verified in the last 30 days, and
checks each chunk against its hash. If a subcommand's options differ in the
installed release, `--help` on it shows the current form; the web UI's
*Datastore → erebor* tabs set the same three things.

**A user for `Saruman`, with a token, allowed to back up and nothing else:**

```bash
proxmox-backup-manager user create pve@pbs && proxmox-backup-manager user generate-token pve@pbs saruman
```

Keep the token secret it prints for §7; it is shown once. Then its
permission, on the datastore only, **for the user and for the token**:

```bash
proxmox-backup-manager acl update /datastore/erebor DatastoreBackup --auth-id pve@pbs && proxmox-backup-manager acl update /datastore/erebor DatastoreBackup --auth-id 'pve@pbs!saruman'
```

A PBS token holds the *intersection* of its own permissions and its user's.
Granted to the token alone, it holds nothing, and §7's `pvesm add` fails
with *Cannot find datastore 'erebor', check permissions and existence*. That
is what the 2026-10-03 build hit with the runbook's first version of this
line.

And the fingerprint §7 pins:

```bash
proxmox-backup-manager cert info | grep -i fingerprint
```

## 7. `Saruman` stores to it, encrypted

On `Saruman`:

```bash
pvesm add pbs golem --server 10.0.30.80 --datastore erebor --username 'pve@pbs!saruman' --password '<token secret from §6>' --fingerprint '<fingerprint from §6>' --encryption-key autogen
```

`--encryption-key autogen` makes a key on `Saruman` and encrypts every backup
with it before the chunks leave. The key is at
`/etc/pve/priv/storage/golem.enc`, and **it is the only thing that can read
those backups.** A rebuilt `Saruman` without it has a datastore full of
ciphertext.

So copy it off now, in two forms. Into the lab's SOPS file, from `alexander`,
which holds the lab's age key (ADR-0020), as a key `PBS_ENCRYPTION_KEY` whose
value is the whole of `golem.enc` **as one JSON string**. On `Saruman`, print
it in that form:

```bash
jq -c . /etc/pve/priv/storage/golem.enc | jq -R .
```

and on `alexander` set it, pasting that output between the single quotes:

```bash
cd ~/code/Gerrrt/HomeLab && sops set secrets/lab.sops.yaml '["PBS_ENCRYPTION_KEY"]' '<the output>'
```

Not through `make secrets-edit`. The 2026-10-03 build pasted it there twice,
as the file's own JSON and then unquoted, and YAML read it as a nested map
both times; `scripts/secrets-env.sh` takes flat `KEY: value` lines only and
refuses the whole file, so `make render STACK=lab` would fail. `sops set`
writes a string and nothing else. To get it back as a key file:
`sops -d --extract '["PBS_ENCRYPTION_KEY"]' secrets/lab.sops.yaml`, which must
start `{"kdf":`. Commit the re-encrypted file. And a paper
copy, which survives the lab's age key being lost too:

```bash
proxmox-backup-client key paperkey /etc/pve/priv/storage/golem.enc --output-format text
```

Print it, and keep it where the age key's own backup lives
([`back-up-the-age-key.md`](back-up-the-age-key.md)).

`pvesm status` now lists `golem` as *active*.

## 8. The backup job

*Datacenter → Backup → Add* on `Saruman`:

| | |
| --- | --- |
| Storage | `golem` |
| Schedule | `21:00` |
| Selection | `odin` (160), `garuda` (162), `phoenix` (170), the domain's six, and the second forest's `zodiark` (158), as each is built |
| Mode | Snapshot |
| Retention | *Keep all backups* — PBS's prune job in §6 decides |

On the day this is built, the selection may be empty. That is correct: ADR-0053
backs up the domain and `odin`, and neither may exist yet. **On 2026-10-03,
when it was built, both did**, and the job took all seven from that night. `alexander`,
`gandalf` and `golem` itself are rebuilt from this repository and stay out,
and so does `eden` (141), whose graph is one collection run from rebuilt
([ADR-0081](../adr/0081-run-bloodhound-ce-on-a-saruman-guest.md)).
`phoenix` is in since
[ADR-0143](../adr/0143-back-up-phoenix-for-its-opentofu-state.md):
the rest of it is rebuilt from this repository, but its OpenTofu state is
not. It is hand-built, like `odin`, so `qm set 170 --tags` gives it the
tag, keeping its existing ones. `garuda`
is in, because its case notes are in no repository
([ADR-0091](../adr/0091-put-a-kali-purple-analyst-workstation-on-saruman.md)).
The job selects VMIDs, so a new guest stays out unless someone adds it.
`ragnarok` (130) and `gjallarhorn` (132), on `gandalf`, are to be backed up by a
job of `gandalf`'s own, into the `range` namespace with longer retention
([ADR-0211](../adr/0211-back-up-ragnarok-for-the-work-in-its-home-directory.md),
[ADR-0245](../adr/0245-back-up-gjallarhorn-beside-ragnarok.md)).
**That job does not exist yet**, as of 2026-12-29:
[`back-up-the-attack-vm.md`](back-up-the-attack-vm.md) makes it. `gandalf`
itself stays out.

**The DCs log a DFSR 5014 and 5004 every night, and that is this job.** The
guest agent freezes each guest's filesystems for its snapshot, one guest at a
time, so each DC loses its replication partner for a few seconds and logs
DFSR event 5014, then 5004 about 10 s later when it reconnects. It happens
around 05:00 UTC (21:00 on `Saruman`, which keeps UTC−8) on both DCs. The
`bahamut` audit matched it to vzdump's log on 2026-11-25. Replication is clean
afterwards. A 5014 with no 5004 after it, or one at another hour, is a real
fault.

**Every guest in the job carries the Proxmox tag `backup`.** For the domain's
six, `zodiark` and `garuda` it comes from `tofu/guests.tf`. `odin` is hand-built, so
`qm set 160 --tags` gives it the tag, keeping its existing ones.
`scripts/collect-guest-state.sh` reads the tag, and reads which guests an
enabled job selects from `/etc/pve/jobs.cfg`. `GuestNotInBackupJob` fires
when a tagged guest has been out of every job for an hour. So adding a guest
here means two things, the VMID and the tag, and taking one out means
removing both.

**A destroy must not purge.** Proxmox's `qm destroy --purge`, which the tofu
provider does by default, removes the VMID from every backup job. On
2026-10-10 that had left the job holding only `odin`: the #448 rebuild and a
`-replace` of the endpoints had each dropped guests from it. The guest module
sets `purge_on_destroy = false`, so a replaced guest keeps its place. A guest
destroyed for good keeps its VMID in the job too, and vzdump's nightly error
names it until its teardown takes it out.

## 9. Prove it: one backup, one restore, then delete both

Nothing is proved by a datastore that has never held a backup. Use `phoenix`
(170), which exists and is small, for one run:

```bash
vzdump 170 --storage golem --mode snapshot
```

Then read, on `golem`'s web UI, that the snapshot is marked **encrypted**,
and run a verify on it by hand (*Datastore → erebor → Content →* the
snapshot *→ Verify*). It must pass.

Then restore it to a spare VMID, which proves the key in §7 is the right one
and that the backup is readable, not just present:

```bash
qmrestore golem:backup/vm/170/<timestamp> 979 --storage large_data --unique 1
```

`--unique 1` gives the copy a new MAC, so it cannot collide with the real
`phoenix`. Start it detached from the network if you want to check it boots.
Unlink its NIC and turn off autostart first. The guest agent answers over
virtio-serial with no network, so it shows the copy booted:

```bash
qm set 979 --onboot 0 --net0 "$(qm config 979 | sed -n 's/^net0: //p'),link_down=1"
qm start 979
qm agent 979 ping && qm guest cmd 979 get-osinfo
```

Then remove both:

```bash
qm destroy 979 --purge
```

And delete the test snapshot on `golem`, from its UI or as root on its
shell, so the datastore holds only what §8 puts there. `pvesm free` from
`Saruman` is refused, and that is correct: `DatastoreBackup` can write a
backup and cannot remove one, so a compromised `Saruman` cannot delete what
it has stored.

```bash
proxmox-backup-debug api delete /admin/datastore/erebor/snapshots --backup-type vm --backup-id 170 --backup-time <epoch>
```

**Later restores run from a nightly, once a month.** Once §8 runs, repeat
the restore without a test backup, and take a different guest each time.
Restore one guest's newest snapshot from the job,
`golem:backup/vm/<vmid>/<timestamp>`, to 979 the same way, unlinked, then
destroy it. There is nothing to delete on `golem` afterwards. A copy of a
domain controller must never boot with its NIC linked.
`PbsRestoreTestOverdue` fires when 35 days pass with no disk image restored
from `erebor` (§10). It sees the read, not the boot, so the boot check and
the changelog entry stay yours.

> **Done 2026-11-26** from `bahamut`'s (150) nightly: restored in 4 min 56 s,
> booted unlinked, and the guest agent reported Windows Server 2025.
> `golem`'s task log shows one restore before it after §9's first run: of
> 155's nightly, on 2026-10-07, which the repository did not record.

## 10. Make the verification visible

ADR-0053 and ADR-0027 both require that a verify job's outcome reaches where
the lab already looks, because a verify nobody watches is a green check with
nothing behind it. Three pieces:

1. **`golem`'s agent**, as `phoenix`'s: the native Alloy package, from the
   Mac, pushing to `alexander`
   ([`build-the-jumpbox.md`](build-the-jumpbox.md) §6).

   The lab's ingest proxy wants `golem`'s own token first
   ([#834](https://github.com/Gerrrt/HomeLab/issues/834)):
   `INGEST_TOKEN_GOLEM` in `secrets/lab.sops.yaml`, generated there with
   `openssl rand -hex 32`, and a line for it in `stacks/lab/Caddyfile`.
   Export it as `INGEST_TOKEN`, with `INGEST_TOKEN_READER`, in the Mac's
   shell, as `build-the-jumpbox.md` §6 does for `phoenix`. Then:

   ```bash
   ./scripts/deploy-agent.sh --runtime native --monitoring-host 10.0.30.40 root@10.0.30.80
   ```

   PBS is Debian with journald and may ship no `/var/log/auth.log` or
   `/var/log/syslog`. `build-the-lab-guest.md` explains why that makes
   `config.alloy` collect nothing from them while reporting healthy, and
   `apt install -y rsyslog` is the fix.
2. **The PBS task outcomes**, which the agent cannot see by itself.
   `scripts/collect-pbs-task-state.py` reads them from PBS's own job-state
   API every hour and writes them into the textfile directory: each verify,
   prune and garbage-collection job's last outcome and when it ended, and
   each datastore's snapshots by verify state, the ones not encrypted (by
   each archive's crypt mode, since a `sign-only` backup has a key
   fingerprint and readable data), the newest, and how many jobs of each
   kind exist. It also reads when a disk image was last restored: a reader
   task that ended `OK` and registered a `drive-*` image or a `.didx`
   archive. A nightly backup opens no reader, and *Show Configuration* reads
   only blobs. Install it from `Saruman`, which can reach `golem` as root:

   ```bash
   ./scripts/install-agent-collectors.sh --only pbs-task-state root@10.0.30.80
   ```

   The installer checks the timer and that the file is written mode 644.
   `stacks/lab/prometheus/rules/lab.rules.yaml` reads it: `PbsJobFailed`,
   `PbsVerifyOverdue` (no verify for a fortnight), `PbsNoVerifyJob`,
   `PbsSnapshotVerifyFailed`,
   `PbsBackupStale` (nothing for 36 hours), `PbsSnapshotUnencrypted` (for two
   hours, since a backup still being written reads as unencrypted until the
   collector's next run),
   `PbsRestoreTestOverdue` (no restore for 35 days, §9), and
   `PbsTaskStateStale` for the collector itself. Like every lab rule they
   page nobody (ADR-0020); they are in the lab Prometheus's `/alerts` and in
   Grafana. Built 2026-10-04, after the first nightly run had been verified.

3. **Its patch state**, as `odin`'s and `phoenix`'s. `patch-state` counts
   the updates waiting and whether a reboot is pending, daily, and
   `SecurityUpdatesPending` and `RebootRequired` in `lab.rules.yaml` read
   it. §2's `unattended-upgrades` keeps the first at zero for Debian's
   packages, so what it shows is mostly a kernel waiting for §13's reboot.
   From `Saruman`, as for item 2:

   ```bash
   ./scripts/install-agent-collectors.sh --only patch-state root@10.0.30.80
   ```

**PBS's own mail is off.** PBS mails `root@pam` after its jobs, and
`root`'s `.forward` sends that off the lab. Nothing on the lab segment relays
mail, and `golem`'s direct delivery to port 25 outside times out, so each
message sat in Postfix's queue until it expired. The collector above is the
lab's one path for these outcomes (ADR-0020), so the matcher is disabled
rather than given a relay, and the queue emptied:

```bash
proxmox-backup-manager notification matcher update default-matcher --disable true
postsuper -d ALL deferred && mailq    # Mail queue is empty
```

## 11. If something goes wrong

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| `mount` hangs | The `2049` pass is missing, below the block, or scoped to the wrong address | §4's `pfctl` line and the `nc` from `golem` |
| `mount` works, `datastore create` fails with permission denied | The share squashes root to `nobody` | §3's Maproot, set to `backup` |
| `datastore create` refuses on `atime` | `atime` is off on `erebor/pbs` | Turn it on in the dataset's settings, then run §5's create again |
| PBS writes to the OS disk and `/` fills | The share was not mounted | Cannot happen with §5's `chattr +i`. If `/mnt/datastore/erebor` is writable while unmounted, the attribute is missing |
| Backups succeed, restore fails to decrypt | The key on `Saruman` is not the one the backups were made with | Restore `golem.enc` from `secrets/lab.sops.yaml` or the paper key, to `/etc/pve/priv/storage/golem.enc` |
| The verify job fails with `manifest load error … index.json.blob … No such file` | A backup broke mid-run, and its cleanup failed with `Directory not empty` because NFS had renamed a still-open file to `.nfs*`. The snapshot directory was left without a manifest | Once no `.nfs*` file remains in it, remove that snapshot directory as root on `golem`. Then `proxmox-backup-manager verify-job run weekly`, so the job's last state, and `PbsJobFailed`, clear before Sunday |
| `Saruman`'s backups, or `pvesm status` for `golem`, time out, and the UI does not load from a Hicks address that used to work | The source is not in §2's `admin` set. `Saruman` moved from `.110` to `.20` on 2026-11-07, and a move like that again would do it | Add the new address to the set in `/etc/nftables.conf` from VM 180's console in `Saruman`'s web UI, then `nft -f /etc/nftables.conf`. `systemctl disable --now nftables.service && nft flush ruleset` takes the firewall off while you look |
| Garbage collection deletes chunks a backup needs, and verify reports missing chunks | `atime` was off when garbage collection ran | Roll `erebor/pbs` back to the newest TrueNAS snapshot from before that run, then fix `atime` |

## 12. Write it down

- `docs/network.md` — a row for `golem` in the ImaginationLAN table, the new
  pass in the CasaBonita section, and the description of the `igc0.30` block
  §4 placed it above.
- `docs/architecture.md` — a row for `golem`; `check_docs.py` says what the
  marker rules are, as it does for `odin`.
- `docs/hardware.md` — the Alloy agent count rises by one.
- ADR-0053's consequence and `build-the-soc-guest.md`'s note that `odin`
  "has revert rather than backup" become history, dated.
- `build-the-nas.md` §8's PBS bullet: done, with the date.
- [#485](https://github.com/Gerrrt/HomeLab/issues/485) closes when §10's
  collector exists and the first real backup of a guest from §8 has
  verified, not on the day `golem` boots.

## 13. Keep it running

Backups, prune, garbage collection, verify, the collector and `smaug`'s
snapshots all run on their own timers. These do not:

| When | What |
| --- | --- |
| Monthly | `apt update && apt list --upgradable` on `golem`: what is left is Proxmox's, which §2's `unattended-upgrades` leaves alone. `apt full-upgrade -y` applies it. Not from 20:30 to the end of the 21:00 backup, and not in the Saturday or Sunday 03:00 jobs |
| After a kernel upgrade | If `/run/reboot-required` exists, `reboot`, then `uname -r` and §10's collector's next run. Keep the running kernel and the one before it: `dpkg -l 'proxmox-kernel-*-pve-signed'`, then `apt purge` the older ones |
| Weekly | Look at the lab Prometheus's `/alerts` for the `Pbs*` rules, `SecurityUpdatesPending` and `RebootRequired`. They page nobody (ADR-0020), so a failed job waits there until someone reads it |
| Monthly | §9's restore, from a nightly: `PbsRestoreTestOverdue` fires at 35 days without one |
| Quarterly | `df -h /mnt/datastore/erebor` against §3's 4 TiB quota |
| When an address moves | §11's row for the `admin` set |
